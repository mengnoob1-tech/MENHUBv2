--[[
    MENG HUB Mini UI v1.2
    Dark theme + Neon Purple glow | Draggable | Mobile + PC
    Loads Farm.lua / MiningBot.lua from GitHub (never both at once).

    Hotkey (PC): RightShift  -> toggle Mini UI
    API: getgenv().MengHubMini.Open() / .Close() / .Destroy()
]]

--// =====================================================================
--// CONFIG  (edit only this block)
--// =====================================================================
local CONFIG = {
	Name = "MENG HUB",
	Version = "v1.2",

	-- Put your real GitHub RAW urls here
	Scripts = {
		Farm = {
			Label = "FARM",
			Icon = "🌾",
			FileName = "ALex-HUB.lua",
			Url = "https://raw.githubusercontent.com/mengnoob1-tech/Alex-HUB/main/ALex-HUB.lua",
		},
		Mining = {
			Label = "MINING",
			Icon = "⛏️",
			FileName = "Miningbot.lua",
			Url = "https://raw.githubusercontent.com/mengnoob1-tech/Alex-HUB/main/Miningbot.lua",
		},
	},
	Order = { "Farm", "Mining" },

	AutoCloseOnSuccess = true, -- close Mini UI after a successful load
	AutoCloseDelay = 1.2, -- seconds before auto close
	CloseImmediatelyOnClick = true, -- true = hide Mini UI the moment FARM/MINING is pressed
	ShowFloatingIcon = false, -- false = no floating icon when closed (reopen with ToggleKey)
	RequestTimeout = 15, -- seconds to wait for GitHub
	StartupCheck = 0.6, -- seconds to watch the script for instant errors
	ToggleKey = Enum.KeyCode.RightShift,
}

--// =====================================================================
--// Services
--// =====================================================================
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer

--// =====================================================================
--// Theme
--// =====================================================================
local C = {
	BG = Color3.fromRGB(16, 11, 28),
	BG2 = Color3.fromRGB(10, 7, 20),
	Panel = Color3.fromRGB(30, 21, 52),
	PanelHover = Color3.fromRGB(44, 30, 76),
	Purple = Color3.fromRGB(168, 85, 247),
	Neon = Color3.fromRGB(192, 132, 252),
	Deep = Color3.fromRGB(109, 40, 217),
	Text = Color3.fromRGB(244, 238, 255),
	Sub = Color3.fromRGB(150, 138, 178),
	Green = Color3.fromRGB(74, 222, 128),
	Red = Color3.fromRGB(248, 113, 113),
}

local WIDTH, FULL_H, HEADER_H = 300, 236, 46

--// =====================================================================
--// Environment / cleanup of any previous instance
--// =====================================================================
local env = (type(getgenv) == "function" and getgenv()) or _G

if env.MengHubMini and type(env.MengHubMini.Destroy) == "function" then
	pcall(env.MengHubMini.Destroy)
end

local State = {
	Open = false,
	Minimized = false,
	Busy = false,
	LoadedKey = nil,
	Destroyed = false,
	Spinning = nil, -- key of button currently showing spinner
	AnimToken = 0,
	ToastToken = 0,
	Scale = 1,
}

local Connections = {}
local function track(conn)
	table.insert(Connections, conn)
	return conn
end

--// =====================================================================
--// Helpers
--// =====================================================================
local function new(class, props, children)
	local obj = Instance.new(class)
	local parent
	for k, v in pairs(props or {}) do
		if k == "Parent" then
			parent = v
		else
			obj[k] = v
		end
	end
	for _, child in ipairs(children or {}) do
		child.Parent = obj
	end
	if parent then
		obj.Parent = parent
	end
	return obj
end

local function corner(radius)
	return new("UICorner", { CornerRadius = typeof(radius) == "UDim" and radius or UDim.new(0, radius) })
end

local function tw(obj, time, props, style, dir)
	local tween = TweenService:Create(
		obj,
		TweenInfo.new(time, style or Enum.EasingStyle.Quint, dir or Enum.EasingDirection.Out),
		props
	)
	tween:Play()
	return tween
end

local function parentGui(gui)
	pcall(function()
		if syn and syn.protect_gui then
			syn.protect_gui(gui)
		end
	end)

	local ok = false
	if type(gethui) == "function" then
		ok = pcall(function()
			gui.Parent = gethui()
		end)
	end
	if not ok or not gui.Parent then
		ok = pcall(function()
			gui.Parent = game:GetService("CoreGui")
		end)
	end
	if not ok or not gui.Parent then
		gui.Parent = LocalPlayer:WaitForChild("PlayerGui")
	end
end

--// =====================================================================
--// Build UI
--// =====================================================================
local Gui = new("ScreenGui", {
	Name = "MengHubMini",
	ResetOnSpawn = false,
	IgnoreGuiInset = true,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	DisplayOrder = 1000,
})

-- Window holder (drag target)
local Holder = new("Frame", {
	Name = "Holder",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(WIDTH, FULL_H),
	BackgroundTransparency = 1,
	Visible = false,
	Parent = Gui,
})
local HolderScale = new("UIScale", { Scale = 0.8, Parent = Holder })

-- Neon glow (pulsing outline behind window)
local Glow = new("Frame", {
	Name = "Glow",
	Size = UDim2.fromScale(1, 1),
	BackgroundTransparency = 1,
	Parent = Holder,
}, { corner(18) })
local GlowStroke = new("UIStroke", {
	Color = C.Neon,
	Thickness = 6,
	Transparency = 1,
	ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	Parent = Glow,
})

-- Window
local Window = new("CanvasGroup", {
	Name = "Window",
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = C.BG,
	GroupTransparency = 1,
	BorderSizePixel = 0,
	Parent = Holder,
}, {
	corner(16),
})

-- Background gradient lives in its own frame (a UIGradient directly on a
-- CanvasGroup would tint every child, including all text)
new("Frame", {
	Name = "Bg",
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = Color3.new(1, 1, 1),
	BorderSizePixel = 0,
	ZIndex = 0,
	Parent = Window,
}, {
	new("UIGradient", {
		Color = ColorSequence.new(Color3.fromRGB(34, 22, 62), Color3.fromRGB(16, 11, 30)),
		Rotation = 90,
	}),
})

-- Crisp neon border (above window)
local Border = new("Frame", {
	Name = "Border",
	Size = UDim2.fromScale(1, 1),
	BackgroundTransparency = 1,
	ZIndex = 10,
	Parent = Holder,
}, { corner(16) })
local BorderStroke = new("UIStroke", {
	Color = C.Purple,
	Thickness = 2,
	Transparency = 1,
	ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	Parent = Border,
})

-- Header
local Header = new("Frame", {
	Name = "Header",
	Size = UDim2.new(1, 0, 0, HEADER_H),
	BackgroundTransparency = 1,
	Parent = Window,
})

new("Frame", {
	Name = "Line",
	AnchorPoint = Vector2.new(0, 1),
	Position = UDim2.fromScale(0, 1),
	Size = UDim2.new(1, 0, 0, 1),
	BackgroundColor3 = C.Purple,
	BackgroundTransparency = 0.7,
	BorderSizePixel = 0,
	Parent = Header,
})

-- Logo
local Logo = new("Frame", {
	Name = "Logo",
	AnchorPoint = Vector2.new(0, 0.5),
	Position = UDim2.new(0, 12, 0.5, 0),
	Size = UDim2.fromOffset(30, 30),
	BackgroundColor3 = C.Purple,
	Parent = Header,
}, {
	corner(UDim.new(1, 0)),
	new("UIGradient", {
		Color = ColorSequence.new(C.Neon, C.Deep),
		Rotation = 45,
	}),
	new("UIStroke", {
		Color = C.Neon,
		Thickness = 1.5,
		Transparency = 0.3,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}),
})
new("TextLabel", {
	Size = UDim2.fromScale(1, 1),
	BackgroundTransparency = 1,
	Text = "M",
	Font = Enum.Font.GothamBlack,
	TextSize = 18,
	TextColor3 = Color3.new(1, 1, 1),
	Parent = Logo,
})

new("TextLabel", {
	Name = "Title",
	Position = UDim2.new(0, 52, 0, 6),
	Size = UDim2.new(1, -140, 0, 20),
	BackgroundTransparency = 1,
	Text = CONFIG.Name,
	Font = Enum.Font.GothamBlack,
	TextSize = 16,
	TextColor3 = C.Neon,
	TextXAlignment = Enum.TextXAlignment.Left,
	Parent = Header,
})
new("TextLabel", {
	Name = "Sub",
	Position = UDim2.new(0, 52, 0, 25),
	Size = UDim2.new(1, -140, 0, 14),
	BackgroundTransparency = 1,
	Text = "Mini UI • " .. CONFIG.Version,
	Font = Enum.Font.Gotham,
	TextSize = 11,
	TextColor3 = C.Sub,
	TextXAlignment = Enum.TextXAlignment.Left,
	Parent = Header,
})

local function headerButton(name, text, xOffset, hoverColor)
	local btn = new("TextButton", {
		Name = name,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, xOffset, 0.5, 0),
		Size = UDim2.fromOffset(28, 28),
		BackgroundColor3 = C.Panel,
		AutoButtonColor = false,
		Text = text,
		Font = Enum.Font.GothamBold,
		TextSize = 14,
		TextColor3 = C.Text,
		Parent = Header,
	}, { corner(8) })
	track(btn.MouseEnter:Connect(function()
		tw(btn, 0.15, { BackgroundColor3 = hoverColor })
	end))
	track(btn.MouseLeave:Connect(function()
		tw(btn, 0.15, { BackgroundColor3 = C.Panel })
	end))
	return btn
end

local MinBtn = headerButton("Minimize", "–", -46, C.PanelHover)
local CloseBtn = headerButton("Close", "X", -10, Color3.fromRGB(150, 40, 70))

-- Body
local Body = new("Frame", {
	Name = "Body",
	Position = UDim2.fromOffset(0, HEADER_H),
	Size = UDim2.new(1, 0, 1, -HEADER_H),
	BackgroundTransparency = 1,
	Parent = Window,
})

new("TextLabel", {
	Position = UDim2.fromOffset(16, 8),
	Size = UDim2.new(1, -32, 0, 18),
	BackgroundTransparency = 1,
	Text = "Select a script to load",
	Font = Enum.Font.GothamMedium,
	TextSize = 12,
	TextColor3 = C.Sub,
	TextXAlignment = Enum.TextXAlignment.Left,
	Parent = Body,
})

-- Script buttons
local Buttons = {}

local function makeScriptButton(key, y)
	local def = CONFIG.Scripts[key]
	local baseText = def.Icon .. "  " .. def.Label

	local btn = new("TextButton", {
		Name = key .. "Button",
		Position = UDim2.fromOffset(14, y),
		Size = UDim2.new(1, -28, 0, 50),
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Text = "",
		Parent = Body,
	}, {
		corner(12),
	})

	-- Fill + label are separate so the gradient never tints the text
	new("Frame", {
		Name = "Fill",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		ZIndex = 1,
		Parent = btn,
	}, {
		corner(12),
		new("UIGradient", {
			Color = ColorSequence.new(Color3.fromRGB(78, 48, 134), Color3.fromRGB(46, 30, 82)),
			Rotation = 0,
		}),
	})
	local label = new("TextLabel", {
		Name = "Label",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = baseText,
		Font = Enum.Font.GothamBold,
		TextSize = 16,
		TextColor3 = C.Text,
		ZIndex = 2,
		Parent = btn,
	})
	local stroke = new("UIStroke", {
		Color = C.Purple,
		Thickness = 1.5,
		Transparency = 0.55,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Parent = btn,
	})
	local scale = new("UIScale", { Parent = btn })

	-- Spinner (rotating gradient ring)
	local spinner = new("Frame", {
		Name = "Spinner",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -14, 0.5, 0),
		Size = UDim2.fromOffset(20, 20),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 3,
		Parent = btn,
	}, { corner(UDim.new(1, 0)) })
	local spinStroke = new("UIStroke", {
		Color = C.Neon,
		Thickness = 3,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Parent = spinner,
	})
	local spinGradient = new("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.6, 0.15),
			NumberSequenceKeypoint.new(0.61, 1),
			NumberSequenceKeypoint.new(1, 1),
		}),
		Parent = spinStroke,
	})

	local entry = {
		Button = btn,
		Label = label,
		Stroke = stroke,
		Scale = scale,
		Spinner = spinner,
		SpinGradient = spinGradient,
		BaseText = baseText,
	}
	Buttons[key] = entry

	local function interactive()
		return not State.Busy and not State.LoadedKey and not State.Destroyed
	end

	track(btn.MouseEnter:Connect(function()
		if interactive() then
			tw(stroke, 0.18, { Transparency = 0 })
			tw(scale, 0.18, { Scale = 1.03 })
		end
	end))
	track(btn.MouseLeave:Connect(function()
		if interactive() then
			tw(stroke, 0.18, { Transparency = 0.55 })
			tw(scale, 0.18, { Scale = 1 })
		end
	end))
	track(btn.MouseButton1Down:Connect(function()
		if interactive() then
			tw(scale, 0.08, { Scale = 0.96 })
		end
	end))
	track(btn.MouseButton1Up:Connect(function()
		if interactive() then
			tw(scale, 0.12, { Scale = 1.03 })
		end
	end))

	return entry
end

for i, key in ipairs(CONFIG.Order) do
	makeScriptButton(key, 32 + (i - 1) * 58)
end

-- Status bar
local StatusBar = new("Frame", {
	Name = "Status",
	Position = UDim2.fromOffset(14, 150),
	Size = UDim2.new(1, -28, 0, 28),
	BackgroundColor3 = Color3.fromRGB(20, 14, 36),
	Parent = Body,
}, { corner(8) })
local StatusDot = new("Frame", {
	AnchorPoint = Vector2.new(0, 0.5),
	Position = UDim2.new(0, 10, 0.5, 0),
	Size = UDim2.fromOffset(8, 8),
	BackgroundColor3 = C.Neon,
	Parent = StatusBar,
}, { corner(UDim.new(1, 0)) })
local StatusText = new("TextLabel", {
	Position = UDim2.fromOffset(26, 0),
	Size = UDim2.new(1, -34, 1, 0),
	BackgroundTransparency = 1,
	Text = "Ready — select a script",
	Font = Enum.Font.Gotham,
	TextSize = 12,
	TextColor3 = C.Sub,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextTruncate = Enum.TextTruncate.AtEnd,
	Parent = StatusBar,
})

local function setStatus(text, color)
	StatusText.Text = text
	StatusText.TextColor3 = color or C.Sub
	tw(StatusDot, 0.2, { BackgroundColor3 = color or C.Neon })
end

-- Toast notification
local Toast = new("Frame", {
	Name = "Toast",
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, -80),
	Size = UDim2.fromOffset(300, 46),
	BackgroundColor3 = C.BG,
	Visible = false,
	ZIndex = 50,
	Parent = Gui,
}, { corner(12) })
local ToastScale = new("UIScale", { Parent = Toast })
local ToastStroke = new("UIStroke", {
	Color = C.Neon,
	Thickness = 1.5,
	ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	Parent = Toast,
})
local ToastIcon = new("TextLabel", {
	Position = UDim2.fromOffset(10, 0),
	Size = UDim2.fromOffset(26, 46),
	BackgroundTransparency = 1,
	Text = "i",
	Font = Enum.Font.GothamBlack,
	TextSize = 20,
	TextColor3 = C.Neon,
	ZIndex = 51,
	Parent = Toast,
})
local ToastText = new("TextLabel", {
	Position = UDim2.fromOffset(42, 0),
	Size = UDim2.new(1, -52, 1, 0),
	BackgroundTransparency = 1,
	Text = "",
	Font = Enum.Font.GothamMedium,
	TextSize = 13,
	TextColor3 = C.Text,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextWrapped = true,
	ZIndex = 51,
	Parent = Toast,
})

local TOAST_HIDDEN = UDim2.new(0.5, 0, 0, -80)
local TOAST_SHOWN = UDim2.new(0.5, 0, 0, 50)

local function notify(kind, text, duration)
	if State.Destroyed then
		return
	end
	State.ToastToken += 1
	local token = State.ToastToken

	local color = (kind == "success" and C.Green) or (kind == "error" and C.Red) or C.Neon
	local icon = (kind == "success" and "✓") or (kind == "error" and "X") or "i"
	ToastStroke.Color = color
	ToastIcon.Text = icon
	ToastIcon.TextColor3 = color
	ToastText.Text = text

	Toast.Position = TOAST_HIDDEN
	Toast.Visible = true
	tw(Toast, 0.45, { Position = TOAST_SHOWN }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

	task.delay(duration or 3, function()
		if State.Destroyed or token ~= State.ToastToken then
			return
		end
		tw(Toast, 0.3, { Position = TOAST_HIDDEN }, Enum.EasingStyle.Quint, Enum.EasingDirection.In)
		task.delay(0.32, function()
			if not State.Destroyed and token == State.ToastToken then
				Toast.Visible = false
			end
		end)
	end)
end

-- Floating icon (reopen button)
local FLOAT = 54
local Icon = new("TextButton", {
	Name = "FloatingIcon",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.new(0, 44, 0.5, 0),
	Size = UDim2.fromOffset(0, 0),
	BackgroundColor3 = C.Deep,
	AutoButtonColor = false,
	Text = "M",
	Font = Enum.Font.GothamBlack,
	TextSize = 24,
	TextColor3 = Color3.new(1, 1, 1),
	Visible = false,
	Parent = Gui,
}, {
	corner(UDim.new(1, 0)),
})
local IconScale = new("UIScale", { Parent = Icon })
local IconStroke = new("UIStroke", {
	Color = C.Neon,
	Thickness = 3,
	Transparency = 0.2,
	ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	Parent = Icon,
})

--// =====================================================================
--// Responsive scale (mobile + PC)
--// =====================================================================
local function updateScale()
	local camera = Workspace.CurrentCamera
	local vp = camera and camera.ViewportSize or Vector2.new(1280, 720)
	State.Scale = math.clamp(math.min(vp.X / 520, vp.Y / 400), 0.72, 1.1)
	if State.Open then
		HolderScale.Scale = State.Scale
	end
	ToastScale.Scale = math.clamp(State.Scale, 0.8, 1)
	IconScale.Scale = math.clamp(State.Scale, 0.85, 1.05)
end

updateScale()
do
	local camera = Workspace.CurrentCamera
	if camera then
		track(camera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale))
	end
end

--// =====================================================================
--// Dragging (mouse + touch)
--// =====================================================================
local function makeDraggable(handle, target, onRelease)
	local dragging, dragInput = false, nil
	local startInput, startPos, startCenter
	local moved = false

	track(handle.InputBegan:Connect(function(input)
		if
			input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch
		then
			dragging = true
			moved = false
			startInput = input.Position
			startPos = target.Position
			startCenter = target.AbsolutePosition + target.AbsoluteSize / 2

			local conn
			conn = input.Changed:Connect(function()
				if input.UserInputState == Enum.UserInputState.End then
					dragging = false
					if conn then
						conn:Disconnect()
					end
					if onRelease then
						onRelease(moved)
					end
				end
			end)
		end
	end))

	track(handle.InputChanged:Connect(function(input)
		if
			input.UserInputType == Enum.UserInputType.MouseMovement
			or input.UserInputType == Enum.UserInputType.Touch
		then
			dragInput = input
		end
	end))

	track(UserInputService.InputChanged:Connect(function(input)
		if not dragging or input ~= dragInput then
			return
		end
		local delta = input.Position - startInput
		if delta.Magnitude > 5 then
			moved = true
		end
		if not moved then
			return
		end

		-- clamp inside the screen
		local vp = Gui.AbsoluteSize
		if vp.X == 0 or vp.Y == 0 then
			local camera = Workspace.CurrentCamera
			vp = camera and camera.ViewportSize or Vector2.new(1280, 720)
		end
		local half = target.AbsoluteSize / 2
		local center = startCenter + Vector2.new(delta.X, delta.Y)
		local clamped = Vector2.new(
			math.clamp(center.X, half.X, math.max(half.X, vp.X - half.X)),
			math.clamp(center.Y, half.Y, math.max(half.Y, vp.Y - half.Y))
		)
		local real = clamped - startCenter
		target.Position = UDim2.new(
			startPos.X.Scale,
			startPos.X.Offset + real.X,
			startPos.Y.Scale,
			startPos.Y.Offset + real.Y
		)
	end))
end

--// =====================================================================
--// Open / Close / Minimize animations
--// =====================================================================
local function hideIcon()
	tw(Icon, 0.2, { Size = UDim2.fromOffset(0, 0) }, Enum.EasingStyle.Back, Enum.EasingDirection.In)
	task.delay(0.22, function()
		if not State.Destroyed and State.Open then
			Icon.Visible = false
		end
	end)
end

local function showIcon()
	if not CONFIG.ShowFloatingIcon then
		return
	end
	Icon.Visible = true
	Icon.Size = UDim2.fromOffset(0, 0)
	tw(Icon, 0.4, { Size = UDim2.fromOffset(FLOAT, FLOAT) }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
end

local function openUI()
	if State.Destroyed or State.Open then
		return
	end
	State.Open = true
	State.AnimToken += 1

	hideIcon()
	Holder.Visible = true
	HolderScale.Scale = State.Scale * 0.8
	Window.GroupTransparency = 1
	BorderStroke.Transparency = 1
	GlowStroke.Transparency = 1

	tw(HolderScale, 0.4, { Scale = State.Scale }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	tw(Window, 0.3, { GroupTransparency = 0 })
	tw(BorderStroke, 0.3, { Transparency = 0.05 })
	tw(GlowStroke, 0.4, { Transparency = 0.8 })
end

local function closeUI()
	if State.Destroyed or not State.Open then
		return
	end
	State.Open = false
	State.AnimToken += 1
	local token = State.AnimToken

	tw(HolderScale, 0.25, { Scale = State.Scale * 0.8 }, Enum.EasingStyle.Back, Enum.EasingDirection.In)
	tw(Window, 0.22, { GroupTransparency = 1 })
	tw(BorderStroke, 0.22, { Transparency = 1 })
	tw(GlowStroke, 0.22, { Transparency = 1 })
	showIcon()

	task.delay(0.28, function()
		if not State.Destroyed and token == State.AnimToken and not State.Open then
			Holder.Visible = false
		end
	end)
end

local function toggleMinimize()
	State.Minimized = not State.Minimized
	MinBtn.Text = State.Minimized and "+" or "–"
	tw(Holder, 0.3, {
		Size = UDim2.fromOffset(WIDTH, State.Minimized and HEADER_H or FULL_H),
	})
end

-- Continuous glow pulse (UI + floating icon)
local pulseInfo = TweenInfo.new(1.4, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
local pulseGlow = TweenService:Create(GlowStroke, pulseInfo, { Thickness = 10 })
local pulseIcon = TweenService:Create(IconStroke, pulseInfo, { Thickness = 6, Transparency = 0.5 })
pulseGlow:Play()
pulseIcon:Play()

--// =====================================================================
--// Loader logic
--// =====================================================================
local function refreshButtons()
	for key, b in pairs(Buttons) do
		local def = CONFIG.Scripts[key]
		if State.LoadedKey == key then
			b.Label.Text = b.BaseText .. "  ✓"
			b.Label.TextTransparency = 0
			tw(b.Stroke, 0.2, { Color = C.Green, Transparency = 0.1 })
			tw(b.Scale, 0.2, { Scale = 1 })
		elseif State.Busy or State.LoadedKey then
			b.Label.Text = b.BaseText
			tw(b.Label, 0.2, { TextTransparency = (State.Busy and State.Spinning == key) and 0 or 0.55 })
			tw(b.Stroke, 0.2, { Color = C.Purple, Transparency = (State.Spinning == key) and 0.1 or 0.85 })
			tw(b.Scale, 0.2, { Scale = 1 })
		else
			b.Label.Text = b.BaseText
			tw(b.Label, 0.2, { TextTransparency = 0 })
			tw(b.Stroke, 0.2, { Color = C.Purple, Transparency = 0.55 })
		end
		b.Spinner.Visible = (State.Spinning == key)
		if def == nil then
			b.Button.Visible = false
		end
	end
end

local function shake(btn)
	task.spawn(function()
		local p = btn.Position
		for _, dx in ipairs({ 7, -7, 5, -5, 0 }) do
			if State.Destroyed then
				return
			end
			tw(btn, 0.05, {
				Position = UDim2.new(p.X.Scale, p.X.Offset + dx, p.Y.Scale, p.Y.Offset),
			}, Enum.EasingStyle.Sine)
			task.wait(0.05)
		end
	end)
end

-- Spinner rotation
do
	local rot = 0
	track(RunService.Heartbeat:Connect(function(dt)
		local key = State.Spinning
		if key and Buttons[key] then
			rot = (rot + dt * 540) % 360
			Buttons[key].SpinGradient.Rotation = rot
		end
	end))
end

-- Download source (GitHub) with timeout, HTTP checks, and error-page detection
local function isUsableLuaSource(body)
    if type(body) ~= "string" then
        return false, "GitHub response is not text"
    end

    local trimmed = body:gsub("^%s+", ""):gsub("%s+$", "")
    if trimmed == "" then
        return false, "GitHub returned an empty file"
    end

    local lower = trimmed:lower()
    if lower:match("^404[:%s]+not found") or lower:match("^not found$") then
        return false, "HTTP 404: file not found. Check repository, branch, and exact filename capitalization."
    end
    if lower:match("^<!doctype%s+html") or lower:match("^<html") then
        return false, "GitHub returned HTML instead of Lua. Check the RAW URL."
    end
    if lower:match("^%s*{.-"message"%s*:%s*"not found"") then
        return false, "GitHub API returned Not Found instead of a Lua file"
    end

    return true
end

local function fetchSource(url)
    local result = { done = false, body = nil, err = nil }

    task.spawn(function()
        local lastErr = "No supported HTTP method succeeded"
        local req = (syn and syn.request) or (http and http.request) or http_request or request

        -- Prefer request() because it exposes the HTTP status code.
        if type(req) == "function" then
            local ok, resp = pcall(req, { Url = url, Method = "GET" })
            if ok and type(resp) == "table" then
                local status = tonumber(resp.StatusCode or resp.Status or resp.status_code)
                local body = resp.Body or resp.body
                if status and status ~= 200 then
                    lastErr = "HTTP " .. tostring(status) .. " from GitHub"
                elseif type(body) == "string" then
                    local valid, why = isUsableLuaSource(body)
                    if valid then
                        result.body = body
                        result.done = true
                        return
                    end
                    lastErr = why
                else
                    lastErr = "HTTP response did not contain a text body"
                end
            elseif not ok then
                lastErr = tostring(resp)
            end
        end

        -- Fallback for executors that only provide game:HttpGet.
        local ok2, body2 = pcall(function()
            return game:HttpGet(url, true)
        end)
        if ok2 then
            local valid, why = isUsableLuaSource(body2)
            if valid then
                result.body = body2
                result.done = true
                return
            end
            lastErr = why
        else
            lastErr = tostring(body2)
        end

        result.err = lastErr
        result.done = true
    end)

    local t0 = os.clock()
    while not result.done and os.clock() - t0 < CONFIG.RequestTimeout do
        task.wait(0.05)
    end

    if not result.done then
        return nil, "Request timed out"
    end
    return result.body, result.err
end

-- Fetch + compile + run. Returns (true) or (false, message)
local function runRemoteScript(def)
	if type(def.Url) ~= "string" or def.Url == "" or def.Url:find("YOUR_GITHUB") then
		return false, "Set the GitHub URL in CONFIG for " .. def.FileName
	end
	if type(loadstring) ~= "function" then
		return false, "loadstring is not supported here"
	end

	local source, fetchErr = fetchSource(def.Url)
	if State.Destroyed then
		return false, "Cancelled"
	end
	if not source then
		return false, "Download failed: " .. tostring(fetchErr)
	end

    local validSource, sourceErr = isUsableLuaSource(source)
    if not validSource then
        return false, "Invalid download: " .. tostring(sourceErr)
    end

	local fn, compileErr = loadstring(source, "=" .. def.FileName)
	if not fn then
		return false, "Compile error: " .. tostring(compileErr)
	end

	-- Run the script untouched, in its own thread
	local finished, runOk, runErr = false, true, nil
	task.spawn(function()
		local ok, err = pcall(fn)
		runOk, runErr = ok, err
		finished = true
	end)

	-- Watch briefly for instant runtime errors (long-running scripts keep going)
	local t0 = os.clock()
	while not finished and os.clock() - t0 < CONFIG.StartupCheck do
		task.wait(0.05)
	end
	if finished and not runOk then
		return false, "Runtime error: " .. tostring(runErr)
	end

	return true
end

local function loadScript(key)
	if State.Destroyed then
		return
	end
	local def = CONFIG.Scripts[key]
	if not def then
		return
	end

	if State.Busy then
		notify("info", "Please wait — another script is loading", 2)
		return
	end
	if State.LoadedKey then
		local running = CONFIG.Scripts[State.LoadedKey].Label
		notify("info", running .. " is already running. Rejoin to use another script.", 3)
		return
	end

	State.Busy = true
	State.Spinning = key
	refreshButtons()
	setStatus("Loading " .. def.FileName .. "...", C.Neon)

	if CONFIG.CloseImmediatelyOnClick then
		closeUI()
	end

	task.spawn(function()
		local ok, success, message = pcall(runRemoteScript, def)
		if not ok then
			success, message = false, tostring(success)
		end

		if State.Destroyed then
			return
		end

		State.Busy = false
		State.Spinning = nil

		if success then
			State.LoadedKey = key
			refreshButtons()
			setStatus(def.Label .. " loaded successfully", C.Green)
			notify("success", def.Label .. " loaded successfully!", 3)

			if CONFIG.AutoCloseOnSuccess then
				task.delay(CONFIG.AutoCloseDelay, closeUI)
			end
		else
			message = tostring(message or "Unknown error")
			warn(("[%s] %s failed: %s"):format(CONFIG.Name, def.FileName, message))
			refreshButtons()
			setStatus("Error: " .. message, C.Red)
			notify("error", "Failed to load " .. def.Label .. ": " .. message, 4.5)
			shake(Buttons[key].Button)

			-- A failed load always brings the Mini UI back so the error is visible
			if not State.Open then
				openUI()
			end
		end
	end)
end

--// =====================================================================
--// Wire up events
--// =====================================================================
for key, b in pairs(Buttons) do
	track(b.Button.MouseButton1Click:Connect(function()
		loadScript(key)
	end))
end

track(MinBtn.MouseButton1Click:Connect(toggleMinimize))
track(CloseBtn.MouseButton1Click:Connect(closeUI))

makeDraggable(Header, Holder)

makeDraggable(Icon, Icon, function(moved)
	if not moved then
		openUI()
	end
end)

track(UserInputService.InputBegan:Connect(function(input, processed)
	if processed or State.Destroyed then
		return
	end
	if input.KeyCode == CONFIG.ToggleKey then
		if State.Open then
			closeUI()
		else
			openUI()
		end
	end
end))

--// =====================================================================
--// Public API + cleanup
--// =====================================================================
local API = {}

function API.Open()
	openUI()
end

function API.Close()
	closeUI()
end

function API.Destroy()
	if State.Destroyed then
		return
	end
	State.Destroyed = true
	pcall(function()
		pulseGlow:Cancel()
		pulseIcon:Cancel()
	end)
	for _, conn in ipairs(Connections) do
		pcall(function()
			conn:Disconnect()
		end)
	end
	table.clear(Connections)
	pcall(function()
		Gui:Destroy()
	end)
	if env.MengHubMini == API then
		env.MengHubMini = nil
	end
end

env.MengHubMini = API

-- Mount + start
parentGui(Gui)
refreshButtons()
openUI()
