--!strict

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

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
	connections: { RBXScriptConnection },
}

local rigs: { [Model]: MowerAudioRig } = {}
local pendingRegister: { [Model]: boolean } = {}
local watchConns: { [Instance]: { RBXScriptConnection } } = {}
local activeMowerForUI: Model? = nil

local gnomeBreakPlayer: AudioPlayer
local receiptPrintPlayer: AudioPlayer
local strimmerBuzzPlayer: AudioPlayer
local audioOutRef: AudioDeviceOutput? = nil
local listenerWireRef: Wire? = nil

local streamerMode = false

local function countRigs(): number
	local n = 0
	for _ in pairs(rigs) do
		n += 1
	end
	return n
end

local function isListenerWireValid(): boolean
	return listenerWireRef ~= nil
		and listenerWireRef.Parent ~= nil
		and listenerWireRef.SourceInstance ~= nil
		and listenerWireRef.TargetInstance ~= nil
end

local function wire(source: Instance, target: Instance): Wire
	local w = Instance.new("Wire")
	w.SourceInstance = source
	w.TargetInstance = target
	w.Parent = source
	return w
end

local function makePlayer(name: string, assetId: string, looping: boolean, volume: number, parent: Instance, created: { Instance }?): AudioPlayer
	local p = Instance.new("AudioPlayer")
	p.Name = name
	p.Asset = assetId
	p.Looping = looping
	p.Volume = volume
	p.Parent = parent
	if created then
		table.insert(created, p)
	end
	return p
end

local function ensureEmitter(parent: BasePart, name: string, created: { Instance }?): AudioEmitter
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("AudioEmitter") then
		return existing
	end
	local emitter = Instance.new("AudioEmitter")
	emitter.Name = name
	emitter.Parent = parent
	if created then
		table.insert(created, emitter)
	end
	return emitter
end

local function ensureListenerAndOutput(): AudioDeviceOutput
	local out = SoundService:FindFirstChild("OneMoreLawnAudioOut") :: AudioDeviceOutput?
	if not out then
		out = Instance.new("AudioDeviceOutput")
		out.Name = "OneMoreLawnAudioOut"
		out.Parent = SoundService
	end
	audioOutRef = out

	local function attachListenerToCamera()
		local cam = workspace.CurrentCamera
		if not cam then
			return
		end
		local listener = cam:FindFirstChild("OneMoreLawnListener") :: AudioListener?
		if not listener then
			listener = Instance.new("AudioListener")
			listener.Name = "OneMoreLawnListener"
			listener.Parent = cam
		end
		local existingWire = listener:FindFirstChildOfClass("Wire")
		if existingWire then
			existingWire.SourceInstance = listener
			existingWire.TargetInstance = out
			listenerWireRef = existingWire
		else
			listenerWireRef = wire(listener, out)
		end
	end

	attachListenerToCamera()
	workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(attachListenerToCamera)

	return out
end

local function syncEngineAudio(rig: MowerAudioRig)
	local engineOn = rig.model:GetAttribute("EngineOn") == true
	if engineOn then
		if rig.enginePlayer.Volume <= 0 then
			rig.enginePlayer.Volume = 0.28
		end
		if not rig.enginePlayer.IsPlaying then
			rig.enginePlayer:Play()
		end
		print(string.format(
			"[AudioController][DEBUG] Engine ON (%s): IsReady=%s IsPlaying=%s Vol=%.2f ListenerWire=%s",
			rig.model.Name,
			tostring(rig.enginePlayer.IsReady),
			tostring(rig.enginePlayer.IsPlaying),
			rig.enginePlayer.Volume,
			tostring(isListenerWireValid())
		))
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
		print(string.format(
			"[AudioController][DEBUG] Radio ON (%s): IsReady=%s IsPlaying=%s Vol=%.2f StreamerMode=%s",
			rig.model.Name,
			tostring(rig.radioPlayer.IsReady),
			tostring(rig.radioPlayer.IsPlaying),
			rig.radioPlayer.Volume,
			tostring(streamerMode)
		))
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

local function playRigSwitchClick(rig: MowerAudioRig)
	rig.switchPlayer.TimePosition = 0
	rig.switchPlayer:Play()
end

local function unregisterMower(inst: Instance)
	if not inst:IsA("Model") then
		return
	end
	pendingRegister[inst] = nil
	local rig = rigs[inst]
	if not rig then
		return
	end
	for i = 1, #rig.connections do
		rig.connections[i]:Disconnect()
	end
	table.clear(rig.connections)
	for i = 1, #rig.createdInstances do
		rig.createdInstances[i]:Destroy()
	end
	table.clear(rig.createdInstances)
	rigs[inst] = nil
	if activeMowerForUI == inst then
		activeMowerForUI = nil
	end
end

local function registerMower(inst: Instance)
	if not inst:IsA("Model") or rigs[inst] or pendingRegister[inst] then
		return
	end
	if not inst:IsDescendantOf(workspace) then
		return
	end

	pendingRegister[inst] = true
	task.spawn(function()
		-- Under Workspace.StreamingEnabled = true, the Model replicates before its child BaseParts.
		-- Wait for Chassis & BladeDeck to stream in before building the 3D Audio API rig.
		local chassis = (inst:FindFirstChild("Chassis") or inst:WaitForChild("Chassis", 15)) :: BasePart?
		local bladeDeck = (inst:FindFirstChild("BladeDeck") or inst:WaitForChild("BladeDeck", 15)) :: BasePart?
		local radioBox = (inst:FindFirstChild("RadioBox") or inst:WaitForChild("RadioBox", 3)) :: BasePart?
		local fuelCap = (inst:FindFirstChild("FuelCap") or inst:WaitForChild("FuelCap", 3)) :: BasePart?

		pendingRegister[inst] = nil

		if rigs[inst] or not inst:IsDescendantOf(workspace) or not CollectionService:HasTag(inst, Config.MOWER_TAG) then
			return
		end
		if not chassis or not bladeDeck then
			return
		end

		local created: { Instance } = {}

		-- 3D Emitter on Chassis (Engine, Starter, Switch Click)
		local chassisEmitter = ensureEmitter(chassis, "ChassisEmitter", created)
		local enginePlayer = makePlayer("EnginePlayer", Config.AUDIO_IDS.ENGINE_LOOP, true, 0, chassis, created)
		local starterPlayer = makePlayer("StarterPlayer", Config.AUDIO_IDS.STARTER_CRANK, false, 0.55, chassis, created)
		local switchPlayer = makePlayer("SwitchPlayer", Config.AUDIO_IDS.SWITCH_CLICK, false, 0.55, chassis, created)
		table.insert(created, wire(enginePlayer, chassisEmitter))
		table.insert(created, wire(starterPlayer, chassisEmitter))
		table.insert(created, wire(switchPlayer, chassisEmitter))

		-- 3D Emitter on BladeDeck (Grass ASMR + Sidewalk Sparks)
		local deckEmitter = ensureEmitter(bladeDeck, "DeckEmitter", created)
		local grassCutPlayer = makePlayer("GrassCutPlayer", Config.AUDIO_IDS.GRASS_CUT, true, 0.5, bladeDeck, created)
		local sparkPlayer = makePlayer("SparkPlayer", Config.AUDIO_IDS.SIDEWALK_SPARK, true, 0.65, bladeDeck, created)
		table.insert(created, wire(grassCutPlayer, deckEmitter))
		table.insert(created, wire(sparkPlayer, deckEmitter))

		-- 3D Emitter on RadioBox with transistor EQ filter
		local radioHost = radioBox or chassis
		local radioEmitter = ensureEmitter(radioHost, "RadioEmitter", created)
		local radioPlayer = makePlayer("RadioPlayer", Config.AUDIO_IDS.RADIO_TRACKS[1], true, Config.RADIO_VOLUME, radioHost, created)
		local eq = Instance.new("AudioEqualizer")
		eq.Name = "TransistorEQ"
		eq.LowGain = Config.RADIO_EQ_LOW
		eq.MidGain = Config.RADIO_EQ_MID
		eq.HighGain = Config.RADIO_EQ_HIGH
		eq.Parent = radioHost
		table.insert(created, eq)
		table.insert(created, wire(radioPlayer, eq))
		table.insert(created, wire(eq, radioEmitter))

		-- 3D Emitter on FuelCap (or Chassis fallback) for Fuel Pouring
		local fuelHost = fuelCap or chassis
		local fuelEmitter = ensureEmitter(fuelHost, "FuelEmitter", created)
		local fuelPourPlayer = makePlayer("FuelPourPlayer", Config.AUDIO_IDS.FUEL_POUR, true, 0.65, fuelHost, created)
		table.insert(created, wire(fuelPourPlayer, fuelEmitter))

		local rig: MowerAudioRig = {
			model = inst,
			chassis = chassis,
			enginePlayer = enginePlayer,
			starterPlayer = starterPlayer,
			switchPlayer = switchPlayer,
			grassCutPlayer = grassCutPlayer,
			sparkPlayer = sparkPlayer,
			radioPlayer = radioPlayer,
			fuelPourPlayer = fuelPourPlayer,
			enginePitchCurrent = Config.ENGINE_PITCH_IDLE,
			createdInstances = created,
			connections = {},
		}
		rigs[inst] = rig

		table.insert(rig.connections, inst:GetAttributeChangedSignal("EngineOn"):Connect(function()
			if rig.starterPlayer.IsPlaying then
				rig.starterPlayer:Stop()
			end
			playRigSwitchClick(rig)
			syncEngineAudio(rig)
		end))
		table.insert(rig.connections, inst:GetAttributeChangedSignal("BladeEngaged"):Connect(function()
			playRigSwitchClick(rig)
		end))
		table.insert(rig.connections, inst:GetAttributeChangedSignal("IsCutting"):Connect(function()
			syncCuttingAudio(rig)
		end))
		table.insert(rig.connections, inst:GetAttributeChangedSignal("SparkActive"):Connect(function()
			syncSparkAudio(rig)
		end))
		table.insert(rig.connections, inst:GetAttributeChangedSignal("RadioOn"):Connect(function()
			playRigSwitchClick(rig)
			syncRadioAudio(rig)
		end))
		table.insert(rig.connections, inst:GetAttributeChangedSignal("IsPouringFuel"):Connect(function()
			syncFuelPourAudio(rig)
		end))
		-- If Chassis or BladeDeck streams out, clean up rig so it rebuilds cleanly on stream-in
		table.insert(rig.connections, chassis.AncestryChanged:Connect(function(_, parent)
			if parent == nil then
				unregisterMower(inst)
			end
		end))
		table.insert(rig.connections, inst.Destroying:Connect(function()
			unregisterMower(inst)
		end))

		syncEngineAudio(rig)
		syncCuttingAudio(rig)
		syncSparkAudio(rig)
		syncRadioAudio(rig)
		syncFuelPourAudio(rig)

		print(string.format(
			"[AudioController][DEBUG] Rig ready: %s | totalRigs=%d | ListenerWire=%s | EngineReady=%s",
			inst.Name,
			countRigs(),
			tostring(isListenerWireValid()),
			tostring(enginePlayer.IsReady)
		))
	end)
end

local function getTargetRig(mowerModel: Model?): MowerAudioRig?
	if mowerModel and rigs[mowerModel] then
		return rigs[mowerModel]
	end
	if activeMowerForUI and rigs[activeMowerForUI] then
		return rigs[activeMowerForUI]
	end
	local _, first = next(rigs)
	return first
end

function AudioController.setActiveMower(mowerModel: Model?)
	activeMowerForUI = mowerModel
	if mowerModel and not rigs[mowerModel] then
		registerMower(mowerModel)
	end
end

function AudioController.playStarterCrank(mowerModel: Model?)
	local rig = getTargetRig(mowerModel)
	if not rig then
		warn("[AudioController][DEBUG] playStarterCrank skipped: no rig found (totalRigs=" .. tostring(countRigs()) .. ")")
		return
	end
	rig.starterPlayer.TimePosition = 0
	rig.starterPlayer:Play()
	print(string.format(
		"[AudioController][DEBUG] Starter crank (%s): IsReady=%s IsPlaying=%s ListenerWire=%s",
		rig.model.Name,
		tostring(rig.starterPlayer.IsReady),
		tostring(rig.starterPlayer.IsPlaying),
		tostring(isListenerWireValid())
	))
end

function AudioController.stopStarterCrank(mowerModel: Model?)
	if mowerModel then
		local rig = rigs[mowerModel]
		if rig and rig.starterPlayer.IsPlaying then
			rig.starterPlayer:Stop()
		end
		return
	end
	for _, rig in pairs(rigs) do
		if rig.starterPlayer.IsPlaying then
			rig.starterPlayer:Stop()
		end
	end
end

function AudioController.playSwitchClick(mowerModel: Model?)
	local rig = getTargetRig(mowerModel)
	if rig then
		playRigSwitchClick(rig)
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

function AudioController.setStreamerMode(enabled: boolean)
	streamerMode = enabled
	for _, rig in pairs(rigs) do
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
	local audioOut = ensureListenerAndOutput()

	-- 2D UI / Event / Handheld Tool SFX routed straight to AudioDeviceOutput
	gnomeBreakPlayer = makePlayer("GnomeBreakPlayer", Config.AUDIO_IDS.GNOME_BREAK, false, 0.75, audioOut)
	receiptPrintPlayer = makePlayer("ReceiptPrintPlayer", Config.AUDIO_IDS.RECEIPT_PRINT, false, 0.65, audioOut)
	strimmerBuzzPlayer = makePlayer("StrimmerBuzzPlayer", Config.AUDIO_IDS.STRIMMER_BUZZ, true, 0.38, audioOut)
	strimmerBuzzPlayer.PlaybackSpeed = 1.85
	wire(gnomeBreakPlayer, audioOut)
	wire(receiptPrintPlayer, audioOut)
	wire(strimmerBuzzPlayer, audioOut)

	local function watchTaggedMower(inst: Instance)
		if not inst:IsA("Model") or watchConns[inst] then
			return
		end
		local conns: { RBXScriptConnection } = {}
		table.insert(conns, inst.AncestryChanged:Connect(function()
			if inst:IsDescendantOf(workspace) then
				registerMower(inst)
			else
				unregisterMower(inst)
			end
		end))
		-- Re-attempt registration when streamed-in BaseParts (Chassis/BladeDeck) arrive later
		table.insert(conns, inst.ChildAdded:Connect(function(child: Instance)
			if not rigs[inst] and (child.Name == "Chassis" or child.Name == "BladeDeck") then
				registerMower(inst)
			end
		end))
		watchConns[inst] = conns

		if inst:IsDescendantOf(workspace) then
			registerMower(inst)
		end
	end

	local function unwatchTaggedMower(inst: Instance)
		local conns = watchConns[inst]
		if conns then
			for i = 1, #conns do
				conns[i]:Disconnect()
			end
			watchConns[inst] = nil
		end
		unregisterMower(inst)
	end

	for _, inst in ipairs(CollectionService:GetTagged(Config.MOWER_TAG)) do
		watchTaggedMower(inst)
	end
	CollectionService:GetInstanceAddedSignal(Config.MOWER_TAG):Connect(watchTaggedMower)
	CollectionService:GetInstanceRemovedSignal(Config.MOWER_TAG):Connect(unwatchTaggedMower)

	RunService.Heartbeat:Connect(function(dt: number)
		for _, rig in pairs(rigs) do
			if rig.model:GetAttribute("EngineOn") ~= true then
				continue
			end
			local speed = rig.chassis.AssemblyLinearVelocity.Magnitude
			local norm = math.clamp(speed / 18, 0, 1)
			local targetPitch = Config.ENGINE_PITCH_IDLE + (Config.ENGINE_PITCH_MAX - Config.ENGINE_PITCH_IDLE) * norm
			rig.enginePitchCurrent += (targetPitch - rig.enginePitchCurrent) * math.min(1, dt * 8)
			rig.enginePlayer.PlaybackSpeed = rig.enginePitchCurrent
			rig.enginePlayer.Volume = 0.28 + norm * 0.24
		end
	end)

	print(string.format(
		"[AudioController] Initialized multi-mower 3D Audio API (S12-1) | taggedNow=%d | ListenerWire=%s | AudioOut=%s",
		#CollectionService:GetTagged(Config.MOWER_TAG),
		tostring(isListenerWireValid()),
		tostring(audioOutRef ~= nil)
	))
end

return AudioController
