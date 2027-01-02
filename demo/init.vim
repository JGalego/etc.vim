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
  call s:hi('StatusLine', '#7aa2f7', '#24283b', 'bold')
  call s:hi('TabLineFill', '#c0caf5', '#24283b')
  call s:hi('Caption', '#ffc777', '#24283b', 'bold')
  call s:hi('Keys', '#1a1b26', '#ffc777', 'bold')
  call s:hi('EtcChange', '#d4ffb0', '#33533a', 'bold')
  call s:hi('EtcLearned', '#c0caf5', '#364a82')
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

" Yale Bright Star Catalogue, 5th edition, Hoffleit and Warren 1991: name,
" right ascension, declination, magnitude and colour, the brightest first.
func! s:catalogue(script) abort
  let lines = readfile('stars.csv')
  call delete(a:script)
  return {'syntax': 'vim', 'cursor': 1, 'file': a:script,
        \ 'lines': lines, 'want': map(copy(lines), '"call Star(\"" . substitute(v:val, ",", "\", \"", "") . "\")"'),
        \ 'say': ['Every star you can see, as text', 'You do the first one, Vim does the rest', 'Now it is a script. Run it']}
endfunc

func! s:scenes.stars() abort
  return s:catalogue('build/stars.vim')
endfunc

" What stars left behind, brought to light.
func! s:scenes.sky() abort
  source build/stars.vim
  set laststatus=0 showtabline=0
  nmap <expr> <Space> <SID>announce(' ', "\<Cmd>lua Sky.play()\<CR>")
  return {'syntax': 'OFF', 'cursor': 1, 'nonumber': 1, 'lines': [''], 'ok': {-> luaeval('Sky.lit') == 9096}, 'say': ['', '', '']}
endfunc
lua Sky = dofile('sky.lua')
func! Star(name, data) abort
  call luaeval('Sky.add(_A[1], _A[2])', [a:name, a:data])
endfunc

" The other film {{{1

" The stars scene once more.  This time its g. writes down what the search did,
" and the scenes that follow draw that and nothing else.
func! s:scenes.ask() abort
  let $ETC_TRACE = fnamemodify('build/ask.trace', ':p')
  call delete($ETC_TRACE)
  call delete('build/ask.offered')
  let scene = s:catalogue('build/ask.vim')
  let scene.ok = {-> s:traced(scene.want)}
  let scene.say = ['A list of every star you can see', 'Now do the same to all of them', 'Now run it as a script']
  return scene
endfunc

" Is the text right, and is the trace that of the search whose program the
" preview offered and applied?
func! s:traced(want) abort
  let searches = filereadable($ETC_TRACE) ? readfile($ETC_TRACE) : []
  if len(searches) != 1 || getline(1, '$') !=# a:want
    return 0
  endif
  let trace = json_decode(searches[0])
  let offered = b:etc_done.programs[0].keys
  call writefile([json_encode(offered)], 'build/ask.offered')
  if !s:rivals(trace.ideas)
    call writefile(['the search found no rival ideas: record again on a quieter machine'], 'build/ask.why')
    return 0
  endif
  return trace.chosen ==# offered && trace.after ==# getline(1) && trace.before ==# readfile('stars.csv', '', 1)[0]
endfunc

" The film shows where the ideas part, so on some line one of the others has to
" run and give another text than the first.
func! s:rivals(ideas) abort
  for [j, play] in map(copy(a:ideas[0].plays), {j, play -> [j, play]})
    let want = play[2][-1]
    for idea in a:ideas[1:]
      let got = idea.plays[j][2][-1]
      if want[0] && got[0] && got[1] !=# want[1]
        return 1
      endif
    endfor
  endfor
  return 0
endfunc

" The search that the g. of the ask scene made, drawn in cells like the sky:
" first from inside, then as a reflection under the stars of its script.
func! s:drawn(name) abort
  set laststatus=0 showtabline=0
  lua Other = dofile('other.lua')
  exe 'nmap <expr> <Space> <SID>announce('' '', "\<Cmd>lua Other.' . a:name . '()\<CR>")'
  return {'syntax': 'OFF', 'cursor': 1, 'nonumber': 1, 'lines': [''], 'ok': {-> luaeval('Other.check()')}, 'say': ['', '', '']}
endfunc

func! s:scenes.inside() abort
  return s:drawn('inside')
endfunc

func! s:scenes.rise() abort
  source build/ask.vim
  return s:drawn('rise')
endfunc

" Press {keys} on {line} the way the engine does: [ran, text, column].
func! Replay(keys, line, col) abort
  silent %delete _
  call setline(1, ['x', a:line, 'x'])
  call setreg('0', '') | call setreg('"', '')
  call cursor(2, a:col + 1)
  let g:etc_ok = 0
  try
    exe 'normal! ' . a:keys . ":let g:etc_ok = 1\<CR>"
  catch
    return [0, '', 0]
  endtry
  if !g:etc_ok || line('$') < 3 || getline(1) !=# 'x' || getline('$') !=# 'x'
    return [0, '', 0]
  endif
  return [1, join(getline(2, line('$') - 1), "\n"), col('.') - 1]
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
    let wrong = (has_key(s:now, 'ok') ? s:now.ok() : getline(1, '$') ==# s:now.want) ? '' : ' text'
    let wrong .= (shown ==# s:typed(s:now.name) ? '' : ' keys: ' . shown)
    call writefile([(wrong ==# '' ? 'ok    ' : 'FAIL  ') . s:now.name . wrong], 'build/' . s:now.name . '.log')
  endif
  if a:name ==# 'end' | qall! | endif
  let s:now = s:scenes[a:name]()
  let s:now.name = a:name
  enew!
  if has_key(s:now, 'file') | exe 'silent file' s:now.file | endif
  setlocal undolevels=-1
  call setline(1, s:now.lines)
  setlocal undolevels=1000 nomodified
  let &l:number = !has_key(s:now, 'nonumber')
  exe 'setlocal syntax=' . s:now.syntax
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
  if looking || line('$') < 100 && getline(1, '$') ==# get(s:now, 'want') | let s:now.looked = 1 | endif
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
