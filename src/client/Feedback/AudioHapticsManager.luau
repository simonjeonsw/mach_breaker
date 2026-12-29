--!strict
-- Lightweight Procedural Audio & Mobile/Gamepad Haptics Feedback Manager
-- Uses built-in local Roblox SoundService assets (zero external asset failures) wrapped safely in pcall,
-- providing pitch-escalating alternating tap clicks, countdown tones, GO! horn, Overdrive sonic boom,
-- Finish chime, and subtle HapticService pulse feedback.

local HapticService = game:GetService("HapticService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)

-- Built-in Roblox client/Studio local sounds (guaranteed present, zero CDN 404 warnings)
local SFX_TAP_CLICK = "rbxasset://sounds/button.wav"
local SFX_PING = "rbxasset://sounds/electronicpingshort.wav"
local SFX_SWITCH = "rbxasset://sounds/switch.wav"
local SFX_VICTORY = "rbxasset://sounds/victory.wav"

local AudioHapticsManager = {}
AudioHapticsManager.__index = AudioHapticsManager

export type AudioHapticsManagerInstance = typeof(setmetatable(
	{} :: {
		_janitor: any,
		_folder: Folder?,
		_tapSound: Sound?,
		_countdownSound: Sound?,
		_overdriveSound: Sound?,
		_finishSound: Sound?,
		_hapticEffect: Instance?,
		_muted: boolean,
		_hapticSupported: boolean,
		_hapticToken: number,
	},
	AudioHapticsManager
))

local function makeSound(name: string, soundId: string, volume: number, parent: Instance): Sound
	local s = Instance.new("Sound")
	s.Name = name
	s.SoundId = soundId
	s.Volume = volume
	s.RollOffMaxDistance = 100
	s.Parent = parent
	return s
end

function AudioHapticsManager.new(): AudioHapticsManagerInstance
	local janitor = Janitor.new()

	local folder = Instance.new("Folder")
	folder.Name = "HyperStrideAudio"
	folder.Parent = SoundService
	janitor:Add(folder, "Destroy")

	local tapSound = makeSound("TapClick", SFX_TAP_CLICK, 0.35, folder)
	local countdownSound = makeSound("CountdownTone", SFX_PING, 0.48, folder)
	local overdriveSound = makeSound("OverdriveBoom", SFX_SWITCH, 0.62, folder)
	local finishSound = makeSound("FinishChime", SFX_VICTORY, 0.55, folder)

	local ok, supported = pcall(function()
		return HapticService:IsVibrationSupported(Enum.UserInputType.Gamepad1)
	end)

	-- Fix #9 (TASK-040): Pool ONE HapticEffect instance instead of allocating/destroying per tap!
	local pooledHaptic: Instance? = nil
	pcall(function()
		local effect = Instance.new("HapticEffect")
		effect.Type = Enum.HapticEffectType.UIClick
		effect.Parent = folder
		pooledHaptic = effect
	end)

	return setmetatable({
		_janitor = janitor,
		_folder = folder,
		_tapSound = tapSound,
		_countdownSound = countdownSound,
		_overdriveSound = overdriveSound,
		_finishSound = finishSound,
		_hapticEffect = pooledHaptic,
		_muted = false,
		_hapticSupported = if ok and supported then true else false,
		_hapticToken = 0,
	}, AudioHapticsManager)
end

function AudioHapticsManager._playSound(
	self: AudioHapticsManagerInstance,
	sound: Sound?,
	playbackSpeed: number,
	volume: number
)
	if self._muted or not sound then
		return
	end
	pcall(function()
		sound.PlaybackSpeed = playbackSpeed
		sound.Volume = volume
		SoundService:PlayLocalSound(sound)
	end)
end

function AudioHapticsManager._pulseHaptic(
	self: AudioHapticsManagerInstance,
	strength: number,
	durationSec: number
)
	if self._muted then
		return
	end
	-- Try Gamepad1 vibration when supported
	if self._hapticSupported then
		self._hapticToken += 1
		local token = self._hapticToken
		pcall(function()
			HapticService:SetMotor(Enum.UserInputType.Gamepad1, Enum.VibrationMotor.Small, strength)
		end)
		task.delay(durationSec, function()
			if token ~= self._hapticToken then
				return
			end
			pcall(function()
				HapticService:SetMotor(Enum.UserInputType.Gamepad1, Enum.VibrationMotor.Small, 0)
			end)
		end)
	end
	-- Reuse single pooled HapticEffect for mobile touch devices (zero per-tap GC churn)
	if self._hapticEffect then
		pcall(function()
			(self._hapticEffect :: any):Play()
		end)
	end
end

function AudioHapticsManager.SetMuted(self: AudioHapticsManagerInstance, muted: boolean)
	self._muted = muted
	if muted and self._hapticSupported then
		self._hapticToken += 1
		pcall(function()
			HapticService:SetMotor(Enum.UserInputType.Gamepad1, Enum.VibrationMotor.Small, 0)
		end)
	end
end

function AudioHapticsManager.PlayCountdownTick(self: AudioHapticsManagerInstance, stepIndex: number)
	local pitch = 0.92 + math.clamp(stepIndex, 1, 3) * 0.08
	self:_playSound(self._countdownSound, pitch, 0.45)
	self:_pulseHaptic(0.18, 0.05)
end

function AudioHapticsManager.PlayGoHorn(self: AudioHapticsManagerInstance)
	self:_playSound(self._countdownSound, 1.55, 0.65)
	self:_pulseHaptic(0.45, 0.12)
end

function AudioHapticsManager.OnTapPulse(
	self: AudioHapticsManagerInstance,
	actionMask: number,
	isCleanAlt: boolean,
	comboStacks: number
)
	if actionMask == GameTypes.ACTION_CENTER then
		self:_playSound(self._countdownSound, 1.35, 0.55)
		self:_pulseHaptic(0.35, 0.08)
		return
	end

	if isCleanAlt then
		-- Pitch-escalating crisp feedback as alternating streak climbs (0.95 -> 1.65)
		local pitch = 0.95 + math.clamp(comboStacks, 0, 12) * 0.058
		self:_playSound(self._tapSound, pitch, 0.34)
		self:_pulseHaptic(0.14, 0.03)
	else
		-- Lower muted thud on mistimed double-tap or simultaneous mash
		self:_playSound(self._tapSound, 0.62, 0.24)
	end
end

function AudioHapticsManager.PlayTrialResult(
	self: AudioHapticsManagerInstance,
	result: string,
	chain: number
)
	if result == "PERFECT" then
		self:_playSound(self._countdownSound, 1.32 + math.min(8, chain) * 0.055, 0.48)
		self:_pulseHaptic(0.4, 0.07)
	elseif result == "SAFE" then
		self:_playSound(self._tapSound, 1.6, 0.24)
	elseif result == "HIT" or result == "CLEAR" then
		self:_playSound(self._tapSound, 1 + math.min(8, chain) * 0.06, 0.42)
		self:_pulseHaptic(0.2, 0.045)
	else
		self:_playSound(self._tapSound, 0.58, 0.33)
	end
end

function AudioHapticsManager.PlayOverdriveBoom(self: AudioHapticsManagerInstance)
	self:_playSound(self._overdriveSound, 0.58, 0.68)
	self:_playSound(self._countdownSound, 1.85, 0.42)
	self:_pulseHaptic(0.75, 0.16)
end

function AudioHapticsManager.PlayFinishChime(self: AudioHapticsManagerInstance)
	self:_playSound(self._finishSound, 1.05, 0.55)
	self:_pulseHaptic(0.55, 0.15)
end

function AudioHapticsManager.Destroy(self: AudioHapticsManagerInstance)
	self:SetMuted(true)
	self._janitor:Cleanup()
end

return AudioHapticsManager
