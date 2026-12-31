" etc.vim - showing keys, and saying what they do

let s:cpo_save = &cpoptions
set cpoptions&vim

let s:NAMES = {"\<Esc>": '<Esc>', "\<CR>": '<CR>', "\<Tab>": '<Tab>', "\<C-v>": '<C-V>', "\x7f": '<Del>'}

" Keys the way the manual writes them: <Esc>, <C-R>.
func! etc#keys#show(keys) abort
  let out = substitute(a:keys, '<\ze\([[:alnum:]-]\+\)>', '\=s:is_key(submatch(1)) ? "<lt>" : "<"', 'g')
  return substitute(out, '[\x01-\x1f\x7f]', '\=get(s:NAMES, submatch(0), "<C-" . nr2char(char2nr(submatch(0)) + 64) . ">")', 'g')
endfunc

" And back.
func! etc#keys#read(text) abort
  return substitute(a:text, '<\([[:alnum:]-]\+\)>', '\=s:key(submatch(1))', 'g')
endfunc

func! s:key(name) abort
  return eval('"\<' . a:name . '>"')
endfunc

func! s:is_key(name) abort
  return s:key(a:name) !=# '<' . a:name . '>'
endfunc

let s:PLACES = {
      \ 'w': 'the next word', 'W': 'the next WORD', 'b': 'the start of the word', 'B': 'the start of the WORD',
      \ 'e': 'the end of the word', 'E': 'the end of the WORD', 'ge': 'the end of the word before',
      \ '0': 'the start of the line', '^': 'the first non-blank', '$': 'the end of the line',
      \ '%': 'the matching bracket', 'l': 'the right', 'h': 'the left'}
let s:OBJECTS = {'w': 'word', 'W': 'WORD', '"': '"quotes"', "'": "'quotes'", '`': '`quotes`',
      \ '(': '(parentheses)', '[': '[brackets]', '{': '{braces}', '<': '<angle brackets>', 't': 'tag'}
let s:HOW = {'id': '', 'UPPER': ', in CAPITALS', 'lower': ', in lowercase', 'Capital': ', capitalized',
      \ 'uncapital': ', uncapitalized', 'Pascal': ', in PascalCase', 'camel': ', in camelCase',
      \ 'snake': ', in snake_case', 'SNAKE': ', in SNAKE_CASE', 'kebab': ', in kebab-case',
      \ 'words': ', as separate words', 'Title': ', As A Title'}

func! s:place(k) abort
  let n = a:k =~# '^[1-9]' ? a:k[0] : ''
  let k = n ==# '' ? a:k : a:k[1:]
  let nth = n ==# '' ? 'the next ' : 'the ' . n . get({'2': 'nd', '3': 'rd'}, n, 'th') . ' '
  if k[0] ==# 'f'     | return nth . k[1:]
  elseif k[0] ==# 't' | return 'just before ' . nth . k[1:]
  elseif k[0] ==# 'F' | return substitute(nth, 'next', 'previous', '') . k[1:] . (n ==# '' ? '' : ' back')
  elseif k[0] ==# 'T' | return 'just after ' . substitute(nth, 'next', 'previous', '') . k[1:]
  endif
  return get(s:PLACES, k, k) . (n ==# '' ? '' : ', ' . n . ' times')
endfunc

func! s:region(name) abort
  let name = a:name
  if name =~# '^2\=[ia].$'
    let obj = name[-1:]
    let what = get(s:OBJECTS, obj, obj)
    if obj ==? 'w'
      return (name[0] ==# '2' ? 'two ' . what . 's' : 'the ' . what) . (name =~# 'a.$' ? ' and the blank around it' : '')
    endif
    return (name =~# 'i.$' ? 'what is inside the ' : 'the ') . what . (name =~# 'i.$' ? '' : ' and what is inside')
  elseif name =~# '^\d\=l$'
    return name ==# 'l' ? 'the character here' : name[0] . ' characters'
  elseif name ==# 'h'  | return 'the character before'
  elseif name ==# '=S' | return 'the whole line'
  elseif name ==# '$'  | return 'the rest of the line'
  elseif name ==# 'w' || name ==# 'W' || name ==# 'e' || name ==# 'E'
    return 'up to ' . s:place(name)
  endif
  let through = name =~# '^\d\=f' ? 'through ' : name =~# '^\d\=[FTbB0^]' ? 'back to ' : 'up to '
  return through . substitute(s:place(name), '^just before ', '', '')
endfunc

func! s:typing(parts) abort
  let out = []
  for part in a:parts
    if type(part) == type('')
      call add(out, '"' . substitute(substitute(part, "\n", '<CR>', 'g'), '[\x01-\x1f]', '', 'g') . '"')
    elseif part[0] ==# 'num'
      call add(out, 'a number that follows the line number')
    else
      call add(out, (part[1] ==# '0' ? 'the text you copied' : 'the text just taken') . s:HOW[part[2]])
    endif
  endfor
  return join(out, ' + ')
endfunc

func! s:meaning(step) abort
  let [op, keys, name] = a:step[:2]
  if op ==# 'm'
    return 'go to ' . s:place(name) . (keys ==# ';' ? ', same search again' : '')
  elseif op ==# 's' | return name
  elseif op ==# 'J'
    return 'join ' . (name == 2 ? 'it with the line below' : name . ' lines') . (keys =~# 'g' ? ', as they are' : '')
  elseif keys ==# '.' | return 'the same change again'
  elseif op ==# 'r' | return 'overwrite with ' . name
  elseif op ==# 'p' | return 'put it after the cursor'
  elseif op ==# 'P' | return 'put it before the cursor'
  elseif op ==# 'n' | return (name > 0 ? 'add ' : 'subtract ') . abs(name)
  elseif op ==# 'd' | return 'delete ' . s:region(name)
  elseif op ==# 'y' | return 'copy ' . s:region(name)
  elseif op ==# 'U' | return 'uppercase ' . s:region(name)
  elseif op ==# 'u' | return 'lowercase ' . s:region(name)
  elseif op ==# '~' | return 'switch the case of ' . s:region(name)
  elseif op ==# 'c'
    let text = s:typing(a:step[3])
    if keys[0] ==# 'o' | return 'on a new line below, type ' . text | endif
    let where = {'=i': '', '=a': 'after the cursor, ', '=I': 'at the start of the text, ', '=A': 'at the end of the line, '}
    return has_key(where, name) ? where[name] . 'type ' . text
          \ : 'replace ' . s:region(name) . ' with ' . text
  endif
  return 'as you typed it'
endfunc

" A program step by step: [[keys, meaning], ...], the keys padded to line up.
func! etc#keys#explain(steps) abort
  let shown = map(copy(a:steps), 'etc#keys#show(v:val[1])')
  let width = min([32, max(map(copy(shown), 'strdisplaywidth(v:val)') + [0])])
  return map(range(len(shown)), {_, i -> [shown[i] . repeat(' ', max([0, width - strdisplaywidth(shown[i])])), s:meaning(a:steps[i])]})
endfunc

let &cpoptions = s:cpo_save
unlet s:cpo_save

" vim: set sw=2 et:
