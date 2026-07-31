local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local ImmersivePortals = require(ReplicatedStorage.Shared.PortalSystem)
local PortalGroup = ImmersivePortals.PortalGroup

local group = PortalGroup.new({
	autoDiscoverTag = "ImmersivePortal",
	pairAttribute = "PortalPair",
	--faceAttribute = "PortalFace", -- optional per-part NormalId override
	defaultPortalConfig = {
		teleportCooldown = 0.2,
	},
})

group:enableAutoDiscovery()
group:setWorld(Workspace:WaitForChild("World"))
group:trackAllPlayers()
group:bind()
