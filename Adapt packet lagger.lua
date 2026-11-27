local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local COLORS = {
    bg          = Color3.fromRGB(8, 8, 10),
    surface     = Color3.fromRGB(18, 18, 22),
    disabled    = Color3.fromRGB(28, 28, 34),
    border      = Color3.fromRGB(40, 100, 160),
    accent      = Color3.fromRGB(100, 180, 255),
    accentBright= Color3.fromRGB(150, 210, 255),
    text        = Color3.fromRGB(240, 240, 245),
    white       = Color3.fromRGB(255, 255, 255),
    black       = Color3.fromRGB(0, 0, 0),
}

local FONT = Enum.Font.GothamBlack

-- ============================================================
-- PACKET LAGGER LOGIC (unchanged)
-- ============================================================
local SRC = [==[
local RS = game:GetService("ReplicatedStorage")
local Event
do
    local ok, net = pcall(function()
        return RS:WaitForChild("Packages"):WaitForChild("Net")
    end)
    if ok and net then
        local kids = net:GetChildren()
        Event = kids[6]
    end
end
local state = { running = false, thread = nil, power = 12000, payload = nil }
-- قوة اللااجر (حجم البيلوود) — تتغير مباشرة حتى وهو شغال
local function setPower(v)
    local n = math.floor(tonumber(v) or 0)
    if n < 100 then n = 100 end
    if n > 100000 then n = 100000 end
    state.power   = n
    state.payload = table.create(n, function() end)
end
local function start()
    if state.running then return end
    if not Event then return end
    state.running = true
    if not state.payload then
        state.payload = table.create(state.power, function() end)
    end
    state.thread = task.spawn(function()
        while state.running do
            for _ = 1, 3 do
                pcall(function()
                    if Event then Event:FireServer(state.payload) end
                end)
            end
            task.wait(0.01)
        end
    end)
end
local function stop()
    state.running = false
    if state.thread then
        pcall(task.cancel, state.thread)
        state.thread = nil
    end
end
return {
    start     = start,
    stop      = stop,
    isRunning = function() return state.running end,
    setPower  = setPower,
    getPower  = function() return state.power end,
}
]==]

local loader = coroutine.create(function()
    local chunk = loadstring(SRC)
    if not chunk then return end
    local ok, result = pcall(chunk)
    if ok and type(result) == "table" then _G.__ALT = result end
end)
coroutine.resume(loader); loader = nil
local api = _G.__ALT; _G.__ALT = nil

-- 
============================================================
-- AUTO GRAB LOGIC (من Semi V3 — حق سول بالضبط)
-- half autograb: يمسك البرومبت، ينتظر HalfHoldMin، ويطلق التريجر
-- لمن يقترب من البوديوم ضمن HalfFireRange
-- ============================================================
local Steal = {
    AutoStealEnabled = false,
    StealRadius      = 55,
    StealDuration    = 0.2,
    Mode             = "half",  -- locked to half autograb
    HalfFireRange    = 10,
    HalfHoldMin      = 1.3,
    HalfHoldMax      = 2.6,
    HalfEntryDelay   = 0.3,
    Data             = {},
}

local isStealing     = false
local stealStartTime = nil
local autoConn       = nil
local autoGrabOn     = false

local function isMyPlotByName(plotName)
    local plots = workspace:FindFirstChild("Plots")
    if not plots then return false end
    local plot = plots:FindFirstChild(plotName)
    if not plot then return false end
    local sign = plot:FindFirstChild("PlotSign")
    if sign then
        local yb = sign:FindFirstChild("YourBase")
        if yb and yb:IsA("BillboardGui") then return yb.Enabled == true end
    end
    return false
end

local function findNearestPrompt()
    local char = player.Character
    if not char then return nil end
    local root = char:FindFirstChild("HumanoidRootPart") or 
char:FindFirstChild("UpperTorso") or char:FindFirstChild("Torso")
    if not root then return nil end
    local plots = workspace:FindFirstChild("Plots")
    if not plots then return nil end
    local nearest, dist = nil, math.huge
    for _, plot in ipairs(plots:GetChildren()) do
        if plot:IsA("Model") and not isMyPlotByName(plot.Name) then
            local pods = plot:FindFirstChild("AnimalPodiums")
            if pods then
                for _, pod in ipairs(pods:GetChildren()) do
                    local base = 
pod:FindFirstChild("Base")
                    local sp   = base and base:FindFirstChild("Spawn")
                    if sp then
                        local d = (sp.Position - root.Position).Magnitude
                        if d <= Steal.StealRadius and d < dist then
                            local found = nil
                            local att = sp:FindFirstChild("PromptAttachment")
                            if att then
                                for _, pr in ipairs(att:GetChildren()) do
                                    if pr:IsA("ProximityPrompt") and pr.ActionText and pr.ActionText:find("Steal") then 
found = pr end
                                end
                            end
                            if not found then
                                for _, pr in ipairs(sp:GetDescendants()) do
                                    if pr:IsA("ProximityPrompt") and pr.ActionText and pr.ActionText:find("Steal") then found = pr end
                                end
                            end
                            if found then nearest, dist = found, d end
                        end
                    end
                end
            end
        end
    end
    return nearest
end

local function _promptDist(prompt)
    local char = player.Character
    if not char then return math.huge end
    local root = char:FindFirstChild("HumanoidRootPart") or char:FindFirstChild("UpperTorso") or char:FindFirstChild("Torso")
    if not root then return math.huge end
    local part = prompt.Parent
    if part and 
part:IsA("Attachment") then part = part.Parent end
    if part and part:IsA("BasePart") then return (part.Position - root.Position).Magnitude end
    local ok, cf = pcall(function() return prompt.Parent and prompt.Parent.WorldPosition end)
    if ok and cf then return (cf - root.Position).Magnitude end
    return math.huge
end

local function executeSteal(prompt)
    if isStealing then return end
    if not Steal.Data[prompt] then
        Steal.Data[prompt] = { hold = {}, trigger = {}, ready = true }
        if getconnections then
            for _, c in ipairs(getconnections(prompt.PromptButtonHoldBegan)) do
                if c.Function then table.insert(Steal.Data[prompt].hold, c.Function) end
            end
            for _, c in ipairs(getconnections(prompt.Triggered)) do
                if c.Function then table.insert(Steal.Data[prompt].trigger, c.Function) end
            end
        end
    end
    local data = Steal.Data[prompt]
    if not data.ready then return end
    data.ready     = false
    isStealing     = true
    stealStartTime = tick()
    if Steal.Mode == "half" then
        task.spawn(function()
            for _, fn in ipairs(data.hold) do task.spawn(fn) end
            task.wait(Steal.HalfHoldMin)
            local inRange = _promptDist(prompt) <= Steal.HalfFireRange
            while true do
                local el = tick() - stealStartTime
                if el > Steal.HalfHoldMax or not prompt.Parent then break 
end
                if _promptDist(prompt) <= Steal.HalfFireRange then
                    if not inRange then task.wait(Steal.HalfEntryDelay) end
                    for _, fn in ipairs(data.trigger) do task.spawn(fn) end
                    break
                end
                task.wait()
            end
            task.wait(0.05)
            data.ready = true
            isStealing = false
        end)
    else
        task.spawn(function()
            for _, fn in ipairs(data.hold) do task.spawn(fn) end
            local el = 0
            while el < Steal.StealDuration do el = el + task.wait() end
            for _, fn in ipairs(data.trigger) do task.spawn(fn) end
            task.wait(0.05)
            data.ready = true
            isStealing = false
        end)
    end
end

local function startAutoSteal()
    if autoConn then return end
    autoConn = RunService.Heartbeat:Connect(function()
        if not Steal.AutoStealEnabled or isStealing then return end
        local p = findNearestPrompt()
        if p then executeSteal(p) end
    end)
end

local function stopAutoSteal()
    if autoConn then autoConn:Disconnect() autoConn = nil end
    isStealing = false
end

_G.AutoSteal = Steal

-- ============================================================
-- AUTO GRAB TOGGLE (زر الأوتو جراب بالإعدادات يتحكم بمنطق سول)
-- ============================================================
local function enableGrab()
    Steal.AutoStealEnabled = true
    startAutoSteal()
end

local function disableGrab()
    stopAutoSteal()
    Steal.AutoStealEnabled = false
end

-- ============================================================
-- CFRAME WALK (منطق سكربت الهوك — بدون واجهة، يتحكم فيه من الإعدادات)
-- كل خطوة: إذا اللاعب يحاول يمشي تنزاح الشخصية studs ستادات
-- على اتجاه MoveDirection، مع تصفير WalkSpeed أثناء الحركة
-- ============================================================
local CFWalk = {
    enabled = false,
    studs   = 1,     -- المسافة لكل خطوة (ستادات)
    delay   = 0.1,   -- الثواني بين كل خطوة
}
local cfWalkOn           = false
local cfRunId            = 0
local cfDefaultWalkSpeed = 16

local function cfGetParts()
    local char = player.Character
    if not char then return nil, nil end
    return char:FindFirstChildOfClass("Humanoid"), char:FindFirstChild("HumanoidRootPart")
end

local function startCFrameWalk()
    if cfWalkOn then return end
    cfWalkOn = true
    cfRunId  = cfRunId + 1
    local currentRun = cfRunId      -- 
يوقف أي لوب قديم لو اتبدل بسرعة

    local humanoid = cfGetParts()
    if humanoid and humanoid.WalkSpeed > 0 then
        cfDefaultWalkSpeed = humanoid.WalkSpeed
    end

    task.spawn(function()
        while cfWalkOn and cfRunId == currentRun do
            local hum, root = cfGetParts()
            if hum and root and hum.Health > 0 then
                local direction = hum.MoveDirection
                if direction.Magnitude > 0 
then
                    hum.WalkSpeed = 0
                    root.CFrame = root.CFrame + direction * CFWalk.studs
                else
                    hum.WalkSpeed = cfDefaultWalkSpeed
                end
            end
            task.wait(CFWalk.delay)
        end
    end)
end

local function stopCFrameWalk()
    cfWalkOn = false
    local humanoid = cfGetParts()
    if humanoid then
        humanoid.WalkSpeed = cfDefaultWalkSpeed
    end
end

-- ============================================================
-- SETTINGS PERSISTENCE (AUTO SAVE / AUTO LOAD)
-- ي حفظ: الكي بيند + مكان اللوحة + الأوتو جراب + سي فريم ووك (الباور + الستادات + الديلي)
-- ============================================================
local SETTINGS_FILE       = 
"SoulHub_Settings.txt"
local LEGACY_KEYBIND_FILE = "SoulHub_Keybind.txt"

local PACKET_POWER_MIN = 100
local PACKET_POWER_MAX = 100000
local packetPower      = 12000   -- قوة البكت لاجر (حجم البيلوود)

local savedData = {
    position  = UDim2.new(0.5, 0, 0.5, 0),
    active    = false,
    toggleKey = Enum.KeyCode.X,
}

local fileAPIsOK = (type(writefile) 
== "function" and type(readfile) == "function")

local function loadSettings()
    local data = {
        toggleKey     = nil,
        autoGrab      = false,
        cframeWalk    = false,
        packetPower   = nil,
        cfStuds       = nil,
        cfDelay       = nil,
        pos           = nil,
    }
    pcall(function()
        local raw = nil
        if isfile and isfile(SETTINGS_FILE) then
            raw = 
readfile(SETTINGS_FILE)
        end
        if raw and raw ~= "" then
            for line in raw:gmatch("[^\r\n]+") do
                local k, v = line:match("^%s*([%w_]+)%s*=%s*(.-)%s*$")
                if k == "toggleKey" then
                    data.toggleKey = v
                elseif k == "autoGrab" then
                    data.autoGrab = (v == "1")
                elseif k == "cframeWalk" then
                    data.cframeWalk = (v == "1")
                elseif k == "packetPower" 
then
                    data.packetPower = tonumber(v)
                elseif k == "cfStuds" then
                    data.cfStuds = tonumber(v)
                elseif k == "cfDelay" then
                    data.cfDelay = tonumber(v)
                elseif k == "posScaleX" then
                    data.pos = data.pos or {}
                    data.pos[1] = tonumber(v)
                elseif k == "posOffX" then
                    data.pos = data.pos or {}
                    data.pos[2] = tonumber(v)
                elseif k == "posScaleY" then
                    data.pos = data.pos or {}
                    data.pos[3] = tonumber(v)
                elseif k == "posOffY" then
                    data.pos = data.pos or {}
                    data.pos[4] = tonumber(v)
                end
            end
        elseif isfile and isfile(LEGACY_KEYBIND_FILE) then
            -- الترقيه من الملف القديم (SoulHub_Keybind.txt)
            local name = readfile(LEGACY_KEYBIND_FILE)
            if name and name ~= "" then 
data.toggleKey = name end
        end
    end)

    if data.toggleKey then
        local ok, k = pcall(function() return Enum.KeyCode[data.toggleKey] end)
        if ok and k then savedData.toggleKey = k end
    end

    if data.packetPower and data.packetPower > 0 then
        packetPower = math.clamp(math.floor(data.packetPower), PACKET_POWER_MIN, 
PACKET_POWER_MAX)
    end
    if data.cfStuds and data.cfStuds > 0 then
        CFWalk.studs = math.clamp(data.cfStuds, 0.1, 100)
    end
    if data.cfDelay and data.cfDelay > 0 then
        CFWalk.delay = math.clamp(data.cfDelay, 0.01, 1)
    end
    if data.pos and data.pos[1] and data.pos[2] and data.pos[3] and data.pos[4] then
        savedData.position = UDim2.new(data.pos[1], data.pos[2], data.pos[3], data.pos[4])
    end
    return data.autoGrab, data.cframeWalk
end

local function saveSettings()
    if not fileAPIsOK then return end
    pcall(function()
        local pos = savedData.position
        writefile(SETTINGS_FILE, table.concat({
            "toggleKey="     .. savedData.toggleKey.Name,
            "autoGrab="      .. (autoGrabOn and "1" or "0"),
            "cframeWalk="    .. (cfWalkOn and "1" or "0"),
            "packetPower="   .. 
tostring(packetPower),
            "cfStuds="       .. tostring(CFWalk.studs),
            "cfDelay="       .. tostring(CFWalk.delay),
            "posScaleX="     .. tostring(pos.X.Scale),
            "posOffX="       .. tostring(pos.X.Offset),
            "posScaleY="     .. tostring(pos.Y.Scale),
            "posOffY="       .. tostring(pos.Y.Offset),
        }, "\n"))
    end)
end

-- بنحمّل الإعدادات المحفوظة قبل ما الواجهة 
تتبني (بيرجع حالة الأوتو جراب + سي فريم ووك)
local loadedAutoGrab, loadedCFrameWalk = loadSettings()

-- نمرّر قوة البكت المحفوظة للااجر (تشتغل فوراً حتى قبل التشغيل)
if api and api.setPower then
    pcall(api.setPower, packetPower)
end

-- ============================================================
-- DIMENSIONS
-- ============================================================
local W            = 240
local MAIN_H       = 54
local PROGRESS_GAP = 14                             -- gap between main and progress bar
local PROGRESS_Y   = MAIN_H + PROGRESS_GAP          -- 68
local PROGRESS_H   = 12
local SETTINGS_Y   = PROGRESS_Y + PROGRESS_H + 6    -- 86
local SP_H         = 180                            -- 6 صفوف × 30



-- ============================================================
-- SCREEN GUI
-- ============================================================
local screenGui = Instance.new("ScreenGui")
screenGui.Name           = "SoulHubUI"
screenGui.ResetOnSpawn   = false
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screenGui.IgnoreGuiInset = true
screenGui.Parent         = playerGui

-- ============================================================
-- WRAPPER
-- ============================================================
local wrapper = Instance.new("Frame")
wrapper.Name                = "Wrapper"
wrapper.Size                = UDim2.new(0, W, 0, SETTINGS_Y + SP_H + 4)
wrapper.Position            = savedData.position
wrapper.AnchorPoint         = Vector2.new(0.5, 0)
wrapper.BackgroundTransparency = 1
wrapper.BorderSizePixel     = 0
wrapper.ClipsDescendants    = false
wrapper.Parent              = screenGui

-- ============================================================
-- MAIN FRAME  (packet lagger — isolated)
-- ============================================================
local main = Instance.new("Frame")
main.Name               = "Main"
main.Size               = UDim2.new(0, W, 0, MAIN_H)
main.Position           = UDim2.new(0, 0, 0, 0)
main.BackgroundColor3   = COLORS.bg
main.BorderSizePixel    = 0
main.ClipsDescendants   = false
main.ZIndex             = 2
main.Parent             = wrapper

local bgImage = Instance.new("ImageLabel")
bgImage.Size                = UDim2.new(1, 0, 1, 0)
bgImage.BackgroundTransparency = 1
bgImage.Image               = "rbxassetid://133795338983777"
bgImage.ImageTransparency   = 0.40
bgImage.ScaleType           = Enum.ScaleType.Crop
bgImage.ZIndex              = 2
bgImage.Parent              = main

local overlay = Instance.new("Frame")
overlay.Size                    = UDim2.new(1, 0, 1, 0)
overlay.BackgroundColor3        = COLORS.bg
overlay.BackgroundTransparency  = 0.30
overlay.BorderSizePixel         = 0
overlay.ZIndex                  = 3
overlay.Parent                  = main

local borderFrame = Instance.new("Frame")
borderFrame.Size        = UDim2.new(1, 2, 1, 2)
borderFrame.Position    = UDim2.new(0.5, 0, 0.5, 0)
borderFrame.AnchorPoint = Vector2.new(0.5, 0.5)
borderFrame.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
borderFrame.BorderSizePixel  = 0
borderFrame.ZIndex      = 1
borderFrame.Parent      = main

local borderGrad = Instance.new("UIGradient")
borderGrad.Color = ColorSequence.new({
    ColorSequenceKeypoint.new(0.00, Color3.fromRGB(10,  20,  40)),
    
ColorSequenceKeypoint.new(0.25, Color3.fromRGB(50,  120, 210)),
    ColorSequenceKeypoint.new(0.50, Color3.fromRGB(150, 210, 255)),
    ColorSequenceKeypoint.new(0.75, Color3.fromRGB(50,  120, 210)),
    ColorSequenceKeypoint.new(1.00, Color3.fromRGB(10,  20,  40)),
})
borderGrad.Rotation = 0
borderGrad.Parent   = borderFrame

local titleLabel = Instance.new("TextLabel")
titleLabel.Size               = 
UDim2.new(0, 130, 1, 0)
titleLabel.Position           = UDim2.new(0, 10, 0, 0)
titleLabel.BackgroundTransparency = 1
titleLabel.Font               = FONT
titleLabel.Text               = "Adapt Packet"
titleLabel.TextColor3         = COLORS.text
titleLabel.TextSize           = 10
titleLabel.TextXAlignment     = Enum.TextXAlignment.Left
titleLabel.TextYAlignment     = Enum.TextYAlignment.Center
titleLabel.TextWrapped        = false
titleLabel.ZIndex             = 5
titleLabel.Parent             = main

local toggleBtn = Instance.new("TextButton")
toggleBtn.Size            = UDim2.new(0, 60, 0, 28)
toggleBtn.Position        = UDim2.new(0, 138, 0.5, 0)
toggleBtn.AnchorPoint     = Vector2.new(0, 0.5)
toggleBtn.BackgroundColor3 = COLORS.disabled
toggleBtn.BorderSizePixel = 0
toggleBtn.Font            = FONT
toggleBtn.Text            = "OFF"
toggleBtn.TextColor3      = COLORS.white
toggleBtn.TextSize        = 11
toggleBtn.AutoButtonColor = false
toggleBtn.ZIndex          = 5
toggleBtn.Parent          = main

local toggleStroke = Instance.new("UIStroke")
toggleStroke.Color            = COLORS.border
toggleStroke.Thickness        = 1.4
toggleStroke.ApplyStrokeMode  = Enum.ApplyStrokeMode.Border
toggleStroke.Parent           = toggleBtn

local gearBtn = Instance.new("TextButton")
gearBtn.Size            = UDim2.new(0, 24, 0, 24)
gearBtn.Position        = 
UDim2.new(1, -32, 0.5, 0)
gearBtn.AnchorPoint     = Vector2.new(0, 0.5)
gearBtn.BackgroundColor3 = COLORS.surface
gearBtn.BorderSizePixel = 0
gearBtn.Font            = FONT
gearBtn.Text            = "⚙"
gearBtn.TextColor3      = COLORS.accentBright
gearBtn.TextSize        = 15
gearBtn.AutoButtonColor = false
gearBtn.ZIndex          = 5
gearBtn.Parent          = main

local gearStroke = Instance.new("UIStroke")
gearStroke.Color           = 
COLORS.border
gearStroke.Thickness       = 1
gearStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
gearStroke.Parent          = gearBtn

-- ============================================================
-- PROGRESS BAR  (separated + hidden by default, only when auto grab on)
-- ============================================================
local progressBg = Instance.new("Frame")
progressBg.Name             = 
"ProgressBar"
progressBg.Size             = UDim2.new(0, W, 0, PROGRESS_H)
progressBg.Position         = UDim2.new(0, 0, 0, PROGRESS_Y)
progressBg.BackgroundColor3 = COLORS.disabled
progressBg.BorderSizePixel  = 0
progressBg.ZIndex           = 2
progressBg.Visible          = false       -- hidden until auto grab enabled
progressBg.Parent           = wrapper

local progressCorner = Instance.new("UICorner")
progressCorner.CornerRadius = UDim.new(0, 6)
progressCorner.Parent       = 
progressBg

local progressStroke = Instance.new("UIStroke")
progressStroke.Color           = COLORS.border
progressStroke.Thickness       = 1
progressStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
progressStroke.Parent          = progressBg

local progressFill = Instance.new("Frame")
progressFill.Name             = "Fill"
progressFill.Size             = UDim2.new(0, 0, 1, 0)
progressFill.BackgroundColor3 = 
COLORS.accentBright
progressFill.BorderSizePixel  = 0
progressFill.ZIndex           = 3
progressFill.Parent           = progressBg

local progressFillCorner = Instance.new("UICorner")
progressFillCorner.CornerRadius = UDim.new(0, 6)
progressFillCorner.Parent       = progressFill


-- SETTINGS PANEL
-- ============================================================
local settingsPanel = Instance.new("Frame")
settingsPanel.Name              = "SettingsPanel"
settingsPanel.Size              = UDim2.new(0, W, 0, SP_H)
settingsPanel.Position          = UDim2.new(0, 0, 0, SETTINGS_Y)
settingsPanel.BackgroundColor3  = COLORS.surface
settingsPanel.BorderSizePixel   = 0
settingsPanel.Visible           = false
settingsPanel.ZIndex            = 6
settingsPanel.ClipsDescendants  = false
settingsPanel.Parent            = wrapper

local spStroke = Instance.new("UIStroke")
spStroke.Color           = COLORS.border
spStroke.Thickness       = 1
spStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
spStroke.Parent          = settingsPanel

local spBg = Instance.new("ImageLabel")
spBg.Size                  = UDim2.new(1, 0, 1, 0)
spBg.BackgroundTransparency = 1
spBg.Image                 = "rbxassetid://133795338983777"
spBg.ImageTransparency     = 0.55
spBg.ScaleType             = Enum.ScaleType.Crop
spBg.ZIndex                = 6
spBg.Parent                = settingsPanel

local spOverlay = Instance.new("Frame")
spOverlay.Size                   = UDim2.new(1, 0, 1, 0)
spOverlay.BackgroundColor3       = COLORS.surface
spOverlay.BackgroundTransparency = 0.10
spOverlay.BorderSizePixel        = 0
spOverlay.ZIndex                 = 7
spOverlay.Parent                 = settingsPanel

-- ---------- Row 1 : Toggle Key ----------
local kbLabel = Instance.new("TextLabel")
kbLabel.Size               = UDim2.new(0, 100, 0, 30)
kbLabel.Position           = UDim2.new(0, 10, 0, 0)
kbLabel.BackgroundTransparency = 1
kbLabel.Font               = FONT
kbLabel.Text               = "Toggle Key:"
kbLabel.TextColor3         = COLORS.text
kbLabel.TextSize           = 10
kbLabel.TextXAlignment     = Enum.TextXAlignment.Left
kbLabel.TextYAlignment     = Enum.TextYAlignment.Center
kbLabel.ZIndex             = 9
kbLabel.Parent             = settingsPanel

local keybindBtn = Instance.new("TextButton")
keybindBtn.Size            = UDim2.new(0, 100, 0, 24)
keybindBtn.Position        = UDim2.new(1, -110, 0, 15)
keybindBtn.AnchorPoint     = Vector2.new(0, 0.5)
keybindBtn.BackgroundColor3 = COLORS.disabled
keybindBtn.BorderSizePixel = 0
keybindBtn.Font            = FONT
keybindBtn.Text            = "[ " .. savedData.toggleKey.Name .. " ]"
keybindBtn.TextColor3      = COLORS.accentBright
keybindBtn.TextSize        = 10
keybindBtn.AutoButtonColor = false
keybindBtn.ZIndex          = 9
keybindBtn.Parent          = settingsPanel

local kbStroke = Instance.new("UIStroke")
kbStroke.Color           = COLORS.border
kbStroke.Thickness       = 1
kbStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
kbStroke.Parent          = keybindBtn

-- ---------- Row 2 : Auto Grab ----------
local agLabel = Instance.new("TextLabel")
agLabel.Size               = UDim2.new(0, 100, 0, 30)
agLabel.Position           = UDim2.new(0, 10, 0, 30)
agLabel.BackgroundTransparency = 1
agLabel.Font               = FONT
agLabel.Text               = "Auto Grab:"
agLabel.TextColor3         = COLORS.text
agLabel.TextSize           = 10
agLabel.TextXAlignment     = Enum.TextXAlignment.Left
agLabel.TextYAlignment     = 
Enum.TextYAlignment.Center
agLabel.ZIndex             = 9
agLabel.Parent             = settingsPanel

local autoGrabBtn = Instance.new("TextButton")
autoGrabBtn.Size            = UDim2.new(0, 100, 0, 24)
autoGrabBtn.Position        = UDim2.new(1, -110, 0, 45)
autoGrabBtn.AnchorPoint     = Vector2.new(0, 0.5)
autoGrabBtn.BackgroundColor3 = COLORS.disabled
autoGrabBtn.BorderSizePixel = 0
autoGrabBtn.Font            = FONT
autoGrabBtn.Text            = "OFF"
autoGrabBtn.TextColor3      = COLORS.white
autoGrabBtn.TextSize        = 10
autoGrabBtn.AutoButtonColor = false
autoGrabBtn.ZIndex          = 9
autoGrabBtn.Parent          = settingsPanel

local agStroke = Instance.new("UIStroke")
agStroke.Color           = COLORS.border
agStroke.Thickness       = 1
agStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
agStroke.Parent          = autoGrabBtn

-- ---------- Row 3 : C Frame Walk ----------
local cfLabel = Instance.new("TextLabel")
cfLabel.Size               = UDim2.new(0, 120, 0, 30)
cfLabel.Position           = UDim2.new(0, 10, 0, 60)
cfLabel.BackgroundTransparency = 1
cfLabel.Font               = FONT
cfLabel.Text               = "C Frame Walk:"
cfLabel.TextColor3         = COLORS.text
cfLabel.TextSize           = 10
cfLabel.TextXAlignment     = Enum.TextXAlignment.Left
cfLabel.TextYAlignment     = Enum.TextYAlignment.Center
cfLabel.ZIndex             = 9
cfLabel.Parent             = settingsPanel

local cfWalkBtn = Instance.new("TextButton")
cfWalkBtn.Size            = UDim2.new(0, 100, 0, 24)
cfWalkBtn.Position        = UDim2.new(1, -110, 0, 75)
cfWalkBtn.AnchorPoint     = Vector2.new(0, 0.5)
cfWalkBtn.BackgroundColor3 = COLORS.disabled
cfWalkBtn.BorderSizePixel = 0
cfWalkBtn.Font            = FONT
cfWalkBtn.Text            = "OFF"
cfWalkBtn.TextColor3      = COLORS.white
cfWalkBtn.TextSize        = 10
cfWalkBtn.AutoButtonColor = false
cfWalkBtn.ZIndex          = 9
cfWalkBtn.Parent          = settingsPanel

local cfStroke = Instance.new("UIStroke")
cfStroke.Color           = COLORS.border
cfStroke.Thickness       = 1
cfStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
cfStroke.Parent          = cfWalkBtn

-- ---------- Row 4 : Packet Power ----------
local ppLabel = Instance.new("TextLabel")
ppLabel.Size               = UDim2.new(0, 120, 0, 30)
ppLabel.Position           = UDim2.new(0, 10, 0, 90)
ppLabel.BackgroundTransparency = 1
ppLabel.Font               = FONT
ppLabel.Text               = "Packet Power:"
ppLabel.TextColor3         = COLORS.text
ppLabel.TextSize           = 10
ppLabel.TextXAlignment     = Enum.TextXAlignment.Left
ppLabel.TextYAlignment     = Enum.TextYAlignment.Center
ppLabel.ZIndex             = 9
ppLabel.Parent             = settingsPanel

local ppInput = Instance.new("TextBox")
ppInput.Size            = UDim2.new(0, 100, 0, 24)
ppInput.Position        = UDim2.new(1, -110, 0, 105)
ppInput.AnchorPoint     = Vector2.new(0, 0.5)
ppInput.BackgroundColor3 = COLORS.disabled
ppInput.BorderSizePixel = 0
ppInput.Font            = FONT
ppInput.Text            = tostring(packetPower)
ppInput.TextColor3      = COLORS.accentBright
ppInput.TextSize        = 10
ppInput.ClearTextOnFocus = false
ppInput.ZIndex          = 9
ppInput.Parent          = settingsPanel

local ppStroke = Instance.new("UIStroke")
ppStroke.Color           = COLORS.border
ppStroke.Thickness       = 1
ppStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
ppStroke.Parent          = ppInput

-- ---------- Row 5 : CF Studs ----------
local cfsLabel = Instance.new("TextLabel")
cfsLabel.Size               = UDim2.new(0, 120, 0, 30)
cfsLabel.Position           = UDim2.new(0, 10, 0, 120)
cfsLabel.BackgroundTransparency = 1
cfsLabel.Font               = FONT
cfsLabel.Text               = "CF Studs:"
cfsLabel.TextColor3         = COLORS.text
cfsLabel.TextSize           = 10
cfsLabel.TextXAlignment     = Enum.TextXAlignment.Left
cfsLabel.TextYAlignment     = Enum.TextYAlignment.Center
cfsLabel.ZIndex             = 9
cfsLabel.Parent             = settingsPanel

local cfsInput = Instance.new("TextBox")
cfsInput.Size            = UDim2.new(0, 100, 0, 24)
cfsInput.Position        = UDim2.new(1, -110, 0, 135)
cfsInput.AnchorPoint     = Vector2.new(0, 0.5)
cfsInput.BackgroundColor3 = COLORS.disabled
cfsInput.BorderSizePixel = 0
cfsInput.Font            = FONT
cfsInput.Text            = tostring(CFWalk.studs)
cfsInput.TextColor3      = COLORS.accentBright
cfsInput.TextSize        = 10
cfsInput.ClearTextOnFocus = false
cfsInput.ZIndex          = 9
cfsInput.Parent          = settingsPanel

local cfsStroke = Instance.new("UIStroke")
cfsStroke.Color           = COLORS.border
cfsStroke.Thickness       = 1
cfsStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
cfsStroke.Parent          = cfsInput

-- ---------- Row 6 : CF Delay ----------
local cfdLabel = 
Instance.new("TextLabel")
cfdLabel.Size               = UDim2.new(0, 120, 0, 30)
cfdLabel.Position           = UDim2.new(0, 10, 0, 150)
cfdLabel.BackgroundTransparency = 1
cfdLabel.Font               = FONT
cfdLabel.Text               = "CF Delay:"
cfdLabel.TextColor3         = COLORS.text
cfdLabel.TextSize           = 10
cfdLabel.TextXAlignment     = Enum.TextXAlignment.Left
cfdLabel.TextYAlignment     = Enum.TextYAlignment.Center
cfdLabel.ZIndex             = 9
cfdLabel.Parent             = 
settingsPanel

local cfdInput = Instance.new("TextBox")
cfdInput.Size            = UDim2.new(0, 100, 0, 24)
cfdInput.Position        = UDim2.new(1, -110, 0, 165)
cfdInput.AnchorPoint     = Vector2.new(0, 0.5)
cfdInput.BackgroundColor3 = COLORS.disabled
cfdInput.BorderSizePixel = 0
cfdInput.Font            = FONT
cfdInput.Text            = tostring(CFWalk.delay)
cfdInput.TextColor3      = COLORS.accentBright
cfdInput.TextSize        = 10
cfdInput.ClearTextOnFocus = false
cfdInput.ZIndex          = 9
cfdInput.Parent          = settingsPanel

local cfdStroke = Instance.new("UIStroke")
cfdStroke.Color           = COLORS.border
cfdStroke.Thickness       = 1
cfdStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
cfdStroke.Parent          = cfdInput

-- ============================================================
-- FLAGS
-- ============================================================
local active       = false
local isBinding    = false
local settingsOpen = false

-- ============================================================
-- ANIMATE BORDER + PROGRESS BAR
-- ============================================================
RunService.RenderStepped:Connect(function(dt)
    local speed = active and 180 or 55
    borderGrad.Rotation = (borderGrad.Rotation + speed * dt) % 360

    if progressBg.Visible then
        if isStealing and stealStartTime then
            local elapsed = tick() - stealStartTime
            local pct = math.clamp(elapsed / Steal.StealDuration, 0, 1)
            progressFill.Size = UDim2.new(pct, 0, 1, 0)
        else
            if progressFill.Size.X.Scale > 0 then
                progressFill.Size = UDim2.new(0, 0, 1, 0)
            end
        end
    end
end)



-- ============================================================
-- PACKET LAGGER TOGGLE
-- ============================================================
local function setActive(state)
    active = state
    if state then
        toggleBtn.BackgroundColor3 = COLORS.accentBright
        toggleStroke.Color         = COLORS.white
        toggleBtn.Text             = "ON"
        toggleBtn.TextColor3       = COLORS.black
        if api and api.start then pcall(api.start) end
    else
        toggleBtn.BackgroundColor3 = COLORS.disabled
        toggleStroke.Color         = COLORS.border
        toggleBtn.Text             = "OFF"
        toggleBtn.TextColor3       = COLORS.white
        if api and api.stop then pcall(api.stop) end
    end
end

toggleBtn.MouseButton1Click:Connect(function() setActive(not active) end)

-- ============================================================
-- AUTO GRAB TOGGLE  (داخل الإعدادات — يشغل / يطفئ أوتو جراب سول)
-- ============================================================

local function paintAutoGrab()
    if autoGrabOn then
        autoGrabBtn.BackgroundColor3 = COLORS.accentBright
        autoGrabBtn.TextColor3       = COLORS.black
        autoGrabBtn.Text             = "ON"
        agStroke.Color               = COLORS.white
    else
        autoGrabBtn.BackgroundColor3 = COLORS.disabled
        autoGrabBtn.TextColor3       = COLORS.white
        autoGrabBtn.Text             = "OFF"
        agStroke.Color               = COLORS.border
    end
end
paintAutoGrab()

autoGrabBtn.MouseButton1Click:Connect(function()
    autoGrabOn = not autoGrabOn
    progressBg.Visible = autoGrabOn
    if autoGrabOn then enableGrab() else disableGrab() end
    paintAutoGrab()
    saveSettings()   -- حفظ تلقائي لحالة الأوتو جراب
end)



-- ============================================================
-- C FRAME WALK TOGGLE  (داخل الإعدادات — تفعيل / إطفاء)
-- ============================================================
local function paintCFrameWalk()
    if cfWalkOn then
        cfWalkBtn.BackgroundColor3 = COLORS.accentBright
        cfWalkBtn.TextColor3       = COLORS.black
        cfWalkBtn.Text             = "ON"
        cfStroke.Color             = COLORS.white
    else
        cfWalkBtn.BackgroundColor3 = COLORS.disabled
        cfWalkBtn.TextColor3       = COLORS.white
        cfWalkBtn.Text             = "OFF"
        cfStroke.Color             = COLORS.border
    end
end
paintCFrameWalk()

cfWalkBtn.MouseButton1Click:Connect(function()
    if cfWalkOn then stopCFrameWalk() else startCFrameWalk() end
    paintCFrameWalk()
    saveSettings()   -- حفظ تلقائي لحالة سي فريم ووك
end)

-- ============================================================
-- GEAR → TOGGLE SETTINGS
-- ============================================================
gearBtn.MouseButton1Click:Connect(function()
    settingsOpen = not settingsOpen
    settingsPanel.Visible = settingsOpen
    gearBtn.TextColor3 = settingsOpen and COLORS.white or 
COLORS.accentBright
end)

-- ============================================================
-- KEYBIND
-- ============================================================
keybindBtn.MouseButton1Click:Connect(function()
    if isBinding then return end
    isBinding = true
    keybindBtn.Text      = "Press a key..."
    keybindBtn.TextColor3 = COLORS.white
    kbStroke.Color       = COLORS.accentBright
end)

-- ============================================================
-- PACKET POWER INPUT  (تعديل قوة البكت من الإعدادات)
-- ============================================================
ppInput.FocusLost:Connect(function()
    local val = tonumber(ppInput.Text)
    if val and val > 0 then
        packetPower = 
math.clamp(math.floor(val), PACKET_POWER_MIN, PACKET_POWER_MAX)
    end
    ppInput.Text = tostring(packetPower)
    if api and api.setPower then
        pcall(api.setPower, packetPower)   -- تطبيق القوة الجديدة فوراً حتى وهو اللااجر شغال
    end
    saveSettings()   -- حفظ تلقائي لقوة البكت
end)

-- ============================================================
-- CF STUDS / CF DELAY INPUTS  (تعديل قوة وسرعة السي فريم ووك)
-- اللوب يقرا القيم من CFWalk كل خطوة، فالتغيير يسري فوراً حتى وهو شغال
-- ============================================================
cfsInput.FocusLost:Connect(function()
    local val = tonumber(cfsInput.Text)
    if val and val > 0 then
        CFWalk.studs = math.clamp(val, 0.1, 100)
    end
    cfsInput.Text = tostring(CFWalk.studs)
    saveSettings()   -- حفظ تلقائي لستادات 
السي فريم ووك
end)

cfdInput.FocusLost:Connect(function()
    local val = tonumber(cfdInput.Text)
    if val and val > 0 then
        CFWalk.delay = math.clamp(val, 0.01, 1)
    end
    cfdInput.Text = tostring(CFWalk.delay)
    saveSettings()   -- حفظ تلقائي لديلي السي فريم ووك
end)

-- 
============================================================
-- DRAG
-- ============================================================
local dragging, dragStart, startPos = false, nil, nil

main.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1
    or input.UserInputType == Enum.UserInputType.Touch then
        dragging  = true
        dragStart = input.Position
        startPos  = wrapper.Position
    end
end)

UserInputService.InputChanged:Connect(function(input)
    if dragging and (
        input.UserInputType == Enum.UserInputType.MouseMovement or
        input.UserInputType == Enum.UserInputType.Touch
    ) then
        local delta = input.Position - dragStart
        wrapper.Position = UDim2.new(
            startPos.X.Scale, startPos.X.Offset + delta.X,
            startPos.Y.Scale, startPos.Y.Offset + delta.Y
        )
    end
end)

UserInputService.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1
    or input.UserInputType == Enum.UserInputType.Touch then
        if dragging then
            savedData.position = wrapper.Position
            saveSettings()       -- حفظ تلقائي لمكان اللوحة بعد السحب
        end
        dragging = false
    end
end)

-- ============================================================
-- GLOBAL INPUT
-- ============================================================
UserInputService.InputBegan:Connect(function(input, gameProcessed)
    if gameProcessed then return end

    if isBinding then
        if input.UserInputType == Enum.UserInputType.Keyboard
        or input.UserInputType == Enum.UserInputType.Gamepad1 then
            savedData.toggleKey  = input.KeyCode
            keybindBtn.Text      = "[ " .. savedData.toggleKey.Name .. " ]"
            keybindBtn.TextColor3 = COLORS.accentBright
            kbStroke.Color       = COLORS.border
            isBinding            = false
            saveSettings()               -- حفظ تلقائي للكي بيند وكل الإعدادات
        end
        return
    end

    if input.KeyCode == savedData.toggleKey then
        setActive(not active)
    end
end)

-- ============================================================
-- AUTO-RESUME (لو الأوتو جراب أو سي فريم ووك كانوا ON قبل ما تخرج، يرجعون شغالين لوحدهم)
-- ============================================================
if loadedAutoGrab then
    autoGrabOn = true
    progressBg.Visible = true
    enableGrab()
    paintAutoGrab()
end



-- سي فريم ووك: يرجع شغال لوحده لو كان ON قبل ما تخرج
if loadedCFrameWalk then
    startCFrameWalk()
    paintCFrameWalk()
end

-- نحدّث السرعة الافتراضية بعد كل ريسباون (عشان سي فريم ووك يرجّعها صح عند الوقوف)
player.CharacterAdded:Connect(fu
nction(character)
    local humanoid = character:WaitForChild("Humanoid")
    if humanoid.WalkSpeed > 0 then
        cfDefaultWalkSpeed = humanoid.WalkSpeed
    end
end)
