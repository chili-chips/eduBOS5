// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// Lab 22, step 5: TFLite Micro's FULLY_CONNECTED kernel on step 4's mac4.
// It takes the place of the reference kernel's file, fully_connected.cc,
// as Arm's CMSIS-NN and Cadence's Xtensa kernels do (build.sh KERNELS=).
// The rest of TFLite Micro stays: the interpreter, the model, the arena.
//
// int8 inputs and weights only: our two models have nothing else.
//
// The math is the reference kernel's, regrouped so the inner loop is a
// plain dot product of int8, which mac4 does 4 at a time:
//   acc = bias + sum w * (x + in_off)
//       = (bias + in_off * sum w) + sum w * x
// The part in brackets does not change with the input: Prepare works it
// out once per row (CMSIS-NN calls it the kernel sums). Then the scale,
// the output zero point and the clamp, as the reference does.
//==========================================================================

#include "mac_cfu.h"
#include "tensorflow/lite/micro/kernels/fully_connected.h"
#include "tensorflow/lite/micro/kernels/internal/common.h"
#include "tensorflow/lite/micro/kernels/kernel_util.h"
#include "tensorflow/lite/micro/micro_context.h"

namespace tflite {
namespace micro {
namespace {

struct OpData {
  OpDataFullyConnected fc;    // the reference kernel's: scales, zero points, clamp
  int32_t             *base;  // a row's bias + in_off * sum w
};

void *Init(TfLiteContext *context, const char *, size_t) {
  return context->AllocatePersistentBuffer(context, sizeof(OpData));
}

TfLiteStatus Prepare(TfLiteContext *context, TfLiteNode *node) {
  MicroContext *mc     = GetMicroContext(context);
  auto         *data   = static_cast<OpData *>(node->user_data);
  const auto   *params = static_cast<const TfLiteFullyConnectedParams *>(node->builtin_data);

  TfLiteTensor *input  = mc->AllocateTempInputTensor(node, kFullyConnectedInputTensor);
  TfLiteTensor *filter = mc->AllocateTempInputTensor(node, kFullyConnectedWeightsTensor);
  TfLiteTensor *bias   = mc->AllocateTempInputTensor(node, kFullyConnectedBiasTensor);
  TfLiteTensor *output = mc->AllocateTempOutputTensor(node, kFullyConnectedOutputTensor);
  TF_LITE_ENSURE(context, input != nullptr && filter != nullptr && output != nullptr);
  TF_LITE_ENSURE(context, input->type == kTfLiteInt8 && filter->type == kTfLiteInt8);
  TF_LITE_ENSURE_TYPES_EQ(context, input->type, output->type);
  TF_LITE_ENSURE_OK(context, CalculateOpDataFullyConnected(context, params->activation, input->type,
                                                           input, filter, bias, output, &data->fc));
  TF_LITE_ENSURE_EQ(context, data->fc.filter_zero_point, 0);  // symmetric weights

  // the kernel sums: the weights are constants, known now
  const int rows  = filter->dims->data[filter->dims->size - 2];
  const int depth = filter->dims->data[filter->dims->size - 1];
  data->base      = static_cast<int32_t *>(context->AllocatePersistentBuffer(context, rows * 4));
  const int32_t in_off = -data->fc.input_zero_point;
  for (int r = 0; r < rows; r++) {
    int32_t s = 0;
    for (int d = 0; d < depth; d++) {
      s += filter->data.int8[r * depth + d];
    }
    data->base[r] = (bias != nullptr ? bias->data.i32[r] : 0) + in_off * s;
  }

  mc->DeallocateTempTfLiteTensor(input);
  mc->DeallocateTempTfLiteTensor(filter);
  if (bias != nullptr) {
    mc->DeallocateTempTfLiteTensor(bias);
  }
  mc->DeallocateTempTfLiteTensor(output);
  return kTfLiteOk;
}

// sum w * x over a row: mac4 when both are word-aligned, else 1 at a time
int32_t Dot(const int8_t *w, const int8_t *x, int depth) {
  if ((((uintptr_t)w | (uintptr_t)x | (uintptr_t)depth) & 3u) == 0) {
    return mac_row(w, x, (uint32_t)depth / 4u);
  }
  int32_t s = 0;
  for (int d = 0; d < depth; d++) {
    s += w[d] * x[d];
  }
  return s;
}

TfLiteStatus Eval(TfLiteContext *context, TfLiteNode *node) {
  const auto &data   = *static_cast<const OpData *>(node->user_data);
  const auto *input  = GetEvalInput(context, node, kFullyConnectedInputTensor);
  const auto *filter = GetEvalInput(context, node, kFullyConnectedWeightsTensor);
  auto       *output = GetEvalOutput(context, node, kFullyConnectedOutputTensor);

  const RuntimeShape fs    = GetTensorShape(filter);
  const RuntimeShape os    = GetTensorShape(output);
  const int          depth = fs.Dims(fs.DimensionsCount() - 1);
  const int          rows  = os.Dims(os.DimensionsCount() - 1);
  const int          batch = FlatSizeSkipDim(os, os.DimensionsCount() - 1);
  const int8_t      *w     = GetTensorData<int8_t>(filter);
  const int8_t      *x     = GetTensorData<int8_t>(input);
  int8_t            *y     = GetTensorData<int8_t>(output);

  for (int b = 0; b < batch; b++, x += depth, y += rows) {
    for (int r = 0; r < rows; r++) {
      const int32_t mul   = data.fc.is_per_channel ? data.fc.per_channel_output_multiplier[r]
                                                   : data.fc.output_multiplier;
      const int     shift = data.fc.is_per_channel ? data.fc.per_channel_output_shift[r]
                                                   : data.fc.output_shift;
      int32_t       acc   = data.base[r] + Dot(w + r * depth, x, depth);
      acc  = MultiplyByQuantizedMultiplier(acc, mul, shift) + data.fc.output_zero_point;
      acc  = acc < data.fc.output_activation_min ? data.fc.output_activation_min : acc;
      acc  = acc > data.fc.output_activation_max ? data.fc.output_activation_max : acc;
      y[r] = (int8_t)acc;
    }
  }
  return kTfLiteOk;
}

}  // namespace

TFLMRegistration Register_FULLY_CONNECTED() {
  return RegisterOp(Init, Prepare, Eval);
}

}  // namespace micro
}  // namespace tflite

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
