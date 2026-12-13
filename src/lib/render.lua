-- AZ Wings renderer: big cartoon wings (feathered or demon) and the wing-gust swirl,
-- drawn with WebGL inside the render_world event. Original shapes, no game assets.
local R = {}

local PX = 0.9375 / 16 -- one skin pixel of the player model, in blocks

local prog, vao, cubeBuf, featherBuf, triBuf
local uVP, uModel, uColor, uLight, uOutline, uAlpha
local CUBE_N, FEATHER_N, TRI_N = 0, 0, 0
local ready, failed = false, false

local VS = [[#version 300 es
layout(location = 0) in vec3 pos;
layout(location = 1) in vec3 nrm;
uniform mat4 vp;
uniform mat4 model;
uniform float outline;
out vec3 vN;
void main() {
  vec4 wp = model * vec4(pos, 1.0);
  vec3 n = normalize(mat3(model) * nrm);
  vN = n;
  wp.xyz += n * outline;
  gl_Position = vp * wp;
}]]

-- toon shading: three flat bands, lit from above on both sides of thin parts
local FS = [[#version 300 es
precision highp float;
in vec3 vN;
uniform vec3 color;
uniform float light;
uniform float alpha;
uniform float outline;
out vec4 outColor;
void main() {
  if (outline > 0.0) { outColor = vec4(color, alpha); return; }
  vec3 n = normalize(vN);
  float d = abs(dot(n, normalize(vec3(0.35, 0.85, 0.4))));
  float s = d > 0.55 ? 1.0 : (d > 0.25 ? 0.9 : 0.78);
  outColor = vec4(color * s * light, alpha);
}]]

---------------------------------------------------------------------------
-- Meshes. Every mesh is convex, and each triangle is turned so it faces out
-- (counter-clockwise from outside), so the outline pass can cull front faces.
---------------------------------------------------------------------------

local function sub(a, b) return { a[1] - b[1], a[2] - b[2], a[3] - b[3] } end
local function cross(a, b) return { a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] } end
local function dot(a, b) return a[1] * b[1] + a[2] * b[2] + a[3] * b[3] end
local function norm(a)
  local l = math.sqrt(dot(a, a))
  if l < 1e-9 then return { 0, 1, 0 } end
  return { a[1] / l, a[2] / l, a[3] / l }
end

local function meshFromTris(tris, center)
  local v = {}
  for _, t in ipairs(tris) do
    local a, b, c = t[1], t[2], t[3]
    local n = cross(sub(b, a), sub(c, a))
    local mid = { (a[1] + b[1] + c[1]) / 3, (a[2] + b[2] + c[2]) / 3, (a[3] + b[3] + c[3]) / 3 }
    if dot(n, sub(mid, center)) < 0 then b, c = c, b; n = { -n[1], -n[2], -n[3] } end
    n = norm(n)
    for _, p in ipairs({ a, b, c }) do
      v[#v + 1] = p[1]; v[#v + 1] = p[2]; v[#v + 1] = p[3]
      v[#v + 1] = n[1]; v[#v + 1] = n[2]; v[#v + 1] = n[3]
    end
  end
  return v, #tris * 3
end

-- a flat outline (list of {x, y}) pushed out to a prism of depth 1 (z -0.5..0.5)
local function prism(outline)
  local tris, n = {}, #outline
  local cx, cy = 0, 0
  for _, p in ipairs(outline) do cx = cx + p[1]; cy = cy + p[2] end
  cx, cy = cx / n, cy / n
  for i = 1, n do
    local p, q = outline[i], outline[i % n + 1]
    local f = { cx, cy, 0.5 }
    local b = { cx, cy, -0.5 }
    tris[#tris + 1] = { f, { p[1], p[2], 0.5 }, { q[1], q[2], 0.5 } }
    tris[#tris + 1] = { b, { p[1], p[2], -0.5 }, { q[1], q[2], -0.5 } }
    tris[#tris + 1] = { { p[1], p[2], 0.5 }, { q[1], q[2], 0.5 }, { q[1], q[2], -0.5 } }
    tris[#tris + 1] = { { p[1], p[2], 0.5 }, { q[1], q[2], -0.5 }, { p[1], p[2], -0.5 } }
  end
  return meshFromTris(tris, { cx, cy, 0 })
end

local function setup()
  prog = gl.program(VS, FS)
  uVP = gl.getUniformLocation(prog, "vp")
  uModel = gl.getUniformLocation(prog, "model")
  uColor = gl.getUniformLocation(prog, "color")
  uLight = gl.getUniformLocation(prog, "light")
  uOutline = gl.getUniformLocation(prog, "outline")
  uAlpha = gl.getUniformLocation(prog, "alpha")
  vao = gl.createVertexArray()
  local data
  data, CUBE_N = prism({ { -0.5, -0.5 }, { 0.5, -0.5 }, { 0.5, 0.5 }, { -0.5, 0.5 } })
  cubeBuf = gl.createBuffer()
  gl.bindBuffer(gl.ARRAY_BUFFER, cubeBuf)
  gl.bufferData(gl.ARRAY_BUFFER, gl.f32(data), gl.STATIC_DRAW)
  -- a feather: quill at the top (y 0), rounded tip at y -1
  data, FEATHER_N = prism({ { -0.22, 0 }, { 0.22, 0 }, { 0.5, -0.3 }, { 0.52, -0.66 }, { 0.32, -0.9 },
    { 0, -1 }, { -0.32, -0.9 }, { -0.52, -0.66 }, { -0.5, -0.3 } })
  featherBuf = gl.createBuffer()
  gl.bindBuffer(gl.ARRAY_BUFFER, featherBuf)
  gl.bufferData(gl.ARRAY_BUFFER, gl.f32(data), gl.STATIC_DRAW)
  -- a triangle panel (0,0) (1,0) (0,1), for demon wing skin
  data, TRI_N = prism({ { 0, 0 }, { 1, 0 }, { 0, 1 } })
  triBuf = gl.createBuffer()
  gl.bindBuffer(gl.ARRAY_BUFFER, triBuf)
  gl.bufferData(gl.ARRAY_BUFFER, gl.f32(data), gl.STATIC_DRAW)
  ready = true
end

---------------------------------------------------------------------------
-- Drawing helpers. Each piece is queued, then drawn twice: a dark outline
-- (front faces culled, pushed out along normals), then the colored part.
---------------------------------------------------------------------------

local queue = {}
local bound

local function use(buf)
  if bound == buf then return end
  gl.bindBuffer(gl.ARRAY_BUFFER, buf)
  gl.enableVertexAttribArray(0)
  gl.vertexAttribPointer(0, 3, gl.FLOAT, false, 24, 0)
  gl.enableVertexAttribArray(1)
  gl.vertexAttribPointer(1, 3, gl.FLOAT, false, 24, 12)
  bound = buf
end

local function put(kind, m, rgb)
  queue[#queue + 1] = { kind, m, rgb }
end

local function piece(kind, m, cx, cy, cz, sx, sy, sz, rgb)
  put(kind, matrix.scale(matrix.translate(m, cx, cy, cz), sx, sy, sz), rgb)
end

-- an affine matrix that maps the unit triangle onto p0, p1, p2 (camera-relative blocks)
local function panel(p0, p1, p2, thick, rgb)
  local a, b = sub(p1, p0), sub(p2, p0)
  local n = norm(cross(a, b))
  n = { n[1] * thick, n[2] * thick, n[3] * thick }
  put("tri", { a[1], a[2], a[3], 0, b[1], b[2], b[3], 0, n[1], n[2], n[3], 0, p0[1], p0[2], p0[3], 1 }, rgb)
end

local function flush(alpha, outline, outlineRgb)
  local function draw(e)
    local kind = e[1]
    if kind == "cube" then use(cubeBuf) elseif kind == "feather" then use(featherBuf) else use(triBuf) end
    gl.uniformMatrix4fv(uModel, false, e[2])
    return (kind == "cube") and CUBE_N or ((kind == "feather") and FEATHER_N or TRI_N)
  end
  gl.uniform1f(uAlpha, alpha)
  if outline > 0 then
    gl.enable(gl.CULL_FACE)
    gl.cullFace(gl.FRONT)
    gl.uniform1f(uOutline, outline)
    gl.uniform3f(uColor, outlineRgb[1], outlineRgb[2], outlineRgb[3])
    for _, e in ipairs(queue) do
      local n = draw(e)
      gl.drawArrays(gl.TRIANGLES, 0, n)
    end
    gl.disable(gl.CULL_FACE)
  end
  gl.uniform1f(uOutline, 0)
  for _, e in ipairs(queue) do
    local n = draw(e)
    local c = e[3]
    gl.uniform3f(uColor, c[1] / 255, c[2] / 255, c[3] / 255)
    gl.drawArrays(gl.TRIANGLES, 0, n)
  end
  queue = {}
end

local function lerp(a, b, t) return a + (b - a) * t end

local function hsv(h, s, v)
  local r, g, b = util.rgba(util.hsv(h % 360, s, v))
  return { r, g, b }
end

local function mix(c, d, t)
  return { lerp(c[1], d[1], t), lerp(c[2], d[2], t), lerp(c[3], d[3], t) }
end

---------------------------------------------------------------------------
-- The wing skeleton. Wing space: the arm runs along side * x, feathers hang
-- toward -y. pose = { sweep, lift, roll, elbow, wrist, spread }
---------------------------------------------------------------------------

local function wingFrame(body, side, pose, size, rootX, rootY, rootZ)
  local m = matrix.translate(body, side * rootX, rootY, rootZ)
  m = matrix.scale(m, size, size, size)
  m = matrix.rotate(m, side * pose.sweep, 0, 1, 0)
  m = matrix.rotate(m, side * pose.lift, 0, 0, 1)
  m = matrix.rotate(m, pose.roll, 1, 0, 0)
  return m
end

-- walks the arm, elbow and hand, calling fn(boneMatrix, boneIndex, length) on each bone
local BONES = { 7, 9, 9 }
local function eachBone(m, side, pose, fn)
  local bends = { 0, pose.elbow, pose.wrist }
  for i, len in ipairs(BONES) do
    m = matrix.rotate(m, side * bends[i], 0, 0, 1)
    fn(m, i, len)
    m = matrix.translate(m, side * len, 0, 0)
  end
  return m
end

local function drawFeathered(m, side, pose, pal, rainbow, time)
  local spread = pose.spread
  local tipM
  local idx = 0
  eachBone(m, side, pose, function(b, i, len)
    -- the bone (leading edge), a rounded bar
    piece("cube", b, side * len / 2, 0.3, 0, len + 1.2, 2.0, 1.4, pal.light)
    if i == 1 then
      -- scapulars and small coverts along the arm
      for k = 0, 2 do
        local f = matrix.translate(b, side * (1 + k * 2.4), 0.6, 0.35)
        f = matrix.rotate(f, side * (-6 + k * 4), 0, 0, 1)
        local c = rainbow and hsv(time * 40 + k * 14, 0.55, 1) or pal.light
        piece("feather", f, 0, 0, 0, 3.4, 6 + k, 0.7, c)
      end
    elseif i == 2 then
      -- secondaries (long) under coverts (short)
      for k = 0, 4 do
        idx = idx + 1
        local f = matrix.translate(b, side * (0.6 + k * 2.0), 0.4, -0.1)
        f = matrix.rotate(f, side * (-4 + k * 3) * spread, 0, 0, 1)
        local c = rainbow and hsv(time * 40 + idx * 22, 0.75, 1) or pal.main
        piece("feather", f, 0, 0, 0, 3.3, 11 + k * 0.4, 0.6, c)
      end
      for k = 0, 3 do
        local f = matrix.translate(b, side * (1.2 + k * 2.2), 0.8, 0.45)
        local c = rainbow and hsv(time * 40 + k * 30 + 60, 0.45, 1) or pal.light
        piece("feather", f, 0, 0, 0, 3.0, 5.5, 0.6, c)
      end
    else
      -- primaries fan out from the hand
      for k = 0, 5 do
        idx = idx + 1
        local f = matrix.translate(b, side * (0.8 + k * 1.6), 0.4, -0.2 + k * 0.05)
        f = matrix.rotate(f, side * (6 + k * 11) * spread, 0, 0, 1)
        local c = rainbow and hsv(time * 40 + idx * 22, 0.8, 0.95) or pal.dark
        piece("feather", f, 0, 0, 0, 3.0, 13.5 - k * 0.5, 0.55, c)
      end
      for k = 0, 2 do
        local f = matrix.translate(b, side * (1.0 + k * 2.6), 0.8, 0.4)
        local c = rainbow and hsv(time * 40 + k * 30 + 120, 0.45, 1) or pal.main
        piece("feather", f, 0, 0, 0, 3.0, 6, 0.55, c)
      end
      tipM = b
    end
  end)
  return tipM
end

local function tp(m, x, y, z) return { matrix.transform(m, x, y, z, 1) } end

local function drawDemon(m, side, pose, pal, rainbow, time)
  -- bones
  local pts = {}
  local hand
  eachBone(m, side, pose, function(b, i, len)
    piece("cube", b, side * len / 2, 0, 0, len + 1, 1.6, 1.6, pal.bone)
    pts[i] = tp(b, 0, 0, 0)
    if i == 3 then hand = b end
  end)
  local wrist = tp(hand, side * BONES[3], 0, 0)
  local elbow = pts[3]
  local shoulder = pts[1]
  -- a little claw on the wrist
  local cm = matrix.translate(hand, side * BONES[3], 0.8, 0)
  cm = matrix.rotate(cm, side * 35, 0, 0, 1)
  piece("cube", cm, side * 1.2, 0, 0, 2.6, 1.1, 1.1, pal.claw)
  -- fingers spread from the wrist and hold the skin
  local spread = pose.spread
  local fingers = { { 5, 15 }, { -28, 14 }, { -62, 12.5 }, { -96, 10 } }
  local tips = {}
  for k, fdef in ipairs(fingers) do
    local fm = matrix.translate(hand, side * BONES[3], 0, 0)
    fm = matrix.rotate(fm, side * fdef[1] * (0.35 + 0.65 * spread), 0, 0, 1)
    piece("cube", fm, side * fdef[2] / 2, 0, 0, fdef[2], 0.9, 0.9, pal.bone)
    tips[k] = tp(fm, side * fdef[2], 0, 0)
  end
  local function p3(t) return { t[1], t[2], t[3] } end
  local thick = 0.03
  local w = p3(wrist)
  local skin = pal.main
  for k = 1, #tips - 1 do
    local c = rainbow and hsv(time * 40 + k * 40, 0.7, 0.9) or (k % 2 == 0 and skin or pal.skin2)
    panel(w, p3(tips[k]), p3(tips[k + 1]), thick, c)
  end
  -- skin from the last finger back to the elbow and shoulder, and down to the hip
  local last = p3(tips[#tips])
  local hip = p3(tp(m, side * 1.0, -15, 0))
  panel(w, last, p3(elbow), thick, rainbow and hsv(time * 40 + 200, 0.7, 0.9) or pal.skin2)
  panel(p3(elbow), last, hip, thick, skin)
  panel(p3(elbow), hip, p3(shoulder), thick, pal.skin2)
  return hand
end

---------------------------------------------------------------------------

local VP
local function begin(view)
  if not ready then setup() end
  VP = matrix.multiply(view.projection, view.view)
  bound = nil
  gl.useProgram(prog)
  gl.bindVertexArray(vao)
  gl.enable(gl.DEPTH_TEST)
  gl.depthFunc(view.depthFunc)
  gl.depthMask(true)
  gl.disable(gl.CULL_FACE)
  gl.frontFace(gl.CCW)
  gl.uniformMatrix4fv(uVP, false, VP)
end

-- opts = { x, y, z (feet), bodyYaw, sneaking, pose, side poses, size, style, pal,
--          rainbow, outline, light, firstPerson, camYaw }
function R.drawWings(view, o, time)
  if failed or not gl or not gl.available() then return end
  local ok, err = pcall(function()
    begin(view)
    gl.disable(gl.BLEND)
    gl.uniform1f(uLight, o.light or 1)
    local sneakDrop = o.sneaking and 0.125 or 0
    local base = matrix.translate(matrix.identity(), o.x - view.x, o.y - sneakDrop - view.y, o.z - view.z)
    base = matrix.rotate(base, -o.bodyYaw, 0, 1, 0)
    base = matrix.scale(base, PX, PX, PX)
    local body = matrix.translate(base, 0, o.sneaking and (24 - 3.2) or 24, 0)
    if o.sneaking then body = matrix.rotate(body, 28.6, 1, 0, 0) end
    local rootZ = o.firstPerson and -3.6 or -2.6
    for _, side in ipairs({ -1, 1 }) do
      local m = wingFrame(body, side, o.pose, o.size, 1.6, -2.4, rootZ)
      if o.style == "demon" then
        drawDemon(m, side, o.pose, o.pal, o.rainbow, time)
      else
        drawFeathered(m, side, o.pose, o.pal, o.rainbow, time)
      end
    end
    flush(1, o.outline and 0.022 or 0, { 0.06, 0.05, 0.08 })
  end)
  if not ok then
    queue = {}
    failed = true
    R.lastError = tostring(err)
    mod.error("Wing drawing stopped: " .. tostring(err))
    ui.notify("AZ Wings", "Drawing the wings failed. See the mod Log.")
  end
end

-- the cartoon wing gust: swirling rings around the player, fading out
-- g = { x, y, z, age (0..1), radius, yaw }
function R.drawGust(view, g)
  if failed or not gl or not gl.available() then return end
  local ok, err = pcall(function()
    begin(view)
    gl.enable(gl.BLEND)
    gl.blendFunc(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA)
    gl.depthMask(false)
    gl.uniform1f(uLight, 1)
    local t = g.age
    local fade = 1 - t
    local base = matrix.translate(matrix.identity(), g.x - view.x, g.y - view.y, g.z - view.z)
    for ring = 0, 2 do
      local r = 0.6 + (g.radius - 0.6) * math.min(1, t * 1.25 + ring * 0.12)
      local h = 0.35 + ring * 0.45 + t * 0.3
      local segs = 14
      local spin = t * 260 + ring * 40 + (g.yaw or 0)
      for s = 0, segs - 1 do
        if (s + ring) % 3 ~= 0 then -- gaps make it read as swooshes
          local a = spin + s * 360 / segs
          local m = matrix.rotate(matrix.translate(base, 0, h, 0), -a, 0, 1, 0)
          m = matrix.translate(m, r, 0, 0)
          local len = 2 * math.pi * r / segs * 0.95
          put("cube", matrix.scale(m, 0.05, 0.05 + 0.04 * fade, len), { 235, 250, 255 })
        end
      end
    end
    -- a few curly streaks
    for k = 0, 5 do
      local a = k * 60 + t * 200
      local m = matrix.rotate(matrix.translate(base, 0, 0.9 + math.sin(k) * 0.4, 0), -a, 0, 1, 0)
      m = matrix.translate(m, 0.4 + (g.radius - 0.4) * t, 0, 0)
      m = matrix.rotate(m, 25, 0, 0, 1)
      put("cube", matrix.scale(m, 0.7 * fade + 0.1, 0.06, 0.06), { 190, 240, 255 })
    end
    flush(0.75 * fade, 0, { 0, 0, 0 })
    gl.depthMask(true)
    gl.disable(gl.BLEND)
  end)
  if not ok then
    queue = {}
    failed = true
    R.lastError = tostring(err)
    mod.error("Gust drawing stopped: " .. tostring(err))
  end
end

function R.failed() return failed end
function R.retry() failed = false end

return R
