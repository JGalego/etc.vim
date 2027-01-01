" etc.vim - the same program for the shell
"
" This runs in the child Vim, like the search.  The program is at hand to say
" what should become of a line, so whatever we come up with can be checked.

let s:cpo_save = &cpoptions
set cpoptions&vim

" {Run} does the program on a text: Run(keys, text, col, lnum) returns
" [ok, text].  {Hunks} says how a text became another one, in several ways.
" {defaults} and {options} are how a Vim without a vimrc is set, and yours.
" Returns {'sed': command, 'vim': command}, a command that cannot be is ''.
func! etc#shell#export(program, examples, texts, defaults, options, Run, Hunks) abort
  if has_key(a:program, 'span') | return {'sed': '', 'vim': ''} | endif
  let texts = map(copy(a:examples), 'v:val[0]') + a:texts
  let texts = filter(copy(texts), 'v:val =~# "\\S" && index(texts, v:val) == v:key')[:49]
  let s:keys = a:program.keys
  let s:Run = a:Run
  let script = s:sed(texts, a:Hunks)
  let command = s:vim(texts, a:program.steps, a:defaults, a:options)
  return {'sed': script ==# '' ? '' : 'sed -E ' . s:quote(script) . ' FILE',
        \ 'vim': command ==# '' ? '' : (has('nvim') ? 'nvim -nu' : 'vim -nNu') . ' NONE -i NONE -es -c ' . s:quote(command) . ' -c x FILE'}
endfunc

func! s:quote(text) abort
  return "'" . substitute(a:text, "'", "'\\\\''", 'g') . "'"
endfunc

" What the program makes of {text}: when it fails, nothing.
func! s:becomes(text, lnum) abort
  if a:text !~# '\S' | return a:text | endif
  let [ok, new] = s:Run(s:keys, a:text, 0, a:lnum)
  return ok ? new : a:text
endfunc

" Vim {{{1

" A :global that does the program on every line.
func! s:vim(texts, steps, defaults, options) abort
  let want = split(join(map(copy(a:texts), 's:becomes(v:val, v:key + 1)'), "\n"), "\n", 1)
  let differ = filter(copy(a:options), 'v:val !=# a:defaults[v:key]')
  for command in s:is_atomic(a:steps) ? [s:simply(), s:with_care()] : [s:with_care()]
    if !s:does(command, a:texts, want, differ, a:defaults) | continue | endif
    " which options does it take?
    let need = copy(differ)
    for name in sort(keys(differ))
      let less = filter(copy(need), 'v:key !=# name')
      if !(name ==# 'nrformats' && s:keys =~# "[\<C-a>\<C-x>]") && s:does(command, a:texts, want, less, a:defaults)
        let need = less
      endif
    endfor
    call s:options(a:options)
    let set = map(sort(keys(need)), 's:setting(v:val, need[v:val])')
    return (empty(set) ? '' : 'set ' . join(set) . '|') . command
  endfor
  call s:options(a:options)
  return ''
endfunc

" When the program fails on a line, has it done nothing to it yet?
func! s:is_atomic(steps) abort
  let changed = 0
  for step in a:steps
    let [op, keys; rest] = step
    let safe = index(['0', '^', '$', '=S', '=i', '=a', '=I', '=A'], get(rest, 0, '')) >= 0 || keys =~# '^[opP]'
    if changed && !safe | return 0 | endif
    let changed = changed || index(['m', 'y'], op) < 0
  endfor
  return len(a:steps) > 1 || a:steps[0][0] !=# '?'
endfunc

func! s:start() abort
  return s:keys =~# '^[\^0$IASo:]' ? '' : '0'
endfunc

func! s:simply() abort
  " :normal ends an Insert mode that was left open
  let keys = s:start() . substitute(s:keys, "\<Esc>$", '', '')
  return 'g/\S/' . (keys =~# '[[:cntrl:]]' ? 'exe ' . s:string('norm! ' . keys) : 'norm! ' . keys)
endfunc

func! s:with_care() abort
  return 'g/\S/let [l,s,k]=[line("."),getline("."),0]|exe ' . s:string('norm! ' . s:start() . s:keys . ":let k=1\<CR>") . '|if !k|call setline(l,s)|endif'
endfunc

func! s:string(keys) abort
  let text = escape(a:keys, '\"')
  return '"' . substitute(text, '[[:cntrl:]]', '\=s:name(submatch(0))', 'g') . '"'
endfunc

func! s:name(char) abort
  return '\' . get({"\<Esc>": '<Esc>', "\<CR>": '<CR>', "\<Tab>": 't', "\x7f": 'x7f'}, a:char, '<C-' . tolower(nr2char(char2nr(a:char) + 64)) . '>')
endfunc

func! s:setting(name, value) abort
  if exists('+' . a:name) && type(eval('&' . a:name)) == type('')
    return a:name . '=' . escape(a:value, ' \|"')
  endif
  return index(['autoindent', 'expandtab', 'gdefault', 'ignorecase', 'joinspaces', 'magic', 'shiftround', 'smartcase', 'tildeop'], a:name) < 0
        \ ? a:name . '=' . a:value : (a:value ? '' : 'no') . a:name
endfunc

func! s:options(options) abort
  for [name, value] in items(a:options)
    exe 'let &' . name . ' = value'
  endfor
endfunc

func! s:does(command, texts, want, options, defaults) abort
  call s:options(extend(copy(a:defaults), a:options))
  silent %delete _
  call setline(1, a:texts)
  try
    exe 'silent ' . a:command
  catch
    return 0
  endtry
  return getline(1, '$') ==# a:want
endfunc

" Sed {{{1

" One :s that does the same to every line we know.  Take apart a line that was
" changed into what is kept, what is dropped and what is copied, think of ways
" to describe the parts, and try the shortest first.
"
" An atom is [for sed, for Vim, cost, text], where text is the only thing that
" it matches, or 0.

let s:WORD = ['[A-Za-z0-9_]+', '\w\+', 4, 0]
let s:NUMBER = ['[0-9]+', '\d\+', 4, 0]
let s:SOLID = ['[^[:space:]]+', '\S\+', 4, 0]
let s:BLANK = ['[[:space:]]+', '\s\+', 4, 0]
let s:INDENT = ['[[:space:]]*', '\s*', 3, 0]
let s:REST = ['[^[:space:]].*', '\S.*', 4, 0]
let s:ALL = ['.*', '.*', 2, 0]
let s:NOTHING = ['', '', 0, '']
let s:BEGIN = ['^', '^', 1, '']
let s:END = ['$', '$', 1, '']

let s:EVERYWHERE = [
      \ [['[[:space:]]+$', '\s\+$', 5], ['', ''], ''],
      \ [['[[:space:]]+', '\s\+', 4], [' ', ' '], 'g'],
      \ [['[[:space:]]', '\s', 3], ['', ''], 'g'],
      \ [['([^[:space:]])[[:space:]]+', '\(\S\)\s\+', 8], ['\1 ', '\1 '], 'g'],
      \ [[',([^[:space:]])', ',\(\S\)', 5], [', \1', ', \1'], 'g'],
      \ ]

func! s:sed(texts, Hunks) abort
  if stridx(s:keys, "\<C-r>=line('.')") >= 0 | return '' | endif
  let known = map(copy(a:texts), '[v:val, s:becomes(v:val, 1)]')
  if join(map(copy(known), 'v:val[1]'), '') =~# "\n" | return '' | endif
  let changed = filter(copy(known), 'v:val[0] !=# v:val[1]')
  if empty(changed) | return '' | endif
  let known = changed + filter(copy(known), 'v:val[0] ==# v:val[1]') + [['', ''], ['  ', '  ']]
  let more = map(s:variations(a:texts[:7]), '[v:val, s:becomes(v:val, 1)]')
  let s:best = [9999, '']
  let start = reltime()
  for [pat, rep, flags] in s:EVERYWHERE
    call s:try(pat, rep, flags, known, more)
  endfor
  let ways = []
  for [B, A] in changed[:1]
    for hunks in a:Hunks(B, A)
      for [i1, i2, j1, j2] in hunks
        if j2 > j1
          let [from, to] = [s:literal(strpart(B, j1, j2 - j1)), s:literally(strpart(A, i1, i2 - i1))]
          call s:try(from, to, 'g', known, more)
        endif
      endfor
      for which in ['', 'first', 'last']
        for early in range(1 + (hunks[0][2] == 0))
          let way = s:describe(B, A, hunks, which, early)
          if !empty(way) && index(ways, way) < 0 | call add(ways, way) | endif
        endfor
      endfor
    endfor
  endfor
  for limit in [10, 20, 60]
    for [parts, new] in ways
      call s:combine(parts, new, limit, known, more, start)
    endfor
  endfor
  return s:best[1]
endfunc

" Lines like these, but with other words, with more after it, and indented.  A
" pattern that knows too much about the examples gives itself away here.
func! s:variations(texts) abort
  let words = ['v', 'lorem', 'ip_sum', 'x2', 'Dolor', 'sit', 'am3t']
  let out = []
  for text in a:texts
    let s:n = len(out)
    call add(out, substitute(text, '\w\+', '\=s:another(words)', 'g'))
    call add(out, text . ' ' . text)
    call add(out, text =~# '^\s' ? substitute(text, '^\s*', '', '') : '    ' . text)
  endfor
  return out
endfunc

func! s:another(words) abort
  let s:n += 1
  return a:words[s:n % len(a:words)]
endfunc

func! s:literal(text) abort
  return [escape(a:text, '\/.*[]^$()+?{}|'), escape(a:text, '\/.*[]^$~'), strchars(a:text), a:text]
endfunc

func! s:literally(text) abort
  return [escape(a:text, '\/&'), escape(a:text, '\&')]
endfunc

" Is this one shorter than the best so far, and as good?
func! s:try(pat, rep, flags, known, more) abort
  let [sed, vim, cost; _] = a:pat
  let script = 's/' . sed . '/' . a:rep[0] . '/' . a:flags
  let cost += strchars(a:rep[0]) + len(a:flags)
  for guard in [0, 6]
    if cost + guard >= s:best[0] | return | endif
    let ok = 1
    for [old, new] in a:known
      if (guard && old !~# '\S' ? old : substitute(old, '\C' . vim, a:rep[1], a:flags)) !=# new
        let ok = 0
        break
      endif
    endfor
    if ok
      let wrong = 0
      for [old, new] in a:more
        let wrong += substitute(old, '\C' . vim, a:rep[1], a:flags) !=# new
      endfor
      if cost + guard + 20 * wrong < s:best[0]
        let s:best = [cost + guard + 20 * wrong, (guard ? '/[^[:space:]]/' : '') . script]
      endif
      return
    elseif old =~# '\S'
      return
    endif
  endfor
endfunc

" {hunks} [i1, i2, j1, j2]: A[i1:i2) came in the place of B[j1:j2).  Text to
" copy may be found in {which} place, the 'first' or the 'last'.  A change at
" the very start comes after the indent that other lines have, or {early}.
" Returns for every part of B the ways to describe it, and the new text as a
" list of parts by number, and strings.
func! s:describe(B, A, hunks, which, early) abort
  " cut B where something changes, and around what was copied
  let cuts = {0: 1}
  let cuts[len(a:B)] = 1
  let typed = []
  for [i1, i2, j1, j2] in a:hunks
    let cuts[j1] = 1
    let cuts[j2] = 1
    call add(typed, s:copies(strpart(a:A, i1, i2 - i1), a:B, a:which))
  endfor
  let copied = filter(s:flat(typed), 'type(v:val) == type([])')
  if a:which !=# '' && empty(copied) | return [] | endif
  for [from, to] in copied
    let cuts[from] = 1
    let cuts[to] = 1
  endfor
  let at = sort(map(keys(cuts), 'str2nr(v:val)'), 'n')
  let indent = a:B =~# '^\S' && (a:hunks[0][2] == 0 || !empty(filter(copy(copied), 'v:val[0] == 0')))
  if indent | call insert(at, 0) | endif
  let n = len(at) - 1
  if n > 7 | return [] | endif

  let new = []
  for i in range(n + 1)
    for k in range(len(a:hunks))
      if a:hunks[k][2] == at[i] && !(indent && i == a:early)
        for t in typed[k]
          let new += type(t) == type([]) ? range(index(at, t[0], t[0] ? 0 : indent), index(at, t[1]) - 1) : [t]
        endfor
      endif
    endfor
    if i < n && (empty(filter(copy(a:hunks), 'v:val[2] <= at[i] && at[i] < v:val[3]')) || (indent && !i && !a:early))
      call add(new, i)
    endif
  endfor

  return [map(range(n), 's:ways(a:B, at[v:val], at[v:val + 1], v:val == 0, v:val == n - 1, count(new, v:val) == 1 ? [new[0] is v:val, new[-1] is v:val] : [0, 0])'), new]
endfunc

" Try all combinations of {ways} that cost less than {limit}, the cheapest
" first.
func! s:combine(ways, new, limit, known, more, start) abort
  let n = len(a:ways)
  let queue = {0: [[]]}
  let cost = 0
  while cost < min([a:limit, s:best[0]])
    let todo = remove(queue, cost)
    let i = 0
    while i < len(todo)
      let picked = todo[i]
      let i += 1
      if len(picked) == n
        call s:compose(picked, a:new, a:known, a:more)
        if reltimefloat(reltime(a:start)) > 1.0 | return | endif
        continue
      endif
      for way in a:ways[len(picked)]
        let c = cost + way.cost
        if !has_key(queue, c)
          let queue[c] = []
        endif
        call add(c == cost ? todo : queue[c], picked + [way])
      endfor
    endwhile
    let cost += 1
    if !has_key(queue, cost) | let queue[cost] = [] | endif
  endwhile
endfunc

func! s:flat(lists) abort
  let out = []
  for l in a:lists | let out += l | endfor
  return out
endfunc

" {text} as a list of strings and [from, to], pieces of {B} it has copies of:
" the longest there are, from word to word.
func! s:copies(text, B, which) abort
  if a:which ==# '' || a:text ==# '' | return a:text ==# '' ? [] : [a:text] | endif
  let from = s:places(a:B, '\<\w')
  let to = s:places(a:B, '\w\>')
  let best = [0, 0, -1]
  for f in from
    for t in to
      let size = t + 1 - f
      if size < best[1] - best[0] || size <= 0 || (size == best[1] - best[0] && a:which ==# 'first') | continue | endif
      let where = match(a:text, '\C\V\<' . escape(strpart(a:B, f, size), '\') . '\>')
      if where >= 0 | let best = [f, t + 1, where] | endif
    endfor
  endfor
  if best[2] < 0 | return [a:text] | endif
  return s:copies(strpart(a:text, 0, best[2]), a:B, a:which) + [best[:1]]
        \ + s:copies(strpart(a:text, best[2] + best[1] - best[0]), a:B, a:which)
endfunc

func! s:places(text, pat) abort
  let [out, at] = [[], match(a:text, a:pat)]
  while at >= 0
    call add(out, at)
    let at = match(a:text, a:pat, at + 1)
  endwhile
  return out[:11]
endfunc

" Ways to describe the part of {B} from {from} to {to}.  When it is {loose},
" [left, right], nothing changes on that side of it, and it may be left out.
func! s:ways(B, from, to, first, last, loose) abort
  let text = strpart(a:B, a:from, a:to - a:from)
  let ways = []
  let next = matchstr(a:B, '.', a:to)
  let end = matchstr(text, '.$')
  if a:first
    if a:loose[0]
      call add(ways, [s:NOTHING])
      if end !=# ''
        call add(ways, [s:literal(end)])
        let mark = matchstr(text, '\S\ze\s\+$')
        if mark !=# ''
          call add(ways, [s:join([s:literal(mark), s:BLANK])])
          call add(ways, [s:join([s:literal(mark), s:INDENT])])
          call add(ways, [s:literal(matchstr(text, '\S\s\+$'))])
        endif
      endif
    endif
    if text =~# '^\S'
      let ways += map(s:atoms(text, next), '[v:val]')
    endif
    let ways += map(s:atoms(text, next), '[s:join([s:BEGIN, v:val])]')
    if text =~# '^\s*$'
      call add(ways, [s:join([s:BEGIN, s:INDENT])])
    else
      let ways += map(s:atoms(matchstr(text, '\S.*'), next), '[s:join([s:BEGIN, s:INDENT, v:val])]')
    endif
  else
    let ways += map(s:atoms(text, next), '[v:val]')
    if a:last && a:loose[1]
      call add(ways, [s:NOTHING])
      call add(ways, [s:literal(matchstr(text, '^.'))])
    endif
  endif
  if a:last
    let ways += map(copy(ways), '[s:join([v:val[0], s:END])]')
  endif
  return map(ways, '{"atom": v:val[0], "cost": v:val[0][2]}')
endfunc

func! s:join(atoms) abort
  let texts = map(copy(a:atoms), 'v:val[3]')
  return [join(map(copy(a:atoms), 'v:val[0]'), ''), join(map(copy(a:atoms), 'v:val[1]'), ''), s:sum(map(copy(a:atoms), 'v:val[2]')),
        \ index(texts, 0) >= 0 ? 0 : join(texts, '')]
endfunc

func! s:sum(numbers) abort
  let sum = 0
  for n in a:numbers | let sum += n | endfor
  return sum
endfunc

func! s:atoms(text, next) abort
  let t = a:text
  if t ==# '' | return [s:NOTHING] | endif
  let out = [s:ALL]
  if strchars(t) <= 12         | call add(out, s:literal(t)) | endif
  if strchars(t) == 1          | call add(out, ['.', '.', 2, 0]) | endif
  if t =~# '^\d\+$'            | call add(out, s:NUMBER) | endif
  if t =~# '^\w\+$'            | call add(out, s:WORD) | endif
  if t =~# '^\S\+$'            | call add(out, s:SOLID) | endif
  if t =~# '^\s\+$'            | let out += [s:BLANK, s:INDENT] | endif
  if t =~# '^\S'               | call add(out, s:REST) | endif
  if a:next !=# '' && stridx(t, a:next) < 0
    call add(out, s:until(a:next))
  endif
  " up to and with the last character, and the blanks after it
  let blank = matchstr(t, '\S\zs\s\+$')
  let body = strpart(t, 0, len(t) - len(blank))
  let end = matchstr(body, '\S$')
  if end !=# '' && end !~# '\w' && body !=# end
    let n = count(body, end)
    let one = s:join([s:until(end), s:literal(end)])
    for atom in [n == 1 ? one : ['(' . one[0] . '){' . n . '}', '\%(' . one[1] . '\)\{' . n . '}', one[2] + 4, 0], s:join([s:ALL, s:literal(end)])]
      call add(out, blank ==# '' ? atom : s:join([atom, s:INDENT]))
      if blank !=# '' | call add(out, s:join([atom, s:literal(blank)])) | endif
    endfor
  elseif end !=# '' && body ==# end && blank !=# ''
    let out += [s:join([s:literal(end), s:INDENT]), s:join([s:literal(end), s:BLANK])]
  endif
  if blank !=# '' && body =~# '^\S\+$'
    call add(out, s:join([s:SOLID, s:BLANK]))
  endif
  return out
endfunc

func! s:until(char) abort
  return a:char =~# '\s' ? ['[^[:space:]]*', '\S*', 3, 0] : ['[^' . a:char . ']*', '[^' . escape(a:char, '\]^-') . ']*', 3, 0]
endfunc

" Put the parts together to a :s.  Parts that stay together share a group,
" and what is always the same need not be copied.
func! s:compose(ways, new, known, more) abort
  let cost = s:sum(map(copy(a:ways), 'v:val.cost'))
  if cost >= s:best[0] | return | endif
  let n = len(a:ways)
  let fixed = map(copy(a:ways), 'v:val.atom[3]')
  let used = map(range(n), 'index(a:new, v:val) >= 0 && fixed[v:val] is 0')
  " does part i go wherever part i - 1 goes?
  let with = repeat([0], n)
  for i in range(1, n - 1)
    let with[i] = used[i] && used[i - 1]
    for k in range(len(a:new))
      if with[i] && ((a:new[k] is i && (k == 0 || a:new[k - 1] isnot i - 1)) || (a:new[k] is i - 1 && get(a:new, k + 1, '') isnot i))
        let with[i] = 0
      endif
    endfor
  endfor
  let [sed, vim, group, number, open, close] = ['', '', {}, 0, -1, -1]
  for i in range(n)
    if used[i] && !with[i]
      " count the groups that a part has of its own
      let number += 1
      let group[i] = number
      let open = len(sed)
      let [sed, vim] = [sed . '(', vim . '\(']
    endif
    let atom = a:ways[i].atom
    let number += len(split(atom[0], '\\\@<!(', 1)) - 1
    let [sed, vim] = [sed . atom[0], vim . substitute(atom[1], '\\%(', '\\(', 'g')]
    if used[i] && !(i + 1 < n && with[i + 1])
      let [sed, vim] = [sed . ')', vim . '\)']
      let close = len(sed)
    endif
  endfor
  if sed ==# '' || number > 9 | return | endif
  " one group around everything is &
  let whole = number == 1 && open == 0 && close == len(sed)
  if whole
    let [sed, vim] = [sed[1:-2], vim[2:-3]]
  endif
  let rep = ['', '']
  for part in a:new
    if type(part) == type('')
      let add = s:literally(part)
    elseif has_key(group, part)
      let add = whole ? ['&', '&'] : ['\' . group[part], '\' . group[part]]
    elseif used[part]
      let add = ['', '']
    else
      let add = s:literally(fixed[part] is 0 ? '' : fixed[part])
    endif
    let rep = [rep[0] . add[0], rep[1] . add[1]]
  endfor
  call s:try([sed, vim, cost + 2 * len(group) - whole], rep, '', a:known, a:more)
endfunc

let &cpoptions = s:cpo_save
unlet s:cpo_save

" vim: set sw=2 et fdm=marker:
