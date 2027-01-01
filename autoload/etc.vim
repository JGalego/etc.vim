" etc.vim - you do the first one, Vim does the rest
"
" This is the part that runs in your Vim.  It does not watch you type: nothing
" runs until you ask, and there are no timers.  When asked, it hands a copy of
" the buffer and its undo history to a child Vim (autoload/etc/engine.vim),
" shows what comes back, and changes the lines you agree to.

let s:cpo_save = &cpoptions
set cpoptions&vim

let s:engine = expand('<sfile>:p:h') . '/etc/engine.vim'
let s:fresh = 0
let s:register = ''
let s:program = {}
" what s:program came from: programs, examples and hints as in b:etc_done, and
" some of the lines that it was used on
let s:lesson = {}
" what the user turned down: for an example, as a string, the keys of programs
let s:declined = {}

" g. and friends {{{1

func! etc#start() abort
  let s:fresh = 1
  let s:register = v:register =~# '^\a$' ? v:register : ''
  set operatorfunc=etc#operator
  " if it is given up, then . is still about the last time
  if exists('##ModeChanged')
    augroup etc
      autocmd!
      autocmd ModeChanged no*:n,no*:ni* ++once let s:fresh = 0
    augroup END
  endif
  return 'g@'
endfunc

" The first time, work out what to do.  After that this is what . does.
func! etc#operator(type) abort
  let [first, last] = [line("'["), line("']")]
  if s:fresh
    let s:fresh = 0
    call s:infer({'first': first, 'last': last}, s:register, 1)
  elseif empty(s:program)
    call s:complain('nothing to repeat')
  else
    call s:again(first, last)
  endif
endfunc

" :Etc {{{1

" The argument is [&][x] [/pattern/].  Returns what comes after a |, for :exe.
" With -bar Vim would do that, but also take a " in the pattern for a comment.
func! etc#command(first, last, range, bang, arg) abort
  let [_, what, slash, pattern, rest; more] = matchlist(a:arg, '\v^([^|"/ \t]*)\s*%((/)(%(\\.|[^\\/])*)/?)?\s*(.*)$')
  if rest !~# '^\%([|"].*\)\=$'
    call s:complain('I do not understand: ' . rest)
    return ''
  endif
  let next = rest[0] ==# '|' ? rest[1:] : ''
  if what ==# '?'
    call s:golf()
    return next
  elseif what =~# '^>[[:alpha:]+*]\=$'
    call s:export(what[1:])
    return next
  elseif what !~# '^&\=\a\=$'
    call s:complain('that is not a register: ' . what)
    return ''
  elseif what[0] ==# '&' && empty(s:program)
    call s:complain('nothing to repeat')
    return ''
  endif
  let [first, last] = [a:first, a:last]
  if a:range == 0 && !s:in_global()
    let [first, last] = [line("'{"), line("'}")]
  endif
  let where = {'first': first, 'last': last}
  if slash !=# ''
    let where.only = s:matching(first, last, pattern)
    if type(where.only) == type('')
      call s:complain(where.only)
      return ''
    endif
  endif
  call s:infer(where, matchstr(what, '\a'), !a:bang, what[0] ==# '&' ? s:lesson : {})
  return next
endfunc

" The lines that :g would do.  Or what is wrong with {pattern}.
func! s:matching(first, last, pattern) abort
  let lines = []
  let view = winsaveview()
  try
    exe printf('silent keepjumps keeppatterns %d,%dg/%s/call add(lines, line("."))', a:first, a:last, a:pattern)
  catch /^Vim(\a\+):E486:/
  catch
    return substitute(v:exception, '^Vim\%((\a\+)\)\=:', '', '')
  finally
    call winrestview(view)
  endtry
  return lines
endfunc

" Are we called by :g?  Vim does not say, but it refuses to do this then.  The
" pattern matches nothing, so that the cursor stays where it is.
func! s:in_global() abort
  try
    silent keeppatterns 1,1g/a\&b/
  catch /^Vim(\a\+):E147/
    return 1
  endtry
  return 0
endfunc

" What it does {{{1

" {where} has the first and the last line to do, and maybe a list: only these.
" An optional {lesson} is something to do again, perhaps in another buffer.
func! s:infer(where, register, preview, ...) abort
  if !&modifiable
    return s:complain("'modifiable' is off")
  elseif exists('*getcmdwintype') && getcmdwintype() !=# ''
    return s:complain('not in the command-line window')
  endif
  let here = extend({'lines': getline(1, '$'), 'options': s:local_options(), 'declined': s:declined}, a:where)
  let done = s:done()
  let lesson = a:0 ? a:1 : {}
  if !empty(lesson) && (empty(done) || done.programs !=# lesson.programs)
    let done = extend({'learned': [], 'lines': []}, lesson)
  endif
  if empty(done)
    let r = s:ask(extend({'task': 'infer'}, here))
  else
    let no = etc#engine#declined(s:declined, done.examples)
    let programs = filter(copy(done.programs), 'index(no, v:val.keys) < 0')
    let r = empty(programs) ? {'error': 'you turned down all my ideas', 'choices': []}
          \ : s:ask(extend({'task': 'apply', 'programs': programs, 'skip': done.lines}, here))
    call extend(r, {'learned': done.learned, 'examples': done.examples, 'hints': done.hints})
  endif
  if has_key(r, 'error')
    if has_key(r, 'choices')
      call filter(s:declined, 0)
    endif
    return s:complain(r.error)
  endif
  let r.skip = empty(done) ? r.learned : done.lines
  let r.choices = s:distinct(r.choices)
  if empty(filter(copy(r.choices), '!empty(v:val.changes)'))
    if a:register ==# ''
      return s:in_global() ? '' : s:complain('nothing left to do there')
    endif
    let choice = r.choices[0]
  elseif a:preview
    let choice = etc#preview#choose(r, {job -> s:ask(extend(job, here))})
    if empty(choice)
      redraw
      return s:say('left alone')
    endif
  else
    let choice = r.choices[0]
  endif
  if a:register !=# ''
    call etc#store(choice, a:register)
  endif
  let programs = map([choice] + filter(copy(r.choices), 'v:val.keys !=# choice.keys'), 's:program_of(v:val)')
  call s:perform(choice, a:register,
        \ {'programs': programs, 'learned': r.learned, 'lines': r.skip, 'examples': r.examples, 'hints': r.hints})
endfunc

func! s:program_of(choice) abort
  return filter(copy(a:choice), 'index(["keys", "steps", "span"], v:key) >= 0')
endfunc

" Ideas that differed elsewhere may be the same here.
func! s:distinct(choices) abort
  let seen = []
  return filter(copy(a:choices), 'index(seen, v:val.changes) < 0 && len(add(seen, v:val.changes))')
endfunc

" The user does not want {choice} for an edit like {examples}.
func! etc#decline(choice, examples) abort
  for [B, A; _] in a:examples
    let id = string([B, A])
    let s:declined[id] = get(s:declined, id, []) + [a:choice.keys] + get(a:choice, 'twins', [])
  endfor
endfunc

func! s:again(first, last) abort
  let r = s:ask({'task': 'apply', 'first': a:first, 'last': a:last, 'programs': [s:program]})
  if has_key(r, 'error')
    return s:complain(r.error)
  endif
  let done = s:done()
  call s:perform(r.choices[0], '', empty(done) ? {'programs': [s:program], 'learned': [], 'lines': [], 'examples': [], 'hints': []} : done)
endfunc

" What we did to this buffer, if that is the last thing that happened to it.
func! s:done() abort
  let done = get(b:, 'etc_done', {})
  return !empty(done) && done.seq == undotree().seq_cur ? done : {}
endfunc

" Where {lnums} are after {changes}.
func! etc#shift(lnums, changes) abort
  let [out, extra, i] = [[], 0, 0]
  for l in sort(copy(a:lnums), 'n')
    while i < len(a:changes) && a:changes[i][0] < l
      let extra += len(a:changes[i][1]) - 1
      let i += 1
    endwhile
    call add(out, l + extra)
  endfor
  return out
endfunc

" The lines were computed by running the program on them.  Put them in, bottom
" to top, as one change.  A line that was joined with another has become none.
func! s:perform(choice, register, done) abort
  let s:program = s:program_of(a:choice)
  let s:lesson = {'programs': a:done.programs, 'examples': a:done.examples, 'hints': a:done.hints}
  let changes = a:choice.changes
  let used = sort(map(changes[:39], 'v:val[0]') + a:choice.skipped[:9], 'n')
  let s:lesson.texts = map(used, 'getline(v:val)')
  for [lnum, lines] in reverse(copy(changes))
    if empty(lines)
      " not :delete, that takes a whole closed fold
      call deletebufline('%', lnum)
      continue
    endif
    call setline(lnum, lines[0])
    if len(lines) > 1
      call append(lnum, lines[1:])
    endif
  endfor
  if !empty(changes)
    let extra = 0
    let new = []
    for [lnum, lines] in changes
      let new += range(lnum + extra, lnum + extra + len(lines) - 1)
      let extra += len(lines) - 1
    endfor
    let b:etc_done = extend({'seq': undotree().seq_cur, 'learned': etc#shift(a:done.learned, changes),
          \ 'lines': etc#shift(a:done.lines, changes) + new,
          \ 'examples': map(copy(a:done.examples), 'v:val[:2] + etc#shift([v:val[3]], changes)')}, a:done, 'keep')
    call setpos("'[", [0, changes[0][0], 1, 0])
    call setpos("']", [0, changes[-1][0] + extra, 1, 0])
    call cursor(changes[0][0], 1)
    normal! ^
  endif
  let n = len(filter(copy(changes), '!empty(v:val[1])'))
  let skipped = len(a:choice.skipped)
  redraw
  call s:say(printf('%s  %d line%s%s%s', etc#keys#show(a:choice.keys), n, n == 1 ? '' : 's',
        \ skipped ? printf(', %d skipped', skipped) : '',
        \ a:register ==# '' ? '' : ', @' . tolower(a:register) . ' is yours'))
  if n && exists('#User#EtcPost')
    let g:etc_event = {'keys': a:choice.keys, 'register': a:register, 'lines': new, 'skipped': etc#shift(a:choice.skipped, changes)}
    try
      doautocmd <nomodeline> User EtcPost
    finally
      unlet! g:etc_event
    endtry
  endif
endfunc

" As a macro it must work from any column, and move on, so that 9@q works.
func! etc#store(choice, register) abort
  let keys = a:choice.keys
  call setreg(a:register, (keys =~# '^\%([\^0$IASoJ:]\|\d\=g\=J\)' ? '' : '0') . keys . 'j', 'c')
endfunc

" :Etc? {{{1

func! s:golf() abort
  let r = s:ask({'task': 'golf', 'first': 1, 'last': 1})
  if has_key(r, 'error')
    return s:complain(r.error)
  elseif empty(r.choices)
    return s:complain('I see what you did, but not how')
  endif
  redraw
  let best = r.choices[0]
  echohl Comment | echo '  ' . s:first_line(r.before) | echo '  ' . s:first_line(r.after) | echohl None
  echo ' '
  echohl Statement | echo etc#keys#show(best.keys) | echohl None
  echon printf('   %d keys, from the start of the line', strchars(best.keys))
  echo ' '
  for [keys, meaning] in etc#keys#explain(best.steps)
    echohl Identifier | echo '  ' . keys . '   '
    echohl None       | echon meaning
  endfor
  let others = r.choices[1:3]
  if !empty(others)
    echo ' '
    echohl Comment
    for c in others
      echo printf('  or %s   %d', etc#keys#show(c.keys), strchars(c.keys))
    endfor
    echohl None
  endif
endfunc

func! s:first_line(text) abort
  let lines = split(a:text, "\n", 1)
  return lines[0] . (len(lines) > 1 ? ' ...' : '')
endfunc

" :Etc> {{{1

func! s:export(register) abort
  if empty(s:program)
    return s:complain('nothing to repeat')
  endif
  let r = s:ask({'task': 'export', 'program': s:program, 'examples': s:lesson.examples, 'texts': s:lesson.texts, 'lines': ['']})
  if has_key(r, 'error')
    return s:complain(r.error)
  endif
  let commands = filter([r.sed, r.vim], 'v:val !=# ""')
  if empty(commands)
    return s:complain('that one only works in here')
  endif
  redraw
  echohl EtcKeys | echo etc#keys#show(s:program.keys) | echohl None
  for command in commands
    echo ' '
    echo command
  endfor
  if a:register !=# ''
    call setreg(a:register, commands[0], 'c')
  endif
endfunc

" The child {{{1

let s:options = ['autoindent', 'comments', 'expandtab', 'gdefault', 'ignorecase', 'iskeyword', 'joinspaces', 'magic', 'matchpairs',
      \ 'nrformats', 'quoteescape', 'shiftround', 'shiftwidth', 'smartcase', 'softtabstop', 'tabstop', 'tildeop']

func! s:local_options() abort
  let out = {}
  for name in s:options
    let out[name] = eval('&' . name)
  endfor
  " may J remove a comment leader?
  let out.formatoptions = &formatoptions =~# 'j' ? 'qj' : 'q'
  return out
endfunc

func! s:ask(job) abort
  if exists('+key') && !empty(&key)
    return {'error': 'this file is encrypted, and I would have to write it to a temporary file'}
  endif
  let dir = tempname()
  call mkdir(dir, 'p', 0700)
  try
    return s:child(a:job, dir)
  finally
    call delete(dir, 'rf')
  endtry
endfunc

func! s:child(job, dir) abort
  let job = extend({'text': a:dir . '/text', 'undo': a:dir . '/undo', 'skip': [],
        \ 'budget': get(g:, 'etc_timeout', 2000), 'burst': get(g:, 'etc_burst', 300)}, a:job)
  if !has_key(job, 'options') | let job.options = s:local_options() | endif
  call writefile(has_key(job, 'lines') ? remove(job, 'lines') : getline(1, '$'), job.text)
  let search = job.task ==# 'infer' || job.task ==# 'golf'
  if search && !has_key(job, 'examples')
    exe 'silent wundo! ' . fnameescape(job.undo)
    if !filereadable(job.undo)
      return {'error': 'make an edit first, then ask me for more of the same'}
    endif
  endif
  let [in, out] = [a:dir . '/in', a:dir . '/out']
  call writefile([json_encode(job)], in)
  let vim = get(g:, 'etc_progpath', v:progpath)
  if !executable(vim)
    return {'error': 'cannot start ' . vim}
  endif

  let cmd = [vim] + (has('nvim') ? ['--headless'] : ['-v', '-X'])
        \ + ['-N', '-u', 'NONE', '-i', 'NONE', '-n', '-es',
        \ '--cmd', 'set encoding=' . &encoding,
        \ '-c', 'source ' . fnameescape(s:engine),
        \ '-c', printf('call etc#engine#main(%s, %s)', string(in), string(out)),
        \ '-c', 'qa!']
  if search
    redraw
    call s:say('looking, CTRL-C to stop')
  endif
  let error = s:wait(cmd, 3 * job.budget + 5000)
  if error !=# ''
    return {'error': error}
  elseif !filereadable(out)
    return {'error': 'the child Vim died: ' . cmd[0]}
  endif
  return json_decode(join(readfile(out), "\n"))
endfunc

" Run {cmd} to its end.  CTRL-C interrupts it.  Returns what went wrong.
func! s:wait(cmd, ms) abort
  if has('nvim')
    let id = jobstart(a:cmd)
    if id <= 0
      return 'cannot start ' . a:cmd[0]
    endif
    let code = jobwait([id], a:ms)[0]
    if code == -1 || code == -2
      call jobstop(id)
      return code == -1 ? 'timed out' : 'interrupted'
    endif
    return ''
  endif
  let job = job_start(a:cmd, {'in_io': 'null', 'out_io': 'null', 'err_io': 'null'})
  let start = reltime()
  try
    while job_status(job) ==# 'run'
      sleep 5m
      if reltimefloat(reltime(start)) * 1000 > a:ms
        call job_stop(job, 'kill')
        return 'timed out'
      endif
    endwhile
  catch /^Vim:Interrupt$/
    call job_stop(job, 'kill')
    return 'interrupted'
  endtry
  return job_status(job) ==# 'fail' ? 'cannot start ' . a:cmd[0] : ''
endfunc

" Talking {{{1

func! s:say(text) abort
  echo strcharpart('etc. ' . a:text, 0, &columns - 14)
endfunc

func! s:complain(text) abort
  redraw
  echohl WarningMsg
  echomsg 'etc: ' . a:text
  echohl None
endfunc

let &cpoptions = s:cpo_save
unlet s:cpo_save

" vim: set sw=2 et fdm=marker:
