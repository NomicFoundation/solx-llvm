// RUN: mlir-opt %s --convert-sol-to-yul | FileCheck %s

// The creation code runs the state variable initializer ahead of the
// constructor's call value check.

#Constructor = #sol<FunctionKind Constructor>
#Contract = #sol<ContractKind Contract>
#Initializer = #sol<FunctionKind Initializer>
#NonPayable = #sol<StateMutability NonPayable>
module {
  // CHECK-LABEL: yul.object @C {
  // CHECK:         yul.func_call @init() : () -> ()
  // CHECK:         yul.callvalue
  // CHECK:         yul.func_call @C() : () -> ()
  sol.contract @C {
    sol.func @init() attributes {kind = #Initializer, state_mutability = #NonPayable} {
      sol.return
    }
    sol.func @C() attributes {kind = #Constructor, orig_fn_type = () -> (), state_mutability = #NonPayable} {
      sol.return
    }
  } {kind = #Contract}
}
