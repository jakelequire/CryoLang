(* ================================================================ *)
(*  Cryo Language Grammar  -  W3C EBNF                              *)
(*                                                                  *)
(*  This file is the formal counterpart to `docs/cryo.md`.  When    *)
(*  the two disagree, the parser at                                 *)
(*  `compiler/src/compiler/parser/` is the source of truth.         *)
(* ================================================================ *)


(*  Program & Statements ======================================= *)

Program            ::= Directive* Namespace? TopLevelItem*
Namespace          ::= "namespace" QualName ";"

TopLevelItem       ::= Import | Export | ModuleDecl | VarDecl | FunctionDecl
                     | ExternDecl | CHeaderImport | IntrinsicDecl
                     | AggregateDecl | UnionDecl | EnumDecl | TraitDecl
                     | TypeAlias | ImplBlock | StaticAssert | MacroDecl

Statement          ::= VarDecl | FunctionDecl | MacroDecl
                     | AggregateDecl | EnumDecl | TraitDecl
                     | TypeAlias | ImplBlock
                     | If | While | For | "loop" Block | DoWhile
                     | Match | StaticMatch
                     | "break" ";" | "continue" ";" | Return
                     | "unsafe" Block | AsmBlock | Block | Expr ";"
                     | "with_allocator" "(" Expr ")" Block
                       (* the word is a name everywhere else *)

Block              ::= "{" Statement* "}"
ValueBlock         ::= "{" Statement* Expr? "}"
                       (* a block that is a value, a branch of an `if` that is
                          one, and the body of a match arm, a static match arm
                          and a closure: every expression statement ends with
                          `;` but the final one, the one before `}`, which may
                          go without it and is the block's value.  Two
                          expressions side by side are refused (E0100).  The
                          final one may be a Block or an If, which is then the
                          value where its own final expression has no `;`; an
                          If gives one only with an `else` (E0100).  In a
                          closure it is only run: `return` gives its value. *)
Return             ::= "return" Expr? ";"
                       (* the `;` is required before a `}` too (E0100, with a
                          fix that inserts it) *)

(*  Inline assembly.  The block body is raw target assembly (no string
    quoting); a mandatory `![arch(<arch>, <dialect>)]` directive above it
    selects the arch (gating) + dialect, and an optional `![clobber(...)]`
    lists clobbered registers.  `${ ... }` holes bind Cryo operands; bare
    `{` / `}` are literal assembly text (e.g. AVX-512 masks `{k1}`).       *)
AsmBlock           ::= Directive* "asm" "{" AsmBody "}"
AsmBody            ::= (AsmText | AsmOperand)*
AsmOperand         ::= "$" "{" ("=" | "+")? Expr (":" AsmConstraint)? "}"
AsmConstraint      ::= StringLit | "m" | "i" | "r"


(*  Modules, Imports, Directives =============================== *)

ModuleDecl         ::= "internal"? "module" ModuleEntries
ModuleEntries      ::= ModulePath ";"
                     | "{" (ModulePath ";")* "}"
Import             ::= "import" ImportForm ";"
ImportForm         ::= ModulePath "::" "*"
                     | ModulePath "::" "{" ImportEntry ("," ImportEntry)* "}"
                     | ModulePath "as" Ident
                     | ModulePath
ImportEntry        ::= Ident ("as" Ident)?

(*  `as` binds the declaration an entry names under another name; the
    alias names the same declaration, never a spelling looked up again.
    `ModulePath "as" Ident` with one segment names that module.  With two
    or more it names the item its last segment names in the module the
    rest of the path names (`import Toml::parse as tp;` binds what
    `import Toml::{ parse as tp };` binds), or the module registered under
    the whole path when the rest offers no such item; when it names both,
    the import is an error (E0244).  A brace entry naming such a pair,
    aliased or not, is the same error.  A module alias names the module
    itself: `N::f`, `N::T`, `N::T::make`, `N::E::V` and its sub-modules'
    paths (`N::Inner::f`) resolve in it.                                 *)

(*  Symbol re-export.  `ExportForm` is `ImportForm` minus the wildcard:
    a glob re-export is the one form under which an importer's in-scope
    set changes because a CHILD module gained a declaration, with the
    new name written down at neither end.  `ModulePath "::" "*"` stays
    legal as an Import, where its effect is confined to one file.       *)
Export             ::= "export" ExportForm ";"
ExportForm         ::= ModulePath "::" "{" ImportEntry ("," ImportEntry)* "}"
                     | ModulePath "as" Ident
                     | ModulePath

(*  An export entry's `as` binds the declaration in the exporting module
    under the alias, as an import's does, and offers it to the module's
    importers under the alias: `export fmt::{ printf as print };`.
    `export M as V;` offers the module `M` under `V`.                    *)

(*  In the braces of an `#if` or a `#for`, and in a macro's code, `$name` or
    `($...)` may stand for any `Ident` of an import or an export.  A
    `module` line stands in neither.                                     *)

ModulePath         ::= Ident ("::" Ident)*
QualName           ::= PathHead ("::" Ident)*
PathHead           ::= Ident | "This"
                       (* `This` is a keyword, so a path that starts with it
                          (`This::of(..)`, `This::Item`) is spelled out here: it
                          names the enclosing type, with that type's own
                          parameters as its arguments.                       *)

(*  Directives use the bang-bracket form `![name(...)]`.  The leading
    `!` is part of a single `![` token produced by the lexer, so no
    whitespace is permitted between `!` and `[`.                       *)
Directive          ::= "!" "[" Ident DirectiveArgs? "]"
DirectiveArgs      ::= "(" (DirectiveArg ("," DirectiveArg)*)? ")"
DirectiveArg       ::= StringLit | Ident | NumLit | BoolLit
                     | Ident "=" DirectiveArg
                     | Ident "(" (DirectiveArg ("," DirectiveArg)*)? ")"


(*  Declarations =============================================== *)

VarDecl            ::= ("const" | "mut") BindingName ":" Type ("=" Expr)? ";"
                     | ("const" | "mut") BindingName "=" Expr ";"
                     | ("const" | "mut") StructDestructure ":" Type "=" Expr ";"
                     | ("const" | "mut") TuplePattern (":" Type)? "=" Expr ";"
(*  Struct-destructuring binding: moves each named field of a struct value
    into a like-named local.  Idiomatic with a by-value `this` receiver to
    move fields out of a consumed value (see cryo.md S8.3).                *)
StructDestructure  ::= "{" Ident ("," Ident)* "}"
(*  Tuple pattern: moves each element of a tuple value into a local of its
    own; `_` moves an element into a binding no name reaches.  One element
    is written with a trailing comma, `(a,)` (see cryo.md S2.6).           *)
TuplePattern       ::= "(" TupleElement "," ")"
                     | "(" TupleElement ("," TupleElement)+ ","? ")"
TupleElement       ::= "mut"? BindingName | "_" | TuplePattern

FunctionDecl       ::= Visibility? "async"? "function" BindingName Generics?
                       "(" ParamList? ")" ("->" Type)?
                       ("where" WhereClause)? Block

ExternDecl         ::= Visibility? "extern" StringLit "{" ExternItem* "}"
                     | Visibility? "extern" StringLit? "function" Ident
                       "(" ParamList? ")" ("->" Type)? ";"
ExternItem         ::= ExternFn | ExternGlobal
(*  An imported function or global is a top-level declaration of its
    module.  Its own visibility decides its reach; without one it takes
    the visibility written before `extern`, and public when none is. *)
ExternFn           ::= Visibility? "function" Ident
                       "(" ParamList? ")" ("->" Type)? ";"

(*  An imported global: storage the linked library owns.  The type is
    required and an initializer is rejected - there is nothing to infer
    from, and writing one would define the symbol here.  `mut`/`const`
    say what CRYO may do with it, not what the library may.        *)
ExternGlobal       ::= Visibility? ("mut" | "const") Ident ":" Type ";"

(*  C-header import - a named-namespace form of `extern "C"` that
    asks the compiler to invoke clang on the listed headers and pull
    the resulting declarations into the named namespace.            *)
CHeaderImport      ::= "extern" "module" Ident ":=" StringLit
                       "{" CIncludeLine+ "}"
CIncludeLine       ::= "#include" ( "<" /* path */ ">"
                                  | StringLit )

IntrinsicDecl      ::= Visibility? "intrinsic" "function" Ident
                       "(" ParamList? ")" ("->" Type)? (Block | ";")
                     | Visibility? "intrinsic" "function" Ident Generics
                       "(" ParamList? ")" ("->" Type)? ("where" WhereClause)? ";"

(*  A generic intrinsic has no body: it is typed and specialized as a
    generic function, and each call to a specialization is lowered by the
    compiler (`drop_in_place<T>(p: T*)` releases `*p`).                     *)

(*  Compile-time assertion: `cond` is folded after layout; a false or
    non-constant condition is a compile error (E0237).  `cond` may use
    integer/boolean literals, `sizeof`/`alignof`, and arithmetic /
    comparison / logical / bitwise operators.                          *)
StaticAssert       ::= Directive* "static_assert" "(" Expr ("," StringLit)? ")" ";"

ParamList          ::= Param ("," Param)* ("," VariadicParam)?
                     | VariadicParam
Param              ::= BindingName ":" Type
                     | "&this" | "mut" "&this"    (* borrowing receiver *)
                     | "const" "&this"            (* `&this`, written with `const` *)
                     | "this"  | "mut" "this"     (* by-value (consuming) receiver *)
                       (* A method that is not `static` writes its receiver
                          first; one with none is refused (E0118), and one
                          written after another parameter (E0119). *)
VariadicParam      ::= Ident ":" Type "..."         (* any number of arguments, each a Type *)
                     | Ident "..."                  (* as C has it *)

WhereClause        ::= Ident ":" BoundEntry ("+" BoundEntry)*
                       ("," Ident ":" BoundEntry ("+" BoundEntry)*)*
                       (* TraitBound is a possibly-qualified trait name with
                          optional generic arguments - same shape as
                          super-trait references on a `type trait` decl. *)
BoundEntry         ::= TraitBound
                     | "(" (Type ("," Type)*)? ")" "->" Type
                       (* a callable bound, `F: (T) -> U`: values of the
                          subject are called with these parameters and
                          return this type.  At most one per bound
                          (E0101), and the return type is required
                          (E0101). *)
Visibility         ::= "public" | "internal" | "private"


(*  Structs, Enums, Traits, Type Aliases ======================== *)

(* The leading `type` keyword is the canonical form
   (`type struct Foo { ... }`); the bare `struct Foo` form is also
   accepted.  These forms are not part of the grammar: `type class`,
   a list of types after a struct's name `: Base`, `virtual` /
   `override` members, `protected`, a member `Name(..) { }` named by
   its type, a member `~Name() { }`, an initializer `: Base(..)` and
   the `class` tag on an implement head.  The parser reads each only
   to refuse it where it is written (E0117).                          *)

AggregateDecl      ::= "type"? "struct" Ident Generics?
                       DeriveClause?
                       ("where" WhereClause)?        (* bounds on the declaration's own
                                                        parameters; checked per instantiation *)
                       "{" Member* "}"

(* A member's directives come before its visibility, as on an
   implement-block method, an extern function and a top-level item:
   `![inline] public length(&this) -> i64`.                          *)
Member             ::= Directive* Visibility? "static"? (Field | Method)
                     | Visibility? MemberConstant
                     | VisibilityBlock          (* `public:` / `internal:` / `private:`
                                                   labels a run of subsequent members. *)
VisibilityBlock    ::= Visibility ":" (Field | Method | MemberConstant)*

(* A member may be named by a keyword.  A member name is never read as a
   declaration or an operator - what follows it says which member kind it
   is (`(` or `<` a method, `:` a field), and after `.` or `::` the token
   can only be a member name.  This is what lets a bound C struct keep a
   field called `type`, which the binding generator cannot rename without
   breaking the ABI.  The exceptions are the keywords a member position
   reads FIRST: `public`/`internal`/`private` (a visibility label), `static`/`async`
   (a member modifier), `const` followed by a name (a constant: `const:`
   is still a field named `const`, and `const(` a method) and
   `protected`/`virtual`/`override` (refused).
   A bare name - a free function, a variable, a parameter, a pattern
   binding - is read where a statement or an expression begins, so a
   keyword that opens a declaration, a statement or a primary expression
   cannot be one (E0100); see `BindingName`.                           *)
MemberName         ::= Ident | Keyword

(* `this` is also accepted as a parameter name: the by-value receiver.  *)
BindingName        ::= Ident | NameKeyword
NameKeyword        ::= (* a Keyword that opens no declaration, statement
                          or primary expression: `default`, `string`,
                          `from`, `in`, the primitive type names, ... *)

(* A type's constant, reached as `Type::NAME`.  It is written with a
   value (E0248), and with its type on a generic type (E0245).  Refused on
   a type declared in a function body (E0249).                         *)
MemberConstant     ::= "const" Ident (":" Type)? "=" Expr ";"

Field              ::= MemberName ":" Type ("=" Expr)? ";"
Method             ::= "async"? MemberName Generics?
                       "(" ParamList? ")" ("->" Type)?
                       ("where" WhereClause)?
                       (Block | ";")

EnumDecl           ::= "type"? "enum" Ident Generics? (":" Type)?
                       DeriveClause?
                       ("where" WhereClause)?
                       "{" (EnumVariant ("," | ";"))* "}"
                       (* the optional ":" Type is the explicit discriminant
                          base type, e.g. `type enum Foo : i32 { ... }` *)
EnumVariant        ::= Directive* EnumVariantBody
EnumVariantBody    ::= Ident
                     | Ident "=" Expression
                     | Ident "(" Type ("," Type)* ")"
                       (* the Expression after "=" is the variant's
                          discriminant, a compile-time integer folded once
                          names are resolved; one that does not fold is
                          refused (E0065) *)

(* The traits the compiler implements for the type, field by field:
   `Eq`, `Ord`, `Hash`, `Clone`, `Debug` and `Default` (not `Default`
   on an enum).  Read on a union only to refuse it (E0318); written
   after the WhereClause it is refused as out of order (E0101).        *)
DeriveClause       ::= "with" "[" Ident ("::" Ident)* ("," Ident ("::" Ident)*)* ","? "]"

UnionDecl          ::= "type" "union" Ident Generics?
                       ("where" WhereClause)?
                       "{" Member* "}"
                       (* An untagged C-style union: every field overlaps at
                          offset 0, so the union's size is its largest member
                          and its alignment its most-aligned member.  Shares
                          the aggregate Member grammar (fields + methods,
                          including static methods).  Honours `![repr(c)]` /
                          `![align(N)]`.  A union literal initialises EXACTLY
                          one field (`Value { i: 1 }`); members are accessed as
                          `u.field`.  There is no discriminant and it is not
                          matched variant-wise - use `type enum` for a tagged
                          (discriminated) union.  Reading a member other than
                          the one last written is the programmer's
                          responsibility.  Unlike `struct` there is no
                          bare `union Foo` form; the leading `type` is
                          required. *)

TraitDecl          ::= "type" "trait" Ident Generics?
                       (":" TraitBound ("," TraitBound)*)?  (* super-traits *)
                       "{" TraitMember* "}"
TraitBound         ::= Ident GenericArgs?
TraitMember        ::= "static"? "async"? Ident Generics?
                       "(" ParamList? ")" ("->" Type)?
                       ("where" WhereClause)?
                       (Block | ";")     (* body = default impl    *)
                     | "const" Ident ":" Type ("=" Expr)? ";"
                                       (* a constant of every type that
                                          implements the trait; with a value,
                                          an implementation may leave it out *)
                     | AssocTypeDecl
AssocTypeDecl      ::= "type" Ident Generics? (":" TraitBound ("+" TraitBound)*)? ";"
                       (* `type Item;` or `type Item: Copy;`.  A projection
                          `T::Item` is answered by `T`'s bounds, including
                          the traits a bound's trait inherits; one no bound
                          declares is an error (E0203).                     *)

TypeAlias          ::= "type" Ident Generics? "=" Type ";"


(*  Implementation Blocks & Generics =========================== *)

(*  Two shapes: inherent impl (no `trait ... for`) and trait impl
    (with `trait ... for`).  Both may carry leading `<T, ...>`
    generic parameters on the impl head, an optional kind tag
    (`struct`/`enum`/`union`) on the target, and generic arguments
    on the target type.                                              *)

ImplBlock          ::= "implement" ( Generics | "<" ">" )?
                       (* a leading list, even the empty one, makes
                          the target's GenericArgs arguments; without
                          one an inherent head declares them *)
                       ( "trait" Type "for" )?
                       ("enum" | "struct" | "union")?
                       (* the kind of the type named after it; any
                          other is refused (E0319) *)
                       TargetType
                       ("where" WhereClause)?
                       "{" MethodImpl* "}"
TargetType         ::= QualName GenericArgs?
                       (* a QualName naming an alias names its target,
                          which must be a struct, an enum, a union or a
                          primitive (E0320) *)
                     | Primitive
                     | "()"                              (* unit type *)
                     | "(" Type "," ( Type ("," Type)* ","? )? ")"
                       (* a tuple, in an implementation of a trait and
                          with no kind before it; elsewhere it is
                          refused (E0104) *)

MethodImpl         ::= Directive* Visibility? "static"? "async"?
                       Ident Generics?
                       "(" ParamList? ")" ("->" Type)?
                       ("where" WhereClause)? Block
                     | "type" Ident Generics? "=" Type ";"   (* binds a trait's associated type *)
                     | Visibility? MemberConstant  (* the type's own constant, or one
                                                       the trait declares *)

Generics           ::= "<" GenericParam ("," GenericParam)* ">"
GenericParam       ::= Ident (":" BoundEntry ("+" BoundEntry)*)? ("=" Type)?
                     | "const" Ident ":" Type ("=" ConstantArg)?
                       (* A `const` parameter stands for a constant: its
                          Type is an integer type, `boolean` or `char`.
                          `<T: Ord + Hash>` is the WhereClause entry
                          `T: Ord + Hash`, and merges with the declaration's
                          own WhereClause; it is accepted wherever a
                          WhereClause is (not on a trait or a type alias).
                          The optional "=" Type is a default type argument,
                          e.g. `<A = GlobalAllocator>`, `<Rhs = This>` on a
                          trait; a parameter without one may not follow one
                          with one (E0321). *)
GenericArgs        ::= "<" (Type | ConstantArg) ("," (Type | ConstantArg))* ">"
ConstantArg        ::= "-"? NumLit | BoolLit | CharLit
                       (* the name of a constant is written as a Type *)
TurbofishArgs      ::= "::" "<" TypeArg ("," TypeArg)* ">"
                       (* generic arguments in EXPRESSION position: `<`
                          opens them only immediately after `::`, and is
                          the comparison operator anywhere else in an
                          expression.  `Vec::<i32>::new()`, `f::<T>(x)`,
                          `o.m::<T>()`, `Pair::<A, B> { .. }`, `f::<T>` as a
                          value.  Type position uses GenericArgs directly. *)
TypeArg            ::= Type | ConstantArg | "_"
                       (* `_` leaves that argument to inference; a list
                          writes one TypeArg for each type parameter (one
                          with a default may be left off the end).  `_`
                          anywhere else, inside a TypeArg included, is
                          parsed and refused. *)


(*  Expressions ================================================ *)

(* Operators and their precedence/associativity are summarised below. *)

Expr               ::= Assign
Assign             ::= Coalesce (AssignOp Assign)?
AssignOp           ::= "=" | "+=" | "-=" | "*=" | "/=" | "%="
                     | "&=" | "|=" | "^=" | "<<=" | ">>="
Coalesce           ::= Pipe ("??" Coalesce)?            (* null-coalescing, right-assoc *)
Pipe               ::= Conditional (("|>" | "<|") Conditional)*   (* pipeline, left-assoc *)

Conditional        ::= BinaryExpr ("?" Expr ":" Conditional)?
BinaryExpr         ::= ".." (BinaryExpr)?    (* ..b and a bare .. : RangeTo, RangeFull *)
                     | UnaryExpr (BinOp UnaryExpr | "..")*
                                        (* a postfix ".." is a..: RangeFrom; it
                                           and a bare ".." take no operand where
                                           the next token is "]" ")" "," ";" "}" *)
BinOp              ::= "||" | "&&" | "|" | "^" | "&"
                     | "==" | "!=" | "<" | ">" | "<=" | ">=" | "<=>"
                     | "<<" | ">>" | "+" | "-" | "*" | "/" | "%"
                     | ".." | "..="     (* range constructors: a..b, a..=b *)

UnaryExpr          ::= UnaryOp UnaryExpr
                     | PostfixExpr ("as" Type)*
UnaryOp            ::= "-" | "!" | "&" | "*" | "~" | "++" | "--"

PostfixExpr        ::= Primary PostfixOp*
PostfixOp          ::= "(" ArgList? ")"
                     | "!" TurbofishArgs? "(" MacroArgs? ")"
                       (* the call of a macro, after its name: `check!(x)`,
                          `a::check!(x)`, `value.check!(x)`.  Type arguments
                          before the `!`, and arguments in other brackets,
                          are refused (E0111, E0100) *)
                     | "[" Expr "]"
                     | "." MemberName TurbofishArgs?  (* `.` auto-derefs pointers; there is no `->` operator *)
                     | "::" MemberName TurbofishArgs?
                     | "?"                              (* error propagation / try *)
                     | "++" | "--"

ArgList            ::= Arg ("," Arg)* ("," "..." Expr)? | "..." Expr
                       (* `...` gives the elements of a list, one by one.  What
                          only a macro's call is given, MacroArgs under Macros,
                          is read here too, and refused (E0111) *)
Arg                ::= (MemberName ":")? Expr         (* by the name of its parameter, after
                                                         those given in order (E0214) *)

Primary            ::= Literal
                     | "null" | "this"
                     | Ident
                     | QualName
                     | Ident TurbofishArgs ("(" ArgList? ")")?
                     | QualName TurbofishArgs ("(" ArgList? ")")?
                     | StructLit
                     | ArrayLit
                     | NewExpr
                     | "sizeof"  "(" Type ")"
                     | "alignof" "(" Type ")"
                     | "typeof"  "(" Expr ")"
                     | IfExpr
                     | Match
                     | StaticMatch
                     | Lambda
                     | "delete" Expr           (* frees a `new` allocation; see cryo.md section 14.2 *)
                     | "await"  Expr           (* only inside an `async` body; see cryo.md section 18 *)
                     | "yield"  Expr?          (* parsed; no generator semantics yet (cryo.md section 21) *)
                     | ValueBlock
                       (* not where a statement begins, where `{` opens a
                          Block that is all of the statement, and not in a Cond
                          without parentheses, where it opens the body: write
                          `({ ... })` there (E0102).  Braces that hold
                          `name: value` need the struct's name before them
                          (E0102) *)
                     | "(" Expr ")"
                     | "(" Expr "," ")"                   (* a one-element tuple *)
                     | "(" Expr ("," Expr)+ ","? ")"      (* a tuple *)
                     | "()"                               (* the unit value *)
                     | ImplQualPath
                     | Insertion | Run | CodeValue        (* see Macros *)

ImplQualPath       ::= "(" Type "for" Type ")" "::" MemberName TurbofishArgs?
                       (* the member of the first Type's (a trait's)
                          implementation for the second: `(Beta for P)::make`.
                          The second Type is a name with optional GenericArgs
                          or a primitive, as an `implement trait ... for`
                          head's target is.  Decided by the `for` at the
                          group's own depth, which no expression carries. *)

Lambda             ::= "move"? "(" (LambdaParam ("," LambdaParam)*)? ")"
                       ("->" Type Block          (* function literal; captures
                                                    its environment by value-copy
                                                    for Copy types and by move
                                                    otherwise.  `move` makes the
                                                    move-capture explicit. *)
                       | ("->" Type)? "=>" Expr) (* a body that is one value,
                                                    and its type where none is
                                                    written *)
LambdaParam        ::= Ident (":" Type)?

StructLit          ::= Ident TurbofishArgs?
                       "{" (FieldValue ("," FieldValue)* ","?)? "}"
                       (* The shorthand `{ field }` form takes an Ident only:
                          it means `{ field: field }`, and a keyword binds no
                          local for it to name.                              *)
FieldValue         ::= MemberName ":" Expr | Ident
                     | Form                              (* `#if` or `#for`: what its
                                                            braces hold are
                                                            FieldValues too *)
ArrayLit           ::= "[" (Expr ("," Expr)*)? "]"
                     | "[" Expr ";" Expr "]"
NewExpr            ::= "new" Type ("(" ArgList? ")")?
                       (* with arguments, the value of the call `Path(args)`
                          is placed: a variant's, a static method's, a
                          function's.  Generic arguments before the last
                          segment are the scope's, `new Cell<i32>::make(5)`.
                          Without them, a unit variant `new E::V`; a type
                          alone names no value and is refused (E0200)     *)
                     | "new" Type "[" Expr "]"
                     | "new" Type "{" Ident ":" Expr
                                  ("," Ident ":" Expr)* ","? "}"
IfExpr             ::= "if" Test ValueBlock
                       "else" (IfExpr | ValueBlock)
                       (* the `else` is required: every branch gives a value *)


(*  Control Flow =============================================== *)

(* Cond: the `()` around a condition are OPTIONAL.  With parens, any
   expression is allowed.  Without parens, a *bare* struct literal is
   suppressed so the following `{` reads as the body, and so is a block that is
   a value - wrap either in `()` (or nest it inside a call) to use one. *)
Cond               ::= "(" Expr ")" | Expr

(* The condition of an `if` and of a `while` may test a pattern.  The value
   and each condition after it hold no operator that binds looser than `&&`
   outside parentheses, and the value no `&&`.                            *)
Test               ::= Cond | PatternTest | "(" PatternTest ")"
PatternTest        ::= ("const" | "mut") Pattern ("|" Pattern)* "=" Expr
                       ("&&" Expr)*

If                 ::= "if" Test Block
                       ("else" "if" Test Block)*
                       ("else" Block)?
While              ::= "while" Test Block
DoWhile            ::= "do" Block "while" Cond ";"
For                ::= "for" "("? ForInit Expr ";" Expr ")"? Block   (* C-style *)
                     | "for" "("? Ident "in" Expr ")"? Block         (* for-in over an iterable *)
                     | "for" "("? TuplePattern "in" Expr ")"? Block  (* for-in taking each item apart *)
                       (* the `(` and `)` are optional but must be balanced *)
ForInit            ::= VarDecl | Ident ":" Type ("=" Expr)? ";"

Match              ::= "match" Cond "{" MatchArm* "}"
MatchArm           ::= Pattern ("|" Pattern)* Guard? "=>" (ValueBlock | Expr ","?)
Guard              ::= "if" Cond   (* checked after the pattern matches *)

StaticMatch        ::= "static" "match" "(" Type ")" "{" StaticMatchArm* "}"
                       (* compile-time type dispatch; usable in statement or
                          expression position inside a generic body *)
StaticMatchArm     ::= (Type ("|" Type)* | "_") "=>" (ValueBlock | Expr)
                       (* one or more `|`-separated types share the arm's body;
                          `_` is the wildcard default *)


(*  Patterns =================================================== *)

(* Or-patterns are written at the arm level (see MatchArm) - a
   single Pattern node never contains `|` itself.                  *)

Pattern            ::= "_"
                     | Literal
                     | Ident                              (* binding *)
                     | QualName ("(" PatElem ("," PatElem)* ")")?  (* enum *)
                     | "This" "::" Ident ("(" PatElem ("," PatElem)* ")")?
                                                          (* a variant or constant
                                                             of the type the pattern
                                                             is written in *)
                     | Primitive "::" Ident               (* a primitive's
                                                             constant, `u32::MAX` *)
                     | QualName TurbofishArgs "::" Ident  (* a generic type's
                                                             constant,
                                                             `Ring::<u8>::SLOTS` *)
                     | RangeBound "..=" RangeBound        (* range, both bounds
                                                             included and the
                                                             same kind: char or
                                                             integer literal *)
                     | MatchTuplePattern                  (* tuple *)
                     | StructPattern                      (* struct *)
RangeBound         ::= CharLit | "-"? IntLit
(* A `match` arm's tuple pattern is a TuplePattern whose elements may also
   be literals, ranges, constants and variants, each testing its element;
   one with none matches every tuple of its arity.  A BindingName naming a
   constant where the pattern is written is that constant.              *)
MatchTuplePattern  ::= "(" MatchTupleElement "," ")"
                     | "(" MatchTupleElement ("," MatchTupleElement)+ ","? ")"
MatchTupleElement  ::= "mut"? BindingName | "_" | Literal
                     | RangeBound "..=" RangeBound
                     | (QualName | "This" "::" Ident) ("(" PatElem ("," PatElem)* ")")?
                     | Primitive "::" Ident
                     | QualName TurbofishArgs "::" Ident
                     | MatchTuplePattern
                     | StructPattern
(* A struct pattern names every field once, or ends with `..`.  A field
   written alone binds a new local of its name, whatever else has the name;
   after `:` a BindingName naming a constant is that constant.            *)
StructPattern      ::= (QualName | "This") "{" (FieldPattern ("," FieldPattern)*
                       ("," "..")? ","? | "..")? "}"
FieldPattern       ::= "mut"? BindingName
                     | Ident ":" PatElem
(* A PatElem may itself be a (qualified) enum, tuple or struct pattern,
   giving nested destructuring: `Some(Some(n))`, `Branch(Leaf(x), r)`,
   `Some((k, v))`.                                                       *)
PatElem            ::= "_" | "mut"? Ident | Literal
                     | RangeBound "..=" RangeBound
                     | (QualName | "This" "::" Ident) ("(" PatElem ("," PatElem)* ")")?  (* nested *)
                     | Primitive "::" Ident
                     | QualName TurbofishArgs "::" Ident
                     | MatchTuplePattern
                     | StructPattern


(*  Macros ===================================================== *)

(* The parser reads everything in this section.  A macro is declared, exported
   and imported like a function, and called with a `!` after its name; the
   names in it are resolved where it is declared.  A macro declared
   in a function is there for what follows it in its block (E0202), and an
   attribute is declared outside every function (E0111).
   What nothing expands yet is refused where it is written (E0120):
   an insertion that names a declaration or what a struct literal makes where
   neither a piece of code nor a `#for` around declarations or members holds
   it, one that is a pattern alone, one that names an argument, and what `#` begins except `#return`, `#const`
   among statements, `#if` and `#for` among the declarations of a file,
   the members of what a file declares, statements, the arms of a `match`, the
   elements of an array or a tuple, the fields of a struct literal and the arguments of a
   call, a macro's too,
   `#error` and `#warning` in a body and among the declarations of a file, a
   call of the program's own function where a value, a statement, a type, a
   declaration of a file or a member of one is, `#type T` as a value,
   `#block { ... }` and `#expression ...` too, what makes a text into code, the types `#field`, `#variant`,
   `#function`, `#parameter`, `#constant`, `#type`, `#expression`, `#block` and `#loop` of
   what code that runs while compiling holds, and the last four of a macro's parameters.  *)

MacroDecl          ::= Visibility? "macro" MemberName Generics?
                       "(" MacroParams? ")" ("where" WhereClause)? CodeBlock
                       (* a macro writes no return type (E0111): its value is
                          its last expression, written without `;` *)
                     | Visibility? "macro" "![" MemberName ("(" MacroParams? ")")? "]"
                       (";" | "on" MemberName ":" CodeKind CodeBlock)
                       (* an attribute, used as `![name]` or `![name(...)]`.
                          One that ends in `;` only marks what it is written
                          on; the other names what it is written on, which is
                          a `#struct`, a `#union`, an `#enum`, a `#function`,
                          a `#field` or a `#variant` (E0111) *)
MacroParams        ::= MacroParam ("," MacroParam)* ","?
MacroParam         ::= (BindingName | "this") ":" Type "..."?
                       (* a CodeKind is a Type; with `...` the parameter takes
                          any number of arguments, each of the type before it,
                          and is the last (E0111).
                          The first may be named `this`, and is then a Type
                          that is no CodeKind: the macro may be called on a
                          value (E0111) *)
CodeKind           ::= "#" ("expression" | "type" | "struct" | "enum" | "function" | "field" | "variant" | "parameter")
                     | "#" ("block" | "loop") ("(" (Type ("," Type)*)? ")")?
                       (* the types are those of the values the block is given *)
CodeBlock          ::= "{" (Statement | TopLevelItem)* Expr? "}"
                     | "{" (Member | TraitMember | MethodImpl | EnumVariant ";")* "}"
                       (* code that is pasted: it may hold any item a file does,
                          or what the braces of a type, a trait or an implement
                          block do.  EnumVariants that are statements too, `A;`
                          and `A(b);`, are what the place they are put in holds *)

(* What a macro's code inserts.  An Insertion stands wherever a name does - of
   a declaration, a member, a type, a pattern, a segment of a path - and
   wherever an expression, a type or a pattern does; followed by `;` it
   stands for declarations, members or statements.  `$` takes the name alone, so a
   member of what it names is inserted as `($field.type)`: in an expression
   `$field.type` is the member `type` of what is inserted, and as a type it
   is refused (E0111).  An item of a list is inserted as `($parts[0])`, and
   `$part[0]` is an element of what the code gives that is inserted.  Any
   other parentheses group, as everywhere:
   `($x + 1) * 2` inserts `x`, adds 1 and doubles the sum.              *)
Insertion          ::= "$" MemberName
                     | "(" "$" MemberName ")"
                     | "(" "$" InsertedMember ")"
                     | "(" "$" InsertedText ")"
InsertedMember     ::= Expr                              (* a MemberName and a path of
                                                            members and items of it,
                                                            `$x.y.z` or `$x[0].y`;
                                                            `($x.y + 1)` and
                                                            `($x.y())` group *)
InsertedText       ::= Expr                              (* a sum, a string literal
                                                            beside one of its "+" *)

(* What decides, while compiling, which entries a list has.  `Entries` is
   what the list around the form holds, and a form may stand among the
   entries of any of these: a file's items, a block's statements, the members
   of a struct, a union, a trait, an implement block or an extern block, the
   variants of an enum, the arms of a `match` or a `static match`, the
   elements of an array or a tuple, the arguments of a call and the fields of a
   struct literal.  After a form in an array or a tuple, among arguments or
   among the fields of a literal the `,` may be left out.  Parentheses around
   a `#for` make a tuple whatever it leaves; around an `#if` alone they make
   none, and are refused (E0102).                                          *)
Form               ::= FormIf | FormFor
                     | "#" VarDecl                       (* `#const` alone *)
                     | "#" "return" Expr? ";"            (* leaves the function the
                                                            macro is called in *)
                     | "#" "replace" Expr "{" Entries "}"
                       (* `#return` stands among statements only (E0111), and
                          `#replace` among what an attribute adds (E0111).  Its
                          Expr is the name after `on`, and its braces hold what
                          those of the thing replaced do: a function's hold
                          statements. *)
FormIf             ::= "#" "if" Cond "{" Entries "}"
                       ("#" "else" (FormIf | "{" Entries "}"))?
                       (* the second `#` of `#else #if` is required (E0100) *)
FormFor            ::= "#" "for" "("? (BindingName | TuplePattern) "in" Expr ")"? "{" Entries "}"

(* A function run while compiling.  A Run is an expression or a type; followed
   by `;` it stands for declarations, members or statements, and so does a
   macro's call.  `error`, `warning` and
   `original` right after the `#` are the language's own, and so are `execute`
   before a `{` and a kind of code before `::`; a function that has one of those names is called by a path
   (`#checks::error()`).                                                   *)
Run                ::= "#" ("error" | "warning") "(" MacroArgs? ")"
                     | "#" "original" "(" ")"            (* in the braces of a function's
                                                            `#replace` alone (E0111) *)
                     | "#" "execute" Block               (* `return` leaves the Block and
                                                            gives its value; no `;` follows
                                                            one that stands for declarations,
                                                            members or a statement    *)
                     | "#" QualName TurbofishArgs? "(" MacroArgs? ")"

(* A piece of code as a value: an expression.                               *)
CodeValue          ::= "#" "block" CodeBlock
                     | "#" "expression" (Expr | "{" Expr "}")
                     | "#" "type" (Type | "{" Type "}")
                     | "#" ("block" | "expression" | "type") "::" "parse" "(" Expr ")"
                       (* the code that a text spells: statements, one Expr or
                          one Type.  The text holds no Insertion (E0111).    *)
                     | Directive                         (* an attribute, to ask for
                                                            what is written *)

MacroArgs          ::= MacroArg ("," MacroArg)* ","?
MacroArg           ::= (MemberName ":")? MacroArgValue | Form
MacroArgValue      ::= Expr
                     | ("(" (MemberName ("," MemberName)*)? ")")? CodeBlock
                       (* a block, after the names of the values it is given.
                          One with no names is a value too, and is an Expr
                          where more of one follows it: `f({ 1 } + 2)` *)
                     | Type
                       (* a type no expression is spelled like: one marked
                          `const`, `mut` or `virtual`, or one that ends in `*`
                          or `>` *)


(*  Types & Literals =========================================== *)

(* `&` takes everything to its right, and `*` and `?` bind to the type
   before them, so `(&T)*` needs its parentheses and `&T*` is `&(T*)`.  An
   array is written only in brackets: a type followed by `[` is refused
   (E0104), with the bracketed spelling as its fix.                          *)
Type               ::= Type "*"                            (* pointer, read-only *)
                     | PointerMark ( BaseType | "[" Type ( ";" Expr )? "]" ) "*" ("*")*
                                                           (* marked pointer: the keyword
                                                              marks the pointee of the first
                                                              `*`, so `mut u8**` is a pointer
                                                              to writable pointers; a `mut`
                                                              no `*` follows is refused (E0100) *)
                     | PointerMark "(" Type ")" "*" ("*")*  (* marked pointer to a pointer, a
                                                              borrow or a function type: the
                                                              group is one such type,
                                                              `mut (mut u8*)*`,
                                                              `mut (&T)*`, `mut ((i32) -> void)*`;
                                                              any other group is
                                                              refused (E0104), and so is one no
                                                              `*` follows (E0100) *)
                     | "&" "mut"? Type                     (* reference *)
                     | "mut" "&" Type                      (* mut-ref alt form *)
                     | "mut"? "&&" "mut"? Type             (* two references: `&&` is one
                                                              token, read in a type as
                                                              `& &`; a `mut` before it marks
                                                              the outer reference, one after
                                                              it the inner *)
                     | "const" "&" Type                    (* `&T`, written with `const` *)
                     | "volatile" ( BaseType | "(" Type ")" )
                                                           (* volatile place: `*` binds after
                                                              it, so `volatile T*` points at
                                                              one and `volatile (T*)` is one;
                                                              a mark of a pointer stands
                                                              before it, `mut volatile T*`
                                                              (cryo.md section 14.5) *)
                     | "[" Type "]"                        (* dynamic array *)
                     | "[" Type ";" Expr "]"               (* fixed array; the length is a
                                                              compile-time integer *)
                     | "(" Type ")"                        (* grouping *)
                     | "(" Type ("," Type)* ","? ")"       (* tuple - needs >=2 elements
                                                              OR a trailing comma; `(T)`
                                                              is grouping, not a 1-tuple *)
                     | "(" (Type ("," Type)*)? ")" "->" Type  (* fn (the `->` disambiguates) *)
                     | "()"                                (* unit (also the empty tuple) *)
                     | Type "?"                            (* optional: T? desugars to Option<T> *)
                     | "implement" QualName GenericArgs?   (* opaque: implement Trait (see cryo.md section 2.11) *)
                     | "virtual" "mut"? "&" BaseType       (* trait object, borrowed; the
                                                              BaseType names a trait and
                                                              writes its arguments
                                                              (cryo.md section 10.7) *)
                     | "virtual" BaseType "*"              (* trait object pointer; the `*`
                                                              belongs to the object, so
                                                              `virtual T**` points at one *)
                     | "virtual" BaseType ObjectBounds?    (* the value behind a trait object,
                                                              the argument of a `Box` *)
                     | "virtual" "mut"? "&" FunctionType   (* an object of a value that is
                                                              called so *)
                     | "virtual" "(" FunctionType ")" "*"
                     | "virtual" FunctionType ObjectBounds?
                     | CodeKind | Insertion | Run          (* see Macros *)
                     | BaseType
FunctionType       ::= "(" (Type ("," Type)*)? ")" "->" Type
ObjectBounds       ::= "where" QualName ("+" QualName)*    (* `Send` and `Sync` only *)
PointerMark        ::= "const"                             (* the pointee is only read, as
                                                              with no mark *)
                     | "mut"                               (* the pointee is written *)
BaseType           ::= Primitive | "This" | QualName GenericArgs?
Primitive          ::= "void" | "boolean" | "char" | "string"
                     | "int"  | "i8" | "i16" | "i32" | "i64" | "i128"
                     | "uint" | "u8" | "u16" | "u32" | "u64" | "u128"
                     | "float" | "f32" | "f64" | "double"
                     | "usize" | "isize"
                     | "never"                           (* the type of an expression that
                                                          does not finish: a call to a
                                                          `-> never` function *)

Literal            ::= NumLit | StringLit | CharLit | BoolLit
NumLit             ::= IntLit | FloatLit
IntLit             ::= (DecLit | HexLit | BinLit | OctLit) TypeSuffix?
DecLit             ::= /* [0-9][0-9_]*                          */
HexLit             ::= /* 0[xX][0-9a-fA-F][0-9a-fA-F_]*         */
BinLit             ::= /* 0[bB][01][01_]*                       */
OctLit             ::= /* 0[oO][0-7][0-7_]*                     */
FloatLit           ::= /* [0-9][0-9_]*\.[0-9][0-9_]*([eE][+-]?[0-9]+)? */
                       FloatSuffix?
TypeSuffix         ::= "u8" | "u16" | "u32" | "u64" | "u128"
                     | "i8" | "i16" | "i32" | "i64" | "i128"
                     | "usize" | "isize" | FloatSuffix
FloatSuffix        ::= "f32" | "f64"
StringLit          ::= /* "..."  with implemented escapes; an f-prefix  */
                       /* (f"...{expr}...") is an interpolated string    */
                       /* literal - see cryo.md section 1.4.                    */
                     | /* r"..." with no escapes: any byte but a `"`     */
                     | /* r#"..."# with one or more `#`, as many on each */
                       /* side: any byte, up to a `"` with that many     */
CharLit            ::= /* '.'    with implemented escapes           */
BoolLit            ::= "true" | "false"
Ident              ::= /* [a-zA-Z_][a-zA-Z0-9_]*                */


(*   Operator Precedence  (lowest to highest) ==================    *)
(*   Mirrors cryo.md section 5.7; the parser is the source of truth.      *)
(*                                                                  *)
(*    1   =  +=  -=  *=  /=  %=  &=  |=  ^=  <<=  >>=     right      *)
(*    2   ??   (null-coalescing)                         right      *)
(*    3   |>  <|   (pipeline)                            left       *)
(*    4   ?:   (ternary)                                 right      *)
(*    5   ..  ..=   (range)                              left       *)
(*    6   ||                                             left       *)
(*    7   &&                                             left       *)
(*    8   |                                              left       *)
(*    9   ^                                              left       *)
(*   10   &                                              left       *)
(*   11   ==  !=                                         left       *)
(*   12   <  >  <=  >=  <=>                              left       *)
(*   13   <<  >>                                         left       *)
(*   14   +  -                                           left       *)
(*   15   *  /  %                                        left       *)
(*   16   as                                             left       *)
(*   17   -  !  &  *  ~  ++  --  (prefix)  new  delete   right      *)
(*   18   ()  []  .  ::  ?  ++  --  (postfix)            left       *)


(*   Reserved Keywords =========================================    *)
(*                                                                  *)
(*  These names are reserved by the lexer.  Any of them may name a  *)
(*  member (`MemberName`); only those in `NameKeyword` may name a   *)
(*  free function or a binding.  Some (e.g. `from`, `yield`, `auto`, `tuple`) *)
(*  are lexed but have no semantics yet - see section 21 of         *)
(*  `cryo.md` for the reserved-syntax table.  `async` and `await`   *)
(*  are implemented (cryo.md section 18).                           *)
(*                                                                  *)
(*  alignof    as         asm        async     auto      await     *)
(*  boolean    break      char       class     const     continue  *)
(*  default    delete     do         double    else      enum      *)
(*  export     extern     f32        f64       false     float     *)
(*  for        from       function   i8        i16       i32       *)
(*  i64        i128       if         implement import    in        *)
(*  inline     int        internal   intrinsic loop      match     *)
(*  module                                                          *)
(*  move       mut        namespace  never     new       null      *)
(*  optional   override   private    protected public    return    *)
(*  sizeof     static     string     struct    this      This      *)
(*  trait      true       tuple      type      typeof    u8        *)
(*  u16        u32        u64        u128      uint      union     *)
(*  unsafe     unsigned   virtual    void      volatile  where     *)
(*  while                                                           *)
(*  with       yield                                               *)