local Types = require(script.Parent.Parent.Types)

type SkyboxConfig = Types.SkyboxConfig
type SkyBoxFaces = Types.SkyBoxFaces

-- Roblox hard-caps BasePart.Size at 2048 per axis. Anything larger is silently
-- clamped, leaving cube faces too small to span the camera's view — you'd see
-- the texture only in a narrow cone. The SkyboxFrame is behind the WorldFrame
-- (ZIndex 1 vs 2), so the cube only needs to enclose the camera, not the world.
local DEFAULT_SIZE = 2000

-- One entry per cube face. `position` is the face-center offset from cube center,
-- `face` is the NormalId pointing inward (toward cube center) where the Decal lives,
-- and `extraRotation` rotates the part about its inward face-normal axis so the
-- decal's texture orientation matches Roblox's Sky convention.

-- Decal "texture up" defaults differ per face (Top/Bottom decals end up rotated 90°
-- vs Front/Back/Left/Right). The rotations below were derived empirically so a Sky
-- cloned into the cube reads the same as Lighting's real sky.
local FACE_LAYOUT = {
	-- Standard Roblox Sky face → world direction mapping. The skybox cube follows
	-- the synthetic camera each frame, so the textures appear at infinity in the
	-- directions matching real-world Lighting.Sky. Whether the portal "looks
	-- natural" depends on how the portals are oriented in the scene (opposing
	-- walls = standard teleporter view; same-direction = behind-view).
	{
		textureKey = "front" :: "front",
		offset = Vector3.new(0, 0, -0.5),
		faceNormal = Vector3.new(0, 0, -1),
		partSize = function(s: number): Vector3
			return Vector3.new(s, s, 1)
		end,
	},
	{
		textureKey = "back" :: "back",
		offset = Vector3.new(0, 0, 0.5),
		faceNormal = Vector3.new(0, 0, 1),
		partSize = function(s: number): Vector3
			return Vector3.new(s, s, 1)
		end,
	},
	{
		textureKey = "right" :: "right",
		offset = Vector3.new(-0.5, 0, 0),
		faceNormal = Vector3.new(-1, 0, 0),
		partSize = function(s: number): Vector3
			return Vector3.new(1, s, s)
		end,
	},
	{
		textureKey = "left" :: "left",
		offset = Vector3.new(0.5, 0, 0),
		faceNormal = Vector3.new(1, 0, 0),
		partSize = function(s: number): Vector3
			return Vector3.new(1, s, s)
		end,
	},
	{
		textureKey = "top" :: "top",
		offset = Vector3.new(0, 0.5, 0),
		faceNormal = Vector3.new(0, 1, 0),
		partSize = function(s: number): Vector3
			return Vector3.new(s, 1, s)
		end,
		extraRotation = CFrame.Angles(0, math.pi / 2, 0),
	},
	{
		textureKey = "bottom" :: "bottom",
		offset = Vector3.new(0, -0.5, 0),
		faceNormal = Vector3.new(0, -1, 0),
		partSize = function(s: number): Vector3
			return Vector3.new(s, 1, s)
		end,
		extraRotation = CFrame.Angles(0, -math.pi / 2, 0),
	},
}


local function inwardFaceFor(faceNormal: Vector3): Enum.NormalId
	if faceNormal.X > 0.5 then return Enum.NormalId.Left end
	if faceNormal.X < -0.5 then return Enum.NormalId.Right end
	if faceNormal.Y > 0.5 then return Enum.NormalId.Bottom end
	if faceNormal.Y < -0.5 then return Enum.NormalId.Top end
	if faceNormal.Z > 0.5 then return Enum.NormalId.Front end
	return Enum.NormalId.Back
end

local function facesFromSky(sky: Sky): SkyBoxFaces
	return {
		front = sky.SkyboxFt,
		back = sky.SkyboxBk,
		left = sky.SkyboxLf,
		right = sky.SkyboxRt,
		top = sky.SkyboxUp,
		bottom = sky.SkyboxDn,
	}
end


local function isSkyboxConfig(source: Sky | SkyboxConfig): boolean
    -- A Roblox Instance throws when you index a property it doesn't declare, so
	-- `"faces" in source` blows up for a `Sky`. Tell them apart via typeIs.
    return typeof(source) == "table" and source.faces ~= nil
end

-- Builds a Model of 6 thin Parts arranged as the inside of a cube, each carrying
-- a Decal on the face that points toward cube center. From the camera's POV at
-- the cube center, the textures surround the viewer like a real skybox.

-- The returned model has no PrimaryPart; consumers should call `model:PivotTo()`
-- each frame to keep it centered on the rendering camera so the skybox always
-- appears at infinity.

-- Pass a `Sky` instance, or a `SkyboxConfig` for explicit texture IDs.
local function createSkyboxModel(source: Sky | SkyboxConfig): Model
	local config = isSkyboxConfig(source)
	local faces = if config then (source :: SkyboxConfig).faces else facesFromSky(source :: Sky)
	local size = if config then (source :: SkyboxConfig).size or DEFAULT_SIZE else DEFAULT_SIZE

	local model = Instance.new("Model")
	model.Name = "SkyboxModel"

	for _, entry in ipairs(FACE_LAYOUT) do
		local part = Instance.new("Part")
		part.Name = `Sky_{entry.textureKey}`
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		part.Material = Enum.Material.SmoothPlastic
		part.Transparency = -1  -- hide part body; only Decal renders
		part.Size = entry.partSize(size)

		local basePos = entry.offset * size
		part.CFrame = CFrame.new(basePos) * (entry.extraRotation or CFrame.new())

		local decal = Instance.new("Decal")
		decal.Texture = faces[entry.textureKey]
		decal.Face = inwardFaceFor(entry.faceNormal)
		decal.Parent = part

		part.Parent = model
	end

	return model
end

return {
	inwardFaceFor = inwardFaceFor,
	facesFromSky = facesFromSky,
	isSkyboxConfig = isSkyboxConfig,
	createSkyboxModel = createSkyboxModel,
}
