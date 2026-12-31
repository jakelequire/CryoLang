" `:make build` builds the project, `:make check %` only checks the program that the
" file starts.  What the compiler says fills the quickfix list.
if exists('current_compiler') | finish | endif
let current_compiler = 'cryo'

let s:save_cpo = &cpoptions
set cpoptions&vim

CompilerSet makeprg=cryo\ $*
CompilerSet errorformat=%Eerror[%\\w%\\+]:\ %m,%Wwarning[%\\w%\\+]:\ %m,%Z\ %#-->\ %f:%l:%c,%-G%.%#

let &cpoptions = s:save_cpo
unlet s:save_cpo
