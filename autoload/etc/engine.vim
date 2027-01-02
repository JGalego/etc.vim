" etc.vim - the synthesizer
"
" This file runs in a child Vim (see etc#engine#main), never in yours.
"
" Given lines before and after an edit, it finds the keystrokes that turn one
" into the other.  It is an A* search over editor states:
"
"   state   for every line: its text, the cursor, the unnamed register and "0
"   edge    a motion, or an edit (operator + region, insert, paste, case, ...)
"   goal    every example line reads exactly as the user left it
"
" Three ideas keep this small and honest:
"
" 1. Vim is the oracle.  Where `w` lands and what `i(` covers is found by
"    pressing the keys in a scratch buffer, and every finished program is run
"    from scratch before anyone gets to see it.  The model below may be wrong;
"    then we lose a candidate, never the user's text.
"
" 2. An intermediate text is legal only if it is A[:i] . B[j:] for a point on
"    an alignment of before (B) and after (A).  That prunes nearly everything.
"
" 3. A few lines the user has NOT edited yet take part in the search.  Nobody
"    knows what they should become, but a program that beeps on them is a poor
"    guess, and two programs that treat them alike are the same guess.
"
" Costs are in half keystrokes.
"
" With $ETC_TRACE naming a file, the search also notes what it tries, and
" autoload/etc/trace.vim writes it down there.  Without, it does neither.

let s:cpo_save = &cpoptions
set cpoptions&vim

let s:FAR = 9999
" how far f, t, F and T look
let s:SIGHT = 2000
" how the keys of a number that follows the line number begin
let s:COUNTS = "\<C-r>=line('.')"
let s:here = expand('<sfile>:p:h')

" Options and state {{{1

func! s:reset(opts) abort
  let s:golf    = get(a:opts, 'golf', 0)
  let s:budget  = get(a:opts, 'budget', 1000) / 1000.0
  let s:ai      = &autoindent
  let s:mcache  = {}
  let s:rcache  = {}
  let s:m1cache = {}
  let s:r1cache = {}
  let s:ecache  = {}
  let s:uncache = {}
  let s:chars   = {}
  let s:ccache  = {}
  let s:ucache  = {}
  let s:loaded  = "\x01"
  let s:execs   = 0
  let s:tracing = $ETC_TRACE !=# ''
  " keys pressed that s:execs leaves out, counted for the trace only
  let s:unseen  = 0
endfunc

" The oracle {{{1

" The scratch buffer always has a line above and a line below, so that a
" motion that would leave the line in real life leaves it here too.
func! s:load(text) abort
  if stridx(a:text, "\n") >= 0
    silent %delete _
    call setline(1, ['x'] + split(a:text, "\n", 1) + ['x'])
  else
    if line('$') != 3
      silent %delete _
    endif
    call setline(1, ['x', a:text, 'x'])
  endif
  let s:loaded = a:text
endfunc

" Run {keys} with the cursor on byte {col} of {text}.  Returns [ok, text].
" Not ok means what it means for a macro: a command failed and the rest of
" the keys were dropped.
func! s:run(keys, text, col, lnum) abort
  call s:load(a:text)
  let s:loaded = "\x01"
  let s:execs += 1
  call setreg('0', '')
  call setreg('"', '')
  call cursor(2, a:col + 1)
  let g:etc_ok = 0
  " the line number of a number that counts, not one that was typed as text
  let keys = stridx(a:keys, s:COUNTS) < 0 ? a:keys
        \ : substitute(a:keys, "\\C\x12=\\zsline('\\.')", a:lnum, 'g')
  try
    exe 'normal! ' . keys . ":let g:etc_ok = 1\<CR>"
  catch
    return [0, '']
  endtry
  let last = line('$')
  if !g:etc_ok || last < 3 || getline(1) !=# 'x' || getline(last) !=# 'x'
    return [0, '']
  endif
  return [1, join(getline(2, last - 1), "\n")]
endfunc

" Small helpers {{{1

func! s:charlen(text, col) abort
  return len(matchstr(a:text, '.', a:col))
endfunc

" Byte index of the character before {col}, or 0.
func! s:before(text, col) abort
  return a:col <= 0 ? 0 : a:col - len(matchstr(strpart(a:text, 0, a:col), '.$'))
endfunc

func! s:lcp(a, b) abort
  if a:a ==# a:b
    return len(a:a)
  endif
  let [lo, hi] = [0, min([len(a:a), len(a:b)])]
  while lo < hi
    let mid = (lo + hi + 1) / 2
    if strpart(a:a, 0, mid) ==# strpart(a:b, 0, mid)
      let lo = mid
    else
      let hi = mid - 1
    endif
  endwhile
  " never split a multibyte character
  while lo > 0 && lo < len(a:a) && and(char2nr(a:a[lo], 0), 0xC0) == 0x80 && a:a[lo] >=# "\x80"
    let lo -= 1
  endwhile
  return lo
endfunc

func! s:chars_of(text) abort
  if !has_key(s:chars, a:text)
    let [out, p] = [[], 0]
    for ch in split(a:text, '\zs')
      call add(out, [p, ch])
      let p += len(ch)
    endfor
    let s:chars[a:text] = out
  endif
  return s:chars[a:text]
endfunc

" Alignment {{{1

" Cheapest way to turn list b into list a: opening a hunk is dear, typing is
" not cheap, deleting is nearly free.  Returns hunks [i1, i2, j1, j2]: a[i1:i2)
" replaces b[j1:j2).
func! s:align(a, b, wa, open) abort
  let [n, m] = [len(a:a), len(a:b)]
  let open = a:open
  " row j over i; cost ending in a match (M) or inside a hunk (G)
  let M = [[0]] | let G = [[s:FAR]]
  let back = [[0]]
  for i in range(1, n)
    call add(M[0], s:FAR)
    call add(G[0], open + s:sum(a:wa, i))
  endfor
  for j in range(1, m)
    let [pm, pg] = [M[j-1], G[j-1]]
    let rm = [s:FAR]
    let rg = [open + j]
    let bj = a:b[j-1]
    for i in range(1, n)
      call add(rm, a:a[i-1] ==# bj ? min([pm[i-1], pg[i-1]]) : s:FAR)
      let w = a:wa[i-1]
      call add(rg, min([pm[i] + open + 1, pg[i] + 1, rm[i-1] + open + w, rg[i-1] + w]))
    endfor
    call add(M, rm) | call add(G, rg)
  endfor
  let hunks = []
  let [i, j] = [n, m]
  let state = M[m][n] <= G[m][n] ? 'M' : 'G'
  let [i2, j2] = [i, j]
  while i > 0 || j > 0
    if state ==# 'M'
      let i -= 1 | let j -= 1
      let state = (i == 0 && j == 0) || M[j][i] <= G[j][i] ? 'M' : 'G'
      let [i2, j2] = [i, j]
    else
      let v = G[j][i]
      let was = 'G'
      if j > 0 && G[j-1][i] + 1 == v
        let j -= 1
      elseif i > 0 && G[j][i-1] + a:wa[i-1] == v
        let i -= 1
      elseif j > 0 && M[j-1][i] + open + 1 == v
        let j -= 1 | let was = 'M'
      else
        let i -= 1 | let was = 'M'
      endif
      if was ==# 'M' || (i == 0 && j == 0)
        call insert(hunks, [i, i2, j, j2])
        let state = 'M'
        let [i2, j2] = [i, j]
      endif
    endif
  endwhile
  return hunks
endfunc

func! s:sum(list, n) abort
  let t = 0
  for k in range(a:n)
    let t += a:list[k]
  endfor
  return t
endfunc

func! s:offsets(list, base) abort
  let out = [a:base]
  for x in a:list
    call add(out, out[-1] + len(x))
  endfor
  return out
endfunc

" All plausible readings of before -> after, as lists of byte hunks.
func! s:readings(B, A) abort
  let p = s:lcp(a:A, a:B)
  let [ra, rb] = [strpart(a:A, p), strpart(a:B, p)]
  let q = 0
  let [ca, cb] = [split(ra, '\zs'), split(rb, '\zs')]
  while q < len(ca) && q < len(cb) && ca[-1-q] ==# cb[-1-q]
    let q += 1
  endwhile
  let ca = q ? ca[: -1-q] : ca
  let cb = q ? cb[: -1-q] : cb
  let [ea, eb] = [p + len(join(ca, '')), p + len(join(cb, ''))]
  let whole = [[p, ea, p, eb]]
  let out = [whole]

  " slide a pure insertion or deletion as far left as it goes
  if ea == p || eb == p
    let [t, s, e] = eb == p ? [a:A, p, ea] : [a:B, p, eb]
    while s > 0 && t[s-1] ==# t[e-1] && t[s-1] <# "\x80"
      let s -= 1 | let e -= 1
      let d = p - s
      call add(out, [[p-d, ea-d, p-d, eb-d]])
      if d > 40 | break | endif
    endwhile
    return out
  endif

  " character by character
  if len(ca) * len(cb) <= 4000
    let [oa, ob] = [s:offsets(ca, p), s:offsets(cb, p)]
    for open in len(ca) < 12 ? [20, 3] : [20]
      let h = s:align(ca, cb, map(copy(ca), '5'), open)
      call add(out, map(h, '[oa[v:val[0]], oa[v:val[1]], ob[v:val[2]], ob[v:val[3]]]'))
    endfor
  endif

  " word by word, over the whole line
  let pat = '\w\+\zs\|\s\+\zs\|\W\zs'
  let [ta, tb] = [split(a:A, pat), split(a:B, pat)]
  if len(ta) * len(tb) <= 4000
    let [oa, ob] = [s:offsets(ta, 0), s:offsets(tb, 0)]
    for open in [20, 3]
      let h = s:align(ta, tb, map(copy(ta), '5 * len(v:val)'), open)
      call add(out, map(h, '[oa[v:val[0]], oa[v:val[1]], ob[v:val[2]], ob[v:val[3]]]'))
    endfor
  endif
  return out
endfunc

" Everything the search needs to know about one example.
"   legal  text -> estimated cost to go
"   cuts   where in A an untouched tail of B may resume, see s:resume()
func! s:study(B, A, col, lnum) abort
  let ex = {'B': a:B, 'A': a:A, 'col': a:col, 'lnum': a:lnum, 'legal': {}, 'cuts': [], 'need': ''}
  let nb = s:norm(a:B)
  let ex.nb = nb
  let ex.cased = 0
  let ex.words = {}
  for word in split(a:B, "[^A-Za-z0-9_\x80-\xff]\\+")
    let ex.words[word] = 1
  endfor
  let ex.longwords = filter(map(keys(ex.words), 's:norm(v:val)'), 'len(v:val) > 2')
  let seen = {}
  let ex.readings = s:readings(a:B, a:A)
  for hunks in ex.readings
    if has_key(seen, string(hunks)) | continue | endif
    let seen[string(hunks)] = 1
    let togo = 0
    let far = 0
    let end = [len(a:A), len(a:B)]
    call s:legal(ex, a:A, 0)
    for [i1, i2, j1, j2] in reverse(copy(hunks))
      " the matched run after this hunk
      call add(ex.cuts, [j2, end[1], i2 - j2])
      call s:legal(ex, strpart(a:A, 0, i2) . strpart(a:B, j2), togo)
      let ins = strpart(a:A, i1, i2 - i1)
      let del = strpart(a:B, j1, j2 - j1)
      let ex.need .= "\x02" . ins
      " getting to a later hunk takes a motion, unless it is at the end
      let togo += far
      let far = j2 < len(a:B) ? 3 : 0
      if ins ==# ''
        let cost = 2
      elseif tolower(ins) ==# tolower(del)
        let ex.cased = 1
        let cost = 2
      else
        let cost = 4 + 2 * s:typing(ins, nb)
      endif
      let togo += cost
      for j in range(j1, j2)
        call s:legal(ex, strpart(a:A, 0, i1) . strpart(a:B, j), togo)
      endfor
      let end = [i1, j1]
    endfor
    call add(ex.cuts, [0, end[1], 0])
  endfor
  let ex.needn = s:norm(ex.need)
  return ex
endfunc

func! s:legal(ex, text, togo) abort
  if get(a:ex.legal, a:text, s:FAR) > a:togo
    let a:ex.legal[a:text] = a:togo
  endif
endfunc

" Where in A the text after an edit may resume, when {tail} of B is left
" untouched.  Each of the cuts [from, to, shift] says that a tail starting at
" byte j of B, from <= j <= to, may resume at byte j + shift of A.  Kept like
" this, a long line costs no more than a short one.
func! s:resume(ex, tail) abort
  let out = []
  let j = len(a:ex.B) - len(a:tail)
  if j < 0 || strpart(a:ex.B, j) !=# a:tail
    return out
  endif
  for [from, to, shift] in a:ex.cuts
    if j >= from && j <= to && index(out, j + shift) < 0
      call add(out, j + shift)
    endif
  endfor
  return out
endfunc

" Text with case and word separators ignored: the shape a name keeps when it
" goes from foo_bar to FooBar.
func! s:norm(text) abort
  return tolower(substitute(a:text, '[_ -]', '', 'g'))
endfunc

" Lower bound on the keys needed to type {text}, some of which may be copied.
func! s:typing(text, nb) abort
  let n = strchars(a:text)
  for word in split(a:text, '\W\+')
    if len(word) > 3 && stridx(a:nb, s:norm(word)) >= 0
      let n -= len(word) - 3
    endif
  endfor
  return n
endfunc

" Motions and regions, as Vim sees them {{{1

let s:VIM_MOTIONS = ['w', 'b', 'e', 'ge', 'W', 'B', 'E', '3w', '4w', '3e', '3b', '3W', '3E']

func! s:motions(T, c) abort
  let key = a:c . ':' . a:T
  if has_key(s:mcache, key)
    return s:mcache[key]
  endif
  let m = {}
  let s:mcache[key] = m
  let L = len(a:T)
  if L == 0
    return m
  endif
  if s:loaded isnot# a:T
    call s:load(a:T)
  endif
  let c1 = a:c + 1
  for k in s:VIM_MOTIONS + (a:T =~# '[][(){}]' ? ['%'] : [])
    call cursor(2, c1)
    exe 'normal! ' . k
    if col('.') != c1 && line('.') == 2
      let m[k] = col('.') - 1
    endif
  endfor
  let s:execs += len(s:VIM_MOTIONS)
  if s:tracing && a:T =~# '[][(){}]' | let s:unseen += 1 | endif
  let last = s:before(a:T, L)
  let ind = min([match(a:T . 'x', '\S'), last])
  if a:c != 0    | let m['0'] = 0    | endif
  let m['^'] = ind
  if a:c != last | let m['$'] = last | endif
  let chars = s:chars_of(a:T)
  let at = 0
  while chars[at][0] < a:c | let at += 1 | endwhile
  for n in [1, 3, 4, 5]
    let pre = n > 1 ? n : ''
    if at + n < len(chars) | let m[pre . 'l'] = chars[at + n][0] | endif
    if at - n >= 0         | let m[pre . 'h'] = chars[at - n][0] | endif
  endfor
  " nobody aims at something thousands of characters away
  let seen = {}
  for i in range(at + 1, min([len(chars), at + s:SIGHT]) - 1)
    let [p, ch] = chars[i]
    let n = get(seen, ch, 0) + 1
    let seen[ch] = n
    if n <= 4
      let k = n > 1 ? n : ''
      let m[k . 'f' . ch] = p
      if i > at + 1
        let m[k . 't' . ch] = chars[i-1][0]
      endif
    endif
  endfor
  let seen = {}
  for i in range(at - 1, max([0, at - s:SIGHT]), -1)
    let [p, ch] = chars[i]
    let n = get(seen, ch, 0) + 1
    let seen[ch] = n
    if n <= 2
      let k = n > 1 ? n : ''
      let m[k . 'F' . ch] = p
      if i < at - 1
        let m[k . 'T' . ch] = chars[i+1][0]
      endif
    endif
  endfor
  return m
endfunc

" Which text objects can possibly exist in {T}.
func! s:objects(T) abort
  let out = ['iw', 'aw', 'iW', 'aW', '2aw']
  for [need, objs] in [['"', ['i"', 'a"']], ["'", ["i'", "a'"]], ['`', ['i`', 'a`']],
        \ ['(', ['i(', 'a(']], ['[', ['i[', 'a[']], ['{', ['i{', 'a{']],
        \ ['<', ['i<', 'a<']], ['</', ['it', 'at']]]
    if stridx(a:T, need) >= 0
      call extend(out, objs)
    endif
  endfor
  return out
endfunc

" Region name -> [start, end).  Names starting with = have no operator form
" of their own; see s:keys_of().  'cw' and 'cW' are c's private notion of w.
func! s:regions(T, c) abort
  let key = a:c . ':' . a:T
  if has_key(s:rcache, key)
    return s:rcache[key]
  endif
  let c = a:c
  let L = len(a:T)
  let ind = match(a:T . 'x', '\S')
  let r = {'=S': [0, L], '=A': [L, L], '=I': [ind, ind]}
  let s:rcache[key] = r
  if L == 0
    return r
  endif
  let m = s:motions(a:T, c)
  let cl = s:charlen(a:T, c)
  let r['=i'] = [c, c]
  let r['=a'] = [c + cl, c + cl]
  let r['$'] = [c, L]
  if c > 0 | let r['0'] = [0, c] | endif
  if c != ind && ind < L | let r['^'] = [min([c, ind]), max([c, ind])] | endif
  let r['l'] = [c, c + cl]
  let chars = s:chars_of(a:T)
  let at = 0
  while chars[at][0] < c | let at += 1 | endwhile
  for n in range(2, 9)
    if at + n < len(chars)      | let r[n . 'l'] = [c, chars[at + n][0]]
    elseif at + n == len(chars) | let r[n . 'l'] = [c, L]
    endif
  endfor
  if at > 0 | let r['h'] = [chars[at-1][0], c] | endif
  let plain = len(chars) == L
  for [k, p] in items(m)
    let kind = k =~# '^\d' ? k[1] : k[0]
    if stridx('fteE', kind) >= 0
      let r[k] = [c, p + (plain ? 1 : s:charlen(a:T, p))]
    elseif stridx('FTbB', kind) >= 0 || k ==# 'ge' || k ==# 'gE'
      let r[k] = [p, c]
    elseif kind ==? 'w'
      let r[k] = [c, p]
    elseif kind ==# '%'
      let r[k] = [min([c, p]), max([c, p]) + 1]
    endif
  endfor
  " dge takes both ends along; nobody uses it
  if has_key(r, 'ge') | unlet r['ge'] | endif
  for w in ['w', 'W', 'e', 'E']
    if !has_key(m, w)
      if w ==? 'w' | let r[w] = [c, L] | endif
    else
      let m2 = s:motions(a:T, m[w])
      if has_key(m2, w)
        let r['2' . w] = [c, w ==? 'w' ? m2[w] : m2[w] + s:charlen(a:T, m2[w])]
      elseif w ==? 'w'
        let r['2' . w] = [c, L]
      endif
    endif
  endfor
  for obj in ['w', 'W'] + s:objects(a:T)
    call setline(2, a:T)
    call cursor(2, c + 1)
    exe 'normal! c' . obj . "\<C-v>\x01\<Esc>"
    if s:tracing | let s:unseen += 1 | endif
    let t = getline(2)
    let p = stridx(t, "\x01")
    if p >= 0 && line('$') == 3
      let r[obj ==? 'w' ? 'c' . obj : obj] = [p, L - (len(t) - p - 1)]
    endif
    if line('$') != 3
      call s:load(a:T)
    endif
  endfor
  call setline(2, a:T)
  let s:loaded = a:T
  return r
endfunc

" The same two tables for a text that may span lines: look at the cursor's own
" line and shift.
func! s:local(what, T, c) abort
  if stridx(a:T, "\n") < 0
    return a:what ==# 'm' ? s:motions(a:T, a:c) : s:regions(a:T, a:c)
  endif
  let [line, b] = s:own_line(a:T, a:c)
  if a:what ==# 'm'
    return map(copy(s:motions(line, a:c - b)), 'v:val + b')
  endif
  return map(copy(s:regions(line, a:c - b)), '[v:val[0] + b, v:val[1] + b]')
endfunc

func! s:own_line(T, c) abort
  let b = a:c > 0 ? strridx(a:T, "\n", a:c - 1) + 1 : 0
  let e = stridx(a:T, "\n", a:c)
  return [e < 0 ? strpart(a:T, b) : strpart(a:T, b, e - b), b]
endfunc

" One entry of s:motions(), without building the table.  -1 is a beep.  Going
" where you already are is fine.
func! s:motion(T, c, k) abort
  let key = a:c . ':' . a:k . ':' . a:T
  if !has_key(s:m1cache, key)
    if stridx(a:T, "\n") < 0
      let s:m1cache[key] = s:motion1(a:T, a:c, a:k)
    else
      let [line, b] = s:own_line(a:T, a:c)
      let p = s:motion1(line, a:c - b, a:k)
      let s:m1cache[key] = p < 0 ? p : p + b
    endif
  endif
  return s:m1cache[key]
endfunc

func! s:motion1(T, c, k) abort
  let L = len(a:T)
  if L == 0 | return a:k =~# '^[0^$]$' ? 0 : -1 | endif
  let n = a:k =~# '^[1-9]' ? a:k[0] : 1
  let k = a:k =~# '^[1-9]' ? strpart(a:k, 1) : a:k
  if k ==# '0'     | return 0
  elseif k ==# '^' | return min([match(a:T . 'x', '\S'), s:before(a:T, L)])
  elseif k ==# '$' | return s:before(a:T, L)
  elseif k ==# 'l' || k ==# 'h'
    let p = a:c
    for _ in range(n)
      let q = k ==# 'l' ? p + s:charlen(a:T, p) : s:before(a:T, p)
      if q >= L || q == p | return p == a:c ? -1 : p | endif
      let p = q
    endfor
    return p
  elseif k[0] ==? 'f' || k[0] ==? 't'
    let ch = strpart(k, 1)
    let p = a:c
    for _ in range(n)
      if k[0] ==# 'f' || k[0] ==# 't'
        let p = stridx(a:T, ch, p + s:charlen(a:T, p))
      else
        let p = p > 0 ? strridx(a:T, ch, p - 1) : -1
      endif
      if p < 0 | return -1 | endif
    endfor
    return k[0] ==# 't' ? s:before(a:T, p) : k[0] ==# 'T' ? p + s:charlen(a:T, p) : p
  endif
  if s:loaded isnot# a:T
    call s:load(a:T)
  endif
  let s:execs += 1
  call cursor(2, a:c + 1)
  exe 'normal! ' . a:k
  return line('.') == 2 && col('.') != a:c + 1 ? col('.') - 1 : -1
endfunc

" One entry of s:regions(), likewise.  [] is a beep.
func! s:region(T, c, op, name) abort
  let name = a:op ==# 'c' && a:name ==? 'w' ? 'c' . a:name : a:name
  let key = a:c . ':' . name . ':' . a:T
  if !has_key(s:r1cache, key)
    if stridx(a:T, "\n") < 0
      let s:r1cache[key] = s:region1(a:T, a:c, name)
    else
      let [line, b] = s:own_line(a:T, a:c)
      let r = s:region1(line, a:c - b, name)
      let s:r1cache[key] = empty(r) ? r : [r[0] + b, r[1] + b]
    endif
  endif
  return s:r1cache[key]
endfunc

func! s:region1(T, c, name) abort
  let full = get(s:rcache, a:c . ':' . a:T, {})
  if !empty(full)
    return get(full, a:name, [])
  endif
  let [name, c, L] = [a:name, a:c, len(a:T)]
  let ind = match(a:T . 'x', '\S')
  if name ==# '=A'     | return [L, L]
  elseif name ==# '=I' | return [ind, ind]
  elseif name ==# '=S' | return [0, L]
  elseif name ==# '=i' | return [c, c]
  elseif L == 0        | return []
  elseif name ==# '=a' | return [c + s:charlen(a:T, c), c + s:charlen(a:T, c)]
  elseif name ==# '$'  | return [c, L]
  elseif name ==# '0'  | return c > 0 ? [0, c] : []
  elseif name ==# '^'  | return c != ind ? [min([c, ind]), max([c, ind])] : []
  elseif name =~# '^\d\=l$'
    let p = c
    for _ in range(name ==# 'l' ? 1 : name[0])
      let p += s:charlen(a:T, p)
    endfor
    return [c, min([p, L])]
  elseif name ==# 'h'  | return c > 0 ? [s:before(a:T, c), c] : []
  elseif name =~# '^\%([ia].\|2aw\|cw\|cW\)$'
    call s:load(a:T)
    let s:loaded = "\x01"
    let s:execs += 1
    call cursor(2, c + 1)
    exe 'normal! ' . (name[0] ==# 'c' ? '' : 'c') . name . "\<C-v>\x01\<Esc>"
    let t = getline(2)
    let p = stridx(t, "\x01")
    return p >= 0 && line('$') == 3 ? [p, L - (len(t) - p - 1)] : []
  endif
  let kind = name =~# '^\d' ? name[1] : name[0]
  let p = s:motion1(a:T, c, name)
  if p < 0
    " dw on the last word takes what is left
    if kind ==? 'w' && (name ==? 'w' || s:motion1(a:T, c, kind) >= 0)
      return [c, L]
    endif
    return []
  endif
  if kind =~# '[fteE]'      | return [c, p + s:charlen(a:T, p)]
  elseif kind ==? 'w'       | return [c, p]
  elseif kind ==# '%'       | return [min([c, p]), max([c, p]) + 1]
  else                      | return [p, c]
  endif
endfunc

let s:SHORT = {'dl': 'x', 'dh': 'X', 'd$': 'D', 'c$': 'C', 'cl': 's', '~l': '~',
      \ 'c=S': 'S', 'c=A': 'A', 'c=I': 'I', 'c=i': 'i', 'c=a': 'a'}

func! s:keys_of(op, name) abort
  let k = a:op . a:name
  if has_key(s:SHORT, k)
    return s:SHORT[k]
  endif
  if a:name =~# '^\dl$' && (a:op ==# 'd' || a:op ==# 'c' || a:op ==# '~')
    return a:name[0] . {'d': 'x', 'c': 's', '~': '~'}[a:op]
  endif
  return get({'U': 'gU', 'u': 'gu', '~': 'g~'}, a:op, a:op) . a:name
endfunc

" Costs {{{1

" What it costs to say {name}: its length, plus how little we would trust it
" on a line we have not seen.  Counting and naming a letter are brittle;
" punctuation, words and text objects are what lines of the same kind share.
func! s:cost(keys, name) abort
  let id = a:keys . "\n" . a:name
  if !has_key(s:ccache, id)
    let s:ccache[id] = s:cost1(a:keys, a:name)
  endif
  return s:ccache[id]
endfunc

func! s:cost1(keys, name) abort
  let c = 2 * strchars(a:keys)
  if s:golf
    return c
  endif
  if a:name =~# '^\d'                     | let c += 2 | endif
  if a:name =~# '^\d\=[fFtT]\w$'          | let c += 4 | endif
  if a:name =~# '^\d\=[fF]\W$'           | let c -= 1 | endif
  if a:keys =~# '^\d\=[tT].$'            | let c += 1 | endif
  if a:name =~# '^\d\=[hl]$'              | let c += 2 | endif
  if a:name =~# '^[ia][^wW]$'             | let c -= 2 | endif
  if a:name =~# '^=[AI]$' || (a:name ==# '$' && a:keys !=# '$') | let c -= 1 | endif
  return c
endfunc

" What to type {{{1

" Ways to derive new text from a register.  [expression, function, cost]
let s:DERIVE = {
      \ 'id':     ['', {v -> v}, 4],
      \ 'UPPER':  ['toupper(@")', {v -> toupper(v)}, 9],
      \ 'lower':  ['tolower(@")', {v -> tolower(v)}, 9],
      \ 'Capital': ["substitute(@\",'.','\\u&','')", {v -> substitute(v, '.', '\u&', '')}, 9],
      \ 'uncapital': ["substitute(@\",'.','\\l&','')", {v -> substitute(v, '.', '\l&', '')}, 9],
      \ 'Pascal': ["substitute(@\",'\\v(^|[_-])(.)','\\u\\2','g')", {v -> substitute(v, '\v(^|[_-])(.)', '\u\2', 'g')}, 10],
      \ 'camel':  ["substitute(@\",'\\v[_-](.)','\\u\\1','g')", {v -> substitute(v, '\v[_-](.)', '\u\1', 'g')}, 10],
      \ 'snake':  ["tolower(substitute(@\",'\\v\\C(\\l)(\\u)','\\1_\\2','g'))", {v -> tolower(substitute(v, '\v\C(\l)(\u)', '\1_\2', 'g'))}, 10],
      \ 'SNAKE':  ["toupper(substitute(@\",'\\v\\C(\\l)(\\u)|-','\\1_\\2','g'))", {v -> toupper(substitute(v, '\v\C(\l)(\u)|-', '\1_\2', 'g'))}, 10],
      \ 'kebab':  ["tolower(substitute(@\",'\\v\\C(\\l)(\\u)|_','\\1-\\2','g'))", {v -> tolower(substitute(v, '\v\C(\l)(\u)|_', '\1-\2', 'g'))}, 10],
      \ 'words':  ["tolower(substitute(tr(@\",'_-','  '),'\\v\\C(\\l)(\\u)','\\1 \\2','g'))", {v -> tolower(substitute(tr(v, '_-', '  '), '\v\C(\l)(\u)', '\1 \2', 'g'))}, 10],
      \ 'Title':  ["substitute(tr(@\",'_-','  '),'\\<.','\\u&','g')", {v -> substitute(tr(v, '_-', '  '), '\<.', '\u&', 'g')}, 10],
      \ }
let s:DERIVE_ORDER = ['id', 'UPPER', 'lower', 'Capital', 'uncapital', 'Pascal', 'camel', 'snake', 'SNAKE', 'kebab', 'words', 'Title']

" Every register-derived text on offer: [reg, how, [value per example]]
func! s:sources(us, ys) abort
  let key = string([a:us, a:ys])
  if has_key(s:ucache, key)
    return s:ucache[key]
  endif
  let out = []
  let seen = {}
  for [reg, vals] in [['"', a:us], ['0', a:ys]]
    if index(vals, '') >= 0 | continue | endif
    for how in s:DERIVE_ORDER
      let v = map(copy(vals), 's:DERIVE[how][1](v:val)')
      let id = string(v)
      if has_key(seen, id) || (len(v) == 1 && len(v[0]) < 2 && !has_key(s:ex[0].words, v[0])) | continue | endif
      let seen[id] = 1
      call add(out, [reg, how, v])
    endfor
  endfor
  let s:ucache[key] = out
  return out
endfunc

" Find single recipes that type ss[e] in every example e.  A recipe is a list
" of parts: a string is typed as is, ['reg', r, how] is pulled from a register,
" ['num', step, base] counts lines.  Returns [[parts, cost], ...], best first.
func! s:unify(ss, us, ys, lnums, depth) abort
  let first = a:ss[0]
  let out = []
  if count(a:ss, first) == len(a:ss)
    call add(out, [first ==# '' ? [] : [first], 2 * strchars(first) + s:parrot(first)])
    if first ==# ''
      return out
    endif
  elseif index(a:ss, '') >= 0
    return []
  endif
  if a:depth < 4
    for [reg, how, vals] in s:sources(a:us, a:ys)
      let [pre, post] = [[], []]
      for e in range(len(a:ss))
        let p = stridx(a:ss[e], vals[e])
        if p < 0 | break | endif
        call add(pre, strpart(a:ss[e], 0, p))
        call add(post, strpart(a:ss[e], p + len(vals[e])))
      endfor
      if len(post) < len(a:ss) | continue | endif
      let P = s:unify(pre, a:us, a:ys, a:lnums, a:depth + 1)
      if empty(P) | continue | endif
      let Q = s:unify(post, a:us, a:ys, a:lnums, a:depth + 1)
      if empty(Q) | continue | endif
      let c = s:golf && how isnot# 'id' ? 6 + 2 * len(s:DERIVE[how][0]) : s:DERIVE[how][2]
      call add(out, [P[0][0] + [['reg', reg, how]] + Q[0][0], P[0][1] + c + Q[0][1]])
    endfor
    if !s:golf
      call extend(out, s:count_lines(a:ss, a:us, a:ys, a:lnums, a:depth))
    endif
  endif
  call sort(out, {x, y -> x[1] - y[1]})
  return out[:3]
endfunc

" Typing out a word that is right there in the line is a coincidence, or a sign
" that it should have been copied.  Bet on the latter.
func! s:parrot(text) abort
  if s:golf | return 0 | endif
  let c = 0
  for word in split(a:text, "[^A-Za-z0-9_\x80-\xff]\\+")
    if has_key(s:ex[0].words, word)
      let c += len(word) > 1 ? 8 : 4
    elseif len(word) > 2
      let n = s:norm(word)
      if stridx(s:ex[0].nb, n) >= 0
        let c += 6
      else
        for have in s:ex[0].longwords
          if stridx(n, have) >= 0 | let c += 6 | break | endif
        endfor
      endif
    endif
  endfor
  return c
endfunc

" 1. 2. 3. -- a number that keeps step with the line it is on.
func! s:count_lines(ss, us, ys, lnums, depth) abort
  let parts = map(copy(a:ss), 'matchlist(v:val, ''\v^(.{-})(0|[1-9]\d{0,8})(\D.*)?$'')')
  if index(map(copy(parts), 'empty(v:val)'), 1) >= 0
    return []
  endif
  let nums = map(copy(parts), 'str2nr(v:val[2])')
  let step = 1
  let extra = 12
  if len(nums) > 1
    let [dn, dl] = [nums[1] - nums[0], a:lnums[1] - a:lnums[0]]
    if dl == 0 || dn == 0 || dn % dl != 0 | return [] | endif
    let step = dn / dl
    " any two numbers are on a line
    let extra = abs(step) == 1 || len(nums) > 2 ? 8 : 20
  endif
  let base = nums[0] - step * a:lnums[0]
  for e in range(len(nums))
    if nums[e] != step * a:lnums[e] + base | return [] | endif
  endfor
  let P = s:unify(map(copy(parts), 'v:val[1]'), a:us, a:ys, a:lnums, a:depth + 2)
  let Q = s:unify(map(copy(parts), 'v:val[3]'), a:us, a:ys, a:lnums, a:depth + 2)
  if empty(P) || empty(Q)
    return []
  endif
  return [[P[0][0] + [['num', step, base]] + Q[0][0], P[0][1] + extra + Q[0][1]]]
endfunc

" The text a recipe produces.
func! s:render(parts, u, y, lnum) abort
  let out = ''
  for part in a:parts
    if type(part) == type('')
      let out .= part
    elseif part[0] ==# 'num'
      let n = part[1] * a:lnum + part[2]
      let out .= n
    else
      let out .= s:DERIVE[part[2]][1](part[1] ==# '0' ? a:y : a:u)
    endif
  endfor
  return out
endfunc

" The keys that make it happen.
func! s:typed(parts) abort
  let out = ''
  for part in a:parts
    if type(part) == type('')
      let t = substitute(part, '[\x01-\x09\x0b-\x14\x16-\x1f\x7f]', "\<C-v>&", 'g')
      let out .= substitute(tr(t, "\n", "\r"), s:DEDENT, "0\<C-d>", 'g')
    elseif part[0] ==# 'num'
      let e = part[1] == 1 ? "line('.')" : "line('.')*" . part[1]
      let out .= "\<C-r>=" . e . (part[2] ? printf('%+d', part[2]) : '') . "\<CR>"
    elseif part[2] ==# 'id'
      let out .= "\<C-r>" . part[1]
    else
      let e = s:DERIVE[part[2]][0]
      let out .= "\<C-r>=" . (part[1] ==# '0' ? substitute(e, '@"', '@0', '') : e) . "\<CR>"
    endif
  endfor
  return out
endfunc

" With 'autoindent' a new line starts at the indent of the old one, so that is
" not typed.  Returns the text as typed.
func! s:unindent(text, pre) abort
  if !s:ai || stridx(a:text, "\n") < 0
    return a:text
  endif
  let ind = s:indent_at(a:pre)
  if ind ==# ''
    return a:text =~# "\n\\s" ? s:relative(a:text, '') : a:text
  endif
  return s:relative(a:text, ind)
endfunc

" Every new line inherits the indent of the one before.  s:DEDENT stands for
" the keys that get rid of it.
let s:DEDENT = "\x15"

func! s:relative(text, indent) abort
  let lines = split(a:text, "\n", 1)
  let have = a:indent
  for i in range(1, len(lines) - 1)
    if lines[i] ==# '' && i < len(lines) - 1 | continue | endif
    let ind = matchstr(lines[i], '^\s*')
    if strpart(ind, 0, len(have)) ==# have
      let lines[i] = strpart(lines[i], len(have))
    else
      let lines[i] = s:DEDENT . lines[i]
    endif
    let have = ind
  endfor
  return join(lines, "\n")
endfunc

func! s:reindent(text, pre) abort
  if !s:ai || stridx(a:text, "\n") < 0
    return a:text
  endif
  let have = s:indent_at(a:pre)
  let lines = split(a:text, "\n", 1)
  for i in range(1, len(lines) - 1)
    if lines[i] ==# '' && i < len(lines) - 1 | continue | endif
    let lines[i] = lines[i][0] ==# s:DEDENT ? lines[i][1:] : have . lines[i]
    let have = matchstr(lines[i], '^\s*')
  endfor
  return join(lines, "\n")
endfunc

func! s:indent_at(pre) abort
  return matchstr(a:pre, '\%(^\|\n\)\zs\s*\ze[^\n]*$')
endfunc

" The search {{{1

" A line in flight: [text, cursor, unnamed, "0].  An empty list is a line the
" program has already beeped on.

func! s:apply(op, line, reg, text) abort
  let [T, c, u, y] = a:line
  let [s, e] = a:reg
  let del = strpart(T, s, e - s)
  let pre = strpart(T, 0, s)
  let post = strpart(T, e)
  if a:op ==# 'd'
    let T2 = pre . post
    " past the end of its line: step back
    let c2 = s
    if s > 0 && (s >= len(T2) || T2[s] ==# "\n") && T2[s-1] !=# "\n"
      let c2 = s:before(T2, s)
    endif
    return [T2, c2, del, y]
  elseif a:op ==# 'c'
    let T2 = pre . a:text . post
    let c2 = s + len(a:text)
    if c2 > 0 && T2[c2-1] !=# "\n"
      let c2 = s:before(T2, c2)
    endif
    return [T2, c2, del ==# '' ? u : del, y]
  elseif a:op ==# 'y'
    return [T, s, del, del]
  elseif a:op ==# 'U'
    return [pre . toupper(del) . post, s, u, y]
  elseif a:op ==# 'u'
    return [pre . tolower(del) . post, s, u, y]
  else
    let T2 = pre . s:toggle(del) . post
    return [T2, s, u, y]
  endif
endfunc

func! s:toggle(text) abort
  return join(map(split(a:text, '\zs'), 'v:val ==# toupper(v:val) ? tolower(v:val) : toupper(v:val)'), '')
endfunc

" ~ moves, g~ does not.
func! s:tilde(line, name) abort
  if a:name !~# '^\d\=l$' | return a:line | endif
  let [T, c, u, y] = a:line
  let n = a:name ==# 'l' ? 1 : a:name[0]
  let c2 = c
  for _ in range(n)
    let c2 += s:charlen(T, c2)
  endfor
  return [T, c2 >= len(T) ? s:before(T, len(T)) : c2, u, y]
endfunc

" The texts that, typed over [s, e) of {T}, bring example {ex} to a legal text.
func! s:texts(ex, T, s, e) abort
  if strpart(a:T, 0, a:s) !=# strpart(a:ex.A, 0, a:s)
    return []
  endif
  let out = []
  let del = strpart(a:T, a:s, a:e - a:s)
  for i in s:resume(a:ex, strpart(a:T, a:e))
    if i > a:s
      let t = strpart(a:ex.A, a:s, i - a:s)
      if t !=# del
        call add(out, s:unindent(t, strpart(a:T, 0, a:s)))
      endif
    endif
  endfor
  return out
endfunc

" Is op over [s, e) a step in the right direction for example {ex}?
func! s:helps(ex, T, op, s, e) abort
  if a:e <= a:s | return 0 | endif
  let del = strpart(a:T, a:s, a:e - a:s)
  if a:op ==# 'y'
    let n = s:norm(del)
    return (len(n) > 1 || (n !=# '' && s:nex > 1)) && stridx(a:ex.needn, n) >= 0
  endif
  let new = a:op ==# 'd' ? '' : a:op ==# 'U' ? toupper(del) : a:op ==# 'u' ? tolower(del) : s:toggle(del)
  return new !=# del && has_key(a:ex.legal, strpart(a:T, 0, a:s) . new . strpart(a:T, a:e))
endfunc

" Everything worth trying in the first example from [T, c], cheapest first:
" [[lower bound on the cost from here to the goal, kind, ...], ...]
"   ['m', motion]   [op, region name]   ['r', char]   ['p']  ['P']
"   ['n', number of times to increment]
func! s:successors(T, c) abort
  let key = a:c . ':' . a:T
  if has_key(s:ecache, key)
    return s:ecache[key]
  endif
  let ex = s:ex[0]
  let legal = ex.legal
  let h = legal[a:T]
  let out = [[s:BASE + 2, 'p'], [s:BASE + 2, 'P']]
  let same = s:lcp(a:T, ex.A)

  " Many names cover the same ground; judge the ground once.
  let judged = {}
  for [name, reg] in items(s:local('r', a:T, a:c))
    let id = reg[0] . ',' . reg[1]
    if !has_key(judged, id)
      let judged[id] = s:judge(ex, a:T, reg[0], reg[1], same)
    endif
    let good = judged[id]
    if empty(good) | continue | endif
    let letter = name[0]
    if letter ==# 'c' || letter ==# '=' || name ==? 'w'
      if letter !=# '=' && letter !=# 'c'
        " cw is not c + w
        for [op, togo] in good
          if op !=# 'c' && (op !=# 'y' || ex.copies)
            call add(out, [s:BASE + s:cost(s:keys_of(op, name), name) + togo, op, name])
          endif
        endfor
      elseif good[-1][0] ==# 'c'
        let nm = letter ==# 'c' ? name[1] : name
        call add(out, [s:BASE + s:cost(s:keys_of('c', nm), nm) + 2 + good[-1][1], 'c', nm])
      endif
    else
      for [op, togo] in good
        if op ==# 'y'
          if name =~# '^\dl$' | continue | endif
          let togo = h
        endif
        call add(out, [s:BASE + s:cost(s:keys_of(op, name), name) + togo + (op ==# 'c' ? 2 : 0), op, name])
      endfor
    endif
  endfor

  let ch = matchstr(ex.A, '.', a:c)
  if ch !=# '' && ch !=# "\n" && a:c <= same && a:c < len(a:T) && a:T[a:c] !=# "\n"
    let t = strpart(a:T, 0, a:c) . ch . strpart(a:T, a:c + s:charlen(a:T, a:c))
    if t !=# a:T && has_key(legal, t)
      call add(out, [s:BASE + 4 + legal[t], 'r', ch])
    endif
  endif

  let num = matchstrpos(a:T, '-\=\d\+', match(strpart(a:T, 0, a:c), '-\=\d*$'))
  if num[1] >= 0 && num[2] > a:c && num[1] <= same
    let goal = matchstr(ex.A, '^-\=\d\+', num[1])
    if goal !=# '' && len(goal) < 9 && len(num[0]) < 9 && goal !=# num[0]
      let delta = goal - num[0]
      if delta != 0
        call add(out, [s:BASE + 2 * len(abs(delta) > 1 ? abs(delta) . 'x' : 'x') + (s:golf ? 0 : s:nex > 1 ? 1 : 5), 'n', delta])
      endif
    endif
  endif

  let limit = s:reach(ex, a:T)
  let ways = {}
  for [k, p] in items(s:local('m', a:T, a:c))
    if p <= limit || k ==# '$'
      let way = [s:BASE + s:cost(k, k) + h, 'm', k]
      if has_key(ways, p) | call add(ways[p], way) | else | let ways[p] = [way] | endif
    endif
  endfor
  for list in values(ways)
    let out += len(list) > 4 ? sort(list)[:3] : list
  endfor
  " All first items have four digits, so that the built-in order will do, and
  " that is a lot faster than asking a function.
  call sort(out)
  let s:ecache[key] = out
  return out
endfunc
let s:BASE = 1000

" What is it good for, to do something to [s, e) of T?  Returns [[op, cost to
" go afterwards], ...], with c last.
func! s:judge(ex, T, s, e, same) abort
  let good = []
  let del = strpart(a:T, a:s, a:e - a:s)
  if a:ex.copies && a:e > a:s
    let n = s:norm(del)
    if (len(n) > 1 || (n !=# '' && s:nex > 1)) && stridx(a:ex.needn, n) >= 0
      call add(good, ['y', 0])
    endif
  endif
  if a:s > a:same | return good | endif
  let pre = strpart(a:T, 0, a:s)
  let post = strpart(a:T, a:e)
  if a:e > a:s
    if has_key(a:ex.legal, pre . post)
      call add(good, ['d', a:ex.legal[pre . post]])
    endif
    if a:ex.cased && a:e > a:same && del =~# '\a'
      for [op, t] in [['U', toupper(del)], ['u', tolower(del)], ['~', s:toggle(del)]]
        if t !=# del && has_key(a:ex.legal, pre . t . post)
          call add(good, [op, a:ex.legal[pre . t . post]])
        endif
      endfor
    endif
  endif
  let low = s:FAR
  for t in s:texts(a:ex, a:T, a:s, a:e)
    let to = 2 * s:typing(t, a:ex.nb) + get(a:ex.legal, pre . s:reindent(t, pre) . post, s:FAR)
    if to < low | let low = to | endif
  endfor
  if low < s:FAR
    call add(good, ['c', low])
  endif
  return good
endfunc

" Queue {id} at its {at}th successor.
func! s:enqueue(f, id, at) abort
  if a:f > 1200 | return | endif
  while a:f >= len(s:buckets)
    call add(s:buckets, [])
  endwhile
  call add(s:buckets[a:f], [a:id, a:at])
  if a:f < s:cur | let s:cur = a:f | endif
endfunc

func! s:push(state, g, parent, step, moves) abort
  let key = string(a:state)
  if get(s:best, key, s:FAR) <= a:g
    return
  endif
  let h = 0
  for e in range(s:nex)
    let t = get(s:ex[e].legal, a:state[e][0], s:FAR)
    if t > h | let h = t | endif
  endfor
  if h >= s:FAR
    return
  endif
  let s:best[key] = a:g
  let [edit, find] = a:parent < 0 ? ['', ''] : s:nodes[a:parent][5]
  if !empty(a:step)
    if a:step[0] ==# 'm'
      if a:step[2] =~# '^\d\=[fFtT]' | let find = substitute(a:step[2], '^\d', '', '') | endif
    elseif a:step[0] !=# 'y' && a:step[1] !=# '.'
      let edit = a:step[1]
    endif
  endif
  call add(s:nodes, [a:state, a:g, a:parent, a:step, a:moves, [edit, find], key])
  call s:enqueue(a:g + h, len(s:nodes) - 1, -1)
endfunc

" Try successor {what} of node {id} on every line.
func! s:follow(id, what) abort
  let [state, g, parent, laststep, moves, recent, _] = s:nodes[a:id]
  let kind = a:what[1]
  if kind ==# 'm'
    if moves < 3
      call s:move(a:id, state, g, a:what[2], moves, recent[1])
    endif
  elseif kind ==# 'p' || kind ==# 'P'
    call s:put(a:id, state, g, kind)
  elseif kind ==# 'r'
    call s:replace(a:id, state, g, a:what[2], recent[0])
  elseif kind ==# 'n'
    call s:increment(a:id, state, g, a:what[2])
  elseif kind !=# 'y' || empty(laststep) || laststep[0] !=# 'y'
    call s:operate(a:id, state, g, kind, a:what[2], recent[0], !empty(laststep) && laststep[0] ==# 'd')
  endif
endfunc

func! s:move(id, state, g, k, moves, lastfind) abort
  let next = []
  let cost = s:cost(a:k, a:k)
  for i in range(len(a:state))
    let line = a:state[i]
    if empty(line) | call add(next, line) | continue | endif
    let p = s:motion(line[0], line[1], a:k)
    if p >= 0
      call add(next, [line[0], p, line[2], line[3]])
    elseif i < s:nex
      return
    else
      call add(next, [])
      let cost += s:beep[i]
    endif
  endfor
  let again = a:k ==# a:lastfind && a:moves == 0
  call s:push(next, a:g + (again ? 2 : cost), a:id, ['m', again ? ';' : a:k, a:k], a:moves + 1)
endfunc

func! s:operate(id, state, g, op, name, lastedit, deleted) abort
  let regs = []
  let choices = []
  for e in range(s:nex)
    let [T, c, u, y] = a:state[e]
    let reg = s:region(T, c, a:op, a:name)
    if empty(reg) | return | endif
    call add(regs, reg)
    if a:op ==# 'c'
      let texts = s:texts(s:ex[e], T, reg[0], reg[1])
      if empty(texts) | return | endif
      call add(choices, texts)
    elseif !s:helps(s:ex[e], T, a:op, reg[0], reg[1])
      return
    endif
  endfor
  let keys = s:keys_of(a:op, a:name)
  let base = s:cost(keys, a:name)
  if a:op !=# 'c'
    call s:finish(a:id, a:state, a:g, a:op, a:name, keys, base, regs, [], a:lastedit)
    return
  endif
  " the registers as they will be once the region is gone
  let [us, ys] = [[], []]
  for e in range(s:nex)
    let [T, c, u, y] = a:state[e]
    let del = strpart(T, regs[e][0], regs[e][1] - regs[e][0])
    call add(us, del ==# '' ? u : del)
    call add(ys, y)
  endfor
  for ss in s:combine(choices)
    " deleting a character only to type it again?
    let waste = s:golf ? 0 : 6
    let split = s:golf ? 0 : s:splits_word(a:state[0][0], regs[0], ss[0])
    for e in range(s:nex)
      let del = strpart(a:state[e][0], regs[e][0], regs[e][1] - regs[e][0])
      if del ==# '' && a:deleted | let del = a:state[e][2] | endif
      if del ==# '' || (del[0] !=# ss[e][0] && del[-1:] !=# ss[e][-1:])
        let waste = 0
        break
      endif
    endfor
    let waste += split
    let key = string([ss, us, ys])
    if !has_key(s:uncache, key)
      let s:uncache[key] = s:unify(ss, us, ys, s:lnums, 0)
    endif
    for [parts, cost] in s:uncache[key]
      call s:finish(a:id, a:state, a:g, a:op, a:name, keys . s:typed(parts) . "\<Esc>", base + cost + 2 + waste, regs, parts, a:lastedit)
    endfor
  endfor
endfunc

func! s:finish(id, state, g, op, name, keys, cost, regs, parts, lastedit) abort
  let next = []
  let cost = a:cost
  for i in range(len(a:state))
    let line = a:state[i]
    if empty(line)
      call add(next, [])
      continue
    endif
    let reg = i < s:nex ? a:regs[i] : s:region(line[0], line[1], a:op, a:name)
    if empty(reg)
      call add(next, [])
      let cost += s:beep[i]
      continue
    endif
    let text = ''
    if a:op ==# 'c'
      let del = strpart(line[0], reg[0], reg[1] - reg[0])
      let text = s:render(a:parts, del ==# '' ? line[2] : del, line[3], s:lnums[i])
      let text = s:reindent(text, strpart(line[0], 0, reg[0]))
    endif
    let after = s:apply(a:op, line, reg, text)
    call add(next, a:op ==# '~' ? s:tilde(after, a:name) : after)
  endfor
  if a:keys ==# a:lastedit && a:op !=# 'y' && empty(filter(copy(a:parts), 'type(v:val) != type("")'))
    call s:push(next, a:g + 2, a:id, [a:op, '.', a:name, a:parts], 0)
  else
    call s:push(next, a:g + cost, a:id, [a:op, a:keys, a:name, a:parts], 0)
  endif
endfunc

" No point in wandering past the next change, unless there is something there
" to copy.
func! s:reach(ex, T) abort
  if a:ex.copies
    return s:FAR
  endif
  let best = 0
  for hunks in a:ex.readings
    for [i1, i2, j1, j2] in hunks
      let at = len(a:T) - (len(a:ex.B) - j2)
      if at > i2 || strpart(a:T, 0, i2) !=# strpart(a:ex.A, 0, i2)
        if at > best | let best = at | endif
        break
      endif
    endfor
  endfor
  return best
endfunc

" People type in between words more often than into them.
func! s:splits_word(T, reg, text) abort
  let c = 0
  if a:text[0] =~# '\w' && a:reg[0] > 0 && a:T[a:reg[0] - 1] =~# '\w' | let c += 3 | endif
  if a:text[-1:] =~# '\w' && a:T[a:reg[1]] =~# '\w' | let c += 3 | endif
  return c
endfunc

" One text per example, all ways.
func! s:combine(choices) abort
  let out = [[]]
  for list in a:choices
    let next = []
    for have in out
      for t in list
        call add(next, have + [t])
      endfor
    endfor
    let out = next[:23]
  endfor
  return out
endfunc

func! s:replace(id, state, g, ch, lastedit) abort
  let next = []
  for line in a:state
    if empty(line) || line[0] ==# '' | call add(next, []) | continue | endif
    let [T, c, u, y] = line
    call add(next, [strpart(T, 0, c) . a:ch . strpart(T, c + s:charlen(T, c)), c, u, y])
  endfor
  let keys = 'r' . a:ch
  let dot = keys ==# a:lastedit
  " a letter replaced by itself in capitals is better called ~
  let odd = !s:golf && matchstr(a:state[0][0], '.', a:state[0][1]) ==? a:ch ? 4 : 0
  let odd += s:parrot(a:ch)
  call s:try(next, a:g + (dot ? 2 : 4) + odd, a:id, ['r', dot ? '.' : keys, a:ch])
endfunc

func! s:put(id, state, g, k) abort
  let next = []
  for line in a:state
    if empty(line) || line[2] ==# '' | call add(next, []) | continue | endif
    let [T, c, u, y] = line
    let at = a:k ==# 'p' && T !=# '' ? c + s:charlen(T, c) : c
    let T2 = strpart(T, 0, at) . u . strpart(T, at)
    call add(next, [T2, s:before(T2, at + len(u)), u, y])
  endfor
  call s:try(next, a:g + 2, a:id, [a:k, a:k, ''])
endfunc

func! s:increment(id, state, g, delta) abort
  let keys = (abs(a:delta) > 1 ? abs(a:delta) : '') . (a:delta > 0 ? "\<C-a>" : "\<C-x>")
  let next = []
  for line in a:state
    if empty(line) || stridx(line[0], "\n") >= 0 | call add(next, []) | continue | endif
    let [ok, T2] = s:run(keys, line[0], line[1], 0)
    call add(next, !ok || T2 ==# line[0] ? [] : [T2, s:bump_col(keys, line), line[2], line[3]])
  endfor
  let cost = 2 * len(keys) + (s:golf ? 0 : s:nex > 1 ? 1 : 5)
  call s:try(next, a:g + cost, a:id, ['n', keys, a:delta])
endfunc

" Where CTRL-A leaves the cursor.  s:run() has moved it since.
func! s:bump_col(keys, line) abort
  call s:load(a:line[0])
  let s:loaded = "\x01"
  call cursor(2, a:line[1] + 1)
  exe 'normal! ' . a:keys
  if s:tracing | let s:unseen += 1 | endif
  return col('.') - 1
endfunc

" Push, unless an example is among the casualties.
func! s:try(next, g, id, step) abort
  for e in range(s:nex)
    if empty(a:next[e]) | return | endif
  endfor
  call s:push(a:next, a:g, a:id, a:step, 0)
endfunc

func! s:steps(id) abort
  let out = []
  let id = a:id
  while id >= 0
    if !empty(s:nodes[id][3])
      call insert(out, s:nodes[id][3])
    endif
    let id = s:nodes[id][2]
  endwhile
  return out
endfunc

" Search from {ex} (a list of studied examples) with {peek}, untouched lines
" [text, lnum], along for the ride.  Returns [[steps, cost], ...].
"
" A queue entry is a node and how far down its list of successors we are, so
" that a successor costs nothing until it is the most promising thing around.
func! s:search(ex, peek, deadline, want) abort
  let s:ex = a:ex
  let s:nex = len(a:ex)
  for e in s:ex
    let e.copies = s:copies(e)
  endfor
  let s:lnums = map(copy(a:ex), 'v:val.lnum') + map(copy(a:peek), 'v:val[1]')
  let s:ecache = {}
  let s:uncache = {}
  let s:nodes = []
  let s:best = {}
  let s:buckets = []
  let s:cur = s:FAR
  " what it costs to beep on each of them; little, on a line of another kind
  let marks = s:punctuation(a:ex)
  let s:beep = map(copy(a:ex), '0')
        \ + map(copy(a:peek), 'empty(filter(copy(marks), "stridx(a:peek[" . v:key . "][0], v:val) < 0")) ? 8 : 1')
  let start = map(copy(a:ex), '[v:val.B, v:val.col, "", ""]') + map(copy(a:peek), '[v:val[0], get(v:val, 2, 0), "", ""]')
  call s:push(start, 0, -1, [], 0)
  if s:tracing
    let [s:trail, s:goals] = [[], []]
  endif
  let found = []
  let limit = s:FAR
  let deadline = a:deadline
  let popped = 0
  while s:cur < len(s:buckets) && s:cur <= limit
    if empty(s:buckets[s:cur])
      let s:cur += 1
      continue
    endif
    let [id, at] = remove(s:buckets[s:cur], -1)
    let node = s:nodes[id]
    if s:best[node[6]] < node[1]
      continue
    endif
    if at < 0
      let done = 1
      for e in range(s:nex)
        if node[0][e][0] !=# s:ex[e].A | let done = 0 | break | endif
      endfor
      if done
        call add(found, [s:steps(id), node[1]])
        if s:tracing | call add(s:goals, [id, len(s:trail)]) | endif
        if limit == s:FAR
          let limit = node[1] + a:want.slack
          " the first answer is seldom the best; look around, but not for long
          let deadline = min([float2nr(1000 * a:deadline), float2nr(1000 * (2 * reltimefloat(reltime(s:t0)) + 0.25))]) / 1000.0
        endif
        if len(found) >= a:want.count | break | endif
        continue
      endif
    endif
    let popped += 1
    if popped % 8 == 0
      let t = reltimefloat(reltime(s:t0))
      if t > deadline | break | endif
    endif
    let list = s:successors(node[0][0][0], node[0][0][1])
    if at >= 0
      call s:follow(id, list[at])
      if s:tracing | call add(s:trail, [id, list[at], len(s:nodes), s:execs + s:unseen]) | endif
    endif
    if at + 1 < len(list)
      call s:enqueue(max([node[1] + list[at + 1][0] - s:BASE, s:cur]), id, at + 1)
    endif
  endwhile
  let s:expanded += popped
  if s:tracing
    let s:took = reltimefloat(reltime(s:t0))
    let s:stopped = len(found) >= a:want.count ? 'count' : s:cur >= len(s:buckets) ? 'done' : s:cur > limit ? 'cost' : 'time'
  endif
  return found
endfunc

func! s:copies(ex) abort
  let nb = s:norm(a:ex.B)
  for word in split(a:ex.need, "[^A-Za-z0-9_\x80-\xff]\\+")
    if len(word) > 1 && stridx(nb, s:norm(word)) >= 0
      return 1
    endif
  endfor
  return 0
endfunc

" :substitute {{{1

" Things people do to a whole line with one :s.
let s:IDIOMS = [
      \ ['s/_\(\w\)/\u\1/g',        'snake_case to camelCase'],
      \ ['s/\C\l\zs\u/_\l&/g',      'camelCase to snake_case'],
      \ ['s/-\(\w\)/\u\1/g',        'kebab-case to camelCase'],
      \ ['s/\C\l\zs\u/-\l&/g',      'camelCase to kebab-case'],
      \ ['s/\<./\u&/g',             'Capitalize Every Word'],
      \ ['s/\s\+$//',               'strip trailing blanks'],
      \ ['s/\s\+/ /g',              'squeeze blanks'],
      \ ['s/\S\zs\s\+/ /g',         'squeeze blanks, keep the indent'],
      \ ['s/\s//g',                 'remove all blanks'],
      \ ['s/,\S\@=/, /g',           'a space after every comma'],
      \ ['s/\(\S\+\)\s*=\s*\(.*\)/\2 = \1/', 'swap the sides of ='],
      \ ['s/\(.*\),\s*\(.*\)/\2, \1/', 'swap around the comma'],
      \ ['s/(\(.\{-}\),\s*\(.\{-}\))/(\2, \1)/', 'swap two arguments'],
      \ ['s/\(\S\+\),\s*\(\S\+\)/\2 \1/', 'Last, First to First Last'],
      \ ['s/\(\S\+\)\s\+\(\S\+\)/\2 \1/', 'swap the first two WORDs'],
      \ ['s/\(\S\+\)\s\+\(\S\+\)/\2, \1/', 'First Last to Last, First'],
      \ ]

func! s:substitutions(ex) abort
  let out = []
  let seen = {}
  for hunks in a:ex[0].readings
    for [i1, i2, j1, j2] in hunks
      if j2 == j1 | continue | endif
      let from = strpart(a:ex[0].B, j1, j2 - j1)
      let to = strpart(a:ex[0].A, i1, i2 - i1)
      " on a command line a control character is a key: <CR> would run it
      if from . to =~# '[^[:print:]\t]' || has_key(seen, from . "\x01" . to) | continue | endif
      let seen[from . "\x01" . to] = 1
      let F = escape(from, '/\.*$^~[]')
      let T = escape(to, '/\&~')
      let cost = 10 + 2 * strchars(from . to) + s:parrot(to)
      " replacing all of several says more than replacing the only one
      let n = count(a:ex[0].B, from)
      call add(out, ['s/' . F . '/' . T . '/g', printf('replace every "%s" with "%s"', from, to), cost - (n > 1 ? 4 : 0)])
      call add(out, ['s/' . F . '/' . T . '/', printf('replace the first "%s" with "%s"', from, to), cost])
    endfor
  endfor
  return out
endfunc

" The keys for a :s.  With 'gdefault' the g flag means the opposite.
func! s:typed_sub(cmd) abort
  let cmd = !&gdefault ? a:cmd : a:cmd =~# '/g$' ? a:cmd[:-2] : a:cmd . 'g'
  return ':' . cmd . "\<CR>"
endfunc

func! s:all_substitutions(ex) abort
  let out = []
  for [cmd, what, cost] in s:substitutions(a:ex) + map(copy(s:IDIOMS), 'v:val + [14]')
    let keys = s:typed_sub(cmd)
    if s:holds(keys, a:ex)
      call add(out, [[['s', keys, what]], s:golf ? 2 * strchars(keys) : cost])
    endif
  endfor
  return out
endfunc

" Solve {{{1

func! s:keys(steps) abort
  return join(map(copy(a:steps), 'v:val[1]'), '')
endfunc

" Does {keys} really do it?  Not in the model: in Vim.
func! s:holds(keys, ex) abort
  for e in a:ex
    let [ok, text] = s:run(a:keys, e.B, e.col, e.lnum)
    if !ok || text !=# e.A
      return 0
    endif
  endfor
  return 1
endfunc

" Untouched lines to take along: as unlike each other as we can find.
func! s:peek(targets, n) abort
  let [out, rest, seen] = [[], [], {}]
  for t in a:targets[:499]
    let shape = substitute(substitute(t[0], '\w\+', 'w', 'g'), '\s\+', ' ', 'g')
    if !has_key(seen, shape)
      let seen[shape] = 1
      call add(out, t)
      if len(out) >= a:n | return out | endif
    else
      call add(rest, t)
    endif
  endfor
  return (out + rest)[: a:n - 1]
endfunc

" {examples}  [[before, after, col, lnum], ...]
" {targets}   [[text, lnum], ...], or with the column to start from as well
" {hints}     examples it would be nice, but not necessary, to explain
" Returns {'choices': [...], ...}; every choice is a distinct outcome.
func! etc#engine#solve(examples, targets, hints, opts) abort
  if stridx(a:examples[0][0], "\n") >= 0
    return s:solve_joined(a:examples, a:targets, a:hints, a:opts)
  endif
  call s:reset(a:opts)
  let s:t0 = reltime()
  let s:expanded = 0
  let ex = []
  for [B, A, col, lnum] in a:examples
    call add(ex, s:study(B, A, col, lnum))
  endfor
  let targets = filter(copy(a:targets), 'v:val[0] =~# "\\S"')

  " A handful of examples pins the program down; the rest are for checking.
  let core = ex[:2]
  let s:ex = core
  let subs = s:all_substitutions(ex)
  let want = s:golf ? {'count': 12, 'slack': 6} : {'count': 60, 'slack': 12}
  let peek = s:golf ? [] : s:peek(targets, 3)
  let found = subs + s:search(core, peek, s:budget, want)

  let cands = []
  let seen = {}
  for [steps, cost] in found
    let steps = s:polish(steps, ex)
    let keys = s:keys(steps)
    if !has_key(seen, keys) && s:holds(keys, ex)
      let seen[keys] = 1
      call add(cands, {'keys': keys, 'steps': steps, 'cost': cost})
    endif
  endfor
  let no = etc#engine#declined(get(a:opts, 'declined', {}), a:examples)
  call filter(cands, 'index(no, v:val.keys) < 0')
  let stats = {'expanded': s:expanded, 'found': len(found), 'valid': len(cands), 'declined': len(no)}
  if s:golf
    call map(cands, 'extend(v:val, {"cost": 2 * strchars(v:val.keys)})')
    call sort(cands, {x, y -> x.cost - y.cost})
    let stats.execs = s:execs
    let stats.ms = float2nr(reltimefloat(reltime(s:t0)) * 1000)
    return {'choices': cands[:4], 'stats': stats}
  endif
  let choices = s:rank(cands, ex, targets, a:hints)
  let stats.execs = s:execs
  let stats.ms = float2nr(reltimefloat(reltime(s:t0)) * 1000)
  if s:tracing
    call s:write_trace(core, peek, cands, choices, stats)
  endif
  return {'choices': choices, 'stats': stats}
endfunc

" Hand the notes over, now that there is no hurry.
func! s:write_trace(ex, peek, cands, choices, stats) abort
  exe 'source ' . fnameescape(s:here . '/trace.vim')
  call etc#trace#write($ETC_TRACE, {'ex': a:ex, 'peek': a:peek, 'nodes': s:nodes, 'trail': s:trail, 'goals': s:goals,
        \ 'ms': float2nr(s:took * 1000), 'stopped': s:stopped, 'stats': a:stats,
        \ 'programs': map(copy(a:cands), 'v:val.keys'), 'ideas': s:ideas, 'sample': s:sample,
        \ 'returned': map(copy(a:choices), 'v:val.keys')},
        \ {'run': function('s:run'), 'keys_of': function('s:keys_of')})
endfunc

" Several lines became one.  Join them first, and go on from there.
func! s:solve_joined(examples, targets, hints, opts) abort
  call s:reset(a:opts)
  let n = count(a:examples[0][0], "\n")
  let hints = filter(copy(a:hints), 'count(v:val[0], "\n") == n')
  let no = etc#engine#declined(get(a:opts, 'declined', {}), a:examples)
  let [choices, stats, pure] = [[], {'declined': 0, 'ms': 0}, 0]
  for [steps, cost] in s:joins(a:examples)
    let keys = s:keys(steps)
    let ex = s:join(keys, a:examples)
    if len(ex) < len(a:examples) | continue | endif
    let [others, more] = [s:join(keys, map(copy(a:targets), '[v:val[0], "", 0, v:val[1]]')), s:join(keys, hints)]
    let done = empty(filter(copy(ex), 'v:val[0] !=# v:val[1]'))
    if done
      let r = {'choices': [{'keys': '', 'steps': [], 'score': 0, 'twins': [''], 'changes': [], 'skipped': []}], 'stats': {'declined': 0, 'ms': 0}}
    elseif pure
      continue
    else
      let r = etc#engine#solve(ex, map(copy(others), '[v:val[0], v:val[3], v:val[2]]'), more, extend({'declined': {}}, a:opts, 'keep'))
    endif
    let pure = pure || done
    let stats.ms += r.stats.ms
    for c in r.choices
      let twins = map(get(c, 'twins', [c.keys]), 'keys . v:val')
      let c.keys = keys . c.keys
      if index(no, c.keys) >= 0
        let stats.declined += 1
        continue
      elseif !s:holds(c.keys, map(copy(a:examples), '{"B": v:val[0], "A": v:val[1], "col": 0, "lnum": v:val[3]}'))
        continue
      endif
      let c = extend({'steps': steps + c.steps, 'cost': s:golf ? 2 * strchars(c.keys) - done : cost, 'span': s:indents(a:examples), 'twins': twins}, c, 'keep')
      if !s:golf
        let c.score += cost
        let new = {}
        for [lnum, lines] in c.changes | let new[lnum] = lines | endfor
        let c.changes = s:spread(map(filter(copy(others), 'index(c.skipped, v:val[3]) < 0'), '[v:val[3], get(new, v:val[3], [v:val[0]])]'), n + 1)
      endif
      call add(choices, c)
    endfor
  endfor
  call sort(choices, s:golf ? {x, y -> x.cost - y.cost} : {x, y -> x.score - y.score})
  let seen = []
  if !s:golf
    call filter(choices, 'index(seen, v:val.changes) < 0 && len(add(seen, v:val.changes))')
  endif
  return {'choices': choices[: s:golf ? 3 : 6], 'stats': stats}
endfunc

" The {pairs} that {keys} makes one line of, as examples that start from there.
func! s:join(keys, pairs) abort
  let out = []
  for [B, A, _, lnum] in a:pairs
    let [ok, text] = s:run(a:keys, B, 0, lnum)
    if ok && stridx(text, "\n") < 0
      call add(out, [text, A, col('.') - 1, lnum])
    endif
  endfor
  return out
endfunc

" Ways to join the lines of the examples: [[steps, cost], ...].
func! s:joins(examples) abort
  let lines = split(a:examples[0][0], "\n", 1)
  let n = len(lines)
  let gaps = s:gaps(lines, a:examples[0][1])
  let times = n > 2 ? n : ''
  let out = [[[['J', times . 'J', n]], n > 2 ? 4 : 2]]
  " did the indent stay?  Then it was gJ.  Without one it may have been.
  let indent = matchstr(lines[1], '^\s*')
  if !empty(gaps) && (indent ==# '' ? gaps[0] !~# '\s$' : gaps[0][-len(indent) :] ==# indent)
    call add(out, [[['J', times . 'gJ', n]], n > 2 ? 6 : 4])
  endif
  " the same thing between all of them?
  if n > 2 && len(filter(copy(gaps), 'v:val !=# gaps[0]')) == 0 && get(gaps, 0, ' ') !=# ' '
    let gap = gaps[0]
    let J = ['J', 'J', 2]
    if gap =~# '\S \+$'
      let gap = substitute(gap, ' \+$', '', '')
      let step = [['c', 'A' . gap . "\<Esc>", '=A', [gap]], J]
    else
      let step = [J, gap ==# '' ? ['d', 'x', 'l'] : ['c', 's' . gap . "\<Esc>", 'l', [gap]]]
    endif
    let steps = []
    for _ in range(n - 1) | let steps += step | endfor
    call add(out, [steps, 6 + 2 * strchars(gap)])
  endif
  return out
endfunc

" What came between {lines} in {text}.  [] if they are not there.
func! s:gaps(lines, text) abort
  let [out, at] = [[], 0]
  for i in range(len(a:lines))
    let line = substitute(a:lines[i], '^\s\+\|\s\+$', '', 'g')
    let next = stridx(a:text, line, at)
    if line ==# '' || next < 0 | return [] | endif
    if i | call add(out, strpart(a:text, at, next - at)) | endif
    let at = next + len(line)
  endfor
  return out
endfunc

" How the lines of an example are indented against its first one: deeper (1),
" less deep (-1) or the same (0); or 9 when the examples do not agree.
func! s:indents(examples) abort
  let out = s:indented(split(a:examples[0][0], "\n", 1))
  for e in a:examples[1:]
    let other = s:indented(split(e[0], "\n", 1))
    call map(out, 'v:val == get(other, v:key, 9) ? v:val : 9')
  endfor
  return out
endfunc

func! s:indented(lines) abort
  let width = map(copy(a:lines), 'strdisplaywidth(matchstr(v:val, "^\\s*"))')
  return map(copy(width), '(v:val > width[0]) - (v:val < width[0])')
endfunc

" Changes to groups of {n} lines, line by line: what the first one becomes,
" and nothing for the others.
func! s:spread(changes, n) abort
  let out = []
  for [lnum, lines] in a:changes
    let out += [[lnum, lines]] + map(range(1, a:n - 1), '[lnum + v:val, []]')
  endfor
  return out
endfunc

" The programs in {all}, by example, that were turned down for any of these.
func! etc#engine#declined(all, examples) abort
  let out = []
  for [B, A; _] in a:examples
    let out += get(a:all, string([B, A]), [])
  endfor
  return out
endfunc

" Little things the search does not know: A<CR> is o.
func! s:polish(steps, ex) abort
  let steps = deepcopy(a:steps)
  for step in steps
    if step[0] ==# 'c' && step[1] =~# "^A\r"
      let old = step[1]
      let step[1] = 'o' . step[1][2:]
      if !s:holds(s:keys(steps), a:ex)
        let step[1] = old
      endif
    endif
  endfor
  return steps
endfunc

" What an edit looks like from the outside: what is left and right of it, what
" the old and the new text begin and end with, whether the indent changed and
" whether words came or went.  Words are all alike, blanks are all alike,
" punctuation is itself.
func! s:signature(B, A) abort
  let p = s:lcp(a:B, a:A)
  let [b, a] = [strpart(a:B, p), strpart(a:A, p)]
  let [lo, hi] = [0, min([len(b), len(a)])]
  while lo < hi
    let mid = (lo + hi + 1) / 2
    if strpart(b, len(b) - mid) ==# strpart(a, len(a) - mid)
      let lo = mid
    else
      let hi = mid - 1
    endif
  endwhile
  let pre = strpart(a:B, 0, p)
  let del = strpart(b, 0, len(b) - lo)
  let ins = strpart(a, 0, len(a) - lo)
  let post = strpart(b, len(b) - lo)
  " a pure insertion or deletion inside a word may be one between words, seen
  " a little to the right
  if (del ==# '') != (ins ==# '')
    let [x, l, r] = [del . ins, pre, post]
    while l =~# '\w$' && x =~# '^\w' && l[-1:] ==# x[-1:]
      let [x, r, l] = [l[-1:] . x[:-2], l[-1:] . r, l[:-2]]
    endwhile
    if l !~# '\w$' || x !~# '^\w'
      let [pre, post] = [l, r]
      let [del, ins] = del ==# '' ? ['', x] : [x, '']
    endif
  endif
  " whole words only
  if post =~# '^\w' && (del =~# '\w$' || ins =~# '\w$')
    let more = matchstr(post, '^\w\+')
    let [del, ins, post] = [del . more, ins . more, strpart(post, len(more))]
  endif
  if pre =~# '\w$' && (del =~# '^\w' || ins =~# '^\w')
    let more = matchstr(pre, '\w\+$')
    let [del, ins, pre] = [more . del, more . ins, strpart(pre, 0, len(pre) - len(more))]
  endif
  let [sb, sa] = [s:shape(a:B), s:shape(a:A)]
  let [nb, na] = [count(sb, 'w'), count(sa, 'w')]
  return [pre =~# '\S' ? s:class(pre[-1:]) : '^', s:class(del[0]), s:class(del[-1:]),
        \ s:class(ins[0]), s:class(ins[-1:]), s:class(post[0]),
        \ na > nb ? '+' : na < nb ? '-' : '=',
        \ matchstr(a:B, '^\s*') !=# matchstr(a:A, '^\s*'), sb, sa]
endfunc

func! s:class(ch) abort
  return a:ch =~# '\w' || a:ch >=# "\x80" ? 'w' : a:ch =~# '\s' ? ' ' : a:ch
endfunc

" Words are w, blanks are one blank.
func! s:shape(text) abort
  return substitute(substitute(a:text, "[A-Za-z0-9_\x80-\xff]\\+", 'w', 'g'), '\s\+', ' ', 'g')
endfunc

func! s:content(text) abort
  return substitute(a:text, "[^A-Za-z0-9\x80-\xff]", '', 'g')
endfunc

" How unlike the examples is what happened to this line?
func! s:strange(B, A, sigs) abort
  if a:B ==# a:A | return 3 | endif
  let mine = s:signature(a:B, a:A)
  let best = s:FAR
  for sig in a:sigs
    " where it happened counts double
    let n = (mine[0] !=# sig[0]) + (mine[5] !=# sig[5])
    for i in range(7)
      let n += mine[i] !=# sig[i]
    endfor
    let n += mine[7] != sig[7] ? 2 : 0
    " same shape in, same shape out
    let n += mine[8] ==# sig[8] && mine[9] !=# sig[9] ? 2 : 0
    if n < best | let best = n | endif
  endfor
  return best
endfunc

" The punctuation that all examples started out with.
func! s:punctuation(ex) abort
  let out = split(substitute(a:ex[0].B, "[A-Za-z0-9_ \t\x80-\xff]", '', 'g'), '\zs')
  for e in a:ex[1:]
    call filter(out, 'stridx(e.B, v:val) >= 0')
  endfor
  return out
endfunc

" Programs that do the same to the user's lines are one choice.  Judge a choice
" by its shortest program, by how many others agree with it, by how many lines
" it fails on, by how much what it does to the others resembles the examples,
" and by the hints it explains.
func! s:rank(cands, ex, targets, hints) abort
  let n = len(a:targets)
  let sample = s:peek(a:targets, 8)
  if n > 8
    let more = n > 40 ? map(range(32), 'a:targets[v:val * n / 32]') : a:targets
    let sample += filter(copy(more), 'index(sample, v:val) < 0')
  endif
  let groups = {}
  for cand in a:cands
    let outs = []
    let fails = 0
    for [text, lnum; col] in sample
      let [ok, new] = s:run(cand.keys, text, get(col, 0, 0), lnum)
      call add(outs, ok ? new : 0)
      let fails += !ok
    endfor
    let id = string(outs)
    if !has_key(groups, id)
      let cand.fails = fails
      let cand.outs = outs
      let cand.votes = 1
      let cand.twins = [cand.keys]
      let groups[id] = cand
    else
      let groups[id].votes += 1
      call add(groups[id].twins, cand.keys)
      if cand.cost < groups[id].cost
        call extend(groups[id], {'cost': cand.cost, 'keys': cand.keys, 'steps': cand.steps})
      endif
    endif
  endfor
  let choices = values(groups)
  let sigs = map(copy(a:ex), 's:signature(v:val.B, v:val.A)')
  let few = min([8, len(sample)])
  let marks = s:punctuation(a:ex)
  let kin = map(range(few), 'empty(filter(copy(marks), "stridx(sample[" . v:val . "][0], v:val) < 0"))')
  " did the examples keep all their letters and digits?  Then so must the rest.
  let keeps = empty(filter(copy(a:ex), 's:content(v:val.B) !=# s:content(v:val.A)'))
  let idioms = map(copy(s:IDIOMS), 's:typed_sub(v:val[0])')
  for c in choices
    let c.score = c.cost - min([c.votes - 1, 8]) / 2
    if !empty(sample)
      " a beep is bad, but not as bad as making a mess; and on a line of
      " another kind it is just what we want.  So it is where an idiom finds
      " nothing to do.
      let idiom = !empty(filter(copy(c.twins), 'index(idioms, v:val) >= 0'))
      let odd = 0
      for i in range(few)
        if type(c.outs[i]) != type('')
          let odd += kin[i] && !idiom ? 12 : 2
        else
          let odd += 5 * s:strange(sample[i][0], c.outs[i], sigs)
          let odd += keeps && s:content(sample[i][0]) !=# s:content(c.outs[i]) ? 30 : 0
        endif
      endfor
      " a line that goes wrong counts as much among many as among few
      let c.score += odd / min([few, 2])
    endif
    for h in a:hints
      let c.score -= s:holds(c.keys, [{'B': h[0], 'A': h[1], 'col': h[2], 'lnum': h[3]}]) ? 16 : 0
    endfor
    unlet c.outs
  endfor
  call sort(choices, {x, y -> x.score != y.score ? x.score - y.score : x.cost - y.cost})
  if s:tracing
    let [s:ideas, s:sample] = [copy(choices), sample]
  endif
  let out = []
  let start = reltime()
  for c in choices[:7]
    " in a big file alternatives must not keep the user waiting
    if !empty(out) && n > 1000 && reltimefloat(reltime(start)) > 0.5
      break
    endif
    call add(out, extend(etc#engine#apply(c.keys, a:targets), c))
  endfor
  return out
endfunc

" Run {keys} on every target.  Returns {'changes': [[lnum, [lines]]...], 'skipped': [lnum...]}
func! etc#engine#apply(keys, targets) abort
  let [changes, skipped] = [[], []]
  " s:run() without the frills: this may have to do a great many lines
  let simple = stridx(a:keys, s:COUNTS) < 0
  let command = 'normal! ' . a:keys . ":let g:etc_ok = 1\<CR>"
  call s:load('')
  let s:loaded = "\x01"
  for [text, lnum; col] in a:targets
    if text !~# '\S' | continue | endif
    if simple && stridx(text, "\n") < 0
      let g:etc_ok = 0
      call setline(1, ['x', text, 'x'])
      call cursor(2, get(col, 0, 0) + 1)
      try
        exe command
      catch
      endtry
      let lines = getline(1, '$')
      let ok = g:etc_ok && len(lines) > 2 && remove(lines, 0) ==# 'x' && remove(lines, -1) ==# 'x'
      if !ok || len(lines) != 1 | call s:load('') | endif
    else
      let [ok, new] = s:run(a:keys, text, get(col, 0, 0), lnum)
      let lines = split(new, "\n", 1)
    endif
    if !ok
      call add(skipped, lnum)
    elseif lines !=# split(text, "\n", 1)
      let changes += s:spread([[lnum, lines]], count(text, "\n") + 1)
    endif
  endfor
  return {'changes': changes, 'skipped': skipped}
endfunc

" Run {steps} on {text}, one more each time.  Returns for every step what the
" text is then and where the cursor is: [ok, text, line, col].  A step that
" fails is the last one.
func! etc#engine#trace(steps, text, lnum) abort
  call s:reset({})
  let [out, keys] = [[], '']
  for step in a:steps
    let keys .= step[1]
    let [ok, text] = s:run(keys, a:text, 0, a:lnum)
    call add(out, [ok, text, line('.') - 2, col('.') - 1])
    if !ok | break | endif
  endfor
  return out
endfunc

" The child {{{1

" Read a job from file {in}, write what came of it to file {out}.  Both JSON.
"
"   task    'infer', 'golf', 'apply', 'trace' or 'export'
"   text    file with the buffer, undo: file with its undo history
"   first, last, skip   lines to work on, lines in there to leave alone
"   only       if it is there, work on no other lines than these
"   programs   for 'apply': [{'keys': ..., 'steps': ...}, ...], and 'span' if
"              they take several lines at a time, see s:indents()
"   steps, before, lnum   for 'trace': what to run, and on what
"   program, examples, texts   for 'export': see etc#shell#export()
"   examples, hints   for 'infer': what to learn from, instead of the undo file
"   declined   programs not to come up with again, see etc#engine#declined()
"   options that matter to motions, budget in ms, burst in seconds
func! etc#engine#main(in, out) abort
  try
    let result = s:work(json_decode(join(readfile(a:in), "\n")))
    let json = json_encode(result)
    if json_decode(json) !=# result
      let json = json_encode({'error': 'there is text here that is not valid ' . &encoding})
    endif
  catch
    try
      let json = json_encode({'error': v:exception . ' at ' . v:throwpoint})
    catch
      " Neovim will not encode such text, not even to complain about it
      let json = json_encode({'error': 'there is text here that is not valid ' . &encoding})
    endtry
  endtry
  call writefile([json], a:out)
endfunc

func! s:work(job) abort
  let defaults = map(copy(a:job.options), 'eval("&" . v:key)')
  set nomodeline noswapfile report=99999 belloff=all nojoinspaces textwidth=0
  set noautoindent nosmartindent nocindent undolevels=1000
  " as it was written: to guess at an encoding would change the text
  exe 'silent noautocmd edit ++ff=unix ++bad=keep ++enc=' . &encoding . ' ' . fnameescape(a:job.text)
  let now = getline(1, '$')
  let seen = []
  if has_key(a:job, 'hints')
    let seen = [[a:job.examples, a:job.hints]]
  elseif a:job.task ==# 'infer' || a:job.task ==# 'golf'
    exe 'silent rundo ' . fnameescape(a:job.undo)
    let seen = s:witness(now, a:job.burst)
    if type(seen) == type('')
      return {'error': seen}
    endif
  endif

  silent noautocmd enew!
  set undolevels=-1 buftype=nofile
  for [name, value] in items(a:job.options)
    exe 'let &' . name . ' = value'
  endfor
  let opts = {'budget': a:job.budget, 'golf': a:job.task ==# 'golf', 'declined': get(a:job, 'declined', {})}
  call s:reset(opts)

  if a:job.task ==# 'trace'
    return {'states': etc#engine#trace(a:job.steps, a:job.before, a:job.lnum)}
  elseif a:job.task ==# 'export'
    exe 'source ' . fnameescape(s:here . '/shell.vim')
    return etc#shell#export(a:job.program, a:job.examples, a:job.texts, defaults, a:job.options, function('s:run'), function('s:readings'))
  elseif a:job.task ==# 'golf'
    let [B, A, _, lnum] = seen[0][0][0]
    let col = max([0, match(B, '\S')])
    let r = etc#engine#solve([[B, A, col, lnum]], [], [], opts)
    return extend(r, {'before': B, 'after': A, 'lnum': lnum})
  endif

  if a:job.task ==# 'apply'
    return {'choices': map(copy(a:job.programs), 'extend(s:do(v:val, now, a:job), v:val)')}
  endif

  " The most telling reading of history first.  Settle for less only if it
  " gets us nowhere.
  let best = {}
  let declined = 0
  for [pairs, hints] in seen
    let lines = has_key(a:job, 'examples') ? a:job.skip : s:lines_of(pairs)
    let [targets, strays] = s:targets(now, a:job, lines, s:indents(pairs))
    if empty(targets) && pairs isnot seen[-1][0] | continue | endif
    let r = etc#engine#solve(pairs, targets, hints, opts)
    let declined += r.stats.declined
    if empty(r.choices) | continue | endif
    call extend(r, {'learned': lines, 'examples': pairs, 'hints': hints})
    for c in r.choices | let c.skipped = s:sorted(c.skipped + strays) | endfor
    let top = r.choices[0]
    if empty(best) || top.score < best.choices[0].score
      let best = r
    endif
    if len(top.skipped) <= len(top.changes)
      break
    endif
  endfor
  return !empty(best) ? best : declined ? {'error': 'you turned down all my ideas', 'choices': []}
        \ : {'error': 'I see what you did, but not how to do it again'}
endfunc

func! s:do(program, now, job) abort
  let [targets, strays] = s:targets(a:now, a:job, a:job.skip, get(a:program, 'span', [0]))
  let r = etc#engine#apply(a:program.keys, targets)
  let r.skipped = s:sorted(r.skipped + strays)
  return r
endfunc

func! s:sorted(lnums) abort
  return sort(copy(a:lnums), 'n')
endfunc

" The lines to work on, as many at a time as {span} has.  And those that are
" left over, or not indented like the examples.
func! s:targets(lines, job, skip, span) abort
  let [out, strays] = [[], []]
  let [n, taken] = [len(a:span), {}]
  for l in a:skip | let taken[l] = 1 | endfor
  let last = has_key(a:job, 'only') ? len(a:lines) : max([a:job.last, a:job.first + n - 1])
  for l in get(a:job, 'only', range(a:job.first, a:job.last))
    if has_key(taken, l) | continue | endif
    if n == 1
      call add(out, [a:lines[l - 1], l])
      continue
    elseif a:lines[l - 1] !~# '\S'
      continue
    endif
    let group = l + n - 1 > last ? [] : filter(a:lines[l - 1 : l + n - 2], 'v:val =~# "\\S" && !has_key(taken, l + v:key)')
    if len(group) == n && empty(filter(s:indented(group), 'a:span[v:key] != 9 && a:span[v:key] != v:val'))
      call add(out, [join(group, "\n"), l])
      for i in range(n) | let taken[l + i] = 1 | endfor
    else
      call add(strays, l)
    endif
  endfor
  return [out, strays]
endfunc

" The lines the examples now occupy.
func! s:lines_of(pairs) abort
  let out = []
  for [B, A, col, lnum] in a:pairs
    let out += range(lnum, lnum + count(A, "\n"))
  endfor
  return out
endfunc

" Walk back through the undo history and see what the user has been doing.
" Returns readings, best first: [[pairs, hints], ...] with pairs like the
" examples of etc#engine#solve(); or a complaint.
func! s:witness(now, burst) abort
  let when = {}
  call s:times(undotree().entries, when)
  let prev = a:now
  let last = 0
  let states = []
  for k in range(1, 100)
    let seq = undotree().seq_cur
    if seq == 0 | break | endif
    let t = get(when, seq, 0)
    if last && last - t > a:burst | break | endif
    let last = t
    silent undo
    let old = getline(1, '$')
    if old ==# prev
      continue
    endif
    " One step that changes many lines is a command at work, not an example.
    let step = s:pairs(old, prev)
    if !empty(states) && (empty(step) || len(step) > 1 || s:is_new_text(old, step[0])) | break | endif
    let pairs = s:pairs(old, a:now)
    if empty(pairs) | break | endif
    call add(states, pairs)
    let prev = old
  endfor
  if empty(states)
    return last ? 'I can only learn from lines that were changed, added to or joined, not from deleting them'
          \ : 'make an edit first, then ask me for more of the same'
  endif

  " Lines next to each other are examples of one thing.  Anything else we saw
  " may be another, or may have nothing to do with it.
  let near = map(copy(states[0]), 'v:val[3]')
  let all = states[-1]
  let grew = 1
  while grew
    let grew = 0
    for p in all
      if index(near, p[3]) < 0 && !empty(filter(copy(near), 'abs(v:val - p[3]) <= 2 + count(p[1], "\n")'))
        call add(near, p[3])
        let grew = 1
      endif
    endfor
  endwhile
  let out = []
  let mine = map(copy(states[0]), 'v:val[3]')
  call s:reading(out, all, near)
  call s:reading(out, all, mine)
  call s:reading(out, states[0], mine)
  return out
endfunc

" Typing or pasting a few lines, to work on them next?
func! s:is_new_text(old, pair) abort
  let added = split(a:pair[1], "\n", 1)
  return len(added) > 1 && (a:pair[0] !~# '\S' || (added[0] ==# a:pair[0] && len(added) > 3))
endfunc

func! s:reading(out, pairs, lnums) abort
  let yes = filter(copy(a:pairs), 'index(a:lnums, v:val[3]) >= 0')
  let no = filter(copy(a:pairs), 'index(a:lnums, v:val[3]) < 0')
  if !empty(yes) && index(map(copy(a:out), 'v:val[0]'), yes) < 0
    call add(a:out, [yes, no[:7]])
  endif
endfunc

func! s:times(entries, when) abort
  for e in a:entries
    let a:when[e.seq] = e.time
    if has_key(e, 'alt') | call s:times(e.alt, a:when) | endif
  endfor
endfunc

" Which lines of {old} became what in {new}?  [] if that is not the question.
func! s:pairs(old, new) abort
  let top = s:common(a:old, a:new, 0)
  let bot = s:common(a:old[top :], a:new[top :], 1)
  let o = a:old[top : len(a:old) - bot - 1]
  let n = a:new[top : len(a:new) - bot - 1]
  if len(a:old) - bot <= top | let o = [] | endif
  if len(a:new) - bot <= top | let n = [] | endif
  if empty(o) && !empty(n)
    " lines added below a line: that line became several
    return top == 0 ? [] : [[a:old[top - 1], join([a:old[top - 1]] + n, "\n"), 0, top]]
  endif
  if empty(o) || empty(n)
    return []
  endif
  let out = []
  if len(n) < len(o)
    " several lines became one
    let m = len(o) / len(n)
    if len(o) % len(n) != 0 || m > 9 | return [] | endif
    for i in range(len(n))
      call add(out, [join(o[i * m : i * m + m - 1], "\n"), n[i], 0, top + i + 1])
    endfor
    return out
  elseif len(n) % len(o) != 0
    return []
  endif
  let m = len(n) / len(o)
  for i in range(len(o))
    let after = join(n[i * m : i * m + m - 1], "\n")
    if after !=# o[i]
      call add(out, [o[i], after, 0, top + i * m + 1])
    endif
  endfor
  return out
endfunc

" How many lines do two lists have in common at the start, or at the end?
func! s:common(a, b, end) abort
  let [lo, hi] = [0, min([len(a:a), len(a:b)])]
  while lo < hi
    let mid = (lo + hi + 1) / 2
    if a:end ? a:a[-mid :] ==# a:b[-mid :] : a:a[: mid - 1] ==# a:b[: mid - 1]
      let lo = mid
    else
      let hi = mid - 1
    endif
  endwhile
  return lo
endfunc

let &cpoptions = s:cpo_save
unlet s:cpo_save

" vim: set sw=2 et fdm=marker:
