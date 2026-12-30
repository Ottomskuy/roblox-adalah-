--!strict

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local SettingsStore = require(Shared:WaitForChild("SettingsStore"))

local AudioController = {}

type MowerAudioRig = {
	model: Model,
	chassis: BasePart,
	enginePlayer: AudioPlayer,
	starterPlayer: AudioPlayer,
	switchPlayer: AudioPlayer,
	grassCutPlayer: AudioPlayer,
	sparkPlayer: AudioPlayer,
	radioPlayer: AudioPlayer,
	fuelPourPlayer: AudioPlayer,
	enginePitchCurrent: number,
	createdInstances: { Instance },
	conns: { RBXScriptConnection },
}

local rigsByModel: { [Model]: MowerAudioRig } = {}
local pendingSetup: { [Model]: boolean } = {}
local tagWatchConns: { [Instance]: RBXScriptConnection } = {}

local gnomeBreakPlayer: AudioPlayer? = nil
local receiptPrintPlayer: AudioPlayer? = nil
local strimmerBuzzPlayer: AudioPlayer? = nil
local coffeeSipPlayer: AudioPlayer? = nil
local softBumpPlayer: AudioPlayer? = nil

local streamerMode = false

local function wire(source: Instance, target: Instance): Wire
	local w = Instance.new("Wire")
	w.SourceInstance = source
	w.TargetInstance = target
	w.Parent = source
	return w
end

local function makePlayer(name: string, assetId: string, looping: boolean, volume: number, parent: Instance): AudioPlayer
	local p = Instance.new("AudioPlayer")
	p.Name = name
	p.Asset = assetId
	p.Looping = looping
	p.Volume = volume
	p.Parent = parent
	return p
end

local function ensureEmitter(parent: BasePart, name: string): (AudioEmitter, boolean)
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("AudioEmitter") then
		return existing, false
	end
	local emitter = Instance.new("AudioEmitter")
	emitter.Name = name
	emitter.Parent = parent
	return emitter, true
end

local function ensureListenerAndOutput(): AudioDeviceOutput
	local out = SoundService:FindFirstChild("OneMoreLawnAudioOut") :: AudioDeviceOutput?
	if not out then
		out = Instance.new("AudioDeviceOutput")
		out.Name = "OneMoreLawnAudioOut"
		out.Parent = SoundService
	end

	local cam = workspace.CurrentCamera
	if cam then
		local listener = cam:FindFirstChild("OneMoreLawnListener") :: AudioListener?
		if not listener then
			listener = Instance.new("AudioListener")
			listener.Name = "OneMoreLawnListener"
			listener.Parent = cam
		end
		if not listener:FindFirstChildOfClass("Wire") then
			wire(listener, out)
		end
	end

	return out
end

local function syncEngineAudio(rig: MowerAudioRig)
	local engineOn = rig.model:GetAttribute("EngineOn") == true
	if engineOn then
		if not rig.enginePlayer.IsPlaying then
			rig.enginePlayer:Play()
		end
	else
		if rig.enginePlayer.IsPlaying then
			rig.enginePlayer:Stop()
		end
		rig.enginePlayer.Volume = 0
	end
end

local function syncCuttingAudio(rig: MowerAudioRig)
	local cutting = rig.model:GetAttribute("IsCutting") == true
	if cutting then
		if not rig.grassCutPlayer.IsPlaying then
			rig.grassCutPlayer:Play()
		end
	else
		if rig.grassCutPlayer.IsPlaying then
			rig.grassCutPlayer:Stop()
		end
	end
end

local function syncSparkAudio(rig: MowerAudioRig)
	local active = rig.model:GetAttribute("SparkActive") == true
	if active then
		if not rig.sparkPlayer.IsPlaying then
			rig.sparkPlayer:Play()
		end
	else
		if rig.sparkPlayer.IsPlaying then
			rig.sparkPlayer:Stop()
		end
	end
end

local function syncRadioAudio(rig: MowerAudioRig)
	local radioOn = rig.model:GetAttribute("RadioOn") == true and not streamerMode
	if radioOn then
		rig.radioPlayer.Volume = Config.RADIO_VOLUME
		if not rig.radioPlayer.IsPlaying then
			rig.radioPlayer:Play()
		end
	else
		if rig.radioPlayer.IsPlaying then
			rig.radioPlayer:Stop()
		end
	end
end

local function syncFuelPourAudio(rig: MowerAudioRig)
	local pouring = rig.model:GetAttribute("IsPouringFuel") == true
	if pouring then
		if not rig.fuelPourPlayer.IsPlaying then
			rig.fuelPourPlayer:Play()
		end
	else
		if rig.fuelPourPlayer.IsPlaying then
			rig.fuelPourPlayer:Stop()
		end
	end
end

local function teardownMowerRig(model: Model)
	pendingSetup[model] = nil
	local rig = rigsByModel[model]
	if not rig then
		return
	end
	rigsByModel[model] = nil
	for i = 1, #rig.conns do
		rig.conns[i]:Disconnect()
	end
	table.clear(rig.conns)
	for i = 1, #rig.createdInstances do
		local inst = rig.createdInstances[i]
		if inst.Parent then
			inst:Destroy()
		end
	end
	table.clear(rig.createdInstances)
end

local function setupMowerRig(model: Model)
	if not model:IsDescendantOf(workspace) or rigsByModel[model] or pendingSetup[model] then
		return
	end
	pendingSetup[model] = true

	-- Wait gracefully for StreamingEnabled parts
	local chassisInst = model:WaitForChild("Chassis", 10)
	local bladeDeckInst = model:WaitForChild("BladeDeck", 10)
	if not pendingSetup[model] or not model:IsDescendantOf(workspace) then
		pendingSetup[model] = nil
		return
	end
	pendingSetup[model] = nil

	if not (chassisInst and chassisInst:IsA("BasePart"))
		or not (bladeDeckInst and bladeDeckInst:IsA("BasePart"))
	then
		return
	end

	local radioBoxInst = model:FindFirstChild("RadioBox")
	local radioHost: BasePart = if radioBoxInst and radioBoxInst:IsA("BasePart") then radioBoxInst else chassisInst
	local fuelCapInst = model:FindFirstChild("FuelCap")
	local fuelHost: BasePart = if fuelCapInst and fuelCapInst:IsA("BasePart") then fuelCapInst else chassisInst

	local created: { Instance } = {}

	-- 3D Emitter on Chassis (Engine, Starter, Switch Click)
	local chassisEmitter, chNew = ensureEmitter(chassisInst, "ChassisEmitter")
	if chNew then table.insert(created, chassisEmitter) end
	local enginePlayer = makePlayer("EnginePlayer", Config.AUDIO_IDS.ENGINE_LOOP, true, 0, chassisInst)
	local starterPlayer = makePlayer("StarterPlayer", Config.AUDIO_IDS.STARTER_CRANK, false, 0.55, chassisInst)
	local switchPlayer = makePlayer("SwitchPlayer", Config.AUDIO_IDS.SWITCH_CLICK, false, 0.55, chassisInst)
	table.insert(created, enginePlayer)
	table.insert(created, starterPlayer)
	table.insert(created, switchPlayer)
	wire(enginePlayer, chassisEmitter)
	wire(starterPlayer, chassisEmitter)
	wire(switchPlayer, chassisEmitter)

	-- 3D Emitter on BladeDeck (Grass ASMR + Sidewalk Sparks)
	local deckEmitter, dkNew = ensureEmitter(bladeDeckInst, "DeckEmitter")
	if dkNew then table.insert(created, deckEmitter) end
	local grassCutPlayer = makePlayer("GrassCutPlayer", Config.AUDIO_IDS.GRASS_CUT, true, 0.5, bladeDeckInst)
	local sparkPlayer = makePlayer("SparkPlayer", Config.AUDIO_IDS.SIDEWALK_SPARK, true, 0.65, bladeDeckInst)
	table.insert(created, grassCutPlayer)
	table.insert(created, sparkPlayer)
	wire(grassCutPlayer, deckEmitter)
	wire(sparkPlayer, deckEmitter)

	-- 3D Emitter on RadioBox with transistor EQ filter
	local radioEmitter, rdNew = ensureEmitter(radioHost, "RadioEmitter")
	if rdNew then table.insert(created, radioEmitter) end
	local radioPlayer = makePlayer("RadioPlayer", Config.AUDIO_IDS.RADIO_TRACKS[1], true, Config.RADIO_VOLUME, radioHost)
	local eq = Instance.new("AudioEqualizer")
	eq.Name = "TransistorEQ"
	eq.LowGain = Config.RADIO_EQ_LOW
	eq.MidGain = Config.RADIO_EQ_MID
	eq.HighGain = Config.RADIO_EQ_HIGH
	eq.Parent = radioHost
	table.insert(created, radioPlayer)
	table.insert(created, eq)
	wire(radioPlayer, eq)
	wire(eq, radioEmitter)

	-- 3D Emitter on FuelCap (or Chassis fallback) for Fuel Pouring
	local fuelEmitter, flNew = ensureEmitter(fuelHost, "FuelEmitter")
	if flNew then table.insert(created, fuelEmitter) end
	local fuelPourPlayer = makePlayer("FuelPourPlayer", Config.AUDIO_IDS.FUEL_POUR, true, 0.65, fuelHost)
	table.insert(created, fuelPourPlayer)
	wire(fuelPourPlayer, fuelEmitter)

	local rig: MowerAudioRig = {
		model = model,
		chassis = chassisInst,
		enginePlayer = enginePlayer,
		starterPlayer = starterPlayer,
		switchPlayer = switchPlayer,
		grassCutPlayer = grassCutPlayer,
		sparkPlayer = sparkPlayer,
		radioPlayer = radioPlayer,
		fuelPourPlayer = fuelPourPlayer,
		enginePitchCurrent = Config.ENGINE_PITCH_IDLE,
		createdInstances = created,
		conns = {},
	}

	rigsByModel[model] = rig

	table.insert(rig.conns, model:GetAttributeChangedSignal("EngineOn"):Connect(function()
		if rig.starterPlayer.IsPlaying then
			rig.starterPlayer:Stop()
		end
		rig.switchPlayer.TimePosition = 0
		rig.switchPlayer:Play()
		syncEngineAudio(rig)
	end))
	table.insert(rig.conns, model:GetAttributeChangedSignal("BladeEngaged"):Connect(function()
		rig.switchPlayer.TimePosition = 0
		rig.switchPlayer:Play()
	end))
	table.insert(rig.conns, model:GetAttributeChangedSignal("IsCutting"):Connect(function()
		syncCuttingAudio(rig)
	end))
	table.insert(rig.conns, model:GetAttributeChangedSignal("SparkActive"):Connect(function()
		syncSparkAudio(rig)
	end))
	table.insert(rig.conns, model:GetAttributeChangedSignal("RadioOn"):Connect(function()
		rig.switchPlayer.TimePosition = 0
		rig.switchPlayer:Play()
		syncRadioAudio(rig)
	end))
	table.insert(rig.conns, model:GetAttributeChangedSignal("IsPouringFuel"):Connect(function()
		syncFuelPourAudio(rig)
	end))
	table.insert(rig.conns, model.Destroying:Connect(function()
		teardownMowerRig(model)
	end))

	syncEngineAudio(rig)
	syncCuttingAudio(rig)
	syncSparkAudio(rig)
	syncRadioAudio(rig)
	syncFuelPourAudio(rig)
end

local function watchTaggedMower(inst: Instance)
	if not inst:IsA("Model") then
		return
	end
	if inst:IsDescendantOf(workspace) then
		task.spawn(setupMowerRig, inst)
	end
	if not tagWatchConns[inst] then
		tagWatchConns[inst] = inst.AncestryChanged:Connect(function()
			if inst:IsDescendantOf(workspace) then
				task.spawn(setupMowerRig, inst)
			else
				teardownMowerRig(inst)
			end
		end)
	end
end

local function unwatchTaggedMower(inst: Instance)
	local conn = tagWatchConns[inst]
	if conn then
		conn:Disconnect()
		tagWatchConns[inst] = nil
	end
	if inst:IsA("Model") then
		teardownMowerRig(inst)
	end
end

local function resolveTargetRig(targetMower: Model?): MowerAudioRig?
	if targetMower then
		return rigsByModel[targetMower]
	end
	local lp = Players.LocalPlayer
	local char = if lp then lp.Character else nil
	local hum = if char then char:FindFirstChildOfClass("Humanoid") else nil
	local seat = if hum then hum.SeatPart else nil
	if seat then
		local curr: Instance? = seat.Parent
		while curr and curr ~= workspace do
			if curr:IsA("Model") and rigsByModel[curr] then
				return rigsByModel[curr]
			end
			curr = curr.Parent
		end
	end
	for _, rig in pairs(rigsByModel) do
		return rig
	end
	return nil
end

function AudioController.playStarterCrank(targetMower: Model?)
	local rig = resolveTargetRig(targetMower)
	if not rig then
		return
	end
	rig.starterPlayer.TimePosition = 0
	rig.starterPlayer:Play()
end

function AudioController.stopStarterCrank(targetMower: Model?)
	if targetMower then
		local rig = rigsByModel[targetMower]
		if rig and rig.starterPlayer.IsPlaying then
			rig.starterPlayer:Stop()
		end
		return
	end
	for _, rig in pairs(rigsByModel) do
		if rig.starterPlayer.IsPlaying then
			rig.starterPlayer:Stop()
		end
	end
end

function AudioController.playSwitchClick(targetMower: Model?)
	local rig = resolveTargetRig(targetMower)
	if rig then
		rig.switchPlayer.TimePosition = 0
		rig.switchPlayer:Play()
	end
end

function AudioController.playGnomeBreak()
	if gnomeBreakPlayer then
		gnomeBreakPlayer.TimePosition = 0
		gnomeBreakPlayer:Play()
	end
end

function AudioController.playReceiptPrint()
	if receiptPrintPlayer then
		receiptPrintPlayer.TimePosition = 0
		receiptPrintPlayer:Play()
	end
end

function AudioController.playCoffeeSip()
	if coffeeSipPlayer then
		coffeeSipPlayer.TimePosition = 0
		coffeeSipPlayer:Play()
	end
end

function AudioController.playSoftBump()
	if softBumpPlayer then
		softBumpPlayer.TimePosition = 0
		softBumpPlayer:Play()
	end
end

function AudioController.setStreamerMode(enabled: boolean)
	streamerMode = enabled
	for _, rig in pairs(rigsByModel) do
		syncRadioAudio(rig)
	end
end

function AudioController.setStrimmerActive(active: boolean)
	if not strimmerBuzzPlayer then
		return
	end
	if active then
		if not strimmerBuzzPlayer.IsPlaying then
			strimmerBuzzPlayer:Play()
		end
	else
		if strimmerBuzzPlayer.IsPlaying then
			strimmerBuzzPlayer:Stop()
		end
	end
end

function AudioController.init(_remotesFolder: Folder)
	streamerMode = SettingsStore.isStreamerModeEnabled()

	local audioOut = ensureListenerAndOutput()
	workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
		ensureListenerAndOutput()
	end)

	-- 2D UI / Event / Handheld Tool SFX routed straight to AudioDeviceOutput
	gnomeBreakPlayer = makePlayer("GnomeBreakPlayer", Config.AUDIO_IDS.GNOME_BREAK, false, 0.75, audioOut)
	receiptPrintPlayer = makePlayer("ReceiptPrintPlayer", Config.AUDIO_IDS.RECEIPT_PRINT, false, 0.65, audioOut)
	strimmerBuzzPlayer = makePlayer("StrimmerBuzzPlayer", Config.AUDIO_IDS.STRIMMER_BUZZ, true, 0.38, audioOut)
	strimmerBuzzPlayer.PlaybackSpeed = 1.85
	coffeeSipPlayer = makePlayer("CoffeeSipPlayer", Config.AUDIO_IDS.COFFEE_SIP, false, 0.7, audioOut)
	softBumpPlayer = makePlayer("SoftBumpPlayer", Config.AUDIO_IDS.SOFT_BUMP, false, 0.65, audioOut)
	wire(gnomeBreakPlayer, audioOut)
	wire(receiptPrintPlayer, audioOut)
	wire(strimmerBuzzPlayer, audioOut)
	wire(coffeeSipPlayer, audioOut)
	wire(softBumpPlayer, audioOut)

	SettingsStore.onChanged(function(st)
		AudioController.setStreamerMode(st.streamerMode)
	end)

	-- Multi-mower 3D audio rig registration (Workspace descendants only)
	for _, inst in ipairs(CollectionService:GetTagged(Config.MOWER_TAG)) do
		watchTaggedMower(inst)
	end
	CollectionService:GetInstanceAddedSignal(Config.MOWER_TAG):Connect(watchTaggedMower)
	CollectionService:GetInstanceRemovedSignal(Config.MOWER_TAG):Connect(unwatchTaggedMower)

	local defaultMower = workspace:FindFirstChild(Config.MOWER_NAME)
	if defaultMower then
		watchTaggedMower(defaultMower)
	end

	-- Dynamic engine pitch & volume smoothing across all active mowers
	RunService.Heartbeat:Connect(function(dt: number)
		local alpha = math.min(1, dt * 8)
		for _, rig in pairs(rigsByModel) do
			if rig.model:GetAttribute("EngineOn") ~= true then
				continue
			end
			local speed = rig.chassis.AssemblyLinearVelocity.Magnitude
			local norm = math.clamp(speed / 18, 0, 1)
			local targetPitch = Config.ENGINE_PITCH_IDLE + (Config.ENGINE_PITCH_MAX - Config.ENGINE_PITCH_IDLE) * norm
			rig.enginePitchCurrent += (targetPitch - rig.enginePitchCurrent) * alpha
			rig.enginePlayer.PlaybackSpeed = rig.enginePitchCurrent
			rig.enginePlayer.Volume = 0.28 + norm * 0.24
		end
	end)

	print("[AudioController] Initialized multi-mower modern Roblox Audio API")
end

return AudioController
