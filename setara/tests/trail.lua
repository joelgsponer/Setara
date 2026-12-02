-- The bird trail (core/trail.lua): in the games that show it, the bird hops
-- one stone forward per point and stands on the far bank when the round is
-- over. The round starts with the game itself, never with a warm-up.
local t = ...
t.wait(2) t.skip_tutorial()

local function right_dir(e)
  for dir, slot in pairs(e.slots) do if slot.right then return dir end end
end

-- Listen and Pick (Word Stall): one hop per right answer
local play = t.start_round("en-1", "word_stall", 1)
assert(play.trail, "listen_pick shows the bird trail")
t.press("a") t.wait(0.5)
assert(play.state == "main", "the game starts at once, not " .. tostring(play.state))
local e = play.engine
assert(play.trail.pos == 0, "the bird starts on the near bank")
t.wait(1) t.press(right_dir(e)) t.wait(1.6)
assert(play.trail.pos == 1, "one point, one hop: pos " .. tostring(play.trail.pos))
t.shot("trail_1_listen_pick_one_point")
local guard = 0
while play.state ~= "result" and guard < 80 do
  guard = guard + 1
  if e.phase == "ask" and e.slots then t.press(right_dir(e)) end
  t.wait(0.4)
  if e.quiz:finished() and play.state ~= "result" then t.shot("trail_2_far_bank") end
end
assert(play.state == "result", "the round ended")
assert(play.trail.pos == play.trail.total, "the bird stands on the far bank")
t.app.pop()

-- Pairs: one hop per pair found
play = t.start_round("fa-1", "verse_corner", 1)
assert(play.trail, "pairs shows the bird trail")
t.press("a") t.wait(0.5)
e = play.engine
local function partner(i)
  for k, c in ipairs(e.cards) do if k ~= i and c.pair == e.cards[i].pair then return k end end
end
local function go(i)
  local n = 0
  while e.cards[e.cur].row ~= e.cards[i].row do
    t.press(e.cards[e.cur].row < e.cards[i].row and "down" or "up") n = n + 1 assert(n < 20)
  end
  while e.cur ~= i do t.press(e.cur < i and "right" or "left") n = n + 1 assert(n < 20) end
end
go(1) t.press("a") t.wait(0.3) go(partner(1)) t.press("a") t.wait(1.6)
assert(play.trail.pos == 1, "a pair found, one hop: pos " .. tostring(play.trail.pos))
t.shot("trail_3_pairs_one_pair")
t.app.pop()

-- The games without the trail keep their own screen
play = t.start_round("en-1", "sound_catcher", 1)
assert(not play.trail, "catch has its own dots, no trail")
t.app.pop()
