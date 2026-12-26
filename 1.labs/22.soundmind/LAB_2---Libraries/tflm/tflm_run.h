// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

// Lab 22, part 2: TFLite Micro from C (tflm_run.cc).

#ifndef TFLM_RUN_H
#define TFLM_RUN_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

int      tflm_init(const void *model, uint8_t *arena, uint32_t arena_bytes);  // 0: ready
int8_t  *tflm_input(void);       // the input tensor, int8
int8_t  *tflm_output(void);      // the output tensor, int8
int      tflm_invoke(void);      // 0: done
uint32_t tflm_arena_used(void);  // bytes of the arena it took

#ifdef __cplusplus
}
#endif

#endif  // TFLM_RUN_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
