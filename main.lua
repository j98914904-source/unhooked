--!nonstrict
-- Сервисы
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer
local Camera = Workspace.CurrentCamera

-- ==========================================
-- 0. ВСТРОЕННЫЙ МОДУЛЬ РУК И НОЖЕЙ
-- Обёрнут в функцию: своя область видимости, без require
-- и без риска упереться в лимит 200 локальных переменных.
-- ==========================================
local KnifeViewmodel = (function()
	--[[
		KnifeViewmodel (встроенный модуль, только клиент)

		Процедурная модель рук и ножей от первого лица.

		Руки живут не в Workspace, а в полноэкранном ViewportFrame со своей неподвижной
		камерой. Они не летят по карте вместе с игроком, поэтому не могут отстать
		от камеры на кадр и мерцать на скорости. Сквозь стены они тоже не проходят.

		Пространство вида: +X вправо, +Y вверх, -Z вперёд от камеры.
		Пространство ножа: +Y вдоль клинка, X по толщине, -Z в сторону режущей кромки.
		Пространство кисти: начало координат в центре кулака, рукоять идёт вдоль Y,
		ладонь с внешней стороны (+X у правой руки), запястье в сторону +Z.
		Левая рука строится тем же кодом и зеркалится по X.

		API:
			KnifeViewmodel.Create()
			KnifeViewmodel.Destroy()
			KnifeViewmodel.SetKnife(name)
			KnifeViewmodel.SetSkinColor(color3)
			KnifeViewmodel.Inspect()
			KnifeViewmodel.Slash()
			KnifeViewmodel.SetView(fieldOfView, visible)
			KnifeViewmodel.Update(dt, viewOffset, moveSpeed, mouseDelta, airborne)
	]]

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

	--------------------------------------------------------------------------------
	-- НАСТРОЙКИ
	--------------------------------------------------------------------------------

	local DEFAULT_KNIFE = "Butterfly"
	local DEFAULT_SKIN = Color3.fromRGB(0, 225, 255)

	local ACTION_BLEND = 0.12 -- сек, плавный вход в новое действие из любой позы
	local EQUIP_TIME = 0.45 -- сек, доставание ножа после SetKnife / Create
	local SLASH_CHAIN = 0.6 -- доля удара, после которой можно начать следующий

	local SWAY_POSITION = 0.0032 -- смещение рук на пиксель движения мыши
	local SWAY_ROTATION = 0.22 -- градусов на пиксель
	local SWAY_LIMIT = 45 -- максимум учитываемых пикселей за кадр (при 60 FPS)
	local SWAY_FREQUENCY = 2.6 -- Гц, скорость возврата пружины

	local GROUND_DELAY = 0.12 -- сек на земле, после которых снова включается покачивание шага
	local WALK_SPEED = 16 -- скорость, при которой покачивание равно 100%

	local GUI_NAME = "KnifeViewmodelGui"
	-- Свет на руках и ноже (во ViewportFrame он свой, не от карты)
	local VIEW_AMBIENT = Color3.fromRGB(178, 180, 184)
	local VIEW_LIGHT = Color3.fromRGB(105, 103, 99) -- ярче = больше бликов на перчатках
	local VIEW_LIGHT_DIRECTION = V3(0.4, -0.7, -0.6)

	-- Насколько приглушить цвет неона: 0 = чистый кислотный, 1 = серый
	local NEON_MUTE = 0.5
	local NEON_MUTE_COLOR = Color3.fromRGB(62, 68, 76)

	local TRAIL_LIFETIME = 0.17 -- сек, длина следа за клинком
	local TRAIL_SEGMENTS = 12

	local RIGHT_ELBOW = V3(1.05, -1.45, 0.35)
	local LEFT_ELBOW = V3(-1.05, -1.5, 0.35)

	--------------------------------------------------------------------------------
	-- МАТЕРИАЛЫ
	--------------------------------------------------------------------------------

	-- Перчатки и рукава гладкие: ткань (Fabric) во ViewportFrame выглядит грязными пятнами
	local STYLE = {
		Glove = { Color = Color3.fromRGB(50, 51, 53), Material = Enum.Material.SmoothPlastic },
		GloveDark = { Color = Color3.fromRGB(36, 37, 39), Material = Enum.Material.SmoothPlastic },
		Pad = { Color = Color3.fromRGB(66, 68, 71), Material = Enum.Material.SmoothPlastic },
		PadDark = { Color = Color3.fromRGB(27, 28, 30), Material = Enum.Material.SmoothPlastic },
		Strap = { Color = Color3.fromRGB(24, 24, 26), Material = Enum.Material.SmoothPlastic },
		Sleeve = { Color = Color3.fromRGB(74, 74, 66), Material = Enum.Material.SmoothPlastic },
		SleeveFold = { Color = Color3.fromRGB(60, 60, 54), Material = Enum.Material.SmoothPlastic },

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

	--------------------------------------------------------------------------------
	-- СГЛАЖИВАНИЕ
	--------------------------------------------------------------------------------

	local Ease = {}

	function Ease.Linear(t)
		return t
	end

	function Ease.In(t) -- кубический разгон
		return t * t * t
	end

	function Ease.Out(t) -- кубическое торможение
		local i = 1 - t
		return 1 - i * i * i
	end

	function Ease.InOut(t) -- кубический разгон и торможение
		if t < 0.5 then
			return 4 * t * t * t
		end
		local i = -2 * t + 2
		return 1 - i * i * i / 2
	end

	function Ease.Rise(t) -- баллистический подъём (g = const)
		return 1 - (1 - t) * (1 - t)
	end

	function Ease.Fall(t) -- баллистическое падение (g = const)
		return t * t
	end

	function Ease.Step(t) -- мгновенная смена в конце отрезка
		return if t >= 1 then 1 else 0
	end

	local function lerpValue(a, b, t)
		return a + (b - a) * t
	end

	-- Критически демпфированная пружина, точное решение: не зависит от FPS.
	local function springStep(position, velocity, target, frequency, dt)
		local f = frequency * 2 * math.pi
		local offset = position - target
		local decay = math.exp(-f * dt)
		local newPosition = (offset * (1 + f * dt) + velocity * dt) * decay + target
		local newVelocity = (velocity * (1 - f * dt) - offset * (f * f * dt)) * decay
		return newPosition, newVelocity
	end

	--------------------------------------------------------------------------------
	-- СБОРКА ДЕТАЛЕЙ
	-- joint = { cf = CFrame } : подвижный узел, к которому привязаны детали.
	-- rig   = набор деталей, их узлов и постоянных смещений.
	--------------------------------------------------------------------------------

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

	-- Отражение CFrame относительно плоскости YZ.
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

	-- Цилиндр в Roblox лежит вдоль локальной оси X.
	local function addCylinder(rig, joint, length, diameter, offset, style)
		local part = Instance.new("Part")
		part.Shape = Enum.PartType.Cylinder
		return register(rig, joint, part, V3(length, diameter, diameter), offset, style)
	end

	-- Цилиндр вдоль оси Z узла (фаланги, предплечья).
	local ALONG_Z = CFrame.Angles(0, rad(90), 0)
	local function addTube(rig, joint, length, diameter, center, style)
		return addCylinder(rig, joint, length, diameter, CF(center) * ALONG_Z, style)
	end

	-- Точка профиля ножа: X = в сторону кромки, Y = вдоль клинка.
	local function profile(point)
		return V3(0, point.Y, -point.X)
	end

	-- Произвольный треугольник в плоскости клинка из двух WedgePart.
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

	-- Полоса между двумя ломаными: клинок любой формы.
	local function addStrip(rig, joint, sideA, sideB, thickness, style)
		for i = 1, #sideA - 1 do
			addTriangle(rig, joint, sideA[i], sideA[i + 1], sideB[i], thickness, style)
			addTriangle(rig, joint, sideA[i + 1], sideB[i + 1], sideB[i], thickness, style)
		end
	end

	-- Ломаная линия заданной ширины: гравировка, кромка, долы.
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

	-- Зубья вдоль отрезка a -> b, вершинами в сторону direction.
	local function addTeeth(rig, joint, a, b, count, height, direction, lean, thickness, style)
		local step = (b - a) / count
		for i = 0, count - 1 do
			local base1 = a + step * i
			local base2 = a + step * (i + 0.92)
			local tip = a + step * (i + lean) + direction * height
			addTriangle(rig, joint, base1, tip, base2, thickness, style)
		end
	end

	-- Кольцо в плоскости YZ центра (ось кольца = X).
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

	-- След за клинком. ViewportFrame не рисует Trail, поэтому лента собирается
	-- из тонких неоновых клиньев: по два треугольника на отрезок.
	local function addTrail(rig, joint, fromPoint, toPoint)
		local wedges = {}
		for i = 1, TRAIL_SEGMENTS * 4 do
			local wedge = Instance.new("WedgePart")
			wedge.Name = "SlashTrail"
			wedge.Anchored = true
			wedge.CanCollide = false
			wedge.CanQuery = false
			wedge.CanTouch = false
			wedge.CastShadow = false
			wedge.Material = Enum.Material.Neon
			wedge.Color = DEFAULT_SKIN
			wedge.Transparency = 1
			wedge.Size = V3(0.05, 0.05, 0.05)
			wedge.Parent = rig.model
			wedges[i] = wedge
		end
		rig.trail = {
			joint = joint,
			base = profile(fromPoint),
			tip = profile(toPoint),
			wedges = wedges,
			samples = {},
			shown = 0,
			enabled = false,
		}
	end

	local function placeWedge(wedge, height, depth, position, right, up, back, transparency)
		if height < 0.002 or depth < 0.002 then
			wedge.Transparency = 1
			return
		end
		wedge.Size = V3(0.003, height, depth)
		wedge.CFrame = CFrame.fromMatrix(position, right, up, back)
		wedge.Transparency = transparency
	end

	local function placeTriangle(wedge1, wedge2, a, b, c, transparency)
		local ab, ac, bc = b - a, c - a, c - b
		local abd, acd, bcd = ab:Dot(ab), ac:Dot(ac), bc:Dot(bc)
		if abd > acd and abd > bcd then
			c, a = a, c
		elseif acd > bcd and acd > abd then
			a, b = b, a
		end
		ab, ac, bc = b - a, c - a, c - b
		local normal = ac:Cross(ab)
		if normal.Magnitude < 1e-5 then
			wedge1.Transparency = 1
			wedge2.Transparency = 1
			return
		end
		local right = normal.Unit
		local up = bc:Cross(right).Unit
		local back = bc.Unit
		local height = math.abs(ab:Dot(up))
		placeWedge(wedge1, height, math.abs(ab:Dot(back)), (a + b) / 2, right, up, back, transparency)
		placeWedge(wedge2, height, math.abs(ac:Dot(back)), (a + c) / 2, -right, up, -back, transparency)
	end

	local function clearTrail(trail)
		trail.enabled = false
		table.clear(trail.samples)
		for _, wedge in ipairs(trail.wedges) do
			wedge.Transparency = 1
		end
		trail.shown = 0
	end

	local function updateTrail(trail, dt)
		local samples = trail.samples
		for i = #samples, 1, -1 do
			samples[i].age += dt
			if samples[i].age > TRAIL_LIFETIME then
				table.remove(samples, i)
			end
		end
		if trail.enabled then
			local cf = trail.joint.cf
			local head = { age = 0, base = cf * trail.base, tip = cf * trail.tip }
			-- Последняя точка едет за клинком, новая добавляется не чаще 1/60 с
			if #samples >= 2 and samples[#samples - 1].age < 1 / 61 then
				samples[#samples] = head
			else
				table.insert(samples, head)
				if #samples > TRAIL_SEGMENTS + 1 then
					table.remove(samples, 1)
				end
			end
		end

		local used = math.max(#samples - 1, 0)
		for i = 1, used do
			local old, new = samples[i], samples[i + 1]
			local transparency = lerpValue(0.6, 1, clamp(old.age / TRAIL_LIFETIME, 0, 1))
			local k = (i - 1) * 4
			placeTriangle(trail.wedges[k + 1], trail.wedges[k + 2], old.base, old.tip, new.base, transparency)
			placeTriangle(trail.wedges[k + 3], trail.wedges[k + 4], new.base, new.tip, old.tip, transparency)
		end
		for i = used * 4 + 1, trail.shown * 4 do
			trail.wedges[i].Transparency = 1
		end
		trail.shown = used
	end

	--------------------------------------------------------------------------------
	-- РУКИ
	--------------------------------------------------------------------------------

	local PHALANX = { 0.25, 0.15, 0.1 }
	local FINGER_CLOSED = { rad(88), rad(88), rad(34) }
	local FINGER_OPEN = { rad(10), rad(14), rad(10) }

	-- y = положение пальца на ладони, splay = разведение в раскрытой кисти.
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

		-- Ладонь
		addBlock(rig, palm, V3(0.1, 0.37, 0.33), CF(0.13, 0, 0.03), STYLE.Glove)
		addCylinder(rig, palm, 0.33, 0.1, CF(0.13, 0.185, 0.03) * ALONG_Z, STYLE.Glove)
		addCylinder(rig, palm, 0.33, 0.1, CF(0.13, -0.185, 0.03) * ALONG_Z, STYLE.Glove)
		addBlock(rig, palm, V3(0.02, 0.3, 0.24), CF(0.077, -0.01, 0.03), STYLE.GloveDark)
		addBall(rig, palm, 0.17, V3(0.09, 0.11, 0.15), STYLE.Glove)

		-- Тыльная сторона: пластина, рёбра, швы
		addBlock(rig, palm, V3(0.03, 0.27, 0.19), CF(0.19, 0, 0.05), STYLE.Pad)
		addBlock(rig, palm, V3(0.034, 0.2, 0.03), CF(0.193, 0, 0.0), STYLE.PadDark)
		addBlock(rig, palm, V3(0.034, 0.2, 0.03), CF(0.193, 0, 0.055), STYLE.PadDark)
		addBlock(rig, palm, V3(0.034, 0.2, 0.03), CF(0.193, 0, 0.11), STYLE.PadDark)

		-- Планка над костяшками
		addBlock(rig, palm, V3(0.05, 0.4, 0.055), CF(0.185, 0, -0.1) * CFrame.Angles(0, rad(24), 0), STYLE.PadDark)

		-- Запястье и ремешок
		addBall(rig, palm, 0.24, WRIST, STYLE.GloveDark)

		-- Пальцы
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

		-- Большой палец
		addBall(rig, hand.thumb[1], 0.125, ZERO, STYLE.Glove)
		addTube(rig, hand.thumb[1], THUMB_LENGTH[1], 0.11, V3(0, 0, -THUMB_LENGTH[1] / 2), STYLE.Glove)
		addBall(rig, hand.thumb[2], 0.108, ZERO, STYLE.GloveDark)
		addTube(rig, hand.thumb[2], THUMB_LENGTH[2], 0.098, V3(0, 0, -THUMB_LENGTH[2] / 2), STYLE.Glove)
		addBall(rig, hand.thumb[2], 0.098, V3(0, 0, -THUMB_LENGTH[2]), STYLE.GloveDark)
		addBlock(rig, hand.thumb[2], V3(0.07, 0.022, 0.09), CF(0, 0.044, -0.07), STYLE.Pad)

		-- Предплечье: узел в запястье, -Z смотрит на локоть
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

	-- curls = { указательный, средний, безымянный, мизинец }, 0 = раскрыт, 1 = сжат.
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

		-- Предплечье всегда тянется к локтю за кадром, как при IK.
		local wristLocal = if hand.mirrored then V3(-WRIST.X, WRIST.Y, WRIST.Z) else WRIST
		local wristView = handCFrame * wristLocal
		hand.arm.cf = root * CFrame.lookAt(wristView, elbow)
	end

	--------------------------------------------------------------------------------
	-- НОЖИ
	-- build(rig) возвращает solve(gripCFrame, pose), который расставляет узлы.
	--------------------------------------------------------------------------------

	local Builders = {}

	-- BUTTERFLY -------------------------------------------------------------------

	local BALISONG_PIVOT_Y = 0.36 -- высота шарниров над центром хвата
	local BALISONG_PIVOT_Z = 0.046 -- расстояние шарнира от оси клинка

	local function buildBalisongHandle(rig, joint, outward, hasLatch)
		-- Начало координат в шарнире, рукоять идёт вниз по -Y.
		local top, bottom = 0.035, -0.76
		local length = top - bottom
		local middle = (top + bottom) / 2

		for _, side in ipairs({ -1, 1 }) do
			local x = side * 0.037
			-- Две продольные балки и перемычки: между ними сквозные окна
			addBlock(rig, joint, V3(0.02, length, 0.02), CF(x, middle, 0.032), STYLE.Frame)
			addBlock(rig, joint, V3(0.02, length, 0.02), CF(x, middle, -0.032), STYLE.Frame)
			for i = 0, 6 do
				local y = top - 0.03 - i * (length - 0.06) / 6
				addBlock(rig, joint, V3(0.021, 0.034, 0.05), CF(x, y, 0), STYLE.Frame)
			end
			-- Неоновая вставка вдоль внешней балки
			addBlock(rig, joint, V3(0.006, length * 0.72, 0.007),
				CF(side * 0.0485, middle, outward * 0.032), STYLE.Neon)
			-- Винты шарнира и хвостовика
			addCylinder(rig, joint, 0.014, 0.05, CF(side * 0.051, 0, 0), STYLE.Screw)
			addCylinder(rig, joint, 0.018, 0.022, CF(side * 0.052, 0, 0), STYLE.BlackSteel)
			addCylinder(rig, joint, 0.012, 0.03, CF(side * 0.05, bottom + 0.035, 0), STYLE.Screw)
		end

		-- Проставка в торце, не мешает клинку сложиться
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

		-- Клинок: начало координат между шарнирами
		local spine = { V2(-0.05, 0.05), V2(-0.062, 0.11), V2(-0.062, 0.42), V2(-0.036, 0.57), V2(0.006, 0.715) }
		local edge = { V2(0.05, 0.05), V2(0.066, 0.11), V2(0.066, 0.42), V2(0.054, 0.57), V2(0.008, 0.72) }
		local grind = lerpPoints(spine, edge, 0.6)
		addStrip(rig, blade, spine, grind, 0.032, STYLE.Steel)
		addStrip(rig, blade, grind, edge, 0.017, STYLE.SteelBright)
		addLine(rig, blade, { grind[2], grind[3], grind[4] }, 0.006, 0.038, STYLE.SteelDark)

		-- Хвостовик с шарнирами
		addBlock(rig, blade, V3(0.034, 0.1, 0.13), CF(0, 0.015, 0), STYLE.SteelDark)
		addCylinder(rig, blade, 0.05, 0.03, CF(0, -0.05, 0.02), STYLE.Screw)

		-- Гравировка: одна тонкая осевая линия (выступает с обеих сторон)
		addLine(rig, blade, { V2(-0.022, 0.13), V2(-0.022, 0.48), V2(-0.006, 0.57) }, 0.007, 0.044, STYLE.Neon)

		addTrail(rig, blade, V2(0.05, 0.12), V2(0.008, 0.715))

		return function(grip, pose)
			-- В руке остаётся safe, клинок вращается на нём, bite вращается на клинке.
			safe.cf = grip * CF(0, BALISONG_PIVOT_Y, BALISONG_PIVOT_Z)
			blade.cf = safe.cf * CFrame.Angles(rad(pose.blade), 0, 0) * CF(0, 0, -BALISONG_PIVOT_Z)
			bite.cf = blade.cf * CF(0, 0, -BALISONG_PIVOT_Z) * CFrame.Angles(rad(pose.bite), 0, 0)
		end
	end

	-- KARAMBIT --------------------------------------------------------------------

	function Builders.Karambit(rig)
		local body = newJoint() -- начало координат в центре кольца

		-- Кольцо под указательный палец
		addRing(rig, body, IDENTITY, 0.086, 0.034, 0.056, 18, STYLE.SteelDark)
		addRing(rig, body, IDENTITY, 0.1, 0.008, 0.06, 18, STYLE.Neon)

		-- Рукоять: стальной каркас и накладки
		local backLine = { V2(-0.075, -0.065), V2(-0.175, -0.17), V2(-0.22, -0.31), V2(-0.232, -0.45), V2(-0.225, -0.56) }
		local frontLine = { V2(0.0, -0.09), V2(-0.055, -0.19), V2(-0.088, -0.31), V2(-0.088, -0.43), V2(-0.065, -0.56) }
		addStrip(rig, body, backLine, frontLine, 0.05, STYLE.SteelDark)
		addStrip(rig, body, lerpPoints(backLine, frontLine, 0.12), lerpPoints(backLine, frontLine, 0.88), 0.1, STYLE.Grip)

		-- Рифление накладок и винты
		for i = 0, 5 do
			local t = i / 5
			local y = -0.2 - t * 0.29
			local x = -0.125 - 0.035 * sin(t * math.pi * 0.6)
			addBlock(rig, body, V3(0.108, 0.018, 0.085), CF(0, y, -x) * CFrame.Angles(rad(-14 + t * 14), 0, 0), STYLE.GripRib)
		end
		addCylinder(rig, body, 0.112, 0.034, CF(0, -0.145, 0.095), STYLE.Screw)
		addCylinder(rig, body, 0.112, 0.034, CF(0, -0.53, 0.148), STYLE.Screw)

		-- Изогнутый клинок
		local spine = { V2(-0.225, -0.56), V2(-0.232, -0.68), V2(-0.196, -0.82), V2(-0.115, -0.95), V2(0.0, -1.045), V2(0.115, -1.095), V2(0.235, -1.1) }
		local edge = { V2(-0.065, -0.56), V2(-0.062, -0.66), V2(-0.028, -0.76), V2(0.03, -0.85), V2(0.1, -0.93), V2(0.165, -1.01), V2(0.238, -1.098) }
		local grind = lerpPoints(spine, edge, 0.58)
		addStrip(rig, body, spine, grind, 0.04, STYLE.BlackSteel)
		addStrip(rig, body, grind, edge, 0.02, STYLE.SteelBright)
		addLine(rig, body, grind, 0.007, 0.046, STYLE.Steel)

		-- Светящаяся кромка и гравировка
		addLine(rig, body, edge, 0.013, 0.023, STYLE.Neon)
		addLine(rig, body, { V2(-0.18, -0.62), V2(-0.18, -0.7), V2(-0.148, -0.81), V2(-0.085, -0.91) }, 0.009, 0.052, STYLE.Neon)

		-- Зазубрины на обухе
		addTeeth(rig, body, V2(-0.226, -0.57), V2(-0.232, -0.68), 4, 0.026, V2(-1, 0), 0.75, 0.036, STYLE.SteelDark)
		addTeeth(rig, body, V2(-0.232, -0.68), V2(-0.196, -0.82), 5, 0.026, V2(-0.97, -0.25), 0.75, 0.036, STYLE.SteelDark)

		addTrail(rig, body, V2(-0.03, -0.66), V2(0.238, -1.098))

		return function(grip)
			body.cf = grip
		end
	end

	-- M9 BAYONET ------------------------------------------------------------------

	function Builders.M9Bayonet(rig)
		local body = newJoint() -- начало координат в центре рукояти

		-- Рифлёная рукоять
		addBlock(rig, body, V3(0.1, 0.5, 0.135), CF(0, 0, 0), STYLE.Grip)
		addBlock(rig, body, V3(0.12, 0.5, 0.085), CF(0, 0, 0), STYLE.Grip)
		for i = 0, 10 do
			addBlock(rig, body, V3(0.112, 0.02, 0.15), CF(0, -0.215 + i * 0.043, 0), STYLE.GripRib)
			addBlock(rig, body, V3(0.13, 0.02, 0.09), CF(0, -0.215 + i * 0.043, 0), STYLE.GripRib)
		end
		addBlock(rig, body, V3(0.134, 0.34, 0.012), CF(0, 0, 0), STYLE.Neon)

		-- Навершие с защёлкой
		addBlock(rig, body, V3(0.12, 0.075, 0.165), CF(0, -0.285, 0), STYLE.BlackSteel)
		addBlock(rig, body, V3(0.09, 0.03, 0.12), CF(0, -0.335, 0), STYLE.SteelDark)
		addCylinder(rig, body, 0.136, 0.05, CF(0, -0.285, 0.02), STYLE.Screw)
		addBlock(rig, body, V3(0.07, 0.05, 0.03), CF(0, -0.28, 0.09), STYLE.SteelDark)

		-- Гарда, кольцо под ствол и передний упор
		addBlock(rig, body, V3(0.12, 0.045, 0.24), CF(0, 0.275, 0), STYLE.BlackSteel)
		addBlock(rig, body, V3(0.09, 0.03, 0.2), CF(0, 0.308, 0), STYLE.SteelDark)
		addRing(rig, body, CF(0, 0.275, 0.18) * CFrame.Angles(0, 0, rad(90)), 0.062, 0.026, 0.045, 14, STYLE.BlackSteel)
		addBlock(rig, body, V3(0.1, 0.04, 0.09), CF(0, 0.29, -0.145) * CFrame.Angles(rad(-22), 0, 0), STYLE.BlackSteel)
		addCylinder(rig, body, 0.126, 0.03, CF(0, 0.275, -0.07), STYLE.Screw)

		-- Массивный клинок с «щучьим» скосом
		local spine = { V2(-0.088, 0.32), V2(-0.088, 0.62), V2(-0.088, 0.9), V2(-0.052, 0.98), V2(-0.014, 1.08), V2(0.026, 1.23) }
		local edge = { V2(0.078, 0.32), V2(0.094, 0.62), V2(0.096, 0.9), V2(0.09, 0.99), V2(0.07, 1.1), V2(0.03, 1.232) }
		local grind = lerpPoints(spine, edge, 0.58)
		addStrip(rig, body, spine, grind, 0.05, STYLE.SteelDark)
		addStrip(rig, body, grind, edge, 0.024, STYLE.SteelBright)
		addLine(rig, body, grind, 0.008, 0.053, STYLE.Steel)
		addLine(rig, body, { V2(-0.082, 0.9), V2(-0.047, 0.98), V2(-0.01, 1.08), V2(0.024, 1.2) }, 0.012, 0.03, STYLE.Steel)

		-- Дол с неоновой полосой
		addLine(rig, body, { V2(-0.034, 0.36), V2(-0.034, 0.82) }, 0.036, 0.053, STYLE.BlackSteel)
		addLine(rig, body, { V2(-0.034, 0.38), V2(-0.034, 0.8) }, 0.012, 0.057, STYLE.Neon)

		-- Отверстие кусачек у острия
		addCylinder(rig, body, 0.054, 0.042, CF(0, 0.94, 0.012), STYLE.BlackSteel)
		addCylinder(rig, body, 0.057, 0.018, CF(0, 0.94, 0.012), STYLE.Neon)

		-- Пила на обухе
		addTeeth(rig, body, V2(-0.086, 0.4), V2(-0.086, 0.87), 13, 0.03, V2(-1, 0), 0.25, 0.042, STYLE.Steel)

		addTrail(rig, body, V2(0.08, 0.42), V2(0.03, 1.23))

		return function(grip)
			body.cf = grip
		end
	end

	--------------------------------------------------------------------------------
	-- ПОЗЫ И АНИМАЦИИ
	--
	-- Каналы (углы в градусах):
	--   handPos / handRot   смещение и поворот правой кисти относительно позы покоя
	--   offPos / offRot     то же для левой кисти
	--   knifePos            смещение ножа в пространстве кисти (смена хвата)
	--   knifeRot            поворот ножа относительно кисти вокруг knifePivot
	--   knifePivot          точка вращения в пространстве ножа
	--   knifeFly            полёт ножа в пространстве вида (подбросы)
	--   blade / bite        шарниры бабочки: 0 = раскрыт, 180 = сложен
	--   index / fingers / thumb             сжатие пальцев правой руки, 0..1
	--   elbow               смещение правого локтя в пространстве вида (чтобы запястье не заламывалось)
	--   offFingers / offThumb               сжатие пальцев левой руки, 0..1
	--
	-- Ключ: { время, значение, сглаживание отрезка, ведущего к этому ключу }
	--------------------------------------------------------------------------------

	local NEUTRAL = {
		handPos = ZERO, handRot = ZERO,
		offPos = ZERO, offRot = ZERO,
		knifePos = ZERO, knifeRot = ZERO, knifePivot = ZERO, knifeFly = ZERO,
		blade = 0, bite = 0,
		index = 1, fingers = 1, thumb = 1,
		elbow = ZERO,
		offFingers = 0.55, offThumb = 0.35,
	}

	-- Каналы-углы: при прерывании сводятся к кратчайшему эквиваленту.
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
				knifePos = {
					{ 0, ZERO }, { 0.3, V3(-0.075, 0, 0), "InOut" }, { 1.8, V3(-0.075, 0, 0) }, { 1.98, V3(-0.03, 0, 0), "InOut" }, { 2.8, V3(-0.03, 0, 0) }, { 2.95, ZERO, "InOut" }, { 4, ZERO },
				},
				elbow = {
					{ 0, ZERO }, { 0.35, V3(0.8, 0.5, -1.75), "InOut" }, { 3.45, V3(0.8, 0.5, -1.75) }, { 4, ZERO, "InOut" },
				},
				handPos = {
					{ 0, ZERO },
					{ 0.35, V3(-0.3, 0.12, -0.2), "InOut" },
					{ 0.75, V3(-0.36, 0.06, -0.2), "InOut" },
					{ 1.15, V3(-0.26, 0.14, -0.2), "InOut" },
					{ 1.55, V3(-0.36, 0.08, -0.22), "InOut" },
					{ 1.95, V3(-0.32, -0.06, -0.24), "InOut" }, -- замах перед подбросом
					{ 2.1, V3(-0.32, 0.14, -0.24), "Out" },
					{ 2.6, V3(-0.32, 0.04, -0.24), "InOut" },
					{ 2.8, V3(-0.32, 0.08, -0.24), "Out" },
					{ 2.92, V3(-0.32, -0.04, -0.22), "Out" }, -- гашение удара при ловле
					{ 3.2, V3(-0.28, 0.1, -0.2), "InOut" },
					{ 3.6, V3(-0.24, 0.08, -0.16), "InOut" },
					{ 4, ZERO, "InOut" },
				},
				handRot = {
					{ 0, ZERO },
					{ 0.35, V3(26, 14, -10), "InOut" },
					{ 0.75, V3(18, 20, 2), "InOut" },
					{ 1.15, V3(32, 10, -12), "InOut" },
					{ 1.55, V3(16, 20, 4), "InOut" },
					{ 1.95, V3(18, 16, -4), "InOut" },
					{ 2.1, V3(36, 14, -8), "Out" },
					{ 2.8, V3(26, 14, -10), "InOut" },
					{ 2.92, V3(18, 14, -8), "Out" },
					{ 3.2, V3(28, 16, -10), "InOut" },
					{ 3.6, V3(24, 12, -4), "InOut" },
					{ 4, ZERO, "InOut" },
				},
				-- Фазы: сложить, раскрыть, полусложение, сложить, раскрыть в воздухе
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
					{ 3, ZERO, "Step" },
					{ 4, ZERO },
				},
				knifeRot = {
					{ 0, ZERO },
					{ 2.06, ZERO },
					{ 2.8, V3(-720, 0, 0), "Linear" }, -- два оборота в полёте
					{ 3.02, V3(-720, 0, 0) },
					{ 3.55, V3(-720, 360, 0), "InOut" }, -- прокрутка рукояти в пальцах вокруг своей оси
					{ 4, V3(-720, 360, 0) },
				},
				knifeFly = {
					{ 0, ZERO },
					{ 2.06, ZERO },
					{ 2.43, V3(0, 0.36, 0), "Rise" },
					{ 2.8, ZERO, "Fall" },
					{ 4, ZERO },
				},
				index = {
					{ 0, 1 }, { 0.24, 0, "Out" }, { 0.36, 0 }, { 0.56, 0.3, "InOut" }, { 0.8, 0.3 }, { 0.94, 0, "InOut" }, -- пропускает рукоять
					{ 1.46, 0 }, { 1.62, 0.3, "InOut" }, { 1.84, 0.35 }, { 1.98, 1, "InOut" },
					{ 2.08, 0, "Out" }, { 2.6, 0.12, "InOut" }, { 2.7, 0.12 }, { 2.82, 1, "Out" },
					{ 3, 0.8 }, { 3.5, 0.8 }, { 3.65, 1, "Out" }, { 4, 1 },
				},
				fingers = {
					{ 0, 1 }, { 0.22, -0.2, "Out" }, { 0.34, -0.2 }, { 0.58, 0.32, "InOut" }, { 0.78, 0.32 }, { 0.93, -0.2, "InOut" },
					{ 1.44, -0.2 }, { 1.64, 0.32, "InOut" }, { 1.84, 0.4 }, { 1.98, 1, "InOut" },
					{ 2.08, -0.2, "Out" }, { 2.6, 0.1, "InOut" }, { 2.7, 0.1 }, { 2.84, 1, "Out" },
					{ 3, 0.75, "Out" }, { 3.48, 0.75 }, { 3.65, 1, "Out" }, { 4, 1 },
				},
				thumb = {
					{ 0, 1 }, { 0.3, 0.85, "Out" }, { 1.9, 1, "InOut" },
					{ 2.08, 0, "Out" }, { 2.7, 0 }, { 2.84, 1, "Out" },
					{ 3, 0.8, "Out" }, { 3.5, 0.8 }, { 3.66, 1, "Out" }, { 4, 1 },
				},
				offPos = {
					{ 0, ZERO }, { 0.4, V3(-0.06, -0.12, 0.05), "InOut" }, { 3.5, V3(-0.06, -0.12, 0.05) }, { 4, ZERO, "InOut" },
				},
				offFingers = { { 0, 0.55 }, { 0.5, 0.85, "InOut" }, { 3.4, 0.85 }, { 4, 0.55, "InOut" } },
			},
		},

		slashes = {
			{ -- прямой: справа налево
				duration = 0.46, trail = { 0.09, 0.27 },
				tracks = {
					handPos = { { 0, ZERO }, { 0.1, V3(0.3, 0.26, 0.12), "Out" }, { 0.25, V3(-0.92, 0.02, -0.3), "InOut" }, { 0.3, V3(-0.98, -0.06, -0.2), "Out" }, { 0.46, ZERO, "InOut" } },
					handRot = { { 0, ZERO }, { 0.1, V3(-14, -46, -34), "Out" }, { 0.25, V3(-34, 40, 44), "InOut" }, { 0.3, V3(-32, 50, 50), "Out" }, { 0.46, ZERO, "InOut" } },
					offPos = { { 0, ZERO }, { 0.22, V3(-0.12, -0.16, 0.12), "Out" }, { 0.46, ZERO, "InOut" } },
				},
			},
			{ -- обратный: слева направо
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
		restPos = V3(0.66, -0.24, -1.54),
		restRot = V3(20, 52, -76),
		offRestPos = V3(-0.92, -0.9, -1.3),
		offRestRot = V3(18, -30, -24),
		gripPos = V3(0, 0.15, -0.16), -- кольцо надето на указательный палец

		inspect = {
			duration = 4,
			tracks = {
				elbow = {
					{ 0, ZERO }, { 0.35, V3(0.8, 0.5, -1.75), "InOut" }, { 3.55, V3(0.8, 0.5, -1.75) }, { 4, ZERO, "InOut" },
				},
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
					{ 0.35, V3(-16, 2, 54), "InOut" },
					{ 0.85, V3(-10, 6, 46), "InOut" },
					{ 1.3, V3(-18, -2, 62), "InOut" },
					{ 2.1, V3(-10, 8, 48), "InOut" },
					{ 2.6, V3(-22, -8, 70), "InOut" },
					{ 2.95, V3(-20, 10, 78), "InOut" },
					{ 3.2, V3(-14, 2, 52), "InOut" },
					{ 3.55, V3(-12, 2, 46), "InOut" },
					{ 4, ZERO, "InOut" },
				},
				knifeRot = {
					{ 0, ZERO },
					{ 0.3, V3(-28, 0, 0), "InOut" }, -- замах
					{ 1.25, V3(1080, 0, 0), "InOut" }, -- три оборота вперёд
					{ 1.35, V3(1096, 0, 0), "Out" },
					{ 2.12, V3(360, 0, 0), "InOut" }, -- два оборота назад
					{ 2.2, V3(360, 0, 0) },
					{ 2.58, V3(900, 0, 0), "Linear" }, -- подброс и переход в обратный хват
					{ 2.98, V3(900, 0, 0) },
					{ 3.3, V3(1440, 0, 0), "Linear" }, -- возврат на палец
					{ 3.62, V3(1800, 0, 0), "Out" }, -- докрутка
					{ 4, V3(1800, 0, 0) },
				},
				knifePos = {
					{ 0, ZERO },
					{ 0.24, V3(-0.07, 0, 0), "InOut" }, -- отводим от ладони, чтобы клинок не резал запястье
					{ 2.2, V3(-0.07, 0, 0) },
					{ 2.58, V3(0, -0.43, 0.3), "InOut" }, -- кольцо у мизинца, клинок вверх
					{ 2.94, V3(0, -0.43, 0.3) },
					{ 3.02, V3(-0.07, -0.41, 0.28), "Out" },
					{ 3.3, V3(-0.07, 0, 0), "InOut" },
					{ 3.55, V3(-0.07, 0, 0) },
					{ 3.68, ZERO, "InOut" },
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
			{ -- прямой: цепляющий рез справа налево
				duration = 0.42, trail = { 0.08, 0.25 },
				tracks = {
					handPos = { { 0, ZERO }, { 0.09, V3(0.36, 0.24, 0.1), "Out" }, { 0.23, V3(-0.78, 0.1, -0.35), "InOut" }, { 0.28, V3(-0.86, 0.02, -0.25), "Out" }, { 0.42, ZERO, "InOut" } },
					handRot = { { 0, ZERO }, { 0.09, V3(-6, -50, -16), "Out" }, { 0.23, V3(6, 40, -10), "InOut" }, { 0.28, V3(4, 48, -6), "Out" }, { 0.42, ZERO, "InOut" } },
					offPos = { { 0, ZERO }, { 0.2, V3(-0.12, -0.16, 0.12), "Out" }, { 0.42, ZERO, "InOut" } },
				},
			},
			{ -- обратный: диагональ снизу слева вверх направо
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
				knifePos = {
					{ 0, ZERO }, { 0.55, ZERO }, { 0.66, V3(-0.09, 0, 0), "Out" }, { 1.24, V3(-0.09, 0, 0) }, { 1.38, ZERO, "InOut" },
					{ 2.12, ZERO }, { 2.23, V3(-0.09, 0, 0), "Out" }, { 2.74, V3(-0.09, 0, 0) }, { 2.88, ZERO, "InOut" }, { 4.8, ZERO },
				},
				elbow = {
					{ 0, ZERO }, { 0.38, V3(0.8, 0.5, -1.75), "InOut" }, { 4.35, V3(0.8, 0.5, -1.75) }, { 4.8, ZERO, "InOut" },
				},
				handPos = {
					{ 0, ZERO },
					{ 0.38, V3(-0.36, 0.06, -0.35), "InOut" },
					{ 0.55, V3(-0.36, -0.1, -0.35), "InOut" }, -- замах
					{ 0.68, V3(-0.36, 0.12, -0.35), "Out" },
					{ 1.25, V3(-0.36, 0.04, -0.35), "InOut" },
					{ 1.42, V3(-0.36, -0.08, -0.33), "Out" }, -- поймал за клинок
					{ 1.95, V3(-0.38, 0.06, -0.32), "InOut" },
					{ 2.12, V3(-0.36, -0.1, -0.35), "InOut" },
					{ 2.24, V3(-0.36, 0.12, -0.35), "Out" },
					{ 2.75, V3(-0.36, 0.02, -0.35), "InOut" },
					{ 2.9, V3(-0.36, -0.1, -0.33), "Out" }, -- поймал за рукоять
					{ 3.3, V3(-0.4, 0.06, -0.2), "InOut" }, -- первая сторона
					{ 3.6, V3(-0.41, 0.08, -0.2), "InOut" },
					{ 4.0, V3(-0.4, 0.05, -0.2), "InOut" }, -- вторая сторона
					{ 4.35, V3(-0.39, 0.07, -0.2), "InOut" },
					{ 4.8, ZERO, "InOut" },
				},
				handRot = {
					{ 0, ZERO },
					{ 0.38, V3(28, 16, -12), "InOut" },
					{ 0.55, V3(16, 16, -10), "InOut" },
					{ 0.68, V3(36, 16, -14), "Out" },
					{ 1.25, V3(28, 16, -12), "InOut" },
					{ 1.42, V3(20, 16, -8), "Out" },
					{ 1.95, V3(30, 10, 4), "InOut" },
					{ 2.12, V3(18, 16, -10), "InOut" },
					{ 2.24, V3(36, 16, -14), "Out" },
					{ 2.75, V3(28, 16, -12), "InOut" },
					{ 2.9, V3(18, 16, -8), "Out" },
					{ 3.3, V3(26, 24, 8), "InOut" },
					{ 3.6, V3(28, 20, 12), "InOut" },
					{ 4.0, V3(30, 16, -6), "InOut" },
					{ 4.35, V3(28, 20, -10), "InOut" },
					{ 4.8, ZERO, "InOut" },
				},
				-- Нечётное число полуоборотов вокруг этой точки приводит в ладонь клинок
				knifePivot = { { 0, V3(0, 0.32, 0) }, { 4.8, V3(0, 0.32, 0) } },
				knifeRot = {
					{ 0, ZERO },
					{ 0.64, ZERO },
					{ 1.34, V3(-540, 0, 0), "Linear" },
					{ 2.2, V3(-540, 0, 0) },
					{ 2.84, V3(-1080, 0, 0), "Linear" },
					{ 3.6, V3(-1080, 0, 0) },
					{ 3.9, V3(-1080, 180, 0), "InOut" }, -- перекат рукояти в пальцах: вторая сторона
					{ 4.3, V3(-1080, 180, 0) },
					{ 4.6, V3(-1080, 360, 0), "InOut" },
					{ 4.8, V3(-1080, 360, 0) },
				},
				knifeFly = {
					{ 0, ZERO },
					{ 0.64, ZERO },
					{ 0.99, V3(0, 0.52, 0), "Rise" },
					{ 1.34, ZERO, "Fall" },
					{ 2.2, ZERO },
					{ 2.52, V3(0, 0.46, 0), "Rise" },
					{ 2.84, ZERO, "Fall" },
					{ 4.8, ZERO },
				},
				index = {
					{ 0, 1 }, { 0.58, 1 }, { 0.68, 0.05, "Out" }, { 1.22, 0.1 }, { 1.37, 0.94, "Out" },
					{ 2.14, 0.94 }, { 2.24, 0.05, "Out" }, { 2.72, 0.1 }, { 2.87, 1, "Out" }, { 3.55, 1 },
					{ 3.68, 0.8, "InOut" }, { 3.84, 0.8 }, { 3.96, 1, "InOut" }, { 4.26, 1 }, { 4.38, 0.8, "InOut" }, { 4.52, 0.8 }, { 4.66, 1, "InOut" }, { 4.8, 1 },
				},
				fingers = {
					{ 0, 1 }, { 0.58, 1 }, { 0.7, 0, "Out" }, { 1.24, 0.05 }, { 1.39, 0.9, "Out" },
					{ 2.14, 0.9 }, { 2.26, 0, "Out" }, { 2.74, 0.05 }, { 2.89, 1, "Out" }, { 3.55, 1 },
					{ 3.68, 0.75, "InOut" }, { 3.84, 0.75 }, { 3.96, 1, "InOut" }, { 4.26, 1 }, { 4.38, 0.75, "InOut" }, { 4.52, 0.75 }, { 4.66, 1, "InOut" }, { 4.8, 1 },
				},
				thumb = {
					{ 0, 1 }, { 0.58, 1 }, { 0.68, 0, "Out" }, { 1.24, 0 }, { 1.39, 0.9, "Out" },
					{ 2.14, 0.9 }, { 2.24, 0, "Out" }, { 2.74, 0 }, { 2.89, 1, "Out" }, { 3.55, 1 },
					{ 3.68, 0.75, "InOut" }, { 3.84, 0.75 }, { 3.96, 1, "InOut" }, { 4.26, 1 }, { 4.38, 0.75, "InOut" }, { 4.52, 0.75 }, { 4.66, 1, "InOut" }, { 4.8, 1 },
				},
				offPos = {
					{ 0, ZERO }, { 0.45, V3(-0.06, -0.14, 0.05), "InOut" }, { 4.3, V3(-0.06, -0.14, 0.05) }, { 4.8, ZERO, "InOut" },
				},
				offFingers = { { 0, 0.55 }, { 0.5, 0.2, "InOut" }, { 2.9, 0.2 }, { 3.2, 0.8, "InOut" }, { 4.3, 0.8 }, { 4.8, 0.55, "InOut" } },
			},
		},

		slashes = {
			{ -- прямой: тяжёлый рубящий сверху справа
				duration = 0.54, trail = { 0.12, 0.32 },
				tracks = {
					handPos = { { 0, ZERO }, { 0.13, V3(0.24, 0.42, 0.14), "Out" }, { 0.3, V3(-0.86, -0.06, -0.3), "InOut" }, { 0.36, V3(-0.92, -0.16, -0.18), "Out" }, { 0.54, ZERO, "InOut" } },
					handRot = { { 0, ZERO }, { 0.13, V3(6, -44, -30), "Out" }, { 0.3, V3(-38, 38, 40), "InOut" }, { 0.36, V3(-42, 46, 46), "Out" }, { 0.54, ZERO, "InOut" } },
					offPos = { { 0, ZERO }, { 0.26, V3(-0.12, -0.18, 0.14), "Out" }, { 0.54, ZERO, "InOut" } },
				},
			},
			{ -- обратный: горизонтальный слева направо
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

	--------------------------------------------------------------------------------
	-- СОСТОЯНИЕ
	--------------------------------------------------------------------------------

	local currentKnife = DEFAULT_KNIFE
	local skinColor = DEFAULT_SKIN
	local state = nil -- таблица появляется в Create и исчезает в Destroy

	local function applySkin(rig)
		local color = skinColor:Lerp(NEON_MUTE_COLOR, NEON_MUTE)
		for _, part in ipairs(rig.neon) do
			part.Color = color
		end
		if rig.trail then
			for _, wedge in ipairs(rig.trail.wedges) do
				wedge.Color = color
			end
		end
	end

	local function setTrail(enabled)
		local trail = state.knife.rig.trail
		if enabled and not trail.enabled then
			table.clear(trail.samples) -- новый удар: не соединяем его со старым следом
		end
		trail.enabled = enabled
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

	-- Общие массивы для расстановки: руки + активный нож.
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
		-- Запоминаем текущую позу, чтобы новое действие началось без рывка.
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

	-- Инерция мыши, шаг, дыхание, доставание ножа: общий сдвиг обеих рук.
	local function updateMotion(dt, moveSpeed, mouseDelta, airborne)
		-- Приводим пиксели за кадр к 60 FPS, чтобы инерция не зависела от частоты кадров.
		local frameScale = 1 / (dt * 60)
		local mouseX = clamp(mouseDelta.X * frameScale, -SWAY_LIMIT, SWAY_LIMIT)
		local mouseY = clamp(mouseDelta.Y * frameScale, -SWAY_LIMIT, SWAY_LIMIT)
		state.sway, state.swayVelocity = springStep(
			state.sway, state.swayVelocity, V3(mouseX, mouseY, 0), SWAY_FREQUENCY, dt)
		local sway = state.sway

		state.speed = lerpValue(state.speed, math.max(moveSpeed, 0), 1 - math.exp(-9 * dt))
		-- В воздухе шага нет. Касание земли при баннихопе длится 1-2 кадра,
		-- поэтому шаг возвращаем только после GROUND_DELAY непрерывно на земле.
		state.groundTime = if airborne then 0 else state.groundTime + dt
		local stepTarget = if state.groundTime >= GROUND_DELAY then 1 else 0
		state.stepWeight = lerpValue(state.stepWeight, stepTarget, 1 - math.exp(-10 * dt))
		local weight = clamp(state.speed / WALK_SPEED, 0, 1.5) * state.stepWeight
		state.stride = (state.stride + dt * (4 + 6 * weight) * math.min(weight * 4, 1)) % (math.pi * 2)
		state.clock += dt

		-- Во время осмотра качаем слабее, чтобы трюк читался.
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

		-- Вращение вокруг точки перед камерой, а не вокруг самой камеры.
		local pivot = CF(0, -0.4, -1.3)
		return CF(position) * pivot * rotation * pivot:Inverse() * equip
	end

	local function toOrientation(degrees)
		return CFrame.fromOrientation(rad(degrees.X), rad(degrees.Y), rad(degrees.Z))
	end

	local rightCurls = { 1, 1, 1, 1 }
	local leftCurls = { 1, 1, 1, 1 }

	--------------------------------------------------------------------------------
	-- API
	--------------------------------------------------------------------------------

	function KnifeViewmodel.Create()
		KnifeViewmodel.Destroy()

		local gui = Instance.new("ScreenGui")
		gui.Name = GUI_NAME
		gui.ResetOnSpawn = false
		gui.IgnoreGuiInset = true
		gui.DisplayOrder = -100 -- под меню и остальным интерфейсом

		local viewport = Instance.new("ViewportFrame")
		viewport.Name = "View"
		viewport.Size = UDim2.fromScale(1, 1)
		viewport.BackgroundTransparency = 1
		viewport.BorderSizePixel = 0
		viewport.Active = false
		viewport.Ambient = VIEW_AMBIENT
		viewport.LightColor = VIEW_LIGHT
		viewport.LightDirection = VIEW_LIGHT_DIRECTION

		-- Неподвижная камера: смотрит вдоль -Z из начала координат
		local viewCamera = Instance.new("Camera")
		viewCamera.CFrame = IDENTITY
		viewCamera.FieldOfView = 70
		viewCamera.Parent = viewport
		viewport.CurrentCamera = viewCamera
		viewport.Parent = gui

		local model = Instance.new("Model")
		model.Name = "KnifeViewmodel"

		local hands = newRig("Hands")
		state = {
			gui = gui,
			viewCamera = viewCamera,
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
			groundTime = 1,
			stepWeight = 1,
			clock = 0,
			bobScale = 1,
			equip = 0,
		}
		resetAction()
		hands.model.Parent = model

		KnifeViewmodel.SetKnife(currentKnife)

		-- Сразу расставляем детали, чтобы они не мелькнули в (0, 0, 0).
		model.Parent = viewport
		KnifeViewmodel.Update(1 / 60, IDENTITY, 0, Vector2.zero)
		gui.Parent = LocalPlayer:WaitForChild("PlayerGui")
	end

	function KnifeViewmodel.Destroy()
		if not state then
			return
		end
		for _, knife in pairs(state.knives) do
			knife.rig.model:Destroy()
		end
		state.gui:Destroy()
		state = nil
	end

	function KnifeViewmodel.SetKnife(name)
		if not KNIVES[name] then
			warn(("[KnifeViewmodel] Неизвестный нож: %s"):format(tostring(name)))
			return
		end
		currentKnife = name
		if not state then
			return -- применится при Create
		end

		local knife = getKnife(name)
		if state.knife == knife then
			return
		end
		if state.knife then
			clearTrail(state.knife.rig.trail)
			state.knife.rig.model.Parent = nil
		end

		state.knife = knife
		resetAction()
		samplePose(nil, 0, state.pose)
		state.equip = 0
		rebuildBatch() -- в мир нож попадёт в ближайшем Update, уже на своём месте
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

	function KnifeViewmodel.SetView(fieldOfView, visible)
		if not state then
			return
		end
		state.viewCamera.FieldOfView = fieldOfView
		state.gui.Enabled = visible
	end

	-- viewOffset: сдвиг рук относительно камеры, а не положение камеры в мире
	function KnifeViewmodel.Update(dt, viewOffset, moveSpeed, mouseDelta, airborne)
		if not state then
			return
		end
		dt = clamp(dt or 1 / 60, 1 / 1000, 0.1)

		local pose = updateAction(dt)
		local motion = updateMotion(dt, moveSpeed or 0, mouseDelta or Vector2.zero, airborne == true)
		local root = (viewOffset or IDENTITY) * motion
		local config = state.knife.config

		-- Кисти
		local rightHand = CF(config.restPos + pose.handPos) * toOrientation(config.restRot + pose.handRot)
		local leftHand = CF(config.offRestPos + pose.offPos) * toOrientation(config.offRestRot + pose.offRot)

		-- Пальцы закрываются волной от среднего к мизинцу
		rightCurls[1] = pose.index
		leftCurls[1] = clamp(pose.offFingers - 0.08, 0, 1)
		for i = 2, 4 do
			local lag = (i - 2) * 0.07
			-- Ниже 0 пальцы выпрямляются полностью и пропускают рукоять
			rightCurls[i] = clamp(pose.fingers + math.max(sin(pose.fingers * math.pi), 0) * lag, -0.3, 1)
			leftCurls[i] = clamp(pose.offFingers + lag, 0, 1)
		end
		solveHand(state.right, root, rightHand, rightCurls, pose.thumb, RIGHT_ELBOW + pose.elbow)
		solveHand(state.left, root, leftHand, leftCurls, pose.offThumb, LEFT_ELBOW)

		-- Нож: полёт в пространстве вида, хват и вращение в пространстве кисти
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
		end

		-- Пишем CFrame напрямую: для деталей во ViewportFrame это надёжно вызывает перерисовку
		local parts, joints, offsets = state.parts, state.joints, state.offsets
		for i, part in ipairs(parts) do
			part.CFrame = joints[i].cf * offsets[i]
		end
		updateTrail(knifeRig.trail, dt)
	end

	return KnifeViewmodel
end)()

-- ==========================================
-- 1. ПОЛНАЯ ОЧИСТКА ПРЕДЫДУЩЕЙ ВЕРСИИ СКРИПТА
-- ==========================================
-- Очистка прошлого запуска хранится в _G: он общий для всех LocalScript клиента.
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
    pcall(function()
        RunService:UnbindFromRenderStep("SmoothSourceViewmodel")
    end)

    -- Руки и нож текущего запуска
    KnifeViewmodel.Destroy()
    -- Модель, оставшаяся от запуска, о котором этот скрипт уже не знает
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
        for _, name in ipairs({"SourceMovementMenu", "SourceMovementModern", "KnifeViewmodelGui"}) do
            local old = pg:FindFirstChild(name)
            if old then
                old:Destroy()
            end
        end
    end
end

Cleanup()
_G.SourceMoveCleanup = Cleanup

-- ==========================================
-- 2. НАСТРОЙКИ (CONFIG)
-- ==========================================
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
    KnifeFovCompensation = true -- держит размер рук на экране при широком FOV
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

-- ==========================================
-- 3. ОБНОВЛЕННЫЙ ИНТЕРФЕЙС (MODERN DARK UI)
-- ==========================================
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
Title.Text = "SOURCE ENGINE"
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

-- Селектор: ряд кнопок, активна всегда одна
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

-- Выбор цвета: образцы с обводкой у активного и названием справа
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
        -- Модель и цвет, выбранные при выключенном ноже, применятся здесь
        KnifeViewmodel.Create()
    else
        KnifeViewmodel.Destroy()
    end
end

-- Наполнение меню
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

-- Невидимая Modal-кнопка: пока меню открыто, курсор свободен и от первого лица
local CursorUnlock = Instance.new("TextButton")
CursorUnlock.Name = "CursorUnlock"
CursorUnlock.Size = UDim2.new(0, 1, 0, 1)
CursorUnlock.BackgroundTransparency = 1
CursorUnlock.Text = ""
CursorUnlock.Modal = true
CursorUnlock.Parent = MainFrame

-- Стартовое состояние ножа
KnifeViewmodel.SetKnife(Config.KnifeModel)
for _, preset in ipairs(KNIFE_COLORS) do
    if preset.Id == Config.KnifeColor then
        KnifeViewmodel.SetSkinColor(preset.Color)
    end
end
SetKnifeEnabled(Config.KnifeEnabled)

-- Управление ножом
table.insert(connections, UserInputService.InputBegan:Connect(function(input, gameProcessed)
    if gameProcessed or not Config.KnifeEnabled then
        return
    end
    if input.KeyCode == Enum.KeyCode.F then
        KnifeViewmodel.Inspect()
    elseif input.UserInputType == Enum.UserInputType.MouseButton1
        and UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter
        and not Config.MenuOpen then
        -- MenuOpen проверяем отдельно: Modal освобождает курсор,
        -- но MouseBehavior при этом может оставаться LockCenter
        KnifeViewmodel.Slash()
    end
end))

-- Открытие/закрытие меню на Insert
table.insert(connections, UserInputService.InputBegan:Connect(function(input, gameProcessed)
    if not gameProcessed and input.KeyCode == Enum.KeyCode.Insert then
        Config.MenuOpen = not Config.MenuOpen
        MainFrame.Visible = Config.MenuOpen
    end
end))

-- ==========================================
-- 4. ФИЗИКА ДВИЖЕНИЯ (BHOP + STRAFE + LINEARVELOCITY SLIDE)
-- ==========================================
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
            -- Slide Jump: передаем скорость подката в баннихоп и отключаем LinearVelocity
            currentSpeed = math.min(Config.MaxSpeed, slideSpeed)
            StopSlide()
            if isGrounded and holdingSpace then
                hum:ChangeState(Enum.HumanoidStateType.Jumping)
                root.AssemblyLinearVelocity = Vector3.new(slideDirection.X * currentSpeed, root.AssemblyLinearVelocity.Y, slideDirection.Z * currentSpeed)
            end
        else
            -- Легкое подруливание в слайде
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

-- ==========================================
-- 5. ПЛАВНАЯ КАМЕРА + ОПУСКАНИЕ ПРИ СЛАЙДЕ + VIEWMODEL
-- ==========================================
local smoothRot = Camera.CFrame.Rotation

-- Позы рук настроены под FOV 70. При более широком угле придвигаем их к камере,
-- чтобы на экране они сохраняли прежний размер и место.
local VIEWMODEL_DEPTH = 1.45
local VIEWMODEL_TAN = math.tan(math.rad(35))

local function UpdateViewmodel(dt)
    if not Config.KnifeEnabled then
        return
    end

    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    local airborne = hum ~= nil and hum.FloorMaterial == Enum.Material.Air
    -- Баннихоп: на земле с зажатым Space персонаж уже прыгает, это не шаг.
    -- В подкате ноги тоже не шагают.
    if isSliding or (Config.BhopEnabled and UserInputService:IsKeyDown(Enum.KeyCode.Space)) then
        airborne = true
    end
    local horizSpeed = 0
    if root then
        local velocity = root.AssemblyLinearVelocity
        horizSpeed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
    end

    -- В третьем лице руки от первого лица не показываем.
    -- Опускание камеры в подкате вычитаем: оно не должно считаться отдалением.
    local eye = Camera.CFrame.Position - Vector3.new(0, camHeightOffset, 0)
    local firstPerson = (eye - Camera.Focus.Position).Magnitude < 2

    local viewOffset = CFrame.identity
    if Config.KnifeFovCompensation then
        local ratio = VIEWMODEL_TAN / math.tan(math.rad(Camera.FieldOfView) / 2)
        viewOffset = CFrame.new(0, 0, VIEWMODEL_DEPTH * (1 - math.clamp(ratio, 0.5, 1)))
    end

    KnifeViewmodel.SetView(Camera.FieldOfView, firstPerson)
    KnifeViewmodel.Update(dt, viewOffset, horizSpeed, UserInputService:GetMouseDelta(), airborne)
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
end)

-- Руки обновляем последними в кадре, когда FieldOfView камеры уже окончательный.
RunService:BindToRenderStep("SmoothSourceViewmodel", Enum.RenderPriority.Last.Value, function(dt)
    Camera = Workspace.CurrentCamera
    if Camera then
        UpdateViewmodel(dt)
    end
end)
