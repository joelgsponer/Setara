-- Plays one round: spoken introduction, the game, the stars. A lesson starts
-- with the game the child picked: there is no warm-up round before it (Joel,
-- 2 December 2026: children were confused by a practice they had not chosen).
local ui = require("core.ui")
local text = require("core.text")
local audio = require("core.audio")
local sfx = require("core.sfx")
local store = require("core.store")
local packs = require("core.packs")
local engines = require("engines")
local Trail = require("core.trail")
local g = love.graphics

local Play = {}
Play.__index = Play

local SHARE_AFTER = 600 -- seconds of play before the guide suggests passing the device on

-- opts: pack, game, round_id, pair, review (false to skip "look and listen")
function Play.new(opts)
  local self = setmetatable({}, Play)
  self.pack, self.game, self.round_id, self.pair = opts.pack, opts.game, opts.round_id, opts.pair
  self.want_review = opts.review ~= false
  self.level_pack = opts.level_pack
  self.t, self.elapsed = 0, 0
  self.player = 1
  return self
end

local function make_ctx(self, pack)
  local ctx = { root = pack.root, pack = pack, pair = self.pair, top = 40 }
  ctx.say = function(clips, opts) audio.say(packs.clips(pack, clips), opts) end
  ctx.next_player = function()
    if self.pair then self.player = 3 - self.player end
    ctx.player = self.player
  end
  ctx.player = self.player
  return ctx
end

function Play:enter()
  local round, err = packs.round(self.pack, self.round_id)
  -- Two children on one device: picture-picking rounds become a duel.
  local id = round and round.engine
  -- Two players race in a duel, except where the choices are read aloud first:
  -- there they take turns, so nobody has to read to answer.
  local read_aloud = false
  for _, item in ipairs(round and round.items or {}) do
    for _, choice in ipairs(item.choices or {}) do
      if type(choice) == "table" and choice.audio then read_aloud = true end
    end
  end
  if self.pair and (id == "listen_pick") and not read_aloud then id = "duel" end
  local mod = round and (engines.get(id) or engines.get(round.engine))
  if not round or not mod then
    store.log("round " .. tostring(self.round_id) .. ": " .. tostring(err or "no engine"))
    self.failed = true
    return
  end
  self.round = round
  self.ctx = make_ctx(self, self.pack)
  self.engine = mod.new(round, self.ctx)
  -- the bird on the stones at the bottom, one hop per point (core/trail.lua)
  -- "card": the game has a card in the middle of the bottom edge; a game
  -- may say per round with .lower_card
  if mod.trail and self.engine.progress then
    local card = mod.trail == "card"
    if self.engine.lower_card ~= nil then card = self.engine.lower_card end
    self.trail = Trail.new(card)
  end
  self.state = "intro"
  audio.say(packs.clips(self.pack, round.intro_audio), { after = 0.3 })
end

function Play:leave()
  audio.stop()
  sfx.stop_loop()
  ui.clear_images()
  if self.elapsed > 5 then
    store.add_minutes(self.pack.subject or "other", self.elapsed)
    self.elapsed = 0
    store.save_stats()
  end
end

-- Look and listen: before a round that was never finished, every new thing
-- is shown once with its word and its Dari meaning. Teach, then ask.
function Play:make_learn()
  if not self.want_review or store.stars(self.round_id) > 0 then return nil end
  local engine = self.round.engine
  if engine ~= "listen_pick" and engine ~= "duel" then return nil end
  local cards, seen = {}, {}
  for _, item in ipairs(self.round.items or {}) do
    local answer
    for _, c in ipairs(type(item.choices) == "table" and item.choices or {}) do
      if type(c) == "table" and c.id == item.answer then answer = c end
    end
    -- only where the answer is a picture and the question is its word
    if answer and answer.img and not item.show and not seen[answer.id]
      and type(item.prompt_audio) == "table" and #item.prompt_audio > 0 then
      seen[answer.id] = true
      local clips = {}
      for _, c in ipairs(item.prompt_audio) do clips[#clips + 1] = c end
      for _, c in ipairs(type(item.help_audio) == "table" and item.help_audio or {}) do clips[#clips + 1] = c end
      cards[#cards + 1] = { thing = answer, clips = clips }
    end
  end
  if #cards < 2 or #cards > 10 then return nil end
  return cards
end

function Play:learn_show(i)
  self.learn_i, self.learn_t = i, 0
  self.ctx.say(self.learn[i].clips)
end

function Play:to_main()
  self.learn = self.learn == nil and self:make_learn() or self.learn
  if self.learn and not self.learn_done then
    self.state = "learn"
    self:learn_show(1)
  else
    self.state = "main"
    self.engine:start()
  end
end

function Play:learn_next()
  audio.stop()
  if self.learn_i < #self.learn then
    self:learn_show(self.learn_i + 1)
  else
    self.learn_done = true
    self:to_main()
  end
end

function Play:begin()
  if self.state ~= "intro" then return end
  self:to_main()
end

function Play:active()
  if self.state == "main" then return self.engine end
end

function Play:finish()
  local stars = math.max(1, math.min(3, self.engine:stars() or 1))
  local attempts, correct = 0, 0
  if self.engine.counts then attempts, correct = self.engine:counts() end
  self.stars = stars
  self.state, self.t = "result", 0
  self.shown = 0
  store.set_stars(self.round_id, stars)
  store.count_round(self.round_id, attempts or 0, correct or 0, self.elapsed, stars)
  store.add_minutes(self.pack.subject or "other", self.elapsed)
  self.elapsed = 0
  store.progress.last = { subject = self.pack.subject, level = self.pack.level }
  store.save()
  self.share = app.play_seconds > SHARE_AFTER
  if self.share then app.play_seconds = 0 end
  local praise = packs.string("praise_" .. stars)
  local clips = {}
  for _, c in ipairs(praise.audio or {}) do clips[#clips + 1] = c end
  if self.share then
    for _, c in ipairs(packs.string("pass_on").audio or {}) do clips[#clips + 1] = c end
  end
  audio.say(clips)
end

function Play:update(dt)
  self.t = self.t + dt
  if self.failed then
    app.pop()
    return
  end
  if self.state ~= "result" then
    self.elapsed = self.elapsed + dt
    app.play_seconds = app.play_seconds + dt
  end
  -- Steps that follow a spoken sentence wait by watching the speech, not by a
  -- callback: speech that is cut off must never leave the round standing.
  if self.state == "intro" and not audio.busy() then
    self:begin()
  end
  if self.state == "learn" then
    -- goes on by itself a moment after the word was said; A goes on at once
    if audio.busy() then self.learn_t = 0 else self.learn_t = self.learn_t + dt end
    if self.learn_t > 1.2 then self:learn_next() end
  end
  local e = self:active()
  if e then
    e:update(dt)
    if self.trail then self.trail:update(dt, e:progress()) end
    if e.finished then self:finish() end
  elseif self.state == "result" then
    local want = math.min(self.stars, math.floor(self.t / 0.45))
    if want > self.shown then
      self.shown = want
      sfx.play("star")
    end
  end
end

function Play:next_round()
  local rounds = self.game.rounds
  local at = 1
  for i, id in ipairs(rounds) do if id == self.round_id then at = i end end
  for step = 1, #rounds do
    local id = rounds[(at + step - 1) % #rounds + 1]
    if store.stars(id) < 3 then return id end
  end
  return rounds[at % #rounds + 1]
end

function Play:input(b)
  if self.failed then return end
  if self.state == "result" then
    if self.t < 0.8 then return end
    if b == "a" then
      -- go on along the guided path of the level; without one, the next round of this game
      local game, id = require("core.path").next_step(self.level_pack)
      if game and id then
        app.replace(Play.new({ pack = game.pack or self.level_pack, game = game, round_id = id, pair = self.pair,
          level_pack = self.level_pack }))
      else
        app.replace(Play.new({ pack = self.pack, game = self.game, round_id = self:next_round(), pair = self.pair,
          level_pack = self.level_pack }))
      end
    elseif b == "b" then
      app.pop()
    end
    return
  end
  local e = self:active()
  if b == "start" then
    app.push(require("scenes.pause").new())
  elseif e and e.uses and e.uses[b] then
    e:input(b)
  elseif b == "b" then
    app.pop()
  elseif self.state == "intro" then
    if b == "a" then
      audio.stop()
      self:begin()
    end
  elseif self.state == "learn" then
    if b == "a" or b == "right" then self:learn_next()
    elseif b == "x" or b == "y" then self.learn_t = 0 self.ctx.say(self.learn[self.learn_i].clips, { slow = b == "x" })
    elseif b == "left" and self.learn_i > 1 then audio.stop() self:learn_show(self.learn_i - 1) end
  elseif e then
    if b == "x" then e:again(true)
    elseif b == "y" then e:help()
    else e:input(b) end
  end
end

local function draw_hud(self, e)
  ui.set(ui.c.paper)
  g.rectangle("fill", 0, 0, ui.W, 36)
  ui.set(ui.c.line)
  g.rectangle("fill", 0, 36, ui.W, 2)
  if e and e.progress then
    local done, total = e:progress()
    ui.progress(done, total, 120, 18, 400)
  end
  if self.pair and not (e and e.uses) then
    for p = 1, 2 do
      local x = p == 1 and 566 or 606
      local on = self.player == p
      ui.set(on and ui.c[self.pack.subject or "en"] or ui.c.line)
      g.circle("fill", x, 18, on and 13 or 9)
      ui.set(ui.c.white)
      text.centered("bold", tostring(p), x - 12, 6, 24, 24, 20)
    end
  end
end

function Play:draw()
  ui.background()
  if self.failed then return end
  local color = ui.c[self.pack.subject or "en"] or ui.c.en
  if self.state == "intro" then
    ui.background(ui.mix(ui.c.bg, color, 0.15))
    ui.guide(320, 190, 2.4, "talk", self.t)
    if self.game.icon then
      ui.card(40, 300, 110, 110)
      ui.thing(self.game.icon, self.pack.root, 46, 306, 98, 98)
    end
    ui.set(ui.c.ink)
    text.print(self.game.title_en or "", 170, 318, 300, "left", 24, true)
    if self.game.title_fa and self.game.title_fa[1] and text.locale ~= "en" then
      text.fa(self.game.title_fa, 170, 348, 430, 30, "right", true)
    end
    ui.badge("a", 600, 440, 16)
  elseif self.state == "result" then
    ui.background(ui.mix(ui.c.bg, ui.c.gold, 0.18))
    for i = 1, 3 do
      local filled = i <= self.shown
      local pop = 0
      if filled then
        local age = self.t - i * 0.45
        pop = math.max(0, 1 - age * 3) * 14
      end
      ui.star(320 + (i - 2) * 120, 130, 44 + pop, filled)
    end
    ui.guide(320, 290, 2.2, "happy", self.t)
    if self.share then
      -- two children: time to pass the device on
      for i = 0, 1 do
        ui.set(i == 0 and ui.c.en or ui.c.fa)
        g.circle("fill", 500 + i * 46, 280, 16)
        g.rectangle("fill", 484 + i * 46, 298, 32, 36, 8, 8)
      end
      ui.arrow("right", 523, 316, 9, ui.c.ink)
    end
    ui.badge("a", 560, 430, 18)
    ui.arrow("right", 596, 430, 10, ui.c.ink)
    ui.badge("b", 80, 430, 18)
    ui.arrow("left", 44, 430, 10, ui.c.ink)
  elseif self.state == "learn" then
    local card = self.learn[self.learn_i]
    ui.background(ui.mix(ui.c.bg, color, 0.12))
    draw_hud(self, nil)
    ui.progress(self.learn_i, #self.learn, 120, 18, 400)
    local speaking = audio.busy()
    ui.card(190, 70, 260, 260, { border = speaking and ui.c.gold or ui.c.ink, width = speaking and 6 or 4, radius = 16 })
    ui.thing(card.thing, self.pack.root, 200, 80, 240, 240)
    ui.speaker(320, 372, 56, speaking and self.t or nil, ui.c.ink)
    ui.speaker(26, 20, 26, nil, ui.c.ink)
    ui.badge("x", 54, 20, 11)
    ui.badge("a", 560, 430, 16 + (speaking and 0 or math.sin(self.t * 5) * 2))
    ui.arrow("right", 596, 430, 10, ui.c.ink)
  else
    local e = self:active()
    if e and self.trail then self.trail:draw_back() end
    if e then e:draw() end
    if e and self.trail then self.trail:draw_bird() end
    draw_hud(self, e)
    -- Always in the same corner: X says it again. (In a duel X is an answer button.)
    if e and not (e.uses and e.uses.x) then
      ui.speaker(26, 20, 26, nil, ui.c.ink)
      ui.badge("x", 54, 20, 11)
    end
  end
end

return Play
