" etc.vim - look before you leap
"
" The preview is the file as it would be, in the window where the file was.
" Your buffer is not touched: a scratch buffer takes its place until you make
" up your mind, so there is nothing to undo when you say no.

scriptencoding utf-8

let s:cpo_save = &cpoptions
set cpoptions&vim

highlight default link EtcChange  DiffText
highlight default link EtcLearned DiffAdd
highlight default link EtcSkipped Comment
highlight default link EtcKeys    Statement

let s:WINDOW = ['number', 'relativenumber', 'wrap', 'linebreak', 'breakindent', 'list', 'numberwidth',
      \ 'cursorline', 'colorcolumn', 'signcolumn', 'foldcolumn', 'conceallevel', 'concealcursor']
let s:BUFFER = ['tabstop', 'softtabstop', 'shiftwidth', 'expandtab', 'iskeyword', 'matchpairs']

" Let the user pick one of {result}.choices.  {Ask} puts another question about
" the same lines to the child.  Returns the choice, or {} for none.
func! etc#preview#choose(result, Ask) abort
  let s:lines = getline(1, '$')
  let s:result = a:result
  let s:taught = {}
  let s:learned = a:result.learned
  let s:choices = filter(copy(a:result.choices), '!empty(v:val.changes)')
  let s:at = 0
  let s:stored = ''
  let s:dropped = {}
  let s:matches = []
  let s:buf = bufnr('%')
  let s:view = winsaveview()
  let s:hidden = &l:bufhidden
  let s:fixed = exists('+winfixbuf') && &l:winfixbuf
  let s:laststatus = &laststatus
  let s:cmdheight = &cmdheight
  try
    call s:enter()
    call s:render()
    call winrestview(s:view)
    call s:show_change()
    return s:converse(a:Ask)
  catch /^Vim:Interrupt$/
    return {}
  finally
    call s:leave()
    unlet! s:lines s:from s:marks s:kept s:disputes s:telling
  endtry
endfunc

" The window {{{1

func! s:enter() abort
  let off = s:textoff()
  let win = {}
  for o in filter(copy(s:WINDOW), 'exists("+" . v:val)') | let win[o] = eval('&l:' . o) | endfor
  let local = {}
  for o in s:BUFFER | let local[o] = eval('&l:' . o) | endfor
  let syntax = &l:syntax
  let lang = s:treesitter(s:buf)

  " the program goes in the status line, and the prompt must not cover it
  if &laststatus < 2 | set laststatus=2 | endif
  if &cmdheight < 1 | set cmdheight=1 | endif
  setlocal bufhidden=hide
  if s:fixed | setlocal nowinfixbuf | endif
  noautocmd keepalt keepjumps hide enew
  setlocal buftype=nofile bufhidden=wipe noswapfile nobuflisted undolevels=-1 nofoldenable nospell
  for [o, v] in items(local) | exe 'let &l:' . o . ' = v' | endfor
  for [o, v] in items(win)   | exe 'let &l:' . o . ' = v' | endfor
  if lang !=# ''
    call luaeval('pcall(vim.treesitter.start, _A[1], _A[2])', [bufnr('%'), lang])
  elseif syntax !=# '' && syntax !=# 'OFF'
    exe 'setlocal syntax=' . syntax
  endif
  let &l:statusline = ' etc.'
  call setline(1, s:lines)
  " signs we do not have must not make the text jump
  if exists('+signcolumn') && s:textoff() < off
    setlocal signcolumn=yes
  endif
  setlocal cursorline
endfunc

func! s:leave() abort
  call s:unmark()
  if bufnr('%') != s:buf
    exe 'noautocmd keepalt keepjumps buffer ' . s:buf
  endif
  let &l:bufhidden = s:hidden
  if s:fixed | setlocal winfixbuf | endif
  if &laststatus != s:laststatus | let &laststatus = s:laststatus | endif
  if &cmdheight != s:cmdheight | let &cmdheight = s:cmdheight | endif
  call winrestview(s:view)
endfunc

func! s:textoff() abort
  redraw
  return get(getwininfo(win_getid())[0], 'textoff', 0)
endfunc

func! s:treesitter(buf) abort
  if !has('nvim-0.9') | return '' | endif
  try
    return luaeval('vim.treesitter.highlighter.active[_A] and vim.treesitter.highlighter.active[_A].tree:lang() or ""', a:buf)
  catch
    return ''
  endtry
endfunc

" The text {{{1

" Show the current choice, and note what is where: s:from has the line of the
" file that each line came from, s:marks the lines to colour, as [group] or
" [group, old text, new text], and s:kept the changes that were not dropped.
func! s:render() abort
  let choice = s:choices[s:at]
  let view = winsaveview()
  let here = exists('s:from') ? s:from[line('.') - 1] : 0
  let [out, s:from, s:marks, s:kept] = [[], [], {}, []]
  let [done, head] = [0, 0]
  for [lnum, new] in choice.changes
    let out += lnum - 1 > done ? s:lines[done : lnum - 2] : []
    let s:from += range(done + 1, lnum - 1)
    " a line that is gone was joined with the one before
    let head = empty(new) ? head : lnum
    if has_key(s:dropped, head)
      let out += [s:lines[lnum - 1]]
      let s:from += [lnum]
      let s:marks[len(out)] = ['EtcSkipped']
    else
      for i in range(len(new))
        let s:marks[len(out) + 1 + i] = has_key(s:taught, lnum) ? ['EtcLearned']
              \ : ['EtcChange', i == 0 ? s:lines[lnum - 1] : '', new[i]]
      endfor
      let out += new
      let s:from += repeat([lnum], len(new))
      call add(s:kept, [lnum, new])
    endif
    let done = lnum
  endfor
  let out += s:lines[done :]
  let s:from += range(done + 1, len(s:lines))
  silent keepjumps %delete _
  call setline(1, out)

  " these have moved down by as many lines as were added above them
  for [group, lnums] in [['EtcLearned', s:learned], ['EtcSkipped', choice.skipped]]
    for l in etc#shift(lnums, s:kept)
      let s:marks[l] = [group]
    endfor
  endfor

  call winrestview(view)
  if here && s:from[line('.') - 1] != here
    call cursor(index(s:from, here) + 1, 1)
  endif
endfunc

" The lines on the screen.  Without one, an old Vim has no last line to give.
func! s:shown() abort
  let [first, last] = [line('w0'), line('w$')]
  return range(first, last >= first ? last : min([line('$'), first + winheight(0) - 1]))
endfunc

" No use in a preview that shows nothing.
func! s:show_change() abort
  if empty(filter(s:shown(), 'get(s:marks, v:val, [""])[0] ==# "EtcChange"')) && !empty(s:kept)
    call s:go(s:kept[0][0])
  endif
endfunc

" Move to line {lnum} of the file.
func! s:go(lnum) abort
  let l = index(s:from, a:lnum) + 1
  let away = l < line('w0') || l > line('w$')
  call cursor(l, 1)
  if away
    normal! zz
  endif
endfunc

" Move to the next of {lnums}, or with {by} -1 to the previous one.
func! s:jump(lnums, by) abort
  let here = s:from[line('.') - 1]
  let there = filter(copy(a:lnums), a:by > 0 ? 'v:val > here' : 'v:val < here')
  if !empty(there)
    call s:go(there[a:by > 0 ? 0 : -1])
  endif
endfunc

" The first of the lines that were joined with line {lnum}.
func! s:head(lnum) abort
  let head = 0
  for [l, new] in s:choices[s:at].changes
    let head = empty(new) ? head : l
    if l == a:lnum | return head | endif
  endfor
  return a:lnum
endfunc

" How many lines the program takes at a time, and which ones from {lnum}.
func! s:span() abort
  return len(get(s:choices[s:at], 'span', [0]))
endfunc

func! s:before(lnum) abort
  return join(s:lines[a:lnum - 1 : a:lnum + s:span() - 2], "\n")
endfunc

" The lines on which the choices do not all agree.  And of these the one that
" tells most of them apart, as s:telling: its number, and what becomes of it
" after each choice.
func! s:disputed() abort
  if exists('s:disputes') | return s:disputes | endif
  let [n, all] = [len(s:choices), {}]
  for i in range(n)
    for [lnum, new] in s:choices[i].changes
      if empty(new) | continue | endif
      if !has_key(all, lnum) | let all[lnum] = repeat([0], n) | endif
      let all[lnum][i] = new
    endfor
  endfor
  let s:disputes = sort(map(keys(filter(all, 'count(v:val, v:val[0]) < n')), 'str2nr(v:val)'), 'n')
  let [s:telling, most] = [[0, []], 0]
  for lnum in s:disputes[:499]
    let kinds = len(s:kinds(all[lnum]))
    if kinds > most
      let [s:telling, most] = [[lnum, all[lnum]], kinds]
    endif
  endfor
  return s:disputes
endfunc

func! s:kinds(list) abort
  let out = []
  for x in a:list
    if index(out, x) < 0 | call add(out, x) | endif
  endfor
  return out
endfunc

" The choices changed: {choices} it is, starting with the first.
func! s:choose(choices, at) abort
  let [s:choices, s:at, s:stored] = [a:choices, a:at, '']
  unlet! s:disputes s:telling
  call s:render()
endfunc

func! s:changed() abort
  return map(filter(copy(s:choices[s:at].changes), '!empty(v:val[1])'), 'v:val[0]')
endfunc

func! s:difference(old, new) abort
  let [a, b] = [split(a:old, '\zs'), split(a:new, '\zs')]
  let p = 0
  while p < len(a) && p < len(b) && a[p] ==# b[p] | let p += 1 | endwhile
  let q = 0
  while q < len(a) - p && q < len(b) - p && a[-1-q] ==# b[-1-q] | let q += 1 | endwhile
  let col = len(join(p ? b[: p - 1] : [], ''))
  let len = len(a:new) - col - len(join(q ? b[-q :] : [], ''))
  " nothing new to see, something is gone: mark the spot
  return [col + 1, max([1, len])]
endfunc

func! s:unmark() abort
  for id in s:matches | silent! call matchdelete(id) | endfor
  let s:matches = []
endfunc

" Only what is on the screen.
func! s:mark() abort
  call s:unmark()
  let todo = {}
  for l in s:shown()
    if has_key(s:marks, l)
      let mark = s:marks[l]
      if !has_key(todo, mark[0]) | let todo[mark[0]] = [] | endif
      call add(todo[mark[0]], len(mark) > 1 ? [l] + s:difference(mark[1], mark[2]) : l)
    endif
  endfor
  for [group, list] in items(todo)
    for i in range(0, len(list) - 1, 8)
      call add(s:matches, matchaddpos(group, list[i : i + 7], 20))
    endfor
  endfor
endfunc

" The conversation {{{1

func! s:converse(Ask) abort
  while 1
    call s:mark()
    call s:prompt()
    let c = getchar()
    let c = type(c) == type(0) ? nr2char(c) : c
    if c ==# "\<CR>" || c ==# 'y'
      let s:result.choices = s:choices
      let s:result.examples = s:examples(s:taught)
      return empty(s:kept) ? {} : extend({'changes': s:kept}, s:choices[s:at], 'keep')
    elseif c ==# "\<Esc>" || c ==# 'q' || c ==# "\<C-c>"
      return {}
    elseif c ==# "\<Tab>" || c ==# "\<C-n>"
      call s:turn(1)
    elseif c ==# "\<S-Tab>" || c ==# "\<C-p>"
      call s:turn(-1)
    elseif c ==# 'x'
      call etc#decline(remove(s:choices, s:at), s:examples(s:taught))
      if empty(s:choices) | return {} | endif
      call s:choose(s:choices, s:at % len(s:choices))
      call s:show_change()
    elseif c ==# 'e'
      call s:edit(a:Ask)
    elseif c ==# 'c'
      call s:correct(a:Ask)
    elseif c ==# ' '
      call s:play(a:Ask)
    elseif c ==# '?'
      call s:explain()
    elseif c ==# '"'
      let r = nr2char(getchar())
      if r =~# '^\a$'
        call etc#store(s:choices[s:at], r)
        let s:stored = r
      endif
    elseif c ==# ']' || c ==# '['
      if nr2char(getchar()) ==# 'c'
        call s:jump(s:changed(), c ==# ']' ? 1 : -1)
      endif
    elseif c ==? 'n'
      call s:jump(s:disputed(), c ==# 'n' ? 1 : -1)
    elseif c ==# 's'
      call s:settle(a:Ask)
    elseif c ==# '-'
      call s:drop()
    elseif c ==# 'j' || c ==# "\<Down>"
      normal! j
    elseif c ==# 'k' || c ==# "\<Up>"
      normal! k
    elseif c ==# "\<C-e>" || c ==# "\<ScrollWheelDown>"
      exe "normal! \<C-e>"
    elseif c ==# "\<C-y>" || c ==# "\<ScrollWheelUp>"
      exe "normal! \<C-y>"
    elseif c ==# "\<C-d>" || c ==# "\<C-u>" || c ==# "\<C-f>" || c ==# "\<C-b>"
          \ || c ==# "\<PageDown>" || c ==# "\<PageUp>" || c ==# 'G'
      exe 'normal! ' . c
    elseif c ==# 'g'
      normal! gg
    endif
  endwhile
endfunc

func! s:turn(by) abort
  let s:at = (s:at + a:by + len(s:choices)) % len(s:choices)
  let s:stored = ''
  call s:render()
  call s:show_change()
endfunc

" Leave the change under the cursor out, or take it back in.
func! s:drop() abort
  let lnum = s:head(s:from[line('.') - 1])
  if has_key(s:dropped, lnum)
    call remove(s:dropped, lnum)
  elseif index(s:changed(), lnum) >= 0
    let s:dropped[lnum] = 1
  endif
  call s:render()
endfunc

" The program is only text.  Change it and see.
func! s:edit(Ask) abort
  redraw
  echohl EtcKeys
  let new = input('etc. ', etc#keys#show(s:choices[s:at].keys))
  echohl None
  let keys = etc#keys#read(new)
  if keys ==# '' || keys ==# s:choices[s:at].keys
    return
  endif
  let program = extend({'keys': keys, 'steps': [['', keys, '']]}, filter(copy(s:choices[s:at]), 'v:key ==# "span"'))
  let r = a:Ask({'task': 'apply', 'programs': [program], 'skip': s:skip(s:taught)})
  if s:refused(r) | return | endif
  call insert(s:choices, s:teach(r.choices, s:taught)[0], s:at)
  call s:choose(s:choices, s:at)
endfunc

" Which is right?  Ask that about the line where the answer says most.
func! s:settle(Ask) abort
  if empty(s:disputed()) | return | endif
  let [lnum, outcomes] = s:telling
  let kinds = s:kinds(outcomes)
  call s:go(lnum)
  call s:mark()
  let text = ['line ' . lnum . ' should be', '']
  for i in range(len(kinds))
    let lines = type(kinds[i]) == type(0) ? ['(left alone)'] : kinds[i]
    let text += map(copy(lines), '(v:key ? "   " : i + 1 . "  ") . v:val')
  endfor
  let c = s:popup(text + ['', 'c  something else'], 'which one?')
  if c ==# 'c'
    return s:correct(a:Ask)
  elseif c !~# '^[1-9]$' || c > len(kinds)
    return
  endif
  let right = kinds[c - 1]
  if type(right) != type(0)
    call add(s:result.examples, [s:before(lnum), join(right, "\n"), 0, lnum])
  endif
  call s:choose(filter(copy(s:choices), 'outcomes[v:key] ==# right'), 0)
endfunc

" The line under the cursor should be something else.  Think again with that as
" one more example.
func! s:correct(Ask) abort
  let l = line('.')
  let lnum = s:from[l - 1]
  if index(s:result.skip, lnum) >= 0 || (s:span() > 1 && index(s:changed(), lnum) < 0) | return | endif
  redraw
  echohl EtcKeys
  let new = input('should be: ', getline(l))
  echohl None
  if new ==# '' || new ==# getline(l) | return | endif
  let first = index(s:from, lnum) + 1
  let lines = getline(first, first + count(s:from, lnum) - 1)
  let lines[l - first] = new
  let taught = copy(s:taught)
  let taught[lnum] = lines
  let r = a:Ask({'task': 'infer', 'examples': s:examples(taught), 'hints': s:result.hints, 'skip': s:skip(taught)})
  if s:refused(r) | return | endif
  let s:taught = taught
  if has_key(s:dropped, lnum) | call remove(s:dropped, lnum) | endif
  call s:choose(s:teach(r.choices, taught), 0)
endfunc

" See the program at work on the line under the cursor, step by step.
func! s:play(Ask) abort
  let lnum = s:from[line('.') - 1]
  let lnum = s:head(lnum)
  let n = len(filter(copy(s:from), 'v:val >= lnum && v:val < lnum + s:span()'))
  let [first, before] = [index(s:from, lnum) + 1, s:before(lnum)]
  for [B, A, _, l] in s:result.examples
    " an example stands there as the user left it
    if index(s:learned, l) >= 0 && lnum >= l && lnum <= l + count(A, "\n")
      let [lnum, first, n, before] = [l, index(s:from, l) + 1, count(A, "\n") + 1, B]
    endif
  endfor
  if before !~# '\S' | return | endif
  let steps = s:choices[s:at].steps
  let r = a:Ask({'task': 'trace', 'steps': steps, 'before': before, 'lnum': lnum})
  if has_key(r, 'error') | return | endif
  let states = [[1, before, 0, 0]] + r.states
  let told = [['', 'as it was']] + etc#keys#explain(steps)
  let i = 0
  while i >= 0 && i < len(states)
    let [ok, text, line, col] = states[i]
    let lines = split(ok ? text : states[i - 1][1], "\n", 1)
    call append(first + n - 1, lines)
    exe printf('silent keepjumps %d,%ddelete _', first, first + n - 1)
    let n = len(lines)
    call s:unmark()
    let old = split(states[max([0, i - 1])][1], "\n", 1)
    for k in range(ok ? n : 0)
      if get(old, k, '') !=# lines[k] || k >= len(old)
        call add(s:matches, matchaddpos('EtcChange', [[first + k] + s:difference(get(old, k, ''), lines[k])], 20))
      endif
    endfor
    if ok
      call add(s:matches, matchaddpos('IncSearch', [[first + line, col + 1]], 30))
    endif
    call cursor(first + line, col + 1)
    redraw
    echo printf('%d of %d  ', i, len(steps))
    echohl EtcKeys | echon substitute(told[i][0], '\s\+$', '', '') . (i ? '  ' : '')
    echohl None    | echon told[i][1]
    if !ok | echohl WarningMsg | echon '  fails here' | endif
    echohl Comment | echon '  <Space> next  <BS> back'
    echohl None
    let c = getchar()
    let c = type(c) == type(0) ? nr2char(c) : c
    let i = c ==# ' ' ? i + 1 : c ==# "\<BS>" || c ==# "\<C-h>" ? max([0, i - 1]) : -1
  endwhile
  call s:render()
  call s:go(lnum)
endfunc

func! s:refused(r) abort
  if !has_key(a:r, 'error') && !(empty(s:taught) && empty(a:r.choices[0].changes))
    return 0
  endif
  redraw
  echohl WarningMsg
  echo 'etc: ' . get(a:r, 'error', 'that changes nothing') . ' '
  echohl None
  call getchar()
  return 1
endfunc

" What is in {taught} was typed, not computed: put it with the changes.
func! s:teach(choices, taught) abort
  let given = []
  for [lnum, lines] in items(a:taught)
    let given += [[str2nr(lnum), lines]] + map(range(1, s:span() - 1), '[lnum + v:val, []]')
  endfor
  for choice in a:choices
    call sort(extend(choice.changes, given), {a, b -> a[0] - b[0]})
  endfor
  return a:choices
endfunc

func! s:skip(taught) abort
  let out = copy(s:result.skip)
  for lnum in keys(a:taught)
    let out += range(lnum, lnum + s:span() - 1)
  endfor
  return out
endfunc

func! s:examples(taught) abort
  return s:result.examples + map(items(a:taught), '[s:before(v:val[0]), join(v:val[1], "\n"), 0, str2nr(v:val[0])]')
endfunc

func! s:explain() abort
  let text = []
  for [keys, meaning] in etc#keys#explain(s:choices[s:at].steps)
    let margin = strdisplaywidth(keys) + 3
    let line = keys . '   '
    for word in split(meaning, ' ')
      if strdisplaywidth(line . word) > &columns - 6 && strdisplaywidth(line) > margin
        call add(text, line)
        let line = repeat(' ', margin)
      endif
      let line .= word . ' '
    endfor
    call add(text, line)
  endfor
  if !empty(s:learned)
    let text += ['', 'learned from line' . (len(s:learned) > 1 ? 's ' : ' ')
          \ . join(s:learned[:5], ', ') . (len(s:learned) > 6 ? ', ...' : '')]
  endif
  let text += ['', ']c [c  next, previous change', 'n N    next, previous line where the ideas differ', 's      settle which idea is right', 'x      not this idea, now or later', '-      leave this line alone, or not', 'c      correct this line, and learn from it', 'e      edit the program', 'Space  play it on this line, step by step', '"x     keep it as macro x']
  call s:popup(text, 'any key to go back')
endfunc

" Show {text} above the prompt until a key is pressed.  Returns the key.
func! s:popup(text, prompt) abort
  let text = a:text
  let width = min([&columns - 4, max(map(copy(text), 'strdisplaywidth(v:val)'))])
  let row = &lines - &cmdheight - 1
  if has('nvim')
    let buf = nvim_create_buf(v:false, v:true)
    call nvim_buf_set_lines(buf, 0, -1, v:true, map(text, '" " . v:val'))
    let win = nvim_open_win(buf, v:false, {'relative': 'editor', 'anchor': 'SW', 'row': row, 'col': 0,
          \ 'width': width + 1, 'height': len(text), 'style': 'minimal', 'border': 'single', 'noautocmd': v:true})
    call nvim_win_set_option(win, 'winhighlight', 'NormalFloat:Normal,FloatBorder:Comment')
  elseif has('popupwin')
    let win = popup_create(text, {'line': row, 'col': 1, 'pos': 'botleft', 'maxwidth': width,
          \ 'border': [], 'padding': [0, 0, 0, 1], 'highlight': 'Normal', 'borderhighlight': ['Comment'],
          \ 'borderchars': &encoding ==# 'utf-8' ? ['─', '│', '─', '│', '┌', '┐', '┘', '└'] : []})
  else
    redraw
    echo join(text, "\n")
  endif
  redraw
  echohl Comment | echo a:prompt | echohl None
  try
    let c = getchar()
    return type(c) == type(0) ? nr2char(c) : c
  finally
    if has('nvim')
      call nvim_win_close(win, v:true)
      call nvim_buf_delete(buf, {'force': v:true})
    elseif has('popupwin')
      call popup_close(win)
    endif
  endtry
endfunc

" The program goes in the status line, what you can do about it goes below.
func! s:prompt() abort
  let choice = s:choices[s:at]
  let keys = etc#keys#show(choice.keys)
  let room = winwidth(0) - 8
  if strdisplaywidth(keys) > room
    let keys = strcharpart(keys, 0, room - 3) . '...'
  endif
  let &l:statusline = ' etc.  ' . substitute(keys, '%', '%%', 'g')
  redraw

  let n = len(filter(copy(s:kept), '!empty(v:val[1])'))
  let [d, k] = [len(s:changed()) - n, len(choice.skipped)]
  let info = printf('%d line%s', n, n == 1 ? '' : 's') . (d ? printf(', %d dropped', d) : '') . (k ? printf(', %d skipped', k) : '')
  let stored = s:stored ==# '' ? '' : '  @' . s:stored
  let room = get(v:, 'echospace', &columns - 14) - strdisplaywidth(info . stored . '  ? help')
  if len(s:choices) > 1
    let [which, hint] = [printf('  [%d of %d', s:at + 1, len(s:choices)), '']
    if !empty(s:disputed())
      let hint = printf(', line %d %s', s:telling[0], len(s:kinds(s:telling[1])) == len(s:choices) ? 'settles it' : 'helps')
    endif
    " what to do about it comes first
    let hint = strdisplaywidth(which . hint . ']  <CR> do it  <Esc> no') <= room ? hint : ''
    let info .= which . hint . ']'
    let room -= strdisplaywidth(which . hint . ']')
  endif
  let info .= stored
  let help = ''
  for h in ['  <CR> do it', '  <Esc> no'] + (len(s:choices) > 1 ? ['  <Tab> other', '  s settle', '  n differs'] : [])
        \ + ['  - drop', '  c correct', '  e edit']
    if strdisplaywidth(help . h) > room | break | endif
    let help .= h
  endfor
  let help .= '  ? help'
  echo info
  echohl Comment | echon help | echohl None
endfunc

let &cpoptions = s:cpo_save
unlet s:cpo_save

" vim: set sw=2 et fdm=marker:
