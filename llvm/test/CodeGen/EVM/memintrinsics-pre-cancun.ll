; RUN: llc < %s | FileCheck %s
; RUN: llc -mattr=+shanghai < %s | FileCheck %s

; Pre-Cancun targets have no MCOPY, so a heap-to-heap transfer expands into a
; word loop before instruction selection.

target datalayout = "E-p:256:256-i256:256:256-S256-a:256:256"
target triple = "evm"

declare void @llvm.memmove.p1.p1.i256(ptr addrspace(1), ptr addrspace(1), i256, i1)
declare void @llvm.memcpy.p1.p1.i256(ptr addrspace(1), ptr addrspace(1), i256, i1)

define void @move_runtime_len(ptr addrspace(1) %dst, ptr addrspace(1) %src, i256 %len) nounwind {
; CHECK-LABEL: move_runtime_len:
; CHECK-NOT: MCOPY
; CHECK: MLOAD
; CHECK: MSTORE
; CHECK-NOT: MCOPY
  call void @llvm.memmove.p1.p1.i256(ptr addrspace(1) %dst, ptr addrspace(1) %src, i256 %len, i1 false)
  ret void
}

define void @copy_const_len(ptr addrspace(1) %dst, ptr addrspace(1) %src) nounwind {
; CHECK-LABEL: copy_const_len:
; CHECK-NOT: MCOPY
; CHECK: MLOAD
; CHECK: MSTORE
; CHECK-NOT: MCOPY
  call void @llvm.memcpy.p1.p1.i256(ptr addrspace(1) %dst, ptr addrspace(1) %src, i256 77, i1 false)
  ret void
}
