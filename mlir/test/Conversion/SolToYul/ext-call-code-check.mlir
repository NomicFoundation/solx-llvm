// RUN: mlir-opt %s --convert-sol-to-yul | FileCheck %s

// A call that returns nothing checks the callee's code after the input is
// encoded, so an argument that fails to encode reverts first.

module {
  sol.contract @C {
    // CHECK-LABEL: yul.func @call :
    // CHECK:         %[[SIZE:.*]] = yul.extcodesize
    // CHECK:         %[[NONE:.*]] = yul.cmp eq, %[[SIZE]]
    // CHECK:         yul.func_call @__sol.abi_encode_tuple.padded.tail.enum$_1_$(%arg1,
    // CHECK-NEXT:    yul.if %[[NONE]] {
    // CHECK:         yul.call
    sol.func @call(%a: !sol.address, %choice: !sol.enum<1>) {
      %sel = sol.constant 7 : ui256
      %c0 = sol.constant 0 : ui256
      %status = sol.ext_call "take"(%choice) at %a value %c0 selector %sel {callee_type = (!sol.enum<1>) -> ()} : !sol.address, (!sol.enum<1>) -> i1
      sol.return
    }
  } {kind = #sol<ContractKind Contract>, runtime}
}
