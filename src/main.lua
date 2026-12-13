-- AZ Wings 1.0.0 by Azrael
-- Big cartoon wings on your back: fly, glide, dash and do a wing gust.
-- Press J (or type /wings) for the menu. Original code and art, MIT license.

local render = require("lib.render")

local TAG = "\u{00A7}b[AZ Wings]\u{00A7}r "
local function say(msg) chat.print(TAG .. msg) end

---------------------------------------------------------------------------
-- Settings (kept in storage so they stay after the game closes)
---------------------------------------------------------------------------

local DEFAULTS = {
  enabled = true, style = "feather", color = "white", size = 1.0, outline = true, fpTips = true,
  stamina = true, noFall = true, doubleTap = true, holdFlap = true, dash = true,
  glide = 0.10, flapPower = 0.46,
  gustDamage = true, gustRadius = 4.5, spareFriendly = true, particles = true, whoosh = true,
  sounds = true, pauseButtons = true,
}

storage.cfg = storage.cfg or {}
local cfg = storage.cfg
for k, v in pairs(DEFAULTS) do
  if cfg[k] == nil then cfg[k] = v end
end
local function save() mod.save() end

local function rgb(r, g, b) return { r, g, b } end
local COLORS = {
  { id = "white", name = "White", main = rgb(246, 246, 250), light = rgb(255, 255, 255), dark = rgb(206, 216, 236) },
  { id = "black", name = "Black", main = rgb(48, 44, 58), light = rgb(84, 78, 100), dark = rgb(26, 24, 34) },
  { id = "red", name = "Red", main = rgb(214, 44, 44), light = rgb(246, 112, 100), dark = rgb(140, 18, 30) },
  { id = "gold", name = "Gold", main = rgb(246, 196, 52), light = rgb(255, 234, 140), dark = rgb(214, 140, 24) },
  { id = "purple", name = "Purple", main = rgb(146, 72, 206), light = rgb(198, 150, 246), dark = rgb(84, 34, 140) },
  { id = "blue", name = "Blue", main = rgb(60, 130, 236), light = rgb(150, 200, 255), dark = rgb(30, 70, 170) },
  { id = "pink", name = "Pink", main = rgb(250, 140, 200), light = rgb(255, 200, 230), dark = rgb(220, 80, 150) },
  { id = "green", name = "Green", main = rgb(70, 196, 96), light = rgb(160, 240, 160), dark = rgb(30, 120, 60) },
  { id = "rainbow", name = "Rainbow", main = rgb(246, 246, 250), light = rgb(255, 255, 255), dark = rgb(206, 216, 236) },
}
local function findColor(id)
  id = tostring(id or ""):lower()
  for i, c in ipairs(COLORS) do
    if c.id == id or c.name:lower() == id then return c, i end
  end
  return nil
end

local function shade(c, f) return { math.floor(c[1] * f), math.floor(c[2] * f), math.floor(c[3] * f) } end

local function palette()
  local c = findColor(cfg.color) or COLORS[1]
  return {
    main = c.main, light = c.light, dark = c.dark,
    bone = shade(c.dark, 0.7), skin2 = shade(c.main, 0.82), claw = rgb(250, 244, 226),
  }, c.id == "rainbow"
end

local STYLES = { { "feather", "Feathered" }, { "demon", "Demon (bat)" } }
local function styleName(id)
  for _, s in ipairs(STYLES) do if s[1] == id then return s[2] end end
  return STYLES[1][2]
end

-- mobs the gust leaves alone when "Spare villagers & pets" is on
local FRIENDLY = {}
for _, t in ipairs({ "villager", "wandering_trader", "iron_golem", "snow_golem", "allay", "cat", "wolf", "parrot",
  "horse", "donkey", "mule", "llama", "trader_llama", "camel", "axolotl", "sniffer", "armadillo", "happy_ghast" }) do
  FRIENDLY["minecraft:" .. t] = true
end

---------------------------------------------------------------------------
-- Game commands (only in your own worlds: singleplayer and LAN worlds you host)
---------------------------------------------------------------------------

local cmdWarned = false
local function canCmd()
  local ok, sp = pcall(game.isSingleplayer)
  return ok and sp == true
end
local function run(c)
  if not canCmd() then return false end
  local ok = pcall(commands.run, c)
  return ok
end

local NOFALL_ADD = "attribute @s minecraft:fall_damage_multiplier modifier add az_wings:no_fall -1 add_multiplied_total"
local NOFALL_REMOVE = "attribute @s minecraft:fall_damage_multiplier modifier remove az_wings:no_fall"

local function wantNoFall() return cfg.enabled and cfg.noFall end
local function syncNoFall()
  if not player.exists() then return end
  if wantNoFall() then run(NOFALL_ADD) else run(NOFALL_REMOVE) end
end

---------------------------------------------------------------------------
-- Flight
---------------------------------------------------------------------------

local fly = { on = false, airTicks = 0, autoFlap = 0, dash = 0, dashCd = 0, sprintPrev = false, groundTicks = 0 }
local stamina = 100
local flapRequest = false
local lastJump = -10
local anim = { flapStart = -10, gustStart = -10, flapLen = 0.42 }
local gustFx = nil -- { x, y, z, start, yaw }
local gustCd = 0
local whooshUntil = -10
local tiredUntil = -10

local function now() return timer.time() end
local function play(id, vol, pitch)
  if cfg.sounds then pcall(sound.play, id, vol or 1, pitch or 1) end
end

local function canAct()
  if not cfg.enabled or not player.exists() then return false end
  local gm = player.gamemode()
  return gm ~= "spectator"
end

local function useStamina(n)
  if not cfg.stamina then return true end
  if stamina < n then
    tiredUntil = now() + 1.2
    return false
  end
  stamina = stamina - n
  return true
end

local function flapAnim(len)
  anim.flapStart = now()
  anim.flapLen = len or 0.42
end

local function doFlap()
  if not useStamina(9) then return false end
  local vx, vy, vz = player.velocity()
  vy = math.max(vy, 0) * 0.3 + cfg.flapPower
  player.setVelocity(vx, vy, vz)
  flapAnim(0.42)
  play("entity.ender_dragon.flap", 0.35, 1.7)
  return true
end

local function takeOff()
  if not canAct() then return false end
  if player.isFlying() then say("You're already flying in creative. Double-tap jump to stop, then try again."); return false end
  if not useStamina(10) then ui.notify("AZ Wings", "Too tired to take off. Rest on the ground."); return false end
  fly.on = true
  fly.airTicks = 0
  fly.autoFlap = 6
  fly.dash = 0
  local vx, _, vz = player.velocity()
  player.setVelocity(vx, 0.85, vz)
  flapRequest = false
  flapAnim(0.5)
  play("entity.ender_dragon.flap", 0.5, 1.4)
  return true
end

local function land(quiet)
  if not fly.on then return end
  fly.on = false
  fly.dash = 0
  flapRequest = false
  if not quiet then play("block.wool.step", 0.6, 1.2) end
end

local function toggleFly()
  if fly.on then land() else takeOff() end
end

local function setEnabled(on)
  if on == nil then on = not cfg.enabled end
  cfg.enabled = on
  if not on then land(true) end
  save()
  syncNoFall()
end

on("key", function(e)
  if e.screen ~= nil or e.key ~= "space" or e.action ~= "press" then return end
  if not canAct() then return end
  local t = now()
  if fly.on then
    flapRequest = true
  elseif cfg.doubleTap and t - lastJump < 0.45 and player.gamemode() ~= "creative" then
    takeOff()
  end
  lastJump = t
end)

local function keyDown(k)
  local ok, v = pcall(keys.isDown, k)
  return ok and v
end

on("tick", function()
  if gustCd > 0 then gustCd = gustCd - 1 end
  if not player.exists() then fly.on = false; return end
  local ground = player.isOnGround()
  if not cfg.enabled then fly.on = false; return end
  if ground and not fly.on then
    stamina = math.min(100, stamina + 2.5)
  end
  if not fly.on then return end

  if player.isFlying() or player.isSwimming() or player.gamemode() == "spectator" or player.health() <= 0 then
    land(true); return
  end
  fly.airTicks = fly.airTicks + 1
  if ground then
    fly.groundTicks = fly.groundTicks + 1
    if fly.airTicks > 6 and fly.groundTicks > 1 then land(); return end
  else
    fly.groundTicks = 0
  end

  -- flapping: tap jump, or hold it to keep flapping
  if fly.autoFlap > 0 then fly.autoFlap = fly.autoFlap - 1 end
  if flapRequest or (cfg.holdFlap and keyDown("space") and fly.autoFlap <= 0) then
    if doFlap() then fly.autoFlap = 7 end
  end
  flapRequest = false

  -- dash: press sprint (Ctrl) while flying
  if fly.dashCd > 0 then fly.dashCd = fly.dashCd - 1 end
  local sprintNow = keyDown("left.control") or keyDown("right.control") or player.isSprinting()
  if cfg.dash and sprintNow and not fly.sprintPrev and fly.dashCd <= 0 and fly.dash <= 0 then
    if useStamina(22) then
      fly.dash = 10
      fly.dashCd = 16
      flapAnim(0.35)
      play("entity.breeze.idle_air", 0.8, 1.6)
      play("entity.player.attack.sweep", 0.4, 1.6)
    end
  end
  fly.sprintPrev = sprintNow

  local vx, vy, vz = player.velocity()
  local yaw = math.rad(player.yaw())
  local pitch = math.rad(player.pitch())
  local fx, fz = -math.sin(yaw), math.cos(yaw)
  local lx, lz = math.cos(yaw), math.sin(yaw)
  if fly.dash > 0 then
    fly.dash = fly.dash - 1
    local sp = 1.05
    vx = fx * math.cos(pitch) * sp
    vz = fz * math.cos(pitch) * sp
    vy = -math.sin(pitch) * sp * 0.8 + 0.07
  else
    local f = (keyDown("w") and 1 or 0) - (keyDown("s") and 1 or 0)
    local st = (keyDown("a") and 1 or 0) - (keyDown("d") and 1 or 0)
    if f ~= 0 or st ~= 0 then
      local tx, tz = fx * f + lx * st * 0.7, fz * f + lz * st * 0.7
      local l = math.sqrt(tx * tx + tz * tz)
      local speed = 0.42
      tx, tz = tx / l * speed, tz / l * speed
      vx = vx + (tx - vx) * 0.18
      vz = vz + (tz - vz) * 0.18
    end
    -- glide: fall slowly, hold sneak to dive
    local diving = keyDown("left.shift") or player.isSneaking()
    -- the game adds gravity (0.08) after this, so aim a little higher
    local minVy = diving and -0.9 or -cfg.glide
    if vy < minVy then vy = minVy + (diving and 0 or 0.075) end
  end
  player.setVelocity(vx, vy, vz)
end)

---------------------------------------------------------------------------
-- Wing gust (cartoon: a puff of wind pushes mobs back)
---------------------------------------------------------------------------

local function gust()
  if not canAct() then return false end
  if gustCd > 0 then return false end
  if not useStamina(15) then ui.notify("AZ Wings", "Too tired for a gust. Rest on the ground."); return false end
  gustCd = 16
  local t = now()
  anim.gustStart = t
  flapAnim(0.4)
  local x, y, z = player.pos()
  gustFx = { x = x, y = y, z = z, start = t, yaw = player.yaw() }
  if cfg.whoosh then whooshUntil = t + 0.9 end
  play("entity.breeze.wind_burst", 0.9, 1.15)
  play("entity.player.attack.sweep", 0.5, 0.8)
  if fly.on then
    local vx, vy, vz = player.velocity()
    player.setVelocity(vx, math.max(vy, 0.25), vz)
  end

  if not canCmd() then
    if not cmdWarned then
      cmdWarned = true
      say("On servers the gust is only a look: pushing mobs needs your own world.")
    end
    return true
  end
  local name = player.name()
  local R = cfg.gustRadius
  local targets = {}
  local ok, list = pcall(world.entities, R + 2)
  if ok and type(list) == "table" then
    for _, e in ipairs(list) do
      if #targets >= 16 then break end
      if e.health and not e.isPlayer and e.uuid and (e.distance or 99) <= R
        and e.type ~= "minecraft:armor_stand" and not (cfg.spareFriendly and FRIENDLY[e.type]) then
        targets[#targets + 1] = e.uuid
      end
    end
  end
  for _, id in ipairs(targets) do
    if cfg.gustDamage then
      run("damage " .. id .. " 2 minecraft:player_attack by " .. name)
    end
  end
  local push = "execute as %s at @s facing entity " .. name ..
    " feet rotated ~ 0 positioned ^ ^ ^-0.6 if block ~ ~ ~ #minecraft:replaceable if block ~ ~1 ~ #minecraft:replaceable run tp @s ~ ~0.12 ~"
  for step = 1, 5 do
    timer.after(step * 0.05, function()
      for _, id in ipairs(targets) do run(string.format(push, id)) end
    end)
  end
  if cfg.particles then
    run("particle minecraft:gust_emitter_small ~ ~0.8 ~ 0 0 0 0 1")
    run("particle minecraft:cloud ~ ~0.9 ~ 1.6 0.25 1.6 0.04 24")
    for k = 0, 3 do
      local a = k * math.pi / 2 + 0.6
      run(string.format("particle minecraft:gust ~%.2f ~1 ~%.2f 0 0 0 0 1", math.cos(a) * R * 0.6, math.sin(a) * R * 0.6))
    end
  end
  return true
end

---------------------------------------------------------------------------
-- Pose and drawing
---------------------------------------------------------------------------

local FOLDED = { sweep = 30, lift = 58, roll = 14, elbow = -125, wrist = -16, spread = 0.75 }
local GLIDE = { sweep = 14, lift = 6, roll = 58, elbow = -4, wrist = -8, spread = 1 }
local pose = {}
for k, v in pairs(FOLDED) do pose[k] = v end

local function targetPose(t)
  local p = {}
  local src = fly.on and GLIDE or FOLDED
  for k, v in pairs(src) do p[k] = v end
  if fly.on then
    p.lift = p.lift + math.sin(t * 2.6) * 5
    p.wrist = p.wrist + math.sin(t * 2.6 - 0.7) * 6
  else
    p.lift = p.lift + math.sin(t * 1.6) * 1.5
  end
  local fa = (t - anim.flapStart) / anim.flapLen
  if fa >= 0 and fa < 1 then
    local ph = fa * 2 * math.pi
    local w = math.sin(fa * math.pi) -- ease in and out
    local flap = { sweep = 10 + 8 * math.sin(ph), lift = 10 + 50 * math.cos(ph), roll = 44,
      elbow = -4 - 14 * math.sin(ph), wrist = -6 + 24 * math.cos(ph - 0.7), spread = 1 }
    for k, v in pairs(flap) do p[k] = p[k] + (v - p[k]) * math.min(1, w * 1.6) end
  end
  local ga = (t - anim.gustStart) / 0.45
  if ga >= 0 and ga < 1 then
    local w = math.sin(ga * math.pi)
    p.sweep = p.sweep + (-30 - p.sweep) * w
    p.lift = p.lift + (30 - p.lift) * w
    p.roll = p.roll + (20 - p.roll) * w
    p.spread = 1
  end
  return p
end

local debugPose = nil -- tests can freeze a pose through mod.export
local prev, cur, bodyYaw
local function angleDiff(a, b)
  local d = (a - b) % 360
  if d > 180 then d = d - 360 end
  return d
end

on("tick", function()
  if not player.exists() then prev, cur, bodyYaw = nil, nil, nil; return end
  local x, y, z = player.pos()
  prev = cur or { x, y, z }
  cur = { x, y, z }
  local yaw = player.yaw()
  bodyYaw = bodyYaw or yaw
  local dx, dz = cur[1] - prev[1], cur[3] - prev[3]
  if dx * dx + dz * dz > 0.0004 and not fly.on then
    local moveYaw = math.deg(math.atan(-dx, dz))
    if math.abs(angleDiff(moveYaw, yaw)) < 100 then
      bodyYaw = bodyYaw + angleDiff(moveYaw, bodyYaw) * 0.35
    end
  end
  local d = angleDiff(yaw, bodyYaw)
  if d > 50 then bodyYaw = yaw - 50 elseif d < -50 then bodyYaw = yaw + 50 end
  bodyYaw = bodyYaw + angleDiff(yaw, bodyYaw) * (fly.on and 0.3 or 0.08)
end)

local lastFrame = nil
on("render_world", function(view)
  if not player.exists() then return end
  local t = now()
  -- the gust swirl shows even when wings are drawn off-screen
  if gustFx then
    local age = (t - gustFx.start) / 0.8
    if age >= 1 then gustFx = nil
    else render.drawGust(view, { x = gustFx.x, y = gustFx.y, z = gustFx.z, age = age, radius = cfg.gustRadius * 0.8, yaw = gustFx.yaw }) end
  end
  if not cfg.enabled or not (cur and prev and bodyYaw) then return end
  if player.gamemode() == "spectator" then return end
  if debugPose then
    for key, v in pairs(debugPose) do pose[key] = v end
  end

  local dt = lastFrame and math.min(0.1, t - lastFrame) or 0.016
  lastFrame = t
  local target = debugPose or targetPose(t)
  local k = 1 - math.exp(-dt * 12)
  for key, v in pairs(target) do pose[key] = pose[key] + (v - pose[key]) * k end

  local pt = view.partialTick or 1
  local x = prev[1] + (cur[1] - prev[1]) * pt
  local y = prev[2] + (cur[2] - prev[2]) * pt
  local z = prev[3] + (cur[3] - prev[3]) * pt
  local ex, ey, ez = x, y + 1.62, z
  local ddx, ddy, ddz = view.x - ex, view.y - ey, view.z - ez
  local firstPerson = (ddx * ddx + ddy * ddy + ddz * ddz) < 0.36

  local lvl = 15
  local okL, l = pcall(world.light, math.floor(x), math.floor(y + 1), math.floor(z))
  if okL and type(l) == "number" then lvl = l end
  local pal, rainbow = palette()
  local o = {
    x = x, y = y, z = z, bodyYaw = bodyYaw, sneaking = player.isSneaking(),
    pose = pose, size = cfg.size * 1.15, style = cfg.style, pal = pal, rainbow = rainbow,
    outline = cfg.outline, light = 0.35 + 0.65 * (lvl / 15),
  }
  if firstPerson then
    -- in first person only the wing tips show, swung forward at the sides of the screen
    local busy = fly.on or (t - anim.gustStart) < 0.45
    if not (cfg.fpTips and busy) then return end
    local fp = {}
    for key, v in pairs(pose) do fp[key] = v end
    fp.sweep = fp.sweep - 72
    fp.lift = fp.lift + 32
    fp.roll = math.min(fp.roll, 30)
    o.pose = fp
    o.x, o.y, o.z = view.x, view.y - 1.62, view.z
    o.bodyYaw = camera.yaw()
    o.firstPerson = true
    o.sneaking = false
  end
  render.drawWings(view, o, t)
end)

---------------------------------------------------------------------------
-- HUD: stamina bar, gust "WHOOSH!", tired hint
---------------------------------------------------------------------------

hud.add("az_wings", function(ctx)
  if not cfg.enabled or not player.exists() then return end
  local t = now()
  local W, H = ctx.width, ctx.height
  if cfg.stamina and (fly.on or stamina < 100) then
    local bw = 82
    local x0 = math.floor(W / 2 - bw / 2)
    local y0 = H - 66
    ctx:rect(x0 - 1, y0 - 1, bw + 2, 7, "#A0101018")
    local f = stamina / 100
    local col = f > 0.5 and "#FFE27A" or (f > 0.2 and "#FFB04A" or "#FF5A4A")
    ctx:rect(x0, y0, math.floor(bw * f), 5, col)
    ctx:rect(x0, y0, math.floor(bw * f), 1, "#FFFFFFAA")
    ctx:text("\u{00A7}fwings", x0 - 30, y0 - 2, "white")
  end
  if t < tiredUntil then
    ctx:centeredText("Too tired! Land to rest your wings.", W / 2, H - 80, "#FFB04A")
  end
  if t < whooshUntil then
    local a = (whooshUntil - t) / 0.9
    ctx:push()
    ctx:translate(W / 2, H / 2 - 34)
    ctx:scale(1.6 + (1 - a) * 0.8)
    ctx:rotate(-8)
    ctx:centeredText("WHOOSH!", 0, 0, util.alpha("#BFF4FF", math.max(0.1, a)))
    ctx:pop()
  end
end)

---------------------------------------------------------------------------
-- Menu
---------------------------------------------------------------------------

local tab = "wings"
local HELP = {
  "KEYS (change them in Mods > AZ Wings > Settings)",
  "J  open this menu          H  wings on / off",
  "G  take off / land          R  wing gust",
  "Double-tap Space  take off",
  "Space  flap up (hold it to keep flapping)",
  "Shift  dive down faster     Ctrl  dash forward",
  "W A S D  steer while gliding",
  "",
  "Press F5 to see your wings in third person.",
  "Wings out = no fall damage (in your own worlds).",
  "Stamina refills when you stand on the ground.",
  "Touch: open the pause menu for Wings buttons.",
  "Chat: /wings help",
}

local menu
menu = ui.screen({
  title = "AZ Wings",
  pause = false,
  init = function(s)
    local W, H = s.width, s.height
    local cx = math.floor(W / 2)
    local tabs = { { "wings", "Wings" }, { "flight", "Flight" }, { "gust", "Gust" }, { "help", "Help" } }
    local tw = math.min(76, math.floor((W - 20) / #tabs) - 2)
    local tx = cx - math.floor(#tabs * (tw + 2) / 2)
    for i, tb in ipairs(tabs) do
      s:button({ text = (tab == tb[1]) and ("> " .. tb[2] .. " <") or tb[2],
        x = tx + (i - 1) * (tw + 2), y = 18, width = tw, height = 20,
        onClick = function() tab = tb[1]; s:rebuild() end })
    end
    local colW = math.min(160, math.floor((W - 24) / 2))
    local lx, rx = cx - colW - 4, cx + 4
    local top, row = 44, 23
    local function tog(x, r, label, key, after)
      s:toggle({ label = label, value = cfg[key], x = x, y = top + row * r, width = colW, height = 20,
        onChange = function(v) cfg[key] = v; save(); if after then after(v) end end })
    end
    local function btn(x, r, text, fn, tip)
      return s:button({ text = text, x = x, y = top + row * r, width = colW, height = 20, tooltip = tip, onClick = fn })
    end
    local function slider(x, r, label, key, min, max, step, fmt)
      s:slider({ label = label, min = min, max = max, step = step, value = cfg[key],
        x = x, y = top + row * r, width = colW, height = 20,
        format = function(v) return fmt(v) end,
        onChange = function(v) cfg[key] = v end })
    end

    if tab == "wings" then
      tog(lx, 0, "Wings on (H)", "enabled", function(v) setEnabled(v) end)
      btn(lx, 1, "Style: " .. styleName(cfg.style), function()
        cfg.style = (cfg.style == "feather") and "demon" or "feather"; save(); s:rebuild() end,
        "Feathered bird wings or bat-style demon wings")
      slider(lx, 2, "Size", "size", 0.6, 1.6, 0.05, function(v) return string.format("Size: %d%%", math.floor(v * 100 + 0.5)) end)
      tog(lx, 3, "Cartoon outline", "outline")
      tog(lx, 4, "Wing tips in first person", "fpTips")
      -- color grid
      local cw = math.floor((colW - 4) / 3)
      for i, c in ipairs(COLORS) do
        local col, rr = (i - 1) % 3, math.floor((i - 1) / 3)
        s:button({ text = (cfg.color == c.id) and ("[" .. c.name .. "]") or c.name,
          x = rx + col * (cw + 2), y = top + rr * row, width = cw, height = 20,
          onClick = function() cfg.color = c.id; save(); s:rebuild() end })
      end
      s:canvas({ x = rx, y = top + row * 3 + 2, width = colW, height = 40,
        render = function(ctx)
          local pal, rainbow = palette()
          local y0 = top + row * 3 + 4
          ctx:text("Color:", rx, y0 + 4, "#AAAAAA")
          local sx = rx + 36
          local cols = rainbow and { { 255, 80, 80 }, { 255, 200, 60 }, { 90, 220, 110 }, { 80, 150, 255 }, { 190, 100, 255 } }
            or { pal.light, pal.main, pal.dark }
          for i, c in ipairs(cols) do
            ctx:rect(sx + (i - 1) * 16, y0, 14, 14, util.color(c[1], c[2], c[3]))
            ctx:outline(sx + (i - 1) * 16, y0, 14, 14, "#FF202020")
          end
          ctx:text("Press F5 to see them!", rx, y0 + 22, "#FFFF88")
        end })

    elseif tab == "flight" then
      btn(lx, 0, fly.on and "Land (G)" or "Take off (G)", function()
        local up = not fly.on
        s:close()
        timer.after(0.15, function() if up then takeOff() else land() end end)
      end, "Jump into the air with a big flap")
      tog(lx, 1, "Stamina bar", "stamina")
      tog(lx, 2, "No fall damage with wings", "noFall", function() syncNoFall() end)
      tog(lx, 3, "Double-tap Space to fly", "doubleTap")
      tog(lx, 4, "Hold Space to keep flapping", "holdFlap")
      tog(rx, 0, "Ctrl dash while flying", "dash")
      slider(rx, 1, "Glide", "glide", 0.03, 0.3, 0.01, function(v)
        return string.format("Glide fall speed: %d", math.floor(v * 100 + 0.5)) end)
      slider(rx, 2, "Flap", "flapPower", 0.3, 0.7, 0.01, function(v)
        return string.format("Flap power: %d", math.floor(v * 100 + 0.5)) end)
      s:label({ text = "Space flaps, Shift dives,", x = rx, y = top + row * 3 + 4, color = "#AAAAAA" })
      s:label({ text = "W A S D steer, Ctrl dashes.", x = rx, y = top + row * 3 + 14, color = "#AAAAAA" })

    elseif tab == "gust" then
      btn(lx, 0, "Do a wing gust (R)", function()
        s:close(); timer.after(0.15, gust) end, "A cartoon puff of wind that pushes mobs back")
      tog(lx, 1, "Gust does a little damage", "gustDamage")
      slider(lx, 2, "Radius", "gustRadius", 2, 7, 0.5, function(v) return string.format("Gust reach: %.1f blocks", v) end)
      tog(lx, 3, "Spare villagers & pets", "spareFriendly")
      tog(rx, 0, "Wind particles", "particles")
      tog(rx, 1, "WHOOSH! text", "whoosh")
      tog(rx, 2, "Sounds", "sounds")
      tog(rx, 3, "Pause-menu buttons", "pauseButtons")
      s:label({ text = "Pushing mobs works in your own worlds.", x = lx, y = top + row * 4 + 6, color = "#AAAAAA" })

    elseif tab == "help" then
      for i, line in ipairs(HELP) do
        s:label({ text = line, x = cx - 150, y = top - 2 + (i - 1) * 11,
          color = (i == 1) and "#FFFF88" or ((i >= 9) and "#AAAAAA" or "white") })
      end
    end

    if tab == "help" then
      s:button({ text = "Change keys", x = cx - 154, y = H - 24, width = 150, height = 20,
        tooltip = "Opens this mod's settings, where every key can be changed",
        onClick = function() settings.open() end })
      s:button({ text = "Done", x = cx + 4, y = H - 24, width = 150, height = 20,
        onClick = function() s:close() end })
    else
      s:button({ text = "Done", x = cx - 75, y = H - 24, width = 150, height = 20,
        onClick = function() s:close() end })
    end
  end,
  onClose = function() save() end,
})

local function openMenu() ui.open(menu) end

---------------------------------------------------------------------------
-- Keys, pause-menu buttons, /wings command
---------------------------------------------------------------------------

local function inGame() return screens.current() == nil end

keys.bind({ id = "menu", label = "Open the AZ Wings menu", default = "j",
  onPress = function() if inGame() then openMenu() end end })
keys.bind({ id = "fly", label = "Take off / land", default = "g",
  onPress = function() if inGame() then toggleFly() end end })
keys.bind({ id = "gust", label = "Wing gust", default = "r",
  onPress = function() if inGame() then gust() end end })
keys.bind({ id = "toggle", label = "Wings on / off", default = "h",
  onPress = function()
    if not inGame() then return end
    setEnabled()
    ui.notify("AZ Wings", cfg.enabled and "Wings out" or "Wings away")
  end })

settings.button("openMenu", { label = "Open the AZ Wings menu", onClick = openMenu })

on("screen_init", function(screen)
  if screen.id ~= "pause" or not cfg.pauseButtons then return end
  local W = screen.width or game.width()
  screen:button({ text = "AZ Wings", x = W - 94, y = 36, width = 90, height = 20,
    onClick = function() timer.after(0.05, openMenu) end })
  screen:button({ text = cfg.enabled and "Wings: ON" or "Wings: OFF", x = W - 94, y = 60, width = 90, height = 20,
    onClick = function() setEnabled(); screens.close() end })
  screen:button({ text = fly.on and "Land" or "Take off", x = W - 94, y = 84, width = 90, height = 20,
    onClick = function()
      local up = not fly.on
      screens.close()
      timer.after(0.15, function() if up then takeOff() else land() end end)
    end })
  screen:button({ text = "Gust", x = W - 94, y = 108, width = 90, height = 20,
    onClick = function() screens.close(); timer.after(0.15, gust) end })
end)

local function onOff(word, current)
  word = (word or ""):lower()
  if word == "on" then return true elseif word == "off" then return false end
  return not current
end

local USAGE = "/wings, /wings on|off, /wings color <white|black|red|gold|purple|blue|pink|green|rainbow>, " ..
  "/wings style <feather|demon>, /wings size <60-160>, /wings fly, /wings land, /wings gust, " ..
  "/wings stamina [on|off], /wings nofall [on|off], /wings status"

commands.register("wings", function(args, raw)
  local a = (args[1] or ""):lower()
  if a == "" or a == "menu" then
    timer.after(0.1, openMenu)
  elseif a == "on" or a == "off" or a == "toggle" then
    setEnabled(a == "toggle" and nil or (a == "on"))
    say("Wings " .. (cfg.enabled and "out" or "away"))
  elseif a == "color" or a == "colour" then
    local c = findColor(args[2])
    if c then cfg.color = c.id; save(); say("Wing color: " .. c.name)
    else say("Colors: white, black, red, gold, purple, blue, pink, green, rainbow") end
  elseif a == "style" then
    local w = (args[2] or ""):lower()
    if w == "feather" or w == "feathered" or w == "angel" then cfg.style = "feather"
    elseif w == "demon" or w == "bat" then cfg.style = "demon"
    else cfg.style = (cfg.style == "feather") and "demon" or "feather" end
    save(); say("Wing style: " .. styleName(cfg.style))
  elseif a == "size" then
    local v = tonumber(args[2])
    if v then
      if v > 3 then v = v / 100 end
      cfg.size = util.clamp(v, 0.6, 1.6); save(); say(string.format("Wing size: %d%%", math.floor(cfg.size * 100 + 0.5)))
    else say("Use: /wings size <60-160>") end
  elseif a == "fly" or a == "takeoff" or a == "up" then
    if not cfg.enabled then setEnabled(true) end
    timer.after(0.15, takeOff)
  elseif a == "land" or a == "down" then
    land()
  elseif a == "gust" then
    timer.after(0.15, gust)
  elseif a == "stamina" then
    cfg.stamina = onOff(args[2], cfg.stamina); save(); say("Stamina " .. (cfg.stamina and "on" or "off"))
  elseif a == "nofall" then
    cfg.noFall = onOff(args[2], cfg.noFall); save(); syncNoFall(); say("No fall damage " .. (cfg.noFall and "on" or "off"))
  elseif a == "status" then
    say(string.format("wings %s, %s %s, size %d%%, %s, stamina %d%s",
      cfg.enabled and "out" or "away", (findColor(cfg.color) or COLORS[1]).name, styleName(cfg.style),
      math.floor(cfg.size * 100 + 0.5), fly.on and "flying" or "on foot", math.floor(stamina),
      cfg.stamina and "" or " (off)"))
  else
    say(USAGE)
  end
end, "AZ Wings: wings, flight and wing gust")

-- for other mods (and for testing)
mod.export = {
  version = 1,
  isFlying = function() return fly.on end,
  isEnabled = function() return cfg.enabled end,
  stamina = function() return stamina end,
  takeOff = takeOff, land = land, gust = gust, openMenu = openMenu,
  setEnabled = setEnabled,
  setColor = function(id) local c = findColor(id); if c then cfg.color = c.id; save() end; return c ~= nil end,
  setStyle = function(id) if id == "feather" or id == "demon" then cfg.style = id; save(); return true end; return false end,
  flap = function() flapRequest = true end,
  setDebugPose = function(p) debugPose = p end,
  debugState = function() return fly.dash, fly.dashCd, stamina, fly.on end,
  lastError = function() return render.lastError end,
  retryDrawing = function() render.retry() end,
}

---------------------------------------------------------------------------

local function hello()
  say("Press \u{00A7}eJ\u{00A7}r (or /wings) for the menu. \u{00A7}eG\u{00A7}r or double-tap Space to fly, \u{00A7}eR\u{00A7}r to gust, F5 to see your wings.")
end

timer.every(5, function()
  if player.exists() and wantNoFall() then run(NOFALL_ADD) end
end)

on("world_join", function()
  fly.on = false
  stamina = 100
  timer.after(1.5, syncNoFall)
  timer.after(2, hello)
end)
on("world_leave", function() fly.on = false end)
if player.exists() then syncNoFall(); hello() end

on("unload", function()
  if player.exists() then run(NOFALL_REMOVE) end
  mod.save()
end)

mod.log("AZ Wings " .. mod.version .. " loaded on game " .. tostring(mod.minecraft))
