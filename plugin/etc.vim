" etc.vim - you do the first one, Vim does the rest
" License: same as Vim, see :help license

if exists('g:loaded_etc') || &compatible
  finish
endif
let g:loaded_etc = 1

let s:cpo_save = &cpoptions
set cpoptions&vim

if !exists('*json_decode') || !exists('*reltimefloat') || !has('persistent_undo') || !(has('job') || has('nvim'))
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
