local Maid = require(script.Parent.Parent.Maid)
local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Portal = require(script.Parent.Parent.Portal.Portal)
local Types = require(script.Parent.Parent.Types)

local groupCounter = 0

type GroupStats = {
	portals: number,
	bound: boolean,
}

local PortalGroup = {}
PortalGroup.__index = PortalGroup

function PortalGroup.new(config: Types.PortalGroupConfig?)
	local self = setmetatable({}, PortalGroup)

	self.bindingId = groupCounter + 1
	groupCounter += 1

	self.maid = Maid.new()
	self.portals = {} -- [Portal] = true (set)
	self.characters = {} -- [Model] = true (set)
	self.discoveredByPart = {} -- [BasePart] = Portal
	self.discoveredByPairKey = {} -- [string] = BasePart

	self.config = {
		autoDiscoverTag = config and config.autoDiscoverTag or "ImmersivePortal",
		pairAttribute = config and config.pairAttribute or "PortalPair",
		faceAttribute = config and config.faceAttribute or "PortalFace",
		defaultPortalConfig = config and config.defaultPortalConfig or {},
	}

	self.autoDiscoveryActive = false
	self.bound = false
	self.humanoid = nil :: Humanoid?
	self.world = nil :: Instance?

	return self
end

function PortalGroup:addPortal(portal: any)
	if self.portals[portal] then return end

	self.portals[portal] = true

	if self.humanoid then
		portal:setHumanoid(self.humanoid)
	end

	if self.world then
		portal:setWorld(self.world, self.characters)
	end

	-- Auto-clone characters into newly added portals
	for character in self.characters do
		portal:addCharacter(character)
	end

	-- Skybox setup
	local partA = portal:getPartA()
	local partB = portal:getPartB()

	local partASky = partA:FindFirstChildOfClass("Sky")
	local partBSky = partB:FindFirstChildOfClass("Sky")
	local lightingSky = Lighting:FindFirstChildOfClass("Sky")

	portal:getWindowA():setSkybox(partBSky or lightingSky)
	portal:getWindowB():setSkybox(partASky or lightingSky)
end

function PortalGroup:removePortal(portal: any, destroyPortal: boolean?)
	if not self.portals[portal] then return end
	self.portals[portal] = nil

	if destroyPortal then
		portal:destroy()
	end
end

function PortalGroup:setHumanoid(humanoid: Humanoid?)
	self.humanoid = humanoid
	for portal in self.portals do
		portal:setHumanoid(humanoid)
	end
end

function PortalGroup:addCharacter(character: Model)
	if self.characters[character] then return end

	self.characters[character] = true

	for portal in self.portals do
		portal:addCharacter(character)
	end

	self.maid:GiveTask(character.Destroying:Connect(function()
		self:removeCharacter(character)
	end))
end

function PortalGroup:removeCharacter(character: Model)
	if not self.characters[character] then return end
	self.characters[character] = nil

	for portal in self.portals do
		portal:removeCharacter(character)
	end
end

function PortalGroup:trackAllPlayers()
	local localPlayer = Players.LocalPlayer

	local function bind(player: Player, character: Model)
		character:WaitForChild("Humanoid")
		character:WaitForChild("HumanoidRootPart")

		if not player.HasAppearanceLoaded then
			player.CharacterAppearanceLoaded:Wait()
		end

		if player == localPlayer then
			local humanoid = character:WaitForChild("Humanoid") :: Humanoid
			self:setHumanoid(humanoid)
		end

		self:addCharacter(character)
	end

	local function track(player: Player)
		self.maid:GiveTask(player.CharacterAdded:Connect(function(c)
			bind(player, c)
		end))

		if player.Character then
			task.spawn(bind, player, player.Character)
		end
	end

	self.maid:GiveTask(Players.PlayerAdded:Connect(track))

	for _, player in Players:GetPlayers() do
		track(player)
	end
end

function PortalGroup:setWorld(world: Instance)
	self.world = world
	for portal in self.portals do
		portal:setWorld(world, self.characters)
	end
end

function PortalGroup:attachWorld(world: Instance)
	self:setWorld(world) -- deprecated
end

function PortalGroup:enableAutoDiscovery()
	if self.autoDiscoveryActive then return end
	self.autoDiscoveryActive = true

	-- Initial tagged parts
	for _, inst in CollectionService:GetTagged(self.config.autoDiscoverTag) do
		if inst:IsA("BasePart") then
			self:tryRegister(inst)
		end
	end

	self.maid:GiveTask(CollectionService:GetInstanceAddedSignal(self.config.autoDiscoverTag):Connect(function(inst)
		if inst:IsA("BasePart") then
			self:tryRegister(inst)
		end
	end))

	self.maid:GiveTask(CollectionService:GetInstanceRemovedSignal(self.config.autoDiscoverTag):Connect(function(inst)
		if inst:IsA("BasePart") then
			self:tryUnregister(inst)
		end
	end))
end

function PortalGroup:bind()
	if self.bound then return end
	self.bound = true

	local lastRawCFrame: CFrame? = nil
	local lastRawFocus: CFrame? = nil

	local beforeName = `PortalGroup{self.bindingId}_BeforeInput`
	local afterName = `PortalGroup{self.bindingId}_AfterCamera`

	RunService:BindToRenderStep(beforeName, Enum.RenderPriority.Input.Value - 1, function()
		local camera = Workspace.CurrentCamera
		if not camera or not lastRawCFrame or not lastRawFocus then return end
		camera.CFrame = lastRawCFrame
		camera.Focus = lastRawFocus
	end)

	RunService:BindToRenderStep(afterName, Enum.RenderPriority.Camera.Value + 1, function()
		local camera = Workspace.CurrentCamera
		if not camera then return end

		local workingCam = camera.CFrame
		local workingFocus = camera.Focus
		local rawCam = workingCam
		local rawFocus = workingFocus

		for portal in self.portals do
			local result = portal:update(workingCam, workingFocus)
			workingCam = result.cframe
			workingFocus = result.focus
			rawCam = result.rawCFrame
			rawFocus = result.rawFocus
		end

		camera.CFrame = workingCam
		camera.Focus = workingFocus

		lastRawCFrame = rawCam
		lastRawFocus = rawFocus
	end)

	self.maid:GiveTask(function()
		RunService:UnbindFromRenderStep(beforeName)
		RunService:UnbindFromRenderStep(afterName)
	end)
end

function PortalGroup:unbind()
	if not self.bound then return end
	self.bound = false

	RunService:UnbindFromRenderStep(`PortalGroup{self.bindingId}_BeforeInput`)
	RunService:UnbindFromRenderStep(`PortalGroup{self.bindingId}_AfterCamera`)
end

function PortalGroup:getPortals()
	local arr = {}
	for portal in self.portals do
		table.insert(arr, portal)
	end
	return arr
end

function PortalGroup:getStats(): GroupStats
	local count = 0
	for _ in self.portals do count += 1 end
	return { portals = count, bound = self.bound }
end

function PortalGroup:destroy()
	self:unbind()

	for portal in self.portals do
		portal:destroy()
	end

	self.portals = {}
	self.discoveredByPart = {}
	self.discoveredByPairKey = {}
	self.maid:DoCleaning()
end

-- Private Methods

function PortalGroup:tryRegister(part: BasePart)
	if self.discoveredByPart[part] then return end
	if not part:IsDescendantOf(Workspace) then return end

	local pairKey = part:GetAttribute(self.config.pairAttribute)
	if typeof(pairKey) ~= "string" then return end

	local key = pairKey
	local partner = self.discoveredByPairKey[key]

	if not partner then
		self.discoveredByPairKey[key] = part
		return
	end

	if partner == part then return end

	self.discoveredByPairKey[key] = nil

	-- Merge config
	local default = self.config.defaultPortalConfig
	local cfg: Types.PortalConfig = table.clone(default)

	cfg.surfaceA = self:faceFor(partner) or default.surfaceA
	cfg.surfaceB = self:faceFor(part) or default.surfaceB

	local newPortal = Portal.new(partner, part, cfg)

	self.discoveredByPart[partner] = newPortal
	self.discoveredByPart[part] = newPortal
	self:addPortal(newPortal)
end

function PortalGroup:tryUnregister(part: BasePart)
	local portal = self.discoveredByPart[part]
	if not portal then
		-- Clear pending pair
		for key, candidate in self.discoveredByPairKey do
			if candidate == part then
				self.discoveredByPairKey[key] = nil
				break
			end
		end
		return
	end

	self.discoveredByPart[portal:getPartA()] = nil
	self.discoveredByPart[portal:getPartB()] = nil
	self:removePortal(portal, true)
end

function PortalGroup:faceFor(part: BasePart): Enum.NormalId?
	local raw = part:GetAttribute(self.config.faceAttribute)
	if typeof(raw) ~= "number" then return nil end

	local v = raw
	if v == Enum.NormalId.Top.Value then
		return Enum.NormalId.Top
	elseif v == Enum.NormalId.Bottom.Value then
		return Enum.NormalId.Bottom
	elseif v == Enum.NormalId.Left.Value then
		return Enum.NormalId.Left
	elseif v == Enum.NormalId.Right.Value then
		return Enum.NormalId.Right
	elseif v == Enum.NormalId.Back.Value then
		return Enum.NormalId.Back
	else
		return Enum.NormalId.Front
	end
end

return PortalGroup
