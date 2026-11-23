//===-- EVMDiagnosticInfo.h - EVM diagnostics C interface -------*- C++ -*-===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//
//
// This header declares the C interface to the diagnostics of the EVM backend:
//  - 'LLVMGetEVMSpillAreaSize'
//    Reads the size of the spill area from its diagnostic
//
//  - 'LLVMContextSetEVMSpillAreaHandler'
//    Passes the spill area diagnostic of a context to the front end
//
//===----------------------------------------------------------------------===//

#ifndef LLVM_C_EVMDIAGNOSTICINFO_H
#define LLVM_C_EVMDIAGNOSTICINFO_H

#include "llvm-c/Core.h"
#include "llvm-c/ExternC.h"
#include "llvm-c/Types.h"
#include "llvm-c/Visibility.h"

LLVM_C_EXTERN_C_BEGIN

/**
 * Return whether the DiagnosticInfo reports the size of the spill area of an
 * EVM module, and store that size in \p Size if it does.
 *
 * @see DiagnosticInfoEVMSpillArea
 */
LLVM_C_ABI LLVMBool LLVMGetEVMSpillAreaSize(LLVMDiagnosticInfoRef DI,
                                            uint64_t *Size);

/**
 * Set the diagnostic handler of this context to one that passes only the
 * spill area of an EVM module to \p Handler and leaves every other diagnostic
 * to the context, which exits on an error. LLVMContextSetDiagnosticHandler
 * called afterwards on the same context only changes the context this handler
 * passes to \p Handler.
 *
 * @see DiagnosticInfoEVMSpillArea
 */
LLVM_C_ABI void LLVMContextSetEVMSpillAreaHandler(LLVMContextRef C,
                                                  LLVMDiagnosticHandler Handler,
                                                  void *DiagnosticContext);

LLVM_C_EXTERN_C_END

#endif // LLVM_C_EVMDIAGNOSTICINFO_H
