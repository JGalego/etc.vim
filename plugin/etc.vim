" etc.vim - you do the first one, Vim does the rest
" License: same as Vim, see :help license

if exists('g:loaded_etc')
  finish
endif
let g:loaded_etc = 1

let s:cpo_save = &cpoptions
set cpoptions&vim

let s:missing = has('job') || has('nvim') ? [] : ['+job']
let s:missing += has('persistent_undo') ? [] : ['+persistent_undo']
let s:missing += exists('*json_decode') && exists('*reltimefloat') ? [] : ['a newer Vim']
let s:missing += &compatible ? ["'nocompatible'"] : []
if !empty(s:missing)
  exe 'command! -bang -bar -range -nargs=? Etc echoerr' string('etc: this needs ' . join(s:missing, ' and '))
  if !get(g:, 'etc_no_mappings', 0) && empty(maparg('g.', 'n'))
    nnoremap g. :Etc<CR>
  endif
  let &cpoptions = s:cpo_save
  finish
endif

nnoremap <silent> <expr> <Plug>(etc)      etc#start()
xnoremap <silent> <expr> <Plug>(etc)      etc#start()
nnoremap <silent> <expr> <Plug>(etc-line) etc#start() . '_'

command! -bang -bar -range -nargs=? Etc call etc#command(<line1>, <line2>, <range>, <bang>0, <q-args>)

if !get(g:, 'etc_no_mappings', 0)
  if !hasmapto('<Plug>(etc)', 'n') && empty(maparg('g.', 'n'))
    nmap g. <Plug>(etc)
    if empty(maparg('g..', 'n'))
      nmap g.. <Plug>(etc-line)
    endif
  endif
  if !hasmapto('<Plug>(etc)', 'x') && empty(maparg('g.', 'x'))
    xmap g. <Plug>(etc)
  endif
endif

let &cpoptions = s:cpo_save
unlet s:cpo_save
