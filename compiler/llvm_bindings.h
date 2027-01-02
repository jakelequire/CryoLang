/*
 * llvm_bindings.h - Thin LLVM-C API wrapper for the Cryo compiler.
 *
 * Declares only the LLVM-C functions needed by cryoc's codegen phase.
 * All LLVM handles are typedef'd to void* for clean FFI across the
 * Cryo/C boundary.  The actual symbols are resolved at link time by
 * linking against libLLVM.
 *
 * To add a new LLVM-C function: add its declaration here, then access
 * it from Cryo as  llvm::FunctionName(...).
 */

#ifndef CRYO_LLVM_BINDINGS_H
#define CRYO_LLVM_BINDINGS_H

/* size_t / uint64_t used below come from these. Required now that the C-import
 * engine (libclang) semantically PARSES this header rather than only
 * preprocessing it: without the declarations clang would default the unknown
 * type names to implicit-int (i32), silently truncating the 64-bit DIBuilder
 * size/length arguments. (Preprocess-only scanning never resolved types, so
 * the spellings `size_t`/`uint64_t` mapped to u64 by name - this keeps both
 * engines in agreement; verified parity-neutral for the old scanner.) */
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif


/* ===================================================================
 * Opaque handle types - all void* on the Cryo side
 * =================================================================== */

typedef void *LLVMModuleRef;
typedef void *LLVMBuilderRef;
typedef void *LLVMValueRef;
typedef void *LLVMTypeRef;
typedef void *LLVMBasicBlockRef;
typedef void *LLVMContextRef;
typedef void *LLVMTargetRef;
typedef void *LLVMTargetMachineRef;
typedef void *LLVMTargetDataRef;
typedef void *LLVMPassManagerRef;
typedef void *LLVMPassBuilderOptionsRef;
typedef void *LLVMMemoryBufferRef;
typedef void *LLVMAttributeRef;
typedef void *LLVMMetadataRef;
typedef void *LLVMDIBuilderRef;

typedef int LLVMBool;


/* ===================================================================
 * Context
 * =================================================================== */

LLVMContextRef LLVMContextCreate(void);
LLVMContextRef LLVMGetGlobalContext(void);
void           LLVMContextDispose(LLVMContextRef C);

/* `Handler` is `void Handler(LLVMDiagnosticInfoRef, void *DiagnosticContext)`,
 * a function of the C calling convention; null for LLVM's own, which prints
 * an error and ends the process. */
typedef void *LLVMDiagnosticInfoRef;
void           LLVMContextSetDiagnosticHandler(LLVMContextRef C, void *Handler, void *DiagnosticContext);
char          *LLVMGetDiagInfoDescription(LLVMDiagnosticInfoRef DI);
/* 0 an error, 1 a warning, 2 a remark, 3 a note. */
int            LLVMGetDiagInfoSeverity(LLVMDiagnosticInfoRef DI);


/* ===================================================================
 * Module
 * =================================================================== */

LLVMModuleRef  LLVMModuleCreateWithName(const char *ModuleID);
LLVMModuleRef  LLVMModuleCreateWithNameInContext(const char *ModuleID, LLVMContextRef C);
void           LLVMDisposeModule(LLVMModuleRef M);
void           LLVMSetTarget(LLVMModuleRef M, const char *Triple);
void           LLVMSetDataLayout(LLVMModuleRef M, const char *DataLayoutStr);
const char    *LLVMGetDataLayoutStr(LLVMModuleRef M);
char          *LLVMPrintModuleToString(LLVMModuleRef M);
LLVMBool       LLVMPrintModuleToFile(LLVMModuleRef M, const char *Filename, char **ErrorMessage);
LLVMBool       LLVMVerifyModule(LLVMModuleRef M, int Action, char **OutMessage);
/* A module's bitcode in memory: the incremental cache keys each module's
 * object on it. */
LLVMMemoryBufferRef LLVMWriteBitcodeToMemoryBuffer(LLVMModuleRef M);
const char    *LLVMGetBufferStart(LLVMMemoryBufferRef MemBuf);
size_t         LLVMGetBufferSize(LLVMMemoryBufferRef MemBuf);
void           LLVMDisposeMemoryBuffer(LLVMMemoryBufferRef MemBuf);
void           LLVMDumpModule(LLVMModuleRef M);
LLVMContextRef LLVMGetModuleContext(LLVMModuleRef M);
LLVMValueRef   LLVMGetFirstFunction(LLVMModuleRef M);
LLVMValueRef   LLVMGetNextFunction(LLVMValueRef Fn);
LLVMTypeRef    LLVMGlobalGetValueType(LLVMValueRef Global);
const char    *LLVMGetValueName(LLVMValueRef Val);
void           LLVMGetParamTypes(LLVMTypeRef FunctionTy, LLVMTypeRef *Dest);
int            LLVMGetInstructionOpcode(LLVMValueRef Inst);
LLVMTypeRef    LLVMGetAllocatedType(LLVMValueRef Alloca);
LLVMValueRef   LLVMGetOperand(LLVMValueRef Val, unsigned Index);
int            LLVMGetNumOperands(LLVMValueRef Val);
LLVMValueRef   LLVMGetFirstInstruction(LLVMBasicBlockRef BB);
LLVMValueRef   LLVMGetNextInstruction(LLVMValueRef Inst);
LLVMBasicBlockRef LLVMGetInstructionParent(LLVMValueRef Inst);
LLVMModuleRef  LLVMGetGlobalParent(LLVMValueRef Global);
LLVMBool       LLVMGetVolatile(LLVMValueRef MemoryAccessInst);
void           LLVMSetVolatile(LLVMValueRef MemoryAccessInst, LLVMBool IsVolatile);
LLVMValueRef   LLVMGetAggregateElement(LLVMValueRef C, unsigned Idx);
void           LLVMInstructionEraseFromParent(LLVMValueRef Inst);
void           LLVMReplaceAllUsesWith(LLVMValueRef OldVal, LLVMValueRef NewVal);
LLVMBool       LLVMIsDeclaration(LLVMValueRef Global);


/* ===================================================================
 * Types - Integer
 * =================================================================== */

LLVMTypeRef LLVMInt1TypeInContext(LLVMContextRef C);
LLVMTypeRef LLVMInt8TypeInContext(LLVMContextRef C);
LLVMTypeRef LLVMInt16TypeInContext(LLVMContextRef C);
LLVMTypeRef LLVMInt32TypeInContext(LLVMContextRef C);
LLVMTypeRef LLVMInt64TypeInContext(LLVMContextRef C);
LLVMTypeRef LLVMInt128TypeInContext(LLVMContextRef C);
LLVMTypeRef LLVMIntTypeInContext(LLVMContextRef C, unsigned NumBits);

LLVMTypeRef LLVMInt1Type(void);
LLVMTypeRef LLVMInt8Type(void);
LLVMTypeRef LLVMInt16Type(void);
LLVMTypeRef LLVMInt32Type(void);
LLVMTypeRef LLVMInt64Type(void);
LLVMTypeRef LLVMInt128Type(void);
LLVMTypeRef LLVMIntType(unsigned NumBits);
unsigned    LLVMGetIntTypeWidth(LLVMTypeRef IntegerTy);


/* ===================================================================
 * Types - Floating Point
 * =================================================================== */

LLVMTypeRef LLVMFloatTypeInContext(LLVMContextRef C);
LLVMTypeRef LLVMDoubleTypeInContext(LLVMContextRef C);
LLVMTypeRef LLVMFloatType(void);
LLVMTypeRef LLVMDoubleType(void);


/* ===================================================================
 * Types - Void / Label / Pointer
 * =================================================================== */

LLVMTypeRef LLVMVoidTypeInContext(LLVMContextRef C);
LLVMTypeRef LLVMVoidType(void);
int LLVMGetTypeKind(LLVMTypeRef Ty);  /* 0 = LLVMVoidTypeKind */
/* Context-audit introspection: which LLVMContext owns a type, and a printable
 * form.  Used by the codegen context auditor to detect a type that leaked into
 * the global context (would be shared across per-module contexts). */
LLVMContextRef LLVMGetTypeContext(LLVMTypeRef Ty);
char          *LLVMPrintTypeToString(LLVMTypeRef Ty);
LLVMTypeRef LLVMPointerType(LLVMTypeRef ElementType, unsigned AddressSpace);
LLVMTypeRef LLVMPointerTypeInContext(LLVMContextRef C, unsigned AddressSpace);


/* ===================================================================
 * Types - Function
 * =================================================================== */

LLVMTypeRef LLVMFunctionType(LLVMTypeRef ReturnType, LLVMTypeRef *ParamTypes,
                             unsigned ParamCount, LLVMBool IsVarArg);
unsigned    LLVMCountParamTypes(LLVMTypeRef FunctionTy);
LLVMBool    LLVMIsFunctionVarArg(LLVMTypeRef FunctionTy);
LLVMTypeRef LLVMGetReturnType(LLVMTypeRef FunctionTy);


/* ===================================================================
 * Types - Struct
 * =================================================================== */

LLVMTypeRef LLVMStructTypeInContext(LLVMContextRef C, LLVMTypeRef *ElementTypes,
                                    unsigned ElementCount, LLVMBool Packed);
LLVMTypeRef LLVMStructCreateNamed(LLVMContextRef C, const char *Name);
LLVMTypeRef LLVMGetTypeByName2(LLVMContextRef C, const char *Name);
void        LLVMStructSetBody(LLVMTypeRef StructTy, LLVMTypeRef *ElementTypes,
                              unsigned ElementCount, LLVMBool Packed);
unsigned    LLVMCountStructElementTypes(LLVMTypeRef StructTy);
LLVMBool    LLVMIsPackedStruct(LLVMTypeRef StructTy);
LLVMTypeRef LLVMStructGetTypeAtIndex(LLVMTypeRef StructTy, unsigned i);
LLVMBool    LLVMIsOpaqueStruct(LLVMTypeRef StructTy);


/* ===================================================================
 * Types - Array
 * =================================================================== */

LLVMTypeRef LLVMArrayType(LLVMTypeRef ElementType, unsigned ElementCount);
LLVMTypeRef LLVMArrayType2(LLVMTypeRef ElementType, unsigned long long ElementCount);
unsigned    LLVMGetArrayLength(LLVMTypeRef ArrayTy);
LLVMTypeRef LLVMGetElementType(LLVMTypeRef Ty);


/* ===================================================================
 * Types - Vector
 * ===================================================================
 *
 * SysV x86-64 packs two `float` fields that share an eightbyte into a
 * single `<2 x float>` SSE register slot.  The classifier emits this
 * type for multi-float SSE buckets via `LType::vector_of(f32, 2)`.
 */

LLVMTypeRef LLVMVectorType(LLVMTypeRef ElementType, unsigned ElementCount);


/* ===================================================================
 * Values - General
 * =================================================================== */

LLVMTypeRef    LLVMTypeOf(LLVMValueRef Val);
/* `size_t *`, not `unsigned long *`: LLVM writes a size_t through this pointer,
 * and `unsigned long` is 32-bit on Windows (LLP64), so the binding would claim
 * a 4-byte slot for an 8-byte store.  The caller already passes a `u64`. */
const char    *LLVMGetValueName2(LLVMValueRef Val, size_t *Length);
void           LLVMSetValueName2(LLVMValueRef Val, const char *Name, unsigned long NameLen);
void           LLVMDumpValue(LLVMValueRef Val);
char          *LLVMPrintValueToString(LLVMValueRef Val);
void           LLVMSetLinkage(LLVMValueRef Global, int Linkage);
int            LLVMGetLinkage(LLVMValueRef Global);
/* Object-file section placement (drives `![section("name")]`). */
const char    *LLVMGetSection(LLVMValueRef Global);
void           LLVMSetSection(LLVMValueRef Global, const char *Section);

/* COMDAT - required for linkonce_odr / weak_odr to dedupe on COFF.
 * On ELF the linker auto-dedupes by section group; COFF requires an
 * explicit comdat group per symbol.  LLVM does NOT auto-attach a
 * comdat for linkonce_odr on COFF - callers must call
 * LLVMSetComdat(fn, LLVMGetOrInsertComdat(mod, name)).
 *
 * Selection kind defaults to LLVMAnyComdatSelectionKind (0), which is
 * the right pick for linkonce_odr: "pick any, all definitions are
 * equivalent". */
typedef void *LLVMComdatRef;
LLVMComdatRef  LLVMGetOrInsertComdat(LLVMModuleRef M, const char *Name);
void           LLVMSetComdat(LLVMValueRef V, LLVMComdatRef C);
LLVMComdatRef  LLVMGetComdat(LLVMValueRef V);
int            LLVMGetComdatSelectionKind(LLVMComdatRef C);
void           LLVMSetComdatSelectionKind(LLVMComdatRef C, int Kind);


/* ===================================================================
 * Constants
 * =================================================================== */

LLVMValueRef LLVMConstInt(LLVMTypeRef IntTy, unsigned long long N, LLVMBool SignExtend);
/* Build an integer constant from its textual digits in the given radix.
 * Needed for i128/u128 literals whose value exceeds 64 bits (LLVMConstInt
 * takes only a 64-bit N). Text must be the bare digits (no sign/prefix). */
LLVMValueRef LLVMConstIntOfString(LLVMTypeRef IntTy, const char *Text, unsigned char Radix);
LLVMValueRef LLVMConstReal(LLVMTypeRef RealTy, double N);
LLVMValueRef LLVMConstNull(LLVMTypeRef Ty);
LLVMBool LLVMIsNull(LLVMValueRef Val);
LLVMBool LLVMIsConstant(LLVMValueRef Val);
unsigned long long LLVMConstIntGetZExtValue(LLVMValueRef ConstantVal);
LLVMValueRef LLVMConstAllOnes(LLVMTypeRef Ty);
LLVMValueRef LLVMGetUndef(LLVMTypeRef Ty);
LLVMValueRef LLVMConstPointerNull(LLVMTypeRef Ty);
LLVMValueRef LLVMConstString(const char *Str, unsigned Length, LLVMBool DontNullTerminate);
LLVMValueRef LLVMConstStringInContext(LLVMContextRef C, const char *Str,
                                      unsigned Length, LLVMBool DontNullTerminate);
LLVMValueRef LLVMConstStruct(LLVMValueRef *ConstantVals, unsigned Count, LLVMBool Packed);
LLVMValueRef LLVMConstStructInContext(LLVMContextRef C, LLVMValueRef *ConstantVals,
                                      unsigned Count, LLVMBool Packed);
LLVMValueRef LLVMConstNamedStruct(LLVMTypeRef StructTy, LLVMValueRef *ConstantVals,
                                  unsigned Count);
LLVMValueRef LLVMConstArray(LLVMTypeRef ElementTy, LLVMValueRef *ConstantVals,
                            unsigned Length);
LLVMValueRef LLVMConstArray2(LLVMTypeRef ElementTy, LLVMValueRef *ConstantVals,
                             unsigned long long Length);
LLVMValueRef LLVMSizeOf(LLVMTypeRef Ty);
LLVMValueRef LLVMAlignOf(LLVMTypeRef Ty);
LLVMValueRef LLVMConstBitCast(LLVMValueRef ConstantVal, LLVMTypeRef ToType);
LLVMValueRef LLVMConstIntToPtr(LLVMValueRef ConstantVal, LLVMTypeRef ToType);
LLVMValueRef LLVMConstPtrToInt(LLVMValueRef ConstantVal, LLVMTypeRef ToType);
LLVMValueRef LLVMConstGEP2(LLVMTypeRef Ty, LLVMValueRef ConstantVal,
                            LLVMValueRef *ConstantIndices, unsigned NumIndices);


/* ===================================================================
 * Global Variables
 * =================================================================== */

LLVMValueRef LLVMAddGlobal(LLVMModuleRef M, LLVMTypeRef Ty, const char *Name);
LLVMValueRef LLVMGetNamedGlobal(LLVMModuleRef M, const char *Name);
LLVMValueRef LLVMGetFirstGlobal(LLVMModuleRef M);
LLVMValueRef LLVMGetNextGlobal(LLVMValueRef GlobalVar);
LLVMValueRef LLVMGetInitializer(LLVMValueRef GlobalVar);
void         LLVMSetInitializer(LLVMValueRef GlobalVar, LLVMValueRef ConstantVal);
void         LLVMSetGlobalConstant(LLVMValueRef GlobalVar, LLVMBool IsConstant);
void         LLVMSetThreadLocal(LLVMValueRef GlobalVar, LLVMBool IsThreadLocal);
void         LLVMSetUnnamedAddress(LLVMValueRef Global, int UnnamedAddr);
void         LLVMDeleteGlobal(LLVMValueRef GlobalVar);


/* ===================================================================
 * Functions
 * =================================================================== */

LLVMValueRef    LLVMAddFunction(LLVMModuleRef M, const char *Name, LLVMTypeRef FunctionTy);
LLVMValueRef    LLVMGetNamedFunction(LLVMModuleRef M, const char *Name);
unsigned        LLVMCountParams(LLVMValueRef Fn);
LLVMValueRef    LLVMGetParam(LLVMValueRef Fn, unsigned Index);
void            LLVMSetFunctionCallConv(LLVMValueRef Fn, unsigned CC);
LLVMBasicBlockRef LLVMGetEntryBasicBlock(LLVMValueRef Fn);
LLVMBasicBlockRef LLVMGetFirstBasicBlock(LLVMValueRef Fn);
LLVMBasicBlockRef LLVMGetLastBasicBlock(LLVMValueRef Fn);
LLVMBasicBlockRef LLVMGetNextBasicBlock(LLVMBasicBlockRef BB);
void              LLVMMoveBasicBlockAfter(LLVMBasicBlockRef BB, LLVMBasicBlockRef MovePos);
unsigned          LLVMCountBasicBlocks(LLVMValueRef Fn);
void              LLVMDeleteFunction(LLVMValueRef Fn);


/* ===================================================================
 * Basic Blocks
 * =================================================================== */

LLVMBasicBlockRef LLVMAppendBasicBlockInContext(LLVMContextRef C, LLVMValueRef Fn,
                                                const char *Name);
LLVMBasicBlockRef LLVMAppendBasicBlock(LLVMValueRef Fn, const char *Name);
LLVMBasicBlockRef LLVMInsertBasicBlock(LLVMBasicBlockRef InsertBeforeBB, const char *Name);
void              LLVMDeleteBasicBlock(LLVMBasicBlockRef BB);
LLVMValueRef      LLVMGetBasicBlockTerminator(LLVMBasicBlockRef BB);
LLVMValueRef      LLVMGetBasicBlockParent(LLVMBasicBlockRef BB);
LLVMValueRef      LLVMBasicBlockAsValue(LLVMBasicBlockRef BB);

/* Use list - `LLVMGetFirstUse` returns NULL when a value has no uses.
 * For a basic-block-as-value that means no branch/blockaddress targets
 * it, i.e. the block has no predecessors (dead / unreachable). */
typedef void *LLVMUseRef;
LLVMUseRef        LLVMGetFirstUse(LLVMValueRef Val);
LLVMUseRef        LLVMGetNextUse(LLVMUseRef U);
LLVMValueRef      LLVMGetUser(LLVMUseRef U);
LLVMValueRef      LLVMIsAGlobalValue(LLVMValueRef Val);
LLVMValueRef      LLVMIsAArgument(LLVMValueRef Val);
LLVMValueRef      LLVMIsAConstantInt(LLVMValueRef Val);


/* ===================================================================
 * Builder
 * =================================================================== */

LLVMBuilderRef LLVMCreateBuilder(void);
LLVMBuilderRef LLVMCreateBuilderInContext(LLVMContextRef C);
void           LLVMDisposeBuilder(LLVMBuilderRef Builder);
void           LLVMPositionBuilderAtEnd(LLVMBuilderRef Builder, LLVMBasicBlockRef Block);
void           LLVMPositionBuilderBefore(LLVMBuilderRef Builder, LLVMValueRef Instr);
LLVMBasicBlockRef LLVMGetInsertBlock(LLVMBuilderRef Builder);


/* ===================================================================
 * Builder - Terminators
 * =================================================================== */

LLVMValueRef LLVMBuildRetVoid(LLVMBuilderRef B);
LLVMValueRef LLVMBuildRet(LLVMBuilderRef B, LLVMValueRef V);
LLVMValueRef LLVMBuildBr(LLVMBuilderRef B, LLVMBasicBlockRef Dest);
LLVMValueRef LLVMBuildCondBr(LLVMBuilderRef B, LLVMValueRef If,
                             LLVMBasicBlockRef Then, LLVMBasicBlockRef Else);
LLVMValueRef LLVMBuildSwitch(LLVMBuilderRef B, LLVMValueRef V,
                             LLVMBasicBlockRef Else, unsigned NumCases);
void         LLVMAddCase(LLVMValueRef Switch, LLVMValueRef OnVal,
                         LLVMBasicBlockRef Dest);
LLVMValueRef LLVMBuildUnreachable(LLVMBuilderRef B);

/* ===================================================================
 * Builder - Atomic Operations
 *
 * Memory ordering values (LLVMAtomicOrdering, llvm-c/Core.h):
 *   0 = NotAtomic, 1 = Unordered, 2 = Monotonic (Relaxed),
 *   4 = Acquire, 5 = Release, 6 = AcquireRelease,
 *   7 = SequentiallyConsistent
 *
 * AtomicRMW binary-op values (LLVMAtomicRMWBinOp):
 *   0 = Xchg, 1 = Add, 2 = Sub, 3 = And, 4 = Nand,
 *   5 = Or, 6 = Xor, 7 = Max, 8 = Min, 9 = UMax, 10 = UMin
 *   (additional FP and inc/dec variants exist past 10; bind as int)
 *
 * Pass `int SingleThread = 0` for a normal multi-thread op (the only
 * thing the stdlib currently uses).  Per LLVM rules, atomic loads
 * and stores REQUIRE an explicit alignment - callers must invoke
 * LLVMSetAlignment after LLVMBuildLoad2/LLVMBuildStore for atomics.
 * =================================================================== */

/* Atomic fence - used by IntrinsicsCodegen to lower atomic_fence(order). */
LLVMValueRef LLVMBuildFence(LLVMBuilderRef B, int Ordering, int SingleThread,
                            const char *Name);

/* Atomic read-modify-write.  No Name parameter in LLVM-C. */
LLVMValueRef LLVMBuildAtomicRMW(LLVMBuilderRef B, int Op,
                                LLVMValueRef Ptr, LLVMValueRef Val,
                                int Ordering, int SingleThread);

/* Atomic compare-and-swap.  Returns the LLVM `{ T, i1 }` aggregate;
 * caller extracts index 0 (loaded value) and index 1 (success flag)
 * via LLVMBuildExtractValue.  No Name parameter in LLVM-C. */
LLVMValueRef LLVMBuildAtomicCmpXchg(LLVMBuilderRef B, LLVMValueRef Ptr,
                                    LLVMValueRef Cmp, LLVMValueRef New,
                                    int SuccessOrdering,
                                    int FailureOrdering,
                                    int SingleThread);

/* Set ordering on an existing load/store instruction.  Used to turn a
 * plain LLVMBuildLoad2 / LLVMBuildStore into an atomic load/store. */
void LLVMSetOrdering(LLVMValueRef MemoryAccessInst, int Ordering);

/* Set explicit alignment (in bytes) on a load/store/alloca/global.
 * Required for atomic loads and stores. */
void LLVMSetAlignment(LLVMValueRef V, unsigned Bytes);

/* Read the alignment (in bytes) a load/store/alloca/global carries.  An
 * alloca is born holding the ABI alignment of its LLVM type, so this reports
 * what LLVM guarantees unaided - the floor a caller raising alignment for an
 * `![align(N)]` type must not drop below. */
unsigned LLVMGetAlignment(LLVMValueRef V);


/* ===================================================================
 * Builder - Arithmetic
 * =================================================================== */

LLVMValueRef LLVMBuildAdd(LLVMBuilderRef B, LLVMValueRef LHS, LLVMValueRef RHS, const char *Name);
LLVMValueRef LLVMBuildNSWAdd(LLVMBuilderRef B, LLVMValueRef LHS, LLVMValueRef RHS, const char *Name);
LLVMValueRef LLVMBuildFAdd(LLVMBuilderRef B, LLVMValueRef LHS, LLVMValueRef RHS, const char *Name);
LLVMValueRef LLVMBuildSub(LLVMBuilderRef B, LLVMValueRef LHS, LLVMValueRef RHS, const char *Name);
LLVMValueRef LLVMBuildNSWSub(LLVMBuilderRef B, LLVMValueRef LHS, LLVMValueRef RHS, const char *Name);
LLVMValueRef LLVMBuildFSub(LLVMBuilderRef B, LLVMValueRef LHS, LLVMValueRef RHS, const char *Name);
LLVMValueRef LLVMBuildMul(LLVMBuilderRef B, LLVMValueRef LHS, LLVMValueRef RHS, const char *Name);
LLVMValueRef LLVMBuildNSWMul(LLVMBuilderRef B, LLVMValueRef LHS, LLVMValueRef RHS, const char *Name);
LLVMValueRef LLVMBuildFMul(LLVMBuilderRef B, LLVMValueRef LHS, LLVMValueRef RHS, const char *Name);
LLVMValueRef LLVMBuildUDiv(LLVMBuilderRef B, LLVMValueRef LHS, LLVMValueRef RHS, const char *Name);
LLVMValueRef LLVMBuildSDiv(LLVMBuilderRef B, LLVMValueRef LHS, LLVMValueRef RHS, const char *Name);
LLVMValueRef LLVMBuildFDiv(LLVMBuilderRef B, LLVMValueRef LHS, LLVMValueRef RHS, const char *Name);
LLVMValueRef LLVMBuildURem(LLVMBuilderRef B, LLVMValueRef LHS, LLVMValueRef RHS, const char *Name);
LLVMValueRef LLVMBuildSRem(LLVMBuilderRef B, LLVMValueRef LHS, LLVMValueRef RHS, const char *Name);
LLVMValueRef LLVMBuildFRem(LLVMBuilderRef B, LLVMValueRef LHS, LLVMValueRef RHS, const char *Name);
LLVMValueRef LLVMBuildNeg(LLVMBuilderRef B, LLVMValueRef V, const char *Name);
LLVMValueRef LLVMBuildFNeg(LLVMBuilderRef B, LLVMValueRef V, const char *Name);


/* ===================================================================
 * Builder - Bitwise
 * =================================================================== */

LLVMValueRef LLVMBuildShl(LLVMBuilderRef B, LLVMValueRef LHS, LLVMValueRef RHS, const char *Name);
LLVMValueRef LLVMBuildLShr(LLVMBuilderRef B, LLVMValueRef LHS, LLVMValueRef RHS, const char *Name);
LLVMValueRef LLVMBuildAShr(LLVMBuilderRef B, LLVMValueRef LHS, LLVMValueRef RHS, const char *Name);
LLVMValueRef LLVMBuildAnd(LLVMBuilderRef B, LLVMValueRef LHS, LLVMValueRef RHS, const char *Name);
LLVMValueRef LLVMBuildOr(LLVMBuilderRef B, LLVMValueRef LHS, LLVMValueRef RHS, const char *Name);
LLVMValueRef LLVMBuildXor(LLVMBuilderRef B, LLVMValueRef LHS, LLVMValueRef RHS, const char *Name);
LLVMValueRef LLVMBuildNot(LLVMBuilderRef B, LLVMValueRef V, const char *Name);


/* ===================================================================
 * Builder - Comparisons
 * =================================================================== */

/* Integer comparison predicates */
enum {
    LLVMIntEQ  = 32, LLVMIntNE  = 33,
    LLVMIntUGT = 34, LLVMIntUGE = 35, LLVMIntULT = 36, LLVMIntULE = 37,
    LLVMIntSGT = 38, LLVMIntSGE = 39, LLVMIntSLT = 40, LLVMIntSLE = 41
};

/* Float comparison predicates */
enum {
    LLVMRealOEQ = 1, LLVMRealOGT = 2, LLVMRealOGE = 3,
    LLVMRealOLT = 4, LLVMRealOLE = 5, LLVMRealONE = 6,
    LLVMRealUNO = 8
};

LLVMValueRef LLVMBuildICmp(LLVMBuilderRef B, int Op, LLVMValueRef LHS,
                           LLVMValueRef RHS, const char *Name);
LLVMValueRef LLVMBuildFCmp(LLVMBuilderRef B, int Op, LLVMValueRef LHS,
                           LLVMValueRef RHS, const char *Name);


/* ===================================================================
 * Builder - Memory
 * =================================================================== */

LLVMValueRef LLVMBuildAlloca(LLVMBuilderRef B, LLVMTypeRef Ty, const char *Name);
LLVMValueRef LLVMBuildLoad2(LLVMBuilderRef B, LLVMTypeRef Ty, LLVMValueRef PointerVal,
                            const char *Name);
LLVMValueRef LLVMBuildVAArg(LLVMBuilderRef B, LLVMValueRef List, LLVMTypeRef Ty,
                            const char *Name);
LLVMValueRef LLVMBuildStore(LLVMBuilderRef B, LLVMValueRef Val, LLVMValueRef Ptr);
LLVMValueRef LLVMBuildGEP2(LLVMBuilderRef B, LLVMTypeRef Ty, LLVMValueRef Pointer,
                           LLVMValueRef *Indices, unsigned NumIndices, const char *Name);
LLVMValueRef LLVMBuildStructGEP2(LLVMBuilderRef B, LLVMTypeRef Ty, LLVMValueRef Pointer,
                                 unsigned Idx, const char *Name);
LLVMValueRef LLVMBuildGlobalStringPtr(LLVMBuilderRef B, const char *Str, const char *Name);
LLVMValueRef LLVMBuildMemSet(LLVMBuilderRef B, LLVMValueRef Ptr, LLVMValueRef Val,
                             LLVMValueRef Len, unsigned Align);
LLVMValueRef LLVMBuildMemCpy(LLVMBuilderRef B, LLVMValueRef Dst, unsigned DstAlign,
                             LLVMValueRef Src, unsigned SrcAlign, LLVMValueRef Size);
LLVMValueRef LLVMBuildMemMove(LLVMBuilderRef B, LLVMValueRef Dst, unsigned DstAlign,
                              LLVMValueRef Src, unsigned SrcAlign, LLVMValueRef Size);


/* ===================================================================
 * Builder - Casts
 * =================================================================== */

LLVMValueRef LLVMBuildTrunc(LLVMBuilderRef B, LLVMValueRef Val, LLVMTypeRef DestTy, const char *Name);
LLVMValueRef LLVMBuildZExt(LLVMBuilderRef B, LLVMValueRef Val, LLVMTypeRef DestTy, const char *Name);
LLVMValueRef LLVMBuildSExt(LLVMBuilderRef B, LLVMValueRef Val, LLVMTypeRef DestTy, const char *Name);
LLVMValueRef LLVMBuildFPToUI(LLVMBuilderRef B, LLVMValueRef Val, LLVMTypeRef DestTy, const char *Name);
LLVMValueRef LLVMBuildFPToSI(LLVMBuilderRef B, LLVMValueRef Val, LLVMTypeRef DestTy, const char *Name);
LLVMValueRef LLVMBuildUIToFP(LLVMBuilderRef B, LLVMValueRef Val, LLVMTypeRef DestTy, const char *Name);
LLVMValueRef LLVMBuildSIToFP(LLVMBuilderRef B, LLVMValueRef Val, LLVMTypeRef DestTy, const char *Name);
LLVMValueRef LLVMBuildFPTrunc(LLVMBuilderRef B, LLVMValueRef Val, LLVMTypeRef DestTy, const char *Name);
LLVMValueRef LLVMBuildFPExt(LLVMBuilderRef B, LLVMValueRef Val, LLVMTypeRef DestTy, const char *Name);
LLVMValueRef LLVMBuildPtrToInt(LLVMBuilderRef B, LLVMValueRef Val, LLVMTypeRef DestTy, const char *Name);
LLVMValueRef LLVMBuildIntToPtr(LLVMBuilderRef B, LLVMValueRef Val, LLVMTypeRef DestTy, const char *Name);
LLVMValueRef LLVMBuildBitCast(LLVMBuilderRef B, LLVMValueRef Val, LLVMTypeRef DestTy, const char *Name);
LLVMValueRef LLVMBuildPointerCast(LLVMBuilderRef B, LLVMValueRef Val, LLVMTypeRef DestTy, const char *Name);


/* ===================================================================
 * Builder - Other
 * =================================================================== */

LLVMValueRef LLVMBuildPhi(LLVMBuilderRef B, LLVMTypeRef Ty, const char *Name);
void         LLVMAddIncoming(LLVMValueRef PhiNode, LLVMValueRef *IncomingValues,
                             LLVMBasicBlockRef *IncomingBlocks, unsigned Count);
LLVMValueRef LLVMBuildCall2(LLVMBuilderRef B, LLVMTypeRef Ty, LLVMValueRef Fn,
                            LLVMValueRef *Args, unsigned NumArgs, const char *Name);
LLVMValueRef LLVMBuildSelect(LLVMBuilderRef B, LLVMValueRef If,
                             LLVMValueRef Then, LLVMValueRef Else, const char *Name);
LLVMValueRef LLVMBuildExtractValue(LLVMBuilderRef B, LLVMValueRef AggVal,
                                   unsigned Index, const char *Name);
LLVMValueRef LLVMBuildInsertValue(LLVMBuilderRef B, LLVMValueRef AggVal,
                                  LLVMValueRef EltVal, unsigned Index, const char *Name);


/* ===================================================================
 * Exception handling (DWARF unwinding)
 *
 * `invoke` terminates a block with a normal edge (`Then`) and an unwind
 * edge (`Catch`, which must start with a `landingpad`).  The landing pad's
 * result type is the `{ ptr, i32 }` exception/selector pair; `PersFn` is
 * legacy and ignored by modern LLVM (the personality lives on the function,
 * set via LLVMSetPersonalityFn) - pass null.  A `cleanup` landing pad runs
 * destructors then `resume`s; a `catch` clause (LLVMAddClause with a type
 * info value, or a null pointer for catch-all) stops the unwind.
 * =================================================================== */

LLVMValueRef LLVMBuildInvoke2(LLVMBuilderRef B, LLVMTypeRef Ty, LLVMValueRef Fn,
                              LLVMValueRef *Args, unsigned NumArgs,
                              LLVMBasicBlockRef Then, LLVMBasicBlockRef Catch,
                              const char *Name);
LLVMValueRef LLVMBuildLandingPad(LLVMBuilderRef B, LLVMTypeRef Ty,
                                 LLVMValueRef PersFn, unsigned NumClauses,
                                 const char *Name);
LLVMValueRef LLVMBuildResume(LLVMBuilderRef B, LLVMValueRef Exn);
void         LLVMAddClause(LLVMValueRef LandingPad, LLVMValueRef ClauseVal);
void         LLVMSetCleanup(LLVMValueRef LandingPad, LLVMBool Val);
void         LLVMSetPersonalityFn(LLVMValueRef Fn, LLVMValueRef PersonalityFn);


/* ===================================================================
 * Inline Assembly
 *
 * `Dialect` is really `LLVMInlineAsmDialect` (0 = ATT, 1 = Intel) but is
 * declared as `unsigned` here so the `![functions_only]` C-import doesn't
 * need to pull the enum type into the `llvm::` namespace.  The returned
 * value is used as the callee of LLVMBuildCall2.
 * =================================================================== */

LLVMValueRef LLVMGetInlineAsm(LLVMTypeRef Ty,
                              const char *AsmString, size_t AsmStringSize,
                              const char *Constraints, size_t ConstraintsSize,
                              LLVMBool HasSideEffects, LLVMBool IsAlignStack,
                              unsigned Dialect, LLVMBool CanThrow);
void LLVMAppendModuleInlineAsm(LLVMModuleRef M, const char *Asm, size_t Len);


/* ===================================================================
 * Target
 * =================================================================== */

void     LLVMInitializeX86TargetInfo(void);
void     LLVMInitializeX86Target(void);
void     LLVMInitializeX86TargetMC(void);
void     LLVMInitializeX86AsmPrinter(void);
void     LLVMInitializeX86AsmParser(void);

void     LLVMInitializeAArch64TargetInfo(void);
void     LLVMInitializeAArch64Target(void);
void     LLVMInitializeAArch64TargetMC(void);
void     LLVMInitializeAArch64AsmPrinter(void);
void     LLVMInitializeAArch64AsmParser(void);

LLVMBool LLVMGetTargetFromTriple(const char *Triple, LLVMTargetRef *T, char **ErrorMessage);

LLVMTargetMachineRef LLVMCreateTargetMachine(LLVMTargetRef T, const char *Triple,
                                             const char *CPU, const char *Features,
                                             int Level, int Reloc, int CodeModel);
void                 LLVMDisposeTargetMachine(LLVMTargetMachineRef T);
LLVMTargetDataRef    LLVMCreateTargetDataLayout(LLVMTargetMachineRef T);
char                *LLVMCopyStringRepOfTargetData(LLVMTargetDataRef TD);
void                 LLVMDisposeTargetData(LLVMTargetDataRef TD);

/* Module-owned data layout + type sizing (no dispose: owned by module) */
LLVMTargetDataRef    LLVMGetModuleDataLayout(LLVMModuleRef M);
unsigned long long   LLVMABISizeOfType(LLVMTargetDataRef TD, LLVMTypeRef Ty);
unsigned             LLVMABIAlignmentOfType(LLVMTargetDataRef TD, LLVMTypeRef Ty);
unsigned long long   LLVMOffsetOfElement(LLVMTargetDataRef TD, LLVMTypeRef StructTy, unsigned Element);

/* Emit object/assembly to file */
LLVMBool LLVMTargetMachineEmitToFile(LLVMTargetMachineRef T, LLVMModuleRef M,
                                     const char *Filename, int codegen, char **ErrorMessage);

/* Codegen file types */
enum {
    LLVMAssemblyFile = 0,
    LLVMObjectFile   = 1
};

/* Optimization levels */
enum {
    LLVMCodeGenLevelNone       = 0,
    LLVMCodeGenLevelLess       = 1,
    LLVMCodeGenLevelDefault    = 2,
    LLVMCodeGenLevelAggressive = 3
};

/* Relocation models */
enum {
    LLVMRelocDefault        = 0,
    LLVMRelocStatic         = 1,
    LLVMRelocPIC            = 2,
    LLVMRelocDynamicNoPic   = 3
};

/* Code models */
enum {
    LLVMCodeModelDefault    = 0,
    LLVMCodeModelJITDefault = 1,
    LLVMCodeModelTiny       = 2,
    LLVMCodeModelSmall      = 3,
    LLVMCodeModelKernel     = 4,
    LLVMCodeModelMedium     = 5,
    LLVMCodeModelLarge      = 6
};

/* Linkage types */
enum {
    LLVMExternalLinkage            = 0,
    LLVMAvailableExternallyLinkage = 1,
    LLVMLinkOnceAnyLinkage         = 2,
    LLVMLinkOnceODRLinkage         = 3,
    LLVMWeakAnyLinkage             = 5,
    LLVMWeakODRLinkage             = 6,
    LLVMInternalLinkage            = 8,
    LLVMPrivateLinkage             = 9,
    LLVMExternalWeakLinkage        = 12
};


/* ===================================================================
 * Attributes (used for sret / byval ABI lowering)
 * ===================================================================
 *
 * `LLVMGetEnumAttributeKindForName` returns the numeric kind ID for a
 * named enum attribute ("sret", "byval", "noundef", ...).  The kind ID
 * is stable for the lifetime of the process and is the input to
 * `LLVMCreateEnumAttribute` / `LLVMCreateTypeAttribute`.
 *
 * `LLVMCreateTypeAttribute` builds a type-carrying attribute used for
 * `sret(%T)` / `byval(%T)` in modern LLVM (the typed-attribute form
 * was made mandatory in LLVM 15+ when opaque pointers landed).
 *
 * Attribute index conventions:
 *   * 0 (LLVMAttributeReturnIndex) - the function's return value
 *   * -1 / UINT_MAX (LLVMAttributeFunctionIndex) - the function itself
 *   * 1..N - parameter slot N (1-based)
 */

unsigned          LLVMGetEnumAttributeKindForName(const char *Name, unsigned long SLen);
LLVMAttributeRef  LLVMCreateEnumAttribute(LLVMContextRef C, unsigned KindID,
                                          unsigned long long Val);
LLVMAttributeRef  LLVMCreateTypeAttribute(LLVMContextRef C, unsigned KindID,
                                          LLVMTypeRef type_ref);
/* String ("target-dependent") attribute, e.g. "frame-pointer"="all".
 * Both key and value are explicit-length strings. */
LLVMAttributeRef  LLVMCreateStringAttribute(LLVMContextRef C,
                                            const char *K, unsigned KLength,
                                            const char *V, unsigned VLength);
void              LLVMAddAttributeAtIndex(LLVMValueRef F, unsigned Idx,
                                          LLVMAttributeRef A);
void              LLVMAddCallSiteAttribute(LLVMValueRef C, unsigned Idx,
                                           LLVMAttributeRef A);

/* Query for the presence of an enum-or-type attribute at a given
 * index.  Returns NULL when the attribute is not present.  Used by the
 * call-site marshaller to detect that a callee was declared with
 * `sret(%T)` so it can allocate a result slot and forward the hidden
 * pointer.  `LLVMGetTypeAttributeValue` extracts the pointee type
 * from a type attribute (e.g. the `%T` in `sret(%T)`).
 *
 * `LLVMIsAFunction` is the isa-style cast used to make the attribute
 * query safe: the LLVM-C attribute APIs only accept function-typed
 * `LLVMValueRef`s, and a callee may be a function pointer loaded from
 * a struct field rather than a function declaration.  Returns the
 * value cast as a function, or NULL when the cast fails. */
LLVMAttributeRef  LLVMGetEnumAttributeAtIndex(LLVMValueRef F, unsigned Idx,
                                              unsigned KindID);
LLVMAttributeRef  LLVMGetStringAttributeAtIndex(LLVMValueRef F, unsigned Idx,
                                                const char *K, unsigned KLen);
LLVMTypeRef       LLVMGetTypeAttributeValue(LLVMAttributeRef A);
LLVMValueRef      LLVMIsAFunction(LLVMValueRef V);


/* ===================================================================
 * Pass Builder (new PM)
 * =================================================================== */

LLVMPassBuilderOptionsRef LLVMCreatePassBuilderOptions(void);
void  LLVMDisposePassBuilderOptions(LLVMPassBuilderOptionsRef Options);
void  LLVMPassBuilderOptionsSetVerifyEach(LLVMPassBuilderOptionsRef Options, LLVMBool VerifyEach);
int   LLVMRunPasses(LLVMModuleRef M, const char *Passes,
                    LLVMTargetMachineRef TM, LLVMPassBuilderOptionsRef Options);


/* ===================================================================
 * Utility
 * =================================================================== */

void LLVMDisposeMessage(char *Message);


/* ===================================================================
 * Debug Info (DWARF via DIBuilder)
 *
 * Enum-typed parameters (LLVMDWARFSourceLanguage, LLVMDWARFEmissionKind,
 * LLVMDWARFTypeEncoding, LLVMDIFlags, LLVMModuleFlagBehavior) are declared
 * here as plain `unsigned`/`int`. The real LLVM-C headers use enums, but
 * those are ABI-compatible with int, and declaring them as integers lets
 * the Cryo C-header extractor map them to u32/i32 (an unknown enum typedef
 * would otherwise map to an opaque pointer and break the call ABI).
 * All parameters are named so the extractor never sees an unnamed pointer.
 * =================================================================== */

LLVMDIBuilderRef LLVMCreateDIBuilder(LLVMModuleRef M);
void LLVMDIBuilderFinalize(LLVMDIBuilderRef Builder);

LLVMMetadataRef LLVMDIBuilderCreateFile(LLVMDIBuilderRef Builder,
    const char *Filename, size_t FilenameLen,
    const char *Directory, size_t DirectoryLen);

LLVMMetadataRef LLVMDIBuilderCreateCompileUnit(LLVMDIBuilderRef Builder,
    unsigned Lang, LLVMMetadataRef FileRef,
    const char *Producer, size_t ProducerLen,
    LLVMBool isOptimized, const char *Flags, size_t FlagsLen,
    unsigned RuntimeVer, const char *SplitName, size_t SplitNameLen,
    unsigned Kind, unsigned DWOId, LLVMBool SplitDebugInlining,
    LLVMBool DebugInfoForProfiling, const char *SysRoot, size_t SysRootLen,
    const char *SDK, size_t SDKLen);

LLVMMetadataRef LLVMDIBuilderCreateSubroutineType(LLVMDIBuilderRef Builder,
    LLVMMetadataRef File, LLVMMetadataRef *ParameterTypes,
    unsigned NumParameterTypes, int Flags);

LLVMMetadataRef LLVMDIBuilderCreateBasicType(LLVMDIBuilderRef Builder,
    const char *Name, size_t NameLen, uint64_t SizeInBits,
    unsigned Encoding, int Flags);

LLVMMetadataRef LLVMDIBuilderCreatePointerType(LLVMDIBuilderRef Builder,
    LLVMMetadataRef PointeeTy, uint64_t SizeInBits, uint32_t AlignInBits,
    unsigned AddressSpace, const char *Name, size_t NameLen);

LLVMMetadataRef LLVMDIBuilderCreateReferenceType(LLVMDIBuilderRef Builder,
    unsigned Tag, LLVMMetadataRef Type);

LLVMMetadataRef LLVMDIBuilderCreateForwardDecl(LLVMDIBuilderRef Builder,
    unsigned Tag, const char *Name, size_t NameLen, LLVMMetadataRef Scope,
    LLVMMetadataRef File, unsigned Line, unsigned RuntimeLang,
    uint64_t SizeInBits, uint32_t AlignInBits, const char *UniqueIdentifier,
    size_t UniqueIdentifierLen);

LLVMMetadataRef LLVMDIBuilderCreateStructType(LLVMDIBuilderRef Builder,
    LLVMMetadataRef Scope, const char *Name, size_t NameLen,
    LLVMMetadataRef File, unsigned LineNumber, uint64_t SizeInBits,
    uint32_t AlignInBits, int Flags, LLVMMetadataRef DerivedFrom,
    LLVMMetadataRef *Elements, unsigned NumElements, unsigned RunTimeLang,
    LLVMMetadataRef VTableHolder, const char *UniqueId, size_t UniqueIdLen);

LLVMMetadataRef LLVMDIBuilderCreateUnionType(LLVMDIBuilderRef Builder,
    LLVMMetadataRef Scope, const char *Name, size_t NameLen,
    LLVMMetadataRef File, unsigned LineNumber, uint64_t SizeInBits,
    uint32_t AlignInBits, int Flags, LLVMMetadataRef *Elements,
    unsigned NumElements, unsigned RunTimeLang, const char *UniqueId,
    size_t UniqueIdLen);

LLVMMetadataRef LLVMDIBuilderCreateMemberType(LLVMDIBuilderRef Builder,
    LLVMMetadataRef Scope, const char *Name, size_t NameLen,
    LLVMMetadataRef File, unsigned LineNo, uint64_t SizeInBits,
    uint32_t AlignInBits, uint64_t OffsetInBits, int Flags,
    LLVMMetadataRef Ty);

LLVMMetadataRef LLVMDIBuilderCreateEnumerator(LLVMDIBuilderRef Builder,
    const char *Name, size_t NameLen, int64_t Value, LLVMBool IsUnsigned);

LLVMMetadataRef LLVMDIBuilderCreateEnumerationType(LLVMDIBuilderRef Builder,
    LLVMMetadataRef Scope, const char *Name, size_t NameLen,
    LLVMMetadataRef File, unsigned LineNumber, uint64_t SizeInBits,
    uint32_t AlignInBits, LLVMMetadataRef *Elements, unsigned NumElements,
    LLVMMetadataRef ClassTy);

LLVMMetadataRef LLVMDIBuilderGetOrCreateSubrange(LLVMDIBuilderRef Builder,
    int64_t LowerBound, int64_t Count);

LLVMMetadataRef LLVMDIBuilderCreateArrayType(LLVMDIBuilderRef Builder,
    uint64_t Size, uint32_t AlignInBits, LLVMMetadataRef Ty,
    LLVMMetadataRef *Subscripts, unsigned NumSubscripts);

LLVMMetadataRef LLVMDIBuilderCreateExpression(LLVMDIBuilderRef Builder,
    uint64_t *Addr, size_t Length);

LLVMMetadataRef LLVMDIBuilderCreateAutoVariable(LLVMDIBuilderRef Builder,
    LLVMMetadataRef Scope, const char *Name, size_t NameLen,
    LLVMMetadataRef File, unsigned LineNo, LLVMMetadataRef Ty,
    LLVMBool AlwaysPreserve, int Flags, uint32_t AlignInBits);

LLVMMetadataRef LLVMDIBuilderCreateParameterVariable(LLVMDIBuilderRef Builder,
    LLVMMetadataRef Scope, const char *Name, size_t NameLen, unsigned ArgNo,
    LLVMMetadataRef File, unsigned LineNo, LLVMMetadataRef Ty,
    LLVMBool AlwaysPreserve, int Flags);

void *LLVMDIBuilderInsertDeclareRecordAtEnd(LLVMDIBuilderRef Builder,
    LLVMValueRef Storage, LLVMMetadataRef VarInfo, LLVMMetadataRef Expr,
    LLVMMetadataRef DebugLoc, LLVMBasicBlockRef Block);

void *LLVMDIBuilderInsertDbgValueRecordAtEnd(LLVMDIBuilderRef Builder,
    LLVMValueRef Val, LLVMMetadataRef VarInfo, LLVMMetadataRef Expr,
    LLVMMetadataRef DebugLoc, LLVMBasicBlockRef Block);

LLVMValueRef LLVMIsAAllocaInst(LLVMValueRef Val);

LLVMMetadataRef LLVMDIBuilderCreateTypedef(LLVMDIBuilderRef Builder,
    LLVMMetadataRef Type, const char *Name, size_t NameLen,
    LLVMMetadataRef File, unsigned LineNo, LLVMMetadataRef Scope,
    uint32_t AlignInBits);

void *LLVMGetEnumAttributeAtIndex(LLVMValueRef F, unsigned Idx, unsigned KindID);

LLVMMetadataRef LLVMDIBuilderCreateFunction(LLVMDIBuilderRef Builder,
    LLVMMetadataRef Scope, const char *Name, size_t NameLen,
    const char *LinkageName, size_t LinkageNameLen, LLVMMetadataRef File,
    unsigned LineNo, LLVMMetadataRef Ty, LLVMBool IsLocalToUnit,
    LLVMBool IsDefinition, unsigned ScopeLine, int Flags, LLVMBool IsOptimized);

LLVMMetadataRef LLVMDIBuilderCreateLexicalBlock(LLVMDIBuilderRef Builder,
    LLVMMetadataRef Scope, LLVMMetadataRef File, unsigned Line, unsigned Column);

void LLVMSetSubprogram(LLVMValueRef Func, LLVMMetadataRef SP);

LLVMMetadataRef LLVMGetSubprogram(LLVMValueRef Func);

LLVMMetadataRef LLVMDIBuilderCreateDebugLocation(LLVMContextRef Ctx,
    unsigned Line, unsigned Column, LLVMMetadataRef Scope,
    LLVMMetadataRef InlinedAt);

LLVMMetadataRef LLVMGetCurrentDebugLocation2(LLVMBuilderRef Builder);
void LLVMSetCurrentDebugLocation2(LLVMBuilderRef Builder, LLVMMetadataRef Loc);

LLVMMetadataRef LLVMValueAsMetadata(LLVMValueRef Val);

void LLVMAddModuleFlag(LLVMModuleRef M, unsigned Behavior,
    const char *Key, size_t KeyLen, LLVMMetadataRef Val);


/* ===================================================================
 * Code made and run in this process (MCJIT)
 *
 * The interpreter calls C, and is called by it, through code made here.
 * An engine owns the modules it is given.
 * =================================================================== */

typedef void *LLVMExecutionEngineRef;
typedef void *LLVMMCJITMemoryManagerRef;

/* The four callbacks, each a function of the C calling convention:
 *   uint8_t *AllocateCodeSection(void *Opaque, uintptr_t Size, unsigned Alignment,
 *                                unsigned SectionID, const char *SectionName)
 *   uint8_t *AllocateDataSection(the same, then LLVMBool IsReadOnly)
 *   LLVMBool FinalizeMemory(void *Opaque, char **ErrMsg), 0 when it is done
 *   void     Destroy(void *Opaque), when the engine is disposed of */
LLVMMCJITMemoryManagerRef LLVMCreateSimpleMCJITMemoryManager(void *Opaque,
    void *AllocateCodeSection, void *AllocateDataSection, void *FinalizeMemory, void *Destroy);
void     LLVMInitializeMCJITCompilerOptions(void *Options, size_t SizeOfOptions);

void     LLVMLinkInMCJIT(void);
LLVMBool LLVMCreateMCJITCompilerForModule(LLVMExecutionEngineRef *OutJIT, LLVMModuleRef M,
    void *Options, size_t SizeOfOptions, char **OutError);
void     LLVMAddModule(LLVMExecutionEngineRef EE, LLVMModuleRef M);
uint64_t LLVMGetFunctionAddress(LLVMExecutionEngineRef EE, const char *Name);
void     LLVMDisposeExecutionEngine(LLVMExecutionEngineRef EE);


#ifdef __cplusplus
}
#endif

#endif /* CRYO_LLVM_BINDINGS_H */
