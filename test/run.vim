" End to end: type keys into a real Vim, look at the buffer.   make test
set nocompatible encoding=utf-8 nomodeline noswapfile hidden autoindent belloff=all undolevels=1000 viminfo= columns=100 lines=30
let s:root = expand('<sfile>:p:h:h')
exe 'set rtp^=' . fnameescape(s:root)
runtime plugin/etc.vim

let s:log = []
let s:failed = 0

func! Fresh(lines) abort
  silent enew!
  setlocal undolevels=-1
  call setline(1, a:lines)
  setlocal undolevels=1000
  call cursor(1, 1)
endfunc

" Type {keys} as the user would; one undo step per call.
func! Type(keys) abort
  call feedkeys(a:keys, 'tx')
  let &l:undolevels = &l:undolevels
endfunc

func! Is(what, got, want) abort
  let ok = a:got ==# a:want
  let s:failed += !ok
  call add(s:log, (ok ? 'ok    ' : 'FAIL  ') . a:what)
  if !ok
    call add(s:log, '        got  ' . string(a:got))
    call add(s:log, '        want ' . string(a:want))
  endif
endfunc

func! Lines() abort
  return getline(1, '$')
endfunc

func! Test_operator() abort
  call Fresh(['apple', 'fig', 'kiwi', '', 'plum', 'pear'])
  call Type("I\"\<Esc>A\"\<Esc>")
  call Type("g.ip\<CR>")
  call Is('g.ip finishes the paragraph', Lines(), ['"apple"', '"fig"', '"kiwi"', '', 'plum', 'pear'])
  " in one go: a function puts back the . it found
  call Fresh(['apple', 'fig', 'kiwi', '', 'plum', 'pear'])
  call Type("I\"\<Esc>A\"\<Esc>")
  call Type("g.ip\<CR>5G.")
  call Is('. does it again elsewhere', Lines(), ['"apple"', '"fig"', '"kiwi"', '', '"plum"', '"pear"'])
endfunc

func! Test_count_and_visual() abort
  call Fresh(['a = 1', 'b = 2', 'c = 3', 'd = 4', 'e = 5'])
  call Type("A;\<Esc>")
  call Type("j2g..\<CR>")
  call Is('2g.. does two lines', Lines(), ['a = 1;', 'b = 2;', 'c = 3;', 'd = 4', 'e = 5'])
  call Fresh(['a = 1', 'b = 2', 'c = 3', 'd = 4', 'e = 5'])
  call Type("A;\<Esc>")
  call Type("3GVjg.\<CR>")
  call Is('visual g. does the selection', Lines(), ['a = 1;', 'b = 2', 'c = 3;', 'd = 4;', 'e = 5'])
endfunc

func! Test_one_undo() abort
  call Fresh(['foo(a, b)', 'quux(first, second)', '  g(1, m)'])
  call Type("f(lcwctx\<Esc>")
  call Type("g.G\<CR>")
  call Is('g.G changes the first argument', Lines(), ['foo(ctx, b)', 'quux(ctx, second)', '  g(ctx, m)'])
  call Type('u')
  call Is('one u takes it all back', Lines(), ['foo(ctx, b)', 'quux(first, second)', '  g(1, m)'])
endfunc

func! Test_several_steps() abort
  call Fresh(['name', 'age', 'zip_code'])
  call Type('yiw')
  call Type("Iself.\<Esc>")
  call Type("A = \<Esc>")
  call Type('p')
  call Type("g.G\<CR>")
  call Is('an edit made in several steps', Lines(), ['self.name = name', 'self.age = age', 'self.zip_code = zip_code'])
endfunc

func! Test_cancel() abort
  call Fresh(['apple', 'fig', 'kiwi'])
  call Type("I- \<Esc>")
  call setreg('0', 'zero') | call setreg('1', 'one') | call setreg('a', 'aaa') | let @/ = 'pattern'
  call setpos("'m", [0, 2, 1, 0])
  let before = [Lines(), undotree().seq_cur, undotree().seq_last, bufnr('%'), bufnr('#'), b:changedtick, len(getbufinfo())]
  let regs = [@", @0, @1, @a, @/, getpos("'m")[1:2]]
  call Type("g.G\<Esc>")
  call Is('<Esc> leaves everything alone', [Lines(), undotree().seq_cur, undotree().seq_last, bufnr('%'), bufnr('#'), b:changedtick, len(getbufinfo())], before)
  call Is('registers and marks are as they were', [@", @0, @1, @a, @/, getpos("'m")[1:2]], regs)
  call Type("g.G\<CR>")
  call Is('and also after <CR>', [@", @0, @1, @a, @/, getpos("'m")[1:2]], regs)
endfunc

func! Test_window() abort
  call Fresh(map(range(1, 200), '"item " . v:val'))
  setlocal number nowrap foldmethod=manual foldcolumn=2 laststatus=1 bufhidden=
  20,30fold
  call cursor(100, 3)
  normal! zt
  call Type("A;\<Esc>")
  let state = 'string([winsaveview(), &l:number, &l:wrap, &l:foldcolumn, &l:foldenable, &l:cursorline, &laststatus, &l:bufhidden, &l:statusline, foldclosed(25), foldclosedend(25), winnr("$"), len(getmatches())])'
  let before = eval(state)
  call Type("g.10j?x\<Tab>\<S-Tab>\<Esc>")
  call Is('the window is as it was, folds and all', eval(state), before)
endfunc

func! Test_shifted_marks() abort
  call Fresh(['f(a)', '# no', 'g(b)', '# no', 'h(c)'])
  call Type("f(a\<CR>\<Esc>")
  call Type("3Gg.G\<CR>")
  call Is('skipped lines stay where they belong', filter(Lines(), 'v:val =~# "#"'), ['# no', '# no'])
endfunc

func! Test_register() abort
  call Fresh(['x = foo', 'yy = bar.baz', 'z = a + b', 'long = q'])
  call Type("WWcwstr()\<Esc>P")
  call Type("\"qg.G\<CR>")
  let want = ['x = str(foo)', 'yy = str(bar.baz)', 'z = str(a + b)', 'long = str(q)']
  call Is('"qg.G does it', Lines(), want)
  call Fresh(['x = foo', 'yy = bar.baz', 'z = a + b', 'long = q'])
  call Type('$9@q')
  call Is('and 9@q does it without us', Lines(), want)
endfunc

func! Test_other_choice() abort
  call Fresh(['wash', 'rinse', 'repeat'])
  call Type("I1. \<Esc>")
  call Type("g.G\<Tab>\<CR>")
  call Is('<Tab> counts instead', Lines(), ['1. wash', '2. rinse', '3. repeat'])
  call Fresh(['wash', 'rinse', 'repeat', 'dry'])
  call Type("I1. \<Esc>")
  call Type("jI2. \<Esc>")
  call Type("g.G\<CR>")
  call Is('two examples need no <Tab>', Lines(), ['1. wash', '2. rinse', '3. repeat', '4. dry'])
endfunc

func! Test_edit_program() abort
  call Fresh(['apple', 'fig', 'kiwi'])
  call Type("A;\<Esc>")
  call Type("g.Ge\<C-u>A,<Esc>\<CR>\<CR>")
  call Is('e edits the program', Lines(), ['apple;', 'fig,', 'kiwi,'])
endfunc

func! Test_more_lines() abort
  call Fresh(['name', 'age'])
  call Type("yiwIdef \<Esc>A(self):\<CR>    return self._\<C-r>0\<Esc>")
  call Type("jg..\<CR>")
  call Is('one line becomes two', Lines(), ['def name(self):', '    return self._name', 'def age(self):', '    return self._age'])
endfunc

func! Test_skips() abort
  call Fresh(['f(a)', '// a comment', 'g(b)', '', 'h(c)'])
  call Type("f(ci(x\<Esc>")
  call Type("g.G\<CR>")
  call Is('lines it does not fit are left alone', Lines(), ['f(x)', '// a comment', 'g(x)', '', 'h(x)'])
endfunc

func! Test_command() abort
  call Fresh(['var a = 1', '  var b = 2', 'var c = 3'])
  call Type("cwlet\<Esc>")
  %Etc!
  call Is(':%Etc! does not ask', Lines(), ['let a = 1', '  let b = 2', 'let c = 3'])
  call Fresh(['var a = 1', 'var b = 2', '', 'var c = 3'])
  call Type("cwlet\<Esc>")
  Etc! w
  call Is(':Etc does the paragraph', Lines(), ['let a = 1', 'let b = 2', '', 'var c = 3'])
  call Type('4G@w')
  call Is(':Etc w leaves a macro', Lines()[3], 'let c = 3')
  call Fresh(['', '', 'head', '', 'apple', 'fig', '', 'plum'])
  call cursor(5, 1)
  call Type("A;\<Esc>")
  Etc!
  call Is('also when the file starts with blank lines', [Lines(), line('.')], [['', '', 'head', '', 'apple;', 'fig;', '', 'plum'], 6])
endfunc

func! Test_cpoptions() abort
  let maps = 'map(["n g.", "x g.", "n g.."], "maparg(v:val[2:], v:val[0])")'
  let before = eval(maps)
  nunmap g..
  nunmap g.
  xunmap g.
  unlet g:loaded_etc
  let save = &cpoptions
  let &cpoptions .= 'C'
  try
    runtime plugin/etc.vim
    call Is("'cpoptions' are left as they were", &cpoptions, save . 'C')
  finally
    let &cpoptions = save
  endtry
  call Is("loads with any 'cpoptions'", eval(maps), before)
endfunc

func! Test_docs() abort
  let doc = readfile(s:root . '/doc/etc.txt')
  let code = join(map(['plugin/etc.vim', 'autoload/etc.vim', 'autoload/etc/engine.vim', 'autoload/etc/preview.vim', 'autoload/etc/keys.vim'],
        \ 'v:val . "\n" . join(readfile(s:root . "/" . v:val), "\n")'), "\n")
  let tags = s:all(join(doc, "\n"), '\*\zs[^* \t\n|]\+\ze\*')
  let names = s:all(code, '<Plug>([^)]*)') + s:all(code, 'highlight default link \zs\w\+')
        \ + map(s:all(code, "get(g:, '\\zsetc_\\w\\+"), '"g:" . v:val')
  call map(names, 'v:val =~# "^Etc" ? "hl-" . v:val : v:val')
  call Is('every setting, mapping and colour has a help tag', filter(uniq(sort(names)), 'index(tags, v:val) < 0'), [])
  let vim = readfile($VIMRUNTIME . '/doc/tags')
  call map(vim, 'matchstr(v:val, "^[^\t]*")')
  let links = uniq(sort(s:all(join(doc, "\n"), '|\zs[^| \t\n]\+\ze|')))
  call Is('every link in the help leads somewhere', filter(links, 'index(tags, v:val) < 0 && index(vim, v:val) < 0'), [])
  let said = []
  let talk = substitute(code, 'autoload/etc/keys.vim.*', '', '')
  for before in ["complain('", "'error': '", "'error', '", "return '", "string('", "? '", ": '"]
    let said += s:all(talk, '\V' . before . '\m\zs\%(etc: \)\?\a\+ [a-zA-Z ,]*\ze')
  endfor
  call map(said, 'substitute(v:val, "^etc: \\| $", "", "g")')
  let text = substitute(join(doc, ' '), '\s\+', ' ', 'g')
  call Is('every message is explained in the help', [len(said) > 10, filter(said, 'stridx(text, v:val) < 0')], [1, []])
  call Is('also the ones that are not sentences', filter(["'modifiable' is off", 'interrupted'], 'index(doc, v:val) < 0'), [])
  call Is('the help fits in 78 columns', filter(copy(doc), 'strdisplaywidth(v:val) > 78'), [])
endfunc

func! Test_help_examples() abort
  let [doc, n] = [readfile(s:root . '/doc/etc.txt'), 0]
  for i in range(len(doc))
    let [_, name, keys; rest] = matchlist(doc[i], '^\(.*\): `\(.*\)` >$') + ['', '', '']
    if keys ==# '' | continue | endif
    let block = doc[i + 1 : match(doc, '^<', i) - 1]
    call Fresh(filter(map(copy(block), 'substitute(v:val[8:31], "\\s*$", "", "")'), 'v:val !=# ""'))
    call Type(substitute(substitute(keys, '<C-\(.\)>', '\=nr2char(char2nr(submatch(1)) - 64)', 'g'), '<\(Esc\|CR\)>', '\={"Esc": "\<Esc>", "CR": "\<CR>"}[submatch(1)]', 'g'))
    call Type("g.G\<CR>")
    call Is('help: ' . name, Lines(), filter(map(block, 'v:val[32:]'), 'v:val !=# ""'))
    let n += 1
  endfor
  call Is('the help has examples', n > 5, 1)
endfunc

func! s:all(text, pattern) abort
  let out = []
  call substitute(a:text, a:pattern, '\=add(out, submatch(0))', 'g')
  return out
endfunc

func! Test_ask_twice() abort
  call Fresh(['x = a', 'y = b', 'z = c', 'v = d', 'w = e'])
  call Type("A;\<Esc>")
  2,3Etc!
  %Etc!
  let want = ['x = a;', 'y = b;', 'z = c;', 'v = d;', 'w = e;']
  call Is('asking again does what is left and nothing twice', Lines(), want)
  let out = execute('%Etc!')
  call Is('until nothing is', [Lines(), out =~# 'nothing left'], [want, 1])
  call Type("uu\<C-r>")
  %Etc!
  call Is('undo and redo do not change that', Lines(), want)
  call Type("4GA!\<Esc>")
  5Etc!
  call Is('a new edit is a new example', Lines(), want[:2] + ['v = d;!', 'w = e;!'])
  call Fresh(['a', 'b', 'c', 'd'])
  call Type("A(\<CR>)\<Esc>")
  3Etc!
  %Etc!
  call Is('also when there are more lines than before', Lines(), ['a(', ')', 'b(', ')', 'c(', ')', 'd(', ')'])
endfunc

func! Test_global() abort
  call Fresh(['x = a', '# note', 'y = b', 'z = c', '# note', '', 'v = d'])
  call Type("A;\<Esc>")
  let @/ = 'mine'
  g/=/Etc!
  call Is(':g/pat/Etc! does the lines that match', Lines(), ['x = a;', '# note', 'y = b;', 'z = c;', '# note', '', 'v = d;'])
  v/=/Etc!
  call Is('and :v the others', Lines(), ['x = a;', '# note;', 'y = b;', 'z = c;', '# note;', '', 'v = d;'])
  call Fresh(['a', 'b', '-', 'c'])
  call Type("A(\<CR>)\<Esc>")
  g/\w/Etc!
  call Is('also when that adds lines', Lines(), ['a(', ')', 'b(', ')', '-', 'c(', ')'])
endfunc

func! Test_pattern() abort
  let text = ['x = a', '# note', 'y = "b"', 'z = c|d', '# note', '', 'v = d']
  call Fresh(text)
  call Type("A;\<Esc>")
  let @/ = 'mine'
  %Etc! /=/
  call Is(':%Etc! /=/ does the lines that match', Lines(), ['x = a;', '# note', 'y = "b";', 'z = c|d;', '# note', '', 'v = d;'])
  call Is('and leaves @/ alone', @/, 'mine')
  call Fresh(text)
  call Type("A;\<Esc>")
  call Type(":%Etc /\"\\|#/\<CR>\<CR>")
  call Is('with a preview, a quote and a bar', Lines(), ['x = a;', '# note;', 'y = "b";', 'z = c|d', '# note;', '', 'v = d'])
  call Fresh(text)
  call Type("A;\<Esc>")
  let @/ = '\u'
  set ignorecase smartcase
  let g:after = 0
  %Etc! w /D/ | let g:after = 1
  let g:after += 1
  call Is("'smartcase' is respected, no match is no change", [Lines()[1:], g:after], [text[1:], 2])
  %Etc! /note | let g:after = 3
  set ignorecase& smartcase&
  call Is('the last / may be left out, but not before a bar', [Lines()[1:], g:after], [text[1:], 2])
  %Etc! /note/ | let g:after = 4
  call Is('a bar ends the command', [Lines()[1], Lines()[4], g:after], ['# note;', '# note;', 4])
  let @/ = '[yz] ='
  %Etc! //
  call Is('an empty pattern is the last one', Lines(), ['x = a;', '# note;', 'y = "b";', 'z = c|d;', '# note;', '', 'v = d'])
  let out = execute('%Etc! /\(/') . execute('%Etc! /a/ b')
  call Is('says what is wrong', [out =~# 'E5\d', out =~# 'I do not understand: b'], [1, 1])
  call Fresh(['a', 'b', '', 'c'])
  call Type("A;\<Esc>")
  Etc! " all
  call Is('a comment is a comment', Lines(), ['a;', 'b;', '', 'c'])
endfunc

func! Test_other_files() abort
  call Fresh(['x = a', 'y = b', 'z = c'])
  call Type("A;\<Esc>")
  2Etc!
  call Is('one line first', Lines(), ['x = a;', 'y = b;', 'z = c'])
  %Etc!&
  call Is(':Etc!& does the rest, and nothing twice', Lines(), ['x = a;', 'y = b;', 'z = c;'])
  call Fresh(['p = 1', '# no', 'q = 2'])
  %Etc!& /=/
  call Is('and the same in another buffer', Lines(), ['p = 1;', '# no', 'q = 2;'])
  call Type('u')
  call Type(":%Etc&\<CR>?x-\<CR>")
  call Is('with a preview', Lines(), ['p = 1', '# no;', 'q = 2;'])
  call Fresh(['name', 'age'])
  call Type(":%Etc&\<CR>c\<C-u>name,\<CR>\<Esc>")
  call Is('where <Esc> leaves everything alone', Lines(), ['name', 'age'])
  call Fresh(['wash', 'rinse', 'repeat'])
  call Type("I1. \<Esc>")
  2Etc!
  let files = map(['a', 'b'], 'tempname() . v:val')
  for f in files | call writefile(['cut', 'dry'], f) | endfor
  exe 'args' join(files)
  argdo silent %Etc!&q | update
  call Is(':argdo does all files', map(copy(files), 'readfile(v:val)'), [['1. cut', '1. dry'], ['1. cut', '1. dry']])
  call Is(':Etc&q leaves a macro', @q =~# '1\. ', 1)
  %argdelete
endfunc

func! Test_event() abort
  let s:events = []
  augroup etc_test
    autocmd User EtcPost call add(s:events, copy(g:etc_event))
  augroup END
  try
    call Fresh(['f(a)', '# no', 'g(b)', 'h(c)'])
    call Type("f(a\<CR>\<Esc>")
    call Type("g.G\<Esc>")
    call Is('no event when nothing was done', s:events, [])
    call Type("\"qg.G\<CR>")
    call Is('EtcPost says what was done', map(s:events, '[v:val.register, v:val.lines, v:val.skipped, len(v:val.keys) > 0]'), [['q', [4, 5, 6, 7], [3], 1]])
    call Is('and cleans up', exists('g:etc_event'), 0)
  finally
    autocmd! etc_test
  endtry
endfunc

func! Test_unsupported() abort
  if has('nvim') | return | endif
  let [script, answer] = [tempname(), tempname()]
  " in a file: not every shell leaves quotes and bars alone
  call writefile(['exe "set rtp^=" . fnameescape(' . string(s:root) . ')', 'set compatible', 'runtime plugin/etc.vim',
        \ 'try | exe "Etc" | catch | let m = v:exception | endtry', 'call writefile([m, maparg("g.", "n")], ' . string(answer) . ')', 'qa!'], script)
  call system(join(map([v:progpath, '-X', '-u', 'NONE', '-i', 'NONE', '-n', '-es', '-S', script], 'shellescape(v:val)')))
  let out = filereadable(answer) ? join(readfile(answer), "\n") : ''
  call delete(script)
  call delete(answer)
  call Is('says what is missing', out =~# "etc: this needs 'nocompatible'" && out =~# ':Etc', 1)
endfunc

func! Test_drop() abort
  call Fresh(['a', 'b', 'c', '', 'd', 'e'])
  call Type("A;\<Esc>")
  call Type("g.G]c]c-\<CR>")
  call Is(']c and - leave a line alone', Lines(), ['a;', 'b;', 'c', '', 'd;', 'e;'])
  call Type('u')
  call Type("g.G]c-j-[c-\<CR>")
  call Is('and - again does not', Lines(), ['a;', 'b;', 'c', '', 'd;', 'e;'])
  call Type('u')
  call Type("g.jG-gg]c-\<CR>")
  call Is('all left alone is no change', Lines(), ['a;', 'b', 'c', '', 'd', 'e'])
  call Fresh(['wash', 'rinse', 'repeat', 'dry'])
  call Type("I1. \<Esc>")
  call Type("g.Gjj-\<Tab>\<CR>")
  call Is('it stays that way after <Tab>', Lines(), ['1. wash', '2. rinse', 'repeat', '4. dry'])
  call Fresh(['a', 'b', 'c', 'd'])
  call Type("A(\<CR>)\<Esc>")
  call Type("g.G]c]cj-\<CR>")
  call Is('- on any of the lines that one became', Lines(), ['a(', ')', 'b(', ')', 'c', 'd(', ')'])
  %Etc!
  call Is('and it can still be done later', Lines(), ['a(', ')', 'b(', ')', 'c(', ')', 'd(', ')'])
endfunc

func! Test_differ() abort
  call Fresh(['f(a)', 'g(b)', 'h(c)', 'k(d(e))', 'm(f)'])
  call Type("f(ci(x\<Esc>")
  call Type("g.Gn\"a-\<CR>")
  call Is('n goes where the ideas differ', [Lines()[0:2], Lines()[4], Lines()[3]], [['f(x)', 'g(x)', 'h(x)'], 'm(x)', 'k(d(e))'])
endfunc

func! Test_settle() abort
  call Fresh(['wash', 'rinse', 'repeat', 'dry'])
  call Type("I1. \<Esc>")
  let out = execute('call Type("g.G\<Esc>")', '')
  call Is('the prompt names the line to look at', out =~# '\[1 of \d, line 2 \%(settles it\|helps\)\]', 1)
  call Type("g.Gs2\<CR>")
  call Is('s picks the outcome that is right', Lines(), ['1. wash', '2. rinse', '3. repeat', '4. dry'])
  call Type('u')
  call Type("g.Gsx\<CR>")
  call Is('any other key changes nothing', Lines(), ['1. wash', '1. rinse', '1. repeat', '1. dry'])
  call Type('u')
  call Type("g.Gsc\<C-u>7. rinse\<CR>\<Esc>\<Esc>")
  call Is('c is something else', Lines(), ['1. wash', 'rinse', 'repeat', 'dry'])
  call Fresh(['f(a)', 'g(b)', 'k(d(e))', 'm(f)'])
  call Type("f(ci(x\<Esc>")
  call Type("g.Gs2s1\<CR>")
  call Is('it can be asked again', [Lines()[1], Lines()[3]], ['g(x)', 'm(x)'])
  call Fresh(['a', 'a'])
  call Type("A;\<Esc>")
  call Type("g.Gs\<CR>")
  call Is('and does nothing when there is nothing to settle', Lines(), ['a;', 'a;'])
endfunc

func! Test_decline() abort
  let text = ['wash', 'rinse', 'repeat', 'dry']
  let counted = ['1. wash', '2. rinse', '3. repeat', '4. dry']
  call Fresh(text)
  call Type("I1. \<Esc>")
  call Type("g.Gx\<Esc>")
  call Is('x changes nothing yet', Lines(), ['1. wash'] + text[1:])
  call Type("g.G\<CR>")
  call Is('but that idea does not come back', Lines(), counted)
  call Fresh(text)
  call Type("I1. \<Esc>")
  %Etc!
  call Is('not for the same edit elsewhere either', Lines(), counted)
  call Fresh(['cut', 'dry'])
  call Type("I1. \<Esc>")
  %Etc!
  call Is('another edit is another matter', Lines(), ['1. cut', '1. dry'])
  call Fresh(text)
  call Type("I1. \<Esc>")
  let out = ''
  for i in range(50)
    let out = execute('call Type("g.Gx\<Esc>")', '')
    if out =~# 'you turned down' | break | endif
  endfor
  " there was no preview to take that last x
  silent undo
  call Is('until there are none left', [Lines(), out =~# 'you turned down all my ideas'], [['1. wash'] + text[1:], 1])
  %Etc!
  call Is('then it starts all over', Lines(), ['1. wash', '1. rinse', '1. repeat', '1. dry'])
endfunc

func! Test_play() abort
  call Fresh(['f(a, b)', 'g x', 'h(c, d)'])
  call Type("f(lcwctx\<Esc>")
  let out = execute('call Type("g.Gjj   \<BS>  \<CR>")', '')
  call Is('<Space> plays the steps', [out =~# '0 of 2  as it was', out =~# '1 of 2 .* go to', out =~# '2 of 2 .* with "ctx"'], [1, 1, 1])
  call Is('and <CR> still does it all', Lines(), ['f(ctx, b)', 'g x', 'h(ctx, d)'])
  call Type('u')
  let out = execute('call Type("ggg.Gj    \<Esc>")', '')
  call Is('it shows what fails on a line that is skipped', [out =~# '1 of 2 .*fails here', out =~# '2 of 2', Lines()[1]], [1, 0, 'g x'])
  let out = execute('call Type("g.Ggg q\<Esc>")', '')
  call Is('it plays on the example too', out =~# '0 of 2', 1)
  call Fresh(['a', 'b'])
  call Type("A(\<CR>)\<Esc>")
  let out = execute('call Type("g.G  q\<CR>")', '')
  call Is('and when a line becomes several', [out =~# '1 of 1', Lines()], [1, ['a(', ')', 'b(', ')']])
endfunc

func! Test_shell() abort
  let file = tempname()
  for [lines, keys, sed] in [
        \ [['foo(a, b)', '', 'none', 'quux(first, second)'], "0f(ldt,\<Esc>", "s/\\([^,]*/(/"],
        \ [['apple', '   ', '  fig pie'], "I\"\<Esc>A\",\<Esc>", 's/[^[:space:]].*/"&",/'],
        \ [['a, b', 'it''s'], "A'\<Esc>", "s/[^[:space:]].*/&'/"],
        \ [['zip_code', 'first_name'], "cwzipCode: \<C-r>\"\<Esc>", ''],
        \ [['wash', 'rinse', 'dry'], "I1. \<Esc>jI2. \<Esc>", ''],
        \ [['if x', 'if y'], "A:\<CR>  pass\<Esc>", '']]
    call Fresh(lines)
    call Type(keys)
    call Type("g.G\<CR>")
    let commands = filter(split(execute('Etc>q'), "\n"), 'v:val =~# "FILE$"')
    let quoted = "'" . substitute(sed, "'", "'\\\\''", 'g') . "'"
    call Is(':Etc> finds ' . (sed ==# '' ? 'no sed' : sed), [len(commands), commands[0] ==# @q, sed ==# '' || @q ==# 'sed -E ' . quoted . ' FILE'], [1 + (sed !=# ''), 1, 1])
    " they are for a Unix shell, cmd.exe cannot run them
    for command in has('win32') ? [] : commands
      call writefile(lines, file)
      let command = substitute(command, '^n\=vim', escape(shellescape(v:progpath), '\&'), '')
      let out = systemlist(substitute(command, 'FILE$', file, ''))
      call Is('it does what g. did', command =~# '^sed' ? out : readfile(file), Lines())
    endfor
  endfor
  call delete(file)
endfunc

func! Test_correct() abort
  call Fresh(['wash', 'rinse', 'repeat', 'dry'])
  call Type("I1. \<Esc>")
  call Type("g.Gjc\<C-u>2. rinse\<CR>\<CR>")
  call Is('c corrects a line and learns from it', Lines(), ['1. wash', '2. rinse', '3. repeat', '4. dry'])
  %Etc!
  call Is('and remembers', Lines(), ['1. wash', '2. rinse', '3. repeat', '4. dry'])
  call Type('u')
  call Is('it is one change', Lines(), ['1. wash', 'rinse', 'repeat', 'dry'])
  call Type("g.Gjc\<C-u>zzz\<CR>\<Esc>\<CR>")
  call Is('nonsense is refused', Lines(), ['1. wash', '1. rinse', '1. repeat', '1. dry'])
  call Fresh(['name', 'zip_code', 'first_name'])
  call Type("yiwA:\<CR>  \<C-r>0\<Esc>")
  call Type("g.Gjjc\<Esc>c\<C-u>  zipCode\<CR>\<Esc>")
  call Is('<Esc> still leaves everything alone', Lines(), ['name:', '  name', 'zip_code', 'first_name'])
  call Type("g.Gjjc\<C-u>  zipCode\<CR>\<CR>")
  call Is('one line of many', Lines(), ['name:', '  name', 'zip_code:', '  zipCode', 'first_name:', '  firstName'])
  call Fresh(['f(a)', 'g b', 'h(c)', 'k d'])
  call Type("f(ci(x\<Esc>")
  call Type("g.Gjc\<C-u>g x\<CR>\<CR>")
  call Is('or one that did not fit', Lines()[:2], ['f(x)', 'g x', 'h(x)'])
endfunc

func! Test_golf() abort
  call Fresh(['say("hello", 1)'])
  call Type("f\"lxxxxxibye\<Esc>")
  let out = execute('Etc?')
  call Is(':Etc? finds ci"', out =~# "\nci\"bye<Esc> \\+7 keys", 1)
  call Is('and says what it means', out =~# 'replace what is inside the "quotes" with "bye"', 1)
endfunc

" $ETC_TRACE writes the search down and changes nothing about it
func! Test_trace() abort
  let file = tempname()
  let got = []
  try
    for to in ['', file]
      let $ETC_TRACE = to
      call Fresh(['apple', 'fig', 'kiwi'])
      call Type("A;\<Esc>")
      call Type("g.G\<CR>")
      call add(got, [Lines(), b:etc_done.programs])
      if to ==# ''
        call Is('no trace unless asked for', filereadable(file), 0)
      endif
    endfor
  finally
    let $ETC_TRACE = ''
  endtry
  call Is('the same result with a trace', got[1], got[0])
  let t = json_decode(readfile(file)[-1])
  call delete(file)
  call Is('the trace is of that search', [t.before, t.after, t.chosen], ['apple', 'apple;', got[1][1][0].keys])
  call Is('it has the steps that were tried', [len(t.nodes) > 1, len(t.tries) > 0, t.presses >= t.tries[-1][7]], [1, 1, 1])
  call Is('and the programs that work', [index(t.programs, t.chosen) >= 0, !empty(t.exact)], [1, 1])
  call add(s:log, '        search ended by: ' . t.stopped)
endfunc

func! Test_unrelated_edit() abort
  call Fresh(['tpyo', '', '', '', '', 'red', 'green', 'blue'])
  call Type('lxp')
  call Type("6GA,\<Esc>")
  call Type("g.G\<CR>")
  call Is('an unrelated edit elsewhere does not confuse it', Lines()[5:], ['red,', 'green,', 'blue,'])
endfunc

func! Test_pasted_list() abort
  call Fresh(['Colours:', '', 'end'])
  call Type("2Gcc\<C-r>='red'\<CR>\<CR>green\<CR>blue\<CR>mauve\<Esc>")
  call Type("2GI- \<Esc>")
  call Type("g.3j\<CR>")
  call Is('a list just typed in is not an example', Lines(), ['Colours:', '- red', '- green', '- blue', '- mauve', 'end'])
endfunc

func! Test_bulk_before() abort
  call Fresh(['a:x', 'b:x', 'c:x'])
  %s/x/y/
  let &l:undolevels = &l:undolevels
  call Type("1GA!\<Esc>")
  call Type("g.G\<CR>")
  call Is('nor does an earlier :%s', Lines(), ['a:y!', 'b:y!', 'c:y!'])
endfunc

func! Test_narrow() abort
  let columns = &columns
  for &columns in [100, 69]
    call Fresh(['foo(a, b)', 'quux(first, second)', 'none'])
    call Type("f(lcwctx\<Esc>")
    call Is('the prompt says how to go on in ' . &columns . ' columns', execute('call Type("g.G\<Esc>")', '') =~# '\[1 of \d.*\]  <CR> do it  <Esc> no', 1)
  endfor
  let &columns = columns
endfunc

func! Test_joined_lines() abort
  let list = ['name', '  Ada', 'born', '  1815', 'odd', 'work', '  maths', '', 'x']
  let done = ['name: Ada', 'born: 1815', 'odd', 'work: maths', '', 'x']
  call Fresh(list)
  call Type("Js: \<Esc>")
  call Type("g.ip\<CR>")
  call Is('it joins lines like you did', Lines(), done)
  call Type('u')
  call Is('one u takes that back', Lines(), ['name: Ada'] + list[2:])
  call Type("gg\"qg.ip\<CR>")
  call Type('u')
  call Type('2G2@q')
  call Is('and keeps a macro of it', Lines(), ['name: Ada', 'born: 1815', 'odd: work', '  maths', '', 'x'])
  call Fresh(list)
  call Type("Js: \<Esc>")
  let out = execute('call Type("g.ip?q\<CR>")', '')
  call Is('it says so', [out =~# '2 lines, 1 skipped', etc#keys#explain([['J', 'J', 2], ['J', '3gJ', 3]])], [1, [['J  ', 'join it with the line below'], ['3gJ', 'join 3 lines, as they are']]])
  call Fresh(['a', 'b', 'c', 'd', 'e', 'f'])
  call Type('J')
  call Type("jg..\<CR>j.")
  call Is('one line takes the next with it', Lines(), ['a b', 'c d', 'e f'])

  call Fresh(['one', 'two', 'three', 'four', 'five', 'six', 'seven'])
  call Type("A,\<Esc>JA,\<Esc>J")
  call Type("g.G\<CR>")
  call Is('three at a time', Lines(), ['one, two, three', 'four, five, six', 'seven'])
  call Fresh(['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h'])
  call Type('J')
  call Type("g.G]c-\<CR>")
  call Is('- leaves them alone', Lines(), ['a b', 'c', 'd', 'e f', 'g h'])
  call Fresh(['a', '1', 'bb', '2', 'cc', '3'])
  call Type("cwX\<Esc>J")
  call Type("g.Gjc\<C-u>X 2\<CR>\<CR>")
  call Is('c corrects them', Lines(), ['X 1', 'X 2', 'X 3'])
  call Fresh(['a', '1', 'bb', '2', 'cc', '3'])
  call Type("cwX\<Esc>J")
  call Type("g.Gs1\<CR>")
  call Is('and s settles it', [Lines()[0], len(Lines())], ['X 1', 3])
  call Fresh(['a', 'b', 'c', 'd', 'e', 'f'])
  call Type("Ji:\<Esc>")
  let out = execute('call Type("g.G  q\<CR>")', '')
  call Is('it can be played', [out =~# '1 of 2  J  join it', Lines()], [1, ['a: b', 'c: d', 'e: f']])
  call Fresh(['a', 'b', 'c', 'd', 'e', 'f'])
  %Etc!&
  call Is(':Etc& does it elsewhere', Lines(), ['a: b', 'c: d', 'e: f'])
  call Fresh(['a', 'b', 'x', 'y', 'c', 'd'])
  %Etc!& /[ac]/
  call Is('and only where it should', Lines(), ['a: b', 'x', 'y', 'c: d'])
  let out = execute('Etc>')
  call Is('but there is no command for a shell', out =~# 'only works in here', 1)
  call Fresh(['a', 'b'])
  call Type('gJ')
  let out = execute('Etc?')
  call Is(':Etc? knows J', out =~# "\ngJ \\+2 keys", 1)
endfunc

func! Test_complaints() abort
  call Fresh(['a', 'b'])
  let out = execute('Etc!', '')
  call Is('no edit, no guess', [Lines(), out =~# 'make an edit first'], [['a', 'b'], 1])
  call Type('dd')
  let out = execute('%Etc!', '')
  call Is('a line that is gone is no example, and it says so', [Lines(), out =~# 'not from deleting'], [['b'], 1])
  call Fresh(['a', 'b'])
  call Type("Ax\<Esc>")
  setlocal nomodifiable
  let out = execute('%Etc!', '')
  call Is("'nomodifiable' is respected", [Lines(), out =~# 'modifiable'], [['ax', 'b'], 1])
  setlocal modifiable
endfunc

func! Test_odd_text() abort
  call Fresh(["tab\there", "another\tone", 'plain'])
  call Type("0f\<Tab>r,")
  call Type("g.G\<CR>")
  call Is('tabs', Lines(), ['tab,here', 'another,one', 'plain'])
  call Fresh(['café', 'thé', 'crème brûlée'])
  call Type("I«\<Esc>A»\<Esc>")
  call Type("g.G\<CR>")
  call Is('multibyte text', Lines(), ['«café»', '«thé»', '«crème brûlée»'])
endfunc

func! Test_careful_guess() abort
  call Fresh(['x = 1  ', 'y = 2  ', 'z = 3', 'w = 4   '])
  call Type('$xx')
  %Etc!
  call Is('blanks at the end go and nothing else does', Lines(), ['x = 1', 'y = 2', 'z = 3', 'w = 4'])
  call Fresh(['x = 1  ', 'y = 2  ', 'z = 3'])
  call Type('$xx')
  %Etc!
  call Is('also with fewer lines to go by', Lines(), ['x = 1', 'y = 2', 'z = 3'])
  call Fresh(['a = 1;', 'b = 2', 'c = 3;'])
  call Type('$x')
  %Etc!
  call Is('a line without the semicolon keeps its last character', Lines(), ['a = 1', 'b = 2', 'c = 3'])
  call Fresh(['foo(a, b)', 'quux(first, second)', '  g(n + 1, m)', 'bar(x, y)', 'baz(p, q)'])
  call Type("f(lcwctx\<Esc>")
  %Etc!
  call Is('a line that goes wrong counts as much among many', Lines(), ['foo(ctx, b)', 'quux(ctx, second)', '  g(ctx, m)', 'bar(ctx, y)', 'baz(ctx, q)'])
endfunc

func! Test_gdefault() abort
  set gdefault
  try
    call Fresh(['a-b-c', 'd-e-f', 'g-h-i'])
    call Type(":s/-/_/\<CR>")
    call Type("\"qg.j\<CR>")
    call Type('3G@q')
    call Is("with 'gdefault' the macro does what the preview showed", Lines(), ['a_b_c', 'd_e_f', 'g_h_i'])
    let out = execute('Etc>')
    call Is('and the shell is told', out =~# "sed -E 's/-/_/g' FILE" && out =~# 'set gdefault|', 1)
  finally
    set nogdefault
  endtry
endfunc

func! Test_cannot_start() abort
  call Fresh(['a', 'b'])
  call Type("A;\<Esc>")
  let g:etc_progpath = '/nonexistent/vim'
  try
    let out = execute('%Etc!', '')
  finally
    unlet g:etc_progpath
  endtry
  call Is('a Vim that is not there', [Lines(), out =~# 'etc: cannot start /nonexistent/vim'], [['a;', 'b'], 1])
endfunc

func! Test_wrong_encoding() abort
  call Fresh(["caf\xe9 one", "th\xe9 two", 'plain'])
  call Type("A;\<Esc>")
  let out = execute('%Etc!', '')
  call Is('bytes that are not text are left alone', [Lines(), out =~# 'not valid utf-8'], [["caf\xe9 one;", "th\xe9 two", 'plain'], 1])
endfunc

func! Test_line_of_text() abort
  call Fresh(['a', 'b', 'c'])
  call Type("A = line('.')\<Esc>")
  %Etc!
  call Is("line('.') typed as text is text", Lines(), ["a = line('.')", "b = line('.')", "c = line('.')"])
endfunc

func! Test_cancelled_operator() abort
  call Fresh(['apple', 'fig', 'kiwi', '', 'plum', 'pear', '', 'date'])
  call Type("A;\<Esc>")
  " the tests type in Ex mode, where Vim does not say that the mode changed, and
  " all in one go, as in Test_operator()
  if exists('##ModeChanged')
    call Type("g.ip\<CR>5Gg.\<Esc>:doautocmd <nomodeline> ModeChanged no:n\<CR>5G.")
    call Is('. repeats after a g. that was given up', Lines(), ['apple;', 'fig;', 'kiwi;', '', 'plum;', 'pear;', '', 'date'])
  endif
  " a search for a motion is not giving up
  call Fresh(['apple', 'fig', 'kiwi', 'end'])
  call Type("A;\<Esc>")
  call Type("g./end\<CR>\<CR>")
  call Is('g. with a search', Lines(), ['apple;', 'fig;', 'kiwi;', 'end'])
endfunc

func! Test_no_command_line() abort
  " 0.9.5 crashes on any :echo without a terminal when 'cmdheight' is 0
  if !has('nvim-0.10') | return | endif
  call Fresh(['apple', 'fig'])
  set cmdheight=0
  setlocal syntax=etctest
  let g:seen = []
  " the preview sets the syntax of the buffer it shows: look around then
  " ('OptionSet' says nothing while the tests are being loaded)
  augroup test_cmdheight
    autocmd Syntax etctest call add(g:seen, &cmdheight)
  augroup END
  try
    call Type("A;\<Esc>")
    call Type("g.G\<CR>")
    call Is("with 'cmdheight' 0 there is room for the prompt, and it is put back", [g:seen, &cmdheight, Lines()], [[1], 0, ['apple;', 'fig;']])
  finally
    autocmd! test_cmdheight
    set cmdheight=1
    unlet! g:seen
  endtry
endfunc

func! Test_long_line() abort
  let long = join(map(range(6000), '"word" . v:val . ", "'), '')
  call Fresh([long, long, 'short'])
  call Type("A;\<Esc>")
  %Etc!
  " this used to take time, and memory, as the square of the length
  call Is('a long line', [getline(2) ==# long . ';', getline(3)], [1, 'short;'])
endfunc

func! Test_folds() abort
  for fold in ['4,7', '2,3']
    call Fresh(['name', '  Ada', 'born', '  1815', 'work', '  maths', 'died', '  1852', 'tail'])
    setlocal foldmethod=manual foldenable
    call Type("Js: \<Esc>")
    exe fold . 'fold'
    call Type("g.G\<CR>")
    call Is('joining lines takes nothing else from a closed fold, ' . fold, Lines(), ['name: Ada', 'born: 1815', 'work: maths', 'died: 1852', 'tail'])
  endfor
endfunc

func! Test_control_characters() abort
  let [dir, cwd] = [tempname(), getcwd()]
  call mkdir(dir)
  exe 'cd ' . fnameescape(dir)
  try
    let junk = " \r:call mkdir(\"gotcha\")\r"
    call Fresh(['alpha' . junk, 'beta' . junk, 'gamma' . junk])
    call Type('0f D')
    call Type("g.G\<CR>")
    call Is('text is never run as a command', [Lines(), isdirectory(dir . '/gotcha')], [['alpha', 'beta', 'gamma'], 0])
  finally
    exe 'cd ' . fnameescape(cwd)
    call delete(dir, 'rf')
  endtry
endfunc

func! Test_big_buffer() abort
  call Fresh(map(range(1, 20000), '"key" . v:val . " = value" . v:val'))
  call Type("WWC\"\<C-r>\"\"\<Esc>")
  let t = reltime()
  call Type("g.G\<CR>")
  let ms = float2nr(reltimefloat(reltime(t)) * 1000)
  call Is('20000 lines', [getline(1), getline(20000), line('$')], ['key1 = "value1"', 'key20000 = "value20000"', 20000])
  call add(s:log, '        in ' . ms . ' ms')
endfunc

let s:tests = sort(map(filter(split(execute('function /^Test_'), "\n"), 'v:val =~# "Test_"'), 'matchstr(v:val, "Test_\\w\\+")'))
let [s:i, s:n] = empty($ETC_SHARD) ? [0, 1] : map(split($ETC_SHARD, '/'), 'str2nr(v:val)')
for s:k in range(len(s:tests))
  if s:k % s:n != s:i | continue | endif
  try
    call call(s:tests[s:k], [])
  catch
    let s:failed += 1
    call add(s:log, 'FAIL  ' . s:tests[s:k] . ': ' . v:exception . ' at ' . v:throwpoint)
  endtry
endfor
call writefile(s:log, $ETC_OUT)
if s:failed | cquit! | endif
qa!
