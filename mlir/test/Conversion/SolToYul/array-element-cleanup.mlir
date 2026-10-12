// RUN: mlir-opt %s --convert-sol-to-yul | FileCheck %s

// Array elements are read and written as their own type on copy.

// CHECK-LABEL: yul.func @__sol.copy_array.storage.storage.array$_dyn_si136_$_Storage_$.array$_dyn_si136_$_Storage_$
// CHECK:         yul.for
// CHECK:           %[[V:.*]] = yul.sload
// CHECK-NEXT:      %[[M:.*]] = yul.constant 87112285931760246646623899502532662132735
// CHECK-NEXT:      %[[F:.*]] = yul.and %[[V]], %[[M]]
// CHECK-NEXT:      yul.sstore %{{.*}}, %[[F]]

// CHECK-LABEL: yul.func @__sol.copy_array.memory.storage.array$_dyn_i1_$_Memory_$.array$_dyn_i1_$_Storage_$
// CHECK:         yul.for
// CHECK:           yul.for
// CHECK:             %[[V:.*]] = yul.mload
// CHECK-NEXT:        %[[C0:.*]] = yul.constant 0
// CHECK-NEXT:        %[[B:.*]] = yul.cmp ne, %[[V]], %[[C0]]
// CHECK-NEXT:        %[[M:.*]] = yul.constant 255
// CHECK-NEXT:        yul.and %[[B]], %[[M]]

// CHECK-LABEL: yul.func @__sol.clone_array.storage.memory.array$_dyn_enum$_2_$_$_Storage_$
// CHECK:         yul.for
// CHECK:           yul.for
// CHECK:             %[[M:.*]] = yul.constant 255
// CHECK-NEXT:        %[[V:.*]] = yul.and %{{.*}}, %[[M]]
// CHECK-NEXT:        %[[C2:.*]] = yul.constant 2
// CHECK-NEXT:        %[[BAD:.*]] = yul.cmp ugt, %[[V]], %[[C2]]
// CHECK-NEXT:        yul.if %[[BAD]]
// CHECK:               yul.func_call @__sol.panic
// CHECK:             yul.mstore %{{.*}}, %[[V]]

// CHECK-LABEL: yul.func @load_bool
// CHECK:         %[[M:.*]] = yul.constant 255
// CHECK-NEXT:    %[[V:.*]] = yul.and %{{.*}}, %[[M]]
// CHECK-NEXT:    yul.func_return %[[V]]

#Contract = #sol<ContractKind Contract>
#NonPayable = #sol<StateMutability NonPayable>
module {
  sol.contract @C {
    sol.state_var @b slot 0 offset 0 : i1
    sol.state_var @es slot 1 offset 0 : !sol.array<? x !sol.enum<2>, Storage>
    sol.state_var @bs slot 2 offset 0 : !sol.array<? x i1, Storage>
    sol.state_var @i136 slot 3 offset 0 : !sol.array<? x si136, Storage>
    sol.state_var @i136b slot 4 offset 0 : !sol.array<? x si136, Storage>
    sol.func @load_bool() -> i1 attributes {state_mutability = #NonPayable} {
      %0 = sol.addr_of @b : !sol.ptr<i1, Storage>
      %1 = sol.load %0 : !sol.ptr<i1, Storage>, i1
      sol.return %1 : i1
    }
    sol.func @s2m_enum() -> !sol.array<? x !sol.enum<2>, Memory> attributes {state_mutability = #NonPayable} {
      %0 = sol.addr_of @es : !sol.array<? x !sol.enum<2>, Storage>
      %1 = sol.data_loc_cast %0 : !sol.array<? x !sol.enum<2>, Storage>, !sol.array<? x !sol.enum<2>, Memory>
      sol.return %1 : !sol.array<? x !sol.enum<2>, Memory>
    }
    sol.func @m2s_bool(%arg0: !sol.array<? x i1, Memory>) attributes {state_mutability = #NonPayable} {
      %0 = sol.addr_of @bs : !sol.array<? x i1, Storage>
      sol.copy %arg0, %0 : !sol.array<? x i1, Memory>, !sol.array<? x i1, Storage>
      sol.return
    }
    sol.func @s2s_i136() attributes {state_mutability = #NonPayable} {
      %0 = sol.addr_of @i136 : !sol.array<? x si136, Storage>
      %1 = sol.addr_of @i136b : !sol.array<? x si136, Storage>
      sol.copy %0, %1 : !sol.array<? x si136, Storage>, !sol.array<? x si136, Storage>
      sol.return
    }
  } {kind = #Contract}
}
