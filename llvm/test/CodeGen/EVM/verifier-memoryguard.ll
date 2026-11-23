; RUN: not opt -passes=evm-verifier -disable-output %s 2>&1 | FileCheck %s

target datalayout = "E-p:256:256-i256:256:256-S256-a:256:256"
target triple = "evm"

declare i256 @llvm.evm.memoryguard(i256 immarg)

; The frames start at the flag's size, so every memoryguard must have it.

; CHECK-NOT: %matches
; CHECK: EVM memoryguard size must equal the evm-memoryguard-size flag
; CHECK-NEXT: %differs = call i256 @llvm.evm.memoryguard(i256 160)
define void @sizes() {
  %matches = call i256 @llvm.evm.memoryguard(i256 128)
  %differs = call i256 @llvm.evm.memoryguard(i256 160)
  ret void
}

!llvm.module.flags = !{!0}
!0 = !{i32 1, !"evm-memoryguard-size", i256 128}
