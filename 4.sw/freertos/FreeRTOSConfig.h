// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause

//==========================================================================
// FreeRTOS on eduSOC: the kernel's settings, the smallest that still
// give tasks, a queue, a delay and preemption by the tick.
//
//   - the tick: eduSOC's machine timer (csr.mtimer, PLUS_RTOS). mtime
//     counts microseconds, so the "CPU clock" the kernel divides by the
//     tick rate is mtime's 1 MHz, not the CPU's 108 MHz
//   - memory: static only. The application gives each task its stack and
//     TCB as arrays, so the linker counts them in .bss and a program that
//     does not fit fails to build. No heap, no malloc: no heap code, no
//     heap to size, nothing to run out of at run time
//   - the interrupt stack: main's, at the top of DMEM (link.lds gives
//     __freertos_irq_stack_top); main never runs again once the scheduler
//     starts
//   - left out: queues, software timers, mutexes, event groups, stream
//     buffers, the heap, stack overflow checks, statistics. Each costs code
//     or DMEM; switch one on here when a program needs it
//
// RTOS_FULL=1 (6.build/Makefile, for freertos_full.c): queues, mutexes,
// software timers, the heap (heap_4) and the stack overflow check on, to
// measure what they cost (lab 9)
//==========================================================================

#ifndef FREERTOS_CONFIG_H
#define FREERTOS_CONFIG_H

#ifndef RTOS_FULL
#define RTOS_FULL 0
#endif

// the tick: mtime at 1 MHz, one tick per millisecond
#define configCPU_CLOCK_HZ          1000000
#define configTICK_RATE_HZ          1000
#define configMTIME_BASE_ADDRESS    0x20000C00  // csr.mtimer.mtime_lo, _hi
#define configMTIMECMP_BASE_ADDRESS 0x20000C08  // csr.mtimer.mtimecmp_lo, _hi

// the scheduler: preemptive; tasks of one priority take turns each tick
#define configUSE_PREEMPTION                    1
#define configUSE_TIME_SLICING                  1
#define configUSE_PORT_OPTIMISED_TASK_SELECTION 0  // the C loop: eduBOS5 has no clz
#define configMAX_PRIORITIES                    4
#define configIDLE_SHOULD_YIELD                 1
#define configTICK_TYPE_WIDTH_IN_BITS           TICK_TYPE_WIDTH_32_BITS
#define configNUMBER_OF_CORES                   1

// tasks: stacks in words. The idle task only loops: it uses 33 words (the
// bench measures it), 31 of them the context a switch saves
#define configMINIMAL_STACK_SIZE 48
#define configMAX_TASK_NAME_LEN  6
#define configSTACK_DEPTH_TYPE   uint16_t
#define configUSE_MINI_LIST_ITEM 1

// memory: static only (above); the kernel has the idle task's TCB and
// stack (and the timer task's). RTOS_FULL: heap_4 too, a small heap
#define configSUPPORT_STATIC_ALLOCATION     1
#define configSUPPORT_DYNAMIC_ALLOCATION    RTOS_FULL
#define configKERNEL_PROVIDED_STATIC_MEMORY 1
#define configTOTAL_HEAP_SIZE               256

// what the programs use: notifications, delays. RTOS_FULL: queues,
// mutexes, software timers (their task at the top priority)
#define configUSE_TASK_NOTIFICATIONS            1
#define configTASK_NOTIFICATION_ARRAY_ENTRIES   1
#define configUSE_TIMERS                        RTOS_FULL
#define configTIMER_TASK_PRIORITY               (configMAX_PRIORITIES - 1)
#define configTIMER_TASK_STACK_DEPTH            96
#define configTIMER_QUEUE_LENGTH                2
#define configUSE_MUTEXES                       RTOS_FULL
#define configUSE_RECURSIVE_MUTEXES             0
#define configUSE_COUNTING_SEMAPHORES           0
#define configUSE_QUEUE_SETS                    0
#define configUSE_EVENT_GROUPS                  0
#define configUSE_STREAM_BUFFERS                0
#define configUSE_CO_ROUTINES                   0
#define configQUEUE_REGISTRY_SIZE               0
#define configNUM_THREAD_LOCAL_STORAGE_POINTERS 0
#define configUSE_NEWLIB_REENTRANT              0
#define configENABLE_BACKWARD_COMPATIBILITY     0

// hooks, checks, statistics: none
#define configUSE_IDLE_HOOK                  0
#define configUSE_TICK_HOOK                  0
#define configCHECK_FOR_STACK_OVERFLOW       (RTOS_FULL * 2)
#define configUSE_TRACE_FACILITY             0
#define configGENERATE_RUN_TIME_STATS        0
#define configUSE_STATS_FORMATTING_FUNCTIONS 0

// a broken promise to the kernel stops the CPU: eduBOS5 halts on ebreak,
// and the bench (or the debugger) sees where
#define configASSERT(x)         \
  if ((x) == 0) {               \
    __asm__ volatile("ebreak"); \
  }

// the API functions the programs call, beyond the basic ones
#define INCLUDE_vTaskDelay                     1
#define INCLUDE_xTaskDelayUntil                1
#define INCLUDE_vTaskPrioritySet               RTOS_FULL
#define INCLUDE_uxTaskPriorityGet              0
#define INCLUDE_vTaskDelete                    0
#define INCLUDE_vTaskSuspend                   0
#define INCLUDE_xTaskGetSchedulerState         0
#define INCLUDE_xTaskGetCurrentTaskHandle      0
#define INCLUDE_uxTaskGetStackHighWaterMark    1  // the stacks, measured
#define INCLUDE_xTaskGetIdleTaskHandle         1
#define INCLUDE_xTimerGetTimerDaemonTaskHandle RTOS_FULL

#endif  // FREERTOS_CONFIG_H

// -----------------------------------------------------------------------------
// Project:     eduSOC
// Description: eduBOS5 SoC for teaching, on the Sipeed Tang Nano 20K
// -----------------------------------------------------------------------------
