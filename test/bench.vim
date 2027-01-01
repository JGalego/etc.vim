" How often is the first guess right?   make bench
"
" For every task in the corpus: show the engine the first 1 (then 2) edited
" lines, let it see the rest unedited, compare what it proposes with the truth.

set nocompatible encoding=utf-8 nomodeline noswapfile undolevels=-1 report=99999 belloff=all autoindent nojoinspaces
exe 'set rtp^=' . fnameescape(expand('<sfile>:p:h:h'))
exe 'source ' . fnameescape(expand('<sfile>:p:h') . '/corpus.vim')

func! Bench() abort
  let out = []
  let budget = str2nr(empty($ETC_BUDGET) ? '2000' : $ETC_BUDGET)
  let [shard, shards] = empty($ETC_SHARD) ? [0, 1] : map(split($ETC_SHARD, '/'), 'str2nr(v:val)')
  for n in empty($ETC_N) ? [1, 2] : [str2nr($ETC_N)]
    let [top, any, total, ms, slow] = [0, 0, 0, 0, 0]
    let at = -1
    for [name, pairs] in g:[empty($ETC_SET) ? 'corpus' : $ETC_SET]
      let at += 1
      if at % shards != shard | continue | endif
      if !empty($ETC_ONLY) && name !~# $ETC_ONLY | continue | endif
      let examples = map(range(n), '[pairs[v:val][0], pairs[v:val][1], 0, v:val + 1]')
      let targets = map(range(n, len(pairs) - 1), '[pairs[v:val][0], v:val + 1]')
      let want = map(filter(range(n, len(pairs) - 1), 'pairs[v:val][0] !=# pairs[v:val][1]'), '[v:val + 1, split(pairs[v:val][1], "\n", 1)]')
      let r = etc#engine#solve(examples, targets, [], {'budget': budget})
      let total += 1
      let ms += r.stats.ms
      let slow = max([slow, r.stats.ms])
      let rank = 0
      for i in range(len(r.choices))
        if r.choices[i].changes ==# want | let rank = i + 1 | break | endif
      endfor
      let top += rank == 1
      let any += rank > 0
      if rank != 1 || !empty($ETC_VERBOSE)
        call add(out, printf('%d ex  %-6s %-26s %4d ms %4d nodes  %s', n, rank ? '#' . rank : 'MISS', name, r.stats.ms, r.stats.expanded,
              \ join(map(r.choices[: max([rank - 1, 0])], 'etc#keys#show(v:val.keys) . " {" . v:val.score . "}"'), '   |   ')))
      endif
    endfor
    call add(out, join(['==', n, top, any, total, ms, slow]))
  endfor
  return out
endfunc

try
  call writefile(Bench(), $ETC_OUT)
catch
  call writefile([v:exception, v:throwpoint], $ETC_OUT)
endtry
qa!
