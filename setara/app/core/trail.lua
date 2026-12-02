-- The bird trail: a stream along the bottom of the screen with stepping
-- stones. The guide bird hops one stone forward for each point and stands on
-- the far bank when the round is over. Journey had it first; the round scene
-- (scenes/play.lua) draws it for every game whose module says `trail = true`,
-- from the game's own :progress() (done, total). Children missed the bird in
-- the games without it (Joel, 2 December 2026).
--
-- A game sets `trail = true`, or `trail = "card"` when a card of its own sits
-- in the middle of the bottom edge (the lower choice of Listen and Pick, the
-- lower basket of Sorter): then the stones keep clear of it and the bird
-- jumps over it. Apart from that card, a game that shows the trail keeps its
-- drawing above `Trail.TOP`.
local ui = require("core.ui")
local sfx = require("core.sfx")
local g = love.graphics

local Trail = {}
Trail.__index = Trail

local WATER_Y, STONE_Y = 428, 460
local BIRD = 0.55
local JUMP = 0.45 -- seconds for one hop
local WAIT = 0.3  -- the hop starts a moment after the point, when the "right" sound is over

Trail.TOP = WATER_Y - 4

-- x of every place on the path: 0 is the near bank, total the far bank.
-- card: leave the middle free for the game's lower card.
local function make_path(total, card)
  local xs = { [0] = 24 }
  local n = math.max(0, total - 1)
  local nl = math.ceil(n / 2)
  local function spread(from, to, count, first)
    for i = 1, count do
      xs[first + i - 1] = count == 1 and (from + to) / 2 or from + (to - from) * (i - 1) / (count - 1)
    end
    return count > 1 and math.min(20, (to - from) / (count - 1) * 0.45) or 20
  end
  local r
  if card then
    r = math.min(spread(70, 222, nl, 1), spread(418, 570, n - nl, nl + 1))
  else
    r = spread(70, 570, n, 1)
  end
  xs[math.max(1, total)] = 616
  return xs, r
end

function Trail.new(card)
  return setmetatable({ total = -1, pos = 0, clock = 0, card = card }, Trail)
end

-- Where the bird should stand: one place per point; the far bank is kept for
-- the very end of the round.
local function place(done, total)
  if total <= 0 then return 0 end
  if done >= total then return total end
  return math.min(done, total - 1)
end

-- done, total: the game's progress this frame.
function Trail:update(dt, done, total)
  self.clock = self.clock + dt
  done, total = tonumber(done) or 0, tonumber(total) or 0
  if total ~= self.total then
    self.total = total
    self.xs, self.stone_r = make_path(total, self.card)
    self.pos = math.min(self.pos, math.max(0, total))
    self.jump = nil
  end
  local j = self.jump
  if j then
    local before = j.t
    j.t = j.t + dt
    if before < 0 and j.t >= 0 then sfx.play("hop") end
    if j.t >= JUMP then self.pos, self.jump = j.to, nil end
  else
    local to = place(done, total)
    if to > self.pos then self.jump = { from = self.pos, to = to, t = -WAIT } end
  end
end

-- The stream and its stones: drawn before the game, so that its lower card
-- lies over the water.
function Trail:draw_back()
  if not self.xs then return end
  ui.set(ui.c.water)
  g.rectangle("fill", 0, WATER_Y, ui.W, ui.H - WATER_Y)
  ui.set(ui.c.white, 0.35)
  g.setLineWidth(2)
  for i = 0, 7 do
    local x = (i * 90 + self.clock * 12) % 720 - 40
    g.line(x, WATER_Y + 12 + (i % 3) * 14, x + 26, WATER_Y + 12 + (i % 3) * 14)
  end
  g.setLineWidth(1)
  ui.set(ui.c.grass)
  g.rectangle("fill", 0, WATER_Y - 4, 48, ui.H - WATER_Y + 4)
  g.rectangle("fill", ui.W - 48, WATER_Y - 4, 48, ui.H - WATER_Y + 4)
  ui.set(ui.c.hill)
  g.rectangle("fill", 0, WATER_Y - 4, 48, 5)
  g.rectangle("fill", ui.W - 48, WATER_Y - 4, 48, 5)
  local r = self.stone_r
  for i = 1, self.total - 1 do
    local x = self.xs[i]
    ui.set(i <= self.pos and ui.c.earth or ui.c.shade)
    g.ellipse("fill", x, STONE_Y, r, r * 0.55)
    ui.set(ui.c.ink, 0.6)
    g.setLineWidth(2)
    g.ellipse("line", x, STONE_Y, r, r * 0.55)
    g.setLineWidth(1)
  end
end

-- The bird: drawn after the game, so that it is never hidden.
function Trail:draw_bird()
  if not self.xs then return end
  local x, y = self.xs[self.pos] or 24, STONE_Y - 29 * BIRD
  local mood = self.total > 0 and self.pos >= self.total and "happy" or "idle"
  local j = self.jump
  if j and j.t > 0 then
    local u = math.min(1, j.t / JUMP)
    local from, to = self.xs[j.from] or 24, self.xs[j.to] or 616
    x = from + (to - from) * u
    y = y - math.sin(u * math.pi) * (22 + math.abs(to - from) * 0.12)
  end
  ui.guide(x, y, BIRD, mood, self.clock)
end

return Trail
