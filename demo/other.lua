-- The other film: the search behind the g. of the ask scene, drawn from
-- build/ask.trace in the cells of the terminal, as sky.lua draws.  check() has
-- this Vim press the keys on screen again.  See init.vim and splice.lua.
local M = { slow = 4 } -- see inside.tape and rise.tape
local floor, ceil, max, min, exp, log, sin, cos, pi =
  math.floor, math.ceil, math.max, math.min, math.exp, math.log, math.sin, math.cos, math.pi

local function rgb(hex)
  return { tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255 }
end
local c = { back = rgb('1a1b26'), ink = rgb('c0caf5'), bar = rgb('24283b'), gold = rgb('ffc777'), line = rgb('3b4261'),
  faint = rgb('565f89'), star = rgb('8f9bd0'), purple = rgb('bb9af7'), cyan = rgb('7dcfff'), green = rgb('9ece6a'),
  orange = rgb('ff9e64'), red = rgb('ff6a5e'), change = rgb('d4ffb0'), changed = rgb('33533a'), differs = rgb('6b2c3a') }

-- 3 by 6 pixels, the last row for what hangs below the line
local font = {
  a = '063570', b = '465560', c = '034430', d = '135530', e = '035630', f = '127220', g = '035712', h = '465550',
  i = '202220', j = '101152', k = '456650', l = '622270', m = '077550', n = '065550', o = '025520', p = '065564',
  q = '035531', r = '034440', s = '036360', t = '272230', u = '055530', v = '055720', w = '055770', x = '052250',
  y = '055316', z = '073670',
  A = '257550', B = '656560', C = '344430', D = '655560', E = '746470', F = '746440', G = '345530', H = '557550',
  I = '722270', J = '111520', K = '556550', L = '444470', M = '577550', N = '655550', O = '255520', P = '656440',
  Q = '255730', R = '656550', S = '342160', T = '722220', U = '555570', V = '555520', W = '557750', X = '552550',
  Y = '552220', Z = '712470',
  ['0'] = '755570', ['1'] = '262270', ['2'] = '717470', ['3'] = '717170', ['4'] = '557110', ['5'] = '747170',
  ['6'] = '747570', ['7'] = '711110', ['8'] = '757570', ['9'] = '757170',
  ['!'] = '222020', ['"'] = '550000', ['#'] = '575750', ['$'] = '362360', ['%'] = '512450', ['&'] = '252530',
  ["'"] = '220000', ['('] = '122210', [')'] = '422240', ['*'] = '052500', ['+'] = '027200', [','] = '000240',
  ['-'] = '007000', ['.'] = '000020', ['/'] = '112440', [':'] = '020200', [';'] = '020240', ['<'] = '124210',
  ['='] = '070700', ['>'] = '421240', ['?'] = '612020', ['@'] = '257430', ['['] = '644460', ['\\'] = '442110',
  [']'] = '311130', ['^'] = '250000', ['_'] = '000070', ['`'] = '420000', ['{'] = '326230', ['|'] = '222220',
  ['}'] = '623260', ['~'] = '063000',
}
local dots = {}
for ch, rows in pairs(font) do
  local list = {}
  for row = 0, 5 do
    local bits = tonumber(rows:sub(row + 1, row + 1))
    for col = 0, 2 do
      if floor(bits / 2 ^ (2 - col)) % 2 == 1 then list[#list + 1] = { col, row } end
    end
  end
  dots[ch] = list
end

local function smooth(t, a, b)
  t = max(0, min(1, (t - a) / (b - a)))
  return t * t * (3 - 2 * t)
end
local function lerp(a, b, u) return a + (b - a) * u end
local function mix(a, b, u) return { lerp(a[1], b[1], u), lerp(a[2], b[2], u), lerp(a[3], b[3], u) } end
local function show(keys) return vim.fn['etc#keys#show'](keys) end

-- The canvas {{{1
local W, H, R, G, B, tty, shown

local function paint(x, y, col, a)
  if a <= 0 or x < 0 or y < 0 or x >= W or y >= H then return end
  if a > 1 then a = 1 end
  local i = y * W + x
  R[i], G[i], B[i] = R[i] + (col[1] - R[i]) * a, G[i] + (col[2] - G[i]) * a, B[i] + (col[3] - B[i]) * a
end

local function light(x, y, col, a)
  if a <= 0 or x < 0 or y < 0 or x >= W or y >= H then return end
  if a > 1 then a = 1 end
  local i = y * W + x
  R[i], G[i], B[i] = 1 - (1 - R[i]) * (1 - col[1] * a), 1 - (1 - G[i]) * (1 - col[2] * a), 1 - (1 - B[i]) * (1 - col[3] * a)
end

local function rect(x, y, w, h, col, a)
  for j = max(0, y), min(H, y + h) - 1 do
    for i = max(0, x), min(W, x + w) - 1 do paint(i, j, col, a or 1) end
  end
end

-- a rectangle that need not fall on whole cells
local function area(x0, y0, x1, y1, col, a)
  for j = floor(y0), ceil(y1) - 1 do
    local high = min(y1, j + 1) - max(y0, j)
    for i = floor(x0), ceil(x1) - 1 do
      paint(i, j, col, a * high * (min(x1, i + 1) - max(x0, i)))
    end
  end
end

local function soft(x, y, col, a)
  local x0, y0 = floor(x), floor(y)
  local u, v = x - x0, y - y0
  light(x0, y0, col, a * (1 - u) * (1 - v)) light(x0 + 1, y0, col, a * u * (1 - v))
  light(x0, y0 + 1, col, a * (1 - u) * v) light(x0 + 1, y0 + 1, col, a * u * v)
end

local function glow(x, y, col, a, size)
  if a <= .004 then return end
  for j = floor(y - 3 * size), floor(y + 3 * size) + 1 do
    for i = floor(x - 3 * size), floor(x + 3 * size) + 1 do
      local fall = exp(-((i - x) ^ 2 + (j - y) ^ 2) / (2 * size * size))
      if fall > .02 then light(i, j, col, a * fall) end
    end
  end
end

local function stroke(x1, y1, x2, y2, col, a)
  if a <= .004 then return end
  local long = ((x2 - x1) ^ 2 + (y2 - y1) ^ 2) ^ .5
  for d = 0, long do
    local u = long > 0 and d / long or 0
    soft(x1 + (x2 - x1) * u, y1 + (y2 - y1) * u, col, a)
  end
end

local function glyph(x, y, ch, col, a)
  for _, d in ipairs(dots[ch] or {}) do paint(x + d[1], y + d[2], col, a) end
end

local function text(x, y, str, col, a)
  for k = 1, #str do glyph(x + (k - 1) * 4, y, str:sub(k, k), col, a or 1) end
end

local function clear()
  for i = 0, W * H - 1 do R[i], G[i], B[i] = c.back[1], c.back[2], c.back[3] end
end

local function flush()
  local out, pen = {}, nil
  local step = H % 37 == 0 and 1 or 37
  for k = 0, H - 1 do
    -- no edge shows in a frame caught half painted
    local y, at = k * step % H, nil
    for x = 0, W - 1 do
      local i = y * W + x
      local r, g, b = floor(R[i] * 255 + .5), floor(G[i] * 255 + .5), floor(B[i] * 255 + .5)
      local key = r * 65536 + g * 256 + b
      if shown[i] ~= key then
        if at ~= x then out[#out + 1] = ('\27[%d;%dH'):format(y + 1, x + 1) end
        if pen ~= key then out[#out + 1] = ('\27[48;2;%d;%d;%dm'):format(r, g, b) end
        out[#out + 1] = ' '
        shown[i], pen, at = key, key, x + 1
      end
    end
  end
  assert(tty:write(table.concat(out)) and tty:flush())
end

-- Lines of text {{{1

-- coloured much as the first Vim colours them
local function colours(str)
  local out = {}
  for i = 1, #str do out[i] = c.ink end
  local function all(pattern, col)
    for from, to in str:gmatch('()' .. pattern .. '()') do
      for i = from, to - 1 do out[i] = col end
    end
  end
  all('%d+', c.orange)
  all('"[^"]*"?', c.green)
  if str:find('^call') then all('^call', c.purple) all('Star', c.cyan) end
  return out
end

-- the first and last byte of {new} that are not as in {old}
local function differs(old, new)
  if old == new then return 0, -1 end
  local p, q = 0, 0
  while p < #old and p < #new and old:byte(p + 1) == new:byte(p + 1) do p = p + 1 end
  while q < #old - p and q < #new - p and old:byte(#old - q) == new:byte(#new - q) do q = q + 1 end
  return p + 1, max(p + 1, #new - q)
end

-- {str} from byte {from} on in {room} characters, with the cursor on byte
-- {o.col}, and what is not as in {o.old} marked.  Marks what it cuts off, like
-- Vim with 'nowrap'.
local function row(x, y, str, room, from, o)
  local tints, a = colours(str), o.a or 1
  local lo, hi = differs(o.old or str, str)
  for k = 1, min(#str - from + (o.col == #str and 1 or 0), room) do
    local i = from + k
    local ch, fg, bg = str:sub(i, i), o.plain or tints[i], nil
    if i >= lo and i <= hi then fg, bg = o.mark == c.differs and c.ink or c.change, o.mark or c.changed end
    if k == 1 and from > 0 then ch, fg = '<', c.faint end
    if k == room and #str > from + room and not o.wraps then ch, fg = '>', c.faint end
    local left = x + (k - 1) * 4
    if bg then rect(left, y - 1, 4, 8, bg, a) end
    if o.col == i - 1 then rect(left, y - 1, 4, 8, c.ink, a) fg = c.back end
    glyph(left, y, ch, fg, a)
  end
end

local function scrolled(col, room) return col and max(0, col - room + 5) or 0 end

-- The trace {{{1
local N, tries, goals, ideas, trace, offered

local function layout()
  local function leaves(n)
    n.leaves = #n.kids == 0 and 1 or 0
    for _, k in ipairs(n.kids) do n.leaves = n.leaves + leaves(N[k]) end
    return n.leaves
  end
  leaves(N[1])
  local deepest = 1
  local function place(n, from, to, depth)
    n.depth, n.angle, deepest = depth, (from + to) / 2, max(deepest, depth)
    local at = from
    for _, k in ipairs(n.kids) do
      local span = (to - from) * N[k].leaves / n.leaves
      place(N[k], at, at + span, depth + 1)
      at = at + span
    end
  end
  place(N[1], -pi / 2, 3 * pi / 2, 0)
  for i, n in ipairs(N) do
    local sibling = 0
    for k, j in ipairs(n.parent and N[n.parent].kids or {}) do
      if j == i then sibling = k end
    end
    local far = (n.depth / deepest) ^ .7 + (n.depth > 0 and (sibling % 3 - 1) * .045 or 0)
    n.x, n.y = W / 2 + cos(n.angle) * far * 103, 70 + sin(n.angle) * far * 51
  end
end

local function load(path)
  local first = assert(io.open(path)):read('*l')
  trace = vim.json.decode(first)
  offered = vim.json.decode(assert(io.open('build/ask.offered')):read('*l'))
  N, tries, goals, ideas = {}, {}, {}, trace.ideas
  for i, n in ipairs(trace.nodes) do
    N[i] = { parent = n[1] >= 0 and n[1] + 1 or nil, h = n[3], keys = n[4], text = n[5], col = n[6], beeped = n[8] > 0, kids = {}, born = 0, tried = 0 }
    local up = N[i].parent
    N[i].path = up and N[up].path .. N[i].keys or ''
    if up then table.insert(N[up].kids, i) end
  end
  M.deepest_h = 1
  for _, n in ipairs(N) do M.deepest_h = max(M.deepest_h, n.h) end
  for k, t in ipairs(trace.tries) do
    local try = { node = t[1] + 1, keys = t[2], first = t[3] + 1, n = t[4], ran = t[5] == 1, text = t[6], col = t[7], presses = t[8] }
    tries[k] = try
    N[try.node].tried, N[try.node].last = N[try.node].tried + 1, k
    for j = try.first, try.first + try.n - 1 do N[j].born = k end
  end
  local exact = {}
  for _, id in ipairs(trace.exact) do exact[id + 1] = true end
  for _, g in ipairs(trace.goals) do
    local i, at = g[1] + 1, g[2]
    if exact[i] then
      goals[#goals + 1] = { node = i, at = at }
      while i do
        N[i].gold = min(N[i].gold or at, at)
        i = N[i].parent
      end
    end
  end
  layout()
  -- the best idea is the one on offer
  assert(ideas[1].keys == trace.chosen and trace.chosen == offered, 'the trace is of another search')
  for _, idea in ipairs(ideas) do
    for _, g in ipairs(goals) do
      if N[g.node].path == idea.keys then idea.node = g.node end
    end
  end
  assert(ideas[1].node, 'the program on offer has no path in the tree')
end

local function bright(n) return 1 - .82 * n.h / M.deepest_h end

-- a state as a point of light
local function point(n, a, gold, grown)
  local b = bright(n)
  local col = gold and c.gold or n.beeped and c.red or mix(c.star, c.ink, b)
  local strength = a * (gold and 1 or n.beeped and b * .6 or .25 + .75 * b)
  glow(n.x, n.y, col, strength * (gold and .55 or .35), (gold and 1.4 or .45 + .45 * b) * (grown or 1))
  soft(n.x, n.y, col, strength)
end

-- The stage {{{1

local function stage(caption, keys, a)
  rect(0, 2, W, 7, c.bar, a)
  text(6, 3, caption, c.gold, a)
  if keys and keys ~= '' then
    local room = floor((W - 22 - #caption * 4) / 4)
    if #keys > room then keys = keys:sub(-room) end
    rect(W - #keys * 4 - 5, 2, #keys * 4 + 5, 7, c.gold, a)
    text(W - #keys * 4 - 2, 3, keys, c.back, a)
  end
end

-- Inside the second Vim {{{1

local at = { split = 1.6, again = 4.8, sky = 8.4, gold = 15.4, worlds = 17.4, part = 20.6, climb = 25.6, length = 27.4 }
local captions = { { 0, 'This is a hidden copy of Vim' }, { at.split, 'First it tries a few keys' },
  { at.again, 'Then more keys on each result' }, { at.sky, 'Every dot is one attempt' },
  { at.gold, 'These ones got your line right' }, { at.worlds, 'Now try them on other lines' }, { at.part + 1.9, 'Only one gets this name right' } }

local copies, rows, tree

-- one copy of the line for each step tried from where it all starts
local function split()
  copies = {}
  for _, t in ipairs(tries) do
    if t.node == 1 and t.n > 0 then
      for j = t.first, t.first + t.n - 1 do copies[#copies + 1] = { node = j, keys = N[j].keys, text = N[j].text, col = N[j].col, ran = true } end
    elseif t.node == 1 then
      copies[#copies + 1] = { keys = t.keys, text = t.text, col = t.col, ran = t.ran, dead = true }
    end
  end
  local columns = ceil(#copies / 14)
  local per = ceil(#copies / columns)
  local pitch = min(9, floor(112 / per))
  local top = 14 + floor((112 - per * pitch) / 2)
  local wide = floor(W / columns)
  for i, copy in ipairs(copies) do
    local column = floor((i - 1) / per)
    copy.left = column * wide + 3
    copy.labels = columns == 1 and 19 or 9
    copy.x = copy.left + copy.labels * 4 + 4
    copy.y = top + ((i - 1) % per) * pitch + 1
    copy.room = floor((column * wide + wide - copy.x - 2) / 4)
    if copy.node then N[copy.node].copy = copy end
  end
end

-- Where each state sits while the copies split again: a column for each step
-- taken, a row for each way that goes on.
local function grow()
  tree = { rows = 0, deepest = 1 }
  local function place(i, depth)
    local n = N[i]
    n.column, tree.deepest = depth, max(tree.deepest, depth)
    for k, kid in ipairs(n.kids) do
      place(kid, depth + 1)
      if k == 1 then n.line = N[kid].line end
    end
    if #n.kids == 0 then n.line, tree.rows = tree.rows, tree.rows + 1 end
  end
  N[1].column = 0
  for _, copy in ipairs(copies) do
    if copy.node then
      place(copy.node, 1)
    else
      copy.line, tree.rows = tree.rows, tree.rows + 1
    end
  end
  N[1].line = floor(tree.rows / 2)
end

local function original()
  local str = N[1].text
  return floor((W - #str * 4) / 2), 62, str
end

local function label(copy)
  local keys = show(copy.keys)
  if #keys > copy.labels then keys = keys:sub(1, copy.labels - 2) .. '..' end
  return keys
end

local function draw_split(t)
  local x0, y0, before = original()
  local gone = smooth(t, at.split + .2, at.split + .8)
  if gone < 1 then
    local a = (1 - gone) * smooth(t, .25, .6)
    row(x0, y0, before, #before, 0, { col = N[1].col, a = a })
    text(x0 - 8, y0, '1', c.line, a)
  end
  if t < at.split then return end
  for i, copy in ipairs(copies) do
    local from = at.split + 1.8 * (i - 1) / #copies
    local u = smooth(t, from, from + .4)
    if u > 0 then
      local a = (copy.dead or not copy.ran) and lerp(1, .38, smooth(t, from + .6, from + 1)) or 1
      local x, y = floor(lerp(x0, copy.x, u) + .5), floor(lerp(y0, copy.y, u) + .5)
      if copy.ran then
        row(x, y, copy.text, copy.room, scrolled(copy.col, copy.room), { col = copy.col, old = before, a = a })
      else
        text(x, y, 'beep', c.red, a)
      end
      text(copy.left, copy.y, label(copy), c.gold, a * smooth(t, from + .25, from + .5))
    end
  end
end

-- the copies split again, and we step back until each is a single point, which
-- then takes its place in the sky
local function draw_again(t)
  local e = smooth(t, at.again, at.sky - 1)
  local home = smooth(t, at.sky - 1, at.sky - .05)
  local _, _, before = original()
  local column, wide = 170, tree.deepest * 170 + 140
  local sx, sy = exp(e * log((W - 16) / wide)), exp(e * log(114 / (tree.rows * 8)))
  local away = (1 - sx) / (1 - (W - 16) / wide)
  local focus_x = lerp(column * .36, (tree.deepest - 1) * column / 2, away)
  local focus_y = lerp(copies[1].line * 8 + 40, tree.rows * 4, away)
  local function camera(depth, line)
    return W / 2 + ((depth - 1) * column - focus_x) * sx, 70 + (line * 8 - focus_y) * sy
  end
  local blend = smooth(e, 0, .3)
  local function born(n)
    if n.column == 1 then return 1, 1 end
    local begin = max(0, n.column - 2) * .1 + .03
    return smooth(e, begin, begin + .3), smooth(e, begin, begin + .05)
  end
  local pos = {}
  for i, n in ipairs(N) do
    local x, y = camera(n.column, n.line)
    if n.column == 1 then
      local from_x, from_y = n.copy.x + n.copy.room * 2, n.copy.y + 3
      x, y = lerp(from_x, x, blend), lerp(from_y, y, blend)
    elseif n.column > 1 then
      local q = born(n)
      local up = pos[n.parent]
      x, y = lerp(up[1] + 60 * sy, x, q), lerp(up[2], y, q)
    end
    pos[i] = { x, y }
  end
  local words = smooth(sy, .09, .3)
  local room = copies[1].room
  for i = 2, #N do
    local n = N[i]
    local q, a = born(n)
    local up = pos[n.parent]
    if a > 0 then
      local reach = room * 2 * sy
      local x1, y1 = lerp(up[1] + (n.parent > 1 and reach or 0), N[n.parent].x, home), lerp(up[2], N[n.parent].y, home)
      local x2, y2 = lerp(pos[i][1] - reach, n.x, home), lerp(pos[i][2], n.y, home)
      stroke(x1, y1, x2, y2, c.star, a * lerp(.07 * (n.column > 1 and q or blend), .17, home))
    end
  end
  for i, n in ipairs(N) do
    local _, a = born(n)
    if i == 1 then a = smooth(e, .5, .9) end
    local x, y = lerp(pos[i][1], n.x, home), lerp(pos[i][2], n.y, home)
    if a > 0 and words > 0 and i > 1 then
      local size = n.copy and n.copy.room or room
      local from = scrolled(n.col, size)
      local str = n.text:sub(from + 1, from + size)
      local tints, lo, hi = colours(n.text), differs(before, n.text)
      local left, top = x - #str * 2 * sy, y - 3 * sy
      for k = 1, #str do
        local col = (from + k >= lo and from + k <= hi) and c.change or tints[from + k]
        for _, d in ipairs(dots[str:sub(k, k)] or {}) do
          local dx, dy = left + ((k - 1) * 4 + d[1]) * sy, top + d[2] * sy
          area(dx, dy, dx + sy, dy + sy, col, a * words)
        end
      end
    end
    if a > 0 and words < 1 then
      local sky_x, sky_y = n.x, n.y
      n.x, n.y = x, y
      if home > .5 then point(n, a * (1 - words)) else soft(x, y, mix(c.star, c.ink, bright(n)), a * (1 - words)) end
      n.x, n.y = sky_x, sky_y
    end
  end
  local a = 1 - smooth(e, 0, .15)
  for _, copy in ipairs(copies) do
    if a > 0 then
      if copy.dead then
        if copy.ran then row(copy.x, copy.y, copy.text, copy.room, scrolled(copy.col, copy.room), { col = copy.col, old = before, a = .38 * a })
        else text(copy.x, copy.y, 'beep', c.red, .38 * a) end
      end
      text(copy.left, copy.y, label(copy), c.gold, a * (copy.dead and .38 or 1))
    end
  end
end

-- when try {k} happened on screen
local function when(k) return at.sky + .5 + 5.9 * (k / max(1, #tries)) ^ (1 / 1.7) end
local function tried_by(t) return floor(#tries * max(0, min(1, (t - at.sky - .5) / 5.9)) ^ 1.7 + 1e-6) end

local function draw_sky(t, a)
  local k = tried_by(t)
  local ghost = 1 - smooth(t, at.sky, at.sky + .45)
  local hush = 1 - .65 * smooth(t, at.gold, at.gold + .5)
  local lit = 0
  -- edges first, so that the points stay on top
  for i = 2, #N do
    local n, up = N[i], N[N[i].parent]
    local on = n.born <= k and 1 or 0
    local gold = n.gold and n.gold <= k
    stroke(up.x, up.y, n.x, n.y, gold and c.gold or c.star, a * (gold and .55 + .25 * smooth(t, at.gold, at.gold + .5) or .17 * max(ghost, on * hush)))
  end
  for _, n in ipairs(N) do
    local on = n.born <= k
    local gold = n.gold and n.gold <= k
    if on then lit = lit + 1 end
    local strength = on and 1 or 0
    -- a state that was looked into and led nowhere goes dark
    if n.tried > 0 and #n.kids == 0 and n.last <= k then strength = strength * lerp(1, .3, smooth(t, when(n.last), when(n.last) + .5)) end
    if not gold then strength = strength * hush end
    local flash = on and 1 - smooth(t, when(n.born), when(n.born) + .35) or 0
    local pulse = gold and 1 + .7 * max(0, sin(pi * smooth(t, at.gold, at.gold + .8))) or 1
    strength = max(strength, ghost)
    if strength > 0 then point(n, a * strength, gold, (1 + .8 * flash) * pulse) end
  end
  -- a step that led to no new state: out, and out
  for j = max(1, k - 120), k do
    local try = tries[j]
    local age = (t - when(j)) / .45
    if try.n == 0 and age >= 0 and age < 1 then
      local n = N[try.node]
      local angle = n.angle + ((j % 7) - 3) * .35
      stroke(n.x + cos(angle) * 1.5, n.y + sin(angle) * 1.5, n.x + cos(angle) * (3 + 3 * age), n.y + sin(angle) * (3 + 3 * age),
        try.ran and c.star or c.red, a * .65 * (1 - age))
    end
  end
  return k, lit
end

local function counters(k, lit, t, a)
  local found = 0
  for _, g in ipairs(goals) do
    if g.at <= k then found = found + 1 end
  end
  local function right(y, str, col) text(W - 5 - #str * 4, y, str, col, a) end
  text(6, H - 19, lit .. (lit == 1 and ' RESULT' or ' RESULTS'), c.gold, a)
  text(6, H - 11, k .. (k == 1 and ' TRY' or ' TRIES'), c.gold, a)
  right(H - 19, 'PRESSED KEYS ' .. (k > 0 and tries[k].presses or 0) .. ' TIMES', c.gold)
  right(H - 11, found .. ' GOT IT RIGHT', c.gold)
  if k >= #tries then right(H - 27, ('%.1f SECONDS'):format(trace.ms / 1000), c.star) end
  M.counted = { lit = max(M.counted and M.counted.lit or 0, lit), tried = max(M.counted and M.counted.tried or 0, k),
    found = max(M.counted and M.counted.found or 0, found) }
end

local function sky_keys(t, k)
  if t >= at.gold then
    return show(N[goals[1 + floor((t - at.gold) / .55) % #goals].node].path)
  end
  for i = #goals, 1, -1 do
    if goals[i].at <= k and t - when(goals[i].at) < .5 then return show(N[goals[i].node].path) end
  end
  local latest = 1
  for i, n in ipairs(N) do
    if n.born <= k and n.born >= N[latest].born then latest = i end
  end
  return show(N[latest].path)
end

-- what {idea} made of sample line {j}, nothing if it beeped
local function result(idea, j)
  local steps = idea.plays[j][3]
  local last = steps[#steps]
  return last[1] == 1 and last[2] or nil
end

-- Which lines to play the ideas on: one where all that run agree with the one
-- on offer, and the first where some do not.  Of the lines the engine tried.
local function choose()
  local agree, part
  for j = 1, #ideas[1].plays do
    local want, ran, other = result(ideas[1], j), 0, false
    for _, idea in ipairs(ideas) do
      local got = result(idea, j)
      if got then ran, other = ran + 1, other or got ~= want end
    end
    if want and not other and ran > 1 then agree = agree or j end
    if want and other then part = part or j end
  end
  for _, idea in ipairs(ideas) do
    idea.same = 0
    for j = 1, #idea.plays do
      if result(idea, j) and result(idea, j) == result(ideas[1], j) then idea.same = idea.same + 1 end
    end
  end
  M.lines = {}
  for _, j in ipairs({ agree or false, part or false }) do
    if j then M.lines[#M.lines + 1] = j end
  end
end

-- What sets each idea apart: its keys, without the first and the last step
-- where they are those of the one on offer.
local function arrange()
  local head, tail = ideas[1].steps[1], ideas[1].steps[#ideas[1].steps]
  for _, idea in ipairs(ideas) do
    local steps = idea.steps
    local from, to = steps[1] == head and 2 or 1, steps[#steps] == tail and #steps - 1 or #steps
    local keys = show(table.concat(steps, '', from, max(from, to)))
    idea.label = #keys > 17 and keys:sub(1, 15) .. '..' or keys
  end
  rows = { pitch = min(15, floor(104 / #ideas)), x = 77 }
  rows.top = 26 + floor((104 - #ideas * rows.pitch) / 2)
  rows.room = floor((W - rows.x - 26) / 4)
end

-- the text, cursor and state of idea {i} at time {t}
local function played(i, t)
  local j = t < at.part and M.lines[1] or M.lines[#M.lines]
  local begin = t < at.part and at.worlds + 1.1 or at.part + .6
  local play = ideas[i].plays[j]
  local str, col, ran = play[2], 0, true
  for s = 1, #play[3] do
    if t >= begin + .42 * (s - 1) then
      if play[3][s][1] == 1 then str, col = play[3][s][2], play[3][s][3] else ran = false end
    end
  end
  return play, str, col, ran, t >= begin + .42 * #play[3] + .25
end

-- where the row of the chosen one starts when we are about to leave
local function scroll_at(col, t)
  return floor(scrolled(col, rows.room) * smooth(t, at.climb - .7, at.climb - .1) + .5)
end

local function draw_worlds(t)
  local came = smooth(t, at.worlds + .25, at.worlds + .85)
  local change = 1 - smooth(t, at.part - .3, at.part) * (1 - smooth(t, at.part, at.part + .3))
  local _, want = played(1, at.climb)
  local head = rows.top - 10
  local scored = false
  for i, idea in ipairs(ideas) do
    local y = rows.top + (i - 1) * rows.pitch
    local play, str, col, ran, done = played(i, t)
    local chosen = i == 1
    -- the gold point opens into its world
    if idea.node and came < 1 then
      local u = smooth(t, at.worlds, at.worlds + .8)
      local n = N[idea.node]
      glow(lerp(n.x, 8, u), lerp(n.y, y + 3, u), c.gold, 1 - came, 1.5)
    end
    text(3, y, idea.label, chosen and c.gold or c.star, came)
    local o = { col = col, old = play[2], a = came * change * (ran and 1 or .35) }
    if done and not chosen and ran then o.old, o.mark = want, c.differs end
    row(rows.x, y, str, rows.room, chosen and scroll_at(col, t) or 0, o)
    if not ran then text(W - 19, y, 'beep', c.red, came * change)
    elseif done and t >= at.part then
      scored = true
      local score = ('%d/%d'):format(idea.same, #idea.plays)
      text(W - 3 - #score * 4, y, score, chosen and c.gold or c.faint, came)
    end
    if i == 1 then text(rows.x, head, 'line ' .. play[1], c.faint, came * change) end
  end
  if scored then text(W - 19, head, 'same', c.faint, 1) end
end

-- out through the cursor of the chosen one
local function draw_climb(t)
  if t < at.climb then return end
  local _, _, col = played(1, t)
  local x, y = rows.x + (col - scroll_at(col, t)) * 4, rows.top - 1
  local u = smooth(t, at.climb, at.climb + 1.3)
  local grow = exp(u * log(75))
  local cx, cy = lerp(x + 2, W / 2, u), lerp(y + 4, H / 2, u)
  area(max(0, cx - 2 * grow), max(0, cy - 4 * grow), min(W, cx + 2 * grow), min(H, cy + 4 * grow), c.ink, 1)
  if u >= 1 then rect(0, 0, W, H, c.ink) end
end

local function frame_inside(t)
  if t < at.again then draw_split(t)
  elseif t < at.sky then draw_again(t)
  end
  local keys
  if t >= at.sky and t < at.worlds + .8 then
    local a = 1 - smooth(t, at.worlds, at.worlds + .6)
    local k, lit = draw_sky(t, a)
    counters(k, lit, t, a)
    keys = sky_keys(t, k)
  end
  if t >= at.worlds then
    draw_worlds(t)
    keys = nil
  end
  if t >= at.split and t < at.again then
    local i = min(#copies, 1 + floor((t - at.split) / 1.8 * #copies))
    keys = show(copies[i].keys)
  end
  local caption = captions[1][2]
  for _, say in ipairs(captions) do
    if t >= say[1] then caption = say[2] end
  end
  stage(caption, keys, smooth(t, .2, .7))
  draw_climb(t)
  -- we arrive out of the cursor
  if t < .7 then rect(0, 0, W, H, c.ink, 1 - smooth(t, .05, .7)) end
end

-- The two skies {{{1

local orion = { 'Betelgeuse', 'Bellatrix', 'Mintaka', 'Alnilam', 'Alnitak', 'Betelgeuse', false, 'Alnitak', 'Saiph', 'Rigel', 'Mintaka' }
local water = 78

-- the sky of programs in the water
local function reflected(n, t)
  local y = water + 3 + (122 - n.y) * (H - 8 - water) / 104
  return n.x + sin(y * .85 + t * 1.6) * 1.4 * (y - water) / (H - water), y
end

local function frame_rise(t)
  local stars = Sky.stars
  local ct, st, cp, sp = cos(1.55), sin(1.55), cos(-.05), sin(-.05)
  local rise = 34 * (1 - smooth(t, 0, 3.4))
  local function project(s)
    local a, b = s[1] * ct + s[2] * st, s[1] * st - s[2] * ct
    local f, u = a * cp + s[3] * sp, s[3] * cp - a * sp
    return W / 2 + b / f * 112, 40 - u / f * 112 + rise, f
  end
  local many = #stars
  local lit = min(many, floor(many ^ smooth(t, .1, 3) + .5))
  for i = 1, lit do
    local s = stars[i]
    local x, y, f = project(s)
    if f > .25 and x > -6 and x < W + 6 and y > -6 and y < water + 4 then
      if s.light > 1.05 and y < water - 3 then
        glow(x, y, s.tint, s.light * .5, min(1.5, .35 + .4 * s.light))
        soft(x, y, s.tint, min(1, s.light))
      elseif y < water - 1 then
        light(floor(x), floor(y), s.tint, min(1, s.light * .9))
      end
    end
  end
  local lines = smooth(t, 2.6, 3.3)
  for i = 2, lines > 0 and #orion or 0 do
    local a, b = stars[orion[i - 1]], stars[orion[i]]
    if a and b then
      local x1, y1 = project(a)
      local x2, y2 = project(b)
      stroke(x1, y1, x2, y2, c.star, .3 * lines)
    end
  end
  for _, name in ipairs({ 'Sirius', 'Betelgeuse', 'Rigel', 'Aldebaran' }) do
    local x, y, f = project(stars[name])
    local left = floor(x + (name == 'Betelgeuse' and -43 or 7))
    if f > .25 and y > 12 and y < water - 7 and left > 2 and left + #name * 4 < W then
      text(left, floor(y - 2), name:upper(), c.star, smooth(t, 2.8, 3.4))
    end
  end
  text(6, water - 8, lit .. (lit == 1 and ' STAR' or ' STARS'), c.gold, 1)
  M.counted = { stars = max(M.counted and M.counted.stars or 0, lit) }

  -- the water
  stroke(0, water, W, water, c.star, .22)
  local seen = smooth(t, 2.4, 3.8)
  local dark = smooth(t, 4.4, 5.6)
  local one = ideas[1].node
  local drawn = 0
  for i = 2, #N do
    local x1, y1 = reflected(N[N[i].parent], t)
    local x2, y2 = reflected(N[i], t)
    stroke(x1, y1, x2, y2, c.star, seen * lerp(.11, .016, dark))
  end
  for i, n in ipairs(N) do
    local x, y = reflected(n, t)
    if i ~= one then
      soft(x, y, mix(c.star, c.ink, bright(n)), seen * lerp(.25 + .5 * bright(n), .075, dark))
    end
    drawn = drawn + 1
  end
  M.counted.reflected = drawn
  local x, y = reflected(N[one], t)
  local pulse = 1 + .6 * max(0, sin(pi * smooth(t, 4.6, 5.8)))
  glow(x, y, c.gold, seen * lerp(.4, .8, dark), 1.5 * pulse)
  soft(x, y, c.gold, seen)
  local keys = show(trace.chosen)
  local left = max(4, min(W - 4 - #keys * 4, floor(x - #keys * 2)))
  local top = floor(y) + 5 < H - 8 and floor(y) + 5 or floor(y) - 11
  text(left, top, keys, c.gold, smooth(t, 4.8, 5.6))
  M.gold = { x = x, y = y }
  stage(t < 4.3 and 'All from one line you typed' or 'And this is the one it picked', nil, 1)
end

-- Play {{{1

local function play(name, length, draw)
  W, H = vim.o.columns, vim.o.lines
  R, G, B, shown = {}, {}, {}, {}
  tty = assert(io.open(vim.env.TTY, 'w'))
  assert(tty:write('\27[?25l'))
  load('build/ask.trace')
  if name == 'inside' then
    split()
    grow()
    choose()
    arrange()
  end
  M.scene, M.done, M.counted = name, false, nil
  local start, timer = vim.loop.hrtime(), vim.loop.new_timer()
  timer:start(0, 200, vim.schedule_wrap(function()
    if M.done then return end
    local t = (vim.loop.hrtime() - start) / 1e9 / M.slow
    clear()
    draw(min(t, length))
    flush()
    if t > length then
      timer:close()
      M.done = true
      if name == 'rise' then
        -- where the gold point ended up, for splice.lua
        local out = assert(io.open('build/rise.point', 'w'))
        out:write(vim.json.encode({ x = M.gold.x, y = M.gold.y, columns = W, lines = H }))
        out:close()
      end
    end
  end))
end

function M.inside() play('inside', at.length, frame_inside) end
function M.rise() play('rise', 7.6, frame_rise) end

-- Check {{{1

-- Is what was shown true?  This Vim, not the one that searched, presses the
-- keys again.  What does not hold goes into build/<scene>.why.
function M.check()
  local wrong = {}
  local function expect(what, ok)
    if not ok then wrong[#wrong + 1] = what end
  end
  local function same(what, keys, line, col, ran, str, cursor)
    local got = vim.fn.Replay(keys, line, col)
    expect(what .. ' ' .. show(keys), (got[1] == 1) == ran and (not ran or got[2] == str and got[3] == cursor))
    M.replayed = M.replayed + 1
  end
  M.replayed = 0
  expect('the film did not end', M.done)
  expect('another program was on offer', trace.chosen == offered)
  vim.cmd('noautocmd enew! | setlocal buftype=nofile autoindent expandtab shiftwidth=2')
  if M.scene == 'inside' then
    expect('not every state was lit', M.counted.lit == #N and #N == #trace.nodes)
    expect('not every step was counted', M.counted.tried == #trace.tries)
    expect('not every path turned gold', M.counted.found == #trace.exact)
    for i, n in ipairs(N) do same('state ' .. i, n.path, trace.before, trace.col, true, n.text, n.col) end
    for _, copy in ipairs(copies) do
      if not copy.node then same('copy', copy.keys, trace.before, trace.col, copy.ran, copy.text, copy.col) end
    end
    for _, g in ipairs(goals) do
      local got = vim.fn.Replay(N[g.node].path, trace.before, trace.col)
      expect('not exactly the edit: ' .. show(N[g.node].path), got[1] == 1 and got[2] == trace.after)
    end
    local part = M.lines[#M.lines]
    local name, rest = ideas[1].plays[part][2]:match('^([^,]*),(.*)$')
    for i, idea in ipairs(ideas) do
      expect('not only the one on offer gets the name right', (result(idea, part) == ('call Star("%s", "%s")'):format(name, rest)) == (i == 1))
    end
    for _, idea in ipairs(ideas) do
      for _, j in ipairs(M.lines) do
        local keys, play_ = '', idea.plays[j]
        for s, step in ipairs(play_[3]) do
          keys = keys .. idea.steps[s]
          same('line ' .. play_[1], keys, play_[2], 0, step[1] == 1, step[2], step[3])
        end
      end
    end
  else
    local catalogue = #vim.fn.readfile('stars.csv')
    expect('not every star rose', #Sky.stars == catalogue and M.counted.stars == catalogue)
    expect('not every state is in the water', M.counted.reflected == #trace.nodes)
    expect('the gold point is not the program on offer', N[ideas[1].node].path == offered)
  end
  local verdict = table.concat(wrong, '\n')
  if #wrong == 0 and M.scene == 'inside' then
    verdict = ('%d states lit, %d steps, %d replays in this Vim agree'):format(M.counted.lit, M.counted.tried, M.replayed)
  elseif #wrong == 0 then
    verdict = ('%d stars, %d states in the water, gold is %s'):format(M.counted.stars, M.counted.reflected, show(offered))
  end
  vim.fn.writefile(vim.split(verdict, '\n'), 'build/' .. M.scene .. '.why')
  return #wrong == 0
end

return M
