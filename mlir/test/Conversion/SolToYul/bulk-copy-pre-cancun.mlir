// RUN: mlir-opt %s --split-input-file --convert-sol-to-yul | FileCheck %s

// CHECK-LABEL: yul.func @set_string : (i256, i256) -> ()
// CHECK:         %[[LEN:.*]] = yul.mload %arg0
// CHECK-NOT:     yul.mcopy
// CHECK:         yul.for
// CHECK:         yul.cmp ult, %[[IV:.*]], %[[LEN]]
// CHECK:         %[[SRC:.*]] = yul.add
// CHECK:         %[[DST:.*]] = yul.add
// CHECK:         %[[W:.*]] = yul.mload %[[SRC]]
// CHECK:         yul.mstore %[[DST]], %[[W]]
// CHECK:         step
// CHECK:         yul.add %{{.*}}, %c32
// CHECK-NOT:     yul.mcopy
// CHECK:         yul.keccak256
// CHECK:         yul.sstore

#Contract = #sol<ContractKind Contract>
module attributes {sol.evm_version = #sol<EvmVersion Shanghai>} {
  sol.contract @C {
    sol.state_var @m_string slot 2 offset 0 : !sol.mapping<!sol.string<Memory>, ui256>
    sol.func @set_string(%arg0: !sol.string<Memory>, %arg1: ui256) {
      %0 = sol.addr_of @m_string : !sol.mapping<!sol.string<Memory>, ui256>
      %1 = sol.map %0, %arg0 : !sol.mapping<!sol.string<Memory>, ui256>, !sol.string<Memory>, !sol.ptr<ui256, Storage>
      sol.store %arg1, %1 : ui256, !sol.ptr<ui256, Storage>
      sol.return
    }
  } {kind = #Contract}
}
