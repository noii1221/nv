local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Lighting = game:GetService("Lighting")
local VirtualUser = game:GetService("VirtualUser")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

-- Nonaktifkan / bersihkan sesi lama bila ada
if _G.NKSCleanup then
	pcall(_G.NKSCleanup)
end
if _G.RannsHubCleanup then
	pcall(_G.RannsHubCleanup)
end

local function getGuiParent()
	local ok, core = pcall(function()
		return game:GetService("CoreGui")
	end)
	if ok and core then
		return core
	end
	return player:FindFirstChildOfClass("PlayerGui")
end

local parentGui = getGuiParent()
if parentGui then
	for _, name in ipairs({ "NKS_StudUI", "RannsGlassHub", "OrbitNoclipMiniUI", "NV1_GlassWindowUI" }) do
		local old = parentGui:FindFirstChild(name)
		if old then
			pcall(function()
				old:Destroy()
			end)
		end
	end
end

-- Remote & Service Evade
local serverState = nil
local vipCmdRemote = nil
local adminCmdRemote = nil
local charDataRemote = nil

pcall(function()
	local services = ReplicatedStorage:FindFirstChild("Services")
	local dataSvc = services and services:FindFirstChild("Data")
	local regMod = dataSvc and dataSvc:FindFirstChild("ServerStateRegistryService")
	if regMod and regMod:IsA("ModuleScript") then
		serverState = require(regMod)
	end
end)

pcall(function()
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	if remotes then
		local adminFolder = remotes:FindFirstChild("Admin")
		if adminFolder then
			vipCmdRemote = adminFolder:FindFirstChild("VIPCommand")
			adminCmdRemote = adminFolder:FindFirstChild("Command")
		end
		local regFolder = remotes:FindFirstChild("Registry")
		if regFolder then
			charDataRemote = regFolder:FindFirstChild("UpdateCharacterDataRegistry")
		end
	end
end)

local specialRoundList = { "None" }
pcall(function()
	local infoFolder = ReplicatedStorage:FindFirstChild("Info")
	local srFolder = infoFolder and infoFolder:FindFirstChild("SpecialRounds")
	if srFolder then
		for _, ch in ipairs(srFolder:GetChildren()) do
			if ch:IsA("ModuleScript") then
				table.insert(specialRoundList, ch.Name)
			end
		end
		table.sort(specialRoundList, function(a, b)
			if a == "None" then return true end
			if b == "None" then return false end
			return string.lower(a) < string.lower(b)
		end)
	end
end)

-- State & Konfigurasi
local cfg = {
	orbitHeight = 100,
	orbitRadius = 16,
	orbitSpeed = 4.5,
	flySpeed = 100,
	nextbotRange = 100,
	eventInterval = 0.12,
	wallColor = Color3.fromRGB(64, 188, 240),
	wallTransparency = 0.5,
	roundCommand = "!time 1",
	twoMinutesTrigger = 180,
	twoMinutesCommand = "!time 120",
	roundCheckInterval = 0.25,
	roundRetryInterval = 2,
}

local state = {
	alive = true,
	nc = false,
	orbit = false,
	fly = false,
	token = false,
	antiAfk = false,
	antiBot = false,
	streakGuard = false,
	streakLockedThisCycle = false,
	ragdollSignalFlag = false,
	lastFiredMap = nil,
	lastFireClock = -math.huge,
	lastCycleKey = nil,
	fullBright = false,
	invisWalls = false,
	spawn = false,
	spawnCF = nil,
	savedCF = nil,
	orbitBasePos = nil,
	orbitCenter = nil,
	orbitAngle = 0,
	baseGravity = workspace.Gravity,
	savedLighting = nil,
	eventClock = 0,
	botClock = 0,
	skipInter = false,
	twoMinutesTime = false,
	skipVote = false,
	specialRound = nil,
	roundClock = 0,
	roundPhase = nil,
	roundCmdSent = false,
	specialSent = false,
	lastRoundStatus = nil,
	twoMinCmdSent = false,
	lastRoundAttempt = -math.huge,
}

local conns = {}
local noclipParts = {}
local wallOriginals = {}
local wallConns = {}

local function track(signal, fn)
	if not signal then return nil end
	local c = signal:Connect(fn)
	table.insert(conns, c)
	return c
end

local function getRoot()
	local c = player.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end

local function getHum()
	local c = player.Character
	return c and c:FindFirstChildOfClass("Humanoid")
end

local function zeroVel(r, cf)
	if not r then return end
	pcall(function()
		r.AssemblyLinearVelocity = Vector3.zero
		r.AssemblyAngularVelocity = Vector3.zero
		if cf then
			r.CFrame = cf
		end
	end)
end

local function getStateVal(key)
	if not serverState then return nil end
	local ok, val = pcall(function()
		return serverState:Get(key)
	end)
	return ok and val or nil
end

local function fireAdminCmd(cmdText)
	if type(cmdText) ~= "string" or cmdText == "" then return false end
	local fired = false
	if vipCmdRemote and vipCmdRemote:IsA("RemoteEvent") then
		local ok = pcall(function()
			vipCmdRemote:FireServer(cmdText)
		end)
		if ok then fired = true end
	end
	if not fired and adminCmdRemote and adminCmdRemote:IsA("RemoteEvent") then
		local ok = pcall(function()
			adminCmdRemote:FireServer(cmdText)
		end)
		if ok then fired = true end
	end
	if not fired then
		for _, d in ipairs(ReplicatedStorage:GetDescendants()) do
			if d:IsA("RemoteEvent") and (string.find(string.lower(d.Name), "vipcommand", 1, true) or string.find(string.lower(d.Name), "command", 1, true)) then
				local ok = pcall(function()
					d:FireServer(cmdText)
				end)
				if ok then
					fired = true
					break
				end
			end
		end
	end
	return fired
end

local function resolveTargetMapName()
	local mapObj = workspace:FindFirstChild("Map")
	local raw = mapObj and mapObj:GetAttribute("MapName")
	if type(raw) == "string" and raw ~= "" then
		return raw
	end

	local stateMap = getStateVal("MapName") or getStateVal("CurrentMap")
	if type(stateMap) == "string" and stateMap ~= "" then
		return stateMap
	end

	return "AridRuins"
end

local triggerTags = {
	["Ragdolling"] = true,
	["Downed"] = true,
}

local function hasRagdollOrDownPayload(args)
	for i = 1, select("#", args) do
		local item = select(i, args)
		if type(item) == "string" and triggerTags[item] then
			return true
		end
		if type(item) == "table" then
			for _, v in pairs(item) do
				if type(v) == "string" and triggerTags[v] then
					return true
				end
			end
		end
	end
	return false
end

local function triggerStreakGuardNow()
	if not state.alive or not state.streakGuard then
		return false
	end
	if state.streakLockedThisCycle then
		return false
	end
	if getStateVal("MapLoading") == true then
		return false
	end
	if os.clock() - state.lastFireClock < 10 then
		return false
	end

	local targetMap = resolveTargetMapName()
	if type(targetMap) ~= "string" or targetMap == "" then
		return false
	end

	state.streakLockedThisCycle = true
	state.ragdollSignalFlag = false
	state.lastFiredMap = targetMap
	state.lastFireClock = os.clock()
	fireAdminCmd("!map " .. targetMap)
	return true
end

if charDataRemote and charDataRemote:IsA("RemoteEvent") then
	track(charDataRemote.OnClientEvent, function(...)
		if not state.alive then return end
		if hasRagdollOrDownPayload(...) then
			state.ragdollSignalFlag = true
			if state.streakGuard then
				triggerStreakGuardNow()
			end
		end
	end)
end

local hookInstalled = false
local oldNamecall = nil
if type(hookmetamethod) == "function" and type(getnamecallmethod) == "function" then
	local okHook = pcall(function()
		oldNamecall = hookmetamethod(game, "__namecall", function(self, ...)
			local method = getnamecallmethod()
			if state.alive and self == charDataRemote and (method == "FireServer" or method == "fireServer") then
				if hasRagdollOrDownPayload(...) then
					state.ragdollSignalFlag = true
					if state.streakGuard then
						task.defer(triggerStreakGuardNow)
					end
				end
			end
			return oldNamecall(self, ...)
		end)
		hookInstalled = true
	end)
	if not okHook then
		hookInstalled = false
	end
end

local function syncStreakCycle()
	local mapLoading = getStateVal("MapLoading") == true
	if mapLoading then
		return
	end

	local roundStatus = getStateVal("RoundStatus")
	local mapObj = workspace:FindFirstChild("Map")
	local mapAttr = mapObj and tostring(mapObj:GetAttribute("MapName") or "") or ""
	local cycleKey = tostring(roundStatus) .. "|" .. mapAttr

	if cycleKey ~= state.lastCycleKey then
		state.lastCycleKey = cycleKey
		if roundStatus == 1 then
			state.streakLockedThisCycle = false
			state.ragdollSignalFlag = false
		end
	end

	if state.alive and state.streakGuard and state.ragdollSignalFlag and not state.streakLockedThisCycle then
		triggerStreakGuardNow()
	end
end

-- Round Automation
local function getRoundPhase(roundStatus, timeVal, mapLoading, voting)
	if mapLoading then return nil end
	if voting then return "Map voting" end
	if roundStatus == 1 and type(timeVal) == "number" and timeVal <= 30 then
		return "Intermission"
	end
	return nil
end

local function stepRoundControl(dt)
	if not state.skipInter and not state.twoMinutesTime and not state.skipVote and not state.specialRound then
		return
	end
	state.roundClock += dt
	if state.roundClock < cfg.roundCheckInterval then return end
	state.roundClock = 0

	local roundStatus = getStateVal("RoundStatus")
	local timeVal = getStateVal("Time")
	local mapLoading = getStateVal("MapLoading") == true
	local voting = getStateVal("Voting") == true
	if mapLoading then return end

	local phase = getRoundPhase(roundStatus, timeVal, mapLoading, voting)
	if phase ~= state.roundPhase then
		state.roundPhase = phase
		state.roundCmdSent = false
		state.specialSent = false
	end

	if roundStatus ~= state.lastRoundStatus then
		state.lastRoundStatus = roundStatus
		if roundStatus == 2 then
			state.twoMinCmdSent = false
		end
	end

	if os.clock() - state.lastRoundAttempt < cfg.roundRetryInterval then
		return
	end

	if phase == "Intermission" and state.specialRound and not state.specialSent then
		state.lastRoundAttempt = os.clock()
		if fireAdminCmd("!specialround " .. state.specialRound) then
			state.specialSent = true
		end
		return
	end

	local shouldSkipPhase = (phase == "Map voting" and state.skipVote)
		or (phase == "Intermission" and state.skipInter)

	if shouldSkipPhase and not state.roundCmdSent then
		state.lastRoundAttempt = os.clock()
		if fireAdminCmd(cfg.roundCommand) then
			state.roundCmdSent = true
		end
		return
	end

	if state.twoMinutesTime and roundStatus == 2 and not voting and type(timeVal) == "number" and timeVal <= cfg.twoMinutesTrigger and not state.twoMinCmdSent then
		state.lastRoundAttempt = os.clock()
		if fireAdminCmd(cfg.twoMinutesCommand) then
			state.twoMinCmdSent = true
		end
	end
end

-- Noclip
local function clearNoclipParts()
	for part, oldCollide in pairs(noclipParts) do
		if part and part.Parent then
			pcall(function()
				part.CanCollide = oldCollide
			end)
		end
		noclipParts[part] = nil
	end
end

local function setNoclip(on)
	state.nc = on == true
	if not state.nc then
		clearNoclipParts()
		return
	end
	local char = player.Character
	if not char then return end
	for _, p in ipairs(char:GetDescendants()) do
		if p:IsA("BasePart") and noclipParts[p] == nil then
			noclipParts[p] = p.CanCollide
			pcall(function()
				p.CanCollide = false
			end)
		end
	end
end

-- Fly
local flyObjs = {}
local function stopFly()
	state.fly = false
	for _, obj in ipairs(flyObjs) do
		pcall(function() obj:Destroy() end)
	end
	table.clear(flyObjs)
	if not state.orbit then
		pcall(function() workspace.Gravity = state.baseGravity end)
	end
	local r, h = getRoot(), getHum()
	zeroVel(r)
	if h then
		pcall(function() h:ChangeState(Enum.HumanoidStateType.Freefall) end)
	end
end

local function startFly()
	local r, h = getRoot(), getHum()
	if not r or not h then return false end
	if state.orbit then
		state.orbit = false
		state.savedCF = nil
		state.orbitBasePos = nil
		state.orbitCenter = nil
	end
	if type(workspace.Gravity) == "number" and workspace.Gravity > 10 then
		state.baseGravity = workspace.Gravity
	end
	stopFly()
	state.fly = true
	pcall(function() workspace.Gravity = 0 end)

	local att = Instance.new("Attachment")
	att.Parent = r
	local lv = Instance.new("LinearVelocity")
	lv.Attachment0 = att
	lv.RelativeTo = Enum.ActuatorRelativeTo.World
	lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	lv.MaxForce = math.huge
	lv.VectorVelocity = Vector3.zero
	lv.Parent = r

	local ao = Instance.new("AlignOrientation")
	ao.Attachment0 = att
	ao.Mode = Enum.OrientationAlignmentMode.OneAttachment
	ao.MaxTorque = math.huge
	ao.Responsiveness = 25
	ao.CFrame = r.CFrame
	ao.Parent = r

	flyObjs = { att, lv, ao }
	pcall(function() h:ChangeState(Enum.HumanoidStateType.Physics) end)
	return true
end

-- Sky Orbit
local function setOrbit(on, returnStart)
	state.orbit = on == true
	local r = getRoot()
	if not state.orbit then
		if not state.fly then
			pcall(function() workspace.Gravity = state.baseGravity end)
		end
		if returnStart and r and state.savedCF then
			zeroVel(r, state.savedCF)
		else
			zeroVel(r)
		end
		state.savedCF = nil
		state.orbitBasePos = nil
		state.orbitCenter = nil
		return
	end
	if state.fly then
		stopFly()
	end
	if not r then
		state.orbit = false
		return
	end
	if type(workspace.Gravity) == "number" and workspace.Gravity > 10 then
		state.baseGravity = workspace.Gravity
	end
	state.savedCF = r.CFrame
	state.orbitBasePos = r.Position
	state.orbitCenter = state.orbitBasePos + Vector3.new(0, cfg.orbitHeight, 0)
	state.orbitAngle = 0
	pcall(function() workspace.Gravity = 0 end)
end

-- FullBright
local lightProps = { "GlobalShadows", "Brightness", "Ambient", "OutdoorAmbient", "ClockTime", "ExposureCompensation", "FogEnd" }
local brightVals = {
	GlobalShadows = false,
	Brightness = 3,
	Ambient = Color3.new(1, 1, 1),
	OutdoorAmbient = Color3.new(1, 1, 1),
	ClockTime = 12,
	ExposureCompensation = 0.5,
	FogEnd = 1e10,
}

local function setFullBright(on)
	state.fullBright = on == true
	if state.fullBright then
		if not state.savedLighting then
			state.savedLighting = {}
			for _, prop in ipairs(lightProps) do
				state.savedLighting[prop] = Lighting[prop]
			end
		end
		for prop, val in pairs(brightVals) do
			pcall(function() Lighting[prop] = val end)
		end
	elseif state.savedLighting then
		for prop, val in pairs(state.savedLighting) do
			pcall(function() Lighting[prop] = val end)
		end
		state.savedLighting = nil
	end
end

-- Show Invis Walls
local function clearWallConns()
	for _, c in ipairs(wallConns) do
		pcall(function() c:Disconnect() end)
	end
	table.clear(wallConns)
end

local function restoreWalls()
	for part, info in pairs(wallOriginals) do
		if part and part.Parent then
			pcall(function()
				part.Color = info.Color
				part.Transparency = info.Transparency
				part.LocalTransparencyModifier = info.LocalTransparencyModifier
			end)
		end
		wallOriginals[part] = nil
	end
end

local function styleWall(part)
	if not state.invisWalls or not part:IsA("BasePart") then return end
	if not wallOriginals[part] then
		wallOriginals[part] = {
			Color = part.Color,
			Transparency = part.Transparency,
			LocalTransparencyModifier = part.LocalTransparencyModifier,
		}
	end
	pcall(function()
		part.Color = cfg.wallColor
		part.Transparency = cfg.wallTransparency
		part.LocalTransparencyModifier = 0
	end)
end

local function setInvisWalls(on)
	state.invisWalls = on == true
	clearWallConns()
	if not state.invisWalls then
		restoreWalls()
		return
	end
	local function bindInvisFolder(folder)
		if not folder then return end
		for _, d in ipairs(folder:GetDescendants()) do
			styleWall(d)
		end
		table.insert(wallConns, folder.DescendantAdded:Connect(styleWall))
	end
	local function bindMap(mapObj)
		if not mapObj then return end
		bindInvisFolder(mapObj:FindFirstChild("InvisParts"))
		table.insert(wallConns, mapObj.ChildAdded:Connect(function(ch)
			if ch.Name == "InvisParts" then
				bindInvisFolder(ch)
			end
		end))
	end
	bindMap(workspace:FindFirstChild("Map"))
	table.insert(wallConns, workspace.ChildAdded:Connect(function(ch)
		if ch.Name == "Map" then
			bindMap(ch)
		end
	end))
end

-- Helper Teks & Font
local function plainText(lbl)
	if lbl:IsA("TextLabel") or lbl:IsA("TextButton") or lbl:IsA("TextBox") then
		lbl.TextStrokeTransparency = 1
	end
end

local categoryFont = Enum.Font.GothamBlack
local featureFont = Enum.Font.GothamBold

-- UI Utama NV
local gui = Instance.new("ScreenGui")
gui.Name = "NV1_GlassWindowUI"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.DisplayOrder = 999999
gui.Parent = parentGui

-- Icon "NV" ukuran tetap, font diperbesar & tebal, background sedikit transparan
local bubble = Instance.new("TextButton")
bubble.Name = "BubbleNV"
bubble.Size = UDim2.fromOffset(38, 34)
bubble.Position = UDim2.fromOffset(36, 78)
bubble.BackgroundColor3 = Color3.fromRGB(14, 18, 28)
bubble.BackgroundTransparency = 0.35
bubble.BorderSizePixel = 0
bubble.Text = "NV"
bubble.TextColor3 = Color3.fromRGB(232, 48, 64)
bubble.TextTransparency = 0
bubble.Font = Enum.Font.GothamBlack
bubble.TextSize = 16
bubble.AutoButtonColor = false
bubble.Active = true
bubble.Visible = true
bubble.ZIndex = 20
bubble.Parent = gui
plainText(bubble)
Instance.new("UICorner", bubble).CornerRadius = UDim.new(0, 8)

-- Window Utama
local win = Instance.new("Frame")
win.Name = "MainWindow"
win.AnchorPoint = Vector2.new(0.5, 0.5)
win.Position = UDim2.new(0.5, 0, 0.45, 0)
win.Size = UDim2.fromOffset(485, 294)
win.BackgroundColor3 = Color3.fromRGB(14, 18, 28)
win.BackgroundTransparency = 0.04
win.BorderSizePixel = 0
win.ClipsDescendants = true
win.Active = true
win.Visible = false
win.ZIndex = 10
win.Parent = gui
Instance.new("UICorner", win).CornerRadius = UDim.new(0, 8)

local uiScale = Instance.new("UIScale")
uiScale.Parent = win

local function fitWindowToScreen()
	local vp = camera and camera.ViewportSize or Vector2.new(1280, 720)
	local s = math.min(1, (vp.X - 24) / 485, (vp.Y - 24) / 294)
	uiScale.Scale = math.max(0.55, s)
end
fitWindowToScreen()
if camera then
	track(camera:GetPropertyChangedSignal("ViewportSize"), fitWindowToScreen)
end

-- Header Bar
local header = Instance.new("Frame")
header.Name = "HeaderBar"
header.Size = UDim2.new(1, 0, 0, 44)
header.Position = UDim2.fromOffset(0, 0)
header.BackgroundColor3 = Color3.fromRGB(18, 23, 36)
header.BackgroundTransparency = 0.04
header.BorderSizePixel = 0
header.ZIndex = 12
header.Parent = win

local brandLbl = Instance.new("TextLabel")
brandLbl.Size = UDim2.fromOffset(120, 18)
brandLbl.Position = UDim2.fromOffset(14, 5)
brandLbl.BackgroundTransparency = 1
brandLbl.Text = "NV"
brandLbl.TextColor3 = Color3.fromRGB(235, 56, 70)
brandLbl.TextXAlignment = Enum.TextXAlignment.Left
brandLbl.Font = Enum.Font.GothamBlack
brandLbl.TextSize = 16
brandLbl.ZIndex = 13
brandLbl.Parent = header
plainText(brandLbl)

local userTagLbl = Instance.new("TextLabel")
userTagLbl.Name = "ActiveUserTag"
userTagLbl.Size = UDim2.fromOffset(250, 14)
userTagLbl.Position = UDim2.fromOffset(14, 24)
userTagLbl.BackgroundTransparency = 1
userTagLbl.Text = (player.DisplayName or player.Name) .. " (@" .. player.Name .. ")"
userTagLbl.TextColor3 = Color3.fromRGB(150, 164, 184)
userTagLbl.TextXAlignment = Enum.TextXAlignment.Left
userTagLbl.TextTruncate = Enum.TextTruncate.AtEnd
userTagLbl.Font = featureFont
userTagLbl.TextSize = 10
userTagLbl.ZIndex = 13
userTagLbl.Parent = header
plainText(userTagLbl)

local minBtn = Instance.new("TextButton")
minBtn.Name = "MinBtn"
minBtn.Size = UDim2.fromOffset(34, 28)
minBtn.Position = UDim2.new(1, -82, 0.5, -14)
minBtn.BackgroundColor3 = Color3.fromRGB(28, 35, 52)
minBtn.BackgroundTransparency = 0.08
minBtn.BorderSizePixel = 0
minBtn.Text = "-"
minBtn.TextColor3 = Color3.fromRGB(228, 234, 246)
minBtn.Font = categoryFont
minBtn.TextSize = 16
minBtn.ZIndex = 14
minBtn.Parent = header
plainText(minBtn)
Instance.new("UICorner", minBtn).CornerRadius = UDim.new(0, 6)

local closeBtn = Instance.new("TextButton")
closeBtn.Name = "CloseBtn"
closeBtn.Size = UDim2.fromOffset(34, 28)
closeBtn.Position = UDim2.new(1, -42, 0.5, -14)
closeBtn.BackgroundColor3 = Color3.fromRGB(204, 48, 62)
closeBtn.BackgroundTransparency = 0.05
closeBtn.BorderSizePixel = 0
closeBtn.Text = "X"
closeBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
closeBtn.Font = categoryFont
closeBtn.TextSize = 13
closeBtn.ZIndex = 14
closeBtn.Parent = header
plainText(closeBtn)
Instance.new("UICorner", closeBtn).CornerRadius = UDim.new(0, 6)

-- Footer Bar
local footer = Instance.new("Frame")
footer.Name = "FooterBar"
footer.Size = UDim2.new(1, 0, 0, 24)
footer.Position = UDim2.new(0, 0, 1, -24)
footer.BackgroundColor3 = Color3.fromRGB(16, 21, 33)
footer.BackgroundTransparency = 0.04
footer.BorderSizePixel = 0
footer.ZIndex = 12
footer.Parent = win

local footerLbl = Instance.new("TextLabel")
footerLbl.Size = UDim2.new(1, -24, 1, 0)
footerLbl.Position = UDim2.fromOffset(12, 0)
footerLbl.BackgroundTransparency = 1
footerLbl.Text = "tidak untuk dijual  •  v1.0.0"
footerLbl.TextColor3 = Color3.fromRGB(135, 148, 168)
footerLbl.TextXAlignment = Enum.TextXAlignment.Left
footerLbl.TextTruncate = Enum.TextTruncate.AtEnd
footerLbl.Font = featureFont
footerLbl.TextSize = 10
footerLbl.ZIndex = 13
footerLbl.Parent = footer
plainText(footerLbl)

-- Body Area
local body = Instance.new("Frame")
body.Size = UDim2.new(1, 0, 1, -68)
body.Position = UDim2.fromOffset(0, 44)
body.BackgroundTransparency = 1
body.ZIndex = 11
body.Parent = win

local sidebar = Instance.new("Frame")
sidebar.Name = "CategorySidebar"
sidebar.Size = UDim2.new(0, 124, 1, 0)
sidebar.Position = UDim2.fromOffset(0, 0)
sidebar.BackgroundColor3 = Color3.fromRGB(15, 20, 31)
sidebar.BackgroundTransparency = 0.2
sidebar.BorderSizePixel = 0
sidebar.ZIndex = 11
sidebar.Parent = body

local pageArea = Instance.new("Frame")
pageArea.Name = "FeatureArea"
pageArea.Size = UDim2.new(1, -124, 1, 0)
pageArea.Position = UDim2.fromOffset(124, 0)
pageArea.BackgroundTransparency = 1
pageArea.ZIndex = 11
pageArea.Parent = body

-- Panel Goto Player
local gotoPicker = Instance.new("Frame")
gotoPicker.Name = "GotoPlayerPicker"
gotoPicker.Size = UDim2.fromOffset(200, 178)
gotoPicker.Position = UDim2.new(0.5, -100, 0.45, -89)
gotoPicker.BackgroundColor3 = Color3.fromRGB(16, 21, 33)
gotoPicker.BackgroundTransparency = 0.04
gotoPicker.BorderSizePixel = 0
gotoPicker.Visible = false
gotoPicker.ZIndex = 30
gotoPicker.Parent = gui
Instance.new("UICorner", gotoPicker).CornerRadius = UDim.new(0, 7)

local searchBox = Instance.new("TextBox")
searchBox.Size = UDim2.new(1, -40, 0, 22)
searchBox.Position = UDim2.fromOffset(8, 8)
searchBox.BackgroundColor3 = Color3.fromRGB(24, 31, 47)
searchBox.BackgroundTransparency = 0.05
searchBox.BorderSizePixel = 0
searchBox.PlaceholderText = "Cari player..."
searchBox.Text = ""
searchBox.TextColor3 = Color3.fromRGB(235, 240, 248)
searchBox.PlaceholderColor3 = Color3.fromRGB(125, 138, 158)
searchBox.Font = featureFont
searchBox.TextSize = 10
searchBox.ClearTextOnFocus = false
searchBox.ZIndex = 31
searchBox.Parent = gotoPicker
plainText(searchBox)
Instance.new("UICorner", searchBox).CornerRadius = UDim.new(0, 5)

local closeGoto = Instance.new("TextButton")
closeGoto.Size = UDim2.fromOffset(24, 22)
closeGoto.Position = UDim2.new(1, -32, 0, 8)
closeGoto.BackgroundColor3 = Color3.fromRGB(190, 48, 60)
closeGoto.BackgroundTransparency = 0.08
closeGoto.BorderSizePixel = 0
closeGoto.Text = "X"
closeGoto.TextColor3 = Color3.fromRGB(255, 255, 255)
closeGoto.Font = categoryFont
closeGoto.TextSize = 10
closeGoto.ZIndex = 31
closeGoto.Parent = gotoPicker
plainText(closeGoto)
Instance.new("UICorner", closeGoto).CornerRadius = UDim.new(0, 5)

local gotoScroll = Instance.new("ScrollingFrame")
gotoScroll.Size = UDim2.new(1, -16, 1, -38)
gotoScroll.Position = UDim2.fromOffset(8, 34)
gotoScroll.BackgroundTransparency = 1
gotoScroll.BorderSizePixel = 0
gotoScroll.ScrollBarThickness = 3
gotoScroll.ZIndex = 31
gotoScroll.Parent = gotoPicker

local gotoLayout = Instance.new("UIListLayout")
gotoLayout.Padding = UDim.new(0, 4)
gotoLayout.Parent = gotoScroll
track(gotoLayout:GetPropertyChangedSignal("AbsoluteContentSize"), function()
	gotoScroll.CanvasSize = UDim2.fromOffset(0, gotoLayout.AbsoluteContentSize.Y + 6)
end)

local function rebuildPlayerList()
	for _, ch in ipairs(gotoScroll:GetChildren()) do
		if ch:IsA("TextButton") then ch:Destroy() end
	end
	local q = string.lower(searchBox.Text or "")
	for _, p in ipairs(Players:GetPlayers()) do
		if p ~= player then
			local dn, un = p.DisplayName or p.Name, p.Name
			if q == "" or string.find(string.lower(dn), q, 1, true) or string.find(string.lower(un), q, 1, true) then
				local item = Instance.new("TextButton")
				item.Size = UDim2.new(1, -4, 0, 23)
				item.BackgroundColor3 = Color3.fromRGB(24, 31, 47)
				item.BackgroundTransparency = 0.08
				item.BorderSizePixel = 0
				item.TextColor3 = Color3.fromRGB(232, 238, 248)
				item.Font = featureFont
				item.TextSize = 9.5
				item.Text = dn .. " (@" .. un .. ")"
				item.TextTruncate = Enum.TextTruncate.AtEnd
				item.ZIndex = 32
				item.Parent = gotoScroll
				plainText(item)
				Instance.new("UICorner", item).CornerRadius = UDim.new(0, 5)
				item.MouseButton1Click:Connect(function()
					local tr = p.Character and p.Character:FindFirstChild("HumanoidRootPart")
					if tr then
						zeroVel(getRoot(), tr.CFrame * CFrame.new(0, 0, 3.5))
					end
					gotoPicker.Visible = false
					searchBox.Text = ""
				end)
			end
		end
	end
end

track(searchBox:GetPropertyChangedSignal("Text"), rebuildPlayerList)
closeGoto.MouseButton1Click:Connect(function()
	gotoPicker.Visible = false
	searchBox.Text = ""
end)

-- Dropdown ke Bawah Reusable (Special Round)
local listDropdown = Instance.new("ScrollingFrame")
listDropdown.Name = "ListDropdown"
listDropdown.Size = UDim2.fromOffset(136, 114)
listDropdown.BackgroundColor3 = Color3.fromRGB(16, 21, 33)
listDropdown.BackgroundTransparency = 0.04
listDropdown.BorderSizePixel = 0
listDropdown.ScrollBarThickness = 3
listDropdown.CanvasSize = UDim2.fromOffset(0, 0)
listDropdown.Visible = false
listDropdown.ZIndex = 35
listDropdown.Parent = gui
Instance.new("UICorner", listDropdown).CornerRadius = UDim.new(0, 6)

local ldLayout = Instance.new("UIListLayout")
ldLayout.Padding = UDim.new(0, 3)
ldLayout.Parent = listDropdown

local ldPad = Instance.new("UIPadding")
ldPad.PaddingTop = UDim.new(0, 4)
ldPad.PaddingBottom = UDim.new(0, 4)
ldPad.PaddingLeft = UDim.new(0, 4)
ldPad.PaddingRight = UDim.new(0, 4)
ldPad.Parent = listDropdown

track(ldLayout:GetPropertyChangedSignal("AbsoluteContentSize"), function()
	listDropdown.CanvasSize = UDim2.fromOffset(0, ldLayout.AbsoluteContentSize.Y + 8)
end)

local switchUpdaters = {}
local function syncAllSwitches()
	for _, fn in ipairs(switchUpdaters) do
		pcall(fn)
	end
end

local activeDropdownAnchor = nil
local function openDropdown(anchorBtn, items, getCurrent, onSelect)
	if listDropdown.Visible and activeDropdownAnchor == anchorBtn then
		listDropdown.Visible = false
		activeDropdownAnchor = nil
		return
	end
	activeDropdownAnchor = anchorBtn
	for _, ch in ipairs(listDropdown:GetChildren()) do
		if ch:IsA("TextButton") then ch:Destroy() end
	end
	local curVal = getCurrent()
	for _, itemName in ipairs(items) do
		local active = (string.lower(itemName) == string.lower(curVal or ""))
		local opt = Instance.new("TextButton")
		opt.Size = UDim2.new(1, 0, 0, 22)
		opt.BackgroundColor3 = active and Color3.fromRGB(196, 48, 60) or Color3.fromRGB(24, 31, 47)
		opt.BackgroundTransparency = active and 0.05 or 0.08
		opt.BorderSizePixel = 0
		opt.TextColor3 = Color3.fromRGB(238, 243, 250)
		opt.Font = featureFont
		opt.TextSize = 9.5
		opt.Text = itemName
		opt.TextTruncate = Enum.TextTruncate.AtEnd
		opt.ZIndex = 36
		opt.Parent = listDropdown
		plainText(opt)
		Instance.new("UICorner", opt).CornerRadius = UDim.new(0, 5)
		opt.MouseButton1Click:Connect(function()
			onSelect(itemName)
			listDropdown.Visible = false
			activeDropdownAnchor = nil
			syncAllSwitches()
		end)
	end
	local pos = anchorBtn.AbsolutePosition
	local sz = anchorBtn.AbsoluteSize
	local vp = camera and camera.ViewportSize or Vector2.new(1280, 720)
	local dropW = 136
	local dropH = 114
	local xPos = math.clamp(pos.X + sz.X - dropW, 8, math.max(8, vp.X - dropW - 8))
	local yPos = math.clamp(pos.Y + sz.Y + 4, 8, math.max(8, vp.Y - dropH - 8))
	listDropdown.Position = UDim2.fromOffset(xPos, yPos)
	listDropdown.Visible = true
end

-- Kategori & Urutan Fitur
local categoriesData = {
	{
		name = "Movement",
		features = {
			{
				label = "goto player",
				kind = "action",
				actionLabel = "PICK",
				run = function()
					listDropdown.Visible = false
					gotoPicker.Visible = not gotoPicker.Visible
					if gotoPicker.Visible then rebuildPlayerList() end
				end,
			},
			{
				label = "no clip",
				kind = "toggle",
				get = function() return state.nc end,
				set = function(v) setNoclip(v) end,
			},
			{
				label = "set spawn",
				kind = "toggle",
				get = function() return state.spawn end,
				set = function(v)
					state.spawn = v
					local r = getRoot()
					state.spawnCF = state.spawn and r and r.CFrame or nil
				end,
			},
			{
				label = "fly",
				kind = "toggle",
				get = function() return state.fly end,
				set = function(v)
					if v then startFly() else stopFly() end
				end,
				subStepper = {
					label = "fly speed",
					step = 10,
					min = 10,
					max = 400,
					get = function() return cfg.flySpeed end,
					set = function(v) cfg.flySpeed = v end,
				},
			},
			{
				label = "sky orbit",
				kind = "toggle",
				get = function() return state.orbit end,
				set = function(v) setOrbit(v, true) end,
				subStepper = {
					label = "orbit high",
					step = 10,
					min = 10,
					max = 5000,
					get = function() return cfg.orbitHeight end,
					set = function(v)
						cfg.orbitHeight = v
						if state.orbit and state.orbitBasePos then
							state.orbitCenter = state.orbitBasePos + Vector3.new(0, cfg.orbitHeight, 0)
						end
					end,
				},
			},
		},
	},
	{
		name = "Farming",
		features = {
			{
				label = "special round",
				kind = "action",
				actionLabel = function()
					return state.specialRound and string.upper(state.specialRound) or "NONE"
				end,
				run = function(btn)
					gotoPicker.Visible = false
					openDropdown(btn, specialRoundList, function()
						return state.specialRound or "None"
					end, function(chosen)
						state.specialRound = (chosen == "None") and nil or chosen
						state.specialSent = false
					end)
				end,
			},
			{
				label = "skip intermission",
				kind = "toggle",
				get = function() return state.skipInter end,
				set = function(v) state.skipInter = v end,
			},
			{
				label = "2minutes time",
				kind = "toggle",
				get = function() return state.twoMinutesTime end,
				set = function(v)
					state.twoMinutesTime = v
					if v then
						state.twoMinCmdSent = false
					end
				end,
			},
			{
				label = "skip vote",
				kind = "toggle",
				get = function() return state.skipVote end,
				set = function(v) state.skipVote = v end,
			},
			{
				label = "farm token",
				kind = "toggle",
				get = function() return state.token end,
				set = function(v) state.token = v end,
			},
		},
	},
	{
		name = "Survival",
		features = {
			{
				label = "anti afk",
				kind = "toggle",
				get = function() return state.antiAfk end,
				set = function(v) state.antiAfk = v end,
			},
			{
				label = "anti nextbot",
				kind = "toggle",
				get = function() return state.antiBot end,
				set = function(v) state.antiBot = v end,
			},
			{
				label = "streak guard",
				kind = "toggle",
				get = function() return state.streakGuard end,
				set = function(v)
					state.streakGuard = v
					if state.streakGuard and state.ragdollSignalFlag and not state.streakLockedThisCycle then
						triggerStreakGuardNow()
					end
				end,
			},
		},
	},
	{
		name = "Visual",
		features = {
			{
				label = "full bright",
				kind = "toggle",
				get = function() return state.fullBright end,
				set = function(v) setFullBright(v) end,
			},
			{
				label = "show invis walls",
				kind = "toggle",
				get = function() return state.invisWalls end,
				set = function(v) setInvisWalls(v) end,
			},
		},
	},
}

local catButtons = {}
local catPages = {}

local function selectCategory(catName)
	listDropdown.Visible = false
	activeDropdownAnchor = nil
	for name, btn in pairs(catButtons) do
		local active = (name == catName)
		btn.BackgroundColor3 = active and Color3.fromRGB(28, 36, 54) or Color3.fromRGB(16, 21, 33)
		btn.BackgroundTransparency = active and 0.05 or 0.45
		btn.TextColor3 = active and Color3.fromRGB(246, 249, 255) or Color3.fromRGB(168, 180, 200)
	end
	for name, pg in pairs(catPages) do
		pg.Visible = (name == catName)
	end
end

local function buildSubStepper(parentGroup, sub)
	local subRow = Instance.new("Frame")
	subRow.Name = "Sub_" .. sub.label
	subRow.Size = UDim2.new(1, 0, 0, 22)
	subRow.Position = UDim2.fromOffset(0, 30)
	subRow.BackgroundTransparency = 1
	subRow.ZIndex = 12
	subRow.Parent = parentGroup

	local subLbl = Instance.new("TextLabel")
	subLbl.Size = UDim2.new(1, -104, 1, 0)
	subLbl.Position = UDim2.fromOffset(12, 0)
	subLbl.BackgroundTransparency = 1
	subLbl.Text = sub.label
	subLbl.TextColor3 = Color3.fromRGB(185, 196, 214)
	subLbl.TextXAlignment = Enum.TextXAlignment.Left
	subLbl.TextTruncate = Enum.TextTruncate.AtEnd
	subLbl.Font = featureFont
	subLbl.TextSize = 11
	subLbl.ZIndex = 12
	subLbl.Parent = subRow
	plainText(subLbl)

	local stepWrap = Instance.new("Frame")
	stepWrap.Size = UDim2.fromOffset(96, 20)
	stepWrap.AnchorPoint = Vector2.new(1, 0.5)
	stepWrap.Position = UDim2.new(1, 0, 0.5, 0)
	stepWrap.BackgroundTransparency = 1
	stepWrap.ZIndex = 13
	stepWrap.Parent = subRow

	local minusB = Instance.new("TextButton")
	minusB.Size = UDim2.fromOffset(22, 20)
	minusB.Position = UDim2.fromOffset(0, 0)
	minusB.BackgroundColor3 = Color3.fromRGB(25, 32, 48)
	minusB.BackgroundTransparency = 0.08
	minusB.BorderSizePixel = 0
	minusB.Text = "-"
	minusB.TextColor3 = Color3.fromRGB(238, 244, 252)
	minusB.Font = featureFont
	minusB.TextSize = 12
	minusB.ZIndex = 14
	minusB.Parent = stepWrap
	plainText(minusB)
	Instance.new("UICorner", minusB).CornerRadius = UDim.new(0, 5)

	local valLbl = Instance.new("TextLabel")
	valLbl.Size = UDim2.fromOffset(50, 20)
	valLbl.Position = UDim2.fromOffset(23, 0)
	valLbl.BackgroundTransparency = 1
	valLbl.TextColor3 = Color3.fromRGB(238, 244, 252)
	valLbl.Font = featureFont
	valLbl.TextSize = 11
	valLbl.TextTruncate = Enum.TextTruncate.AtEnd
	valLbl.ZIndex = 14
	valLbl.Parent = stepWrap
	plainText(valLbl)

	local plusB = Instance.new("TextButton")
	plusB.Size = UDim2.fromOffset(22, 20)
	plusB.Position = UDim2.fromOffset(74, 0)
	plusB.BackgroundColor3 = Color3.fromRGB(25, 32, 48)
	plusB.BackgroundTransparency = 0.08
	plusB.BorderSizePixel = 0
	plusB.Text = "+"
	plusB.TextColor3 = Color3.fromRGB(238, 244, 252)
	plusB.Font = featureFont
	plusB.TextSize = 12
	plusB.ZIndex = 14
	plusB.Parent = stepWrap
	plainText(plusB)
	Instance.new("UICorner", plusB).CornerRadius = UDim.new(0, 5)

	local function refreshVal()
		valLbl.Text = tostring(sub.get())
	end
	table.insert(switchUpdaters, refreshVal)
	refreshVal()

	minusB.MouseButton1Click:Connect(function()
		sub.set(math.clamp(sub.get() - sub.step, sub.min, sub.max))
		syncAllSwitches()
	end)
	plusB.MouseButton1Click:Connect(function()
		sub.set(math.clamp(sub.get() + sub.step, sub.min, sub.max))
		syncAllSwitches()
	end)
end

for idx, cat in ipairs(categoriesData) do
	local cBtn = Instance.new("TextButton")
	cBtn.Name = "Cat_" .. cat.name
	cBtn.Size = UDim2.new(1, -12, 0, 26)
	cBtn.Position = UDim2.fromOffset(6, 8 + (idx - 1) * 30)
	cBtn.BorderSizePixel = 0
	cBtn.Text = cat.name
	cBtn.Font = categoryFont
	cBtn.TextSize = 11.5
	cBtn.TextTruncate = Enum.TextTruncate.AtEnd
	cBtn.ZIndex = 12
	cBtn.Parent = sidebar
	plainText(cBtn)
	Instance.new("UICorner", cBtn).CornerRadius = UDim.new(0, 5)
	catButtons[cat.name] = cBtn

	local page = Instance.new("ScrollingFrame")
	page.Name = "Page_" .. cat.name
	page.Size = UDim2.new(1, 0, 1, 0)
	page.BackgroundTransparency = 1
	page.BorderSizePixel = 0
	page.ScrollBarThickness = 3
	page.CanvasSize = UDim2.fromOffset(0, 0)
	page.Visible = false
	page.ZIndex = 12
	page.Parent = pageArea

	local pLayout = Instance.new("UIListLayout")
	pLayout.Padding = UDim.new(0, 0)
	pLayout.SortOrder = Enum.SortOrder.LayoutOrder
	pLayout.Parent = page

	local pPad = Instance.new("UIPadding")
	pPad.PaddingTop = UDim.new(0, 4)
	pPad.PaddingBottom = UDim.new(0, 24)
	pPad.PaddingLeft = UDim.new(0, 12)
	pPad.PaddingRight = UDim.new(0, 12)
	pPad.Parent = page

	track(pLayout:GetPropertyChangedSignal("AbsoluteContentSize"), function()
		page.CanvasSize = UDim2.fromOffset(0, pLayout.AbsoluteContentSize.Y + 28)
	end)
	catPages[cat.name] = page

	cBtn.MouseButton1Click:Connect(function()
		selectCategory(cat.name)
	end)

	for fIdx, feat in ipairs(cat.features) do
		local hasSub = (feat.subStepper ~= nil)
		local hasNextFeature = (fIdx < #cat.features)
		local groupHeight = hasSub and (hasNextFeature and 62 or 58) or (hasNextFeature and 38 or 32)

		local groupFrame = Instance.new("Frame")
		groupFrame.Name = "Group_" .. feat.label
		groupFrame.LayoutOrder = fIdx
		groupFrame.Size = UDim2.new(1, 0, 0, groupHeight)
		groupFrame.BackgroundTransparency = 1
		groupFrame.ZIndex = 12
		groupFrame.Parent = page

		local rowFrame = Instance.new("Frame")
		rowFrame.Name = "Row_" .. feat.label
		rowFrame.Size = UDim2.new(1, 0, 0, 28)
		rowFrame.BackgroundTransparency = 1
		rowFrame.ZIndex = 13
		rowFrame.Parent = groupFrame

		local nameLbl = Instance.new("TextLabel")
		nameLbl.Size = UDim2.new(1, -78, 1, 0)
		nameLbl.Position = UDim2.fromOffset(0, 0)
		nameLbl.BackgroundTransparency = 1
		nameLbl.Text = feat.label
		nameLbl.TextColor3 = Color3.fromRGB(242, 246, 255)
		nameLbl.TextXAlignment = Enum.TextXAlignment.Left
		nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
		nameLbl.Font = featureFont
		nameLbl.TextSize = 12
		nameLbl.ZIndex = 13
		nameLbl.Parent = rowFrame
		plainText(nameLbl)

		if feat.kind == "toggle" then
			local pill = Instance.new("TextButton")
			pill.Name = "Switch_" .. feat.label
			pill.Size = UDim2.fromOffset(42, 22)
			pill.AnchorPoint = Vector2.new(1, 0.5)
			pill.Position = UDim2.new(1, 0, 0.5, 0)
			pill.BorderSizePixel = 0
			pill.Text = ""
			pill.AutoButtonColor = false
			pill.ZIndex = 15
			pill.Parent = rowFrame
			plainText(pill)
			Instance.new("UICorner", pill).CornerRadius = UDim.new(1, 0)

			local knob = Instance.new("Frame")
			knob.Size = UDim2.fromOffset(16, 16)
			knob.Position = UDim2.fromOffset(3, 3)
			knob.BackgroundColor3 = Color3.fromRGB(245, 248, 252)
			knob.BorderSizePixel = 0
			knob.ZIndex = 16
			knob.Parent = pill
			Instance.new("UICorner", knob).CornerRadius = UDim.new(1, 0)

			local function refreshToggle()
				local isOn = feat.get() == true
				pill.BackgroundColor3 = isOn and Color3.fromRGB(214, 52, 66) or Color3.fromRGB(36, 44, 62)
				pill.BackgroundTransparency = 0.05
				knob.Position = isOn and UDim2.fromOffset(23, 3) or UDim2.fromOffset(3, 3)
			end

			table.insert(switchUpdaters, refreshToggle)
			refreshToggle()

			pill.MouseButton1Click:Connect(function()
				listDropdown.Visible = false
				activeDropdownAnchor = nil
				feat.set(not (feat.get() == true))
				syncAllSwitches()
			end)
		else
			local actBtn = Instance.new("TextButton")
			actBtn.Name = "Action_" .. feat.label
			actBtn.Size = UDim2.fromOffset(72, 22)
			actBtn.AnchorPoint = Vector2.new(1, 0.5)
			actBtn.Position = UDim2.new(1, 0, 0.5, 0)
			actBtn.BackgroundColor3 = Color3.fromRGB(25, 32, 48)
			actBtn.BackgroundTransparency = 0.08
			actBtn.BorderSizePixel = 0
			actBtn.Font = featureFont
			actBtn.TextSize = 10.5
			actBtn.TextColor3 = Color3.fromRGB(238, 244, 252)
			actBtn.TextTruncate = Enum.TextTruncate.AtEnd
			actBtn.ZIndex = 15
			actBtn.Parent = rowFrame
			plainText(actBtn)
			Instance.new("UICorner", actBtn).CornerRadius = UDim.new(0, 5)

			local function refreshAction()
				local txt = type(feat.actionLabel) == "function" and feat.actionLabel() or tostring(feat.actionLabel)
				actBtn.Text = txt
			end
			table.insert(switchUpdaters, refreshAction)
			refreshAction()

			actBtn.MouseButton1Click:Connect(function()
				feat.run(actBtn)
				syncAllSwitches()
			end)
		end

		if feat.subStepper then
			buildSubStepper(groupFrame, feat.subStepper)
		end

		if hasNextFeature then
			local sep = Instance.new("Frame")
			sep.Name = "Sep_" .. feat.label
			sep.Size = UDim2.new(1, 0, 0, 1)
			sep.Position = UDim2.new(0, 0, 1, -1)
			sep.BackgroundColor3 = Color3.fromRGB(34, 43, 62)
			sep.BorderSizePixel = 0
			sep.ZIndex = 12
			sep.Parent = groupFrame
		end
	end
end

selectCategory("Movement")

-- Drag Icon "NV" saja; tap tanpa geser membuka UI utama
do
	local active, moved, pStart, fStart
	track(bubble.InputBegan, function(inp)
		if not active and (inp.UserInputType == Enum.UserInputType.Touch or inp.UserInputType == Enum.UserInputType.MouseButton1) then
			active, moved, pStart, fStart = inp, false, inp.Position, bubble.Position
		end
	end)
	track(UserInputService.InputChanged, function(inp)
		if inp == active and (inp.UserInputType == Enum.UserInputType.Touch or inp.UserInputType.MouseMovement) then
			local delta = inp.Position - pStart
			if delta.Magnitude >= 8 then moved = true end
			if moved and fStart then
				local vp = camera and camera.ViewportSize or Vector2.new(1280, 720)
				local w = bubble.AbsoluteSize.X
				local h = bubble.AbsoluteSize.Y
				local nx = math.clamp(fStart.X.Offset + delta.X, 4, math.max(4, vp.X - w - 4))
				local ny = math.clamp(fStart.Y.Offset + delta.Y, 4, math.max(4, vp.Y - h - 4))
				bubble.Position = UDim2.fromOffset(nx, ny)
			end
		end
	end)
	track(UserInputService.InputEnded, function(inp)
		if inp == active then
			active = nil
			if not moved then
				bubble.Visible = false
				win.Visible = true
			end
		end
	end)
end

minBtn.MouseButton1Click:Connect(function()
	gotoPicker.Visible = false
	listDropdown.Visible = false
	activeDropdownAnchor = nil
	win.Visible = false
	bubble.Visible = true
end)

closeBtn.MouseButton1Click:Connect(function()
	if _G.RannsHubCleanup then
		pcall(_G.RannsHubCleanup)
	end
end)

-- Loop & Event
track(player.Idled, function()
	if not state.antiAfk then return end
	pcall(function()
		VirtualUser:CaptureController()
		VirtualUser:ClickButton2(Vector2.new(0, 0))
	end)
end)

track(player.CharacterAdded, function()
	clearNoclipParts()
	state.ragdollSignalFlag = false
	if state.fly then stopFly() end
	if state.orbit then setOrbit(false, false) else pcall(function() workspace.Gravity = state.baseGravity end) end
	if state.spawn and state.spawnCF then
		task.delay(0.15, function()
			if state.spawn and state.spawnCF then
				zeroVel(getRoot(), state.spawnCF)
			end
		end)
	end
	syncAllSwitches()
end)

track(RunService.Stepped, function()
	if not state.alive then return end

	if state.nc then
		local char = player.Character
		if char then
			for _, p in ipairs(char:GetDescendants()) do
				if p:IsA("BasePart") and p.CanCollide then
					if noclipParts[p] == nil then noclipParts[p] = p.CanCollide end
					p.CanCollide = false
				end
			end
		end
	end
end)

track(RunService.Heartbeat, function(dt)
	if not state.alive then return end

	syncStreakCycle()
	stepRoundControl(dt)

	local r = getRoot()
	if not r then return end

	if state.orbit and state.orbitCenter then
		state.orbitAngle += dt * cfg.orbitSpeed
		local pos = state.orbitCenter + Vector3.new(math.cos(state.orbitAngle) * cfg.orbitRadius, 0, math.sin(state.orbitAngle) * cfg.orbitRadius)
		zeroVel(r, CFrame.lookAt(pos, state.orbitCenter))
		return
	end

	if state.fly then
		local h = getHum()
		local cam = workspace.CurrentCamera or camera
		local vel = Vector3.zero
		if h and h.MoveDirection.Magnitude > 0.01 and cam then
			local look = cam.CFrame.LookVector
			local right = cam.CFrame.RightVector
			local flatLook = Vector3.new(look.X, 0, look.Z)
			local flatRight = Vector3.new(right.X, 0, right.Z)
			if flatLook.Magnitude > 0.001 then flatLook = flatLook.Unit else flatLook = Vector3.new(0, 0, -1) end
			if flatRight.Magnitude > 0.001 then flatRight = flatRight.Unit else flatRight = Vector3.new(1, 0, 0) end
			local dir = (look.Unit * h.MoveDirection:Dot(flatLook)) + (flatRight * h.MoveDirection:Dot(flatRight))
			if dir.Magnitude > 0.001 then vel = dir.Unit * cfg.flySpeed end
		end
		for _, obj in ipairs(flyObjs) do
			if obj:IsA("LinearVelocity") then obj.VectorVelocity = vel end
			if obj:IsA("AlignOrientation") and cam then obj.CFrame = CFrame.lookAt(r.Position, r.Position + cam.CFrame.LookVector) end
		end
		return
	end

	state.eventClock += dt
	if state.token and state.eventClock >= cfg.eventInterval then
		state.eventClock = 0
		local fx = workspace:FindFirstChild("Effects")
		local tickets = fx and fx:FindFirstChild("Tickets")
		local bestPart, bestDist = nil, math.huge
		if tickets then
			for _, t in ipairs(tickets:GetChildren()) do
				local p = t:FindFirstChild("HumanoidRootPart") or t:FindFirstChildWhichIsA("BasePart")
				if p then
					local d = (r.Position - p.Position).Magnitude
					if d < bestDist then bestDist, bestPart = d, p end
				end
			end
		end
		if bestPart then
			zeroVel(r, CFrame.new(bestPart.Position))
		end
	end

	state.botClock += dt
	if state.antiBot and state.botClock >= 0.2 then
		state.botClock = 0
		local playersFolder = workspace:FindFirstChild("Players")
		local nearBot = false
		if playersFolder then
			for _, bot in ipairs(playersFolder:GetChildren()) do
				if bot:GetAttribute("AI") == true then
					local br = bot:FindFirstChild("HumanoidRootPart")
					if br and (r.Position - br.Position).Magnitude < cfg.nextbotRange then
						nearBot = true
						break
					end
				end
			end
		end
		if nearBot then
			local mapObj = workspace:FindFirstChild("Map")
			local spawns = mapObj and mapObj:FindFirstChild("ItemSpawns")
			local bestSpawn, farDist = nil, -math.huge
			if spawns then
				for _, sp in ipairs(spawns:GetChildren()) do
					if sp.Name == "ItemSpawn" and sp:IsA("BasePart") then
						local dist = (sp.Position - r.Position).Magnitude
						if dist > farDist then farDist, bestSpawn = dist, sp end
					end
				end
			end
			if bestSpawn then
				zeroVel(r, bestSpawn.CFrame + Vector3.new(0, 3, 0))
			end
		end
	end
end)

_G.RannsHubCleanup = function()
	state.alive = false
	if hookInstalled and oldNamecall and type(hookmetamethod) == "function" then
		pcall(function()
			hookmetamethod(game, "__namecall", oldNamecall)
		end)
	end
	setNoclip(false)
	stopFly()
	setOrbit(false, false)
	setFullBright(false)
	setInvisWalls(false)
	clearWallConns()
	for _, c in ipairs(conns) do
		pcall(function() c:Disconnect() end)
	end
	table.clear(conns)
	if gui then pcall(function() gui:Destroy() end) end
	_G.RannsHubCleanup = nil
end

syncAllSwitches()
