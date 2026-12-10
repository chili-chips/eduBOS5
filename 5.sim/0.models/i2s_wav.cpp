// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// i2s_wav.sv's DPI-C side: the I2S words into a .wav file, 16-bit PCM, the
// sample rate measured from LRCLK; one channel when the right always
// equals the left. With PLAY, the file is then played by aplay, when the
// PC has it (never needed: a bench runs without sound).
//
// LIVE: the sound also goes to a player while it is simulated, a chunk
// (LIVE_MS of sound) at a time, as raw 16-bit PCM on the player's stdin,
// with the rate (measured so far) and the channels (of the first chunk) on
// its command line. The simulation is far slower than the sound, so the
// chunks come with silences between them, each at its right pitch. The
// player, I2S_WAV_PLAYER:
//   ffplay, pacat, aplay  that one (default: the first of them on PATH;
//                         ffplay from FFmpeg 5.1 on: -ch_layout)
//   any other command     run by sh, %r the rate, %c the channels, e.g.
//                         'cat > /dev/null' (silent, for a test)
// On WSLg, the player gets its PulseAudio server (PULSE_SERVER) when the
// environment does not name it. The simulation never waits for the
// player: the pipe does not block, what it does not take yet stays
// queued; when the player is gone, a warning, and the .wav file is written
// all the same. At the end ($finish): the rest of the sound to it and its
// stdin closed, within the time to play that sound and 2 s more; then it
// is stopped (its process group: SIGTERM, a second later SIGKILL). PLAY
// does not play the file again after LIVE.
//==========================================================================

#include <algorithm>
#include <cerrno>
#include <chrono>
#include <csignal>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <fcntl.h>
#include <poll.h>
#include <string>
#include <sys/wait.h>
#include <thread>
#include <unistd.h>
#include <vector>

namespace {

using clk_t = std::chrono::steady_clock;

struct live_t {
  bool                 on = false, dead = false;
  int                  ms = 250, ch = 0, fd = -1;
  pid_t                pid = -1;
  size_t               sent = 0;  // the samples (frames) passed to the player
  std::vector<uint8_t> queue;     // bytes the pipe did not take yet, from qpos on
  size_t               qpos = 0;
  bool                 ignores = false;  // this one holds SIGPIPE ignored (live_sigpipe)
  clk_t::time_point t0;
};

struct wav_t {
  std::string          file;
  bool                 play = false, played = false;
  std::vector<int16_t> l, r;
  int16_t              left = 0;
  bool                 have_left = false;
  double               t_first = -1.0, t_last = 0.0;  // the first and last left words
  long                 n_left = 0;
  live_t               live;
};

void put(FILE *f, uint32_t v, int bytes) {
  for (int i = 0; i < bytes; i++) {
    fputc((int)((v >> (8 * i)) & 0xff), f);
  }
}

// the sample rate, measured from LRCLK so far; 0 before two left words
uint32_t rate_of(const wav_t &w) {
  if (w.n_left < 2 || w.t_last <= w.t_first) {
    return 0;
  }
  return (uint32_t)(1e9 * (w.n_left - 1) / (w.t_last - w.t_first) + 0.5);
}

// SIGPIPE ignored while any player runs (a player gone: write() fails with
// EPIPE instead), the simulator's own handler put back after the last one
int  sigpipe_users = 0;
void (*sigpipe_old)(int) = SIG_DFL;

void live_sigpipe(live_t &v, bool on) {
  if (on && !v.ignores) {
    if (sigpipe_users++ == 0) {
      sigpipe_old = signal(SIGPIPE, SIG_IGN);
    }
    v.ignores = true;
  } else if (!on && v.ignores) {
    if (--sigpipe_users == 0) {
      signal(SIGPIPE, sigpipe_old);
    }
    v.ignores = false;
  }
}

bool on_path(const char *tool) {
  std::string cmd = std::string("command -v ") + tool + " > /dev/null 2>&1";
  return system(cmd.c_str()) == 0;
}

// the player's command line, for that rate and channels; "" none
std::string player_cmd(uint32_t rate, int ch) {
  const char *env = getenv("I2S_WAV_PLAYER");
  std::string p   = env != nullptr ? env : "";
  if (p.empty()) {
    for (const char *t : {"ffplay", "pacat", "aplay"}) {
      if (on_path(t)) {
        p = t;
        break;
      }
    }
  }
  std::string r = std::to_string(rate), c = std::to_string(ch);
  if (p == "ffplay") {
    return "exec ffplay -nodisp -autoexit -loglevel error -f s16le -ar " + r + " -ch_layout " +
           (ch == 1 ? "mono" : "stereo") + " -";
  }
  if (p == "pacat") {
    return "exec pacat --raw --format=s16le --rate=" + r + " --channels=" + c;
  }
  if (p == "aplay") {
    return "exec aplay -q -t raw -f S16_LE -r " + r + " -c " + c;
  }
  std::string s;
  for (size_t i = 0; i < p.size(); i++) {
    if (p[i] == '%' && i + 1 < p.size() && (p[i + 1] == 'r' || p[i + 1] == 'c')) {
      s += p[i + 1] == 'r' ? r : c;
      i++;
    } else {
      s += p[i];
    }
  }
  return s;
}

void live_dead(wav_t &w, const char *why) {
  if (!w.live.dead) {
    printf("i2s_wav: live: %s; the sound goes on into %s\n", why, w.file.c_str());
    fflush(stdout);
  }
  w.live.dead = true;
  if (w.live.fd >= 0) {
    close(w.live.fd);
    w.live.fd = -1;
  }
}

// the player, started on sh in a process group of its own, its stdin a
// pipe that does not block. Everything the child needs is made before the
// fork: between fork and exec it only calls async-signal-safe functions
void live_start(wav_t &w, uint32_t rate, int ch) {
  std::string cmd = player_cmd(rate, ch);
  if (cmd.empty()) {
    live_dead(w, "no player (ffplay, pacat or aplay; or I2S_WAV_PLAYER)");
    return;
  }
  // WSLg: its PulseAudio server, when the environment does not name it
  std::string run = cmd;
  if (getenv("PULSE_SERVER") == nullptr && access("/mnt/wslg/PulseServer", F_OK) == 0) {
    run = "PULSE_SERVER=unix:/mnt/wslg/PulseServer; export PULSE_SERVER; " + cmd;
  }
  int p[2];
  if (pipe2(p, O_CLOEXEC) != 0) {
    live_dead(w, "no pipe");
    return;
  }
  live_sigpipe(w.live, true);
  pid_t pid      = fork();
  if (pid < 0) {
    close(p[0]);
    close(p[1]);
    live_dead(w, "cannot start the player");
    return;
  }
  if (pid == 0) {
    setpgid(0, 0);
    signal(SIGPIPE, SIG_DFL);
    if (p[0] == 0) {
      fcntl(0, F_SETFD, 0);  // already stdin: keep it open across exec
    } else {
      dup2(p[0], 0);  // the copy is not close-on-exec; p[0] and p[1] are
    }
    execl("/bin/sh", "sh", "-c", run.c_str(), (char *)nullptr);
    _exit(127);
  }
  setpgid(pid, pid);  // also here: no race with the kill at the end
  close(p[0]);
  fcntl(p[1], F_SETFL, fcntl(p[1], F_GETFL) | O_NONBLOCK);
  w.live.fd  = p[1];
  w.live.pid = pid;
  w.live.ch  = ch;
  printf("i2s_wav: live: %s\n", cmd.c_str());
  fflush(stdout);
}

// as much of the queue as the pipe takes now
void live_drain(wav_t &w) {
  live_t &v = w.live;
  while (v.fd >= 0 && v.qpos < v.queue.size()) {
    ssize_t n = write(v.fd, v.queue.data() + v.qpos, v.queue.size() - v.qpos);
    if (n > 0) {
      v.qpos += (size_t)n;
    } else if (n < 0 && (errno == EAGAIN || errno == EWOULDBLOCK)) {
      break;
    } else if (!(n < 0 && errno == EINTR)) {
      live_dead(w, "the player is gone");
    }
  }
  if (v.qpos == v.queue.size() || v.qpos > (1u << 20)) {  // what was taken goes
    v.queue.erase(v.queue.begin(), v.queue.begin() + (long)v.qpos);
    v.qpos = 0;
  }
}

// the samples not sent yet, when a chunk is complete (or all: the end)
void live_feed(wav_t &w, bool all) {
  live_t  &v    = w.live;
  uint32_t rate = rate_of(w);
  if (!v.on || v.dead || rate == 0) {
    return;
  }
  size_t chunk = std::max<size_t>(1, (size_t)rate * v.ms / 1000);
  size_t n     = w.l.size() - v.sent;
  if (n == 0 || (!all && n < chunk)) {
    return;
  }
  if (v.pid < 0) {
    bool mono = true;  // the channels: as the first chunk has them
    for (size_t i = 0; i < w.l.size() && mono; i++) {
      mono = w.l[i] == w.r[i];
    }
    live_start(w, rate, mono ? 1 : 2);
    if (v.dead) {
      return;
    }
  }
  for (size_t i = v.sent; i < w.l.size(); i++) {
    for (int c = 0; c < v.ch; c++) {
      uint16_t s = (uint16_t)(c == 0 ? w.l[i] : w.r[i]);
      v.queue.push_back((uint8_t)s);
      v.queue.push_back((uint8_t)(s >> 8));
    }
  }
  v.sent = w.l.size();
  live_drain(w);
  double min = std::chrono::duration<double>(clk_t::now() - v.t0).count() / 60.0;
  printf("i2s_wav: live: %.2f s of sound, %.1f min simulated\n", (double)v.sent / rate, min);
  fflush(stdout);
}

// the end: the rest to the player and its stdin closed, then the time to
// play it, all within one deadline; then its process group is stopped
void live_end(wav_t &w) {
  live_t &v = w.live;
  if (!v.on) {
    return;
  }
  live_feed(w, true);
  uint32_t rate = rate_of(w);
  double   wait = 2.0 + (rate > 0 ? (double)w.l.size() / rate : 0.0);
  auto     end  = clk_t::now() + std::chrono::duration_cast<clk_t::duration>(
                                std::chrono::duration<double>(wait));
  while (v.fd >= 0 && v.qpos < v.queue.size() && clk_t::now() < end) {
    pollfd pf = {v.fd, POLLOUT, 0};
    poll(&pf, 1, 50);
    live_drain(w);
  }
  if (v.fd >= 0) {
    close(v.fd);
    v.fd = -1;
  }
  if (v.pid > 0) {
    int  st;
    bool termed = false;
    auto kill_at = end;
    while (waitpid(v.pid, &st, WNOHANG) == 0) {
      if (clk_t::now() > kill_at) {
        kill(-v.pid, termed ? SIGKILL : SIGTERM);
        if (termed) {
          waitpid(v.pid, &st, 0);
          break;
        }
        termed  = true;
        kill_at = clk_t::now() + std::chrono::seconds(1);
      }
      std::this_thread::sleep_for(std::chrono::milliseconds(50));
    }
    v.pid = -1;
  }
  live_sigpipe(v, false);
  v.on = false;
}

}  // namespace

extern "C" void *i2s_wav_open(const char *file, int play, int live, int live_ms) {
  wav_t *w   = new wav_t;
  w->file    = file;
  w->play    = play != 0;
  w->live.on = live != 0;
  w->live.ms = live_ms > 0 ? live_ms : 250;
  w->live.t0 = clk_t::now();
  return w;
}

// a word: the slot's bits, the last at bit 0; its first 16 are the sample
extern "C" int i2s_wav_word(void *h, int right, int word, int bits, int en, double t_ns) {
  wav_t   &w = *static_cast<wav_t *>(h);
  uint32_t u = (uint32_t)word;
  if (bits > 32) {
    bits = 32;
  }
  int16_t s = (int16_t)(bits >= 16 ? (u >> (bits - 16)) : (u << (16 - bits)));
  if (!right) {
    if (w.t_first < 0) {
      w.t_first = t_ns;
    }
    w.t_last = t_ns;
    w.n_left++;
    w.left      = s;
    w.have_left = true;
  } else if (w.have_left) {
    if (en) {
      w.l.push_back(w.left);
      w.r.push_back(s);
      if (w.live.on) {
        if (w.live.qpos < w.live.queue.size()) {
          live_drain(w);
        }
        live_feed(w, false);
      }
    }
    w.have_left = false;
  }
  return (int)w.l.size();
}

extern "C" void i2s_wav_close(void *h) {
  wav_t &w = *static_cast<wav_t *>(h);
  if (w.l.empty() || w.n_left < 2) {
    printf("i2s_wav: no sound, no %s\n", w.file.c_str());
    return;
  }
  uint32_t rate = rate_of(w);
  bool     mono = true;
  for (size_t i = 0; i < w.l.size() && mono; i++) {
    mono = w.l[i] == w.r[i];
  }
  int      ch    = mono ? 1 : 2;
  uint32_t bytes = (uint32_t)(w.l.size() * ch * 2);
  FILE    *f     = fopen(w.file.c_str(), "wb");
  if (f == nullptr) {
    printf("i2s_wav: cannot write %s\n", w.file.c_str());
    return;
  }
  fwrite("RIFF", 1, 4, f);
  put(f, 36 + bytes, 4);
  fwrite("WAVEfmt ", 1, 8, f);
  put(f, 16, 4);              // the fmt chunk's size
  put(f, 1, 2);               // PCM
  put(f, ch, 2);
  put(f, rate, 4);
  put(f, rate * ch * 2, 4);   // bytes a second
  put(f, ch * 2, 2);          // bytes a frame
  put(f, 16, 2);              // bits a sample
  fwrite("data", 1, 4, f);
  put(f, bytes, 4);
  for (size_t i = 0; i < w.l.size(); i++) {
    put(f, (uint16_t)w.l[i], 2);
    if (!mono) {
      put(f, (uint16_t)w.r[i], 2);
    }
  }
  fclose(f);
  printf("i2s_wav: %s: %zu samples, %u Hz, %s, %.3f s\n", w.file.c_str(), w.l.size(), rate,
         mono ? "mono" : "stereo", (double)w.l.size() / rate);
  fflush(stdout);
  if (w.play && !w.played && w.live.sent == 0) {
    w.played = true;
    std::string cmd = "command -v aplay > /dev/null && aplay -q '" + w.file + "'";
    if (system(cmd.c_str()) != 0) {
      printf("i2s_wav: not played (no aplay, or no sound device)\n");
    }
  }
}

// LIVE: the end of the simulation (final): the player gets the rest
extern "C" void i2s_wav_end(void *h) {
  live_end(*static_cast<wav_t *>(h));
}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
