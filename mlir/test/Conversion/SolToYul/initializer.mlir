// RUN: mlir-opt %s --convert-sol-to-yul | FileCheck %s

// The creation code runs the state variable initializer ahead of the
// constructor's call value check and argument copy.

#Constructor = #sol<FunctionKind Constructor>
#Contract = #sol<ContractKind Contract>
#Initializer = #sol<FunctionKind Initializer>
#NonPayable = #sol<StateMutability NonPayable>
module {
  // CHECK-LABEL: yul.object @C {
  // CHECK:         yul.func_call @init() : () -> ()
  // CHECK:         yul.callvalue
  // CHECK:         yul.codecopy
  // CHECK:         %[[ARG:.*]] = yul.func_call @__sol.abi_decode_tuple.memory.ui256(
  // CHECK:         yul.func_call @C(%[[ARG]]) : (i256) -> ()
  sol.contract @C {
    sol.func @init() attributes {kind = #Initializer, state_mutability = #NonPayable} {
      sol.return
    }
    sol.func @C(%arg0: ui256) attributes {kind = #Constructor, orig_fn_type = (ui256) -> (), state_mutability = #NonPayable} {
      sol.return
    }
  } {kind = #Contract}
}
