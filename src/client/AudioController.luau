--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local AudioController = {}

local mower: Model
local chassis: BasePart
local bladeDeck: BasePart
local radioBox: BasePart?

local enginePlayer: AudioPlayer
local starterPlayer: AudioPlayer
local switchPlayer: AudioPlayer
local grassCutPlayer: AudioPlayer
local sparkPlayer: AudioPlayer
local radioPlayer: AudioPlayer
local gnomeBreakPlayer: AudioPlayer
local receiptPrintPlayer: AudioPlayer
local fuelPourPlayer: AudioPlayer
local strimmerBuzzPlayer: AudioPlayer

local streamerMode = false
local enginePitchCurrent = Config.ENGINE_PITCH_IDLE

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

local function ensureEmitter(parent: BasePart, name: string): AudioEmitter
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("AudioEmitter") then
		return existing
	end
	local emitter = Instance.new("AudioEmitter")
	emitter.Name = name
	emitter.Parent = parent
	return emitter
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

local function syncEngineAudio()
	local engineOn = mower:GetAttribute("EngineOn") == true
	if engineOn then
		if not enginePlayer.IsPlaying then
			enginePlayer:Play()
		end
	else
		if enginePlayer.IsPlaying then
			enginePlayer:Stop()
		end
		enginePlayer.Volume = 0
	end
end

local function syncCuttingAudio()
	local cutting = mower:GetAttribute("IsCutting") == true
	if cutting then
		if not grassCutPlayer.IsPlaying then
			grassCutPlayer:Play()
		end
	else
		if grassCutPlayer.IsPlaying then
			grassCutPlayer:Stop()
		end
	end
end

local function syncSparkAudio()
	local active = mower:GetAttribute("SparkActive") == true
	if active then
		if not sparkPlayer.IsPlaying then
			sparkPlayer:Play()
		end
	else
		if sparkPlayer.IsPlaying then
			sparkPlayer:Stop()
		end
	end
end

local function syncRadioAudio()
	local radioOn = mower:GetAttribute("RadioOn") == true and not streamerMode
	if radioOn then
		radioPlayer.Volume = Config.RADIO_VOLUME
		if not radioPlayer.IsPlaying then
			radioPlayer:Play()
		end
	else
		if radioPlayer.IsPlaying then
			radioPlayer:Stop()
		end
	end
end

local function syncFuelPourAudio()
	local pouring = mower:GetAttribute("IsPouringFuel") == true
	if pouring then
		if not fuelPourPlayer.IsPlaying then
			fuelPourPlayer:Play()
		end
	else
		if fuelPourPlayer.IsPlaying then
			fuelPourPlayer:Stop()
		end
	end
end

function AudioController.playStarterCrank()
	if not starterPlayer then
		return
	end
	starterPlayer.TimePosition = 0
	starterPlayer:Play()
end

function AudioController.stopStarterCrank()
	if starterPlayer and starterPlayer.IsPlaying then
		starterPlayer:Stop()
	end
end

function AudioController.playSwitchClick()
	if switchPlayer then
		switchPlayer.TimePosition = 0
		switchPlayer:Play()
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
	syncRadioAudio()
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
	mower = workspace:WaitForChild(Config.MOWER_NAME) :: Model
	chassis = mower:WaitForChild("Chassis") :: BasePart
	bladeDeck = mower:WaitForChild("BladeDeck") :: BasePart
	radioBox = mower:FindFirstChild("RadioBox") :: BasePart?

	local audioOut = ensureListenerAndOutput()

	-- 3D Emitter on Chassis (Engine, Starter, Switch Click)
	local chassisEmitter = ensureEmitter(chassis, "ChassisEmitter")
	enginePlayer = makePlayer("EnginePlayer", Config.AUDIO_IDS.ENGINE_LOOP, true, 0, chassis)
	starterPlayer = makePlayer("StarterPlayer", Config.AUDIO_IDS.STARTER_CRANK, false, 0.55, chassis)
	switchPlayer = makePlayer("SwitchPlayer", Config.AUDIO_IDS.SWITCH_CLICK, false, 0.55, chassis)
	wire(enginePlayer, chassisEmitter)
	wire(starterPlayer, chassisEmitter)
	wire(switchPlayer, chassisEmitter)

	-- 3D Emitter on BladeDeck (Grass ASMR + Sidewalk Sparks)
	local deckEmitter = ensureEmitter(bladeDeck, "DeckEmitter")
	grassCutPlayer = makePlayer("GrassCutPlayer", Config.AUDIO_IDS.GRASS_CUT, true, 0.5, bladeDeck)
	sparkPlayer = makePlayer("SparkPlayer", Config.AUDIO_IDS.SIDEWALK_SPARK, true, 0.65, bladeDeck)
	wire(grassCutPlayer, deckEmitter)
	wire(sparkPlayer, deckEmitter)

	-- 3D Emitter on RadioBox with transistor EQ filter
	local radioHost = radioBox or chassis
	local radioEmitter = ensureEmitter(radioHost, "RadioEmitter")
	radioPlayer = makePlayer("RadioPlayer", Config.AUDIO_IDS.RADIO_TRACKS[1], true, Config.RADIO_VOLUME, radioHost)
	local eq = Instance.new("AudioEqualizer")
	eq.Name = "TransistorEQ"
	eq.LowGain = Config.RADIO_EQ_LOW
	eq.MidGain = Config.RADIO_EQ_MID
	eq.HighGain = Config.RADIO_EQ_HIGH
	eq.Parent = radioHost
	wire(radioPlayer, eq)
	wire(eq, radioEmitter)

	-- 3D Emitter on FuelCap (or Chassis fallback) for Fuel Pouring
	local fuelHost = (mower:FindFirstChild("FuelCap") :: BasePart?) or chassis
	local fuelEmitter = ensureEmitter(fuelHost, "FuelEmitter")
	fuelPourPlayer = makePlayer("FuelPourPlayer", Config.AUDIO_IDS.FUEL_POUR, true, 0.65, fuelHost)
	wire(fuelPourPlayer, fuelEmitter)

	-- 2D UI / Event / Handheld Tool SFX routed straight to AudioDeviceOutput
	gnomeBreakPlayer = makePlayer("GnomeBreakPlayer", Config.AUDIO_IDS.GNOME_BREAK, false, 0.75, audioOut)
	receiptPrintPlayer = makePlayer("ReceiptPrintPlayer", Config.AUDIO_IDS.RECEIPT_PRINT, false, 0.65, audioOut)
	strimmerBuzzPlayer = makePlayer("StrimmerBuzzPlayer", Config.AUDIO_IDS.STRIMMER_BUZZ, true, 0.38, audioOut)
	strimmerBuzzPlayer.PlaybackSpeed = 1.85
	wire(gnomeBreakPlayer, audioOut)
	wire(receiptPrintPlayer, audioOut)
	wire(strimmerBuzzPlayer, audioOut)

	-- Attribute listeners
	mower:GetAttributeChangedSignal("EngineOn"):Connect(function()
		AudioController.stopStarterCrank()
		AudioController.playSwitchClick()
		syncEngineAudio()
	end)
	mower:GetAttributeChangedSignal("BladeEngaged"):Connect(function()
		AudioController.playSwitchClick()
	end)
	mower:GetAttributeChangedSignal("IsCutting"):Connect(syncCuttingAudio)
	mower:GetAttributeChangedSignal("SparkActive"):Connect(syncSparkAudio)
	mower:GetAttributeChangedSignal("RadioOn"):Connect(function()
		AudioController.playSwitchClick()
		syncRadioAudio()
	end)
	mower:GetAttributeChangedSignal("IsPouringFuel"):Connect(syncFuelPourAudio)

	-- Dynamic engine pitch & volume smoothing
	RunService.Heartbeat:Connect(function(dt: number)
		if mower:GetAttribute("EngineOn") ~= true then
			return
		end
		local speed = chassis.AssemblyLinearVelocity.Magnitude
		local norm = math.clamp(speed / 18, 0, 1)
		local targetPitch = Config.ENGINE_PITCH_IDLE + (Config.ENGINE_PITCH_MAX - Config.ENGINE_PITCH_IDLE) * norm
		enginePitchCurrent += (targetPitch - enginePitchCurrent) * math.min(1, dt * 8)
		enginePlayer.PlaybackSpeed = enginePitchCurrent
		enginePlayer.Volume = 0.28 + norm * 0.24
	end)

	syncEngineAudio()
	syncCuttingAudio()
	syncSparkAudio()
	syncRadioAudio()
	syncFuelPourAudio()
	print("[AudioController] Initialized with modern Roblox Audio API")
end

return AudioController
