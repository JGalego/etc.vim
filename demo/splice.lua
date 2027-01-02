-- Cuts the other film together from the scenes ask, inside and rise.  Run in
-- demo/:
--   nvim -l splice.lua      build/film.mkv, 1200x720
--   nvim -l splice.lua hd   build/film-hd.mkv, 1920x1080
--
-- The scenes are shown as recorded.  Added here: time stopping at g., the fall
-- into the cursor and the climb back out, and the point that becomes the cursor.
local ffi = require('ffi')
local floor, max, min, exp, log = math.floor, math.max, math.min, math.exp, math.log
local hd = arg[1] == 'hd'
local W, H, FPS = hd and 1920 or 1200, hd and 1080 or 720, 20
local SIZE = W * H * 3
-- ask is recorded at 1800x1080; a cell of inside and rise, recorded 5 pixels
-- wide, is a whole number of pixels in either film
local scale, margin = hd and 1 or 2 / 3, hd and 60 or 0
local dot = hd and 8 or 5
local left, top = floor((W - 227 * dot) / 2), floor((H - 134 * dot) / 2)
local fit = {
  ask = hd and 'pad=1920:1080:60:0:0x1a1b26' or 'scale=1200:720:flags=area',
  cells = hd and 'crop=1135:670:32:25,format=gbrp,scale=1816:1072:flags=neighbor,pad=1920:1080:52:4:0x1a1b26' or 'null',
}
local function hex(s) return { tonumber(s:sub(1, 2), 16), tonumber(s:sub(3, 4), 16), tonumber(s:sub(5, 6), 16) } end
local back, cursor, gold, bar, changed = hex('1a1b26'), hex('c0caf5'), hex('ffc777'), hex('24283b'), hex('33533a')

local function run(command)
  local pipe = assert(io.popen(command, 'r'))
  local out = pipe:read('*a')
  pipe:close()
  return out
end

-- the frames of a scene, one at a time: together they would not fit in memory
local function scene(name, filter)
  local pipe = assert(io.popen(('ffmpeg -v error -i build/%s.mkv -vf %s -f rawvideo -pix_fmt rgb24 -'):format(name, filter), 'r'))
  local last
  return function()
    local frame = pipe:read(SIZE)
    if not frame or #frame < SIZE then
      pipe:close()
      assert(last, 'nothing recorded for ' .. name)
      return nil
    end
    -- a film of stills is mostly the same frame again
    if frame ~= last then last = frame end
    return last
  end
end

local film = assert(io.popen(('ffmpeg -v error -y -f rawvideo -pix_fmt rgb24 -s %dx%d -r %d -i - -c:v ffv1 -pix_fmt bgr0 build/film%s.mkv')
  :format(W, H, FPS, hd and '-hd' or ''), 'w'))
local written = 0
local function emit(frame, times)
  for _ = 1, times or 1 do
    assert(film:write(frame))
    written = written + 1
  end
end

local function pixel(frame, x, y)
  local i = (y * W + x) * 3
  return frame:byte(i + 1, i + 3)
end

local function near(frame, x, y, colour, off)
  local r, g, b = pixel(frame, x, y)
  return math.abs(r - colour[1]) <= off and math.abs(g - colour[2]) <= off and math.abs(b - colour[3]) <= off
end

local buffer = ffi.new('uint8_t[?]', SIZE)
local function copy(frame)
  ffi.copy(buffer, frame, SIZE)
  return buffer
end

local function fill(x0, y0, w, h, colour)
  for y = max(0, floor(y0)), min(H, floor(y0 + h)) - 1 do
    for x = max(0, floor(x0)), min(W, floor(x0 + w)) - 1 do
      local i = (y * W + x) * 3
      buffer[i], buffer[i + 1], buffer[i + 2] = colour[1], colour[2], colour[3]
    end
  end
end

local function smooth(u)
  u = max(0, min(1, u))
  return u * u * (3 - 2 * u)
end

local function fade(a, b, u)
  local from, to = ffi.cast('const uint8_t *', a), ffi.cast('const uint8_t *', b)
  for i = 0, SIZE - 1 do buffer[i] = from[i] + (to[i] - from[i]) * u + .5 end
  return ffi.string(buffer, SIZE)
end

-- the size of a recorded picture, and where it is not transparent
local function picture(path)
  local w, h = run('ffprobe -v error -show_entries stream=width,height -of csv=p=0 ' .. path):match('(%d+),(%d+)')
  return tonumber(w), tonumber(h)
end

local function opaque(path)
  local w, h = picture(path)
  local alpha = run('ffmpeg -v error -i ' .. path .. ' -vf alphaextract -f rawvideo -pix_fmt gray -')
  local x0, y0, x1, y1 = w, h, 0, 0
  for y = 0, h - 1 do
    for x = 0, w - 1 do
      if alpha:byte(y * w + x + 1) > 0 then
        x0, y0, x1, y1 = min(x0, x), min(y0, y), max(x1, x + 1), max(y1, y + 1)
      end
    end
  end
  assert(x1 > 0, 'no cursor in ' .. path)
  -- the Makefile puts the recording in the middle of 1800x1080
  local function across(x) return floor(margin + (floor((1800 - w) / 2) + x) * scale + .5) end
  local function down(y) return floor((floor((1080 - h) / 2) + y) * scale + .5) end
  return { x = across(x0), y = down(y0), w = across(x1) - across(x0), h = down(y1) - down(y0) }
end

-- The first Vim {{{1
local ask = {}
for frame in scene('ask', fit.ask) do ask[#ask + 1] = frame end

-- the preview is the first frame with lines on the green of a changed line
local function preview()
  for n, frame in ipairs(ask) do
    local green = 0
    for y = 0, H - 1, 6 do
      for x = 0, W - 1, 6 do
        if near(frame, x, y, changed, 4) then green = green + 1 end
      end
    end
    if green > 200 then return n end
  end
  error('the preview is not in the recording')
end

local after = preview()
local frozen = after - 1
local still = ask[frozen]
local block = opaque('build/ask/frame-cursor-00001.png')
local line = opaque(('build/ask/frame-cursor-%05d.png'):format(frozen))
-- the cell that cursor is in: it may be no more than a line under it
local cell = { w = block.w, h = block.h, x = line.x,
  y = block.y + floor((line.y - block.y) / block.h) * block.h }

-- {u} from 0, the first Vim with its cursor, to 1, nothing but cursor
local function through(u)
  local e = smooth(u)
  local zoom = exp(u * u * log(2.2 * max(W / cell.w, H / cell.h)))
  local cx, cy = cell.x + cell.w / 2, cell.y + cell.h / 2
  local sx, sy = cx + (W / 2 - cx) * e, cy + (H / 2 - cy) * e
  local source = ffi.cast('const uint8_t *', still)
  local columns = ffi.new('int[?]', W)
  for x = 0, W - 1 do columns[x] = floor(cx + (x + .5 - sx) / zoom) end
  for y = 0, H - 1 do
    local from = floor(cy + (y + .5 - sy) / zoom)
    local inside = from >= cell.y and from < cell.y + cell.h
    for x = 0, W - 1 do
      local i, at = (y * W + x) * 3, columns[x]
      if inside and at >= cell.x and at < cell.x + cell.w then
        buffer[i], buffer[i + 1], buffer[i + 2] = cursor[1], cursor[2], cursor[3]
      elseif from >= 0 and from < H and at >= 0 and at < W then
        local j = (from * W + at) * 3
        buffer[i], buffer[i + 1], buffer[i + 2] = source[j], source[j + 1], source[j + 2]
      else
        buffer[i], buffer[i + 1], buffer[i + 2] = back[1], back[2], back[3]
      end
    end
  end
  return ffi.string(buffer, SIZE)
end

-- the line under the cursor grows into a block, or back
local function grow(u)
  copy(still)
  local h = max(1, floor(cell.h * u + .5))
  fill(cell.x, cell.y + cell.h - h, cell.w, h, cursor)
  return ffi.string(buffer, SIZE)
end

local parts = {}
local function part(name) parts[#parts + 1] = ('%s %.1f'):format(name, written / FPS) end

part('first Vim')
-- Nothing moves while Vim looks, and nobody needs to sit through that: once
-- the typing has begun, no picture stays for longer than half a second
local same, begun = 0, false
for n = 1, frozen do
  same = n > 1 and ask[n] == ask[n - 1] and same + 1 or 0
  begun = begun or n > 1 and same == 0
  if not begun or same < FPS / 2 then emit(ask[n]) end
end
part('time stops')
emit(still, 12)
part('fall')
for n = 1, 6 do emit(grow(n / 6)) end
emit(grow(1), 3)
for n = 1, 30 do emit(through(n / 30)) end

-- Inside {{{1
do
  local w, h = picture('build/inside/frame-text-00001.png')
  assert(w == 227 * 5 and h == 134 * 5, 'the cells of the inside scene are not 5 by 5')
end

local function solid(frame)
  for _, at in ipairs({ { 113, 67 }, { 10, 11 }, { 213, 125 }, { 10, 125 }, { 213, 11 } }) do
    if not near(frame, left + at[1] * dot, top + at[2] * dot, cursor, 6) then return false end
  end
  return true
end

-- where the edge of the canvas is all one colour, that colour goes on
local function spread(frame)
  local r, g, b = pixel(frame, left, top)
  local right, bottom = left + 227 * dot, top + 134 * dot
  for x = left, right - 1, dot do
    for _, y in ipairs({ top, bottom - 1 }) do
      local r2, g2, b2 = pixel(frame, x, y)
      if r2 ~= r or g2 ~= g or b2 ~= b then return frame end
    end
  end
  for y = top, bottom - 1, dot do
    for _, x in ipairs({ left, right - 1 }) do
      local r2, g2, b2 = pixel(frame, x, y)
      if r2 ~= r or g2 ~= g or b2 ~= b then return frame end
    end
  end
  copy(frame)
  local colour = { r, g, b }
  fill(0, 0, W, top, colour)
  fill(0, top + 134 * dot, W, H, colour)
  fill(0, 0, left, H, colour)
  fill(left + 227 * dot, 0, W, H, colour)
  return ffi.string(buffer, SIZE)
end

part('second Vim')
do
  -- from the cursor we arrive out of to the one that fills the screen again
  local n, first, done, was, made = 0, nil, false, nil, nil
  for frame in scene('inside', fit.cells) do
    n = n + 1
    if not first and near(frame, floor(W / 2), floor(H / 2), cursor, 60) then first = n end
    if first and not done then
      if frame ~= was then was, made = frame, spread(frame) end
      emit(made)
      done = n > first + 200 and solid(frame)
    end
  end
  assert(done, 'the inside scene does not start and end in the cursor')
end

-- Out again {{{1
part('climb')
for n = 29, 0, -1 do emit(through(n / 30)) end
for n = 5, 0, -1 do emit(grow(n / 6)) end
local ending = #ask
while ending > after and ask[ending] == ask[ending - 1] do ending = ending - 1 end
part('preview')
for n = after, ending do emit(ask[n]) end
emit(ask[ending], 10)

-- The two skies {{{1
part('two skies')
local final
do
  -- what does not move at the end is held for as long as we like instead
  local waiting = 0
  for frame in scene('rise', fit.cells) do
    if not final then
      if near(frame, left + floor(dot * .4), top + floor(dot * 2.4), bar, 3) then
        for n = 1, 12 do emit(fade(ask[ending], frame, smooth(n / 12))) end
        emit(frame)
        final = frame
      end
    elseif frame == final then
      waiting = waiting + 1
    else
      emit(final, waiting)
      emit(frame)
      final, waiting = frame, 0
    end
  end
  assert(final, 'the ending was not recorded')
end
emit(final, 30)

-- the gold point becomes the cursor on line 1, where it all begins
local point = vim.json.decode(run('cat build/rise.point'))
local from = { x = left + (point.x + .5) * dot, y = top + (point.y + .5) * dot, w = 2 * dot, h = 2 * dot }
local to = { x = block.x + block.w / 2, y = block.y + block.h / 2, w = block.w, h = block.h }
part('loop')
for n = 1, 28 do
  local u = smooth(n / 28)
  copy(fade(final, ask[1], smooth((n - 6) / 22)))
  if n < 28 then
    local w, h = from.w + (to.w - from.w) * u, from.h + (to.h - from.h) * u
    local x, y = from.x + (to.x - from.x) * u, from.y + (to.y - from.y) * u
    fill(x - w / 2 + .5, y - h / 2 + .5, w, h, { floor(gold[1] + (cursor[1] - gold[1]) * u),
      floor(gold[2] + (cursor[2] - gold[2]) * u), floor(gold[3] + (cursor[3] - gold[3]) * u) })
  end
  emit(ffi.string(buffer, SIZE))
end

assert(film:close())
io.write(('%d frames, %.1f seconds: %s\n'):format(written, written / FPS, table.concat(parts, ', ')))
