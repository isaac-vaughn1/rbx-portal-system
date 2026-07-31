return {
	-- Portal
	Portal = require(script.Portal.Portal),
	PortalGroup = require(script.Portal.PortalGroup),
	PortalWindow = require(script.Window.PortalWindow),

	-- Lighting
	applyLightingToFrame = require(script.Util.Lighting).applyLightingToFrame,
	resolveLighting = require(script.Util.Lighting).resolveLighting,
	snapshotLighting = require(script.Util.Lighting).snapshotLighting,

	-- Mirror
	mirrorCFrameForCamera = require(script.Util.Mirror).mirrorCFrameForCamera,
	mirrorCFrameForTeleport = require(script.Util.Mirror).mirrorCFrameForTeleport,
	rayPlane = require(script.Util.Mirror).rayPlane,
	segmentCrossesRect = require(script.Util.Mirror).segmentCrossesRect,
	segmentCrossesRectBidirectional = require(script.Util.Mirror).segmentCrossesRectBidirectional,

	-- Skybox
	createSkyboxModel = require(script.Util.Skybox).createSkyboxModel,
}
