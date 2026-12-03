; RUN: opt -passes=loop-unroll-full -S < %s | FileCheck %s

target datalayout = "E-p:256:256-i256:256:256-S256-a:256:256"
target triple = "evm-unknown-unknown"

declare i256 @llvm.evm.memoryguard(i256 immarg)
declare void @llvm.evm.revert(ptr addrspace(1), i256)

; A loop over a heap address built on memoryguard unrolls as it does over a
; constant address.

; CHECK-LABEL: @copy(
; CHECK-NOT: phi
; CHECK: store i256 %v, ptr addrspace(1) %p
; CHECK: store i256 %v.1, ptr addrspace(1) %p.1
define void @copy() {
entry:
  %heap = call i256 @llvm.evm.memoryguard(i256 128)
  %base = add nuw nsw i256 %heap, 64
  br label %loop

loop:
  %i = phi i256 [ 0, %entry ], [ %next, %loop ]
  %off = shl nuw nsw i256 %i, 5
  %addr = add nuw nsw i256 %off, %base
  %slot = inttoptr i256 %i to ptr addrspace(5)
  %v = load i256, ptr addrspace(5) %slot
  %p = inttoptr i256 %addr to ptr addrspace(1)
  store i256 %v, ptr addrspace(1) %p
  %next = add nuw nsw i256 %i, 1
  %again = icmp eq i256 %i, 0
  br i1 %again, label %loop, label %exit

exit:
  ret void
}

; Each iteration adds a constant to memoryguard, one HEAP_CONST in codegen.

; CHECK-LABEL: @copy_to_storage(
; CHECK-NOT: phi
; CHECK: ret void
define void @copy_to_storage() {
entry:
  %heap = call i256 @llvm.evm.memoryguard(i256 128)
  br label %loop

loop:
  %i = phi i256 [ 0, %entry ], [ %next, %loop ]
  %off = shl nuw nsw i256 %i, 5
  %addr = add nuw nsw i256 %off, %heap
  %p = inttoptr i256 %addr to ptr addrspace(1)
  %v = load i256, ptr addrspace(1) %p
  %byte = and i256 %v, 255
  %index = add nuw nsw i256 %i, 2
  %slot = inttoptr i256 %index to ptr addrspace(5)
  store i256 %byte, ptr addrspace(5) %slot
  %next = add nuw nsw i256 %i, 1
  %again = icmp ult i256 %i, 3
  br i1 %again, label %loop, label %exit

exit:
  ret void
}

; The heap addresses are phis that start at memoryguard.

; CHECK-LABEL: @copy_through_phis(
; CHECK-NOT: phi
; CHECK: ret void
define void @copy_through_phis() {
entry:
  %heap = call i256 @llvm.evm.memoryguard(i256 128)
  %dst = add nuw nsw i256 %heap, 128
  br label %loop

loop:
  %src = phi i256 [ %heap, %entry ], [ %src.next, %loop ]
  %out = phi i256 [ %dst, %entry ], [ %out.next, %loop ]
  %i = phi i256 [ 0, %entry ], [ %next, %loop ]
  %src.next = add nuw nsw i256 %src, 32
  %p = inttoptr i256 %src.next to ptr addrspace(1)
  %v = load i256, ptr addrspace(1) %p
  %high = and i256 %v, -18446744073709551616
  %q = inttoptr i256 %out to ptr addrspace(1)
  store i256 %high, ptr addrspace(1) %q
  %out.next = add nuw nsw i256 %out, 32
  %next = add nuw nsw i256 %i, 1
  %again = icmp eq i256 %i, 0
  br i1 %again, label %loop, label %exit

exit:
  ret void
}

; A range check that reverts is a second exit, and the trip count comes from
; the latch.

; CHECK-LABEL: @copy_checked(
; CHECK-NOT: phi
; CHECK: ret void
define void @copy_checked() {
entry:
  %heap = call i256 @llvm.evm.memoryguard(i256 128)
  br label %loop

loop:
  %src = phi i256 [ 4, %entry ], [ %src.next, %store ]
  %dst = phi i256 [ %heap, %entry ], [ %dst.next, %store ]
  %i = phi i256 [ 0, %entry ], [ %next, %store ]
  %p = inttoptr i256 %src to ptr addrspace(2)
  %v = load i256, ptr addrspace(2) %p
  %valid = icmp ult i256 %v, 1461501637330902918203684832716283019655932542976
  br i1 %valid, label %store, label %invalid

store:
  %q = inttoptr i256 %dst to ptr addrspace(1)
  store i256 %v, ptr addrspace(1) %q
  %dst.next = add nuw nsw i256 %dst, 32
  %src.next = add nuw nsw i256 %src, 32
  %next = add nuw nsw i256 %i, 1
  %again = icmp ult i256 %i, 2
  br i1 %again, label %loop, label %exit

invalid:
  call void @llvm.evm.revert(ptr addrspace(1) null, i256 0)
  unreachable

exit:
  ret void
}
