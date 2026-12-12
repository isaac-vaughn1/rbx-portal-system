local Y_SPIN = CFrame.fromEulerAngles(0, math.pi, 0)

-- Intersect a ray (origin + direction) with an infinite plane (point + normal).
-- Returns the hit point and the parametric `t` along the ray (0 = origin, 1 = origin + direction).
local function rayPlane(
	origin: Vector3,
	direction: Vector3,
	planePoint: Vector3,
	planeNormal: Vector3
): (Vector3, number)
	local r = origin - planePoint
	local t = -r:Dot(planeNormal) / direction:Dot(planeNormal)
	
	local intersection = origin + (direction * t)

	return intersection, t
end

-- Direction-agnostic variant of `segmentCrossesRect`. Use for the teleport
-- check (HRP segment): players should be able to walk into a portal from
-- EITHER face — getting stuck because the part happens to be oriented Back-
-- toward-the-spawn is a common authoring footgun.
local function segmentCrossesRectBidirectional(
	from: Vector3,
	to: Vector3,
	planeCFrame: CFrame,
	planeSize: Vector3
): boolean
	local direction = to - from
	local denominator = direction:Dot(planeCFrame.LookVector)

	if denominator == 0 then return false end
 
	local hit, t = rayPlane(from, direction, planeCFrame.Position, planeCFrame.LookVector)
	if t < 0 or t > 1 then return false end

	local localPos = planeCFrame:PointToObjectSpace(hit)
	return math.abs(localPos.X) <= planeSize.X / 2 
	   and math.abs(localPos.Y) <= planeSize.Y / 2
end

-- Whether the segment from `from`→`to` crosses the front of a rectangular
-- portal surface, moving INTO the front face. Use for the camera-through-portal
-- check (focus→camera segment): we only want the OffsetCam mirror to kick in
-- when the camera is BEHIND the portal looking at the focus on the other side.

-- Requires the segment to be moving INTO the portal's front face (dot < 0 with
-- LookVector), hit within the rect bounds, and hit between the endpoints
-- (0 ≤ t ≤ 1).
local function segmentCrossesRect(
	from: Vector3,
	to: Vector3,
	planeCFrame: CFrame,
	planeSize: Vector3
): boolean
	local direction = to - from

	if direction:Dot(planeCFrame.LookVector) >= 0 then return false end
	return segmentCrossesRectBidirectional(from, to, planeCFrame, planeSize)
end

-- Mirror a CFrame from one portal plane to its partner, suitable for
-- positioning a render camera that "looks through" portal A onto the world
-- around portal B. Applies a yaw flip (Y_SPIN) so that a viewer facing INTO
-- portal A appears to be facing OUT of portal B's back — i.e., the camera on
-- the partner side looks back through the partner's front, which is what
-- makes the "magic window into the other room" effect work.

-- Matches the original Lua: `planeB * Y_SPIN * planeA:ToObjectSpace(cf)`.
local function mirrorCFrameForCamera(cf: CFrame, planeA: CFrame, planeB: CFrame): CFrame
	local localPos = planeA:ToObjectSpace(cf)
	return planeB * Y_SPIN * localPos
end

-- Mirror a CFrame for teleporting a body through a portal. Must be the exact
-- same transform as the camera mirror: the Y_SPIN has to be applied in portal
-- space (before the local offset) so BOTH local X and local Z are negated.
-- A body that just crossed A's plane (local Z > 0, i.e. inside the part) then
-- emerges in front of B (local Z < 0), facing outward, and stays consistent
-- with the camera.
local function mirrorCFrameForTeleport(cf: CFrame, planeA: CFrame, planeB: CFrame): CFrame
	return mirrorCFrameForCamera(cf, planeA, planeB)
end

return {
	Y_SPIN = Y_SPIN,

	rayPlane = rayPlane,
	segmentCrossesRect = segmentCrossesRect,
	segmentCrossesRectBidirectional = segmentCrossesRectBidirectional,
	mirrorCFrameForCamera = mirrorCFrameForCamera,
	mirrorCFrameForTeleport = mirrorCFrameForTeleport,
}
