//===- SolToYulPass.cpp - Sol to Yul dialect lowering pass ----------------===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//
//
// Lowers the sol dialect to the yul dialect (with func/LLVM helpers).
//
//===----------------------------------------------------------------------===//

#include "mlir/Conversion/SolToYul/EVMUtil.h"
#include "mlir/Conversion/SolToYul/SolToYul.h"
#include "mlir/Dialect/LLVMIR/LLVMDialect.h"
#include "mlir/Dialect/Sol/Sol.h"
#include "mlir/Dialect/Yul/Yul.h"
#include "mlir/Transforms/DialectConversion.h"

namespace mlir {
#define GEN_PASS_DEF_CONVERTSOLTOYULPASS
#include "mlir/Conversion/Passes.h.inc"
} // namespace mlir

using namespace mlir;

namespace {

/// A generic conversion pattern that replaces the operands with the legalized
/// ones and legalizes the return types.
template <typename OpT>
struct GenericTypeConversion : public OpConversionPattern<OpT> {
  using OpConversionPattern<OpT>::OpConversionPattern;

  LogicalResult matchAndRewrite(OpT op, typename OpT::Adaptor adaptor,
                                ConversionPatternRewriter &r) const override {
    SmallVector<Type> retTys;
    if (failed(this->getTypeConverter()->convertTypes(op->getResultTypes(),
                                                      retTys)))
      return failure();

    r.replaceOpWithNewOp<OpT>(op, retTys, adaptor.getOperands(),
                              op->getAttrs());
    return success();
  }
};

struct ConvCastOpLowering : public OpConversionPattern<sol::ConvCastOp> {
  using OpConversionPattern<sol::ConvCastOp>::OpConversionPattern;

  LogicalResult matchAndRewrite(sol::ConvCastOp op, OpAdaptor adaptor,
                                ConversionPatternRewriter &r) const override {
    r.replaceOp(op, adaptor.getInp());
    return success();
  }
};

/// Pass for lowering the sol dialect to the yul dialect.
struct ConvertSolToYulPass
    : public impl::ConvertSolToYulPassBase<ConvertSolToYulPass> {

  // TODO: Generalize this comment.
  //
  // FIXME: Some of the conversion patterns depends on the ancestor/descendant
  // sol.func ops (e.g.: placing a dispatch after its caller). Also APIs
  // like getOrInsert*FuncOp that are used in the conversion pass works with
  // sol.func. sol.func conversion in the same conversion pass will require
  // other conversion to be able to work with sol.func and func.func. To keep
  // things simple for now, the sol.func and related ops lowering is scheduled
  // in a separate conversion pass after the main one.
  //
  // How can we do the conversion cleanly with one pass? Generally speaking,
  // how should we work with conversion patterns that depends on other
  // operations?

  // FIXME: Separate yul specific sol ops to a "yul" dialect? This could
  // simplify the implementation of this multi-staged lowering.

  /// Converts sol dialect ops except sol.contract and sol.func + related ops.
  /// This pass also legalizes all the sol dialect types.
  LogicalResult runStage1Conversion(ModuleOp mod, evm::SolTypeConverter &tyConv,
                                    evm::InternalDispatch &dispatch,
                                    evm::StringLiteralPool &literals) {
    OpBuilder b(mod.getContext());

    ConversionTarget convTgt(getContext());
    convTgt.addLegalOp<ModuleOp, UnrealizedConversionCastOp>();
    convTgt
        .addLegalDialect<sol::SolDialect, yul::YulDialect, LLVM::LLVMDialect>();
    convTgt.addIllegalOp<
        // clang-format off
        sol::ConstantOp,
        sol::FuncConstantOp,
        sol::ICallOp,
        sol::DefaultFuncConstantOp,
        sol::ExtFuncConstantOp,
        sol::ExtFuncAddrOp,
        sol::ExtFuncSelectorOp,
        sol::CastOp,
        sol::AddressCastOp,
        sol::ContractCastOp,
        sol::EnumCastOp,
        sol::CleanupOp,
        sol::BytesCastOp,
        sol::DynBytesToFixedBytesOp,
        sol::FixedBytesIndexOp,
        sol::AddOp,
        sol::SubOp,
        sol::MulOp,
        sol::DivOp,
        sol::ModOp,
        sol::AndOp,
        sol::OrOp,
        sol::XorOp,
        sol::NotOp,
        sol::ShlOp,
        sol::ShrOp,
        sol::CmpOp,
        sol::CAddOp,
        sol::CSubOp,
        sol::CMulOp,
        sol::CDivOp,
        sol::AddModOp,
        sol::MulModOp,
        sol::DivisorCheckOp,
        sol::ExpOp,
        sol::Keccak256Op,
        sol::Erc7201Op,
        sol::Sha256Op,
        sol::Ripemd160Op,
        sol::EcrecoverOp,
        sol::CExpOp,
        sol::AllocaOp,
        sol::MallocOp,
        sol::ArrayLitOp,
        sol::StringLitOp,
        sol::GetCallDataOp,
        sol::DefaultCallDataOp,
        sol::DefaultStorageOp,
        sol::PushOp,
        sol::PushStringOp,
        sol::PopOp,
        sol::AddrOfOp,
        sol::GepOp,
        sol::MapOp,
        sol::CopyOp,
        sol::DeleteOp,
        sol::DataLocCastOp,
        sol::LoadOp,
        sol::LoadImmutableOp,
        sol::StoreOp,
        sol::LengthOp,
        sol::SliceOp,
        sol::ThisOp,
        sol::CallerOp,
        sol::LibAddrOp,
        sol::CodeHashOp,
        sol::BalanceOp,
        sol::EncodeOp,
        sol::DecodeOp,
        sol::ExtCallOp,
        sol::BareCallOp,
        sol::BareDelegateCallOp,
        sol::BareStaticCallOp,
        sol::SendOp,
        sol::TransferOp,
        sol::ExtICallOp,
        sol::NewOp,
        sol::ObjectCodeOp,
        sol::CodeOp,
        sol::CodeSizeOp,
        sol::OriginOp,
        sol::GasPriceOp,
        sol::CallValueOp,
        sol::SigOp,
        sol::BaseFeeOp,
        sol::BlobBaseFeeOp,
        sol::ChainIdOp,
        sol::CoinbaseOp,
        sol::DifficultyOp,
        sol::GasLimitOp,
        sol::BlockNumberOp,
        sol::PrevRandaoOp,
        sol::TimestampOp,
        sol::GasLeftOp,
        sol::BlockHashOp,
        sol::BlobHashOp,
        sol::SelfdestructOp,
        sol::ConcatOp,
        sol::RevertOp,
        sol::EmitOp,
        sol::RequireOp,
        sol::AssertOp,
        sol::ConvCastOp,
        sol::IfOp,
        sol::SwitchOp,
        sol::WhileOp,
        sol::DoWhileOp,
        sol::ForOp,
        sol::TryOp,
        sol::ScopeOp,
        sol::LeaveOp,
        sol::InlineAsmOp,
        sol::YulPtrCastOp,
        sol::YulValCastOp,
        sol::YulStorageSlotOp,
        sol::YulCallDataOffsetOp,
        sol::YulCallDataLengthOp,
        sol::YulSelectorOp,
        sol::YulFuncAddrOp,
        sol::YulStorageOffsetOp,
        sol::YulStateVarSlotOp,
        sol::YulStateVarOffsetOp
        // clang-format on
        >();
    convTgt.addDynamicallyLegalOp<sol::FuncOp>([&](sol::FuncOp op) {
      return tyConv.isSignatureLegal(op.getFunctionType());
    });
    convTgt.addDynamicallyLegalOp<sol::CallOp, sol::ReturnOp>(
        [&](Operation *op) { return tyConv.isLegal(op); });

    RewritePatternSet pats(&getContext());
    pats.add<ConvCastOpLowering>(tyConv, &getContext());
    populateAnyFunctionOpInterfaceTypeConversionPattern(pats, tyConv);
    pats.add<GenericTypeConversion<sol::CallOp>,
             GenericTypeConversion<sol::ReturnOp>>(tyConv, &getContext());

    evm::populateStage1Pats(pats, tyConv, dispatch, literals);

    if (failed(applyPartialConversion(mod, convTgt, std::move(pats))))
      return failure();
    return success();
  }

  /// Converts sol.contract to Yul.
  LogicalResult runStage2Conversion(ModuleOp mod,
                                    const evm::SolTypeConverter &tyConv) {
    ConversionTarget convTgt(getContext());
    convTgt.addLegalOp<ModuleOp, UnrealizedConversionCastOp>();
    convTgt
        .addLegalDialect<sol::SolDialect, yul::YulDialect, LLVM::LLVMDialect>();
    convTgt.addIllegalOp<sol::ContractOp>();

    RewritePatternSet pats(&getContext());
    evm::populateStage2Pats(pats, tyConv);

    if (failed(applyPartialConversion(mod, convTgt, std::move(pats))))
      return failure();
    return success();
  }

  /// Converts sol.func and related function boundary ops to Yul.
  LogicalResult runStage3Conversion(ModuleOp mod,
                                    evm::SolTypeConverter &tyConv) {
    // Keep sol.func legal while lowering sol.call/sol.return so function bodies
    // are already Yul-clean before FuncOpLowering moves them into yul.func.
    {
      ConversionTarget convTgt(getContext());
      convTgt.addLegalOp<ModuleOp, UnrealizedConversionCastOp>();
      convTgt.addLegalDialect<sol::SolDialect, yul::YulDialect,
                              LLVM::LLVMDialect>();
      convTgt.addIllegalOp<sol::CallOp, sol::ReturnOp>();

      RewritePatternSet pats(&getContext());
      evm::populateFuncBoundaryPats(pats, tyConv);

      if (failed(applyPartialConversion(mod, convTgt, std::move(pats))))
        return failure();
    }

    {
      ConversionTarget convTgt(getContext());
      convTgt.addLegalOp<ModuleOp, UnrealizedConversionCastOp>();
      convTgt.addLegalDialect<yul::YulDialect, LLVM::LLVMDialect>();
      convTgt.addIllegalDialect<sol::SolDialect>();

      RewritePatternSet pats(&getContext());
      evm::populateFuncOpPats(pats, tyConv);
      evm::populateConstantStringPat(pats);

      if (failed(applyPartialConversion(mod, convTgt, std::move(pats))))
        return failure();
    }
    return success();
  }

  void runOnOperation() override {
    ModuleOp mod = getOperation();
    evm::SolTypeConverter tyConv;
    evm::InternalDispatch dispatch(tyConv);
    evm::StringLiteralPool literals;
    // The module lowers to the object of its one contract, and a nested
    // module's contract would lower without its creation func refs.
    auto contracts = mod.getOps<sol::ContractOp>();
    if (!llvm::hasSingleElement(contracts) || !mod.getOps<ModuleOp>().empty()) {
      mod.emitOpError("expects one sol.contract and no nested module");
      signalPassFailure();
      return;
    }
    dispatch.addCreationFuncRefs(*contracts.begin());
    if (failed(runStage1Conversion(mod, tyConv, dispatch, literals))) {
      signalPassFailure();
      return;
    }
    if (failed(runStage2Conversion(mod, tyConv))) {
      signalPassFailure();
      return;
    }
    dispatch.genDispatchFns();
    if (failed(runStage3Conversion(mod, tyConv))) {
      signalPassFailure();
      return;
    }
  }
};

} // namespace
