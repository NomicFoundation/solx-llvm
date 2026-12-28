; RUN: llc -O3 < %s | FileCheck %s

target datalayout = "E-p:256:256-i256:256:256-S256-a:256:256"
target triple = "evm"

declare i256 @llvm.evm.caller()

; A mask to 20 bytes folds on an address the call bounds to 20 bytes.
define i256 @ranged() {
; CHECK-LABEL: ranged:
; CHECK:         CALLER
; CHECK-NOT:     AND
; CHECK:         JUMP
  %caller = call range(i256 0, 1461501637330902918203684832716283019655932542976) i256 @llvm.evm.caller()
  %masked = and i256 %caller, 1461501637330902918203684832716283019655932542975
  ret i256 %masked
}

; Without the bound, the mask stays.
define i256 @unranged() {
; CHECK-LABEL: unranged:
; CHECK:         CALLER
; CHECK:         AND
  %caller = call i256 @llvm.evm.caller()
  %masked = and i256 %caller, 1461501637330902918203684832716283019655932542975
  ret i256 %masked
}
