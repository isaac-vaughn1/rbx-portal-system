local Maid = require(script.Parent.Parent.Maid)
local CollectionService = game:GetService("CollectionService")
local Workspace = game:GetService("Workspace")
local Types = require(script.Parent.Parent.Types)

local applyLightingToFrame = require(script.Parent.Parent.Util.Lighting).applyLightingToFrame
local resolveLighting = require(script.Parent.Parent.Util.Lighting).resolveLighting
local Y_SPIN = require(script.Parent.Parent.Util.Mirror).Y_SPIN
local createSkyboxModel = require(script.Parent.Parent.Util.Skybox).createSkyboxModel

local PI2 = math.pi / 2
local UNIT_Y = Vector3.new(0, 1, 0)
local UNIT_NZ = Vector3.new(0, 0, -1)
local XZ_MASK = Vector3.new(1, 0, 1)
local YZ_MASK = Vector3.new(0, 1, 1)

local DEFAULT_CANVAS_SIZE = Vector2.new(1024, 1024)
local DEFAULT_SURFACE = Enum.NormalId.Front

-- Type Definitions
type WindowConfig = Types.WindowConfig

type SurfaceInfo = {
	cframe: CFrame,
	size: Vector3,
}

-- Class Definition
local PortalWindow = {}
PortalWindow.__index = PortalWindow

export type PortalWindow = typeof(setmetatable({} :: {
	_maid: typeof(Maid.new()),
	_surfaceGui: SurfaceGui,
	_camera: Camera,
	_worldFrame: ViewportFrame,
	_skyboxFrame: ViewportFrame,
	_skyboxModel: Model?,
	_skyboxBaseCFrames: { [BasePart]: CFrame }?,
	_config: WindowConfig,
	_liveMode: boolean,
}, PortalWindow))

-- Constructor
function PortalWindow.new(surfaceGui: SurfaceGui, config: WindowConfig?): PortalWindow
	local self = setmetatable({}, PortalWindow)

	self._maid = Maid.new()
	self._surfaceGui = surfaceGui
	self._config = config or {}
	self._liveMode = self._config.lightingMode == "live"

	local camera = Instance.new("Camera")
	camera.Parent = surfaceGui
	self._camera = camera

	self._worldFrame = self:_buildFrame("WorldFrame", 2, "world")
	self._skyboxFrame = self:_buildFrame("SkyboxFrame", 1, "skybox")

	self:_refreshLighting()

	self._maid:GiveTask(surfaceGui)

	if self._liveMode then
		self._maid:GiveTask(game:GetService("RunService").Heartbeat:Connect(function()
			self:_refreshLighting()
		end))
	end

	return self
end

-- Static Constructor
function PortalWindow.fromPart(part: BasePart, surface: Enum.NormalId, parent: Instance, config: WindowConfig?): PortalWindow
	local surfaceGui = Instance.new("SurfaceGui")
	surfaceGui.Face = surface
	surfaceGui.CanvasSize = config and config.canvasSize or DEFAULT_CANVAS_SIZE
	surfaceGui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	surfaceGui.Adornee = part
	surfaceGui.LightInfluence = 0
	surfaceGui.ClipsDescendants = true
	surfaceGui.ResetOnSpawn = false
	surfaceGui.Parent = parent

	return PortalWindow.new(surfaceGui, config)
end

-- Getters
function PortalWindow:getAdornee(): BasePart | Model | nil
	return self._surfaceGui.Adornee
end

function PortalWindow:getSurfaceCFrame(): CFrame
	return self:_computeSurface().cframe
end

function PortalWindow:getSurfaceSize(): Vector3
	return self:_computeSurface().size
end

function PortalWindow:getCamera(): Camera
	return self._camera
end

function PortalWindow:getWorldFrame(): ViewportFrame
	return self._worldFrame
end

function PortalWindow:getSkyboxFrame(): ViewportFrame
	return self._skyboxFrame
end

-- Skybox
function PortalWindow:setSkybox(sky: Sky | nil)
	self._skyboxFrame:ClearAllChildren()
	self._skyboxModel = nil
	self._skyboxBaseCFrames = nil

	if sky then
		local model = createSkyboxModel(sky)
		model.Parent = self._skyboxFrame
		self._skyboxModel = model

		local cframes: { [BasePart]: CFrame } = {}
		for _, child in model:GetChildren() do
			if child:IsA("BasePart") then
				cframes[child] = child.CFrame
			end
		end
		self._skyboxBaseCFrames = cframes
	end
end

-- Clone Into
function PortalWindow:cloneInto(
	children: { Instance },
	cloneFunc: ((real: Instance, clone: Instance) -> ())?,
	parent: Instance?,
	lookup: { [Instance]: Instance }?,
	exclude: { [Instance]: boolean }?
): { [Instance]: Instance }

	local map = lookup or {}
	local dest = parent or self._worldFrame

	for _, real in children do
		if real:IsA("LuaSourceContainer") or real:IsA("ViewportFrame") or
		   real:IsA("Camera") or real:IsA("Terrain") or
		   real:IsA("Sound") or real:IsA("ParticleEmitter") or
		   real:IsA("Beam") or real:IsA("Trail") then
			continue
		end

		if exclude and exclude[real] then continue end

		local wasArchivable = real.Archivable
		real.Archivable = true
		local clone = real:Clone()
		real.Archivable = wasArchivable

		if not clone then continue end

		clone:ClearAllChildren()

		for _, tag in CollectionService:GetTags(clone) do
			CollectionService:RemoveTag(clone, tag)
		end

		if cloneFunc then
			cloneFunc(real, clone)
		end

		clone.Parent = dest

		self:cloneInto(real:GetChildren(), cloneFunc, clone, map, exclude)
		map[real] = clone
	end

	return map
end

-- Render
function PortalWindow:render(viewerCFrame: CFrame, surfaceCFrame: CFrame?, surfaceSize: Vector3?)
	local camera = Workspace.CurrentCamera
	if not camera then return end

	local surfCF = surfaceCFrame
	local surfSize = surfaceSize

	if not surfCF or not surfSize then
		local info = self:_computeSurface()
		surfCF = info.cframe
		surfSize = info.size
	end

	local tc = surfCF * Vector3.new(0, surfSize.Y / 2, 0)
	local bc = surfCF * Vector3.new(0, -surfSize.Y / 2, 0)
	local cross = viewerCFrame.LookVector:Cross(surfCF.UpVector)
	local right = cross.Magnitude > 0 and cross.Unit or viewerCFrame.RightVector

	local levelCamCF = CFrame.fromMatrix(
		viewerCFrame.Position,
		right,
		surfCF.UpVector,
		right:Cross(surfCF.UpVector)
	)

	local levelCamCFInv = levelCamCF:Inverse()
	local csbc = levelCamCFInv * bc
	local cstc = levelCamCFInv * tc

	local v1 = (csbc * YZ_MASK).Unit
	local v2 = (cstc * YZ_MASK).Unit

	local alpha = math.sign(v1.Y) * math.acos(v1:Dot(UNIT_NZ))
	local beta = math.sign(v2.Y) * math.acos(v2:Dot(UNIT_NZ))

	local fh = 2 * math.tan(math.rad(camera.FieldOfView) / 2)
	local hPrime = math.tan(beta) - math.tan(alpha)
	local refHeight = hPrime / fh

	local c2p = surfCF:VectorToObjectSpace(surfCF.Position - viewerCFrame.Position)
	local c2pXZ = c2p * XZ_MASK
	local c2pYZ = c2p * YZ_MASK

	local dpX = c2pXZ.Unit:Dot(UNIT_NZ)
	local camXZ = surfCF:VectorToObjectSpace(viewerCFrame.LookVector) * XZ_MASK
	local scale = camXZ.Unit:Dot(c2pXZ.Unit) / UNIT_NZ:Dot(c2pXZ.Unit)

	local tanArcCos = math.sqrt(1 - dpX * dpX) / dpX

	local w = 1
	local h = surfSize.X / surfSize.Y
	local dx = math.sign(c2p.X * c2p.Z) * tanArcCos
	local dy = (c2pYZ.Y / c2pYZ.Z) * h
	local d = math.abs(scale * refHeight * h)

	if dx ~= dx or dy ~= dy or d ~= d or
	   dx == math.huge or dy == math.huge or d == math.huge then
		return
	end

	local skewed = (surfCF - surfCF.Position) * Y_SPIN * CFrame.new(0, 0, 0, w, 0, 0, 0, h, 0, dx, dy, d)

	local px, py, pz, r00, r01, r02, r10, r11, r12, r20, r21, r22 = skewed:GetComponents()

	local max = math.max(
		math.abs(px), math.abs(py), math.abs(pz),
		math.abs(r00), math.abs(r01), math.abs(r02),
		math.abs(r10), math.abs(r11), math.abs(r12),
		math.abs(r20), math.abs(r21), math.abs(r22)
	)

	if max <= 0 or max ~= max or max == math.huge then return end

	local normalized = CFrame.new(
		px, py, pz,
		r00 / max, r01 / max, r02 / max,
		r10 / max, r11 / max, r12 / max,
		r20 / max, r21 / max, r22 / max
	)

	local finalCam = normalized + viewerCFrame.Position

	self._camera.FieldOfView = camera.FieldOfView
	self._camera.CFrame = finalCam
	self._camera.Focus = finalCam * CFrame.new(0, 0, viewerCFrame:PointToObjectSpace(surfCF.Position).Z)

	if self._skyboxBaseCFrames then
		for part, baseCF in self._skyboxBaseCFrames do
			part.CFrame = baseCF + finalCam.Position
		end
	end
end

function PortalWindow:_refreshLighting()
	local snap = resolveLighting(self._config)
	applyLightingToFrame(self._worldFrame, snap)
	applyLightingToFrame(self._skyboxFrame, snap)
end

function PortalWindow:destroy()
	self._maid:DoCleaning()
end

-- Private Methods
function PortalWindow:_buildFrame(name: string, zIndex: number, layer: "world" | "skybox"): ViewportFrame
	local frame = Instance.new("ViewportFrame")
	frame.Name = name
	frame.Size = UDim2.new(1, 0, 1, 0)
	frame.Position = UDim2.new(0, 0, 0, 0)
	frame.AnchorPoint = Vector2.new(0, 0)
	frame.ZIndex = zIndex
	frame.CurrentCamera = self._camera
	frame.BackgroundTransparency = 1

	if layer == "skybox" and self._config.backdropColor then
		frame.BackgroundTransparency = 0
		frame.BackgroundColor3 = self._config.backdropColor
	end

	frame.Parent = self._surfaceGui
	if self._config.customizeFrame then
		self._config.customizeFrame(frame, layer)
	end

	return frame
end

function PortalWindow:_computeSurface(): SurfaceInfo
	local adornee = self._surfaceGui.Adornee
	assert(adornee, "PortalWindow.computeSurface: SurfaceGui has no Adornee")

	local part = adornee :: BasePart
	local partCF = part.CFrame
	local partSize = part.Size
	local face = self._config.surface or self._surfaceGui.Face

	local back = Vector3.FromNormalId(face) * -1
	local axis = math.abs(back.Y) == 1 and Vector3.new(back.Y, 0, 0) or UNIT_Y
	local right = CFrame.fromAxisAngle(axis, PI2) * back
	local top = back:Cross(right).Unit

	local surfaceOffset = back * partSize * -0.5
	local cframe = partCF * CFrame.fromMatrix(surfaceOffset, right, top, back)

	local size = Vector3.new(
		(partSize * right).Magnitude,
		(partSize * top).Magnitude,
		(partSize * back).Magnitude
	)

	return { cframe = cframe, size = size }
end

return PortalWindow
