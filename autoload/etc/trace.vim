" etc.vim - what the search did, written down
"
" Runs in the child Vim, after a search, and only when $ETC_TRACE names a file.
" The search has noted which steps it tried.  This presses those keys again,
" from the start of the line, and appends what Vim really gave to that file,
" one line of JSON for each search.  The file holds text from the buffer, and
" unlike the temporary copies it stays.
"
"   before, after, col, lnum   the example
"   ms, stopped     how long the search took, and what ended it: 'time',
"                   'cost', 'count' or 'done'
"   expanded, execs, found, valid   as the search counts them
"   presses         times it pressed keys to see what they do
"   nodes           the states it reached, in that order: [parent, cost so far,
"                   estimated cost to go, keys, text, column, as modelled,
"                   untouched lines the keys have beeped on]
"   peek            the untouched lines taken along, [text, lnum]
"   tries           steps it followed: [node, keys, first new node, how many,
"                   ran, text, column, presses so far]; ran is 0 for a beep
"   goals           [node, tries before it was found] that read like 'after'
"   exact           those of them that do so when Vim runs the keys
"   programs        all programs that give exactly the edit
"   ideas           the distinct ones, best first: keys, steps, score, fails,
"                   returned, and plays: [lnum, line, [[ran, text, column] for
"                   every step]] for lines that were never edited
"   chosen          the program on offer

func! etc#trace#write(file, seen, fn) abort
  let ex = a:seen.ex[0]
  let nodes = a:seen.nodes

  " the keys that lead to each state
  let path = []
  for node in nodes
    call add(path, node[2] < 0 ? '' : path[node[2]] . node[3][1])
  endfor

  let states = []
  for i in range(len(nodes))
    let [state, g, parent, step; _] = nodes[i]
    let h = max(map(range(len(a:seen.ex)), 'a:seen.ex[v:val].legal[state[v:val][0]]'))
    let [ok, text, col] = s:press(a:fn, path[i], ex.B, ex.col, ex.lnum)
    let same = ok && text ==# state[0][0] && col == state[0][1]
    let beeped = len(filter(copy(state), 'empty(v:val)'))
    call add(states, [parent, g, h, empty(step) ? '' : step[1], text, col, same ? 1 : 0, beeped])
  endfor

  let tries = []
  let have = 1
  let at = []
  for [id, what, upto, presses] in a:seen.trail
    call add(at, len(tries))
    " two that the search does not really try
    if what[1] ==# 'm' && nodes[id][4] >= 3
      continue
    elseif what[1] ==# 'y' && !empty(nodes[id][3]) && nodes[id][3][0] ==# 'y'
      continue
    endif
    let keys = s:keys(a:fn, what)
    let ran = [1, '', 0]
    if upto == have
      let ran = s:press(a:fn, path[id] . keys, ex.B, ex.col, ex.lnum)
    endif
    call add(tries, [id, keys, have, upto - have] + ran + [presses])
    let have = upto
  endfor
  call add(at, len(tries))

  let goals = map(copy(a:seen.goals), '[v:val[0], at[v:val[1]]]')
  let exact = []
  for [id, _] in goals
    if s:press(a:fn, path[id], ex.B, ex.col, ex.lnum)[:1] == [1, ex.A]
      call add(exact, id)
    endif
  endfor

  let ideas = []
  for idea in a:seen.ideas
    let plays = []
    for [line, lnum; col] in a:seen.sample
      let [keys, steps] = ['', []]
      for step in idea.steps
        let keys .= step[1]
        call add(steps, s:press(a:fn, keys, line, get(col, 0, 0), lnum))
        if !steps[-1][0] | break | endif
      endfor
      call add(plays, [lnum, line, steps])
    endfor
    call add(ideas, {'keys': idea.keys, 'steps': map(copy(idea.steps), 'v:val[1]'), 'score': idea.score,
          \ 'fails': idea.fails, 'returned': index(a:seen.returned, idea.keys) >= 0, 'plays': plays})
  endfor

  let out = {'before': ex.B, 'after': ex.A, 'col': ex.col, 'lnum': ex.lnum,
        \ 'ms': a:seen.ms, 'stopped': a:seen.stopped, 'peek': a:seen.peek,
        \ 'expanded': a:seen.stats.expanded, 'execs': a:seen.stats.execs, 'found': a:seen.stats.found, 'valid': a:seen.stats.valid,
        \ 'presses': empty(a:seen.trail) ? 0 : a:seen.trail[-1][3],
        \ 'nodes': states, 'tries': tries, 'goals': goals, 'exact': exact,
        \ 'programs': a:seen.programs, 'ideas': ideas,
        \ 'chosen': get(a:seen.returned, 0, '')}
  call writefile([json_encode(out)], a:file, 'a')
endfunc

" [ran, text, column]
func! s:press(fn, keys, line, col, lnum) abort
  let [ok, text] = a:fn.run(a:keys, a:line, a:col, a:lnum)
  return [ok, text, ok ? col('.') - 1 : 0]
endfunc

" What a step that was tried types, as far as that is known without its text.
func! s:keys(fn, what) abort
  let kind = a:what[1]
  if kind ==# 'm'
    return a:what[2]
  elseif kind ==# 'p' || kind ==# 'P'
    return kind
  elseif kind ==# 'r'
    return 'r' . a:what[2]
  elseif kind ==# 'n'
    let n = abs(a:what[2])
    return (n > 1 ? n : '') . (a:what[2] > 0 ? "\<C-a>" : "\<C-x>")
  endif
  return a:fn.keys_of(kind, a:what[2]) . (kind ==# 'c' ? "\<Esc>" : '')
endfunc
