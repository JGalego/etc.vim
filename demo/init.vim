" The stage for the tapes.  ":Scene end" checks the text, and the keys shown
" against those in the tape, and writes the verdict to build/.

set nocompatible encoding=utf-8 termguicolors background=dark hidden autoindent expandtab shiftwidth=2
set number numberwidth=4 nowrap laststatus=2 showtabline=2 noruler noshowcmd noshowmode shortmess+=IF
set fillchars=eob:\  belloff=all scrolloff=0 noswapfile nomodeline ttimeoutlen=5
exe 'set rtp^=' . fnameescape(expand('<sfile>:p:h:h'))
runtime plugin/etc.vim
syntax on
au Syntax * syntax sync clear | syntax sync minlines=50

" Colours {{{1
func! s:hi(group, fg, bg, ...) abort
  exe printf('hi %s guifg=%s guibg=%s gui=%s', a:group, a:fg, a:bg, a:0 ? a:1 : 'NONE')
endfunc
func! s:colours() abort
  call s:hi('Normal', '#c0caf5', '#1a1b26')
  call s:hi('LineNr', '#3b4261', 'NONE')
  call s:hi('CursorLine', 'NONE', '#24283b')
  call s:hi('CursorLineNr', '#737aa2', '#24283b')
  call s:hi('MsgArea', '#c0caf5', '#1a1b26')
  call s:hi('Comment', '#7a88cf', 'NONE')
  call s:hi('Statement', '#bb9af7', 'NONE')
  call s:hi('Identifier', '#7dcfff', 'NONE')
  call s:hi('Function', '#7aa2f7', 'NONE')
  call s:hi('Constant', '#ff9e64', 'NONE')
  call s:hi('String', '#9ece6a', 'NONE')
  call s:hi('Type', '#2ac3de', 'NONE')
  call s:hi('PreProc', '#7dcfff', 'NONE')
  call s:hi('Special', '#89ddff', 'NONE')
  call s:hi('Error', '#c0caf5', 'NONE')
  call s:hi('MoreMsg', '#565f89', 'NONE')
  call s:hi('Question', '#565f89', 'NONE')
  call s:hi('basicLineNumber', '#ffc777', 'NONE')
  call s:hi('StatusLine', '#7aa2f7', '#24283b', 'bold')
  call s:hi('TabLineFill', '#c0caf5', '#24283b')
  call s:hi('Caption', '#ffc777', '#24283b', 'bold')
  call s:hi('Keys', '#1a1b26', '#ffc777', 'bold')
  call s:hi('EtcChange', '#d4ffb0', '#33533a', 'bold')
  call s:hi('EtcLearned', '#c0caf5', '#364a82')
  let i = 0
  for c in ['#ff757f', '#ff966c', '#ffc777', '#c3e88d', '#4fd6be', '#65bcff', '#c099ff']
    let i += 1
    call s:hi('Logo' . i, c, 'NONE')
  endfor
  call s:hi('Tagline', '#c0caf5', 'NONE', 'bold')
endfunc
call s:colours()

" The scenes {{{1
let s:scenes = {}

let s:names = ['first_name', 'last_name', 'email', 'birthday', 'shipping_address']
func! s:words(name) abort
  return map(split(a:name, '_'), 'substitute(v:val, ".", "\\u&", "")')
endfunc

func! s:scenes.init() abort
  let names = split('first_name last_name email phone birthday street city postcode country language currency')
  let head = ['class Customer:', '', '    def __init__(self, ' . join(names[:4], ', ') . ',',
        \ '                 ' . join(names[5:], ', ') . '):']
  return {'syntax': 'python', 'cursor': 5,
        \ 'lines': head + map(copy(names), '"        " . v:val'),
        \ 'want':  head + map(copy(names), '"        self." . v:val . " = " . v:val'),
        \ 'say': ['You do the first one', 'Vim does the rest', 'Vim does the rest']}
endfunc

func! s:scenes.block() abort
  let want = []
  for name in s:names
    let camel = substitute(join(s:words(name), ''), '.', '\l&', '')
    let want += ['  // ' . join(s:words(name), ' '), '  get ' . camel . '() {', '    return this.row.' . name, '  }']
  endfor
  return {'syntax': 'javascript', 'cursor': 2,
        \ 'lines': ['class Customer {'] + map(copy(s:names), '"  " . v:val') + ['}'],
        \ 'want':  ['class Customer {'] + want + ['}'],
        \ 'say': ['Type it out by hand, once', 'One line in, four lines out, three spellings', 'From a single example']}
endfunc

func! s:scenes.basic() abort
  let lines = ['PRINT "WHICH EDITOR DO YOU USE"', 'INPUT E$', 'IF E$ = "VIM" THEN GOTO 120', 'IF E$ = "VI" THEN GOTO 120',
        \ 'IF E$ = "EMACS" THEN GOTO 90', 'PRINT "NEVER HEARD OF IT"', 'PRINT "TRY AGAIN"', 'GOTO 10',
        \ 'PRINT "A FINE OPERATING SYSTEM"', 'PRINT "BUT WHICH EDITOR"', 'GOTO 20', 'PRINT "WELCOME HOME"', 'END']
  return {'syntax': 'basic', 'cursor': 1, 'nonumber': 1,
        \ 'lines': lines, 'want': map(copy(lines), '(v:key + 1) * 10 . " " . v:val'),
        \ 'say': ['Two examples say more than one', 'It counts', 'It counts']}
endfunc

func! s:scenes.big() abort
  let first = split('ada alan grace edsger barbara donald radia dennis ken margaret john frances niklaus adele brian lynn tony jean guido karen')
  let last = split('lovelace turing hopper dijkstra liskov knuth perlman ritchie thompson hamilton mccarthy allen wirth goldberg kernighan conway hoare bartik rossum jones moore stroustrup cerf torvalds stallman')
  let host = map(range(20), '"host" . (v:val + 1) . ".example.com"')
  let [lines, want] = [[], []]
  for i in range(10000)
    let name = first[i % 20]
    let mail = name . '.' . last[(i / 20 + i) % 25] . '@' . host[(i / 500 + i) % 20]
    call add(lines, mail)
    call add(want, '{ name: "' . name . '", email: "' . mail . '" },')
  endfor
  return {'syntax': 'javascript', 'cursor': 1, 'lines': lines, 'want': want,
        \ 'say': ['10,000 lines. One edit', '9,999 lines. One macro', 'One u would take it all back']}
endfunc

func! s:scenes.golf() abort
  return {'syntax': 'javascript', 'cursor': 1, 'nonumber': 1,
        \ 'lines': ['toast("something went wrong", 3)'], 'want': ['toast("oops", 3)'],
        \ 'say': ['The long way round', '', '29 keys. What is par?']}
endfunc

let s:font = [
      \ '        ##                  ',
      \ '        ##                  ',
      \ ' ####  ######  #####        ',
      \ '##  ##  ##    ##            ',
      \ '######  ##    ##            ',
      \ '##      ##    ##       ##   ',
      \ ' #####   ###   #####   ##   ']
let s:junk = [
      \ ['emit("', '");'], ['ctx.fillText("', '", 0, y++);'], ['puts("', '")'], ['if (!done) write(fd, "', '", n);'],
      \ ['x = "', '" . x'], ['echo "', '" >> out'], ['log.debug("', '", self)'], ['std::cout << "', '" << std::endl;'],
      \ ['p "', '" if $DEBUG'], ['return render(row, "', '", null);'], ['s += "', '";'], ['fmt.Println("', '", err)'],
      \ ['mov dx, "', '"'], ['yield from pad("', '", width=80)'], ['(princ "', '")'], ['$out[] = "', '";'],
      \ ['await page.type("', '");'], ['printf("', '", i);'], ['let s:row = "', '" | redraw'], ['cat <<< "', '" | lolcat']]

func! s:scenes.logo() abort
  let cols = &columns
  let art = map(copy(s:font), 'substitute(substitute(v:val, " ", "  ", "g"), "#", "██", "g")')
  let art = map(art, 'repeat(" ", (cols - strdisplaywidth(v:val)) / 2 + 3) . v:val')
  let text = 'you do the first one, Vim does the rest'
  let rows = repeat([repeat(' ', 70)], 5) + art + [repeat(' ', 70), repeat(' ', (cols - len(text)) / 2) . text] + repeat([repeat(' ', 70)], 5)
  return {'syntax': 'c', 'cursor': 8, 'nonumber': 1, 'logo': 1,
        \ 'lines': map(copy(rows), 's:junk[v:key][0] . v:val . s:junk[v:key][1]'), 'want': rows,
        \ 'say': ['There is something in this mess', ' ', ' ']}
endfunc

" Direction {{{1
let s:now = {}

func! s:typed(name) abort
  let [keys, on] = ['', 0]
  for l in readfile(a:name . '.tape')
    if l =~# 'Scene end' | break | endif
    let on = on || l ==# 'Show'
    if !on | continue | endif
    let keys .= l ==# 'Enter' ? '<CR>' : l ==# 'Escape' ? '<Esc>' : l =~# '^Ctrl+' ? '<C-' . l[5] . '>'
          \ : matchstr(l, '^Type\S* \(["'']\)\zs.*\ze\1$')
  endfor
  return keys
endfunc

func! Scene(name) abort
  if !empty(s:now)
    call mkdir('build', 'p')
    let shown = substitute(luaeval('table.concat(Keys)'), ':Scene end<CR>$', '', '')
    let wrong = (getline(1, '$') ==# s:now.want ? '' : ' text') . (shown ==# s:typed(s:now.name) ? '' : ' keys: ' . shown)
    call writefile([(wrong ==# '' ? 'ok    ' : 'FAIL  ') . s:now.name . wrong], 'build/' . s:now.name . '.log')
  endif
  if a:name ==# 'end' | qall! | endif
  let s:now = s:scenes[a:name]()
  let s:now.name = a:name
  enew!
  setlocal undolevels=-1
  call setline(1, s:now.lines)
  setlocal undolevels=1000 nomodified
  let &l:number = !has_key(s:now, 'nonumber')
  exe 'setlocal syntax=' . s:now.syntax
  if has_key(s:now, 'logo')
    for i in range(1, 7)
      exe printf('syn match Logo%d /^\%%%dl[ █]\+$/', i, i + 5)
    endfor
    syn match Tagline /^ *you do the first one.*rest$/
  endif
  let &l:statusline = ' '
  call cursor(s:now.cursor, 1)
  normal! ^
  lua Keys = {}
  echo ''
  redraw!
endfunc
command! -nargs=1 Scene silent call Scene(<q-args>)

func! Caption() abort
  if empty(s:now) | return '' | endif
  let looking = &buftype ==# 'nofile'
  if looking || line('$') < 100 && getline(1, '$') ==# s:now.want | let s:now.looked = 1 | endif
  let say = s:now.say[looking ? 1 : has_key(s:now, 'looked') ? 2 : 0]
  let keys = luaeval('Tail(30)')
  return '%#Caption#  ' . say . '%#TabLineFill#%=' . (keys ==# '' ? '' : '%#Keys# ' . substitute(keys, '%', '%%', 'g') . ' ')
endfunc
set tabline=%!Caption()

nmap <expr> g. <SID>announce('g.', "\<Plug>(etc)")
nnoremap <expr> gg <SID>announce('gg', 'gg')
func! s:announce(keys, rhs) abort
  call luaeval('Press(_A)', a:keys)
  return a:rhs
endfunc

lua << EOL
Keys = {}
local last = 0
function Press(k)
  last = vim.loop.hrtime()
  table.insert(Keys, k)
  vim.schedule(function() vim.cmd('redrawtabline') end)
end
function Tail(width)
  local tail = ''
  for i = #Keys, 1, -1 do
    if #tail + #Keys[i] > width then break end
    tail = Keys[i] .. tail
  end
  return tail
end
-- Vim's own keys ("dl" after "x", text after CTRL-R) arrive at once, typed ones
-- do not.  Except g@, which can hold up the motion.
vim.on_key(function(key)
  local now = vim.loop.hrtime()
  local typed = now - last > 2e6
  last = now
  if key == '@' then
    if Keys[#Keys] == 'g' then table.remove(Keys) end
    last = 0
  end
  if not typed or key == '@' or key == 'z' or key == '^' then return end
  local k = vim.fn.keytrans(key)
  if k == '' or k:find('Plug') or k:find('Cmd') or k:find('^<[%w-]*>.') then return end
  Press(({ ['<Space>'] = ' ', ['<lt>'] = '<' })[k] or k)
end)
EOL
