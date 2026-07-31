local Lighting = game:GetService("Lighting")
local Types = require(script.Parent.Parent.Types)

type LightingSnapshot = Types.LightingSnapshot
type WindowConfig = Types.WindowConfig

-- Defaults used by `manual` mode when the consumer doesn't override. Picked to
-- produce a reasonably-lit, non-flat viewport even before the consumer thinks
-- about lighting: white sun, mid-grey ambient, sun mostly overhead.
local DEFAULT_AMBIENT = Color3.new(0.5, 0.5, 0.5)
local DEFAULT_LIGHT_COLOR = Color3.new(1, 1, 1)
local DEFAULT_SUN_DIRECTION = Vector3.new(0, -1, 0)

-- Read the current Lighting service values that map cleanly onto a
-- ViewportFrame's three lighting inputs:
-- - `Ambient`     ← `Lighting.OutdoorAmbient` (the ambient applied to surfaces
-- exposed to sky — the closest analog to "ambient light in the viewport").
-- - `LightColor`  ← `Lighting.ColorShift_Top` (Roblox's per-place sun tint).
-- Falls back to white if ColorShift_Top is zero (the engine default), which
-- in real rendering means "use the natural sun" — we approximate that as
-- plain white inside the viewport.
	-- - `LightDirection` ← `Lighting:GetSunDirection()`.
local function snapshotLighting(): LightingSnapshot
	local tint = Lighting.ColorShift_Top
	local lightColor = tint
	
	if tint.R == 0 and tint.G == 0 and tint.B == 0 then
		lightColor = DEFAULT_LIGHT_COLOR
	end
	
	return {
		ambient = Lighting.OutdoorAmbient,
		lightColor = lightColor,
		sunDirection = Lighting:GetSunDirection(),
	}
end	
	
-- Resolve the lighting values a PortalWindow should use, given its config and
-- the current `live` mode flag. Manual overrides win when explicitly set.
local function resolveLighting(config: WindowConfig?): LightingSnapshot
	local mode = (config and config.lightingMode) or 'snapshot'  -- this line uses some weird luau behavior (read the docs!!)
	if mode == 'manual' then
		return {
			ambient = (config and config.ambient) or DEFAULT_AMBIENT,
			lightColor = (config and config.lightColor) or DEFAULT_LIGHT_COLOR,
			sunDirection = (config and config.sunDirection) or DEFAULT_SUN_DIRECTION,
		}
	end
	
	local snap = snapshotLighting()
	return {
		ambient = (config and config.ambient) or snap.ambient,
		lightColor = (config and config.lightColor) or snap.lightColor,
		sunDirection = (config and config.sunDirection) or snap.sunDirection,
	}
end

-- Apply a lighting snapshot to a ViewportFrame. LightDirection takes the
-- inverse of sunDirection because ViewportFrame.LightDirection points TOWARD
-- the sun, while Lighting:GetSunDirection() points AWAY from it.
local function applyLightingToFrame(frame: ViewportFrame, snapshot: LightingSnapshot): () 
	frame.Ambient = snapshot.ambient
	frame.LightColor = snapshot.lightColor
	frame.LightDirection = -snapshot.sunDirection
end

return {
	snapshotLighting = snapshotLighting,
	resolveLighting = resolveLighting,
	applyLightingToFrame = applyLightingToFrame,
}
