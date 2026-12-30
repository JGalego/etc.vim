-- Draws the stars that the first scene made: Orion, the whole sky, a logo.
-- Every cell is a pixel, straight to the terminal: a glyph per colour is too slow.
local M = { stars = {}, slow = 5 } -- see the Makefile
local floor, max, min, exp, sin, cos, pi = math.floor, math.max, math.min, math.exp, math.sin, math.cos, math.pi

local function rgb(hex)
  return { tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255 }
end
local back, ink, gold, pale = rgb('1a1b26'), rgb('8f9bd0'), rgb('ffc777'), rgb('ffffff')
local tint = { O = rgb('7aa2ff'), B = rgb('8ab4ff'), A = rgb('c9d9ff'), F = rgb('fffaf0'), G = rgb('ffe39a'), K = rgb('ffb060'), M = rgb('ff6a5e') }
local logo = {
  { 'ff757f', '        ##' }, { 'ff966c', '        ##' }, { 'ffc777', ' ####  ######  #####' },
  { 'c3e88d', '##  ##  ##    ##' }, { '4fd6be', '######  ##    ##' },
  { '65bcff', '##      ##    ##     ##' }, { 'c099ff', ' #####   ###   ##### ##' },
}
local orion = { 'Betelgeuse', 'Bellatrix', 'Mintaka', 'Alnilam', 'Alnitak', 'Betelgeuse', false, 'Alnitak', 'Saiph', 'Rigel', 'Mintaka' }
local named = { Sirius = 1, Betelgeuse = 1, Rigel = 1, Aldebaran = 1 }
local font = {
  A = '25755', B = '65656', D = '65556', E = '74647', G = '34553', I = '72227', L = '44447', N = '65555', O = '75557',
  R = '65655', S = '34216', T = '72222', U = '55557', [','] = '00024', ['.'] = '00002',
  ['0'] = '75557', ['1'] = '26227', ['2'] = '71747', ['3'] = '71717', ['4'] = '55711', ['5'] = '74717', ['6'] = '74757', ['7'] = '71111', ['8'] = '75757', ['9'] = '75717',
}

function M.add(name, data)
  local h, m, s, sign, d, dm, ds, mag, class = data:match('^(%d+):(%d+):([%d.]+),([-+])(%d+):(%d+):(%d+),([-%d.]+),(%u)$')
  local ra = (h + m / 60 + s / 3600) * pi / 12
  local dec = (d + dm / 60 + ds / 3600) * pi / 180 * (sign == '-' and -1 or 1)
  local star = { cos(dec) * cos(ra), cos(dec) * sin(ra), sin(dec), light = min(3, 2.4 * 10 ^ (-.15 * mag)), tint = tint[class], name = name }
  table.insert(M.stars, star)
  M.stars[name] = star
end

local function smooth(t, a, b)
  t = max(0, min(1, (t - a) / (b - a)))
  return t * t * (3 - 2 * t)
end

function M.play()
  local W, H, n = vim.o.columns, vim.o.lines, #M.stars
  local unit = floor(W * .8 / 23)
  local left, top = floor((W - 23 * unit) / 2), floor((H - 7 * unit) / 2) - 6
  local tty = assert(io.open(vim.env.TTY, 'w'))
  assert(tty:write('\27[?25l'))

  -- every star has a place in the logo
  local places = {}
  for y, row in ipairs(logo) do
    for x = 1, #row[2] do
      for i = 0, row[2]:sub(x, x) == '#' and unit * unit - 1 or -1 do
        table.insert(places, { left + (x - 1) * unit + i % unit, top + (y - 1) * unit + floor(i / unit), rgb(row[1]) })
      end
    end
  end
  math.randomseed(7)
  for i = #places, 2, -1 do
    local j = math.random(i)
    places[i], places[j] = places[j], places[i]
  end

  local R, G, B = {}, {}, {}
  local function add(x, y, c, a)
    if x < 0 or y < 0 or x >= W or y >= H then return end
    local i = y * W + x
    R[i], G[i], B[i] = R[i] + c[1] * a, G[i] + c[2] * a, B[i] + c[3] * a
  end
  -- the light that shows as exactly this colour
  local function paint(i, c, a)
    for k, channel in ipairs({ R, G, B }) do
      channel[i] = channel[i] * (1 - a) - math.log(1 - min(.98, max(0, (c[k] - back[k]) / (1 - back[k])))) * a
    end
  end
  local function soft(x, y, c, a)
    local x0, y0 = floor(x), floor(y)
    local u, v = x - x0, y - y0
    add(x0, y0, c, a * (1 - u) * (1 - v)) add(x0 + 1, y0, c, a * u * (1 - v))
    add(x0, y0 + 1, c, a * (1 - u) * v) add(x0 + 1, y0 + 1, c, a * u * v)
  end
  local function glow(x, y, c, a, size, spike)
    for j = floor(y - 4 * size), floor(y + 4 * size) + 1 do
      for i = floor(x - 4 * size), floor(x + 4 * size) + 1 do
        add(i, j, c, a * exp(-((i - x) ^ 2 + (j - y) ^ 2) / (2 * size * size)))
      end
    end
    for d = 1, spike do
      local s = a * .5 * (1 - d / (spike + 1)) ^ 2
      soft(x + d, y, c, s) soft(x - d, y, c, s) soft(x, y + d, c, s) soft(x, y - d, c, s)
    end
  end
  local function say(x, y, text, c, a)
    for k = 1, #text do
      local glyph = font[text:sub(k, k)]
      for i = 0, glyph and 14 or -1 do
        if floor(glyph:sub(floor(i / 3) + 1, floor(i / 3) + 1) / 2 ^ (2 - i % 3)) % 2 == 1 then
          local p = (y + floor(i / 3)) * W + x + (k - 1) * 4 + i % 3
          if x >= 0 and x + 4 * k < W and R[p] then paint(p, c, a) end
        end
      end
    end
  end

  local shown = {}
  local function draw(t)
    for i = 0, W * H - 1 do R[i], G[i], B[i] = 0, 0, 0 end
    local lit = min(n, floor(n ^ smooth(t, .1, 3) + .5))
    local away = 2.6 * smooth(t, 4.4, 7)
    local turn = 1.55 + 4.6 * smooth(t, 4.6, 10)
    local tilt = -.02 + .37 * smooth(t, 4.6, 7)
    local fall, fly = smooth(t, 8.3, 9.2), smooth(t, 9.1, 10.7)
    local ct, st, cp, sp = cos(turn), sin(turn), cos(tilt), sin(tilt)
    local F = W * (.76 - .12 * smooth(t, 4.4, 7))

    local function project(s)
      local a, b = s[1] * ct + s[2] * st, s[1] * st - s[2] * ct
      local f, u = (a * cp + s[3] * sp) * (1 - fall), (s[3] * cp - a * sp) * (1 - fall)
      return W / 2 + b * (1 - fall) / (f + away) * F, H / 2 - u / (f + away) * F, f + away, f
    end

    if fly == 0 then
      for i = 1, lit do
        local s = M.stars[i]
        local x, y, z, f = project(s)
        if z > .04 and x > -9 and y > -9 and x < W + 9 and y < H + 9 then
          local near = smooth(away, .8, 2)
          local a = s.light * (1 - near) + near * (.3 + s.light) * max(0, .3 - 1.6 * f)
          a = a * (1 + 1.5 * fall)
          if t < 3.2 then a = a * (1 + 3 * exp(-(lit - i) / lit * 9) * (1 - smooth(t, 2.6, 3.2))) end
          if s.light > 1.05 and fall < .5 then
            glow(x, y, s.tint, a * (.85 + .15 * sin(t * 9 + i * 2.4)), min(1.7, .45 + .4 * s.light) * (1 - .35 * near), floor(s.light * 3 * (1 - near)))
          else
            add(floor(x), floor(y), s.tint, a)
          end
        end
      end
    else
      for i = 1, max(n, #places) do
        local s, p = M.stars[(i - 1) % n + 1], places[(i - 1) % #places + 1]
        local own = max(0, min(1, (t - 9.1 - .5 * (i * .618 % 1)) / 1.1))
        local e = 1 - (1 - own) ^ 3
        local w = (1 - e) * 2.6
        local dx, dy, k = p[1] - W / 2, p[2] - H / 2, smooth(own, .3, .9)
        local c = { s.tint[1] * (1 - k) + p[3][1] * k, s.tint[2] * (1 - k) + p[3][2] * k, s.tint[3] * (1 - k) + p[3][3] * k }
        add(floor(W / 2 + (dx * cos(w) - dy * sin(w)) * e + .5), floor(H / 2 + (dy * cos(w) + dx * sin(w)) * e + .5), c, 1.1)
      end
    end
    local flash = smooth(t, 8.7, 9.15) * (1 - smooth(t, 9.15, 9.7))
    if flash > 0 then glow(W / 2, H / 2, pale, 4 * flash, 2 + 9 * flash, floor(70 * flash)) end

    local lines = smooth(t, 3, 3.5) * (1 - smooth(t, 4.5, 5))
    for i = 2, lines > 0 and #orion or 0 do
      local a, b = M.stars[orion[i - 1]], M.stars[orion[i]]
      if a and b then
        local x1, y1 = project(a)
        local x2, y2 = project(b)
        local long = ((x2 - x1) ^ 2 + (y2 - y1) ^ 2) ^ .5
        for d = 3, long - 3 do soft(x1 + (x2 - x1) * d / long, y1 + (y2 - y1) * d / long, ink, .45 * lines) end
      end
    end

    -- the logo is solid in the end, and a gleam runs over it
    local solid = smooth(t, 10.3, 10.7)
    for _, p in ipairs(solid > 0 and places or {}) do
      local gleam = .7 * exp(-((p[1] + p[2] * .6 - left - (t - 10.9) * 330) / 7) ^ 2)
      paint(p[2] * W + p[1], { p[3][1] + gleam, p[3][2] + gleam, p[3][3] + gleam }, solid)
    end

    if away < .5 then
      for i = 1, min(lit, 13) do
        local s = M.stars[i]
        local x, y, z = project(s)
        if named[s.name] and z > 0 and y > 3 and y < H - 3 then
          say(floor(x + (s.name == 'Betelgeuse' and -47 or 8.5)), floor(y - 1.5), s.name:upper(), ink, smooth(t, .3 + i * .1, .8 + i * .1) * (1 - smooth(t, 4.5, 5)))
        end
      end
    end
    local count = tostring(lit):reverse():gsub('(%d%d%d)(%d)', '%1,%2'):reverse()
    say(6, H - 11, count .. (lit == 1 and ' STAR' or ' STARS'), gold, 1 - smooth(t, 8.3, 9))
    say(floor(W / 2 - 43), top + 7 * unit + 12, '9,096 STARS. ONE EDIT.', gold, smooth(t, 10.8, 11.3))

    local out, pen = {}, nil
    local function color(i)
      local function level(v, b) return min(255, floor((b + (1 - b) * (1 - exp(-v))) * 32 + .5) * 8) end
      if R[i] + G[i] + B[i] < .06 then return '26;27;38' end
      return level(R[i], back[1]) .. ';' .. level(G[i], back[2]) .. ';' .. level(B[i], back[3])
    end
    for k = 0, H - 1 do
      -- no edge shows in a frame caught half painted
      local y, at = k * 37 % H, nil
      for x = 0, W - 1 do
        local i = y * W + x
        local c = color(i)
        if shown[i] ~= c then
          if at ~= x then table.insert(out, ('\27[%d;%dH'):format(y + 1, x + 1)) end
          if pen ~= c then table.insert(out, '\27[48;2;' .. c .. 'm') end
          table.insert(out, ' ')
          shown[i], pen, at = c, c, x + 1
        end
      end
    end
    assert(tty:write(table.concat(out)) and tty:flush())
  end

  local start, timer = vim.loop.hrtime(), vim.loop.new_timer()
  timer:start(0, 200, vim.schedule_wrap(function()
    if M.lit then return end
    local t = (vim.loop.hrtime() - start) / 1e9 / M.slow
    draw(min(t, 11.9))
    if t > 11.9 then
      timer:close()
      M.lit = n
    end
  end))
end

return M
