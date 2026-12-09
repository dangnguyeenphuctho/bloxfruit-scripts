--[[=============================================================
    ZAKA HUB  ·  v30  ·  Universal Roblox Script
    -----------------------------------------------------------
    Menu : kéo được (PC + mobile), tab, nút, slider, toast
    Tab  : Player | Visual | Combat | Teleport | Misc
    Tối ưu: cache service, throttle loop, không tạo Instance mỗi
            frame, Drawing dùng lại (pool), auto cleanup khi unload
    Hotkey: RightShift = ẩn/hiện menu
    -----------------------------------------------------------
    Loader gợi ý:
      loadstring(game:HttpGet("URL_RAW_CUA_BAN"))()
=============================================================]]

--// dọn bản cũ nếu load lại
if type(getgenv) == "function" then
	local ok, old = pcall(getgenv, "ZakaHubUnload")
	if ok and type(old) == "function" then pcall(old) end
end

--=============================================================
-- SERVICES (giữ tham chiếu, không gọi GetService trong loop)
--=============================================================
local Players    = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInput  = game:GetService("UserInputService")
local Tween      = game:GetService("TweenService")
local Lighting   = game:GetService("Lighting")
local Workspace  = game:GetService("Workspace")
local Stats      = game:GetService("Stats")
local TeleportSvc = game:GetService("TeleportService")
local HttpSvc    = game:GetService("HttpService")

local LP     = Players.LocalPlayer
local Camera = Workspace.CurrentCamera or Workspace:WaitForChild("Camera", 10)

Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
	Camera = Workspace.CurrentCamera
end)

--=============================================================
-- CONFIG
--=============================================================
local Config = {
	Player = {
		Speed    = 16,
		Jump     = 50,
		Fly      = false,
		FlySpeed = 60,
		Noclip   = false,
		InfJump  = false,
		AntiAfk  = true,
	},
	Visual = {
		ESP       = false,
		Box       = true,
		Name      = true,
		Distance  = true,
		Health    = true,
		Tracer    = false,
		TeamCheck = true,
	},
	Combat = {
		Aimbot    = false,
		FOV       = 150,
		Smooth    = 6,
		WallCheck = false,
		TeamCheck = true,
		HitPart   = "Head",
	},
	Misc = {
		Fullbright = false,
		FpsBoost   = false,
	},
}

local CONFIG_FILE = "ZakaHub_v30.json"

local function saveConfig()
	if type(writefile) ~= "function" then return end
	pcall(function()
		writefile(CONFIG_FILE, HttpSvc:JSONEncode(Config))
	end)
end

local function loadConfig()
	if type(isfile) ~= "function" or type(readfile) ~= "function" then return end
	pcall(function()
		if not isfile(CONFIG_FILE) then return end
		local data = HttpSvc:JSONDecode(readfile(CONFIG_FILE))
		for section, values in next, data do
			if type(values) == "table" and Config[section] then
				for k, v in next, values do
					if Config[section][k] ~= nil then
						Config[section][k] = v
					end
				end
			end
		end
	end)
end

loadConfig()

--// forward declarations (cho phép UI tham chiếu hàm khai báo phía dưới)
local getHum, getHRP, applySpeed, applyJump
local startFly, stopFly, tpToPosition, tpToPlayer
local applyFullbright, restoreLighting
local clearAllESP, updateESP, unload, getNotification

--=============================================================
-- ENV HELPERS (có fallback, không crash nếu executor thiếu)
--=============================================================
local hasDrawing = false
do
	local ok = pcall(function()
		local d = Drawing.new("Square")
		d:Remove()
	end)
	hasDrawing = ok
end

local function guiParent()
	local ok, res = pcall(function()
		if type(gethui) == "function" then
			local h = gethui()
			if h then return h end
		end
		if type(get_hidden_gui) == "function" then
			return get_hidden_gui()
		end
		return nil
	end)
	if ok and res then return res end
	return LP:WaitForChild("PlayerGui")
end

local function setFpsCap(v)
	if type(setfpscap) == "function" then pcall(setfpscap, v) end
end

local orderMap = setmetatable({}, { __mode = "k" })
local function nextOrder(parent)
	orderMap[parent] = (orderMap[parent] or 0) + 1
	return orderMap[parent]
end

local Connections = {}
local function track(conn)
	if conn then table.insert(Connections, conn) end
	return conn
end

--=============================================================
-- THEME
--=============================================================
local Theme = {
	Bg     = Color3.fromRGB(17, 17, 22),
	Panel  = Color3.fromRGB(23, 23, 30),
	Card   = Color3.fromRGB(31, 31, 40),
	Card2  = Color3.fromRGB(38, 38, 49),
	Accent = Color3.fromRGB(124, 92, 255),
	Accent2= Color3.fromRGB(0, 214, 180),
	Text   = Color3.fromRGB(236, 236, 246),
	Sub    = Color3.fromRGB(146, 146, 165),
	Off    = Color3.fromRGB(52, 52, 64),
	Danger = Color3.fromRGB(255, 92, 108),
}

--=============================================================
-- UI HELPERS
--=============================================================
local function new(class, props, parent)
	local obj = Instance.new(class)
	for k, v in next, props do
		obj[k] = v
	end
	if parent then obj.Parent = parent end
	return obj
end

local function round(obj, r)
	new("UICorner", { CornerRadius = UDim.new(0, r or 8) }, obj)
	return obj
end

local function stroke(obj, color, thickness, transparency)
	new("UIStroke", {
		Color = color or Color3.fromRGB(58, 58, 74),
		Thickness = thickness or 1,
		Transparency = transparency or 0,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, obj)
	return obj
end

local function label(parent, props)
	local base = {
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		TextSize = 13,
		TextColor3 = Theme.Text,
		TextXAlignment = Enum.TextXAlignment.Left,
		RichText = false,
		Text = "",
	}
	if props then
		for k, v in next, props do
			base[k] = v
		end
	end
	return new("TextLabel", base, parent)
end

--=============================================================
-- ROOT GUI
--=============================================================
local gui = new("ScreenGui", {
	Name = "ZakaHub",
	ResetOnSpawn = false,
	IgnoreGuiInset = true,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	DisplayOrder = 999,
}, guiParent())

local main = new("Frame", {
	Size = UDim2.fromOffset(540, 372),
	Position = UDim2.new(0.5, -270, 0.5, -186),
	BackgroundColor3 = Theme.Bg,
	BorderSizePixel = 0,
	ClipsDescendants = true,
	Active = true,
}, gui)
round(main, 14)
stroke(main, Theme.Accent, 1, 0.55)

local uiScale = new("UIScale", { Scale = 1 }, main)

local function fitScale()
	local vp = Workspace.CurrentCamera and Workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
	local s = math.clamp(math.min(vp.X / 620, vp.Y / 460), 0.62, 1)
	uiScale.Scale = s
end
fitScale()
if Camera then track(Camera:GetPropertyChangedSignal("ViewportSize"):Connect(fitScale)) end

--====== TOP BAR ==============================================
local topBar = new("Frame", {
	Size = UDim2.new(1, 0, 0, 38),
	BackgroundColor3 = Theme.Panel,
	BorderSizePixel = 0,
}, main)

local logo = label(topBar, {
	Position = UDim2.new(0, 16, 0, 0),
	Size = UDim2.new(0, 200, 1, 0),
	Font = Enum.Font.GothamBold,
	TextSize = 14,
	TextColor3 = Theme.Text,
	Text = "ZAKA HUB",
})
logo.RichText = true
logo.Text = '<font color="#ECECF6">ZAKA HUB</font>  <font color="#00D6B4">v30</font>'

-- nút đóng
local closeBtn = new("TextButton", {
	AnchorPoint = Vector2.new(1, 0.5),
	Position = UDim2.new(1, -12, 0.5, 0),
	Size = UDim2.fromOffset(24, 24),
	BackgroundColor3 = Theme.Card2,
	BorderSizePixel = 0,
	Text = "×",
	Font = Enum.Font.GothamBold,
	TextSize = 16,
	TextColor3 = Theme.Sub,
	AutoButtonColor = false,
}, topBar)
round(closeBtn, 7)

-- thanh kéo (drag chuột + chạm)
local dragArea = new("Frame", {
	Size = UDim2.new(1, -120, 1, 0),
	BackgroundTransparency = 1,
	Active = true,
}, topBar)

--====== BODY =================================================
local body = new("Frame", {
	Position = UDim2.new(0, 0, 0, 38),
	Size = UDim2.new(1, 0, 1, -38),
	BackgroundColor3 = Theme.Bg,
	BorderSizePixel = 0,
}, main)

local sidebar = new("Frame", {
	Size = UDim2.new(0, 116, 1, 0),
	BackgroundColor3 = Theme.Panel,
	BorderSizePixel = 0,
}, body)

local sideList = new("UIListLayout", {
	Padding = UDim.new(0, 5),
	SortOrder = Enum.SortOrder.LayoutOrder,
	HorizontalAlignment = Enum.HorizontalAlignment.Center,
}, sidebar)
new("UIPadding", {
	PaddingTop = UDim.new(0, 10),
}, sidebar)

local content = new("Frame", {
	Position = UDim2.new(0, 116, 0, 0),
	Size = UDim2.new(1, -116, 1, 0),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
}, body)

--=============================================================
-- WIDGETS
--=============================================================
local function sectionTitle(parent, text)
	local l = label(parent, {
		Size = UDim2.new(1, 0, 0, 22),
		LayoutOrder = nextOrder(parent),
		Font = Enum.Font.GothamBold,
		TextSize = 11,
		TextColor3 = Theme.Accent2,
		Text = string.upper(text),
	})
	return l
end

local function toggle(parent, text, get, set, desc)
	local row = new("TextButton", {
		Size = UDim2.new(1, 0, 0, desc and 46 or 40),
		LayoutOrder = nextOrder(parent),
		BackgroundColor3 = Theme.Card,
		BorderSizePixel = 0,
		Text = "",
		AutoButtonColor = false,
	}, parent)
	round(row, 9)

	label(row, {
		Position = UDim2.new(0, 12, 0, desc and 7 or 0),
		Size = UDim2.new(1, -70, 0, desc and 18 or 40),
		Text = text,
	})

	if desc then
		label(row, {
			Position = UDim2.new(0, 12, 0, 25),
			Size = UDim2.new(1, -70, 0, 14),
			Font = Enum.Font.Gotham,
			TextSize = 11,
			TextColor3 = Theme.Sub,
			Text = desc,
		})
	end

	local trackF = new("Frame", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0.5, 0),
		Size = UDim2.fromOffset(38, 20),
		BackgroundColor3 = Theme.Off,
		BorderSizePixel = 0,
	}, row)
	round(trackF, 10)

	local knob = new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 2, 0.5, 0),
		Size = UDim2.fromOffset(16, 16),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BorderSizePixel = 0,
	}, trackF)
	round(knob, 8)

	local function render()
		local on = get() and true or false
		Tween:Create(trackF, TweenInfo.new(0.14), {
			BackgroundColor3 = on and Theme.Accent or Theme.Off,
		}):Play()
		Tween:Create(knob, TweenInfo.new(0.14), {
			Position = on and UDim2.new(1, -18, 0.5, 0) or UDim2.new(0, 2, 0.5, 0),
		}):Play()
	end

	row.MouseButton1Click:Connect(function()
		set(not get())
		render()
		saveConfig()
	end)
	render()

	return row, render
end

local function slider(parent, text, minV, maxV, step, get, set, suffix)
	local holder = new("Frame", {
		Size = UDim2.new(1, 0, 0, 50),
		LayoutOrder = nextOrder(parent),
		BackgroundColor3 = Theme.Card,
		BorderSizePixel = 0,
	}, parent)
	round(holder, 9)

	label(holder, {
		Position = UDim2.new(0, 12, 0, 6),
		Size = UDim2.new(1, -90, 0, 18),
		Text = text,
	})

	local valLbl = label(holder, {
		Position = UDim2.new(1, -80, 0, 6),
		Size = UDim2.new(0, 68, 0, 18),
		Font = Enum.Font.GothamBold,
		TextSize = 12,
		TextColor3 = Theme.Accent2,
		TextXAlignment = Enum.TextXAlignment.Right,
	})

	local bar = new("Frame", {
		Position = UDim2.new(0, 12, 0, 34),
		Size = UDim2.new(1, -24, 0, 6),
		BackgroundColor3 = Theme.Off,
		BorderSizePixel = 0,
	}, holder)
	round(bar, 4)

	local fill = new("Frame", {
		Size = UDim2.new(0, 0, 1, 0),
		BackgroundColor3 = Theme.Accent,
		BorderSizePixel = 0,
	}, bar)
	round(fill, 4)

	local dragging = false

	local function paint(rel)
		fill.Size = UDim2.new(rel, 0, 1, 0)
	end

	local function apply(absoluteX)
		local rel = math.clamp((absoluteX - bar.AbsolutePosition.X) / math.max(bar.AbsoluteSize.X, 1), 0, 1)
		local raw = minV + (maxV - minV) * rel
		local v = math.floor(raw / step + 0.5) * step
		v = math.clamp(v, minV, maxV)
		set(v)
		paint(rel)
		valLbl.Text = string.format("%s%s", tostring(v), suffix or "")
	end

	local function refresh()
		local rel = (get() - minV) / math.max(maxV - minV, 0.0001)
		paint(math.clamp(rel, 0, 1))
		valLbl.Text = string.format("%s%s", tostring(get()), suffix or "")
	end

	bar.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			apply(input.Position.X)
		end
	end)

	track(UserInput.InputChanged:Connect(function(input)
		if not dragging then return end
		if input.UserInputType == Enum.UserInputType.MouseMovement
			or input.UserInputType == Enum.UserInputType.Touch then
			apply(input.Position.X)
		end
	end))

	track(UserInput.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			if dragging then
				dragging = false
				saveConfig()
			end
		end
	end))

	refresh()
	return holder, refresh
end

local function button(parent, text, color, cb)
	local b = new("TextButton", {
		Size = UDim2.new(1, 0, 0, 34),
		LayoutOrder = nextOrder(parent),
		BackgroundColor3 = color or Theme.Card,
		BorderSizePixel = 0,
		Text = text,
		Font = Enum.Font.GothamMedium,
		TextSize = 12,
		TextColor3 = Theme.Text,
		AutoButtonColor = false,
	}, parent)
	round(b, 8)

	b.MouseEnter:Connect(function()
		Tween:Create(b, TweenInfo.new(0.12), { BackgroundColor3 = Theme.Card2 }):Play()
	end)
	b.MouseLeave:Connect(function()
		Tween:Create(b, TweenInfo.new(0.12), { BackgroundColor3 = color or Theme.Card }):Play()
	end)
	b.MouseButton1Click:Connect(function()
		local ok, err = pcall(cb)
		if not ok and getNotification then
			getNotification("Lỗi: " .. tostring(err), Theme.Danger)
		end
	end)
	return b
end

local function textbox(parent, placeholder, cb)
	local box = new("TextBox", {
		Size = UDim2.new(1, 0, 0, 34),
		LayoutOrder = nextOrder(parent),
		BackgroundColor3 = Theme.Card,
		BorderSizePixel = 0,
		Text = "",
		PlaceholderText = placeholder,
		PlaceholderColor3 = Theme.Sub,
		Font = Enum.Font.Gotham,
		TextSize = 12,
		TextColor3 = Theme.Text,
		ClearTextOnFocus = false,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, parent)
	round(box, 8)
	new("UIPadding", { PaddingLeft = UDim.new(0, 10) }, box)

	box.FocusLost:Connect(function(enter)
		if enter then cb(box.Text) end
	end)
	return box
end

--=============================================================
-- TOAST NOTIFY
--=============================================================
local toastHolder = new("Frame", {
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -16, 0, 16),
	Size = UDim2.fromOffset(240, 300),
	BackgroundTransparency = 1,
}, gui)
new("UIListLayout", {
	Padding = UDim.new(0, 6),
	SortOrder = Enum.SortOrder.LayoutOrder,
	HorizontalAlignment = Enum.HorizontalAlignment.Right,
	VerticalAlignment = Enum.VerticalAlignment.Top,
}, toastHolder)

function getNotification(text, color)
	local t = new("Frame", {
		Size = UDim2.new(1, 0, 0, 34),
		BackgroundColor3 = Theme.Card,
		BorderSizePixel = 0,
		BackgroundTransparency = 1,
	}, toastHolder)
	round(t, 8)
	stroke(t, color or Theme.Accent, 1, 0.2)

	local l = label(t, {
		Size = UDim2.new(1, -16, 1, 0),
		Position = UDim2.new(0, 10, 0, 0),
		Font = Enum.Font.GothamMedium,
		TextSize = 12,
		TextColor3 = Theme.Text,
		Text = text,
	})

	Tween:Create(t, TweenInfo.new(0.15), { BackgroundTransparency = 0.15 }):Play()
	Tween:Create(l, TweenInfo.new(0.15), { TextTransparency = 0 }):Play()

	task.delay(2.2, function()
		Tween:Create(t, TweenInfo.new(0.25), { BackgroundTransparency = 1 }):Play()
		Tween:Create(l, TweenInfo.new(0.25), { TextTransparency = 1 }):Play()
		task.wait(0.3)
		if t then t:Destroy() end
	end)
end

--=============================================================
-- TABS
--=============================================================
local TabNames = { "Player", "Visual", "Combat", "Teleport", "Misc" }
local tabButtons = {}
local tabPanels = {}
local currentTab = nil

local function makePanel()
	local sf = new("ScrollingFrame", {
		Size = UDim2.new(1, 0, 1, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		CanvasSize = UDim2.new(0, 0, 0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 3,
		ScrollBarImageColor3 = Theme.Accent,
		Visible = false,
	}, content)
	new("UIListLayout", {
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, sf)
	new("UIPadding", {
		PaddingLeft = UDim.new(0, 10),
		PaddingRight = UDim.new(0, 12),
		PaddingTop = UDim.new(0, 10),
		PaddingBottom = UDim.new(0, 12),
	}, sf)
	return sf
end

local function switchTab(name)
	currentTab = name
	for n, p in next, tabPanels do
		p.Visible = (n == name)
	end
	for n, b in next, tabButtons do
		local active = (n == name)
		Tween:Create(b, TweenInfo.new(0.13), {
			BackgroundColor3 = active and Theme.Accent or Theme.Card,
			TextColor3 = active and Color3.new(1, 1, 1) or Theme.Sub,
		}):Play()
	end
end

for i, name in ipairs(TabNames) do
	local b = new("TextButton", {
		Size = UDim2.new(1, -16, 0, 34),
		BackgroundColor3 = Theme.Card,
		BorderSizePixel = 0,
		Text = name,
		Font = Enum.Font.GothamMedium,
		TextSize = 12,
		TextColor3 = Theme.Sub,
		AutoButtonColor = false,
		LayoutOrder = i,
	}, sidebar)
	round(b, 8)
	b.MouseButton1Click:Connect(function() switchTab(name) end)
	tabButtons[name] = b
	tabPanels[name] = makePanel()
end

--=============================================================
-- TAB: PLAYER
--=============================================================
local PlayerTab = tabPanels["Player"]

sectionTitle(PlayerTab, "Di chuyển")

local speedRow, speedRefresh = slider(PlayerTab, "WalkSpeed", 16, 300, 1, function()
	return Config.Player.Speed
end, function(v)
	Config.Player.Speed = v
	applySpeed()
end)

local jumpRow, jumpRefresh = slider(PlayerTab, "JumpPower", 50, 400, 5, function()
	return Config.Player.Jump
end, function(v)
	Config.Player.Jump = v
	applyJump()
end)

local flySpeedRow, flySpeedRefresh = slider(PlayerTab, "Tốc độ bay", 20, 400, 5, function()
	return Config.Player.FlySpeed
end, function(v)
	Config.Player.FlySpeed = v
end)

local flyToggle
flyToggle = toggle(PlayerTab, "Fly (bay)", function()
	return Config.Player.Fly
end, function(v)
	Config.Player.Fly = v
	if v then startFly() else stopFly() end
end, "WASD + Space/Ctrl để lên xuống")

toggle(PlayerTab, "Noclip (xuyên vật thể)", function()
	return Config.Player.Noclip
end, function(v)
	Config.Player.Noclip = v
end)

toggle(PlayerTab, "Infinite Jump", function()
	return Config.Player.InfJump
end, function(v)
	Config.Player.InfJump = v
end)

toggle(PlayerTab, "Anti-AFK", function()
	return Config.Player.AntiAfk
end, function(v)
	Config.Player.AntiAfk = v
end)

sectionTitle(PlayerTab, "Nhân vật")
button(PlayerTab, "Hồi máu / Reset nhân vật", Theme.Card, function()
	local hum = getHum()
	if hum then hum.Health = hum.MaxHealth end
	getNotification("Đã hồi máu", Theme.Accent2)
end)

button(PlayerTab, "Respawn", Theme.Card, function()
	local hum = getHum()
	if hum then hum.Health = 0 end
end)

--=============================================================
-- TAB: VISUAL
--=============================================================
local VisualTab = tabPanels["Visual"]

sectionTitle(VisualTab, "ESP")

toggle(VisualTab, "Bật ESP", function()
	return Config.Visual.ESP
end, function(v)
	Config.Visual.ESP = v
	if not v then clearAllESP() end
end, "Hiển thị người chơi qua tường")

toggle(VisualTab, "Box", function() return Config.Visual.Box end, function(v) Config.Visual.Box = v end)
toggle(VisualTab, "Tên", function() return Config.Visual.Name end, function(v) Config.Visual.Name = v end)
toggle(VisualTab, "Khoảng cách", function() return Config.Visual.Distance end, function(v) Config.Visual.Distance = v end)
toggle(VisualTab, "Thanh máu", function() return Config.Visual.Health end, function(v) Config.Visual.Health = v end)
toggle(VisualTab, "Tracer (đường chỉ)", function() return Config.Visual.Tracer end, function(v) Config.Visual.Tracer = v end)
toggle(VisualTab, "Bỏ qua đồng đội", function() return Config.Visual.TeamCheck end, function(v) Config.Visual.TeamCheck = v end)

sectionTitle(VisualTab, "Môi trường")
toggle(VisualTab, "Fullbright (sáng toàn map)", function()
	return Config.Misc.Fullbright
end, function(v)
	Config.Misc.Fullbright = v
	if v then applyFullbright() else restoreLighting() end
end)

--=============================================================
-- TAB: COMBAT
--=============================================================
local CombatTab = tabPanels["Combat"]

sectionTitle(CombatTab, "Aimbot")

toggle(CombatTab, "Bật Aimbot", function()
	return Config.Combat.Aimbot
end, function(v)
	Config.Combat.Aimbot = v
end, "Giữ phím E để khóa mục tiêu")

slider(CombatTab, "FOV (bán kính)", 30, 600, 5, function()
	return Config.Combat.FOV
end, function(v)
	Config.Combat.FOV = v
end, "px")

slider(CombatTab, "Độ mượt", 1, 20, 1, function()
	return Config.Combat.Smooth
end, function(v)
	Config.Combat.Smooth = v
end)

toggle(CombatTab, "Kiểm tra tường", function()
	return Config.Combat.WallCheck
end, function(v)
	Config.Combat.WallCheck = v
end)

toggle(CombatTab, "Bỏ qua đồng đội", function()
	return Config.Combat.TeamCheck
end, function(v)
	Config.Combat.TeamCheck = v
end)

sectionTitle(CombatTab, "Bộ phận ngắm")
local parts = { "Head", "HumanoidRootPart", "UpperTorso", "LowerTorso" }
for _, part in ipairs(parts) do
	local b = button(CombatTab, "Ngắm: " .. part, Theme.Card, function()
		Config.Combat.HitPart = part
		getNotification("Hit part: " .. part, Theme.Accent2)
	end)
	b.Name = "Hit_" .. part
end

--=============================================================
-- TAB: TELEPORT
--=============================================================
local TeleportTab = tabPanels["Teleport"]

sectionTitle(TeleportTab, "Người chơi")
local plrList = new("ScrollingFrame", {
	Size = UDim2.new(1, 0, 0, 150),
	LayoutOrder = nextOrder(TeleportTab),
	BackgroundColor3 = Theme.Card,
	BorderSizePixel = 0,
	ScrollBarThickness = 3,
	ScrollBarImageColor3 = Theme.Accent,
	CanvasSize = UDim2.new(0, 0, 0, 0),
	AutomaticCanvasSize = Enum.AutomaticSize.Y,
}, TeleportTab)
round(plrList, 9)
new("UIListLayout", {
	Padding = UDim.new(0, 4),
	SortOrder = Enum.SortOrder.LayoutOrder,
}, plrList)
new("UIPadding", {
	PaddingLeft = UDim.new(0, 6),
	PaddingRight = UDim.new(0, 6),
	PaddingTop = UDim.new(0, 6),
	PaddingBottom = UDim.new(0, 6),
}, plrList)

local function refreshPlayerList()
	for _, c in next, plrList:GetChildren() do
		if c:IsA("TextButton") then c:Destroy() end
	end
	for i, p in ipairs(Players:GetPlayers()) do
		if p ~= LP then
			local b = new("TextButton", {
				Size = UDim2.new(1, 0, 0, 28),
				BackgroundColor3 = Theme.Card2,
				BorderSizePixel = 0,
				Text = p.Name,
				Font = Enum.Font.Gotham,
				TextSize = 12,
				TextColor3 = Theme.Text,
				LayoutOrder = i,
				AutoButtonColor = false,
			}, plrList)
			round(b, 6)
			b.MouseButton1Click:Connect(function()
				tpToPlayer(p)
			end)
		end
	end
end

refreshPlayerList()
track(Players.PlayerAdded:Connect(function()
	task.delay(0.4, refreshPlayerList)
end))
track(Players.PlayerRemoving:Connect(function()
	task.delay(0.2, refreshPlayerList)
end))

sectionTitle(TeleportTab, "Tọa độ")
local coordBox = textbox(TeleportTab, "x, y, z  (vd: 0, 50, 0)", function(text)
	local x, y, z = text:match("(-?%d+%.?%d*)%s*,%s*(-?%d+%.?%d*)%s*,%s*(-?%d+%.?%d*)")
	if x and y and z then
		tpToPosition(Vector3.new(tonumber(x), tonumber(y), tonumber(z)))
	else
		getNotification("Sai định dạng tọa độ", Theme.Danger)
	end
end)

sectionTitle(TeleportTab, "Tiện ích")
button(TeleportTab, "Teleport tới chuột (Mouse.Hit)", Theme.Card, function()
	local m = LP:GetMouse()
	if m and m.Hit then
		tpToPosition(m.Hit.Position + Vector3.new(0, 3, 0))
	end
end)

local savedPos = nil
button(TeleportTab, "Lưu vị trí hiện tại", Theme.Card, function()
	local hrp = getHRP()
	if hrp then
		savedPos = hrp.CFrame
		getNotification("Đã lưu vị trí", Theme.Accent2)
	end
end)

button(TeleportTab, "Teleport về vị trí đã lưu", Theme.Card, function()
	if savedPos then
		local hrp = getHRP()
		if hrp then hrp.CFrame = savedPos end
	else
		getNotification("Chưa lưu vị trí nào", Theme.Danger)
	end
end)

--=============================================================
-- TAB: MISC
--=============================================================
local MiscTab = tabPanels["Misc"]

sectionTitle(MiscTab, "Server")
local infoLbl = label(MiscTab, {
	Size = UDim2.new(1, 0, 0, 56),
	LayoutOrder = nextOrder(MiscTab),
	Font = Enum.Font.Code,
	TextSize = 11,
	TextColor3 = Theme.Sub,
	TextWrapped = true,
	Text = "Đang lấy thông tin...",
})

local function refreshInfo()
	local ping = "?"
	pcall(function()
		ping = tostring(math.floor(Stats.Network.ServerStatsItem["Data Ping"]:GetValue())) .. " ms"
	end)
	infoLbl.Text = string.format(
		"Players : %d\nPing    : %s\nJobId   : %s",
		#Players:GetPlayers(),
		ping,
		string.sub(tostring(game.JobId), 1, 18) .. "..."
	)
end
refreshInfo()
task.spawn(function()
	while gui.Parent do
		task.wait(2)
		pcall(refreshInfo)
	end
end)

button(MiscTab, "Copy JobId", Theme.Card, function()
	if setclipboard then
		setclipboard(tostring(game.JobId))
		getNotification("Đã copy JobId", Theme.Accent2)
	end
end)

button(MiscTab, "Rejoin server", Theme.Card, function()
	pcall(function()
		TeleportSvc:TeleportToPlaceInstance(game.PlaceId, game.JobId, LP)
	end)
	getNotification("Đang rejoin...", Theme.Accent)
end)

sectionTitle(MiscTab, "Hiệu năng")
toggle(MiscTab, "FPS Boost", function()
	return Config.Misc.FpsBoost
end, function(v)
	Config.Misc.FpsBoost = v
	setFpsCap(v and 240 or 60)
	if v then
		pcall(function()
			settings().Rendering.QualityLevel = Enum.QualityLevel.Level01
		end)
	end
	getNotification(v and "FPS Boost: ON" or "FPS Boost: OFF", Theme.Accent2)
end, "Hạ quality + mở khóa FPS")

sectionTitle(MiscTab, "Config")
button(MiscTab, "Lưu cài đặt", Theme.Card, function()
	saveConfig()
	getNotification("Đã lưu config", Theme.Accent2)
end)

button(MiscTab, "Unload script", Theme.Danger, function()
	unload()
end)

--=============================================================
-- CHARACTER HELPERS
--=============================================================
function getHum()
	local char = LP.Character
	if not char then return nil end
	return char:FindFirstChildOfClass("Humanoid")
end

function getHRP()
	local char = LP.Character
	if not char then return nil end
	return char:FindFirstChild("HumanoidRootPart")
end

function applySpeed()
	local hum = getHum()
	if hum then hum.WalkSpeed = Config.Player.Speed end
end

function applyJump()
	local hum = getHum()
	if hum then
		hum.UseJumpPower = true
		hum.JumpPower = Config.Player.Jump
	end
end

--=============================================================
-- FLY
--=============================================================
local flyBV, flyBG = nil, nil

function startFly()
	local hrp = getHRP()
	local hum = getHum()
	if not hrp or not hum then return end

	hum.PlatformStand = true

	flyBV = new("BodyVelocity", {
		MaxForce = Vector3.new(1e5, 1e5, 1e5),
		Velocity = Vector3.zero,
		P = 1250,
	}, hrp)

	flyBG = new("BodyGyro", {
		MaxTorque = Vector3.new(1e5, 1e5, 1e5),
		P = 1250,
		D = 60,
		CFrame = hrp.CFrame,
	}, hrp)
end

function stopFly()
	local hum = getHum()
	if hum then hum.PlatformStand = false end
	if flyBV then flyBV:Destroy() flyBV = nil end
	if flyBG then flyBG:Destroy() flyBG = nil end
end

--=============================================================
-- TELEPORT HELPERS
--=============================================================
function tpToPosition(pos)
	local hrp = getHRP()
	if hrp then
		hrp.CFrame = CFrame.new(pos)
		getNotification("Đã teleport", Theme.Accent2)
	else
		getNotification("Chưa có nhân vật", Theme.Danger)
	end
end

function tpToPlayer(plr)
	if plr == LP then return end
	local char = plr.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if hrp then
		tpToPosition(hrp.Position + Vector3.new(0, 3, 0))
	else
		getNotification("Người chơi chưa spawn", Theme.Danger)
	end
end

--=============================================================
-- LIGHTING
--=============================================================
local lightingBackup = nil

function applyFullbright()
	if not lightingBackup then
		lightingBackup = {
			Brightness = Lighting.Brightness,
			Ambient = Lighting.Ambient,
			OutdoorAmbient = Lighting.OutdoorAmbient,
			FogEnd = Lighting.FogEnd,
			GlobalShadows = Lighting.GlobalShadows,
		}
	end
	Lighting.Brightness = 3
	Lighting.Ambient = Color3.fromRGB(178, 178, 178)
	Lighting.OutdoorAmbient = Color3.fromRGB(178, 178, 178)
	Lighting.FogEnd = 1e6
	Lighting.GlobalShadows = false
end

function restoreLighting()
	if not lightingBackup then return end
	Lighting.Brightness = lightingBackup.Brightness
	Lighting.Ambient = lightingBackup.Ambient
	Lighting.OutdoorAmbient = lightingBackup.OutdoorAmbient
	Lighting.FogEnd = lightingBackup.FogEnd
	Lighting.GlobalShadows = lightingBackup.GlobalShadows
	lightingBackup = nil
end

--=============================================================
-- ESP ENGINE (Drawing, pool theo player)
--=============================================================
local espCache = {}

local function clearESP(plr)
	local obj = espCache[plr]
	if not obj then return end
	for _, d in next, obj do
		pcall(function() d:Remove() end)
	end
	espCache[plr] = nil
end

function clearAllESP()
	for plr in next, espCache do
		clearESP(plr)
	end
end

local function createESP()
	if not hasDrawing then return end
	local box   = Drawing.new("Square")
	local nameT = Drawing.new("Text")
	local distT = Drawing.new("Text")
	local tracer= Drawing.new("Line")
	local hpBg  = Drawing.new("Square")
	local hpFg  = Drawing.new("Square")

	box.Thickness = 1
	box.Filled = false
	box.Color = Theme.Accent

	nameT.Center = true
	nameT.Outline = true
	nameT.Size = 13
	nameT.Color = Color3.fromRGB(255, 255, 255)

	distT.Center = true
	distT.Outline = true
	distT.Size = 11
	distT.Color = Color3.fromRGB(190, 190, 205)

	tracer.Thickness = 1
	tracer.Color = Theme.Accent2

	hpBg.Filled = true
	hpBg.Color = Color3.fromRGB(20, 20, 24)

	hpFg.Filled = true
	hpFg.Color = Color3.fromRGB(70, 255, 140)

	return {
		box = box, nameT = nameT, distT = distT,
		tracer = tracer, hpBg = hpBg, hpFg = hpFg,
	}
end

local function hideESP(e)
	e.box.Visible = false
	e.nameT.Visible = false
	e.distT.Visible = false
	e.tracer.Visible = false
	e.hpBg.Visible = false
	e.hpFg.Visible = false
end

local function drawESPFor(plr)
	local obj = espCache[plr]
	if not obj then
		obj = createESP()
		if not obj then return end
		espCache[plr] = obj
	end

	local char = plr.Character
	local hum  = char and char:FindFirstChildOfClass("Humanoid")
	local hrp  = char and char:FindFirstChild("HumanoidRootPart")

	if not hum or not hrp or hum.Health <= 0
		or (Config.Visual.TeamCheck and LP.Team and plr.Team and LP.Team == plr.Team) then
		hideESP(obj)
		return
	end

	local headScreen, headOn = Camera:WorldToViewportPoint(hrp.Position + Vector3.new(0, 2.4, 0))
	local footScreen, footOn = Camera:WorldToViewportPoint(hrp.Position - Vector3.new(0, 3.0, 0))
	local rootScreen = Camera:WorldToViewportPoint(hrp.Position)

	if not headOn or not footOn then
		hideESP(obj)
		return
	end

	local heightPx = math.abs(footScreen.Y - headScreen.Y)
	local widthPx  = heightPx * 0.55

	obj.box.Visible  = Config.Visual.Box
	obj.box.Size     = Vector2.new(widthPx, heightPx)
	obj.box.Position = Vector2.new(headScreen.X - widthPx / 2, headScreen.Y)

	obj.nameT.Visible  = Config.Visual.Name
	obj.nameT.Text     = plr.Name
	obj.nameT.Position = Vector2.new(rootScreen.X, headScreen.Y - 16)

	obj.distT.Visible  = Config.Visual.Distance
	local myPos = LP.Character and LP.Character:GetPivot().Position
	local distM = myPos and (myPos - hrp.Position).Magnitude or 0
	obj.distT.Text     = string.format("[%dm]", math.floor(distM))
	obj.distT.Position = Vector2.new(rootScreen.X, footScreen.Y + 2)

	obj.tracer.Visible = Config.Visual.Tracer
	obj.tracer.From    = Vector2.new(Camera.ViewportSize.X / 2, Camera.ViewportSize.Y)
	obj.tracer.To      = Vector2.new(rootScreen.X, footScreen.Y)

	if Config.Visual.Health then
		local hpPct = math.clamp(hum.Health / math.max(hum.MaxHealth, 1), 0, 1)
		local barH  = heightPx * hpPct
		obj.hpBg.Visible = true
		obj.hpBg.Size = Vector2.new(3, heightPx)
		obj.hpBg.Position = Vector2.new(headScreen.X - widthPx / 2 - 6, headScreen.Y)
		obj.hpFg.Visible = true
		obj.hpFg.Size = Vector2.new(3, barH)
		obj.hpFg.Position = Vector2.new(headScreen.X - widthPx / 2 - 6, headScreen.Y + (heightPx - barH))
		obj.hpFg.Color = Color3.fromRGB(70, 255, 140):Lerp(Color3.fromRGB(255, 80, 80), 1 - hpPct)
	else
		obj.hpBg.Visible = false
		obj.hpFg.Visible = false
	end
end

function updateESP()
	if not hasDrawing then return end
	if not Config.Visual.ESP then return end
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= LP then
			drawESPFor(plr)
		end
	end
end

--=============================================================
-- AIMBOT
--=============================================================
local rayParams = RaycastParams.new()
pcall(function() rayParams.FilterType = Enum.RaycastFilterType.Exclude end)

local function isTeamMate(plr, check)
	if not check then return false end
	if not LP.Team or not plr.Team then return false end
	return LP.Team == plr.Team
end

local function wallBlocked(plr, targetPos)
	if not Config.Combat.WallCheck then return false end
	if not plr.Character then return false end
	rayParams.FilterDescendantsInstances = { LP.Character }
	local dir = (targetPos - Camera.CFrame.Position)
	local res = Workspace:Raycast(Camera.CFrame.Position, dir, rayParams)
	if not res then return false end
	return not res.Instance:IsDescendantOf(plr.Character)
end

local function getAimTarget()
	local cam = Camera
	local mousePos = UserInput:GetMouseLocation()
	local bestPlr, bestPos, bestDist = nil, nil, Config.Combat.FOV

	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= LP and not isTeamMate(plr, Config.Combat.TeamCheck) then
			local char = plr.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			local part = char and (char:FindFirstChild(Config.Combat.HitPart) or char:FindFirstChild("HumanoidRootPart"))
			if hum and hum.Health > 0 and part then
				local screen, onScreen = cam:WorldToViewportPoint(part.Position)
				if onScreen then
					local d = (Vector2.new(screen.X, screen.Y) - mousePos).Magnitude
					if d < bestDist and not wallBlocked(plr, part.Position) then
						bestDist = d
						bestPos = part.Position
						bestPlr = plr
					end
				end
			end
		end
	end
	return bestPlr, bestPos
end

local fovCircle = nil
if hasDrawing then
	local ok = pcall(function()
		fovCircle = Drawing.new("Circle")
		fovCircle.Thickness = 1
		fovCircle.NumSides = 60
		fovCircle.Filled = false
	end)
end

local aimKey = Enum.KeyCode.E

--=============================================================
-- MAIN LOOPS
--=============================================================
local espAcc = 0

track(RunService.RenderStepped:Connect(function(dt)
	-- FLY
	if Config.Player.Fly then
		if not flyBV then startFly() end
		if flyBV and flyBG then
			local move = Vector3.zero
			local cf = Camera.CFrame
			if UserInput:IsKeyDown(Enum.KeyCode.W) then move = move + cf.LookVector end
			if UserInput:IsKeyDown(Enum.KeyCode.S) then move = move - cf.LookVector end
			if UserInput:IsKeyDown(Enum.KeyCode.A) then move = move - cf.RightVector end
			if UserInput:IsKeyDown(Enum.KeyCode.D) then move = move + cf.RightVector end
			if UserInput:IsKeyDown(Enum.KeyCode.Space) then move = move + Vector3.new(0, 1, 0) end
			if UserInput:IsKeyDown(Enum.KeyCode.LeftControl) then move = move - Vector3.new(0, 1, 0) end
			if move.Magnitude > 0 then move = move.Unit end
			flyBV.Velocity = move * Config.Player.FlySpeed
			flyBG.CFrame = cf
		end
	elseif flyBV then
		stopFly()
	end

	-- ESP (throttle ~40fps cho nhẹ)
	espAcc = espAcc + dt
	if espAcc >= 0.025 then
		espAcc = 0
		if Config.Visual.ESP then updateESP() end
	end

	-- AIMBOT
	if Config.Combat.Aimbot then
		local aiming = UserInput:IsKeyDown(aimKey) or UserInput:IsMouseButtonPressed(Enum.UserInputType.MouseButton2)
		if aiming then
			local plr, pos = getAimTarget()
			if pos then
				local goal = CFrame.lookAt(Camera.CFrame.Position, pos)
				local alpha = 1 - math.clamp(Config.Combat.Smooth / 22, 0.02, 0.95)
				Camera.CFrame = Camera.CFrame:Lerp(goal, math.clamp(alpha * (dt * 60), 0.02, 1))
			end
		end
		if fovCircle then
			fovCircle.Visible = true
			fovCircle.Radius = Config.Combat.FOV
			fovCircle.Position = UserInput:GetMouseLocation()
			fovCircle.Color = Theme.Accent
		end
	elseif fovCircle then
		fovCircle.Visible = false
	end
end))

-- NOCLIP + duy trì speed/jump (throttle 0.25s)
local guardAcc = 0
track(RunService.Heartbeat:Connect(function(dt)
	guardAcc = guardAcc + dt
	if guardAcc < 0.25 then return end
	guardAcc = 0

	local char = LP.Character
	local hum = getHum()

	if hum then
		if math.abs(hum.WalkSpeed - Config.Player.Speed) > 0.5 then
			hum.WalkSpeed = Config.Player.Speed
		end
		if hum.UseJumpPower and math.abs(hum.JumpPower - Config.Player.Jump) > 0.5 then
			hum.JumpPower = Config.Player.Jump
		end
	end

	if Config.Player.Noclip and char then
		for _, d in next, char:GetDescendants() do
			if d:IsA("BasePart") and d.CanCollide then
				d.CanCollide = false
			end
		end
	end
end))

--=============================================================
-- CHARACTER HOOKS
--=============================================================
local charConns = {}

function hookCharacter(char)
	for _, c in next, charConns do
		if c then pcall(function() c:Disconnect() end) end
	end
	charConns = {}

	local hum = char:WaitForChild("Humanoid", 10)
	if not hum then return end

	task.wait(0.5)
	applySpeed()
	applyJump()

	if Config.Player.Fly then
		stopFly()
		task.wait(0.1)
		startFly()
	end

	table.insert(charConns, hum.StateChanged:Connect(function(_, new)
		if new == Enum.HumanoidStateType.Jumping and Config.Player.InfJump then
			task.wait(0.05)
			local h = getHum()
			if h then
				local hrp = getHRP()
				if hrp then hrp.Velocity = Vector3.new(hrp.Velocity.X, Config.Player.Jump * 0.7, hrp.Velocity.Z) end
			end
		end
	end))
end

if LP.Character then task.spawn(hookCharacter, LP.Character) end
track(LP.CharacterAdded:Connect(function(char)
	task.spawn(hookCharacter, char)
	if Config.Player.Fly then stopFly() end
end))

--=============================================================
-- ANTI-AFK
--=============================================================
track(LP.Idled:Connect(function()
	if not Config.Player.AntiAfk then return end
	pcall(function()
		local vu = game:GetService("VirtualUser")
		vu:CaptureController()
		vu:ClickButton2(Vector2.new())
	end)
end))

--=============================================================
-- DRAG + TOGGLE MENU
--=============================================================
local dragging = false
local dragStart, startPos

dragArea.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch then
		dragging = true
		dragStart = input.Position
		startPos = main.Position
	end
end)

track(UserInput.InputChanged:Connect(function(input)
	if not dragging then return end
	if input.UserInputType == Enum.UserInputType.MouseMovement
		or input.UserInputType == Enum.UserInputType.Touch then
		local delta = input.Position - dragStart
		main.Position = UDim2.new(
			startPos.X.Scale, startPos.X.Offset + delta.X,
			startPos.Y.Scale, startPos.Y.Offset + delta.Y
		)
	end
end))

track(UserInput.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch then
		dragging = false
	end
end))

track(UserInput.InputBegan:Connect(function(input, processed)
	if processed then return end
	if input.KeyCode == Enum.KeyCode.RightShift then
		main.Visible = not main.Visible
	end
end))

closeBtn.MouseButton1Click:Connect(function()
	main.Visible = false
end)

--=============================================================
-- UNLOAD
--=============================================================
function unload()
	pcall(clearAllESP)
	pcall(stopFly)
	pcall(restoreLighting)
	pcall(setFpsCap, 60)

	for _, c in next, Connections do
		pcall(function() c:Disconnect() end)
	end
	for _, c in next, charConns do
		pcall(function() c:Disconnect() end)
	end

	if fovCircle then pcall(function() fovCircle:Remove() end) end
	if gui then gui:Destroy() end

	if type(getgenv) == "function" then
		pcall(function() getgenv().ZakaHubUnload = nil end)
	end
end

if type(getgenv) == "function" then
	pcall(function() getgenv().ZakaHubUnload = unload end)
end

--=============================================================
-- BOOT
--=============================================================
switchTab("Player")
getNotification("Zaka Hub v30 đã load ✔", Theme.Accent2)

if Config.Player.Fly then startFly() end
if Config.Misc.Fullbright then applyFullbright() end

print("[Zaka Hub] v30 loaded — RightShift để ẩn/hiện menu")
