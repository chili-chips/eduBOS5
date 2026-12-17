// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 19, bench: Nuked-OPL3, the golden model, as DPI-C functions.
//
// The bench plays every register write the RTL takes into Nuked-OPL3 too,
// and at each RTL sample it makes one Nuked sample (OPL3_Generate4Ch: the
// four outputs A, B, C, D). Both streams are kept; ref_close() compares
// them, section by section:
//   - left: the RTL's against Nuked's A, right: against B (OPL3_Generate,
//     a Sound Blaster's two outputs). Nuked makes A and C one sample
//     after B and D (its slot order). Upstream's RTL is one sample behind
//     (LAB_1, LAB_2: LAG_L 0, LAG_R -1). From LAB_3 on, the key-on fix
//     makes it LAG_L 1, LAG_R 0 (measured)
//   - also against A + C and B + D, clipped: the four outputs summed, as
//     opl3_fpga does
// It prints a table, the first mismatch of each section, and writes
// <out>.csv (all samples) when asked. With a baseline file (section,
// samples, mismatches, first mismatch, one line each) it returns the
// number of sections that differ: 0 is a pass. A shorter run (JanusHDL)
// passes when the sections it ran to the end match exactly, and the one
// it stopped in has its first mismatch where the baseline has it.
// Without a baseline, it writes <out>.baseline to start one.
//==========================================================================

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

#include "nuked-opl3/opl3.c"

namespace {

struct Sample {
  int16_t l, r;     // the RTL
  int16_t n[4];     // Nuked: A, B, C, D
  int     section;
};

opl3_chip                chip;
std::vector<Sample>      all;
std::vector<std::string> names;
std::vector<int>         mark_at;  // the first sample of each section
int                      section = 0;
int                      lag[2] = {0, 0};  // left (A, C), right (B, D)
std::string              base_file, out_file;
bool                     csv = false;

int16_t clip(int v) { return v > 32767 ? 32767 : (v < -32768 ? -32768 : v); }

}  // namespace

extern "C" {

// sections: "<n> <name>" lines; baseline: may be ""; out: a file name
// without extension
int ref_open(const char* sections, const char* baseline, const char* out, int lag_l,
             int lag_r, int write_csv) {
  OPL3_Reset(&chip, 49716);
  lag[0]    = lag_l;
  lag[1]    = lag_r;
  base_file = baseline;
  out_file  = out;
  csv       = write_csv != 0;
  FILE* f   = fopen(sections, "r");
  if (!f) {
    printf("ERROR: opl3_ref: cannot read %s\n", sections);
    return 1;
  }
  int  n;
  char name[64];
  while (fscanf(f, "%d %63s", &n, name) == 2) {
    names.resize(n + 1);
    names[n] = name;
  }
  fclose(f);
  mark_at.assign(names.size(), -1);
  return 0;
}

void ref_write(int reg, int data) {
  OPL3_WriteReg(&chip, (uint16_t)reg, (uint8_t)data);
}

void ref_mark(int id) {
  if (id >= 0 && id < (int)names.size()) {
    section     = id;
    mark_at[id] = (int)all.size();
  }
}

void ref_sample(int l, int r) {
  Sample s;
  s.l = (int16_t)l;
  s.r = (int16_t)r;
  OPL3_Generate4Ch(&chip, s.n);
  s.section = section;
  all.push_back(s);
}

int ref_close(int complete) {
  int n = (int)all.size();
  // the RTL's sample k against Nuked's k + lag
  auto ref = [&](int k, int ch, bool four) -> int {
    int j = k + lag[ch];
    if (j < 0 || j >= n) return 0;
    const int16_t* v = all[j].n;
    return four ? clip(v[ch] + v[ch + 2]) : v[ch];
  };

  // the lag that fits best, each side, for the record
  printf("opl3_ref: %d samples; mismatches by lag, left against A, right against B:\n", n);
  for (int d = -3; d <= 3; d++) {
    long bad[2] = {0, 0};
    for (int k = 3; k + 3 < n; k++) {
      bad[0] += all[k].l != all[k + d].n[0];
      bad[1] += all[k].r != all[k + d].n[1];
    }
    printf("  lag %+d: %8ld%s %8ld%s\n", d, bad[0], d == lag[0] ? " (used)" : "       ", bad[1],
           d == lag[1] ? " (used)" : "");
  }

  struct Row {
    int  samples = 0, bad = 0, bad4 = 0, first = -1, maxd = 0;
    char ch = '-';
    int  rtl = 0, want = 0;
  };
  std::vector<Row> rows(names.size());
  FILE*            f = nullptr;
  if (csv) {
    f = fopen((out_file + ".csv").c_str(), "w");
    if (f) fprintf(f, "n,section,rtl_l,rtl_r,a,b,c,d\n");
  }
  for (int k = 0; k < n; k++) {
    Row& w = rows[all[k].section];
    w.samples++;
    bool bad = false, bad4 = false;
    for (int ch = 0; ch < 2; ch++) {
      int rtl = ch ? all[k].r : all[k].l;
      int a   = ref(k, ch, false);
      if (rtl != a) {
        bad = true;
        int d = abs(rtl - a);
        if (d > w.maxd) w.maxd = d;
        if (w.first < 0) {
          w.first = k;
          w.ch    = ch ? 'R' : 'L';
          w.rtl   = rtl;
          w.want  = a;
        }
      }
      if (rtl != ref(k, ch, true)) bad4 = true;
    }
    w.bad += bad;
    w.bad4 += bad4;
    if (f) {
      const int16_t* v = all[k].n;
      fprintf(f, "%d,%d,%d,%d,%d,%d,%d,%d\n", k, all[k].section, all[k].l, all[k].r, v[0], v[1],
              v[2], v[3]);
    }
  }
  if (f) fclose(f);

  printf("\n%-12s %8s %8s %8s  %-28s %8s\n", "section", "samples", "differ", "max |d|",
         "first difference", "vs A+C");
  std::string table;
  for (size_t i = 0; i < names.size(); i++) {
    Row&  w = rows[i];
    char  first[64] = "-";
    char  line[160];
    if (w.first >= 0) {
      snprintf(first, sizeof first, "%d %c: %d, want %d", w.first, w.ch, w.rtl, w.want);
    }
    printf("%-12s %8d %8d %8d  %-28s %8d\n", names[i].c_str(), w.samples, w.bad, w.maxd, first,
           w.bad4);
    snprintf(line, sizeof line, "%s %d %d %d\n", names[i].c_str(), w.samples, w.bad, w.first);
    table += line;
  }

  if (base_file.empty()) {
    FILE* b = fopen((out_file + ".baseline").c_str(), "w");
    if (b) {
      fputs(table.c_str(), b);
      fclose(b);
    }
    printf("opl3_ref: no baseline; this run's in %s.baseline\n", out_file.c_str());
    return 0;
  }
  FILE* b = fopen(base_file.c_str(), "r");
  if (!b) {
    printf("ERROR: opl3_ref: cannot read %s\n", base_file.c_str());
    return 1;
  }
  // a whole run: every line as in the baseline. A part (complete 0): the
  // sections it ran to the end too; the one it stopped in has its first
  // mismatch where the baseline has it, or none if the baseline's comes later
  size_t last = 0;  // the section the run stopped in
  for (size_t i = 0; i < names.size(); i++) {
    if (rows[i].samples > 0) last = i;
  }
  int differ = 0;
  char buf[256];
  while (fgets(buf, sizeof buf, b)) {
    char name[64];
    int  samples, bad, first;
    if (buf[0] == '#' || sscanf(buf, "%63s %d %d %d", name, &samples, &bad, &first) != 4) {
      continue;
    }
    for (size_t i = 0; i < names.size(); i++) {
      if (names[i] != name) continue;
      Row& w   = rows[i];
      bool ok  = true;
      if (complete || i < last) {
        ok = (w.samples == samples) && (w.bad == bad) && (w.first == first);
      }
      else if (w.samples > 0) {
        ok = (first >= 0 && first < n) ? (w.first == first) : (w.first < 0);
      }
      if (!ok) {
        printf("ERROR: opl3_ref: %s: %d samples, %d differ, the first at %d; the baseline: "
               "%d, %d, %d\n", name, w.samples, w.bad, w.first, samples, bad, first);
        differ++;
      }
    }
  }
  fclose(b);
  if (differ == 0) {
    printf("opl3_ref: as the baseline (%s)%s\n", base_file.c_str(),
           complete ? "" : ", so far as it ran");
  }
  return differ;
}

// One operator output, as Nuked makes it: waveform ws, phase (10 bits),
// envelope (an attenuation). For a bench of the tables alone (lab 19, part 4)
int ref_wave(int ws, int phase, int env) {
  return envelope_sin[ws & 7](uint16_t(phase), uint16_t(env));
}

}  // extern "C"
