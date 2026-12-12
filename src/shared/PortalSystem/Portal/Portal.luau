local Maid = require(script.Parent.Parent.Maid)
local Signal = require(script.Parent.Parent.Signal) 	

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Types = require(script.Parent.Parent.Types)
local PortalWindow = require(script.Parent.Parent.Window.PortalWindow)

local mirrorCFrameForCamera = require(script.Parent.Parent.Util.Mirror).mirrorCFrameForCamera
local mirrorCFrameForTeleport = require(script.Parent.Parent.Util.Mirror).mirrorCFrameForTeleport
local segmentCrossesRect = require(script.Parent.Parent.Util.Mirror).segmentCrossesRect
local segmentCrossesRectBidirectional = require(script.Parent.Parent.Util.Mirror).segmentCrossesRectBidirectional
local Y_SPIN = require(script.Parent.Parent.Util.Mirror).Y_SPIN

local function defaultGuiParent(): Instance
	local player = Players.LocalPlayer
	assert(player, "Portal: no LocalPlayer — this library is client-only. Run portals from a client controller / LocalScript.")
	return player:WaitForChild("PlayerGui")
end

local portalCounter = 0

type PortalConfig = Types.PortalConfig

type CharacterEntry = {
    a: { [Instance]: Instance },
    b: { [Instance]: Instance },
}

type PortalSide = "A" | "B"

export type UpdateResult = {
    cframe: CFrame,
    focus: CFrame,
    rawCFrame: CFrame,
    rawFocus: CFrame,
}

-- Class
local Portal = {}
Portal.__index = Portal

-- Constructor
function Portal.new(partA: BasePart, partB: BasePart, config: Types.PortalConfig?)
	local self = setmetatable({}, Portal)

	self.bindingId = portalCounter + 1
	portalCounter += 1

	self.partA = partA
	self.partB = partB

	local camera = Workspace.CurrentCamera
	self.lastCameraCFrame = camera and camera.CFrame or CFrame.new()
	self.lastCameraFocus = camera and camera.Focus or CFrame.new()

	self.config = {
		yawFlip = config and config.yawFlip or math.pi,
		teleportCooldown = config and config.teleportCooldown or 0.1,
	}

	local guiContainer = defaultGuiParent()

	self.windowA = PortalWindow.fromPart(
		partA,
		config and config.surfaceA or Enum.NormalId.Front,
		guiContainer,
		config and config.windowA or {}
	)

	self.windowB = PortalWindow.fromPart(
		partB,
		config and config.surfaceB or Enum.NormalId.Front,
		guiContainer,
		config and config.windowB or {}
	)

	self.maid = Maid.new()
	self.maid:GiveTask(function() self.windowA:destroy() end)
	self.maid:GiveTask(function() self.windowB:destroy() end)
	self.maid:GiveTask(function() self.entered:DisconnectAll() end)
	self.maid:GiveTask(function() self.exited:DisconnectAll() end)
	self.maid:GiveTask(function() self.teleported:DisconnectAll() end)

	self.entered = Signal.new()
	self.exited = Signal.new()
	self.teleported = Signal.new()

	self.humanoid = nil
	self.hrp = nil
	self.lastHrpPosition = nil
	self.teleportTick = 0
	self.inside = {}  -- Map<PortalSide, boolean>
	self.world = nil
	self.worldLookupA = nil
	self.worldLookupB = nil
	self.worldMaid = nil
	self.characterLookups = {}  -- Map<Model, CharacterEntry>
	self.bound = false

	return self
end

function Portal:getWindowA(): any
	return self.windowA
end

function Portal:getWindowB(): any
	return self.windowB
end

function Portal:getPartA(): BasePart
	return self.partA
end

function Portal:getPartB(): BasePart
	return self.partB
end

function Portal:setHumanoid(humanoid: Humanoid?)
	self.humanoid = humanoid
	self.hrp = humanoid and humanoid.RootPart
	self.lastHrpPosition = self.hrp and self.hrp.Position
end

function Portal:setWorld(world: Instance, extraExclude: {Instance}?)
	self:clearWorld()

	self.world = world

	local excludeFromA = { [self.partB] = true }
	local excludeFromB = { [self.partA] = true }

	if extraExclude then
		for _, inst in extraExclude do
			excludeFromA[inst] = true
			excludeFromB[inst] = true
		end
	end

	self.worldLookupA = self.windowA:cloneInto({world}, nil, nil, nil, excludeFromA)
	self.worldLookupB = self.windowB:cloneInto({world}, nil, nil, nil, excludeFromB)

	local worldMaid = Maid.new()
	self.worldMaid = worldMaid

	worldMaid:GiveTask(world.ChildAdded:Connect(function(inst)
		self:onWorldChildAdded(inst, excludeFromA, excludeFromB)
	end))

	worldMaid:GiveTask(world.ChildRemoved:Connect(function(inst)
		self:onWorldChildRemoved(inst)
	end))
end

function Portal:onWorldChildAdded(
	inst: Instance,
	excludeFromA: {[Instance]: boolean},
	excludeFromB: {[Instance]: boolean}
)
	local cloneRootA = self.worldLookupA and self.worldLookupA[self.world]
	local cloneRootB = self.worldLookupB and self.worldLookupB[self.world]

	if cloneRootA and self.worldLookupA then
		self.windowA:cloneInto({inst}, nil, cloneRootA, self.worldLookupA, excludeFromA)
	end

	if cloneRootB and self.worldLookupB then
		self.windowB:cloneInto({inst}, nil, cloneRootB, self.worldLookupB, excludeFromB)
	end
end

function Portal:onWorldChildRemoved(inst: Instance)
	if self.worldLookupA then
		local clone = self.worldLookupA[inst]
		if clone then
			clone:Destroy()
			self.worldLookupA[inst] = nil
		end
	end

	if self.worldLookupB then
		local clone = self.worldLookupB[inst]
		if clone then
			clone:Destroy()
			self.worldLookupB[inst] = nil
		end
	end
end

function Portal:addCharacter(character: Model)
	self:removeCharacter(character)

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local previousDistance = humanoid and humanoid.DisplayDistanceType

	if humanoid then
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	end

	local wasArchivable = character.Archivable
	character.Archivable = true

	local entry: CharacterEntry = {
		a = self.windowA:cloneInto({character}),
		b = self.windowB:cloneInto({character}),
	}

	character.Archivable = wasArchivable

	if humanoid and previousDistance then
		humanoid.DisplayDistanceType = previousDistance
	end

	self.characterLookups[character] = entry
end

function Portal:removeCharacter(character: Model)
	local entry = self.characterLookups[character]
	if not entry then return end

	if entry.a[character] then
		entry.a[character]:Destroy()
	end
	if entry.b[character] then
		entry.b[character]:Destroy()
	end

	self.characterLookups[character] = nil
end

function Portal:bind()
	if self.bound then return end
	self.bound = true

	local beforeName = `Portal{self.bindingId}_BeforeInput`
	local afterName = `Portal{self.bindingId}_AfterCamera`

	RunService:BindToRenderStep(beforeName, Enum.RenderPriority.Input.Value - 1, function()
		local camera = Workspace.CurrentCamera
		if not camera then return end
		camera.CFrame = self.lastCameraCFrame
		camera.Focus = self.lastCameraFocus
	end)

	RunService:BindToRenderStep(afterName, Enum.RenderPriority.Camera.Value + 1, function()
		local camera = Workspace.CurrentCamera
		if not camera then return end
		local result = self:update(camera.CFrame, camera.Focus)
		camera.CFrame = result.cframe
		camera.Focus = result.focus
	end)

	self.maid:GiveTask(function()
		RunService:UnbindFromRenderStep(beforeName)
		RunService:UnbindFromRenderStep(afterName)
	end)
end

function Portal:unbind()
	if not self.bound then return end
	self.bound = false

	RunService:UnbindFromRenderStep(`Portal{self.bindingId}_BeforeInput`)
	RunService:UnbindFromRenderStep(`Portal{self.bindingId}_AfterCamera`)
end

function Portal:update(camCFrame: CFrame, focusCFrame: CFrame): UpdateResult
	local surfaceA = self.windowA:getSurfaceCFrame()
	local sizeA = self.windowA:getSurfaceSize()
	local surfaceB = self.windowB:getSurfaceCFrame()
	local sizeB = self.windowB:getSurfaceSize()

	local workingCam = camCFrame
	local workingFocus = focusCFrame

	-- Teleport logic
	if self.hrp and self.humanoid and self.lastHrpPosition then
		local now = os.clock()
		if now - self.teleportTick > self.config.teleportCooldown then
			if segmentCrossesRectBidirectional(self.lastHrpPosition, self.hrp.Position, surfaceA, sizeA) then
				workingCam, workingFocus = self:performTeleport(workingCam, workingFocus, surfaceA, surfaceB)
				self.teleportTick = now
				self.teleported:Fire("A", "B")
			elseif segmentCrossesRectBidirectional(self.lastHrpPosition, self.hrp.Position, surfaceB, sizeB) then
				workingCam, workingFocus = self:performTeleport(workingCam, workingFocus, surfaceB, surfaceA)
				self.teleportTick = now
				self.teleported:Fire("B", "A")
			end
		end
		self.lastHrpPosition = self.hrp.Position
	end

	-- Snapshot raw
	local rawCam = workingCam
	local rawFocus = workingFocus
	self.lastCameraCFrame = rawCam
	self.lastCameraFocus = rawFocus

	-- Camera-through-portal
	local insideA = false
	local insideB = false

	if segmentCrossesRect(workingFocus.Position, workingCam.Position, surfaceA, sizeA) then
		workingCam = mirrorCFrameForCamera(workingCam, surfaceA, surfaceB)
		workingFocus = mirrorCFrameForCamera(workingFocus, surfaceA, surfaceB)
		insideA = true
	elseif segmentCrossesRect(workingFocus.Position, workingCam.Position, surfaceB, sizeB) then
		workingCam = mirrorCFrameForCamera(workingCam, surfaceB, surfaceA)
		workingFocus = mirrorCFrameForCamera(workingFocus, surfaceB, surfaceA)
		insideB = true
	end

	self:markInside("A", insideA)
	self:markInside("B", insideB)
	self:syncCharacters(surfaceA, surfaceB)

	-- Render
	local camThroughA = mirrorCFrameForCamera(workingCam, surfaceA, surfaceB)
	self.windowA:render(camThroughA, surfaceB * Y_SPIN, sizeB)

	local camThroughB = mirrorCFrameForCamera(workingCam, surfaceB, surfaceA)
	self.windowB:render(camThroughB, surfaceA * Y_SPIN, sizeA)

	return {
		cframe = workingCam,
		focus = workingFocus,
		rawCFrame = rawCam,
		rawFocus = rawFocus,
	}
end

function Portal:destroy()
	self:unbind()
	self:clearWorld()

	for character, _ in self.characterLookups do
		self:removeCharacter(character)
	end

	self.maid:DoCleaning()
end

function Portal:clearWorld()
	if self.worldMaid then
		self.worldMaid:DoCleaning()
		self.worldMaid = nil
	end

	if self.worldLookupA then
		local root = self.worldLookupA[self.world]
		if root then root:Destroy() end
		self.worldLookupA = nil
	end

	if self.worldLookupB then
		local root = self.worldLookupB[self.world]
		if root then root:Destroy() end
		self.worldLookupB = nil
	end

	self.world = nil
end

function Portal:performTeleport(
	camCF: CFrame,
	focusCF: CFrame,
	from: CFrame,
	to: CFrame
): (CFrame, CFrame)
	local hrp = self.hrp
	local humanoid = self.humanoid
	if not hrp or not humanoid then
		return camCF, focusCF
	end

	local hrpCF = hrp.CFrame
	local localVel = hrpCF:VectorToObjectSpace(hrp.AssemblyLinearVelocity)
	local localMoveDir = hrpCF:VectorToObjectSpace(humanoid.MoveDirection)

	local newHRP = mirrorCFrameForTeleport(hrpCF, from, to)
	hrp.CFrame = newHRP
	hrp.AssemblyLinearVelocity = newHRP:VectorToWorldSpace(localVel)
	humanoid:Move(newHRP:VectorToWorldSpace(localMoveDir))

	self.lastHrpPosition = hrp.Position

	local newCam = mirrorCFrameForCamera(camCF, from, to)
	local newFocus = mirrorCFrameForCamera(focusCF, from, to)

	return newCam, newFocus
end

function Portal:markInside(side: PortalSide, isInside: boolean)
	local previously = self.inside[side] or false
	if previously == isInside then return end

	self.inside[side] = isInside

	if isInside then
		self.entered:Fire(side)
	else
		self.exited:Fire(side)
	end
end

-- Window A displays the world around portal B (and vice versa), so a character
-- clone shown in window A must be mirrored A -> B. That makes someone who is
-- halfway through a portal visibly emerge from the partner portal.
function Portal:syncCharacters(surfaceA: CFrame, surfaceB: CFrame)
	for _, entry in self.characterLookups do
		self:syncLookup(entry.a, surfaceA, surfaceB)
		self:syncLookup(entry.b, surfaceB, surfaceA)
	end
end

function Portal:syncLookup(lookup: {[Instance]: Instance}, from: CFrame, to: CFrame)
	for real, fake in lookup do
		if real:IsA("BasePart") and fake:IsA("BasePart") then
			fake.CFrame = mirrorCFrameForCamera(real.CFrame, from, to)
			fake.LocalTransparencyModifier = real.LocalTransparencyModifier
		end
	end
end

return Portal
