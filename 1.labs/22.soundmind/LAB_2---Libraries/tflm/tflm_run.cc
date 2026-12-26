// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 22, part 2: TFLite Micro behind four C functions, for the firmware
// (4.sw/examples/composer_tflm.c, voice_tflm.c). The model's only op is
// FULLY_CONNECTED (its ReLU fused), so the resolver holds one kernel.
//
// eduSOC's start-up code runs no C++ constructors: the interpreter is
// built in place, in tflm_init(). And no heap: TFLite Micro takes its
// memory from the arena it is given.
//==========================================================================

#include <new>

#include "tensorflow/lite/micro/debug_log.h"
#include "tensorflow/lite/micro/micro_interpreter.h"
#include "tensorflow/lite/micro/micro_mutable_op_resolver.h"

#include "tflm_run.h"

namespace {
using Resolver = tflite::MicroMutableOpResolver<1>;
alignas(Resolver) unsigned char resolver_mem[sizeof(Resolver)];
alignas(tflite::MicroInterpreter) unsigned char interp_mem[sizeof(tflite::MicroInterpreter)];
tflite::MicroInterpreter *interp;
}  // namespace

extern "C" int tflm_init(const void *model, uint8_t *arena, uint32_t arena_bytes) {
  Resolver *r = new (resolver_mem) Resolver();
  if (r->AddFullyConnected() != kTfLiteOk) {
    return 1;
  }
  interp = new (interp_mem)
      tflite::MicroInterpreter(tflite::GetModel(model), *r, arena, arena_bytes);
  return interp->AllocateTensors() == kTfLiteOk ? 0 : 2;
}

extern "C" int8_t *tflm_input(void) { return interp->input(0)->data.int8; }

extern "C" int8_t *tflm_output(void) { return interp->output(0)->data.int8; }

extern "C" int tflm_invoke(void) { return interp->Invoke() == kTfLiteOk ? 0 : 1; }

extern "C" uint32_t tflm_arena_used(void) { return interp->arena_used_bytes(); }

// No console for TFLite Micro's messages: its error strings are left out
// of the build (TF_LITE_STRIP_ERROR_STRINGS)
extern "C" void DebugLog(const char *, va_list) {}

extern "C" int DebugVsnprintf(char *, size_t, const char *, va_list) { return 0; }

// What a C++ program expects from its run time, without one. The model is
// never deleted, so these are never called
extern "C" void __cxa_pure_virtual() {
  for (;;) {
  }
}
void operator delete(void *) noexcept {}
void operator delete(void *, unsigned int) noexcept {}

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
