--!strict
-- Multi-Platform Input Adapter (PC A/D + J/L + Arrows, Console L1/R1 + X/B, Mobile Dual Thumb Pads)
-- Suppresses default Roblox TouchGui Jump & Move controls during race phases per 09_UI_UX_WIREFRAME_AND_SAFEAREA_SPEC.md.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Janitor = require(ReplicatedStorage.Packages.Janitor)
local ActiveProfile = require(ReplicatedStorage.Shared.Profiles.ActiveProfile)
local GameTypes = require(ReplicatedStorage.Shared.Types.GameTypes)
local InputChordPolicy = require(ReplicatedStorage.Shared.MathCore.InputChordPolicy)
local NetworkSchema = require(ReplicatedStorage.Shared.Types.NetworkSchema)

export type PulseCallback = (actionMask: number, seqId: number, elapsedSec: number) -> ()

local InputAdapter = {}
InputAdapter.__index = InputAdapter

export type InputAdapterInstance = typeof(setmetatable(
	{} :: {
		_janitor: any,
		_enabled: boolean,
		_raceStartClock: number,
		_round: number,
		_seqId: number,
		_onPulse: PulseCallback?,
		_mashRemote: RemoteEvent?,
		_leftDown: boolean,
		_rightDown: boolean,
		_chordState: InputChordPolicy.InputChordState,
		_chordWindowMs: number,
	},
	InputAdapter
))

local LEFT_KEYS: { [Enum.KeyCode]: boolean } = {
	[Enum.KeyCode.A] = true,
	[Enum.KeyCode.Left] = true,
	[Enum.KeyCode.J] = true,
	[Enum.KeyCode.ButtonL1] = true,
	[Enum.KeyCode.ButtonX] = true,
}

local RIGHT_KEYS: { [Enum.KeyCode]: boolean } = {
	[Enum.KeyCode.D] = true,
	[Enum.KeyCode.Right] = true,
	[Enum.KeyCode.L] = true,
	[Enum.KeyCode.ButtonR1] = true,
	[Enum.KeyCode.ButtonB] = true,
}

local CENTER_KEYS: { [Enum.KeyCode]: boolean } = {
	[Enum.KeyCode.Space] = true,
	[Enum.KeyCode.ButtonA] = true,
}

function InputAdapter.new(): InputAdapterInstance
	return setmetatable({
		_janitor = Janitor.new(),
		_enabled = false,
		_raceStartClock = 0,
		_seqId = 0,
		_round = -1,
		_onPulse = nil :: PulseCallback?,
		_mashRemote = nil :: RemoteEvent?,
		_leftDown = false,
		_rightDown = false,
		_chordState = InputChordPolicy.NewState(),
		_chordWindowMs = ActiveProfile.controlsAndFeel.simultaneousChordWindowMs,
	}, InputAdapter)
end

function InputAdapter.IsRaceActive(self: InputAdapterInstance): boolean
	return self._enabled
end

function InputAdapter.SetTouchControlsSuppressed(self: InputAdapterInstance, suppressed: boolean)
	-- Hide default mobile jump button and thumbstick during active sprint heats
	local localPlayer = Players.LocalPlayer
	if not localPlayer then
		return
	end
	local playerGui = localPlayer:FindFirstChildOfClass("PlayerGui")
	if playerGui then
		local touchGui = playerGui:FindFirstChild("TouchGui")
		if touchGui and touchGui:IsA("ScreenGui") then
			touchGui.Enabled = not suppressed
		end
	end

	if suppressed then
		ContextActionService:BindActionAtPriority(
			"HyperStride_SinkJump",
			function(_name: string, inputState: Enum.UserInputState)
				if inputState == Enum.UserInputState.Begin and self._enabled then
					self:EmitPulse(GameTypes.ACTION_CENTER)
				end
				return Enum.ContextActionResult.Sink
			end,
			false,
			Enum.ContextActionPriority.High.Value,
			Enum.KeyCode.Space,
			Enum.KeyCode.ButtonA
		)
	else
		ContextActionService:UnbindAction("HyperStride_SinkJump")
	end
end

function InputAdapter.EmitPulse(self: InputAdapterInstance, actionMask: number)
	if not self._enabled then
		return
	end
	self._seqId = (self._seqId + 1) % 256
	local elapsed = math.max(0, os.clock() - self._raceStartClock)

	if self._onPulse then
		self._onPulse(actionMask, self._seqId, elapsed)
	end
	if self._mashRemote then
		local buf = NetworkSchema.PackMashPulse({
			actionMask = actionMask,
			seqId = self._seqId,
			clientElapsedSec = elapsed,
		})
		self._mashRemote:FireServer(buf, self._round)
	end
end

function InputAdapter.EmitDirectionalPulse(
	self: InputAdapterInstance,
	side: InputChordPolicy.ChordSide
)
	if not self._enabled then
		return
	end
	local mask = InputChordPolicy.ResolveDirectionalPulse(
		self._chordState,
		side,
		os.clock(),
		self._chordWindowMs
	)
	self:EmitPulse(mask)
end

function InputAdapter.SetRaceActive(self: InputAdapterInstance, active: boolean, round: number?)
	self._enabled = active
	if active then
		self._round = round or -1
		self._raceStartClock = os.clock()
		self._seqId = 0
		self._leftDown = false
		self._rightDown = false
		InputChordPolicy.Reset(self._chordState)
	end
	self:SetTouchControlsSuppressed(active)
end

function InputAdapter.Init(
	self: InputAdapterInstance,
	mashRemote: RemoteEvent,
	onPulse: PulseCallback
)
	self._mashRemote = mashRemote
	self._onPulse = onPulse

	self._janitor:Add(
		UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
			if gameProcessed or not self._enabled then
				return
			end
			local kc = input.KeyCode
			if LEFT_KEYS[kc] then
				self._leftDown = true
				self:EmitDirectionalPulse("LEFT")
			elseif RIGHT_KEYS[kc] then
				self._rightDown = true
				self:EmitDirectionalPulse("RIGHT")
			elseif CENTER_KEYS[kc] then
				self:EmitPulse(GameTypes.ACTION_CENTER)
			end
		end)
	)

	self._janitor:Add(UserInputService.InputEnded:Connect(function(input: InputObject)
		local kc = input.KeyCode
		if LEFT_KEYS[kc] then
			self._leftDown = false
		elseif RIGHT_KEYS[kc] then
			self._rightDown = false
		end
	end))
end

function InputAdapter.Destroy(self: InputAdapterInstance)
	self:SetTouchControlsSuppressed(false)
	self._janitor:Cleanup()
end

return InputAdapter
