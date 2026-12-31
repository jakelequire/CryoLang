" How Cryo is typed: comments, indentation, and the files that an import names.
if exists('b:did_ftplugin') | finish | endif
let b:did_ftplugin = 1

let s:save_cpo = &cpoptions
set cpoptions&vim

setlocal commentstring=//\ %s
setlocal comments=s1:/*,mb:*,ex:*/,:///!,:///,://
setlocal formatoptions-=t formatoptions+=croqnlj
setlocal expandtab shiftwidth=4 softtabstop=4 tabstop=4
setlocal suffixesadd=.cryo
setlocal matchpairs+=<:>

if !exists('current_compiler') | compiler cryo | endif

let b:undo_ftplugin = 'setlocal commentstring< comments< formatoptions< expandtab< shiftwidth< softtabstop< tabstop< suffixesadd< matchpairs< makeprg< errorformat<'

let &cpoptions = s:save_cpo
unlet s:save_cpo
