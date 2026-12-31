" The colours of Cryo.
if exists('b:current_syntax') | finish | endif

let s:save_cpo = &cpoptions
set cpoptions&vim

syntax case match
syntax sync minlines=200

" Words
syntax keyword cryoConditional if else match default
syntax keyword cryoRepeat      while for in loop do
syntax keyword cryoStatement   break continue return yield await
syntax keyword cryoKeyword     function where as with move macro implement intrinsic new delete asm static_assert
syntax keyword cryoStructure   struct union enum trait type
syntax keyword cryoInclude     namespace module import export from
syntax keyword cryoStorage     const mut static volatile virtual inline async unsafe extern public internal private
syntax keyword cryoOperator    sizeof alignof typeof
syntax keyword cryoReserved    class protected override
syntax keyword cryoBoolean     true false
syntax keyword cryoConstant    null
syntax keyword cryoSelf        this This
syntax keyword cryoType        void boolean char string int uint float double never usize isize
syntax keyword cryoType        i8 i16 i32 i64 i128 u8 u16 u32 u64 u128 f32 f64

" Names
syntax match cryoTypeName  "\<\u\w*\>"
syntax match cryoConstant  "\<\u[A-Z0-9_]\{2,}\>"
syntax match cryoCall      "\<[a-z_]\w*\ze\s*\%(::\s*<[^<>()]*>\s*\)\?("
" A name everywhere but where it opens a block.
syntax match cryoStatement "^\s*\zswith_allocator\ze\s*(.*)\s*{"
syntax match cryoFunction  "\%(\<function\s\+\)\@<=\h\w*"
" A word of the language after `::` or `.` is a name like any other.
syntax match cryoMember    "\%(::\|\.\@1<!\.\)\s*\%(default\|from\|type\|module\|import\|namespace\|export\|where\|as\|in\|do\|loop\|match\|yield\|new\|delete\|with\|move\|struct\|enum\|trait\|union\|function\|macro\)\>"

" Macros, and code that runs while compiling
syntax match cryoMacro     "\<\%(\%(return\|if\|while\|match\|in\|await\)!\)\@!\h\w*!\ze\s*\%((\|::\s*<\)"
syntax match cryoMacro     "\%(\<macro\s\+\)\@<=\h\w*"
syntax match cryoCompileTime "#\h\w*"
syntax match cryoInserted  "\$\h\w*"

" Attributes
syntax region cryoAttribute matchgroup=cryoAttributeMark start="!\[" end="\]" contains=cryoString,cryoRawString,cryoNumber,cryoBoolean,cryoMacro,cryoCompileTime,cryoInserted,cryoAttributeList
syntax region cryoAttributeList start="\[" end="\]" contained contains=cryoString,cryoNumber,cryoAttributeList

" Numbers
syntax match cryoNumber "\<0[xX]\x[0-9a-fA-F_]*\%([iu]\%(8\|16\|32\|64\|128\|size\)\)\?\>"
syntax match cryoNumber "\<0[bB][01][01_]*\%([iu]\%(8\|16\|32\|64\|128\|size\)\)\?\>"
syntax match cryoNumber "\<0[oO]\o[0-7_]*\%([iu]\%(8\|16\|32\|64\|128\|size\)\)\?\>"
syntax match cryoNumber "\<\d[0-9_]*\%([iu]\%(8\|16\|32\|64\|128\|size\)\|f32\|f64\)\?\>"
syntax match cryoFloat  "\<\d[0-9_]*\.\d[0-9_]*\%([eE][+-]\?\d\+\)\?\%(f32\|f64\)\?\>"
syntax match cryoFloat  "\<\d[0-9_]*[eE][+-]\?\d\+\%(f32\|f64\)\?\>"

" Texts and characters
syntax match  cryoEscape contained "\\\%([nrtab0fv\\'"]\|x\x\{2}\|u{\x\+}\|\o\{1,3}\)"
syntax region cryoString start=+"+ skip=+\\.+ end=+"+ contains=cryoEscape,@Spell
syntax region cryoFormatted start=+\<f"+ skip=+\\.+ end=+"+ contains=cryoEscape,cryoBrace,cryoHole,@Spell
syntax region cryoHole contained matchgroup=cryoHoleMark start="{" end="}" contains=@cryoInHole
syntax region cryoHoleBlock contained transparent start="{" end="}" contains=@cryoInHole
syntax cluster cryoInHole contains=ALLBUT,cryoHole,cryoEscape,cryoBrace,cryoTodo,cryoAttributeList,@Spell
syntax match  cryoBrace  contained "{{\|}}"
syntax region cryoRawString start=+\<r\z(#*\)"+ end=+"\z1+ contains=@Spell
syntax match  cryoCharacter "'\%([^'\\]\|\\\%([nrtab0fv\\'"]\|x\x\{2}\|u{\x\+}\|\o\{1,3}\)\)'" contains=cryoEscape

" Comments
syntax keyword cryoTodo contained TODO FIXME NOTE
syntax region cryoComment start="//"  end="$" contains=cryoTodo,@Spell
syntax region cryoComment start="/\*" end="\*/" contains=cryoTodo,@Spell
syntax region cryoDocumentation start="///" end="$" contains=cryoTodo,@Spell
syntax region cryoDocumentation start="/\*\*/\@!" end="\*/" contains=cryoTodo,@Spell

highlight default link cryoConditional   Conditional
highlight default link cryoRepeat        Repeat
highlight default link cryoStatement     Statement
highlight default link cryoKeyword       Keyword
highlight default link cryoStructure     Structure
highlight default link cryoInclude       Include
highlight default link cryoStorage       StorageClass
highlight default link cryoOperator      Operator
highlight default link cryoReserved      Error
highlight default link cryoBoolean       Boolean
highlight default link cryoConstant      Constant
highlight default link cryoSelf          Special
highlight default link cryoType          Type
highlight default link cryoTypeName      Type
highlight default link cryoCall          Function
highlight default link cryoFunction      Function
highlight default link cryoMacro         Macro
highlight default link cryoCompileTime   PreProc
highlight default link cryoInserted      Identifier
highlight default link cryoAttribute     PreProc
highlight default link cryoAttributeMark PreProc
highlight default link cryoAttributeList PreProc
highlight default link cryoNumber        Number
highlight default link cryoFloat         Float
highlight default link cryoEscape        SpecialChar
highlight default link cryoBrace         SpecialChar
highlight default link cryoHoleMark      Delimiter
highlight default link cryoString        String
highlight default link cryoFormatted     String
highlight default link cryoRawString     String
highlight default link cryoCharacter     Character
highlight default link cryoTodo          Todo
highlight default link cryoComment       Comment
highlight default link cryoDocumentation SpecialComment

let b:current_syntax = 'cryo'

let &cpoptions = s:save_cpo
unlet s:save_cpo
