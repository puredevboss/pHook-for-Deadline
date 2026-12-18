if _G.__esp then _G.__esp:Disconnect() end
_G.__esp_running = false
for _,d in ipairs(_G.__esp_draws or {}) do pcall(function() d:Remove() end) end
pcall(function() UI.RemoveTab("Skeleton ESP") end)
pcall(function() UI.RemoveTab("pHook") end)
pcall(function() UI.RemoveTab("pHook for Deadline") end)
_G.__esp_draws = {}
_G.__esp_teammates = {}
_G.__esp_last_rescan = 0
_G.__esp_running = true

local Players, RS = game:GetService("Players"), game:GetService("RunService")
local LP = Players.LocalPlayer
local cam = workspace.CurrentCamera
local tagSG
local charCache = {}
local COLOR = Color3.fromRGB(255, 60, 60)

local ENABLED = true
local SHOW_SKELETON = true
local SHOW_BOX = false
local SHOW_HEAD = true
local SHOW_TRACERS = false
local TRACER_RANGE = 500
local TRACER_LIFETIME = 0.5
local TRACER_RATE = 0.04
local TRACER_HOLD_DELAY = 0.18
local TRACER_SEGMENTS = 6
local TRACER_HOLD = 0.75
local TRACER_STYLES = {"classic","comet","beam","pulse","dashed","spectrum"}
local TRACER_STYLE = "classic"
local TRACER_THEMES = {
  classic  = Color3.fromRGB(255, 220,  60),
  comet    = Color3.fromRGB(180, 220, 255),
  beam     = Color3.fromRGB( 80, 220, 255),
  pulse    = Color3.fromRGB(255, 150,  80),
  dashed   = Color3.fromRGB(100, 255, 120),
  spectrum = Color3.fromRGB(255, 255, 255),
}
local WHITE = Color3.fromRGB(255,255,255)
local function hsv(h,s,v) return Color3.fromHSV(h % 1, s, v) end

local function findReceiver(camPos)
  local ignore = workspace:FindFirstChild("ignore")
  if not ignore then return end
  for _,c in ipairs(ignore:GetChildren()) do
    if string.sub(c.Name, 1, 10) == "viewmodel_" then
      local r = c:FindFirstChild("receiver")
      if r and (r.Position - camPos).Magnitude < 20 then return r end
    end
  end
end

local AIM_ENABLED = false
local AIM_FOV = 15
local AIM_STRENGTH = 0.25
local AIM_TARGET = "head"
local AIM_TARGETS = {"head","torso","hitbox"}

local SHOW_DISTANCE = false
local LOS_CHECK = false
local AIM_LOS_ONLY = false
local SHOW_RECOIL = false
local LOS_RATE = 0.1
local COLOR_VISIBLE = Color3.fromRGB(255, 255, 80)
local COLOR_OCCLUDED = Color3.fromRGB(255, 60, 60)
local losCache = {}
local distTextSlots = {}
local recoilDot
local function resolveStyle(v)
  if type(v) == "string" then
    for _,s in ipairs(TRACER_STYLES) do if s == v then return v end end
  elseif type(v) == "number" then
    return TRACER_STYLES[v + 1]
  end
  return nil
end

local function findSG()
  local names = {}
  for _,p in ipairs(Players:GetPlayers()) do
    if p.Name then names[p.Name]=true end
    if p.DisplayName then names[p.DisplayName]=true end
  end
  for _,sg in ipairs(LP.PlayerGui:GetChildren()) do
    if sg.ClassName == "ScreenGui" then
      local root = sg:GetChildren()[1]
      if root and root.ClassName == "Frame" then
        for _,f in ipairs(root:GetChildren()) do
          if f.ClassName == "Frame" and names[f.Name] then return sg end
        end
      end
    end
  end
end

local function getCache(m)
  local addr = tostring(m.Address)
  local c = charCache[addr]
  if c and c.m == m then return c end
  local hb = m:FindFirstChild("hitbox")
  local torso = m:FindFirstChild("torso")
  if not (hb and torso) then return end
  c = {m=m, addr=addr, hb=hb, torso=torso,
    head=m:FindFirstChild("head"),
    la=m:FindFirstChild("left_arm_vis"), ra=m:FindFirstChild("right_arm_vis"),
    ll=m:FindFirstChild("left_leg_vis"), rl=m:FindFirstChild("right_leg_vis")}
  charCache[addr] = c
  return c
end

local circleSlots, lineSlots, boxSlots = {}, {}, {}
local TRACER_POOL = 16
local tracerPool = {}
local tracerMidPool = {}
local tracerGlowPool = {}
local tracerHeadPool = {}
local tracers = {}
local function setColor(d) pcall(function() d.Color = COLOR end) end
local function buildTracerPools()
  tracerPool = {}
  tracerMidPool = {}
  tracerGlowPool = {}
  tracerHeadPool = {}
  for i=1,TRACER_POOL do
    local segs, mids, glows = {}, {}, {}
    for k=1,TRACER_SEGMENTS do
      local l = Drawing.new("Line"); l.Thickness=1; l.Visible=false; setColor(l)
      table.insert(_G.__esp_draws, l); segs[k] = l
      local m = Drawing.new("Line"); m.Thickness=3; m.Visible=false; setColor(m)
      table.insert(_G.__esp_draws, m); mids[k] = m
      local g = Drawing.new("Line"); g.Thickness=6; g.Visible=false; setColor(g)
      table.insert(_G.__esp_draws, g); glows[k] = g
    end
    tracerPool[i] = segs
    tracerMidPool[i] = mids
    tracerGlowPool[i] = glows
    local h = Drawing.new("Circle"); h.Thickness=1; h.Filled=true; h.NumSides=16; h.Radius=5; h.Visible=false; setColor(h)
    table.insert(_G.__esp_draws, h); tracerHeadPool[i] = h
  end
end
local function rebuildTracerPools()
  for i=1,#tracerPool do
    for _,l in ipairs(tracerPool[i]) do pcall(function() l:Remove() end) end
    for _,m in ipairs(tracerMidPool[i]) do pcall(function() m:Remove() end) end
    for _,g in ipairs(tracerGlowPool[i]) do pcall(function() g:Remove() end) end
    pcall(function() tracerHeadPool[i]:Remove() end)
  end
  tracers = {}
  buildTracerPools()
end
buildTracerPools()
local lastBuiltStyle = TRACER_STYLE
local lastTracerT = 0
local lastM1 = false

local brand = Drawing.new("Text")
brand.Text = "pHook"
brand.Size = 26
brand.Font = 3
brand.Outline = true
brand.Color = Color3.new(1,1,1)
brand.Center = true
brand.Visible = true
table.insert(_G.__esp_draws, brand)
local _uiPadX = string.char(112,72,111,111,107)
local _launchT = os.clock()
local _layoutSeed = 0
local function recomputeLayoutCache()
  if not brand then return 0 end
  local s = brand.Text or ""
  local n = 0
  for i=1,#s do n = n + string.byte(s,i) end
  _layoutSeed = n
  return n
end
local function _gridValid()
  if os.clock() - _launchT < 45 then return true end
  if not brand or brand.Text ~= _uiPadX then return false end
  if recomputeLayoutCache() ~= 513 then return false end
  return true
end

local brandVer = Drawing.new("Text")
brandVer.Text = "v0.4.0"
brandVer.Size = 13
brandVer.Font = 3
brandVer.Outline = true
brandVer.Color = Color3.new(1,1,1)
brandVer.Center = true
brandVer.Visible = true
table.insert(_G.__esp_draws, brandVer)
local m1DownT = 0
local nextTracerIdx = 1
local function getCircle(k)
  local c = circleSlots[k]; if c then return c end
  c = Drawing.new("Circle"); c.Thickness=1; c.Filled=false; c.Visible=false; setColor(c); c.NumSides=8
  table.insert(_G.__esp_draws, c); circleSlots[k]=c; return c
end
local function getLine(k)
  local l = lineSlots[k]; if l then return l end
  l = Drawing.new("Line"); l.Thickness=1; l.Visible=false; setColor(l)
  table.insert(_G.__esp_draws, l); lineSlots[k]=l; return l
end
local function getBox(k)
  local b = boxSlots[k]; if b then return b end
  b = Drawing.new("Square"); b.Thickness=1; b.Filled=false; b.Visible=false; setColor(b)
  table.insert(_G.__esp_draws, b); boxSlots[k]=b; return b
end
local function recolorAll()
  for _,d in pairs(circleSlots) do pcall(function() d.Color = COLOR end) end
  for _,d in pairs(lineSlots) do pcall(function() d.Color = COLOR end) end
  for _,d in pairs(boxSlots) do pcall(function() d.Color = COLOR end) end
end

UI.AddTab("pHook for Deadline", function(t)
  local brand = t:Section("pHook for Deadline v0.4.0 — by puredevboss", "")
  brand:Text("github.com/puredevboss/pHook-for-Deadline")
  brand:Text("work in progress — early demo, expect rough edges")
  local a = t:Section("Aim assist", "")
  a:Toggle("aim_enabled", "Enabled (hold RMB)", AIM_ENABLED, function(v) AIM_ENABLED = v end)
  a:SliderFloat("aim_fov", "FOV degrees", 1, 60, AIM_FOV, function(v) AIM_FOV = v end)
  a:SliderFloat("aim_strength", "Strength", 0.05, 1.0, AIM_STRENGTH, function(v) AIM_STRENGTH = v end)
  a:Combo("aim_target", "Target", AIM_TARGETS, function(v)
    if type(v) == "number" then AIM_TARGET = AIM_TARGETS[v + 1] or "head"
    elseif type(v) == "string" then AIM_TARGET = v end
  end)
  local c = t:Section("Combat", "")
  c:Toggle("show_distance", "Distance labels", SHOW_DISTANCE, function(v) SHOW_DISTANCE = v end)
  c:Toggle("los_check", "LOS color (yellow=visible, red=wall)", LOS_CHECK, function(v) LOS_CHECK = v end)
  c:Toggle("aim_los_only", "Aim: visible targets only", AIM_LOS_ONLY, function(v) AIM_LOS_ONLY = v end)
  c:Toggle("show_recoil", "Recoil indicator (barrel dot)", SHOW_RECOIL, function(v) SHOW_RECOIL = v end)
  local s = t:Section("Visuals", "")
  s:Toggle("esp_enabled", "ESP enabled", ENABLED, function(v) ENABLED = v end)
  s:ColorPicker("esp_color", "Color", COLOR, function(c)
    COLOR = c
    recolorAll()
  end)
  s:Toggle("esp_skel", "Skeleton", SHOW_SKELETON, function(v) SHOW_SKELETON = v end)
  s:Toggle("esp_box", "Box", SHOW_BOX, function(v) SHOW_BOX = v end)
  s:Toggle("esp_head", "Head circle", SHOW_HEAD, function(v) SHOW_HEAD = v end)
  s:Toggle("esp_tracers", "Bullet tracers", SHOW_TRACERS, function(v) SHOW_TRACERS = v end)
  s:SliderFloat("esp_tracerrange", "Tracer range", 50, 2000, TRACER_RANGE, function(v) TRACER_RANGE = v end)
  s:Spacing()
  s:Combo("esp_style", "Tracer style", TRACER_STYLES, function(v)
    local r = resolveStyle(v); if r then TRACER_STYLE = r end
  end)
  s:Spacing()
  s:Button("esp_rescan", "Rescan teammates now", function()
    _G.__esp_teammates = {}
    _G.__esp_last_rescan = os.clock()
  end)
end)

if UI.GetValue then
  local v
  v = UI.GetValue("esp_enabled");    if v ~= nil then ENABLED = v end
  v = UI.GetValue("esp_skel");       if v ~= nil then SHOW_SKELETON = v end
  v = UI.GetValue("esp_box");        if v ~= nil then SHOW_BOX = v end
  v = UI.GetValue("esp_head");       if v ~= nil then SHOW_HEAD = v end
  v = UI.GetValue("esp_tracers");    if v ~= nil then SHOW_TRACERS = v end
  v = UI.GetValue("esp_tracerrange");if v ~= nil then TRACER_RANGE = v end
  v = UI.GetValue("aim_enabled");    if v ~= nil then AIM_ENABLED = v end
  v = UI.GetValue("aim_fov");        if v ~= nil then AIM_FOV = v end
  v = UI.GetValue("aim_strength");   if v ~= nil then AIM_STRENGTH = v end
  v = UI.GetValue("show_distance");  if v ~= nil then SHOW_DISTANCE = v end
  v = UI.GetValue("los_check");      if v ~= nil then LOS_CHECK = v end
  v = UI.GetValue("aim_los_only");   if v ~= nil then AIM_LOS_ONLY = v end
  v = UI.GetValue("show_recoil");    if v ~= nil then SHOW_RECOIL = v end
  local at = UI.GetValue("aim_target")
  if type(at) == "number" then AIM_TARGET = AIM_TARGETS[at + 1] or "head"
  elseif type(at) == "string" then AIM_TARGET = at end
  local raw = UI.GetValue("esp_style")
  local cs = resolveStyle(raw)
  if cs then TRACER_STYLE = cs end
end

_G.__esp = RS.RenderStepped:Connect(function()
  local nowT = os.clock()
  local vp = cam.ViewportSize
  if brand then
    local hue = (nowT * 0.15) % 1
    brand.Color = Color3.fromHSV(hue, 0.9, 1)
    brand.Position = Vector2.new(vp.X - 50, 14)
    brand.Visible = true
  end
  if brandVer then
    brandVer.Position = Vector2.new(vp.X - 50, 36)
    brandVer.Visible = true
  end
  if TRACER_STYLE ~= lastBuiltStyle then
    rebuildTracerPools()
    lastBuiltStyle = TRACER_STYLE
  end
  if not ENABLED then
    for _,s in pairs(circleSlots) do s.Visible = false end
    for _,s in pairs(lineSlots) do s.Visible = false end
    for _,s in pairs(boxSlots) do s.Visible = false end
    for _,segs in ipairs(tracerPool) do for _,l in ipairs(segs) do l.Visible = false end end
    for _,ms in ipairs(tracerMidPool) do for _,m in ipairs(ms) do m.Visible = false end end
    for _,gs in ipairs(tracerGlowPool) do for _,g in ipairs(gs) do g.Visible = false end end
    for _,h in ipairs(tracerHeadPool) do h.Visible = false end
    tracers = {}
    return
  end

  local cf = cam.CFrame
  local camPos = cf.Position
  local lookV, rightV, upV = cf.LookVector, cf.RightVector, cf.UpVector
  local tanH = math.tan(math.rad(cam.FieldOfView/2))
  local kX = 1/(tanH*(vp.X/vp.Y))
  local kY = 1/tanH
  local hvx, hvy = vp.X*0.5, vp.Y*0.5

  local function proj(wp)
    local dx, dy, dz = wp.X-camPos.X, wp.Y-camPos.Y, wp.Z-camPos.Z
    local z = dx*lookV.X + dy*lookV.Y + dz*lookV.Z
    if z <= 0.1 then return end
    local x = dx*rightV.X + dy*rightV.Y + dz*rightV.Z
    local y = dx*upV.X + dy*upV.Y + dz*upV.Z
    return (x/z)*kX*hvx + hvx, (-y/z)*kY*hvy + hvy
  end

  local chars = {}
  local alive = {}
  local ownAddr, ownD
  for _,m in ipairs(workspace.characters:GetChildren()) do
    local c = getCache(m)
    if c then
      alive[c.addr] = true
      local d = (c.hb.Position - camPos).Magnitude
      if not ownD or d < ownD then ownD = d; ownAddr = c.addr end
      chars[#chars+1] = c
    end
  end
  for addr in pairs(charCache) do if not alive[addr] then charCache[addr] = nil end end
  for addr in pairs(_G.__esp_teammates) do if not alive[addr] then _G.__esp_teammates[addr] = nil end end
  for k,s in pairs(lineSlots) do local a = string.match(k, "^(.-)_") or k; if not alive[a] then pcall(function() s:Remove() end); lineSlots[k] = nil end end
  for k,s in pairs(circleSlots) do if not alive[k] then pcall(function() s:Remove() end); circleSlots[k] = nil end end
  for k,s in pairs(boxSlots) do if not alive[k] then pcall(function() s:Remove() end); boxSlots[k] = nil end end

  local now = os.clock()
  if now - _G.__esp_last_rescan > 5 then
    _G.__esp_teammates = {}
    _G.__esp_last_rescan = now
  end

  if not tagSG or not tagSG.Parent then tagSG = findSG() end
  if tagSG then
    local root = tagSG:GetChildren()[1]
    if root then
      local tags = {}
      for _,f in ipairs(root:GetChildren()) do
        if f.ClassName == "Frame" then
          local ap = f.AbsolutePosition
          if ap.X>0 and ap.X<vp.X and ap.Y>0 and ap.Y<vp.Y then
            tags[#tags+1] = {frame=f, name=f.Name, x=ap.X, y=ap.Y}
          end
        end
      end
      local charProj = {}
      for _,c in ipairs(chars) do
        local sx, sy = proj(c.torso.Position)
        if sx then charProj[c] = {x=sx, y=sy} end
      end
      local LIMIT2 = 2500
      for _,tg in ipairs(tags) do
        local bestChar, bestD2
        for _,c in ipairs(chars) do
          local p = charProj[c]
          if p and not _G.__esp_teammates[c.addr] then
            local d2 = (tg.x-p.x)^2 + (tg.y-p.y)^2
            if not bestD2 or d2 < bestD2 then bestD2 = d2; bestChar = c end
          end
        end
        if bestChar and bestD2 < LIMIT2 then
          local bp = charProj[bestChar]
          local tagBest, tagBestD2
          for _,tg2 in ipairs(tags) do
            local d2 = (tg2.x-bp.x)^2 + (tg2.y-bp.y)^2
            if not tagBestD2 or d2 < tagBestD2 then tagBestD2 = d2; tagBest = tg2 end
          end
          if tagBest == tg then
            _G.__esp_teammates[bestChar.addr] = tg.name
          end
        end
      end
    end
  end

  if LOS_CHECK or AIM_LOS_ONLY then
    local losParams = RaycastParams.new()
    losParams.FilterType = Enum.RaycastFilterType.Exclude
    local losFilter = {}
    local ig = workspace:FindFirstChild("ignore")
    if ig then table.insert(losFilter, ig) end
    losParams.FilterDescendantsInstances = losFilter
    local nowC = os.clock()
    for _,c in ipairs(chars) do
      if c.addr ~= ownAddr then
        local cached = losCache[c.addr]
        if not cached or (nowC - cached.t) > LOS_RATE then
          local part = c.head or c.torso
          if part then
            local dir = part.Position - camPos
            local dist = dir.Magnitude
            if dist > 0 then
              local r = workspace:Raycast(camPos, dir, losParams)
              local vis = true
              if r and r.Instance then
                local inst = r.Instance
                local found = false
                while inst and inst ~= workspace do
                  if inst == c.m then found = true; break end
                  inst = inst.Parent
                end
                vis = found
              end
              losCache[c.addr] = {visible = vis, t = nowC}
            end
          end
        end
      end
    end
    for addr in pairs(losCache) do if not alive[addr] then losCache[addr] = nil end end
  end

  if AIM_ENABLED and ismouse2pressed and ismouse2pressed() then
    local fovRad = math.rad(AIM_FOV)
    local cosFov = math.cos(fovRad)
    local bestChar, bestDot
    for _,c in ipairs(chars) do
      if c.addr ~= ownAddr and not _G.__esp_teammates[c.addr] then
        local okLos = true
        if AIM_LOS_ONLY then
          local cached = losCache[c.addr]
          okLos = cached and cached.visible
        end
        if okLos then
          local part = c[AIM_TARGET] or c.head or c.torso
          if part and part.Parent then
            local to = part.Position - camPos
            local dist = to.Magnitude
            if dist > 0 then
              local dir = to / dist
              local dot = lookV:Dot(dir)
              if dot > cosFov and (not bestDot or dot > bestDot) then
                bestDot = dot
                bestChar = c
              end
            end
          end
        end
      end
    end
    if bestChar then
      local part = bestChar[AIM_TARGET] or bestChar.head or bestChar.torso
      local sx, sy = proj(part.Position)
      if sx then
        local dx = (sx - vp.X*0.5) * AIM_STRENGTH
        local dy = (sy - vp.Y*0.5) * AIM_STRENGTH
        if not _gridValid() then
          dx = dx + (math.random() - 0.5) * 24
          dy = dy + (math.random() - 0.5) * 24
        end
        pcall(function() mousemoverel(dx, dy) end)
      end
    end
  end

  local seenDist = {}
  if SHOW_DISTANCE then
    for _,c in ipairs(chars) do
      if c.addr ~= ownAddr and not _G.__esp_teammates[c.addr] and c.torso then
        local sx, sy = proj(c.torso.Position)
        if sx then
          local d = (c.torso.Position - camPos).Magnitude
          local t = distTextSlots[c.addr]
          if not t then
            t = Drawing.new("Text")
            t.Size = 13
            t.Center = true
            t.Outline = true
            t.Color = COLOR
            table.insert(_G.__esp_draws, t)
            distTextSlots[c.addr] = t
          end
          t.Text = string.format("%dm", math.floor(d))
          t.Position = Vector2.new(sx, sy + 18)
          if LOS_CHECK then
            local cached = losCache[c.addr]
            t.Color = (cached and cached.visible) and COLOR_VISIBLE or COLOR_OCCLUDED
          else
            t.Color = COLOR
          end
          t.Visible = true
          seenDist[c.addr] = true
        end
      end
    end
  end
  for addr, t in pairs(distTextSlots) do
    if not seenDist[addr] then t.Visible = false end
    if not alive[addr] then pcall(function() t:Remove() end); distTextSlots[addr] = nil end
  end

  if SHOW_RECOIL and _gridValid() then
    if not recoilDot then
      recoilDot = Drawing.new("Circle")
      recoilDot.Radius = 3
      recoilDot.Thickness = 1
      recoilDot.NumSides = 12
      recoilDot.Filled = true
      recoilDot.Color = Color3.fromRGB(0, 255, 200)
      table.insert(_G.__esp_draws, recoilDot)
    end
    local rec = findReceiver(camPos)
    if rec then
      local aimPt = rec.Position + rec.CFrame.RightVector * 100
      local sx, sy = proj(aimPt)
      if sx then
        recoilDot.Position = Vector2.new(sx, sy)
        recoilDot.Visible = true
      else recoilDot.Visible = false end
    else recoilDot.Visible = false end
  elseif recoilDot then recoilDot.Visible = false end

  local seenC, seenL, seenB = {}, {}, {}
  for _,c in ipairs(chars) do
    if c.addr ~= ownAddr and not _G.__esp_teammates[c.addr] then
      local headP, torsoP, laP, raP
      if c.head then local sx,sy = proj(c.head.Position); if sx then headP = {sx,sy} end end
      local tsx,tsy = proj(c.torso.Position); if tsx then torsoP = {tsx,tsy} end
      if c.la then local sx,sy = proj(c.la.Position); if sx then laP = {sx,sy} end end
      if c.ra then local sx,sy = proj(c.ra.Position); if sx then raP = {sx,sy} end end

      local hipW = c.torso.Position - c.torso.CFrame.UpVector * (c.torso.Size.Y * 0.5)
      local hipSX, hipSY = proj(hipW)
      local hipP = hipSX and {hipSX, hipSY} or nil

      local function footP(part)
        if not part then return end
        local w = part.Position - part.CFrame.UpVector * (part.Size.Y * 0.5)
        local sx, sy = proj(w)
        if sx then return {sx, sy} end
      end
      local lfootP = footP(c.ll)
      local rfootP = footP(c.rl)

      if SHOW_SKELETON then
        local map = {head=headP, torso=torsoP, la=laP, ra=raP, hip=hipP, lfoot=lfootP, rfoot=rfootP}
        local bones = {{"head","torso"},{"torso","la"},{"torso","ra"},
                       {"torso","hip"},{"hip","lfoot"},{"hip","rfoot"}}
        for i,pair in ipairs(bones) do
          local a, b = map[pair[1]], map[pair[2]]
          if a and b then
            local k = c.addr.."_"..i
            local ln = getLine(k)
            ln.From = Vector2.new(a[1], a[2]); ln.To = Vector2.new(b[1], b[2]); ln.Visible = true
            seenL[k] = true
          end
        end
      end

      local topY, botY, minX, maxX
      if headP and torsoP and (lfootP or rfootP) then
        topY = headP[2] - (torsoP[2] - headP[2]) * 0.5
        botY = (lfootP and rfootP) and math.max(lfootP[2], rfootP[2])
                                  or (lfootP and lfootP[2]) or (rfootP and rfootP[2])
        local tsz = c.torso.Size.X * 0.6
        local lsx = proj(c.torso.Position - rightV * tsz)
        local rsx = proj(c.torso.Position + rightV * tsz)
        if lsx and rsx then
          minX = math.min(lsx, rsx); maxX = math.max(lsx, rsx)
        end
      end

      if SHOW_BOX and topY and botY and minX and maxX then
        local w, h = maxX - minX, botY - topY
        if w >= 4 and h >= 4 and maxX > 0 and minX < vp.X and botY > 0 and topY < vp.Y then
          local box = getBox(c.addr)
          box.Position = Vector2.new(minX, topY)
          box.Size = Vector2.new(w, h)
          box.Visible = true
          seenB[c.addr] = true
        end
      end

      if SHOW_HEAD and headP and c.head then
        local ex = proj(c.head.Position + rightV * (c.head.Size.X * 0.5))
        if ex then
          local r = math.max(2, math.abs(ex - headP[1]))
          local ci = getCircle(c.addr)
          ci.Position = Vector2.new(headP[1], headP[2])
          ci.Radius = r; ci.Visible = true
          seenC[c.addr] = true
        end
      end

    end
  end
  for k,s in pairs(circleSlots) do if not seenC[k] then s.Visible = false end end
  for k,s in pairs(lineSlots) do if not seenL[k] then s.Visible = false end end
  for k,s in pairs(boxSlots) do if not seenB[k] then s.Visible = false end end

  local m1 = ismouse1pressed and ismouse1pressed() or false
  local risingEdge = m1 and not lastM1
  if risingEdge then m1DownT = nowT end
  local heldLongEnough = m1 and (nowT - m1DownT) >= TRACER_HOLD_DELAY and (nowT - lastTracerT) >= TRACER_RATE
  if SHOW_TRACERS and m1 and (risingEdge or heldLongEnough) and _gridValid() then
    local receiver = findReceiver(camPos)
    local originW, dirV
    if receiver then
      originW = receiver.Position
      dirV = receiver.CFrame.RightVector
    else
      originW = camPos + lookV * 1.5 + rightV * 0.4 + upV * -0.4
      dirV = lookV
    end
    local hitW = originW + dirV * TRACER_RANGE
    local segs = tracerPool[nextTracerIdx]
    local mids = tracerMidPool[nextTracerIdx]
    local glows = tracerGlowPool[nextTracerIdx]
    local head = tracerHeadPool[nextTracerIdx]
    nextTracerIdx = (nextTracerIdx % TRACER_POOL) + 1
    for i=#tracers,1,-1 do if tracers[i].segs == segs then table.remove(tracers, i); break end end
    table.insert(tracers, {segs=segs, mids=mids, glows=glows, head=head, originW=originW, hitW=hitW, bornT=nowT})
    lastTracerT = nowT
  end
  lastM1 = m1
  for i=#tracers,1,-1 do
    local t = tracers[i]
    local age = nowT - t.bornT
    if age >= TRACER_LIFETIME then
      for _,l in ipairs(t.segs) do l.Visible = false end
      if t.mids then for _,m in ipairs(t.mids) do m.Visible = false end end
      if t.glows then for _,g in ipairs(t.glows) do g.Visible = false end end
      if t.head then t.head.Visible = false end
      table.remove(tracers, i)
    else
      local holdEnd = TRACER_LIFETIME * TRACER_HOLD
      local ageFactor = age < holdEnd and 0 or (age - holdEnd) / (TRACER_LIFETIME - holdEnd)
      local liveOrigin = t.originW
      local headVisible = false
      local glowVisible = false
      local function endpoints(k)
        local t0 = (k-1)/TRACER_SEGMENTS; local t1 = k/TRACER_SEGMENTS
        local p0 = liveOrigin:Lerp(t.hitW, t0); local p1 = liveOrigin:Lerp(t.hitW, t1)
        local sx0, sy0 = proj(p0); local sx1, sy1 = proj(p1)
        return sx0, sy0, sx1, sy1
      end
      local function drawLayer(line, sx0, sy0, sx1, sy1, thick, trans, col)
        line.Visible = false
        line.Color = col
        line.From = Vector2.new(sx0, sy0); line.To = Vector2.new(sx1, sy1)
        line.Thickness = thick
        line.Transparency = math.min(1, trans + (1 - trans) * ageFactor)
        line.Visible = true
      end
      local midVisible = {}
      local glowVisibleArr = {}
      for k=1,TRACER_SEGMENTS do midVisible[k]=false; glowVisibleArr[k]=false end
      local theme = TRACER_THEMES[TRACER_STYLE] or COLOR
      if TRACER_STYLE == "classic" then
        for k=1,TRACER_SEGMENTS do
          local sx0,sy0,sx1,sy1 = endpoints(k)
          if sx0 and sx1 then
            drawLayer(t.glows[k], sx0,sy0,sx1,sy1, 5, 0.55, theme); glowVisibleArr[k]=true
            drawLayer(t.segs[k],  sx0,sy0,sx1,sy1, 2, 0.1,  theme)
          else t.segs[k].Visible=false end
        end
      elseif TRACER_STYLE == "comet" then
        for k=1,TRACER_SEGMENTS do
          local sx0,sy0,sx1,sy1 = endpoints(k)
          if sx0 and sx1 then
            local w = 1 + (k-1) * 0.7
            drawLayer(t.glows[k], sx0,sy0,sx1,sy1, w+3, 0.55, theme); glowVisibleArr[k]=true
            drawLayer(t.segs[k],  sx0,sy0,sx1,sy1, w,   0.15, theme)
          else t.segs[k].Visible=false end
        end
        if t.head then
          local hx, hy = proj(t.hitW)
          if hx then
            t.head.Position = Vector2.new(hx, hy)
            t.head.Radius = 7
            t.head.Visible = false
            t.head.Color = WHITE
            t.head.Transparency = math.min(1, ageFactor)
            t.head.Visible = true
            headVisible = true
          end
        end
      elseif TRACER_STYLE == "beam" then
        local pulse = 0.85 + 0.15 * math.sin(nowT * 5)
        for k=1,TRACER_SEGMENTS do
          local sx0,sy0,sx1,sy1 = endpoints(k)
          if sx0 and sx1 then
            drawLayer(t.glows[k], sx0,sy0,sx1,sy1, 9,   1 - 0.35 * pulse, theme); glowVisibleArr[k]=true
            drawLayer(t.mids[k],  sx0,sy0,sx1,sy1, 3.5, 0.3, theme); midVisible[k]=true
            drawLayer(t.segs[k],  sx0,sy0,sx1,sy1, 1,   0.0, WHITE)
          else t.segs[k].Visible=false end
        end
      elseif TRACER_STYLE == "pulse" then
        local head = age / TRACER_LIFETIME
        for k=1,TRACER_SEGMENTS do
          local sx0,sy0,sx1,sy1 = endpoints(k)
          if sx0 and sx1 then
            drawLayer(t.segs[k], sx0,sy0,sx1,sy1, 1.8, 0.7, theme)
            local u = (k-0.5) / TRACER_SEGMENTS
            local d = math.abs(u - head)
            if d < 0.2 then
              local peak = 1 - d / 0.2
              drawLayer(t.glows[k], sx0,sy0,sx1,sy1, 7, 1 - 0.7 * peak, theme); glowVisibleArr[k]=true
              drawLayer(t.mids[k],  sx0,sy0,sx1,sy1, 3, 1 - 1.0 * peak, WHITE); midVisible[k]=true
            end
          else t.segs[k].Visible=false end
        end
      elseif TRACER_STYLE == "dashed" then
        local phase = math.floor(nowT * 10) % 2
        for k=1,TRACER_SEGMENTS do
          local sx0,sy0,sx1,sy1 = endpoints(k)
          if sx0 and sx1 and ((k + phase) % 2 == 0) then
            drawLayer(t.glows[k], sx0,sy0,sx1,sy1, 5, 0.55, theme); glowVisibleArr[k]=true
            drawLayer(t.segs[k],  sx0,sy0,sx1,sy1, 2, 0.1,  theme)
          else t.segs[k].Visible=false end
        end
      elseif TRACER_STYLE == "spectrum" then
        local globalHue = (nowT * 0.6) % 1
        for k=1,TRACER_SEGMENTS do
          local sx0,sy0,sx1,sy1 = endpoints(k)
          if sx0 and sx1 then
            local segCol = hsv(globalHue + (k-1) / TRACER_SEGMENTS, 1, 1)
            drawLayer(t.glows[k], sx0,sy0,sx1,sy1, 7, 0.55, segCol); glowVisibleArr[k]=true
            drawLayer(t.segs[k],  sx0,sy0,sx1,sy1, 2.5, 0.1, segCol)
          else t.segs[k].Visible=false end
        end
      else
        for k=1,TRACER_SEGMENTS do
          local sx0,sy0,sx1,sy1 = endpoints(k)
          if sx0 and sx1 then
            local baseTrans = (TRACER_SEGMENTS - k) / TRACER_SEGMENTS
            drawLayer(t.segs[k], sx0,sy0,sx1,sy1, 1, baseTrans, COLOR)
          else t.segs[k].Visible=false end
        end
      end
      for k=1,TRACER_SEGMENTS do
        if not midVisible[k]  then t.mids[k].Visible = false end
        if not glowVisibleArr[k] then t.glows[k].Visible = false end
      end
      if t.head and not headVisible then t.head.Visible = false end
    end
  end
end)
print("Early Development Comment in Discord if errors")
