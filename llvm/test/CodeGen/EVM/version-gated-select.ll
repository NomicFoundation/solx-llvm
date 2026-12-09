; RUN: not --crash llc < %s 2>&1 | FileCheck %s

; A version-gated instruction does not select below its EVM version: a gap in
; the frontend gating is a loud failure, never a silent miscompilation.

target datalayout = "E-p:256:256-i256:256:256-S256-a:256:256"
target triple = "evm"

define void @tstore(ptr addrspace(6) %key, i256 %val) nounwind {
; CHECK: Cannot select
  store i256 %val, ptr addrspace(6) %key, align 32
  ret void
}
