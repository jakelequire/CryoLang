" Where a line of Cryo starts, by the rules of `cryo fmt`.
if exists('b:did_indent') | finish | endif
let b:did_indent = 1

setlocal nolisp nocindent nosmartindent autoindent
setlocal indentexpr=CryoIndent(v:lnum)
setlocal indentkeys=0{,0},0),0],!^F,o,O,e,<:>
let b:undo_indent = 'setlocal autoindent< cindent< indentexpr< indentkeys< lisp< smartindent<'

if exists('*CryoIndent') | finish | endif

let s:save_cpo = &cpoptions
set cpoptions&vim

" Whether the cursor is in a text or a comment.
function! s:IsText() abort
  return synIDattr(synID(line('.'), col('.'), 0), 'name') =~# 'String\|Formatted\|Character\|Comment\|Documentation'
endfunction

" What only a declaration outside all others begins with: nothing is open before it.
let s:outermost = '^\%(\%(public\|private\|internal\|function\|type\|implement\|namespace\|import\|export\|module\|extern\|macro\|intrinsic\|async\)\>\%(\s*:\)\@!\|///!\)'

" Where the innermost bracket opens that is open before column `col` of line `lnum`; [0, 0] for none.
function! s:OpenAt(lnum, col) abort
  let l:view = winsaveview()
  call cursor(a:lnum, a:col)
  let l:first = max([1, search(s:outermost, 'bnW')])
  let l:found = searchpairpos('[[({]', '', '[])}]', 'bW', 's:IsText()', l:first)
  call winrestview(l:view)
  return l:found
endfunction

" The first line of what line `lnum` goes on with inside a parenthesis.
function! s:StatementLine(lnum) abort
  let l:lnum = a:lnum
  while 1
    let l:open = s:OpenAt(l:lnum, 1)
    if l:open[0] == 0 || getline(l:open[0])[l:open[1] - 1] ==# '{' | return l:lnum | endif
    let l:lnum = l:open[0]
  endwhile
endfunction

" Line `lnum` without the comment that ends it.
function! s:Code(lnum) abort
  let l:text = getline(a:lnum)
  let l:at = match(l:text, '//')
  while l:at >= 0
    if synIDattr(synID(a:lnum, l:at + 1, 0), 'name') =~# 'Comment\|Documentation'
      let l:text = strpart(l:text, 0, l:at)
      break
    endif
    let l:at = match(l:text, '//', l:at + 2)
  endwhile
  return substitute(l:text, '\s\+$', '', '')
endfunction

" The last line before `lnum` that holds code.
function! s:CodeBefore(lnum) abort
  let l:lnum = prevnonblank(a:lnum - 1)
  while l:lnum > 0 && s:Code(l:lnum) =~# '^\s*$'
    let l:lnum = prevnonblank(l:lnum - 1)
  endwhile
  return l:lnum
endfunction

" Whether line `lnum` closes each bracket it opens, and opens each it closes.
function! s:IsBalanced(lnum) abort
  let l:code = substitute(s:Code(a:lnum), '"\%(\\.\|[^"\\]\)*"', '', 'g')
  let l:code = substitute(l:code, "'\\%(\\\\.\\|[^'\\\\]\\)*'", '', 'g')
  let l:depth = 0
  for l:bracket in split(substitute(l:code, '[^][(){}]', '', 'g'), '\zs')
    let l:depth += l:bracket =~# '[[({]' ? 1 : -1
    if l:depth < 0 | return 0 | endif
  endfor
  return l:depth == 0
endfunction

function! CryoIndent(lnum) abort
  let l:line = getline(a:lnum)

  " A line inside a text or a block comment is left where it is.
  if a:lnum > 1 && synIDattr(synID(a:lnum, 1, 0), 'name') =~# 'String\|Formatted\|Comment\|Documentation' && l:line !~# '^\s*//'
    if l:line =~# '^\s*\*' && getline(a:lnum - 1) =~# '^\s*/\*' | return indent(a:lnum - 1) + 1 | endif
    return l:line =~# '^\s*$' ? indent(prevnonblank(a:lnum - 1)) : -1
  endif

  " A line below a whole statement, or below the end of a block, is beside it.
  let l:before = s:CodeBefore(a:lnum)
  if l:before > 0 && l:line !~# '^\s*\%([])}]\|\%(public\|private\|internal\)\s*:\)'
    let l:code = s:Code(l:before)
    if l:code =~# '^\s*};\?$' | return indent(l:before) | endif
    if l:code =~# ';$' && s:IsBalanced(l:before)
      let l:above = s:CodeBefore(l:before)
      if l:above > 0 && s:Code(l:above) =~# '[;{}]$' | return indent(l:before) | endif
    endif
  endif

  let l:open = s:OpenAt(a:lnum, 1)
  if l:open[0] == 0 && l:line =~# '^\s*[})\]]' | return 0 | endif

  let l:start = 0
  if l:open[0] > 0
    let l:from = s:StatementLine(l:open[0])
    let l:is_block = getline(l:open[0])[l:open[1] - 1] ==# '{'
    if l:line =~# '^\s*[})\]]' || (l:is_block && l:line =~# '^\s*\%(public\|private\|internal\)\s*:\%(:\)\@!')
      return indent(l:from)
    endif
    let l:after = strpart(s:Code(l:open[0]), l:open[1])
    " What follows a bracket on its line sets the column of the lines after it.
    if l:after =~# '\S'
      return virtcol([l:open[0], l:open[1] + 1 + match(l:after, '\S')]) - 1
    endif
    let l:start = indent(l:from) + shiftwidth()
  endif

  " A statement that is not finished goes on further in; its next lines line up.
  if l:before > l:open[0] && l:line !~# '^\s*\%({\|where\>\|#\?else\>\)'
    let l:code = s:Code(l:before)
    if l:code !~# '\%([;{},:]\|=>\|^\s*!\[.*\]\)$' && l:code !~# '^\s*\%(where\|#\)'
      let l:first = s:StatementLine(l:before)
      return indent(l:first) > l:start ? indent(l:first) : l:start + shiftwidth()
    endif
  endif
  return l:start
endfunction

let &cpoptions = s:save_cpo
unlet s:save_cpo
