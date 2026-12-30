--!nonstrict
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer
local Camera = Workspace.CurrentCamera

local KnifeViewmodel = (function()

	local KnifeViewmodel = {}

	local V3 = Vector3.new
	local V2 = Vector2.new
	local CF = CFrame.new
	local ZERO = Vector3.zero
	local IDENTITY = CFrame.identity
	local rad = math.rad
	local sin = math.sin
	local cos = math.cos
	local clamp = math.clamp

	local DEFAULT_KNIFE = "Butterfly"
	local DEFAULT_SKIN = Color3.fromRGB(0, 225, 255)

	local ACTION_BLEND = 0.12
	local EQUIP_TIME = 0.45
	local SLASH_CHAIN = 0.6

	local SWAY_POSITION = 0.0032
	local SWAY_ROTATION = 0.22
	local SWAY_LIMIT = 45
	local SWAY_FREQUENCY = 2.6

	local WALK_SPEED = 16

	local RIGHT_ELBOW = V3(1.05, -1.45, 0.35)
	local LEFT_ELBOW = V3(-1.05, -1.5, 0.35)

	local STYLE = {
		Glove = { Color = Color3.fromRGB(43, 46, 51), Material = Enum.Material.Fabric },
		GloveDark = { Color = Color3.fromRGB(27, 29, 33), Material = Enum.Material.Fabric },
		Pad = { Color = Color3.fromRGB(70, 75, 82), Material = Enum.Material.SmoothPlastic },
		PadDark = { Color = Color3.fromRGB(20, 21, 24), Material = Enum.Material.SmoothPlastic },
		Strap = { Color = Color3.fromRGB(16, 17, 19), Material = Enum.Material.Fabric },
		Sleeve = { Color = Color3.fromRGB(74, 80, 66), Material = Enum.Material.Fabric },
		SleeveFold = { Color = Color3.fromRGB(58, 63, 52), Material = Enum.Material.Fabric },

		Steel = { Color = Color3.fromRGB(150, 156, 165), Material = Enum.Material.Metal, Reflectance = 0.12 },
		SteelBright = { Color = Color3.fromRGB(214, 220, 228), Material = Enum.Material.Metal, Reflectance = 0.22 },
		SteelDark = { Color = Color3.fromRGB(62, 66, 73), Material = Enum.Material.Metal, Reflectance = 0.06 },
		BlackSteel = { Color = Color3.fromRGB(34, 36, 41), Material = Enum.Material.Metal, Reflectance = 0.04 },
		Frame = { Color = Color3.fromRGB(96, 102, 112), Material = Enum.Material.Metal, Reflectance = 0.1 },
		Screw = { Color = Color3.fromRGB(188, 192, 198), Material = Enum.Material.Metal, Reflectance = 0.2 },
		Grip = { Color = Color3.fromRGB(38, 41, 40), Material = Enum.Material.SmoothPlastic },
		GripRib = { Color = Color3.fromRGB(56, 61, 57), Material = Enum.Material.SmoothPlastic },
		Neon = { Color = DEFAULT_SKIN, Material = Enum.Material.Neon, Neon = true },
	}

	local Ease = {}

	function Ease.Linear(t)
		return t
	end

	function Ease.In(t)
		return t * t * t
	end

	function Ease.Out(t)
		local i = 1 - t
		return 1 - i * i * i
	end

	function Ease.InOut(t)
		if t < 0.5 then
			return 4 * t * t * t
		end
		local i = -2 * t + 2
		return 1 - i * i * i / 2
	end

	function Ease.Rise(t)
		return 1 - (1 - t) * (1 - t)
	end

	function Ease.Fall(t)
		return t * t
	end

	function Ease.Step(t)
		return if t >= 1 then 1 else 0
	end

	local function lerpValue(a, b, t)
		return a + (b - a) * t
	end

	local function springStep(position, velocity, target, frequency, dt)
		local f = frequency * 2 * math.pi
		local offset = position - target
		local decay = math.exp(-f * dt)
		local newPosition = (offset * (1 + f * dt) + velocity * dt) * decay + target
		local newVelocity = (velocity * (1 - f * dt) - offset * (f * f * dt)) * decay
		return newPosition, newVelocity
	end

	local function newJoint()
		return { cf = IDENTITY }
	end

	local function newRig(name)
		local model = Instance.new("Model")
		model.Name = name
		return {
			model = model,
			parts = {},
			joints = {},
			offsets = {},
			neon = {},
			trail = nil,
			mirrored = false,
		}
	end

	local function mirrorCFrame(cf)
		local x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 = cf:GetComponents()
		return CFrame.new(-x, y, z, r00, -r01, -r02, -r10, r11, r12, -r20, r21, r22)
	end

	local function register(rig, joint, part, size, offset, style)
		part.Name = if style.Neon then "Neon" else "Detail"
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		part.Size = size
		part.Color = style.Color
		part.Material = style.Material
		part.Reflectance = style.Reflectance or 0
		part.Transparency = style.Transparency or 0
		part.Parent = rig.model

		local index = #rig.parts + 1
		rig.parts[index] = part
		rig.joints[index] = joint
		rig.offsets[index] = if rig.mirrored then mirrorCFrame(offset) else offset
		if style.Neon then
			table.insert(rig.neon, part)
		end
		return part
	end

	local function addBlock(rig, joint, size, offset, style)
		return register(rig, joint, Instance.new("Part"), size, offset, style)
	end

	local function addBall(rig, joint, diameter, position, style)
		local part = Instance.new("Part")
		part.Shape = Enum.PartType.Ball
		return register(rig, joint, part, V3(diameter, diameter, diameter), CF(position), style)
	end

	local function addCylinder(rig, joint, length, diameter, offset, style)
		local part = Instance.new("Part")
		part.Shape = Enum.PartType.Cylinder
		return register(rig, joint, part, V3(length, diameter, diameter), offset, style)
	end

	local ALONG_Z = CFrame.Angles(0, rad(90), 0)
	local function addTube(rig, joint, length, diameter, center, style)
		return addCylinder(rig, joint, length, diameter, CF(center) * ALONG_Z, style)
	end

	local function profile(point)
		return V3(0, point.Y, -point.X)
	end

	local function addTriangle(rig, joint, p1, p2, p3, thickness, style)
		local a, b, c = profile(p1), profile(p2), profile(p3)
		local ab, ac, bc = b - a, c - a, c - b
		if ab:Cross(ac).Magnitude < 1e-5 then
			return
		end

		local abd, acd, bcd = ab:Dot(ab), ac:Dot(ac), bc:Dot(bc)
		if abd > acd and abd > bcd then
			c, a = a, c
		elseif acd > bcd and acd > abd then
			a, b = b, a
		end
		ab, ac, bc = b - a, c - a, c - b

		local right = ac:Cross(ab).Unit
		local up = bc:Cross(right).Unit
		local back = bc.Unit
		local height = math.abs(ab:Dot(up))
		local depth1 = math.abs(ab:Dot(back))
		local depth2 = math.abs(ac:Dot(back))

		if depth1 > 0.001 then
			register(rig, joint, Instance.new("WedgePart"), V3(thickness, height, depth1),
				CFrame.fromMatrix((a + b) / 2, right, up, back), style)
		end
		if depth2 > 0.001 then
			register(rig, joint, Instance.new("WedgePart"), V3(thickness, height, depth2),
				CFrame.fromMatrix((a + c) / 2, -right, up, -back), style)
		end
	end

	local function addStrip(rig, joint, sideA, sideB, thickness, style)
		for i = 1, #sideA - 1 do
			addTriangle(rig, joint, sideA[i], sideA[i + 1], sideB[i], thickness, style)
			addTriangle(rig, joint, sideA[i + 1], sideB[i + 1], sideB[i], thickness, style)
		end
	end

	local function addLine(rig, joint, points, width, thickness, style)
		for i = 1, #points - 1 do
			local a, b = profile(points[i]), profile(points[i + 1])
			local delta = b - a
			local up = delta.Unit
			local right = Vector3.xAxis
			addBlock(rig, joint, V3(thickness, delta.Magnitude + width * 0.35, width),
				CFrame.fromMatrix((a + b) / 2, right, up, right:Cross(up)), style)
		end
	end

	local function addTeeth(rig, joint, a, b, count, height, direction, lean, thickness, style)
		local step = (b - a) / count
		for i = 0, count - 1 do
			local base1 = a + step * i
			local base2 = a + step * (i + 0.92)
			local tip = a + step * (i + lean) + direction * height
			addTriangle(rig, joint, base1, tip, base2, thickness, style)
		end
	end

	local function addRing(rig, joint, center, radius, band, thickness, segments, style)
		local length = 2 * (radius + band / 2) * math.tan(math.pi / segments) * 1.02
		for i = 1, segments do
			local angle = (i / segments) * math.pi * 2
			addBlock(rig, joint, V3(thickness, band, length),
				center * CFrame.Angles(angle, 0, 0) * CF(0, radius, 0), style)
		end
	end

	local function lerpPoints(sideA, sideB, t)
		local result = {}
		for i = 1, #sideA do
			result[i] = sideA[i]:Lerp(sideB[i], t)
		end
		return result
	end

	local function addTrail(rig, joint, fromPoint, toPoint)
		local carrier = addBlock(rig, joint, V3(0.02, 0.02, 0.02), IDENTITY,
			{ Color = DEFAULT_SKIN, Material = Enum.Material.SmoothPlastic, Transparency = 1 })
		carrier.Name = "TrailCarrier"

		local a0 = Instance.new("Attachment")
		a0.Name = "TrailBase"
		a0.Position = profile(fromPoint)
		a0.Parent = carrier

		local a1 = Instance.new("Attachment")
		a1.Name = "TrailTip"
		a1.Position = profile(toPoint)
		a1.Parent = carrier

		local trail = Instance.new("Trail")
		trail.Name = "SlashTrail"
		trail.Attachment0 = a0
		trail.Attachment1 = a1
		trail.Enabled = false
		trail.FaceCamera = false
		trail.Lifetime = 0.17
		trail.MinLength = 0.01
		trail.LightEmission = 1
		trail.LightInfluence = 0
		trail.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.2),
			NumberSequenceKeypoint.new(0.45, 0.55),
			NumberSequenceKeypoint.new(1, 1),
		})
		trail.WidthScale = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(1, 0.55),
		})
		trail.Parent = carrier
		rig.trail = trail
	end

	local PHALANX = { 0.25, 0.15, 0.1 }
	local FINGER_CLOSED = { rad(88), rad(88), rad(34) }
	local FINGER_OPEN = { rad(10), rad(14), rad(10) }

	local FINGERS = {
		{ y = 0.15, scale = 0.97, width = 0.092, splay = rad(7) },
		{ y = 0.05, scale = 1.00, width = 0.096, splay = rad(2) },
		{ y = -0.05, scale = 0.97, width = 0.092, splay = rad(-3) },
		{ y = -0.145, scale = 0.86, width = 0.082, splay = rad(-9) },
	}

	local THUMB_BASE = CF(0.06, 0.12, 0.17)
	local THUMB_LENGTH = { 0.2, 0.15 }
	local THUMB_CLOSED = {
		CFrame.fromOrientation(rad(20), rad(64), 0),
		CFrame.fromOrientation(rad(-14), rad(-58), 0),
	}
	local THUMB_OPEN = {
		CFrame.fromOrientation(rad(48), rad(-4), 0),
		CFrame.fromOrientation(rad(12), rad(-8), 0),
	}

	local WRIST = V3(0.12, 0, 0.27)

	local function buildHand(rig, mirrored)
		rig.mirrored = mirrored

		local hand = {
			mirrored = mirrored,
			palm = newJoint(),
			arm = newJoint(),
			thumb = { newJoint(), newJoint() },
			fingers = {},
		}
		local palm = hand.palm

		addBlock(rig, palm, V3(0.1, 0.37, 0.33), CF(0.13, 0, 0.03), STYLE.Glove)
		addCylinder(rig, palm, 0.33, 0.1, CF(0.13, 0.185, 0.03) * ALONG_Z, STYLE.Glove)
		addCylinder(rig, palm, 0.33, 0.1, CF(0.13, -0.185, 0.03) * ALONG_Z, STYLE.Glove)
		addBlock(rig, palm, V3(0.02, 0.3, 0.24), CF(0.077, -0.01, 0.03), STYLE.GloveDark)
		addBall(rig, palm, 0.17, V3(0.09, 0.11, 0.15), STYLE.Glove)

		addBlock(rig, palm, V3(0.03, 0.27, 0.19), CF(0.19, 0, 0.05), STYLE.Pad)
		addBlock(rig, palm, V3(0.034, 0.2, 0.03), CF(0.193, 0, 0.0), STYLE.PadDark)
		addBlock(rig, palm, V3(0.034, 0.2, 0.03), CF(0.193, 0, 0.055), STYLE.PadDark)
		addBlock(rig, palm, V3(0.034, 0.2, 0.03), CF(0.193, 0, 0.11), STYLE.PadDark)

		addBlock(rig, palm, V3(0.05, 0.4, 0.055), CF(0.185, 0, -0.1) * CFrame.Angles(0, rad(24), 0), STYLE.PadDark)

		addBall(rig, palm, 0.24, WRIST, STYLE.GloveDark)

		for i, info in ipairs(FINGERS) do
			local joints = { newJoint(), newJoint(), newJoint() }
			hand.fingers[i] = joints
			local width = info.width

			addBall(rig, joints[1], width * 1.12, ZERO, STYLE.GloveDark)
			addBlock(rig, joints[1], V3(0.03, width * 0.78, 0.075), CF(width * 0.5, 0, -0.005), STYLE.Pad)

			for j = 1, 3 do
				local length = PHALANX[j] * info.scale
				local diameter = width * (1 - (j - 1) * 0.06)
				local style = if j == 3 then STYLE.GloveDark else STYLE.Glove
				addTube(rig, joints[j], length, diameter, V3(0, 0, -length / 2), style)
				if j > 1 then
					addBall(rig, joints[j], diameter * 1.04, ZERO, STYLE.GloveDark)
				end
				if j < 3 then
					addBlock(rig, joints[j], V3(0.022, diameter * 0.66, length * 0.5),
						CF(diameter * 0.47, 0, -length * 0.52), STYLE.Pad)
				end
			end
			addBall(rig, joints[3], width * 0.88, V3(0, 0, -PHALANX[3] * info.scale), STYLE.GloveDark)
		end

		addBall(rig, hand.thumb[1], 0.125, ZERO, STYLE.Glove)
		addTube(rig, hand.thumb[1], THUMB_LENGTH[1], 0.11, V3(0, 0, -THUMB_LENGTH[1] / 2), STYLE.Glove)
		addBall(rig, hand.thumb[2], 0.108, ZERO, STYLE.GloveDark)
		addTube(rig, hand.thumb[2], THUMB_LENGTH[2], 0.098, V3(0, 0, -THUMB_LENGTH[2] / 2), STYLE.Glove)
		addBall(rig, hand.thumb[2], 0.098, V3(0, 0, -THUMB_LENGTH[2]), STYLE.GloveDark)
		addBlock(rig, hand.thumb[2], V3(0.07, 0.022, 0.09), CF(0, 0.044, -0.07), STYLE.Pad)

		local arm = hand.arm
		addTube(rig, arm, 0.2, 0.25, V3(0, 0, -0.08), STYLE.Glove)
		addTube(rig, arm, 0.07, 0.272, V3(0, 0, -0.09), STYLE.Strap)
		addBlock(rig, arm, V3(0.11, 0.03, 0.08), CF(0, 0.132, -0.09), STYLE.Pad)
		addTube(rig, arm, 0.05, 0.29, V3(0, 0, -0.18), STYLE.GloveDark)
		addTube(rig, arm, 0.07, 0.35, V3(0, 0, -0.23), STYLE.SleeveFold)
		addTube(rig, arm, 0.36, 0.335, V3(0, 0, -0.42), STYLE.Sleeve)
		addTube(rig, arm, 0.045, 0.36, V3(0, 0, -0.42), STYLE.SleeveFold)
		addTube(rig, arm, 0.045, 0.375, V3(0, 0, -0.62), STYLE.SleeveFold)
		for i = 0, 3 do
			addTube(rig, arm, 0.38, 0.35, V3(0, 0, -0.76 - i * 0.37), STYLE.Sleeve)
		end

		rig.mirrored = false
		return hand
	end

	local function solveHand(hand, root, handCFrame, curls, thumbCurl, elbow)
		local palmWorld = root * handCFrame
		hand.palm.cf = palmWorld

		local function place(joint, localCFrame)
			if hand.mirrored then
				localCFrame = mirrorCFrame(localCFrame)
			end
			joint.cf = palmWorld * localCFrame
		end

		for i, info in ipairs(FINGERS) do
			local curl = curls[i]
			local joints = hand.fingers[i]
			local chain = CF(0.13, info.y, -0.15)
				* CFrame.Angles(info.splay * (1 - curl), 0, 0)
				* CFrame.Angles(0, lerpValue(FINGER_OPEN[1], FINGER_CLOSED[1], curl), 0)
			place(joints[1], chain)
			for j = 2, 3 do
				chain = chain
					* CF(0, 0, -PHALANX[j - 1] * info.scale)
					* CFrame.Angles(0, lerpValue(FINGER_OPEN[j], FINGER_CLOSED[j], curl), 0)
				place(joints[j], chain)
			end
		end

		local thumbChain = THUMB_BASE * THUMB_OPEN[1]:Lerp(THUMB_CLOSED[1], thumbCurl)
		place(hand.thumb[1], thumbChain)
		thumbChain = thumbChain * CF(0, 0, -THUMB_LENGTH[1]) * THUMB_OPEN[2]:Lerp(THUMB_CLOSED[2], thumbCurl)
		place(hand.thumb[2], thumbChain)

		local wristLocal = if hand.mirrored then V3(-WRIST.X, WRIST.Y, WRIST.Z) else WRIST
		local wristView = handCFrame * wristLocal
		hand.arm.cf = root * CFrame.lookAt(wristView, elbow)
	end

	local Builders = {}

	local BALISONG_PIVOT_Y = 0.36
	local BALISONG_PIVOT_Z = 0.046

	local function buildBalisongHandle(rig, joint, outward, hasLatch)
		local top, bottom = 0.035, -0.76
		local length = top - bottom
		local middle = (top + bottom) / 2

		for _, side in ipairs({ -1, 1 }) do
			local x = side * 0.037
			addBlock(rig, joint, V3(0.02, length, 0.02), CF(x, middle, 0.032), STYLE.Frame)
			addBlock(rig, joint, V3(0.02, length, 0.02), CF(x, middle, -0.032), STYLE.Frame)
			for i = 0, 6 do
				local y = top - 0.03 - i * (length - 0.06) / 6
				addBlock(rig, joint, V3(0.021, 0.034, 0.05), CF(x, y, 0), STYLE.Frame)
			end
			addBlock(rig, joint, V3(0.006, length * 0.72, 0.007),
				CF(side * 0.0485, middle, outward * 0.032), STYLE.Neon)
			addCylinder(rig, joint, 0.014, 0.05, CF(side * 0.051, 0, 0), STYLE.Screw)
			addCylinder(rig, joint, 0.018, 0.022, CF(side * 0.052, 0, 0), STYLE.BlackSteel)
			addCylinder(rig, joint, 0.012, 0.03, CF(side * 0.05, bottom + 0.035, 0), STYLE.Screw)
		end

		addBlock(rig, joint, V3(0.056, 0.035, 0.07), CF(0, bottom + 0.012, outward * 0.006), STYLE.SteelDark)

		if hasLatch then
			addBlock(rig, joint, V3(0.03, 0.085, 0.022), CF(0, bottom - 0.035, outward * 0.02), STYLE.Screw)
			addBlock(rig, joint, V3(0.036, 0.02, 0.05), CF(0, bottom - 0.074, outward * 0.006), STYLE.Screw)
		end
	end

	function Builders.Butterfly(rig)
		local safe, blade, bite = newJoint(), newJoint(), newJoint()

		buildBalisongHandle(rig, safe, 1, false)
		buildBalisongHandle(rig, bite, -1, true)

		local spine = { V2(-0.05, 0.05), V2(-0.062, 0.11), V2(-0.062, 0.42), V2(-0.036, 0.57), V2(0.006, 0.715) }
		local edge = { V2(0.05, 0.05), V2(0.066, 0.11), V2(0.066, 0.42), V2(0.054, 0.57), V2(0.008, 0.72) }
		local grind = lerpPoints(spine, edge, 0.6)
		addStrip(rig, blade, spine, grind, 0.032, STYLE.Steel)
		addStrip(rig, blade, grind, edge, 0.017, STYLE.SteelBright)
		addLine(rig, blade, { grind[2], grind[3], grind[4] }, 0.006, 0.035, STYLE.SteelDark)

		addBlock(rig, blade, V3(0.034, 0.1, 0.13), CF(0, 0.015, 0), STYLE.SteelDark)
		addCylinder(rig, blade, 0.05, 0.03, CF(0, -0.05, 0.02), STYLE.Screw)

		addLine(rig, blade, { V2(-0.022, 0.13), V2(-0.022, 0.48), V2(-0.006, 0.57) }, 0.007, 0.037, STYLE.Neon)
		for i = 0, 3 do
			local y = 0.15 + i * 0.085
			addLine(rig, blade, { V2(-0.048, y), V2(-0.022, y + 0.03), V2(-0.046, y + 0.06) }, 0.006, 0.037, STYLE.Neon)
			addLine(rig, blade, { V2(-0.022, y + 0.045), V2(0.004, y + 0.07) }, 0.006, 0.037, STYLE.Neon)
		end

		addTrail(rig, blade, V2(0.05, 0.12), V2(0.008, 0.715))

		return function(grip, pose)
			safe.cf = grip * CF(0, BALISONG_PIVOT_Y, BALISONG_PIVOT_Z)
			blade.cf = safe.cf * CFrame.Angles(rad(pose.blade), 0, 0) * CF(0, 0, -BALISONG_PIVOT_Z)
			bite.cf = blade.cf * CF(0, 0, -BALISONG_PIVOT_Z) * CFrame.Angles(rad(pose.bite), 0, 0)
		end
	end

	function Builders.Karambit(rig)
		local body = newJoint()

		addRing(rig, body, IDENTITY, 0.086, 0.034, 0.056, 18, STYLE.SteelDark)
		addRing(rig, body, IDENTITY, 0.1, 0.008, 0.06, 18, STYLE.Neon)

		local backLine = { V2(-0.075, -0.065), V2(-0.175, -0.17), V2(-0.22, -0.31), V2(-0.232, -0.45), V2(-0.225, -0.56) }
		local frontLine = { V2(0.0, -0.09), V2(-0.055, -0.19), V2(-0.088, -0.31), V2(-0.088, -0.43), V2(-0.065, -0.56) }
		addStrip(rig, body, backLine, frontLine, 0.05, STYLE.SteelDark)
		addStrip(rig, body, lerpPoints(backLine, frontLine, 0.12), lerpPoints(backLine, frontLine, 0.88), 0.1, STYLE.Grip)

		for i = 0, 5 do
			local t = i / 5
			local y = -0.2 - t * 0.29
			local x = -0.125 - 0.035 * sin(t * math.pi * 0.6)
			addBlock(rig, body, V3(0.108, 0.018, 0.085), CF(0, y, -x) * CFrame.Angles(rad(-14 + t * 14), 0, 0), STYLE.GripRib)
		end
		addCylinder(rig, body, 0.112, 0.034, CF(0, -0.145, 0.095), STYLE.Screw)
		addCylinder(rig, body, 0.112, 0.034, CF(0, -0.53, 0.148), STYLE.Screw)

		local spine = { V2(-0.225, -0.56), V2(-0.232, -0.68), V2(-0.196, -0.82), V2(-0.115, -0.95), V2(0.0, -1.045), V2(0.115, -1.095), V2(0.235, -1.1) }
		local edge = { V2(-0.065, -0.56), V2(-0.062, -0.66), V2(-0.028, -0.76), V2(0.03, -0.85), V2(0.1, -0.93), V2(0.165, -1.01), V2(0.238, -1.098) }
		local grind = lerpPoints(spine, edge, 0.58)
		addStrip(rig, body, spine, grind, 0.04, STYLE.BlackSteel)
		addStrip(rig, body, grind, edge, 0.02, STYLE.SteelBright)
		addLine(rig, body, grind, 0.007, 0.043, STYLE.Steel)

		addLine(rig, body, edge, 0.013, 0.023, STYLE.Neon)
		addLine(rig, body, { V2(-0.18, -0.62), V2(-0.18, -0.7), V2(-0.148, -0.81), V2(-0.085, -0.91) }, 0.009, 0.045, STYLE.Neon)

		addTeeth(rig, body, V2(-0.226, -0.57), V2(-0.232, -0.68), 4, 0.026, V2(-1, 0), 0.75, 0.036, STYLE.SteelDark)
		addTeeth(rig, body, V2(-0.232, -0.68), V2(-0.196, -0.82), 5, 0.026, V2(-0.97, -0.25), 0.75, 0.036, STYLE.SteelDark)

		addTrail(rig, body, V2(-0.03, -0.66), V2(0.238, -1.098))

		return function(grip)
			body.cf = grip
		end
	end

	function Builders.M9Bayonet(rig)
		local body = newJoint()

		addBlock(rig, body, V3(0.1, 0.5, 0.135), CF(0, 0, 0), STYLE.Grip)
		addBlock(rig, body, V3(0.12, 0.5, 0.085), CF(0, 0, 0), STYLE.Grip)
		for i = 0, 10 do
			addBlock(rig, body, V3(0.112, 0.02, 0.15), CF(0, -0.215 + i * 0.043, 0), STYLE.GripRib)
			addBlock(rig, body, V3(0.13, 0.02, 0.09), CF(0, -0.215 + i * 0.043, 0), STYLE.GripRib)
		end
		addBlock(rig, body, V3(0.134, 0.34, 0.012), CF(0, 0, 0), STYLE.Neon)

		addBlock(rig, body, V3(0.12, 0.075, 0.165), CF(0, -0.285, 0), STYLE.BlackSteel)
		addBlock(rig, body, V3(0.09, 0.03, 0.12), CF(0, -0.335, 0), STYLE.SteelDark)
		addCylinder(rig, body, 0.136, 0.05, CF(0, -0.285, 0.02), STYLE.Screw)
		addBlock(rig, body, V3(0.07, 0.05, 0.03), CF(0, -0.28, 0.09), STYLE.SteelDark)

		addBlock(rig, body, V3(0.12, 0.045, 0.24), CF(0, 0.275, 0), STYLE.BlackSteel)
		addBlock(rig, body, V3(0.09, 0.03, 0.2), CF(0, 0.308, 0), STYLE.SteelDark)
		addRing(rig, body, CF(0, 0.275, 0.18) * CFrame.Angles(0, 0, rad(90)), 0.062, 0.026, 0.045, 14, STYLE.BlackSteel)
		addBlock(rig, body, V3(0.1, 0.04, 0.09), CF(0, 0.29, -0.145) * CFrame.Angles(rad(-22), 0, 0), STYLE.BlackSteel)
		addCylinder(rig, body, 0.126, 0.03, CF(0, 0.275, -0.07), STYLE.Screw)

		local spine = { V2(-0.088, 0.32), V2(-0.088, 0.62), V2(-0.088, 0.9), V2(-0.052, 0.98), V2(-0.014, 1.08), V2(0.026, 1.23) }
		local edge = { V2(0.078, 0.32), V2(0.094, 0.62), V2(0.096, 0.9), V2(0.09, 0.99), V2(0.07, 1.1), V2(0.03, 1.232) }
		local grind = lerpPoints(spine, edge, 0.58)
		addStrip(rig, body, spine, grind, 0.05, STYLE.SteelDark)
		addStrip(rig, body, grind, edge, 0.024, STYLE.SteelBright)
		addLine(rig, body, grind, 0.008, 0.053, STYLE.Steel)
		addLine(rig, body, { V2(-0.082, 0.9), V2(-0.047, 0.98), V2(-0.01, 1.08), V2(0.024, 1.2) }, 0.012, 0.03, STYLE.Steel)

		addLine(rig, body, { V2(-0.034, 0.36), V2(-0.034, 0.82) }, 0.036, 0.053, STYLE.BlackSteel)
		addLine(rig, body, { V2(-0.034, 0.38), V2(-0.034, 0.8) }, 0.012, 0.057, STYLE.Neon)

		addCylinder(rig, body, 0.054, 0.042, CF(0, 0.94, 0.012), STYLE.BlackSteel)
		addCylinder(rig, body, 0.057, 0.018, CF(0, 0.94, 0.012), STYLE.Neon)

		addTeeth(rig, body, V2(-0.086, 0.4), V2(-0.086, 0.87), 13, 0.03, V2(-1, 0), 0.25, 0.042, STYLE.Steel)

		addTrail(rig, body, V2(0.08, 0.42), V2(0.03, 1.23))

		return function(grip)
			body.cf = grip
		end
	end

	local NEUTRAL = {
		handPos = ZERO, handRot = ZERO,
		offPos = ZERO, offRot = ZERO,
		knifePos = ZERO, knifeRot = ZERO, knifePivot = ZERO, knifeFly = ZERO,
		blade = 0, bite = 0,
		index = 1, fingers = 1, thumb = 1,
		offFingers = 0.55, offThumb = 0.35,
	}

	local ANGULAR = { handRot = true, offRot = true, knifeRot = true, blade = true, bite = true }

	local KNIVES = {}

	KNIVES.Butterfly = {
		restPos = V3(0.56, -0.56, -1.45),
		restRot = V3(-28, 34, 14),
		offRestPos = V3(-0.62, -0.74, -1.35),
		offRestRot = V3(18, -30, -24),
		gripPos = ZERO,

		inspect = {
			duration = 4,
			tracks = {
				handPos = {
					{ 0, ZERO },
					{ 0.35, V3(-0.3, 0.12, -0.2), "InOut" },
					{ 0.75, V3(-0.36, 0.06, -0.2), "InOut" },
					{ 1.15, V3(-0.26, 0.14, -0.2), "InOut" },
					{ 1.55, V3(-0.36, 0.08, -0.22), "InOut" },
					{ 1.95, V3(-0.32, -0.06, -0.24), "InOut" },
					{ 2.1, V3(-0.32, 0.14, -0.24), "Out" },
					{ 2.6, V3(-0.32, 0.04, -0.24), "InOut" },
					{ 2.8, V3(-0.32, 0.08, -0.24), "Out" },
					{ 2.92, V3(-0.32, -0.04, -0.22), "Out" },
					{ 3.2, V3(-0.28, 0.1, -0.2), "InOut" },
					{ 3.6, V3(-0.24, 0.08, -0.16), "InOut" },
					{ 4, ZERO, "InOut" },
				},
				handRot = {
					{ 0, ZERO },
					{ 0.35, V3(26, 34, -10), "InOut" },
					{ 0.75, V3(14, 44, 8), "InOut" },
					{ 1.15, V3(32, 26, -14), "InOut" },
					{ 1.55, V3(10, 46, 10), "InOut" },
					{ 1.95, V3(16, 38, -4), "InOut" },
					{ 2.1, V3(38, 36, -8), "Out" },
					{ 2.8, V3(26, 36, -10), "InOut" },
					{ 2.92, V3(16, 36, -8), "Out" },
					{ 3.2, V3(28, 36, -10), "InOut" },
					{ 3.6, V3(22, 30, 0), "InOut" },
					{ 4, ZERO, "InOut" },
				},
				blade = {
					{ 0, 0 }, { 0.32, 0 },
					{ 0.72, 180, "InOut" },
					{ 1.12, 0, "InOut" },
					{ 1.18, 0 },
					{ 1.5, 180, "InOut" },
					{ 2.15, 180 },
					{ 2.62, 0, "InOut" },
					{ 4, 0 },
				},
				bite = {
					{ 0, 0 }, { 0.24, 0 },
					{ 0.6, 180, "InOut" },
					{ 0.82, 180 },
					{ 1.18, 0, "Out" },
					{ 1.45, 0 },
					{ 1.8, 180, "InOut" },
					{ 2.22, 180 },
					{ 2.74, 0, "InOut" },
					{ 4, 0 },
				},
				knifePivot = {
					{ 0, V3(0, 0.3, 0) },
					{ 2.95, V3(0, 0.3, 0) },
					{ 3, V3(0, 0.15, -0.05), "Step" },
					{ 4, V3(0, 0.15, -0.05) },
				},
				knifeRot = {
					{ 0, ZERO },
					{ 2.06, ZERO },
					{ 2.8, V3(-720, 0, 0), "Linear" },
					{ 3.02, V3(-720, 0, 0) },
					{ 3.55, V3(-1080, 0, 0), "InOut" },
					{ 4, V3(-1080, 0, 0) },
				},
				knifeFly = {
					{ 0, ZERO },
					{ 2.06, ZERO },
					{ 2.43, V3(0, 0.52, 0), "Rise" },
					{ 2.8, ZERO, "Fall" },
					{ 4, ZERO },
				},
				index = {
					{ 0, 1 }, { 0.3, 0.55, "Out" }, { 1.12, 0.6 }, { 1.4, 0.5 }, { 1.9, 1, "InOut" },
					{ 2.08, 0.05, "Out" }, { 2.68, 0.05 }, { 2.82, 1, "Out" },
					{ 3, 0.85 }, { 3.5, 0.85 }, { 3.65, 1, "Out" }, { 4, 1 },
				},
				fingers = {
					{ 0, 1 }, { 0.26, 0.12, "Out" }, { 0.7, 0.3, "InOut" }, { 0.85, 0.1, "InOut" },
					{ 1.15, 0.55, "InOut" }, { 1.3, 0.1, "InOut" }, { 1.75, 0.15 }, { 1.92, 1, "InOut" },
					{ 2.08, 0, "Out" }, { 2.68, 0.05 }, { 2.84, 1, "Out" },
					{ 3, 0.1, "Out" }, { 3.48, 0.1 }, { 3.65, 1, "Out" }, { 4, 1 },
				},
				thumb = {
					{ 0, 1 }, { 0.3, 0.3, "Out" }, { 0.75, 0.75, "InOut" }, { 0.9, 0.2, "InOut" },
					{ 1.15, 0.8, "InOut" }, { 1.35, 0.2, "InOut" }, { 1.9, 1, "InOut" },
					{ 2.08, 0, "Out" }, { 2.7, 0 }, { 2.84, 1, "Out" },
					{ 3, 0.1, "Out" }, { 3.5, 0.1 }, { 3.66, 1, "Out" }, { 4, 1 },
				},
				offPos = {
					{ 0, ZERO }, { 0.4, V3(-0.06, -0.12, 0.05), "InOut" }, { 3.5, V3(-0.06, -0.12, 0.05) }, { 4, ZERO, "InOut" },
				},
				offFingers = { { 0, 0.55 }, { 0.5, 0.85, "InOut" }, { 3.4, 0.85 }, { 4, 0.55, "InOut" } },
			},
		},

		slashes = {
			{
				duration = 0.46, trail = { 0.09, 0.27 },
				tracks = {
					handPos = { { 0, ZERO }, { 0.1, V3(0.3, 0.26, 0.12), "Out" }, { 0.25, V3(-0.92, 0.02, -0.3), "InOut" }, { 0.3, V3(-0.98, -0.06, -0.2), "Out" }, { 0.46, ZERO, "InOut" } },
					handRot = { { 0, ZERO }, { 0.1, V3(-14, -46, -34), "Out" }, { 0.25, V3(-34, 40, 44), "InOut" }, { 0.3, V3(-32, 50, 50), "Out" }, { 0.46, ZERO, "InOut" } },
					offPos = { { 0, ZERO }, { 0.22, V3(-0.12, -0.16, 0.12), "Out" }, { 0.46, ZERO, "InOut" } },
				},
			},
			{
				duration = 0.48, trail = { 0.12, 0.3 },
				tracks = {
					handPos = { { 0, ZERO }, { 0.13, V3(-0.95, 0.2, -0.05), "Out" }, { 0.28, V3(0.24, 0.1, -0.35), "InOut" }, { 0.33, V3(0.34, 0.06, -0.24), "Out" }, { 0.48, ZERO, "InOut" } },
					handRot = { { 0, ZERO }, { 0.13, V3(-22, 58, 56), "Out" }, { 0.28, V3(-36, -48, -30), "InOut" }, { 0.33, V3(-34, -56, -36), "Out" }, { 0.48, ZERO, "InOut" } },
					offPos = { { 0, ZERO }, { 0.24, V3(-0.16, -0.1, 0.1), "Out" }, { 0.48, ZERO, "InOut" } },
				},
			},
		},
	}

	KNIVES.Karambit = {
		restPos = V3(0.62, -0.34, -1.5),
		restRot = V3(20, 52, -76),
		offRestPos = V3(-0.66, -0.76, -1.35),
		offRestRot = V3(18, -30, -24),
		gripPos = V3(0, 0.15, -0.16),

		inspect = {
			duration = 4,
			tracks = {
				handPos = {
					{ 0, ZERO },
					{ 0.35, V3(-0.36, 0.2, -0.3), "InOut" },
					{ 1.3, V3(-0.4, 0.24, -0.32), "InOut" },
					{ 2.1, V3(-0.34, 0.18, -0.3), "InOut" },
					{ 2.3, V3(-0.36, 0.08, -0.3), "InOut" },
					{ 2.6, V3(-0.38, 0.0, -0.28), "Out" },
					{ 2.95, V3(-0.36, 0.0, -0.24), "InOut" },
					{ 3.1, V3(-0.36, 0.18, -0.3), "Out" },
					{ 3.55, V3(-0.3, 0.16, -0.26), "InOut" },
					{ 4, ZERO, "InOut" },
				},
				handRot = {
					{ 0, ZERO },
					{ 0.35, V3(-16, 14, 54), "InOut" },
					{ 0.85, V3(-10, 18, 46), "InOut" },
					{ 1.3, V3(-18, 10, 62), "InOut" },
					{ 2.1, V3(-10, 20, 48), "InOut" },
					{ 2.6, V3(-22, 4, 70), "InOut" },
					{ 2.95, V3(-20, 22, 78), "InOut" },
					{ 3.2, V3(-14, 14, 52), "InOut" },
					{ 3.55, V3(-12, 14, 46), "InOut" },
					{ 4, ZERO, "InOut" },
				},
				knifeRot = {
					{ 0, ZERO },
					{ 0.3, V3(-28, 0, 0), "InOut" },
					{ 1.25, V3(1080, 0, 0), "InOut" },
					{ 1.35, V3(1096, 0, 0), "Out" },
					{ 2.12, V3(360, 0, 0), "InOut" },
					{ 2.2, V3(360, 0, 0) },
					{ 2.58, V3(900, 0, 0), "Linear" },
					{ 2.98, V3(900, 0, 0) },
					{ 3.3, V3(1440, 0, 0), "Linear" },
					{ 3.62, V3(1800, 0, 0), "Out" },
					{ 4, V3(1800, 0, 0) },
				},
				knifePos = {
					{ 0, ZERO },
					{ 2.2, ZERO },
					{ 2.58, V3(0, -0.43, 0.3), "InOut" },
					{ 2.98, V3(0, -0.43, 0.3) },
					{ 3.3, ZERO, "InOut" },
					{ 4, ZERO },
				},
				knifeFly = {
					{ 0, ZERO },
					{ 2.2, ZERO },
					{ 2.39, V3(0, 0.34, 0), "Rise" },
					{ 2.58, ZERO, "Fall" },
					{ 2.98, ZERO },
					{ 3.14, V3(0, 0.26, 0), "Rise" },
					{ 3.3, ZERO, "Fall" },
					{ 4, ZERO },
				},
				index = {
					{ 0, 1 }, { 2.16, 0.95 }, { 2.24, 0.1, "Out" }, { 2.5, 0.15 }, { 2.62, 1, "Out" },
					{ 2.94, 1 }, { 3.03, 0.15, "Out" }, { 3.2, 0.3 }, { 3.32, 1, "Out" }, { 4, 1 },
				},
				fingers = {
					{ 0, 1 }, { 0.26, 0, "Out" }, { 1.25, 0.1 }, { 1.34, 0.3, "Out" }, { 1.5, 0.02, "InOut" },
					{ 2.5, 0.05 }, { 2.64, 1, "Out" }, { 2.94, 1 }, { 3.04, 0, "Out" }, { 3.58, 0.05 },
					{ 3.74, 1, "Out" }, { 4, 1 },
				},
				thumb = {
					{ 0, 1 }, { 0.24, 0, "Out" }, { 2.5, 0 }, { 2.64, 1, "Out" }, { 2.94, 1 },
					{ 3.04, 0, "Out" }, { 3.6, 0 }, { 3.76, 1, "Out" }, { 4, 1 },
				},
				offPos = {
					{ 0, ZERO }, { 0.4, V3(-0.05, -0.14, 0.05), "InOut" }, { 3.5, V3(-0.05, -0.14, 0.05) }, { 4, ZERO, "InOut" },
				},
				offFingers = { { 0, 0.55 }, { 0.5, 0.9, "InOut" }, { 3.4, 0.9 }, { 4, 0.55, "InOut" } },
			},
		},

		slashes = {
			{
				duration = 0.42, trail = { 0.08, 0.25 },
				tracks = {
					handPos = { { 0, ZERO }, { 0.09, V3(0.36, 0.24, 0.1), "Out" }, { 0.23, V3(-0.78, 0.1, -0.35), "InOut" }, { 0.28, V3(-0.86, 0.02, -0.25), "Out" }, { 0.42, ZERO, "InOut" } },
					handRot = { { 0, ZERO }, { 0.09, V3(-6, -50, -16), "Out" }, { 0.23, V3(6, 40, -10), "InOut" }, { 0.28, V3(4, 48, -6), "Out" }, { 0.42, ZERO, "InOut" } },
					offPos = { { 0, ZERO }, { 0.2, V3(-0.12, -0.16, 0.12), "Out" }, { 0.42, ZERO, "InOut" } },
				},
			},
			{
				duration = 0.44, trail = { 0.11, 0.28 },
				tracks = {
					handPos = { { 0, ZERO }, { 0.12, V3(-0.66, -0.06, 0), "Out" }, { 0.26, V3(0.16, 0.42, -0.4), "InOut" }, { 0.31, V3(0.26, 0.44, -0.28), "Out" }, { 0.44, ZERO, "InOut" } },
					handRot = { { 0, ZERO }, { 0.12, V3(-6, 44, 6), "Out" }, { 0.26, V3(14, -46, -22), "InOut" }, { 0.31, V3(12, -54, -28), "Out" }, { 0.44, ZERO, "InOut" } },
					offPos = { { 0, ZERO }, { 0.22, V3(-0.16, -0.1, 0.1), "Out" }, { 0.44, ZERO, "InOut" } },
				},
			},
		},
	}

	KNIVES.M9Bayonet = {
		restPos = V3(0.6, -0.6, -1.6),
		restRot = V3(-30, 36, 16),
		offRestPos = V3(-0.62, -0.74, -1.35),
		offRestRot = V3(18, -30, -24),
		gripPos = ZERO,

		inspect = {
			duration = 4.8,
			tracks = {
				handPos = {
					{ 0, ZERO },
					{ 0.38, V3(-0.36, 0.06, -0.35), "InOut" },
					{ 0.55, V3(-0.36, -0.1, -0.35), "InOut" },
					{ 0.68, V3(-0.36, 0.12, -0.35), "Out" },
					{ 1.25, V3(-0.36, 0.04, -0.35), "InOut" },
					{ 1.42, V3(-0.36, -0.08, -0.33), "Out" },
					{ 1.95, V3(-0.38, 0.06, -0.32), "InOut" },
					{ 2.12, V3(-0.36, -0.1, -0.35), "InOut" },
					{ 2.24, V3(-0.36, 0.12, -0.35), "Out" },
					{ 2.75, V3(-0.36, 0.02, -0.35), "InOut" },
					{ 2.9, V3(-0.36, -0.1, -0.33), "Out" },
					{ 3.3, V3(-0.42, 0.06, -0.2), "InOut" },
					{ 3.65, V3(-0.44, 0.08, -0.2), "InOut" },
					{ 4.0, V3(-0.62, 0.06, -0.24), "InOut" },
					{ 4.35, V3(-0.6, 0.08, -0.24), "InOut" },
					{ 4.8, ZERO, "InOut" },
				},
				handRot = {
					{ 0, ZERO },
					{ 0.38, V3(28, 34, -12), "InOut" },
					{ 0.55, V3(14, 34, -10), "InOut" },
					{ 0.68, V3(38, 34, -14), "Out" },
					{ 1.25, V3(28, 34, -12), "InOut" },
					{ 1.42, V3(18, 34, -8), "Out" },
					{ 1.95, V3(30, 20, 10), "InOut" },
					{ 2.12, V3(16, 34, -10), "InOut" },
					{ 2.24, V3(38, 34, -14), "Out" },
					{ 2.75, V3(28, 34, -12), "InOut" },
					{ 2.9, V3(16, 34, -8), "Out" },
					{ 3.3, V3(26, 48, 14), "InOut" },
					{ 3.65, V3(28, 40, 20), "InOut" },
					{ 4.0, V3(24, -100, -22), "InOut" },
					{ 4.35, V3(26, -90, -28), "InOut" },
					{ 4.8, ZERO, "InOut" },
				},
				knifePivot = { { 0, V3(0, 0.32, 0) }, { 4.8, V3(0, 0.32, 0) } },
				knifeRot = {
					{ 0, ZERO },
					{ 0.64, ZERO },
					{ 1.34, V3(-540, 0, 0), "Linear" },
					{ 2.2, V3(-540, 0, 0) },
					{ 2.84, V3(-1080, 0, 0), "Linear" },
					{ 4.8, V3(-1080, 0, 0) },
				},
				knifeFly = {
					{ 0, ZERO },
					{ 0.64, ZERO },
					{ 0.99, V3(0, 0.62, 0), "Rise" },
					{ 1.34, ZERO, "Fall" },
					{ 2.2, ZERO },
					{ 2.52, V3(0, 0.56, 0), "Rise" },
					{ 2.84, ZERO, "Fall" },
					{ 4.8, ZERO },
				},
				index = {
					{ 0, 1 }, { 0.58, 1 }, { 0.68, 0.05, "Out" }, { 1.22, 0.1 }, { 1.37, 0.94, "Out" },
					{ 2.14, 0.94 }, { 2.24, 0.05, "Out" }, { 2.72, 0.1 }, { 2.87, 1, "Out" }, { 4.8, 1 },
				},
				fingers = {
					{ 0, 1 }, { 0.58, 1 }, { 0.7, 0, "Out" }, { 1.24, 0.05 }, { 1.39, 0.9, "Out" },
					{ 2.14, 0.9 }, { 2.26, 0, "Out" }, { 2.74, 0.05 }, { 2.89, 1, "Out" }, { 4.8, 1 },
				},
				thumb = {
					{ 0, 1 }, { 0.58, 1 }, { 0.68, 0, "Out" }, { 1.24, 0 }, { 1.39, 0.9, "Out" },
					{ 2.14, 0.9 }, { 2.24, 0, "Out" }, { 2.74, 0 }, { 2.89, 1, "Out" }, { 4.8, 1 },
				},
				offPos = {
					{ 0, ZERO }, { 0.45, V3(-0.06, -0.14, 0.05), "InOut" }, { 4.3, V3(-0.06, -0.14, 0.05) }, { 4.8, ZERO, "InOut" },
				},
				offFingers = { { 0, 0.55 }, { 0.5, 0.2, "InOut" }, { 2.9, 0.2 }, { 3.2, 0.8, "InOut" }, { 4.3, 0.8 }, { 4.8, 0.55, "InOut" } },
			},
		},

		slashes = {
			{
				duration = 0.54, trail = { 0.12, 0.32 },
				tracks = {
					handPos = { { 0, ZERO }, { 0.13, V3(0.24, 0.42, 0.14), "Out" }, { 0.3, V3(-0.86, -0.06, -0.3), "InOut" }, { 0.36, V3(-0.92, -0.16, -0.18), "Out" }, { 0.54, ZERO, "InOut" } },
					handRot = { { 0, ZERO }, { 0.13, V3(6, -44, -30), "Out" }, { 0.3, V3(-38, 38, 40), "InOut" }, { 0.36, V3(-42, 46, 46), "Out" }, { 0.54, ZERO, "InOut" } },
					offPos = { { 0, ZERO }, { 0.26, V3(-0.12, -0.18, 0.14), "Out" }, { 0.54, ZERO, "InOut" } },
				},
			},
			{
				duration = 0.54, trail = { 0.15, 0.34 },
				tracks = {
					handPos = { { 0, ZERO }, { 0.16, V3(-0.96, 0.2, -0.02), "Out" }, { 0.32, V3(0.22, 0.14, -0.35), "InOut" }, { 0.38, V3(0.34, 0.1, -0.22), "Out" }, { 0.54, ZERO, "InOut" } },
					handRot = { { 0, ZERO }, { 0.16, V3(-18, 54, 58), "Out" }, { 0.32, V3(-34, -50, -30), "InOut" }, { 0.38, V3(-32, -58, -36), "Out" }, { 0.54, ZERO, "InOut" } },
					offPos = { { 0, ZERO }, { 0.28, V3(-0.16, -0.12, 0.12), "Out" }, { 0.54, ZERO, "InOut" } },
				},
			},
		},
	}

	local function sampleTrack(track, time)
		local count = #track
		if time <= track[1][1] then
			return track[1][2]
		end
		if time >= track[count][1] then
			return track[count][2]
		end
		for i = 2, count do
			local nextKey = track[i]
			if time < nextKey[1] then
				local previousKey = track[i - 1]
				local alpha = (time - previousKey[1]) / (nextKey[1] - previousKey[1])
				local ease = Ease[nextKey[3] or "Linear"]
				return lerpValue(previousKey[2], nextKey[2], ease(alpha))
			end
		end
		return track[count][2]
	end

	local function samplePose(animation, time, output)
		for channel, neutral in pairs(NEUTRAL) do
			local track = animation and animation.tracks[channel]
			output[channel] = if track then sampleTrack(track, time) else neutral
		end
		return output
	end

	local function wrapDegrees(angle)
		return (angle + 180) % 360 - 180
	end

	local function wrapAngular(value)
		if type(value) == "number" then
			return wrapDegrees(value)
		end
		return V3(wrapDegrees(value.X), wrapDegrees(value.Y), wrapDegrees(value.Z))
	end

	local currentKnife = DEFAULT_KNIFE
	local skinColor = DEFAULT_SKIN
	local state = nil

	local function applySkin(rig)
		for _, part in ipairs(rig.neon) do
			part.Color = skinColor
		end
		if rig.trail then
			rig.trail.Color = ColorSequence.new(skinColor:Lerp(Color3.new(1, 1, 1), 0.35), skinColor)
		end
	end

	local function setTrail(enabled)
		local trail = state.knife.rig.trail
		if trail and trail.Enabled ~= enabled then
			trail.Enabled = enabled
		end
	end

	local function getKnife(name)
		local cached = state.knives[name]
		if cached then
			return cached
		end
		local rig = newRig(name)
		local solve = Builders[name](rig)
		applySkin(rig)
		local knife = { rig = rig, solve = solve, config = KNIVES[name] }
		state.knives[name] = knife
		return knife
	end

	local function rebuildBatch()
		local parts, joints, offsets = {}, {}, {}
		for _, rig in ipairs({ state.hands, state.knife.rig }) do
			for i, part in ipairs(rig.parts) do
				table.insert(parts, part)
				table.insert(joints, rig.joints[i])
				table.insert(offsets, rig.offsets[i])
			end
		end
		state.parts = parts
		state.joints = joints
		state.offsets = offsets
		state.cframes = table.create(#parts, IDENTITY)
	end

	local function resetAction()
		state.action = nil
		state.actionKind = nil
		state.actionTime = 0
		state.blendFrom = nil
		state.blendTime = 0
		state.slashIndex = 0
	end

	local function startAction(kind, animation)
		local from = {}
		for channel, value in pairs(state.pose) do
			from[channel] = if ANGULAR[channel] then wrapAngular(value) else value
		end
		state.blendFrom = from
		state.blendTime = 0
		state.action = animation
		state.actionKind = kind
		state.actionTime = 0
		setTrail(false)
	end

	local function updateAction(dt)
		local action = state.action
		if action then
			state.actionTime += dt
			if state.actionTime >= action.duration then
				state.action = nil
				state.actionKind = nil
				action = nil
				setTrail(false)
			elseif action.trail then
				setTrail(state.actionTime >= action.trail[1] and state.actionTime <= action.trail[2])
			end
		end

		local pose = samplePose(action, state.actionTime, state.pose)

		local from = state.blendFrom
		if from then
			state.blendTime += dt
			local alpha = Ease.InOut(clamp(state.blendTime / ACTION_BLEND, 0, 1))
			if alpha >= 1 then
				state.blendFrom = nil
			else
				for channel, value in pairs(from) do
					pose[channel] = lerpValue(value, pose[channel], alpha)
				end
			end
		end
		return pose
	end

	local function updateMotion(dt, moveSpeed, mouseDelta)
		local frameScale = 1 / (dt * 60)
		local mouseX = clamp(mouseDelta.X * frameScale, -SWAY_LIMIT, SWAY_LIMIT)
		local mouseY = clamp(mouseDelta.Y * frameScale, -SWAY_LIMIT, SWAY_LIMIT)
		state.sway, state.swayVelocity = springStep(
			state.sway, state.swayVelocity, V3(mouseX, mouseY, 0), SWAY_FREQUENCY, dt)
		local sway = state.sway

		state.speed = lerpValue(state.speed, math.max(moveSpeed, 0), 1 - math.exp(-9 * dt))
		local weight = clamp(state.speed / WALK_SPEED, 0, 1.5)
		state.stride = (state.stride + dt * (4 + 6 * weight) * math.min(weight * 4, 1)) % (math.pi * 2)
		state.clock += dt

		local damping = if state.actionKind == "Inspect" then 0.4 else 1
		state.bobScale = lerpValue(state.bobScale, damping, 1 - math.exp(-7 * dt))
		local bob = weight * state.bobScale

		local breath = sin(state.clock * 1.7)
		local stride = state.stride
		local position = V3(
			-sway.X * SWAY_POSITION + sin(stride) * 0.036 * bob,
			sway.Y * SWAY_POSITION + sin(stride * 2) * 0.022 * bob + breath * 0.007 - 0.03 * bob,
			cos(stride * 2) * 0.012 * bob + 0.03 * bob
		)
		local rotation = CFrame.fromOrientation(
			rad(-sway.Y * SWAY_ROTATION * 0.8 + sin(stride * 2 + 0.6) * 1.1 * bob + breath * 0.35),
			rad(-sway.X * SWAY_ROTATION + sin(stride) * 1.3 * bob),
			rad(-sway.X * SWAY_ROTATION * 0.6 + cos(stride) * 1.8 * bob)
		)

		state.equip = math.min(state.equip + dt / EQUIP_TIME, 1)
		local hidden = 1 - Ease.Out(state.equip)
		local equip = CF(0.12 * hidden, -1.15 * hidden, 0.15 * hidden)
			* CFrame.fromOrientation(rad(-35 * hidden), rad(-20 * hidden), 0)

		local pivot = CF(0, -0.4, -1.3)
		return CF(position) * pivot * rotation * pivot:Inverse() * equip
	end

	local function toOrientation(degrees)
		return CFrame.fromOrientation(rad(degrees.X), rad(degrees.Y), rad(degrees.Z))
	end

	local rightCurls = { 1, 1, 1, 1 }
	local leftCurls = { 1, 1, 1, 1 }

	function KnifeViewmodel.Create(camera)
		KnifeViewmodel.Destroy()

		local model = Instance.new("Model")
		model.Name = "KnifeViewmodel"

		local hands = newRig("Hands")
		state = {
			camera = camera,
			model = model,
			hands = hands,
			right = buildHand(hands, false),
			left = buildHand(hands, true),
			knives = {},
			pose = samplePose(nil, 0, {}),
			sway = ZERO,
			swayVelocity = ZERO,
			speed = 0,
			stride = 0,
			clock = 0,
			bobScale = 1,
			equip = 0,
		}
		resetAction()
		hands.model.Parent = model

		KnifeViewmodel.SetKnife(currentKnife)

		model.Parent = Workspace
		KnifeViewmodel.Update(1 / 60, if camera then camera.CFrame else IDENTITY, 0, Vector2.zero)
	end

	function KnifeViewmodel.Destroy()
		if not state then
			return
		end
		for _, knife in pairs(state.knives) do
			knife.rig.model:Destroy()
		end
		state.model:Destroy()
		state = nil
	end

	function KnifeViewmodel.SetKnife(name)
		if not KNIVES[name] then
			warn(("[KnifeViewmodel] Неизвестный нож: %s"):format(tostring(name)))
			return
		end
		currentKnife = name
		if not state then
			return
		end

		local knife = getKnife(name)
		if state.knife == knife then
			return
		end
		if state.knife then
			setTrail(false)
			state.knife.rig.model.Parent = nil
		end

		state.knife = knife
		resetAction()
		samplePose(nil, 0, state.pose)
		state.equip = 0
		rebuildBatch()
	end

	function KnifeViewmodel.SetSkinColor(color)
		skinColor = color
		if not state then
			return
		end
		for _, knife in pairs(state.knives) do
			applySkin(knife.rig)
		end
	end

	function KnifeViewmodel.Inspect()
		if not state or state.action then
			return
		end
		startAction("Inspect", state.knife.config.inspect)
	end

	function KnifeViewmodel.Slash()
		if not state then
			return
		end
		if state.actionKind == "Slash" and state.actionTime < state.action.duration * SLASH_CHAIN then
			return
		end
		local slashes = state.knife.config.slashes
		state.slashIndex = state.slashIndex % #slashes + 1
		startAction("Slash", slashes[state.slashIndex])
	end

	function KnifeViewmodel.Update(dt, cameraCFrame, moveSpeed, mouseDelta)
		if not state then
			return
		end
		dt = clamp(dt or 1 / 60, 1 / 1000, 0.1)
		cameraCFrame = cameraCFrame or (state.camera and state.camera.CFrame) or IDENTITY

		local pose = updateAction(dt)
		local motion = updateMotion(dt, moveSpeed or 0, mouseDelta or Vector2.zero)
		local root = cameraCFrame * motion
		local config = state.knife.config

		local rightHand = CF(config.restPos + pose.handPos) * toOrientation(config.restRot + pose.handRot)
		local leftHand = CF(config.offRestPos + pose.offPos) * toOrientation(config.offRestRot + pose.offRot)

		rightCurls[1] = pose.index
		leftCurls[1] = clamp(pose.offFingers - 0.08, 0, 1)
		for i = 2, 4 do
			local lag = (i - 2) * 0.07
			rightCurls[i] = clamp(pose.fingers + sin(pose.fingers * math.pi) * lag, 0, 1)
			leftCurls[i] = clamp(pose.offFingers + lag, 0, 1)
		end
		solveHand(state.right, root, rightHand, rightCurls, pose.thumb, RIGHT_ELBOW)
		solveHand(state.left, root, leftHand, leftCurls, pose.offThumb, LEFT_ELBOW)

		local spin = CF(pose.knifePivot)
			* CFrame.Angles(rad(pose.knifeRot.X), rad(pose.knifeRot.Y), rad(pose.knifeRot.Z))
			* CF(-pose.knifePivot)
		local grip = root
			* CF(pose.knifeFly)
			* rightHand
			* CF(config.gripPos + pose.knifePos)
			* spin
		state.knife.solve(grip, pose)

		local knifeRig = state.knife.rig
		if knifeRig.model.Parent ~= state.model then
			knifeRig.model.Parent = state.model
			knifeRig.trail:Clear()
		end

		local cframes, joints, offsets = state.cframes, state.joints, state.offsets
		for i = 1, #joints do
			cframes[i] = joints[i].cf * offsets[i]
		end
		Workspace:BulkMoveTo(state.parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end

	return KnifeViewmodel
end)()

if _G.SourceMoveCleanup then
    pcall(_G.SourceMoveCleanup)
end

local connections = {}
local function Cleanup()
    for _, conn in ipairs(connections) do
        if conn.Connected then
            conn:Disconnect()
        end
    end
    table.clear(connections)
    pcall(function()
        RunService:UnbindFromRenderStep("SmoothSourceCamera")
    end)

    KnifeViewmodel.Destroy()
    for _, child in ipairs(Workspace:GetChildren()) do
        if child.Name == "KnifeViewmodel" and child:IsA("Model") then
            child:Destroy()
        end
    end

    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if root then
        local oldForce = root:FindFirstChild("SourceSlideVelocity")
        if oldForce then oldForce:Destroy() end
        local oldAtt = root:FindFirstChild("SourceSlideAttachment")
        if oldAtt then oldAtt:Destroy() end
    end

    local pg = LocalPlayer:FindFirstChild("PlayerGui")
    if pg then
        for _, name in ipairs({"SourceMovementMenu", "SourceMovementModern"}) do
            local old = pg:FindFirstChild(name)
            if old then
                old:Destroy()
            end
        end
    end
end

Cleanup()
_G.SourceMoveCleanup = Cleanup

local Config = {
    MenuOpen = true,
    BhopEnabled = true,
    StrafeEnabled = true,
    SlideEnabled = true,
    SmoothCam = true,
    MaxSpeed = 70,
    AirAccel = 14,
    SlideBoost = 60,
    SlideFriction = 26,
    SlideSteer = 6,
    FOV = 95,
    CamSmoothness = 0.25,
    KnifeEnabled = true,
    KnifeModel = "Butterfly",
    KnifeColor = "Голубой",
    KnifeFovCompensation = true
}

local KNIFE_MODELS = {
    { Id = "Butterfly", Label = "Butterfly" },
    { Id = "Karambit", Label = "Karambit" },
    { Id = "M9Bayonet", Label = "M9 Bayonet" }
}

local KNIFE_COLORS = {
    { Id = "Голубой", Color = Color3.fromRGB(0, 225, 255) },
    { Id = "Красный", Color = Color3.fromRGB(255, 45, 60) },
    { Id = "Фиолетовый", Color = Color3.fromRGB(165, 70, 255) },
    { Id = "Зеленый", Color = Color3.fromRGB(60, 255, 110) },
    { Id = "Золотой", Color = Color3.fromRGB(255, 185, 40) }
}

local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "SourceMovementModern"
ScreenGui.ResetOnSpawn = false
ScreenGui.Parent = LocalPlayer:WaitForChild("PlayerGui")

local MainFrame = Instance.new("Frame")
MainFrame.Size = UDim2.new(0, 290, 0, 430)
MainFrame.Position = UDim2.new(0.04, 0, 0.25, 0)
MainFrame.BackgroundColor3 = Color3.fromRGB(16, 17, 22)
MainFrame.BorderSizePixel = 0
MainFrame.Active = true
MainFrame.Draggable = true
MainFrame.Parent = ScreenGui

Instance.new("UICorner", MainFrame).CornerRadius = UDim.new(0, 12)

local MainStroke = Instance.new("UIStroke")
MainStroke.Color = Color3.fromRGB(45, 50, 65)
MainStroke.Thickness = 1.5
MainStroke.Parent = MainFrame

local Header = Instance.new("Frame")
Header.Size = UDim2.new(1, 0, 0, 42)
Header.BackgroundColor3 = Color3.fromRGB(22, 24, 32)
Header.BorderSizePixel = 0
Header.Parent = MainFrame
Instance.new("UICorner", Header).CornerRadius = UDim.new(0, 12)

local HeaderFix = Instance.new("Frame")
HeaderFix.Size = UDim2.new(1, 0, 0, 12)
HeaderFix.Position = UDim2.new(0, 0, 1, -12)
HeaderFix.BackgroundColor3 = Color3.fromRGB(22, 24, 32)
HeaderFix.BorderSizePixel = 0
HeaderFix.Parent = Header

local Title = Instance.new("TextLabel")
Title.Size = UDim2.new(0.7, 0, 1, 0)
Title.Position = UDim2.new(0.05, 0, 0, 0)
Title.BackgroundTransparency = 1
Title.Text = "SOURCE ENGINE // unhooked"
Title.TextColor3 = Color3.fromRGB(110, 175, 255)
Title.Font = Enum.Font.GothamBlack
Title.TextSize = 14
Title.TextXAlignment = Enum.TextXAlignment.Left
Title.Parent = Header

local SpeedBadge = Instance.new("TextLabel")
SpeedBadge.Size = UDim2.new(0.28, 0, 0, 22)
SpeedBadge.Position = UDim2.new(0.68, 0, 0.5, -11)
SpeedBadge.BackgroundColor3 = Color3.fromRGB(32, 36, 48)
SpeedBadge.Text = "16 SPD"
SpeedBadge.TextColor3 = Color3.fromRGB(140, 230, 170)
SpeedBadge.Font = Enum.Font.GothamBold
SpeedBadge.TextSize = 11
SpeedBadge.Parent = Header
Instance.new("UICorner", SpeedBadge).CornerRadius = UDim.new(0, 6)

local Container = Instance.new("ScrollingFrame")
Container.Size = UDim2.new(1, -20, 1, -55)
Container.Position = UDim2.new(0, 10, 0, 48)
Container.BackgroundTransparency = 1
Container.ScrollBarThickness = 2
Container.ScrollBarImageColor3 = Color3.fromRGB(80, 130, 220)
Container.CanvasSize = UDim2.new(0, 0, 0, 0)
Container.AutomaticCanvasSize = Enum.AutomaticSize.Y
Container.Parent = MainFrame

local UIList = Instance.new("UIListLayout")
UIList.Padding = UDim.new(0, 8)
UIList.SortOrder = Enum.SortOrder.LayoutOrder
UIList.Parent = Container

local function AddToggle(name, desc, defaultVal, callback)
    local card = Instance.new("TextButton")
    card.Size = UDim2.new(1, -4, 0, 42)
    card.BackgroundColor3 = Color3.fromRGB(24, 26, 34)
    card.Text = ""
    card.AutoButtonColor = false
    card.Parent = Container
    Instance.new("UICorner", card).CornerRadius = UDim.new(0, 8)

    local stroke = Instance.new("UIStroke")
    stroke.Color = Color3.fromRGB(38, 42, 54)
    stroke.Thickness = 1
    stroke.Parent = card

    local titleLbl = Instance.new("TextLabel")
    titleLbl.Size = UDim2.new(0.7, 0, 0, 20)
    titleLbl.Position = UDim2.new(0.04, 0, 0, 4)
    titleLbl.BackgroundTransparency = 1
    titleLbl.Text = name
    titleLbl.TextColor3 = Color3.fromRGB(235, 240, 250)
    titleLbl.Font = Enum.Font.GothamBold
    titleLbl.TextSize = 12
    titleLbl.TextXAlignment = Enum.TextXAlignment.Left
    titleLbl.Parent = card

    local descLbl = Instance.new("TextLabel")
    descLbl.Size = UDim2.new(0.7, 0, 0, 14)
    descLbl.Position = UDim2.new(0.04, 0, 0, 22)
    descLbl.BackgroundTransparency = 1
    descLbl.Text = desc
    descLbl.TextColor3 = Color3.fromRGB(130, 140, 160)
    descLbl.Font = Enum.Font.Gotham
    descLbl.TextSize = 10
    descLbl.TextXAlignment = Enum.TextXAlignment.Left
    descLbl.Parent = card

    local switchBg = Instance.new("Frame")
    switchBg.Size = UDim2.new(0, 38, 0, 20)
    switchBg.Position = UDim2.new(1, -48, 0.5, -10)
    switchBg.BackgroundColor3 = defaultVal and Color3.fromRGB(70, 145, 255) or Color3.fromRGB(45, 48, 60)
    switchBg.Parent = card
    Instance.new("UICorner", switchBg).CornerRadius = UDim.new(1, 0)

    local knob = Instance.new("Frame")
    knob.Size = UDim2.new(0, 14, 0, 14)
    knob.Position = defaultVal and UDim2.new(1, -17, 0.5, -7) or UDim2.new(0, 3, 0.5, -7)
    knob.BackgroundColor3 = Color3.new(1, 1, 1)
    knob.Parent = switchBg
    Instance.new("UICorner", knob).CornerRadius = UDim.new(1, 0)

    local state = defaultVal
    card.MouseButton1Click:Connect(function()
        state = not state
        TweenService:Create(switchBg, TweenInfo.new(0.18), {
            BackgroundColor3 = state and Color3.fromRGB(70, 145, 255) or Color3.fromRGB(45, 48, 60)
        }):Play()
        TweenService:Create(knob, TweenInfo.new(0.18), {
            Position = state and UDim2.new(1, -17, 0.5, -7) or UDim2.new(0, 3, 0.5, -7)
        }):Play()
        callback(state)
    end)
end

local function AddSlider(name, minVal, maxVal, defaultVal, step, callback)
    local card = Instance.new("Frame")
    card.Size = UDim2.new(1, -4, 0, 46)
    card.BackgroundColor3 = Color3.fromRGB(24, 26, 34)
    card.Parent = Container
    Instance.new("UICorner", card).CornerRadius = UDim.new(0, 8)

    local stroke = Instance.new("UIStroke")
    stroke.Color = Color3.fromRGB(38, 42, 54)
    stroke.Thickness = 1
    stroke.Parent = card

    local label = Instance.new("TextLabel")
    label.Size = UDim2.new(0.6, 0, 0, 18)
    label.Position = UDim2.new(0.04, 0, 0, 5)
    label.BackgroundTransparency = 1
    label.Text = name
    label.TextColor3 = Color3.fromRGB(220, 225, 235)
    label.Font = Enum.Font.GothamSemibold
    label.TextSize = 12
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.Parent = card

    local valLabel = Instance.new("TextLabel")
    valLabel.Size = UDim2.new(0.3, 0, 0, 18)
    valLabel.Position = UDim2.new(0.66, 0, 0, 5)
    valLabel.BackgroundTransparency = 1
    valLabel.Text = tostring(defaultVal)
    valLabel.TextColor3 = Color3.fromRGB(110, 175, 255)
    valLabel.Font = Enum.Font.GothamBold
    valLabel.TextSize = 12
    valLabel.TextXAlignment = Enum.TextXAlignment.Right
    valLabel.Parent = card

    local track = Instance.new("TextButton")
    track.Size = UDim2.new(0.92, 0, 0, 6)
    track.Position = UDim2.new(0.04, 0, 0, 30)
    track.BackgroundColor3 = Color3.fromRGB(40, 44, 56)
    track.Text = ""
    track.AutoButtonColor = false
    track.Parent = card
    Instance.new("UICorner", track).CornerRadius = UDim.new(1, 0)

    local fill = Instance.new("Frame")
    local initPct = math.clamp((defaultVal - minVal) / (maxVal - minVal), 0, 1)
    fill.Size = UDim2.new(initPct, 0, 1, 0)
    fill.BackgroundColor3 = Color3.fromRGB(70, 145, 255)
    fill.BorderSizePixel = 0
    fill.Parent = track
    Instance.new("UICorner", fill).CornerRadius = UDim.new(1, 0)

    local dragging = false

    local function updateFromInput(input)
        local relX = math.clamp((input.Position.X - track.AbsolutePosition.X) / track.AbsoluteSize.X, 0, 1)
        local rawVal = minVal + (maxVal - minVal) * relX
        local stepped = math.floor((rawVal / step) + 0.5) * step
        stepped = math.clamp(math.floor(stepped * 100 + 0.5) / 100, minVal, maxVal)

        fill.Size = UDim2.new((stepped - minVal) / (maxVal - minVal), 0, 1, 0)
        valLabel.Text = tostring(stepped)
        callback(stepped)
    end

    track.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = true
            updateFromInput(input)
        end
    end)

    table.insert(connections, UserInputService.InputChanged:Connect(function(input)
        if dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
            updateFromInput(input)
        end
    end))

    table.insert(connections, UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = false
        end
    end))
end

local function AddSelector(name, options, defaultId, callback)
    local card = Instance.new("Frame")
    card.Size = UDim2.new(1, -4, 0, 60)
    card.BackgroundColor3 = Color3.fromRGB(24, 26, 34)
    card.Parent = Container
    Instance.new("UICorner", card).CornerRadius = UDim.new(0, 8)

    local stroke = Instance.new("UIStroke")
    stroke.Color = Color3.fromRGB(38, 42, 54)
    stroke.Thickness = 1
    stroke.Parent = card

    local label = Instance.new("TextLabel")
    label.Size = UDim2.new(0.92, 0, 0, 18)
    label.Position = UDim2.new(0.04, 0, 0, 5)
    label.BackgroundTransparency = 1
    label.Text = name
    label.TextColor3 = Color3.fromRGB(220, 225, 235)
    label.Font = Enum.Font.GothamSemibold
    label.TextSize = 12
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.Parent = card

    local row = Instance.new("Frame")
    row.Size = UDim2.new(0.92, 0, 0, 26)
    row.Position = UDim2.new(0.04, 0, 0, 27)
    row.BackgroundTransparency = 1
    row.Parent = card

    local buttons = {}
    local function highlight(selectedId)
        for id, button in pairs(buttons) do
            local active = id == selectedId
            TweenService:Create(button, TweenInfo.new(0.18), {
                BackgroundColor3 = active and Color3.fromRGB(70, 145, 255) or Color3.fromRGB(40, 44, 56),
                TextColor3 = active and Color3.new(1, 1, 1) or Color3.fromRGB(150, 160, 180)
            }):Play()
        end
    end

    local count = #options
    for i, option in ipairs(options) do
        local button = Instance.new("TextButton")
        button.Size = UDim2.new(1 / count, -4, 1, 0)
        button.Position = UDim2.new((i - 1) / count, 2, 0, 0)
        button.BackgroundColor3 = Color3.fromRGB(40, 44, 56)
        button.AutoButtonColor = false
        button.Text = option.Label
        button.TextColor3 = Color3.fromRGB(150, 160, 180)
        button.Font = Enum.Font.GothamBold
        button.TextSize = 11
        button.Parent = row
        Instance.new("UICorner", button).CornerRadius = UDim.new(0, 6)
        buttons[option.Id] = button

        button.MouseButton1Click:Connect(function()
            highlight(option.Id)
            callback(option.Id)
        end)
    end
    highlight(defaultId)
end

local function AddColorPicker(name, presets, defaultId, callback)
    local card = Instance.new("Frame")
    card.Size = UDim2.new(1, -4, 0, 60)
    card.BackgroundColor3 = Color3.fromRGB(24, 26, 34)
    card.Parent = Container
    Instance.new("UICorner", card).CornerRadius = UDim.new(0, 8)

    local stroke = Instance.new("UIStroke")
    stroke.Color = Color3.fromRGB(38, 42, 54)
    stroke.Thickness = 1
    stroke.Parent = card

    local label = Instance.new("TextLabel")
    label.Size = UDim2.new(0.6, 0, 0, 18)
    label.Position = UDim2.new(0.04, 0, 0, 5)
    label.BackgroundTransparency = 1
    label.Text = name
    label.TextColor3 = Color3.fromRGB(220, 225, 235)
    label.Font = Enum.Font.GothamSemibold
    label.TextSize = 12
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.Parent = card

    local valLabel = Instance.new("TextLabel")
    valLabel.Size = UDim2.new(0.36, 0, 0, 18)
    valLabel.Position = UDim2.new(0.6, 0, 0, 5)
    valLabel.BackgroundTransparency = 1
    valLabel.Font = Enum.Font.GothamBold
    valLabel.TextSize = 12
    valLabel.TextXAlignment = Enum.TextXAlignment.Right
    valLabel.Parent = card

    local row = Instance.new("Frame")
    row.Size = UDim2.new(0.92, 0, 0, 22)
    row.Position = UDim2.new(0.04, 0, 0, 29)
    row.BackgroundTransparency = 1
    row.Parent = card

    local outlines = {}
    local function highlight(selected)
        valLabel.Text = selected.Id
        valLabel.TextColor3 = selected.Color
        for id, outline in pairs(outlines) do
            outline.Transparency = id == selected.Id and 0 or 1
        end
    end

    local count = #presets
    local initial = presets[1]
    for i, preset in ipairs(presets) do
        local swatch = Instance.new("TextButton")
        swatch.Size = UDim2.new(1 / count, -8, 1, 0)
        swatch.Position = UDim2.new((i - 1) / count, 4, 0, 0)
        swatch.BackgroundColor3 = preset.Color
        swatch.AutoButtonColor = false
        swatch.Text = ""
        swatch.Parent = row
        Instance.new("UICorner", swatch).CornerRadius = UDim.new(0, 6)

        local outline = Instance.new("UIStroke")
        outline.Color = Color3.new(1, 1, 1)
        outline.Thickness = 2
        outline.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
        outline.Parent = swatch
        outlines[preset.Id] = outline

        if preset.Id == defaultId then
            initial = preset
        end
        swatch.MouseButton1Click:Connect(function()
            highlight(preset)
            callback(preset)
        end)
    end
    highlight(initial)
end

local function SetKnifeEnabled(enabled)
    Config.KnifeEnabled = enabled
    if enabled then
        KnifeViewmodel.Create(Camera)
    else
        KnifeViewmodel.Destroy()
    end
end

AddToggle("Баннихоп", "Зажать Space для разгона", Config.BhopEnabled, function(v) Config.BhopEnabled = v end)
AddToggle("Air Strafe", "Контроль полета через A / D", Config.StrafeEnabled, function(v) Config.StrafeEnabled = v end)
AddToggle("Слайд (Подкат)", "Клавиша C или LeftCtrl в движении", Config.SlideEnabled, function(v) Config.SlideEnabled = v end)
AddToggle("Плавная камера", "Кинематографичная инерция мыши", Config.SmoothCam, function(v) Config.SmoothCam = v end)

AddSlider("Поле зрения (FOV)", 70, 120, Config.FOV, 1, function(v) Config.FOV = v end)
AddSlider("Макс. скорость Bhop", 25, 160, Config.MaxSpeed, 5, function(v) Config.MaxSpeed = v end)
AddSlider("Сила слайда", 25, 110, Config.SlideBoost, 5, function(v) Config.SlideBoost = v end)
AddSlider("Плавность камеры", 0.05, 0.95, Config.CamSmoothness, 0.05, function(v) Config.CamSmoothness = v end)

AddToggle("Viewmodel ножа", "F: осмотр, ЛКМ: удар", Config.KnifeEnabled, SetKnifeEnabled)
AddSelector("Модель ножа", KNIFE_MODELS, Config.KnifeModel, function(id)
    Config.KnifeModel = id
    KnifeViewmodel.SetKnife(id)
end)
AddColorPicker("Цвет неона", KNIFE_COLORS, Config.KnifeColor, function(preset)
    Config.KnifeColor = preset.Id
    KnifeViewmodel.SetSkinColor(preset.Color)
end)

local CursorUnlock = Instance.new("TextButton")
CursorUnlock.Name = "CursorUnlock"
CursorUnlock.Size = UDim2.new(0, 1, 0, 1)
CursorUnlock.BackgroundTransparency = 1
CursorUnlock.Text = ""
CursorUnlock.Modal = true
CursorUnlock.Parent = MainFrame

KnifeViewmodel.SetKnife(Config.KnifeModel)
for _, preset in ipairs(KNIFE_COLORS) do
    if preset.Id == Config.KnifeColor then
        KnifeViewmodel.SetSkinColor(preset.Color)
    end
end
SetKnifeEnabled(Config.KnifeEnabled)

table.insert(connections, UserInputService.InputBegan:Connect(function(input, gameProcessed)
    if gameProcessed or not Config.KnifeEnabled then
        return
    end
    if input.KeyCode == Enum.KeyCode.F then
        KnifeViewmodel.Inspect()
    elseif input.UserInputType == Enum.UserInputType.MouseButton1
        and UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter
        and not Config.MenuOpen then
        KnifeViewmodel.Slash()
    end
end))

table.insert(connections, UserInputService.InputBegan:Connect(function(input, gameProcessed)
    if not gameProcessed and input.KeyCode == Enum.KeyCode.Insert then
        Config.MenuOpen = not Config.MenuOpen
        MainFrame.Visible = Config.MenuOpen
    end
end))

local currentSpeed = 16
local isSliding = false
local slideDirection = Vector3.zero
local slideSpeed = 0
local camHeightOffset = 0
local slideVelocityObj = nil
local slideAttachment = nil

local function DestroySlidePhysics()
    if slideVelocityObj then
        slideVelocityObj:Destroy()
        slideVelocityObj = nil
    end
    if slideAttachment then
        slideAttachment:Destroy()
        slideAttachment = nil
    end
end

local function StopSlide()
    if not isSliding then return end
    isSliding = false
    DestroySlidePhysics()
end

local function StartSlide(hum, root)
    if isSliding or not Config.SlideEnabled then
        return
    end
    
    local moveDir = hum.MoveDirection
    if moveDir.Magnitude < 0.1 then
        local look = Camera and Camera.CFrame.LookVector or root.CFrame.LookVector
        moveDir = Vector3.new(look.X, 0, look.Z)
        if moveDir.Magnitude < 0.01 then
            moveDir = root.CFrame.LookVector
        end
    end

    isSliding = true
    slideDirection = Vector3.new(moveDir.X, 0, moveDir.Z).Unit
    
    local actualHorizSpeed = Vector3.new(root.AssemblyLinearVelocity.X, 0, root.AssemblyLinearVelocity.Z).Magnitude
    slideSpeed = math.max(math.max(currentSpeed, actualHorizSpeed) + 8, Config.SlideBoost)

    DestroySlidePhysics()

    slideAttachment = Instance.new("Attachment")
    slideAttachment.Name = "SourceSlideAttachment"
    slideAttachment.Parent = root

    slideVelocityObj = Instance.new("LinearVelocity")
    slideVelocityObj.Name = "SourceSlideVelocity"
    slideVelocityObj.Attachment0 = slideAttachment
    slideVelocityObj.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
    slideVelocityObj.PrimaryTangentAxis = Vector3.new(1, 0, 0)
    slideVelocityObj.SecondaryTangentAxis = Vector3.new(0, 0, 1)
    slideVelocityObj.MaxForce = 100000
    slideVelocityObj.PlaneVelocity = Vector2.new(slideDirection.X * slideSpeed, slideDirection.Z * slideSpeed)
    slideVelocityObj.Parent = root
end

table.insert(connections, UserInputService.InputBegan:Connect(function(input, gp)
    if gp then return end
    if input.KeyCode == Enum.KeyCode.C or input.KeyCode == Enum.KeyCode.LeftControl then
        local char = LocalPlayer.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        local root = char and char:FindFirstChild("HumanoidRootPart")
        if hum and root and hum.FloorMaterial ~= Enum.Material.Air then
            StartSlide(hum, root)
        end
    end
end))

table.insert(connections, UserInputService.InputEnded:Connect(function(input)
    if input.KeyCode == Enum.KeyCode.C or input.KeyCode == Enum.KeyCode.LeftControl then
        StopSlide()
    end
end))

table.insert(connections, RunService.Heartbeat:Connect(function(dt)
    local char = LocalPlayer.Character
    if not char then
        StopSlide()
        return
    end
    local hum = char:FindFirstChildOfClass("Humanoid")
    local root = char:FindFirstChild("HumanoidRootPart")
    if not hum or not root then
        StopSlide()
        return
    end

    local isGrounded = hum.FloorMaterial ~= Enum.Material.Air
    local holdingSpace = UserInputService:IsKeyDown(Enum.KeyCode.Space)

    local horizVel = Vector3.new(root.AssemblyLinearVelocity.X, 0, root.AssemblyLinearVelocity.Z).Magnitude
    SpeedBadge.Text = tostring(math.floor(horizVel)) .. " SPD"

    if isSliding then
        if holdingSpace or not isGrounded then
            currentSpeed = math.min(Config.MaxSpeed, slideSpeed)
            StopSlide()
            if isGrounded and holdingSpace then
                hum:ChangeState(Enum.HumanoidStateType.Jumping)
                root.AssemblyLinearVelocity = Vector3.new(slideDirection.X * currentSpeed, root.AssemblyLinearVelocity.Y, slideDirection.Z * currentSpeed)
            end
        else
            if hum.MoveDirection.Magnitude > 0.1 then
                local steerDir = Vector3.new(hum.MoveDirection.X, 0, hum.MoveDirection.Z).Unit
                slideDirection = slideDirection:Lerp(steerDir, math.clamp(Config.SlideSteer * dt, 0, 1)).Unit
            end

            slideSpeed = slideSpeed - (Config.SlideFriction * dt)
            if slideSpeed <= 16 or not slideVelocityObj or not slideVelocityObj.Parent then
                StopSlide()
            else
                slideVelocityObj.PlaneVelocity = Vector2.new(slideDirection.X * slideSpeed, slideDirection.Z * slideSpeed)
            end
        end
    end

    if not isSliding then
        if Config.BhopEnabled and holdingSpace then
            if isGrounded then
                hum:ChangeState(Enum.HumanoidStateType.Jumping)
                if hum.MoveDirection.Magnitude > 0 then
                    currentSpeed = math.min(Config.MaxSpeed, currentSpeed + 3.5)
                end
            end
        else
            if isGrounded then
                currentSpeed = math.max(16, currentSpeed - (45 * dt))
            end
        end

        if Config.StrafeEnabled and not isGrounded then
            local moveDir = hum.MoveDirection
            if moveDir.Magnitude > 0 then
                local currentVel = Vector3.new(root.AssemblyLinearVelocity.X, 0, root.AssemblyLinearVelocity.Z)
                local wishDir = Vector3.new(moveDir.X, 0, moveDir.Z).Unit
                local newVel = currentVel:Lerp(wishDir * currentSpeed, math.clamp(Config.AirAccel * dt, 0, 1))
                root.AssemblyLinearVelocity = Vector3.new(newVel.X, root.AssemblyLinearVelocity.Y, newVel.Z)
            end
        elseif isGrounded and Config.BhopEnabled and holdingSpace then
            if hum.MoveDirection.Magnitude > 0 then
                local wishDir = Vector3.new(hum.MoveDirection.X, 0, hum.MoveDirection.Z).Unit
                root.AssemblyLinearVelocity = Vector3.new(wishDir.X * currentSpeed, root.AssemblyLinearVelocity.Y, wishDir.Z * currentSpeed)
            end
        end
    end
end))

local smoothRot = Camera.CFrame.Rotation

local VIEWMODEL_DEPTH = 1.45
local VIEWMODEL_TAN = math.tan(math.rad(35))

local function UpdateViewmodel(dt)
    if not Config.KnifeEnabled then
        return
    end

    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    local horizSpeed = 0
    if root then
        local velocity = root.AssemblyLinearVelocity
        horizSpeed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
    end

    local viewCFrame = Camera.CFrame
    if Config.KnifeFovCompensation then
        local ratio = VIEWMODEL_TAN / math.tan(math.rad(Camera.FieldOfView) / 2)
        viewCFrame = viewCFrame * CFrame.new(0, 0, VIEWMODEL_DEPTH * (1 - math.clamp(ratio, 0.5, 1)))
    end

    KnifeViewmodel.Update(dt, viewCFrame, horizSpeed, UserInputService:GetMouseDelta())
end

RunService:BindToRenderStep("SmoothSourceCamera", Enum.RenderPriority.Camera.Value + 1, function(dt)
    Camera = Workspace.CurrentCamera
    if not Camera then
        return
    end

    local targetFOV = isSliding and (Config.FOV + 8) or Config.FOV
    local fovAlpha = 1 - math.exp(-12 * dt)
    Camera.FieldOfView = Camera.FieldOfView + (targetFOV - Camera.FieldOfView) * fovAlpha

    local targetOffset = isSliding and -1.8 or 0
    camHeightOffset = camHeightOffset + (targetOffset - camHeightOffset) * (1 - math.exp(-15 * dt))

    local targetCFrame = Camera.CFrame
    local finalPosition = targetCFrame.Position + Vector3.new(0, camHeightOffset, 0)

    if Config.SmoothCam then
        local speed = Config.CamSmoothness * 60
        local alpha = 1 - math.exp(-speed * dt)
        smoothRot = smoothRot:Lerp(targetCFrame.Rotation, alpha)
        Camera.CFrame = CFrame.new(finalPosition) * smoothRot
    else
        smoothRot = targetCFrame.Rotation
        Camera.CFrame = CFrame.new(finalPosition) * targetCFrame.Rotation
    end

    UpdateViewmodel(dt)
end)
