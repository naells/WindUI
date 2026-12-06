
--[[
    Stealth-X  |  Survive Indonesia
    Auto Join Game, Auto Write Word & Smart Auto Survive
]]

if not game:IsLoaded() then
    game.Loaded:Wait()
end

local LIBRARY_URL = "https://raw.getstealthx.site/lib/Library.lua"
local ACCENT_COLOR = Color3.fromRGB(255, 255, 255)
local genv = (typeof(getgenv) == "function" and getgenv()) or _G

-- Clean up any previous instance
if type(genv._StealthXSurviveCleanup) == "function" then
    pcall(genv._StealthXSurviveCleanup)
    genv._StealthXSurviveCleanup = nil
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local PathfindingService = game:GetService("PathfindingService")
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local VirtualUser = game:GetService("VirtualUser")
local HttpService = game:GetService("HttpService")

while not Players.LocalPlayer do
    task.wait()
end
local LocalPlayer = Players.LocalPlayer

local function getGuiRoots()
    local roots = {}
    if typeof(gethui) == "function" then
        local ok, r = pcall(gethui)
        if ok and typeof(r) == "Instance" then
            table.insert(roots, r)
        end
    end
    pcall(function() table.insert(roots, game:GetService("CoreGui")) end)
    pcall(function()
        local pg = LocalPlayer:FindFirstChildOfClass("PlayerGui")
        if pg then table.insert(roots, pg) end
    end)
    return roots
end

for _, root in ipairs(getGuiRoots()) do
    for _, gui in ipairs(root:GetChildren()) do
        if gui:IsA("ScreenGui") and gui.Name == "StealthX" then
            pcall(function() gui:Destroy() end)
        end
    end
    for _, name in ipairs({ "codexAlphaIcon", "stealthxIcon", "ToggleUIButton" }) do
        local found = root:FindFirstChild(name)
        if found then pcall(function() found:Destroy() end) end
    end
end

local Session = {
    Connections = {},
    Threads = {},
    Window = nil,
    Alive = true,
}

function Session:AddConnection(conn)
    if typeof(conn) == "RBXScriptConnection" then
        table.insert(self.Connections, conn)
    end
    return conn
end

function Session:AddThread(thread)
    if type(thread) == "thread" then
        table.insert(self.Threads, thread)
    end
    return thread
end

function Session:Cleanup()
    if not self.Alive then return end
    self.Alive = false

    for _, conn in ipairs(self.Connections) do
        pcall(function()
            if conn and conn.Connected then conn:Disconnect() end
        end)
    end
    table.clear(self.Connections)

    for _, th in ipairs(self.Threads) do
        pcall(function()
            if th and coroutine.status(th) ~= "dead" then task.cancel(th) end
        end)
    end
    table.clear(self.Threads)

    if self.Window and type(self.Window.Destroy) == "function" then
        pcall(function() self.Window:Destroy() end)
    end
    self.Window = nil

    if genv._StealthXSurviveCleanup == self.CleanupWrapper then
        genv._StealthXSurviveCleanup = nil
    end
    if genv._StealthXSurviveSession == self then
        genv._StealthXSurviveSession = nil
    end
end

local function cleanupWrapper()
    Session:Cleanup()
end
Session.CleanupWrapper = cleanupWrapper
genv._StealthXSurviveCleanup = cleanupWrapper
genv._StealthXSurviveSession = Session

-- Load Stealth-X UI Library
local okLib, StealthX = pcall(function()
    local chunk, compileErr = loadstring(game:HttpGet(LIBRARY_URL))
    if not chunk then error(tostring(compileErr)) end
    return chunk()
end)

if not okLib or type(StealthX) ~= "table" then
    warn("[Stealth-X Survive Indonesia] Failed to load library: " .. tostring(StealthX))
    Session:Cleanup()
    return
end

local function notify(title, content, icon, duration)
    pcall(function()
        StealthX:Notify({
            Title = title or "Survive Indonesia",
            Content = tostring(content or ""),
            Icon = icon or "info-square-bold",
            Duration = duration or 3,
        })
    end)
end

-- User settings
local Config = {
    -- Auto Join
    AutoJoin = false,
    MoveMode = "Teleport", -- "Teleport" | "Walk"
    StayOnPad = true,
    AutoReturn = false,
    ReturnTiming = "Match End", -- "Match End" | "On Eliminated"
    ReturnDelay = 2,
    -- Auto Write Word & Auto Index
    AutoWrite = false,
    AutoIndex = false,
    AutoClaimIndex = true,
    WordPriority = "Deadliest (D5 -> D3)",
    SmartHealLowHP = true,
    AvoidActiveWords = true,
    CustomWords = "caseoh, eren, goku, tsunami, gunungmeletus",
    TypingDelay = 1.0,
    -- Smart Auto Survive & Movement
    AutoSurvive = false,
    GodMode = false,
    GodModeStyle = "Ground Blink (No Float)",
    GodAltitude = 115,
    AntiRagdoll = true,
    AutoUseItems = true,
    SpeedWalk = true,
    WalkSpeed = 28,
    SeekHighGround = true,
    AutoCollectHeals = true,
    HealMethod = "Teleport & Return",
    HealThreshold = 85,
    DodgeScale = 1.2,
    -- Auto Collect Coins
    AutoCollectCoins = false,
    CoinMethod = "Teleport",
    SafeCoinOnly = true,
    CoinTPDelay = 0.25,
    -- Combat (Bantal)
    AutoBantal = false,
    BantalAutoFollow = false,
    BantalForceFollow = false,
    BantalTargetPlayer = "Near",
    BantalFollowRange = 65,
    BantalPriority = "Nearest",
    BantalTargetBots = true,
    BantalRange = 14,
    -- Session
    AntiAFK = true,
    ReloadOnTP = true,
}

local ACTIVE_PHASES = { Choosing = true, Writing = true, AfterWord = true }
local LOBBY_PHASES = { Waiting = true, Intermission = true }

local GameState = {
    Role = "Local",
    Departing = nil,
    Round = nil,
    Choices = nil,
    LastJoinAttempt = 0,
    LastReturnAttempt = 0,
    ReturnReadySince = nil,
    Walking = false,
    TpQueued = false,
    -- Writer & Index tracking
    WritingBusy = false,
    LastWriteTurn = -1,
    LastWrittenWord = "-",
    RecentWritten = {},
    ProfileLoaded = false,
    ProfileIndex = {},
    ProfileClaimed = {},
    ProfileTiers = {},
    LocalIndexed = {},
    CatalogWords = nil,
    IndexFound = 0,
    IndexTotal = 139,
    LastIndexClaimAt = 0,
    -- Survive & movement tracking
    ThreatCount = 0,
    SurviveAction = "Idle",
    OrigWalkBase = nil,
    SpeedApplied = false,
    CommittedTarget = nil,
    CommittedUntil = 0,
    LastPos = nil,
    StuckSince = nil,
    LastJumpAt = 0,
    LastPathAt = 0,
    CurrentWaypoints = nil,
    CurrentWaypointIdx = 1,
    BadSpots = {},
    DryTiles = {},
    DryTilesAt = 0,
    LiveSafeNormRadius = 115,
    HighSpots = {},
    HighSpotsAt = 0,
    OverheadText = nil,
    GodPad = nil,
    GodActive = false,
    GodOrbitAngle = 0,
    GodLastTouchClean = 0,
    GodLastBlink = 0,
    GodLastThreatScan = 0,
    GodNeedLightningDodge = false,
    WantWaterJump = false,
    LastWaterHopAt = 0,
    LastItemUseAt = 0,
    LastCoinTP = 0,
    CoinHoldUntil = 0,
    CoinCount = 0,
    LastHealTP = 0,
    HealTPBusy = false,
    LastBantalAt = 0,
    BantalBusy = false,
    ThreatCacheAt = 0,
    ThreatCache = nil,
    PathBusy = false,
}

-- Knit Services Resolver
local ServicesFolder = nil

local function findKnitServicesFolder()
    local packages = ReplicatedStorage:FindFirstChild("Packages")
    local indexFolder = packages and packages:FindFirstChild("_Index")
    if indexFolder then
        for _, child in ipairs(indexFolder:GetChildren()) do
            if child.Name:lower():find("knit", 1, true) then
                local knit = child:FindFirstChild("knit") or child
                local services = knit and knit:FindFirstChild("Services")
                if services then
                    return services
                end
            end
        end
    end
    return ReplicatedStorage:FindFirstChild("Services", true)
end

local function getServiceRemote(serviceName, kind, remoteName)
    if not ServicesFolder or not ServicesFolder.Parent then
        ServicesFolder = findKnitServicesFolder()
    end
    local service = ServicesFolder and ServicesFolder:FindFirstChild(serviceName)
    local folder = service and service:FindFirstChild(kind)
    return folder and folder:FindFirstChild(remoteName) or nil
end

local function syncRole()
    local rf = getServiceRemote("MatchHostService", "RF", "GetRole")
    if rf and rf:IsA("RemoteFunction") then
        local ok, role = pcall(function() return rf:InvokeServer() end)
        if ok and (role == "Lobby" or role == "Match" or role == "Local") then
            GameState.Role = role
        end
    end
end

local function syncRoundState()
    local rf = getServiceRemote("RoundService", "RF", "GetState")
    if rf and rf:IsA("RemoteFunction") then
        local ok, state = pcall(function() return rf:InvokeServer() end)
        if ok and type(state) == "table" then
            GameState.Round = state
        end
    end
end

local function syncChoices()
    local rf = getServiceRemote("RoundService", "RF", "GetChoices")
    if rf and rf:IsA("RemoteFunction") then
        local ok, res = pcall(function() return rf:InvokeServer() end)
        if ok and type(res) == "table" then
            GameState.Choices = res
        end
    end
end

-- Game State Helpers
local function getJoinPad()
    local lobi = workspace:FindFirstChild("LobiKampung")
    local buku = lobi and lobi:FindFirstChild("BukuIkut")
    local sampul = buku and buku:FindFirstChild("Sampul")
    return (sampul and sampul:IsA("BasePart")) and sampul or nil
end

local function isInList(list, value)
    return type(list) == "table" and table.find(list, value) ~= nil
end

local function isReadyOnPad()
    local state = GameState.Round
    return state ~= nil and isInList(state.Ready, LocalPlayer.UserId)
end

local function isInMatch()
    local state = GameState.Round
    return state ~= nil and ACTIVE_PHASES[state.Phase] == true and isInList(state.Joined, LocalPlayer.UserId)
end

local function isAliveInMatch()
    local state = GameState.Round
    if not state or (state.StartedWith or 0) <= 0 then
        return false
    end
    return isInList(state.AliveUserIds, LocalPlayer.UserId)
end

local function isLocalWriter()
    local state = GameState.Round
    if not state or state.Phase ~= "Writing" then
        return false
    end
    local uid = LocalPlayer.UserId
    if not isInList(state.Writers, uid) or not isInList(state.AliveUserIds, uid) then
        return false
    end
    local char = LocalPlayer.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if hum and hum.Health <= 0 then
        return false
    end
    local submitted = state.Submitted and state.Submitted[tostring(uid)]
    return not submitted
end

local function getActiveHazardSet()
    local set = {}
    local state = GameState.Round
    if state and type(state.Active) == "table" then
        for _, entry in ipairs(state.Active) do
            if type(entry) == "string" then
                set[entry] = true
            elseif type(entry) == "table" and type(entry.Id) == "string" then
                set[entry.Id] = true
            end
        end
    end
    local bahaya = workspace:FindFirstChild("Bahaya")
    if bahaya then
        for _, child in ipairs(bahaya:GetChildren()) do
            set[child.Name] = true
        end
    end
    return set
end

local function isPhysicallyOnPad(root, pad)
    if not root or not pad or not pad:IsDescendantOf(workspace) then
        return false
    end
    local rel = pad.CFrame:PointToObjectSpace(root.Position)
    return math.abs(rel.X) <= pad.Size.X * 0.5 + 1
        and math.abs(rel.Z) <= pad.Size.Z * 0.5 + 1
        and rel.Y > -1 and rel.Y < 12
end

local function canLeaveMatch()
    if GameState.Role ~= "Match" or GameState.Departing ~= nil then
        return false
    end
    local state = GameState.Round
    if not state then
        return false
    end
    if state.Phase == "Result" then
        return true
    end
    if Config.ReturnTiming == "On Eliminated" then
        return not isAliveInMatch() and state.Phase ~= "Waiting"
    end
    return false
end

-- Teleport Auto-Reload
local RELOAD_CFG_FILE = "StealthX_SurviveIndonesia_Reload.json"

local function saveReloadPref()
    if type(writefile) == "function" then
        pcall(function()
            writefile(RELOAD_CFG_FILE, HttpService:JSONEncode({ ReloadOnTP = Config.ReloadOnTP }))
        end)
    end
end

local function armTeleportReload()
    if not Config.ReloadOnTP or GameState.TpQueued or genv._SX_SurviveTpQueued == game.JobId then
        return
    end
    local qot = queue_on_teleport or (syn and syn.queue_on_teleport) or queueonteleport
    if type(qot) ~= "function" then
        return
    end
    GameState.TpQueued = true
    genv._SX_SurviveTpQueued = game.JobId
    saveReloadPref()
    pcall(qot, [[local g = (typeof(getgenv) == "function" and getgenv()) or _G
if g._SX_SurviveTpBoot or g._StealthXSurviveSession then return end
g._SX_SurviveTpBoot = true
if not game:IsLoaded() then game.Loaded:Wait() end
task.wait(2.5)
if g._StealthXSurviveSession then return end
local ok, cfg = pcall(function() return game:GetService("HttpService"):JSONDecode(readfile("StealthX_SurviveIndonesia_Reload.json")) end)
if not ok or cfg.ReloadOnTP ~= false then
    local fn, err = loadstring(game:HttpGet("https://raw.githubusercontent.com/naells/WindUI/refs/heads/main/src/modules/sample.luau"))
    if fn then fn() else warn("[Stealth-X Survive Reload]", err) end
end]])
end

-- =========================================================================
-- AUTO INDEX KATA ENGINE (Reads ProfileService.Index + WordCatalog.Ready)
-- =========================================================================
local IndexEngine = {}

IndexEngine.FALLBACK_CATALOG = {
    {Id="Sawit",Text="sawit",Cat="Alam"}, {Id="Kelapa",Text="kelapa",Cat="Alam"}, {Id="Bambu",Text="bambu",Cat="Alam"}, {Id="Rafflesia",Text="rafflesia",Cat="Alam"},
    {Id="Beringin",Text="beringin",Cat="Alam"}, {Id="Sawah",Text="sawah",Cat="Alam"}, {Id="Durian",Text="durian",Cat="Alam"}, {Id="Normal",Text="normal",Cat="Alam"},
    {Id="Malam",Text="malam",Cat="Alam"}, {Id="Hujan",Text="hujanderas",Cat="Alam"}, {Id="Badai",Text="badai",Cat="Alam"}, {Id="Salju",Text="salju",Cat="Alam"},
    {Id="BadaiPasir",Text="badaipasir",Cat="Alam"}, {Id="Angin",Text="angin",Cat="Alam"}, {Id="Hutan",Text="hutan",Cat="Alam"}, {Id="Banjir",Text="banjir",Cat="Bencana"},
    {Id="Gempa",Text="gempa",Cat="Bencana"}, {Id="Tsunami",Text="tsunami",Cat="Bencana"}, {Id="GunungMeletus",Text="gunung meletus",Cat="Bencana"}, {Id="PutingBeliung",Text="putingbeliung",Cat="Bencana"},
    {Id="Longsor",Text="longsor",Cat="Bencana"}, {Id="KabutAsap",Text="kabutasap",Cat="Bencana"}, {Id="Petir",Text="petir",Cat="Bencana"}, {Id="LumpurPanas",Text="lumpurpanas",Cat="Bencana"},
    {Id="PulauRuntuh",Text="pulauruntuh",Cat="Bencana"}, {Id="Kemarau",Text="kemarau",Cat="Bencana"}, {Id="Lava",Text="lava",Cat="Bencana"}, {Id="Asam",Text="asam",Cat="Bencana"},
    {Id="Kebakaran",Text="kebakaran",Cat="Bencana"}, {Id="HujanEs",Text="hujanes",Cat="Bencana"}, {Id="Kuntilanak",Text="kuntilanak",Cat="Hantu"}, {Id="Pocong",Text="pocong",Cat="Hantu"},
    {Id="Genderuwo",Text="genderuwo",Cat="Hantu"}, {Id="Tuyul",Text="tuyul",Cat="Hantu"}, {Id="WeweGombel",Text="wewegombel",Cat="Hantu"}, {Id="SundelBolong",Text="sundelbolong",Cat="Hantu"},
    {Id="BabiNgepet",Text="babingepet",Cat="Hantu"}, {Id="Leak",Text="leak",Cat="Hantu"}, {Id="SusterNgesot",Text="susterngesot",Cat="Hantu"}, {Id="Jenglot",Text="jenglot",Cat="Hantu"},
    {Id="Kuyang",Text="kuyang",Cat="Hantu"}, {Id="Banaspati",Text="banaspati",Cat="Hantu"}, {Id="JerukPurut",Text="hantujerukpurut",Cat="Hantu"}, {Id="Komodo",Text="komodo",Cat="Hewan"},
    {Id="Harimau",Text="harimau",Cat="Hewan"}, {Id="Orangutan",Text="orangutan",Cat="Hewan"}, {Id="Badak",Text="badak",Cat="Hewan"}, {Id="BadakBercula",Text="badakbercula",Cat="Hewan"},
    {Id="Kerbau",Text="kerbau",Cat="Hewan"}, {Id="Gajah",Text="gajah",Cat="Hewan"}, {Id="Monyet",Text="monyet",Cat="Hewan"}, {Id="Buaya",Text="buaya",Cat="Hewan"},
    {Id="Cendrawasih",Text="cendrawasih",Cat="Hewan"}, {Id="Tawon",Text="tawon",Cat="Hewan"}, {Id="Kecoak",Text="kecoak",Cat="Hewan"}, {Id="Tikus",Text="tikus",Cat="Hewan"},
    {Id="Sambal",Text="sambal",Cat="Makanan"}, {Id="Bakso",Text="bakso",Cat="Makanan"}, {Id="Kerupuk",Text="kerupuk",Cat="Makanan"}, {Id="Rendang",Text="rendang",Cat="Makanan"},
    {Id="Mie",Text="mie",Cat="Makanan"}, {Id="EsTeh",Text="esteh",Cat="Makanan"}, {Id="Gorengan",Text="gorengan",Cat="Makanan"}, {Id="Petai",Text="petai",Cat="Makanan"},
    {Id="GerobakBakso",Text="gerobakmangujang",Cat="Makanan"}, {Id="Seblak",Text="seblak",Cat="Makanan"}, {Id="KucingOren",Text="kucingoren",Cat="Meme"}, {Id="Telolet",Text="omteloletom",Cat="Meme"},
    {Id="EmakMatic",Text="emak matic",Cat="Meme"}, {Id="KangParkir",Text="kangparkir",Cat="Meme"}, {Id="SoundHoreg",Text="soundhoreg",Cat="Meme"}, {Id="PolisiTidur",Text="polisitidur",Cat="Meme"},
    {Id="TungSahur",Text="tungtungtungsahur",Cat="Meme"}, {Id="Bocil",Text="bocil",Cat="Meme"}, {Id="Petasan",Text="petasan",Cat="Meme"}, {Id="BalapKarung",Text="balapkarung",Cat="Meme"},
    {Id="Bajaj",Text="bajaj",Cat="Meme"}, {Id="Gravitasi",Text="gravitasi",Cat="Meme"}, {Id="Kloning",Text="kloning",Cat="Meme"}, {Id="MatiLampu",Text="matilampu",Cat="Meme"},
    {Id="SatpolPP",Text="satpolpp",Cat="Meme"}, {Id="PanjatPinang",Text="panjatpinang",Cat="Meme"}, {Id="Bansos",Text="bansos",Cat="Meme"}, {Id="KotakSuara",Text="kotaksuara",Cat="Meme"},
    {Id="Berjalan",Text="berjalan",Cat="Meme"}, {Id="PahlawanBotak",Text="pahlawanbotak",Cat="Meme"}, {Id="MBG",Text="mbg",Cat="Meme"}, {Id="Backroom",Text="backroom",Cat="Meme"},
    {Id="Kecil",Text="kecil",Cat="Meme"}, {Id="Besar",Text="besar",Cat="Meme"}, {Id="Buronan",Text="buronan",Cat="Meme"}, {Id="Angklung",Text="angklung",Cat="Musik"},
    {Id="Gamelan",Text="gamelan",Cat="Musik"}, {Id="Kendang",Text="kendang",Cat="Musik"}, {Id="Gong",Text="gong",Cat="Musik"}, {Id="Sasando",Text="sasando",Cat="Musik"},
    {Id="Kolintang",Text="kolintang",Cat="Musik"}, {Id="Suling",Text="suling",Cat="Musik"}, {Id="Caseoh",Text="caseoh",Cat="Rahasia"}, {Id="Speed",Text="ishowspeed",Cat="Rahasia"},
    {Id="Naruto",Text="naruto",Cat="Rahasia"}, {Id="Eren",Text="eren",Cat="Rahasia"}, {Id="Luffy",Text="luffy",Cat="Rahasia"}, {Id="Goku",Text="goku",Cat="Rahasia"},
    {Id="Doraemon",Text="doraemon",Cat="Rahasia"}, {Id="UpinIpin",Text="upinipin",Cat="Rahasia"}, {Id="SiUnyil",Text="siunyil",Cat="Rahasia"}, {Id="Windah",Text="windah",Cat="Rahasia"},
    {Id="Gatotkaca",Text="gatotkaca",Cat="Rahasia"}, {Id="Pika",Text="pika",Cat="Rahasia"}, {Id="FPP",Text="fpp",Cat="Rahasia"}, {Id="RatuPantai",Text="ratupantai",Cat="Rahasia"},
    {Id="MalinKundang",Text="malinkundang",Cat="Rahasia"}, {Id="Ijazah",Text="ijazah",Cat="Rahasia"}, {Id="Losi",Text="losi",Cat="Rahasia"}, {Id="Keris",Text="keris",Cat="Senjata"},
    {Id="BambuRuncing",Text="bamburuncing",Cat="Senjata"}, {Id="Ketapel",Text="ketapel",Cat="Senjata"}, {Id="Meriam",Text="meriam",Cat="Senjata"}, {Id="Kujang",Text="kujang",Cat="Senjata"},
    {Id="Sumpit",Text="sumpit",Cat="Senjata"}, {Id="Trisula",Text="trisula",Cat="Senjata"}, {Id="Monas",Text="monas",Cat="Tempat"}, {Id="Borobudur",Text="borobudur",Cat="Tempat"},
    {Id="Prambanan",Text="prambanan",Cat="Tempat"}, {Id="Pasar",Text="pasar",Cat="Tempat"}, {Id="Macet",Text="macet",Cat="Tempat"}, {Id="PosRonda",Text="posronda",Cat="Tempat"},
    {Id="Warung",Text="warung",Cat="Tempat"}, {Id="Whoosh",Text="whoosh",Cat="Tempat"}, {Id="Angkot",Text="angkot",Cat="Tempat"}, {Id="GalianProyek",Text="galianproyek",Cat="Tempat"},
    {Id="Sampah",Text="sampah",Cat="Tempat"}, {Id="Kopdes",Text="kopdes",Cat="Tempat"}, {Id="OdongOdong",Text="odongodong",Cat="Tempat"}, {Id="Ojol",Text="ojol",Cat="Tempat"},
    {Id="Kopaja",Text="kopaja",Cat="Tempat"}, {Id="PerahuGetek",Text="perahugetek",Cat="Tempat"}, {Id="Konvoi",Text="konvoi",Cat="Tempat"},
}

function IndexEngine.LoadCatalog()
    if GameState.CatalogWords and #GameState.CatalogWords > 0 then
        return GameState.CatalogWords
    end
    local loaded = {}
    local okReq, catMod = pcall(function()
        local shared = ReplicatedStorage:FindFirstChild("Shared")
        local domain = shared and shared:FindFirstChild("Domain")
        local words = domain and domain:FindFirstChild("Words")
        local mod = words and words:FindFirstChild("WordCatalog")
        if mod and mod:IsA("ModuleScript") then
            return require(mod)
        end
        return nil
    end)
    if okReq and type(catMod) == "table" and type(catMod.Ready) == "function" then
        local okReady, readyList = pcall(catMod.Ready)
        if okReady and type(readyList) == "table" and #readyList > 0 then
            for _, w in ipairs(readyList) do
                if type(w) == "table" and type(w.Id) == "string" then
                    local subText = (type(w.Aliases) == "table" and type(w.Aliases[1]) == "string" and w.Aliases[1])
                        or (type(w.Title) == "string" and w.Title:lower())
                        or w.Id:lower()
                    loaded[#loaded + 1] = {
                        Id = w.Id,
                        Text = subText,
                        Cat = tostring(w.Category or "Other"),
                        Danger = tonumber(w.Danger) or 1,
                    }
                end
            end
        end
    end
    if #loaded == 0 then
        loaded = IndexEngine.FALLBACK_CATALOG
    end
    GameState.CatalogWords = loaded
    GameState.IndexTotal = #loaded
    return loaded
end

function IndexEngine.IsIndexed(wordId)
    if not wordId then return false end
    if GameState.LocalIndexed[wordId] then return true end
    local cnt = GameState.ProfileIndex[wordId]
    return type(cnt) == "number" and cnt > 0
end

function IndexEngine.RecomputeStats()
    local catalog = IndexEngine.LoadCatalog()
    local found = 0
    for _, w in ipairs(catalog) do
        if IndexEngine.IsIndexed(w.Id) then
            found = found + 1
        end
    end
    GameState.IndexFound = found
    GameState.IndexTotal = #catalog
end

function IndexEngine.ApplyProfileData(data)
    if type(data) ~= "table" then return end
    if type(data.Index) == "table" then
        GameState.ProfileIndex = data.Index
        GameState.ProfileLoaded = true
    end
    if type(data.IndexClaimed) == "table" then
        GameState.ProfileClaimed = data.IndexClaimed
    end
    if type(data.IndexTiers) == "table" then
        GameState.ProfileTiers = data.IndexTiers
    end
    IndexEngine.RecomputeStats()
end

function IndexEngine.SyncProfile()
    local rf = getServiceRemote("ProfileService", "RF", "GetData")
    if rf and rf:IsA("RemoteFunction") then
        local ok, data = pcall(function() return rf:InvokeServer() end)
        if ok and type(data) == "table" then
            IndexEngine.ApplyProfileData(data)
            return true
        end
    end
    IndexEngine.RecomputeStats()
    return false
end

function IndexEngine.GetMissingWords()
    local catalog = IndexEngine.LoadCatalog()
    local catCounts = {}
    for _, w in ipairs(catalog) do
        local c = catCounts[w.Cat]
        if not c then
            c = { Found = 0, Total = 0 }
            catCounts[w.Cat] = c
        end
        c.Total = c.Total + 1
        if IndexEngine.IsIndexed(w.Id) then
            c.Found = c.Found + 1
        end
    end

    -- Prioritize categories closest to unlocking their next coin milestone (25% / 50% / 75% / 100%)
    local catNeedNext = {}
    for catId, info in pairs(catCounts) do
        local needBest = 999
        for _, pct in ipairs({ 25, 50, 75, 100 }) do
            local target = math.ceil(info.Total * (pct / 100))
            if info.Found < target then
                needBest = target - info.Found
                break
            end
        end
        catNeedNext[catId] = needBest
    end

    local missing = {}
    for _, w in ipairs(catalog) do
        if not IndexEngine.IsIndexed(w.Id) then
            missing[#missing + 1] = {
                Id = w.Id,
                Text = w.Text,
                Cat = w.Cat,
                Danger = w.Danger or 1,
                IsIndexTarget = true,
                Once = (w.Id == "Warung"),
                CatNeed = catNeedNext[w.Cat] or 999,
            }
        end
    end

    table.sort(missing, function(a, b)
        if a.CatNeed ~= b.CatNeed then
            return a.CatNeed < b.CatNeed
        end
        return a.Id < b.Id
    end)

    return missing
end

function IndexEngine.ClaimAll(manual)
    local now = os.clock()
    if not manual and (now - GameState.LastIndexClaimAt) < 10 then
        return 0
    end
    GameState.LastIndexClaimAt = now
    local rf = getServiceRemote("ProfileService", "RF", "ClaimIndex")
    if not rf or not rf:IsA("RemoteFunction") then
        if manual then notify("Auto Index", "ProfileService ClaimIndex unavailable.", "warning", 2.5) end
        return 0
    end

    local catalog = IndexEngine.LoadCatalog()
    local catStats = {}
    for _, w in ipairs(catalog) do
        local st = catStats[w.Cat]
        if not st then
            st = { Found = 0, Total = 0 }
            catStats[w.Cat] = st
        end
        st.Total = st.Total + 1
        if IndexEngine.IsIndexed(w.Id) then
            st.Found = st.Found + 1
        end
    end

    local claimedCount = 0
    for catId, st in pairs(catStats) do
        if st.Total > 0 and st.Found > 0 then
            local hasPending = false
            for _, pct in ipairs({ 25, 50, 75, 100 }) do
                local need = math.ceil(st.Total * (pct / 100))
                local tierKey = catId .. ":" .. tostring(pct)
                local already = (GameState.ProfileTiers[tierKey] == true) or (pct == 100 and GameState.ProfileClaimed[catId] == true)
                if st.Found >= need and not already then
                    hasPending = true
                    break
                end
            end
            if hasPending or manual then
                local ok, res = pcall(function() return rf:InvokeServer(catId, "All") end)
                if ok and res and (res == true or (type(res) == "table" and (res.Ok or (tonumber(res.Coins) or 0) > 0))) then
                    claimedCount = claimedCount + 1
                end
            end
        end
    end

    if claimedCount > 0 then
        IndexEngine.SyncProfile()
        notify("Auto Index", "Claimed index rewards for " .. tostring(claimedCount) .. " category!", "check", 3)
    elseif manual then
        notify("Auto Index", "No unclaimed index rewards right now.", "info", 2.5)
    end
    return claimedCount
end

-- =========================================================================
-- AUTO WRITE WORD ENGINE (Ranked by Live Catalog Danger & Combat Impact)
-- =========================================================================
local WordEngine = {}

-- Ranked priority tables verified from live catalog (Ready = true, non-Next)
WordEngine.DEADLIEST = {
    -- S+ Tier (Danger 5 - Immune bosses & island-wide wipeout)
    { Id = "Caseoh",        Text = "caseoh",            Danger = 5 }, -- Immune giant eating buildings & players
    { Id = "Eren",          Text = "eren",              Danger = 5 }, -- Immune 40-stud Titan smashing walls
    { Id = "Goku",          Text = "goku",              Danger = 5 }, -- 220 HP energy beam sweep
    { Id = "Tsunami",       Text = "tsunami",           Danger = 5 }, -- Massive island-wide wave
    { Id = "GunungMeletus", Text = "gunungmeletus",     Danger = 5 }, -- 48s eruption: 30 dmg bombs + lava pools
    -- S Tier (Danger 4 - High damage, shrink map, fast chasers)
    { Id = "PulauRuntuh",   Text = "pulauruntuh",       Danger = 4 }, -- Permanently collapses outer island
    { Id = "Whoosh",        Text = "whoosh",            Danger = 4 }, -- 80s 115-speed train (45 dmg, 95 kb)
    { Id = "PutingBeliung", Text = "putingbeliung",     Danger = 4 }, -- Multi-tornado suction
    { Id = "BadakBercula",  Text = "badakbercula",      Danger = 4 }, -- 150-speed charger (35 dmg, 110 kb, 90% aim)
    { Id = "RatuPantai",    Text = "ratupantai",        Danger = 4 }, -- Lethal southern sea wave
    { Id = "Petir",         Text = "petir",             Danger = 4 }, -- Strikes high-ground campers
    { Id = "Gatotkaca",     Text = "gatotkaca",         Danger = 4 }, -- 220 HP aerial bombardment
    { Id = "Sawit",         Text = "sawit",             Danger = 4 }, -- 44s falling bunches (35 dmg)
    { Id = "Speed",         Text = "ishowspeed",        Danger = 4 }, -- 20-speed persistent chaser
    { Id = "Genderuwo",     Text = "genderuwo",         Danger = 4 }, -- 320 HP giant boss
    { Id = "Naruto",        Text = "naruto",            Danger = 4 }, -- 11 clones + shuriken barrage
    { Id = "Luffy",         Text = "luffy",             Danger = 4 }, -- Long-range rubber punch
    { Id = "SoundHoreg",    Text = "soundhoreg",        Danger = 4 }, -- Huge shockwave push
    { Id = "TungSahur",     Text = "tungtungtungsahur", Danger = 4 }, -- Persistent chaser (140 HP)
    { Id = "Harimau",       Text = "harimau",           Danger = 4 }, -- 14-speed persistent chaser (18 dmg)
    { Id = "Komodo",        Text = "komodo",            Danger = 4 }, -- 2 venomous chasers
    { Id = "Leak",          Text = "leak",              Danger = 4 }, -- Flying fireball mask
    { Id = "Kuyang",        Text = "kuyang",            Danger = 4 }, -- Flying ambush head
    { Id = "Gong",          Text = "gong",              Danger = 4 }, -- Shockwave knockback
    -- A Tier (Danger 3 - Strong area denial & persistent pressure)
    { Id = "Petasan",       Text = "petasan",           Danger = 3 }, -- 8 homing bombs (35 dmg, 90 kb)
    { Id = "Gempa",         Text = "gempa",             Danger = 3 }, -- 30 dmg cracks + 55 launch
    { Id = "EmakMatic",     Text = "emakmatic",         Danger = 3 }, -- 4 erratic bikes (25 dmg, 85 kb)
    { Id = "Kuntilanak",    Text = "kuntilanak",        Danger = 3 }, -- Haunts until match end (20 dmg)
    { Id = "SatpolPP",      Text = "satpolpp",          Danger = 3 }, -- 21-speed officers targeting campers
    { Id = "Banjir",        Text = "banjir",            Danger = 3 }, -- 40s flood across island
    { Id = "MalinKundang",  Text = "malinkundang",      Danger = 3 }, -- Petrifies players to stone
    { Id = "Gajah",         Text = "gajah",             Danger = 3 }, -- 450 HP building smasher
    { Id = "HujanEs",       Text = "hujanes",           Danger = 3 }, -- Hailstorm + slippery ice
    { Id = "Kebakaran",     Text = "kebakaran",         Danger = 3 }, -- Spreading fire tiles
    { Id = "LumpurPanas",   Text = "lumpurpanas",       Danger = 3 }, -- Expanding hot mud
    { Id = "Asam",          Text = "asam",              Danger = 3 }, -- Periodic acid rain
    { Id = "WeweGombel",    Text = "wewegombel",        Danger = 3 }, -- 280 HP kidnapper
    { Id = "Badak",         Text = "badak",             Danger = 3 }, -- 122-speed charger (25 dmg, 90 kb)
    { Id = "Pika",          Text = "pika",              Danger = 3 }, -- Lightning on clustered players
}

WordEngine.SECRETS = {
    { Id = "Caseoh",        Text = "caseoh",            Danger = 5 },
    { Id = "Eren",          Text = "eren",              Danger = 5 },
    { Id = "Goku",          Text = "goku",              Danger = 5 },
    { Id = "Speed",         Text = "ishowspeed",        Danger = 4 },
    { Id = "Naruto",        Text = "naruto",            Danger = 4 },
    { Id = "Luffy",         Text = "luffy",             Danger = 4 },
    { Id = "Gatotkaca",     Text = "gatotkaca",         Danger = 4 },
    { Id = "RatuPantai",    Text = "ratupantai",        Danger = 4 },
    { Id = "TungSahur",     Text = "tungtungtungsahur", Danger = 4 },
    { Id = "MalinKundang",  Text = "malinkundang",      Danger = 3 },
    { Id = "Pika",          Text = "pika",              Danger = 3 },
    { Id = "Windah",        Text = "windah",            Danger = 3 },
}

WordEngine.SURVIVAL = {
    { Id = "Warung",        Text = "warung",            Danger = 1, Once = true }, -- Full heal for first entry
    { Id = "GerobakBakso",  Text = "gerobakmangujang",  Danger = 0 },              -- 18 bowls, +30 HP each
    { Id = "Normal",        Text = "normal",            Danger = 0 },              -- Clears flood/weather/gravity
    { Id = "Bansos",        Text = "bansos",            Danger = 2 },              -- Crates: +30 HP / +25 coins
    { Id = "PahlawanBotak", Text = "pahlawanbotak",     Danger = 1 },              -- One-punch weapon vs monsters
    { Id = "PanjatPinang",  Text = "panjatpinang",      Danger = 1 },              -- +40 coins & 35% extra life
    { Id = "Losi",          Text = "losi",              Danger = 1 },              -- Free coins from cat
    { Id = "PerahuGetek",   Text = "perahugetek",       Danger = 1 },              -- Bamboo raft for flood
    { Id = "Kopdes",        Text = "kopdes",            Danger = 1 },              -- Shelter building
}

WordEngine.DANGER_BY_ID = {}
for _, list in ipairs({ WordEngine.DEADLIEST, WordEngine.SECRETS, WordEngine.SURVIVAL }) do
    for _, item in ipairs(list) do
        WordEngine.DANGER_BY_ID[item.Id] = item.Danger
    end
end

local CLEARABLE_BY_NORMAL = {
    Banjir = true, Tsunami = true, Asam = true, Kebakaran = true,
    HujanEs = true, Salju = true, Badai = true, BadaiPasir = true,
    Gravitasi = true, KabutAsap = true, MatiLampu = true,
}

function WordEngine.BuildCandidates()
    local list = {}
    local seen = {}
    local activeSet = getActiveHazardSet()
    local state = GameState.Round
    local onceUsed = state and state.OnceUsed or {}

    local function push(entry, allowActive)
        if not entry or not entry.Text or entry.Text == "" then return end
        local key = entry.Text:lower()
        if seen[key] then return end
        if entry.Once and entry.Id and isInList(onceUsed, entry.Id) then return end
        if (not allowActive) and Config.AvoidActiveWords and entry.Id and activeSet[entry.Id] then return end
        seen[key] = true
        list[#list + 1] = entry
    end

    -- Auto Index Kata: prioritize words NOT yet obtained in Buku Kata / Profile.Index!
    if Config.AutoIndex then
        if not GameState.ProfileLoaded then
            IndexEngine.SyncProfile()
        end
        local missing = IndexEngine.GetMissingWords()
        -- First pass: un-indexed words not currently active
        for _, item in ipairs(missing) do
            push(item, false)
        end
        -- Second pass: if remaining missing words happen to be active, still allow them
        if #list == 0 and #missing > 0 then
            for _, item in ipairs(missing) do
                push(item, true)
            end
        end
    end

    -- Emergency low-HP survival override (when not mid-index OR when HP is critically low <= 40%)
    local char = LocalPlayer.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    local hpFrac = (hum and hum.Health > 0) and (hum.Health / math.max(1, hum.MaxHealth)) or 1
    local lowHpThresh = Config.AutoIndex and 0.40 or 0.50
    if Config.SmartHealLowHP and hum and hum.Health > 0 and hpFrac <= lowHpThresh then
        local hasClearable = false
        for id in pairs(CLEARABLE_BY_NORMAL) do
            if activeSet[id] then hasClearable = true break end
        end
        local healEntries = { WordEngine.SURVIVAL[1], WordEngine.SURVIVAL[2] }
        if hasClearable then table.insert(healEntries, WordEngine.SURVIVAL[3]) end
        table.insert(healEntries, WordEngine.SURVIVAL[4])
        -- Insert emergency heals at front if critical
        for idx = #healEntries, 1, -1 do
            local e = healEntries[idx]
            if e and e.Text and not seen[e.Text:lower()] then
                if not (e.Once and e.Id and isInList(onceUsed, e.Id)) then
                    seen[e.Text:lower()] = true
                    table.insert(list, 1, e)
                end
            end
        end
    end

    if Config.WordPriority == "Custom List" then
        for raw in tostring(Config.CustomWords or ""):gmatch("[^,;\r\n]+") do
            local clean = raw:gsub("^%s+", ""):gsub("%s+$", "")
            if clean ~= "" then
                push({ Id = nil, Text = clean, Danger = 5 })
            end
        end
        for _, item in ipairs(WordEngine.DEADLIEST) do push(item) end
    elseif Config.WordPriority == "Secret & Bosses" then
        for _, item in ipairs(WordEngine.SECRETS) do push(item) end
        for _, item in ipairs(WordEngine.DEADLIEST) do push(item) end
    elseif Config.WordPriority == "Survival & Heal" then
        for _, item in ipairs(WordEngine.SURVIVAL) do push(item) end
        for _, item in ipairs(WordEngine.DEADLIEST) do push(item) end
    else
        -- Deadliest (D5 -> D4 -> D3)
        for _, item in ipairs(WordEngine.DEADLIEST) do push(item) end
    end

    -- Preserve Auto Index targets strictly ahead of normal words; vary recently written normal words
    table.sort(list, function(a, b)
        local ia = a.IsIndexTarget == true
        local ib = b.IsIndexTarget == true
        if ia ~= ib then
            return ia
        end
        local ra = GameState.RecentWritten[a.Text:lower()] or 0
        local rb = GameState.RecentWritten[b.Text:lower()] or 0
        if (ra > 0) ~= (rb > 0) then
            return ra == 0
        end
        return false
    end)

    return list
end

function WordEngine.SubmitBestChoice()
    syncChoices()
    local cData = GameState.Choices
    local choices = cData and cData.Choices
    if type(choices) ~= "table" or #choices == 0 then
        return false, nil
    end
    local best = choices[1]
    local bestScore = -1
    for _, ch in ipairs(choices) do
        local sc = WordEngine.DANGER_BY_ID[ch.Id] or 1
        if sc > bestScore then
            bestScore = sc
            best = ch
        end
    end
    local rf = getServiceRemote("RoundService", "RF", "SubmitChoice")
    if rf and rf:IsA("RemoteFunction") and best and best.Id then
        local ok, res = pcall(function() return rf:InvokeServer(best.Id) end)
        if ok and type(res) == "table" and res.Ok then
            return true, tostring(best.Text or best.Id)
        end
    end
    return false, nil
end

function WordEngine.PerformWrite(manual)
    if GameState.WritingBusy then return false end
    if not isLocalWriter() then
        if manual then notify("Auto Write", "It is not your writing turn right now.", "info", 2.5) end
        return false
    end

    GameState.WritingBusy = true
    local turn = GameState.Round and GameState.Round.Turn or 0
    local submitRF = getServiceRemote("RoundService", "RF", "SubmitWord")
    local typingRE = getServiceRemote("RoundService", "RE", "TypingInput")

    -- Mode: Suggested Choices (skip if AutoIndex still has missing words to unlock!)
    local hasMissingIndex = Config.AutoIndex and (GameState.IndexFound < GameState.IndexTotal)
    if Config.WordPriority == "Suggested Choices" and not hasMissingIndex then
        if Config.TypingDelay > 0 then
            task.wait(math.min(Config.TypingDelay, 2.5))
        end
        if Session.Alive and isLocalWriter() then
            local okChoice, label = WordEngine.SubmitBestChoice()
            if okChoice then
                GameState.LastWriteTurn = turn
                GameState.LastWrittenWord = label or "Choice"
                GameState.WritingBusy = false
                return true
            end
        end
    end

    local candidates = WordEngine.BuildCandidates()
    local submitted = false

    if submitRF and submitRF:IsA("RemoteFunction") then
        for i = 1, math.min(#candidates, 8) do
            if not Session.Alive or not isLocalWriter() then break end
            local entry = candidates[i]
            local word = entry.Text

            -- Natural progressive typing simulation on the first candidate
            if i == 1 and Config.TypingDelay > 0 and typingRE and typingRE:IsA("RemoteEvent") then
                local steps = math.clamp(#word, 2, 6)
                local stepWait = Config.TypingDelay / steps
                for s = 1, steps do
                    if not Session.Alive or not isLocalWriter() then break end
                    local sliceLen = math.max(1, math.floor(#word * (s / steps)))
                    pcall(function() typingRE:FireServer(word:sub(1, sliceLen)) end)
                    task.wait(stepWait)
                end
            elseif i == 1 and Config.TypingDelay > 0 then
                task.wait(Config.TypingDelay)
            end

            if not Session.Alive or not isLocalWriter() then break end
            local ok, res = pcall(function() return submitRF:InvokeServer(word) end)
            if ok and type(res) == "table" and res.Ok then
                GameState.LastWriteTurn = turn
                GameState.LastWrittenWord = (entry.IsIndexTarget and "[NEW] " or "") .. word:upper()
                GameState.RecentWritten[word:lower()] = os.clock()
                if entry.Id then
                    GameState.LocalIndexed[entry.Id] = true
                    IndexEngine.RecomputeStats()
                end
                if Config.AutoClaimIndex then
                    task.spawn(function()
                        task.wait(1.0)
                        IndexEngine.SyncProfile()
                        IndexEngine.ClaimAll(false)
                    end)
                end
                submitted = true
                break
            end
            task.wait(0.12)
        end
    end

    -- Emergency fallback to choices if all SubmitWord attempts were rejected
    if not submitted and Session.Alive and isLocalWriter() then
        local okChoice, label = WordEngine.SubmitBestChoice()
        if okChoice then
            GameState.LastWriteTurn = turn
            GameState.LastWrittenWord = label or "Choice"
            submitted = true
        end
    end

    GameState.WritingBusy = false
    return submitted
end

-- =========================================================================
-- SMART AUTO SURVIVE ENGINE (Walk-To Hazard Avoidance + High Ground + Sprint)
-- =========================================================================
local SurviveEngine = {}

SurviveEngine.VOLCANO = Vector2.new(-34, -44)
SurviveEngine.VOLCANO_RADIUS = 36
SurviveEngine.BAY_ANGLE = 1.2217304763960306
SurviveEngine.RINGS = { 8, 15, 23, 32 }
SurviveEngine.ANGLES = 12
SurviveEngine.RIVER_POINTS = {
    Vector2.new(-14, -2),
    Vector2.new(-4, 26),
    Vector2.new(12, 54),
    Vector2.new(26, 76),
    Vector2.new(34, 94),
}

-- Exact IslandLayout coastline math so we never cross into the ocean or bay
local function islandEdgeFactor(angle)
    local outer = math.cos(angle * 2) * 0.07 + 0.9 + math.sin(angle * 3 + 1.1) * 0.03
    local v = ((angle - SurviveEngine.BAY_ANGLE + math.pi) % (math.pi * 2) - math.pi) / 0.24
    return outer - math.exp(-v * v) * 0.32
end

local function islandNormalizedRadius(x, z)
    local r = math.sqrt(x * x + z * z)
    if r < 1e-4 then return 0 end
    return r / math.max(0.35, islandEdgeFactor(math.atan2(z, x)))
end

local function getLiveWaterSurfaceY(activeSet)
    local waterY = -0.35
    local char = LocalPlayer.Character
    local attrChar = char and char:GetAttribute("PermukaanAir")
    if typeof(attrChar) == "number" then
        waterY = math.max(waterY, attrChar)
    end
    local attrWs = workspace:GetAttribute("PermukaanAir")
    if typeof(attrWs) == "number" then
        waterY = math.max(waterY, attrWs)
    end
    local bahaya = workspace:FindFirstChild("Bahaya")
    if bahaya then
        for _, name in ipairs({ "Banjir", "Tsunami", "Lava", "LumpurPanas" }) do
            local f = bahaya:FindFirstChild(name)
            if f then
                if name == "Lava" then
                    -- Lava comes in 3 waves up to Y=2.0 -> keep safe floor above Y=3.2 for the entire Lava event!
                    waterY = math.max(waterY, 3.2)
                elseif name == "Banjir" then
                    waterY = math.max(waterY, 5.2)
                end
                for _, p in ipairs(f:GetDescendants()) do
                    if p:IsA("BasePart") and math.max(p.Size.X, p.Size.Z) >= 50 then
                        local top = p.Position.Y + p.Size.Y * 0.5
                        if top > waterY and top < 60 then
                            waterY = top
                        end
                    end
                end
            end
        end
    end
    if activeSet then
        if activeSet.Lava then waterY = math.max(waterY, 3.2) end
        if activeSet.Banjir then waterY = math.max(waterY, 5.2) end
        if activeSet.Tsunami then waterY = math.max(waterY, 5.5) end
    end
    return waterY
end

local function isPlayerInWater(char, root, hum, waterY)
    if char:GetAttribute("Berenang") == true or char:GetAttribute("Tenggelam") == true or char:GetAttribute("Mengarung") == true then
        return true
    end
    local napas = char:GetAttribute("Napas")
    if typeof(napas) == "number" and napas < 0.85 then
        return true
    end
    local st = hum:GetState()
    if st == Enum.HumanoidStateType.Swimming then
        return true
    end
    return (root.Position.Y - 2.6) <= (waterY + 0.2)
end

local HIGH_GROUND_HAZARDS = {
    Banjir = true, Tsunami = true, Lava = true, RatuPantai = true, LumpurPanas = true,
}

local SHELTER_HAZARDS = {
    Asam = true, HujanEs = true,
}

local KEEP_MOVING_HAZARDS = {
    SatpolPP = true, Salju = true, Petasan = true, Kuntilanak = true,
}

-- Read live overhead BillboardGui prompts/challenges directly from Character / PlayerGui
local function readOverheadChallenge(char, waterY, activeSet)
    local result = {
        RawText = nil,
        NeedHighGround = false,
        EscapeWater = false,
        NeedWarm = false,
        NeedShelter = false,
        KeepMoving = false,
        StayLow = false,
    }

    local function inspectBillboard(bb)
        if not bb or not bb:IsA("BillboardGui") or not bb.Enabled then return end
        for _, d in ipairs(bb:GetDescendants()) do
            if d:IsA("TextLabel") and d.Visible and d.TextTransparency < 0.95 then
                local txt = d.Text
                if type(txt) == "string" and #txt >= 4 then
                    local up = txt:upper()
                    if up:find("TEMPAT TINGGI", 1, true) or up:find("NAIK KE TEMPAT", 1, true) then
                        result.RawText = "NAIK KE TEMPAT TINGGI!"
                        result.NeedHighGround = true
                    elseif up:find("NAIK KE PULAU", 1, true) then
                        result.RawText = result.RawText or "NAIK KE PULAU!"
                        result.EscapeWater = true
                    elseif up:find("NAIK KE DARAT", 1, true) then
                        result.RawText = result.RawText or "NAIK KE DARAT!"
                        result.EscapeWater = true
                    elseif up:find("OKSIGEN", 1, true) then
                        result.RawText = result.RawText or "OKSIGEN HABIS"
                        result.EscapeWater = true
                        if waterY > 0.8 then result.NeedHighGround = true end
                    elseif up:find("KEDINGINAN", 1, true) or up == "DINGIN" then
                        result.RawText = result.RawText or up
                        result.NeedWarm = true
                    elseif up:find("KETIDURAN", 1, true) or up:find("NGANTUK", 1, true) then
                        result.RawText = result.RawText or "NGANTUK!"
                        result.KeepMoving = true
                    end
                end
            end
        end
    end

    -- 1) Check BillboardGuis parented inside Character (server-created signs like FLOOD_SIGN / SEA_SIGN)
    for _, desc in ipairs(char:GetDescendants()) do
        if desc:IsA("BillboardGui") then
            inspectBillboard(desc)
        end
    end

    -- 2) Check PlayerGui BillboardGuis adorned to Character (Roact presenters: ColdPresenter, OxygenPresenter, etc.)
    local pgui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if pgui then
        for _, child in ipairs(pgui:GetChildren()) do
            if child:IsA("BillboardGui") and child.Adornee and child.Adornee:IsDescendantOf(char) then
                inspectBillboard(child)
            elseif child:IsA("ScreenGui") and child.Enabled then
                if child.Name == "TidurUi" then
                    result.KeepMoving = true
                    result.RawText = result.RawText or "KETIDURAN!"
                end
                for _, sub in ipairs(child:GetChildren()) do
                    if sub:IsA("BillboardGui") and sub.Adornee and sub.Adornee:IsDescendantOf(char) then
                        inspectBillboard(sub)
                    end
                end
            end
        end
    end

    -- 3) Combine with authoritative Character/Workspace attributes & active hazards
    if waterY > 0.85 then
        result.NeedHighGround = true
        result.RawText = result.RawText or "NAIK KE TEMPAT TINGGI!"
    end
    if Config.SeekHighGround then
        for id in pairs(HIGH_GROUND_HAZARDS) do
            if activeSet[id] then
                result.NeedHighGround = true
                result.RawText = result.RawText or "NAIK KE TEMPAT TINGGI!"
                break
            end
        end
    end
    local coldAttr = char:GetAttribute("Dingin")
    local cuaca = workspace:GetAttribute("Cuaca")
    if (typeof(coldAttr) == "number" and coldAttr > 0.1) or cuaca == "Salju" or activeSet.Salju then
        result.NeedWarm = true
        result.NeedShelter = true
        result.KeepMoving = true
        result.RawText = result.RawText or "KEDINGINAN!"
    end
    if cuaca == "Asam" or cuaca == "HujanEs" then
        result.NeedShelter = true
    end
    for id in pairs(SHELTER_HAZARDS) do
        if activeSet[id] then
            result.NeedShelter = true
            break
        end
    end
    local ngantuk = char:GetAttribute("Ngantuk")
    if ngantuk == true or (typeof(ngantuk) == "number" and ngantuk > 0) or activeSet.Buta then
        result.KeepMoving = true
        result.RawText = result.RawText or "TERUS GERAK!"
    end
    for id in pairs(KEEP_MOVING_HAZARDS) do
        if activeSet[id] then
            result.KeepMoving = true
            break
        end
    end
    if (activeSet.Petir or cuaca == "Badai") and not result.NeedHighGround then
        result.StayLow = true
        result.RawText = result.RawText or "JANGAN PALING TINGGI!"
    end

    return result
end

-- Scan live reachable high-ground spots: Emergency Towers (TrussPart ladders), Floating Rafts, Volcano Slopes, Elevated Structures
function SurviveEngine.RefreshHighSpots(waterY, activeSet, safeNormRadius, rp, now)
    if (now - GameState.HighSpotsAt) < 0.85 and #GameState.HighSpots > 0 then
        return
    end
    GameState.HighSpotsAt = now
    local spots = {}
    local seenModels = {}

    local function scanContainer(rootObj)
        if not rootObj then return end
        for _, desc in ipairs(rootObj:GetDescendants()) do
            if desc:IsA("Model") and not seenModels[desc] then
                seenModels[desc] = true
                local low = desc.Name:lower()

                -- A) Emergency Towers / Ladders (e.g., MenaraDarurat with TrussPart Tangga + Panggung Y=23.5)
                local trusses = {}
                local bestPlat = nil
                local bestPlatY = -999
                for _, part in ipairs(desc:GetDescendants()) do
                    if part:IsA("TrussPart") and part.CanCollide then
                        trusses[#trusses + 1] = part
                    elseif part:IsA("BasePart") and part.CanCollide then
                        local topY = part.Position.Y + part.Size.Y * 0.5
                        if part.Size.X >= 3.5 and part.Size.Z >= 3.5 and part.Size.Y <= 4.5 and topY > bestPlatY and topY < 60 then
                            bestPlatY = topY
                            bestPlat = part
                        end
                    end
                end
                if #trusses > 0 and bestPlat and bestPlatY > waterY + 1.0 then
                    spots[#spots + 1] = {
                        Kind = "Tower",
                        Name = desc.Name,
                        TopPos = Vector3.new(bestPlat.Position.X, bestPlatY, bestPlat.Position.Z),
                        TopY = bestPlatY,
                        Platform = bestPlat,
                        Trusses = trusses,
                    }
                elseif low:find("perahu", 1, true) or low:find("rakit", 1, true) or low:find("getek", 1, true) or low:find("raft", 1, true) then
                    -- B) Floating Rafts / Boats
                    if bestPlat and bestPlatY >= waterY - 0.8 then
                        spots[#spots + 1] = {
                            Kind = "Raft",
                            Name = desc.Name,
                            TopPos = Vector3.new(bestPlat.Position.X, bestPlatY, bestPlat.Position.Z),
                            TopY = bestPlatY,
                            Part = bestPlat,
                        }
                    end
                elseif low:find("menara", 1, true) or low:find("borobudur", 1, true) or low:find("kopdes", 1, true) or low:find("puingtabrak", 1, true) or low:find("batu", 1, true) then
                    -- C) Elevated flat platforms / buildings / rocks
                    if bestPlat and bestPlatY > waterY + 0.8 and bestPlatY <= 25 then
                        local norm = islandNormalizedRadius(bestPlat.Position.X, bestPlat.Position.Z)
                        if norm <= safeNormRadius + 14 then
                            spots[#spots + 1] = {
                                Kind = "Platform",
                                Name = desc.Name,
                                TopPos = Vector3.new(bestPlat.Position.X, bestPlatY, bestPlat.Position.Z),
                                TopY = bestPlatY,
                                Part = bestPlat,
                            }
                        end
                    end
                end
            end
        end
    end

    scanContainer(workspace:FindFirstChild("Bahaya"))
    scanContainer(workspace:FindFirstChild("Pulau"))

    -- D) Walkable Volcano OUTER Slopes (Gunung) ONLY when Volcano & Lava aren't active, strictly outside LavaMenyala crater (rad >= 24)!
    if not activeSet.GunungMeletus and not activeSet.Lava and rp then
        local vx, vz = SurviveEngine.VOLCANO.X, SurviveEngine.VOLCANO.Y
        for _, rad in ipairs({ 24, 30 }) do
            for i = 1, 10 do
                local ang = (i / 10) * math.pi * 2
                local sx = vx + math.cos(ang) * rad
                local sz = vz + math.sin(ang) * rad
                local res = workspace:Raycast(Vector3.new(sx, 45, sz), Vector3.new(0, -50, 0), rp)
                if res and res.Instance and res.Material ~= Enum.Material.Water and res.Material ~= Enum.Material.CrackedLava and res.Normal.Y >= 0.52 then
                    local nm = res.Instance.Name:lower()
                    if not nm:find("lava", 1, true) and not nm:find("magma", 1, true) and not nm:find("air", 1, true) and not nm:find("banjir", 1, true) then
                        if res.Position.Y > waterY + 1.2 and res.Position.Y <= 22 then
                            spots[#spots + 1] = {
                                Kind = "Slope",
                                Name = "GunungSlope",
                                TopPos = res.Position,
                                TopY = res.Position.Y,
                            }
                        end
                    end
                end
            end
        end
    end

    GameState.HighSpots = spots
end

local function isRedCrumbleTile(model, part)
    if model and (model:GetAttribute("RuntuhMerah") ~= nil or model:GetAttribute("RuntuhJatuh") ~= nil) then
        return true
    end
    if part then
        if part:GetAttribute("RuntuhMerah") ~= nil or part:GetAttribute("RuntuhJatuh") ~= nil then
            return true
        end
        local col = part.Color
        if col.R >= 0.62 and col.G <= 0.36 and col.B <= 0.36 then
            return true
        end
    end
    return false
end

-- Scan live dry ground tiles directly from Workspace.Pulau (adapts automatically to PulauRuntuh & Flood)
function SurviveEngine.RefreshDryTiles(waterY, now, fastRefresh)
    local ttl = fastRefresh and 0.4 or 1.4
    if (now - GameState.DryTilesAt) < ttl and #GameState.DryTiles > 0 then
        return
    end
    GameState.DryTilesAt = now
    local tiles = {}
    local maxNorm = 0
    local pulau = workspace:FindFirstChild("Pulau")
    if pulau then
        for _, child in ipairs(pulau:GetChildren()) do
            if child.Name == "Ubin" and child:IsA("Model") then
                local top = child:FindFirstChild("Top") or child:FindFirstChild("Alas")
                if top and top:IsA("BasePart") and top.CanCollide then
                    if not isRedCrumbleTile(child, top) then
                        local topY = top.Position.Y + top.Size.Y * 0.5
                        if topY > waterY + 0.15 then
                            local pos = Vector3.new(top.Position.X, topY, top.Position.Z)
                            local norm = islandNormalizedRadius(pos.X, pos.Z)
                            if norm > maxNorm then maxNorm = norm end
                            tiles[#tiles + 1] = { Pos = pos, Norm = norm, TopY = topY }
                        end
                    end
                end
            end
        end
    end
    GameState.DryTiles = tiles
    if maxNorm > 40 then
        -- Keep 16 normalized studs inward from the outermost live dry tile
        GameState.LiveSafeNormRadius = math.max(55, maxNorm - 16)
    else
        GameState.LiveSafeNormRadius = 110
    end
end

local DANGER_MODEL_KEYWORDS = {
    "putingbeliung", "eren", "caseoh", "gajah", "whoosh", "emakmatic", "petasan",
    "badak", "kerbau", "bajaj", "angkot", "odong", "bolaapi", "durian", "bakso",
    "luffy", "goku", "naruto", "genderuwo", "wewegombel", "kuntilanak", "pocong",
    "banaspati", "kuyang", "leak", "komodo", "harimau", "speed", "satpol", "buronan",
    "bocil", "tawon", "kecoak", "tikus", "monyet", "tuyul", "jenglot", "suster",
    "galian", "api", "api", "lumpur", "retak", "sampah", "sawit", "es", "petir",
}

local HEAL_KEYWORDS = {
    "sembuh", "pulih", "medkit", "p3k", "mangkuk", "baksobowl",
    "rumahsakit", "puskesmas", "bansos", "warung", "losi",
}

function SurviveEngine.RestoreWalkSpeed()
    if not GameState.SpeedApplied then return end
    GameState.SpeedApplied = false
    local char = LocalPlayer.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    local base = GameState.OrigWalkBase or 16
    if char then
        pcall(function() char:SetAttribute("WalkBase", base) end)
    end
    if hum then
        pcall(function() hum.WalkSpeed = base end)
    end
end

function SurviveEngine.ApplySpeedWalk()
    local char = LocalPlayer.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not char or not hum or hum.Health <= 0 then
        return
    end
    local activeSet = getActiveHazardSet()
    if not Config.SpeedWalk or activeSet.Berjalan then
        SurviveEngine.RestoreWalkSpeed()
        return
    end
    if not GameState.SpeedApplied then
        local curBase = char:GetAttribute("WalkBase")
        if typeof(curBase) == "number" and curBase > 0 and curBase <= 24 then
            GameState.OrigWalkBase = curBase
        elseif not GameState.OrigWalkBase then
            GameState.OrigWalkBase = 16
        end
    end
    local target = math.clamp(tonumber(Config.WalkSpeed) or 28, 16, 40)
    if char:GetAttribute("WalkBase") ~= target then
        pcall(function() char:SetAttribute("WalkBase", target) end)
    end
    if math.abs(hum.WalkSpeed - target) > 0.2 then
        pcall(function() hum.WalkSpeed = target end)
    end
    GameState.SpeedApplied = true
end

local function distToSegment2D(p, a, b)
    local ab = b - a
    local len2 = ab:Dot(ab)
    if len2 < 1e-4 then return (p - a).Magnitude end
    local t = math.clamp((p - a):Dot(ab) / len2, 0, 1)
    return (p - (a + ab * t)).Magnitude
end

local function distToRiver(x, z)
    local p = Vector2.new(x, z)
    local best = 999
    for i = 1, #SurviveEngine.RIVER_POINTS - 1 do
        local d = distToSegment2D(p, SurviveEngine.RIVER_POINTS[i], SurviveEngine.RIVER_POINTS[i + 1])
        if d < best then best = d end
    end
    return best
end

local SAFE_BAHAYA_KEYWORDS = {
    "menara", "borobudur", "kopdes", "perahu", "rakit", "getek", "raft",
    "mangkuk", "baksobowl", "bansos", "koin", "duit", "coin", "warung",
    "rumahsakit", "puskesmas", "sembuh", "pulih", "medkit", "losi",
    "banjir", "gerobakbakso", "panggung", "tangga", "puingtabrak",
}

local DANGER_PART_KEYWORDS = {
    "bahaya", "zona", "api", "retak", "lubang", "galian", "asam", "genangan",
    "kolam", "lumpur", "eslicin", "petir", "laser", "ledak", "bom", "bola",
    "durian", "kelapa", "sawit", "sampah", "kulit", "taco", "peluru", "shuriken",
    "tornado", "pusaran", "awan", "belang", "polisitidur",
}

local function isSafeBahayaName(low)
    for _, sk in ipairs(SAFE_BAHAYA_KEYWORDS) do
        if low:find(sk, 1, true) then
            return true
        end
    end
    return false
end

local AERIAL_HAZARD_KEYWORDS = {
    "eren", "caseoh", "putingbeliung", "tornado", "sawit", "gunung", "petir",
    "asam", "hujanes", "kuyang", "leak", "gatotkaca", "goku", "meteor", "awan",
    "bolaapi", "bom", "roket", "durian", "kelapa",
}

local function isAerialHazardName(low)
    for _, ak in ipairs(AERIAL_HAZARD_KEYWORDS) do
        if low:find(ak, 1, true) then return true end
    end
    return false
end

function SurviveEngine.ScanThreats(forceFresh)
    local now = os.clock()
    if (not forceFresh) and GameState.ThreatCache and (now - GameState.ThreatCacheAt) < 0.07 then
        local c = GameState.ThreatCache
        return c[1], c[2], c[3], c[4]
    end
    local circles = {}
    local lines = {}
    local heals = {}
    local highSpots = {}
    local scale = Config.DodgeScale or 1.2
    local circleBuckets = {}

    local function pushCircle(pos, topY, isAerial, rad, weight)
        -- Grid deduplicate overlapping parts on the exact same 3-stud cell (keeps highest radius/weight, zero lag)
        local key = math.floor(pos.X / 3) .. ":" .. math.floor(pos.Z / 3) .. ":" .. (isAerial and "A" or "G")
        local existing = circleBuckets[key]
        if existing then
            if rad > existing.Radius then existing.Radius = rad end
            if weight > existing.Weight then existing.Weight = weight end
            if topY > existing.TopY then existing.TopY = topY end
            return
        end
        local entry = {
            Pos = pos,
            TopY = topY,
            IsAerial = isAerial,
            Radius = rad,
            Weight = weight,
        }
        circleBuckets[key] = entry
        circles[#circles + 1] = entry
    end

    local function isUnderSafeModel(inst, bahayaRoot)
        local cur = inst
        while cur and cur ~= bahayaRoot do
            local clow = cur.Name:lower()
            if clow:find("menara", 1, true) or clow:find("borobudur", 1, true) or clow:find("kopdes", 1, true)
                or clow:find("perahu", 1, true) or clow:find("rakit", 1, true) or clow:find("getek", 1, true)
                or clow:find("puingtabrak", 1, true) or clow:find("warung", 1, true) or clow:find("rumahsakit", 1, true)
                or clow:find("puskesmas", 1, true) or clow:find("gerobakbakso", 1, true) or clow:find("bansos", 1, true)
                or clow:find("losi", 1, true) or clow:find("panjatpinang", 1, true)
                or clow == "banjir" then
                return true
            end
            if cur:IsA("Model") and cur:GetAttribute("MakhlukTumbang") == true then
                return true
            end
            cur = cur.Parent
        end
        return false
    end

    local function addPartAsThreat(part, folderNameLow)
        local low = part.Name:lower()
        local sz = part.Size
        local maxXZ = math.max(sz.X, sz.Z)
        local minXZ = math.min(sz.X, sz.Z)

        -- Skip full-map water/lava/fog planes & tiny invisible anchor parts ("Akar")
        if minXZ > 90 then return end
        local isWarn = low:find("peringatan", 1, true) or low:find("cahayabahaya", 1, true)
            or low:find("garisperingatan", 1, true) or low:find("cahayagaris", 1, true) or low:find("panahgaris", 1, true)
            or low:find("zona", 1, true) or low:find("hitbox", 1, true)
        if not isWarn then
            if low == "akar" or sz.Magnitude < 0.85 then return end
            if part.Transparency >= 0.99 and (not part.CanTouch) and (not part.CanCollide) then return end
        end

        -- Elongated hazards (charge lanes, Gempa 120-stud cracks, laser beams, trains, walls) -> oriented box in `lines`!
        local isLineWarn = low:find("garisperingatan", 1, true) or low:find("cahayagaris", 1, true) or low:find("panahgaris", 1, true)
        if isLineWarn or (maxXZ >= 14 and (maxXZ / math.max(0.5, minXZ)) >= 2.0) then
            lines[#lines + 1] = {
                CF = part.CFrame,
                PosY = part.Position.Y,
                HalfX = sz.X * 0.5 + 5.0 * scale,
                HalfZ = sz.Z * 0.5 + 4.5 * scale,
                Weight = isLineWarn and 240 or 210,
            }
            return
        end

        -- All other hazard parts (fire, acid puddles, magma pools, excavation holes, poison trays, banana peels, bombs, falling ice, shockwaves!)
        local aerial = isAerialHazardName(low) or isAerialHazardName(folderNameLow) or part.Position.Y > 8.5
        local rad = math.clamp(maxXZ * 0.55 + (isWarn and 5.5 or 4.2) * scale, 6.5, 38)
        local topY = part.Position.Y + sz.Y * 0.5 + (isWarn and 6 or 3)
        pushCircle(part.Position, topY, aerial, rad, isWarn and 225 or 195)
    end

    local bahaya = workspace:FindFirstChild("Bahaya")
    if bahaya then
        local seenModels = {}
        local trackedModelSet = {}

        -- Pass 1: Scan Models inside Workspace.Bahaya (creatures, bosses, vehicles, long cracks, traps, safe structures)
        for _, desc in ipairs(bahaya:GetDescendants()) do
            if desc:IsA("Model") and not seenModels[desc] then
                seenModels[desc] = true
                local low = desc.Name:lower()
                if low:find("menara", 1, true) or low:find("borobudur", 1, true) or low:find("kopdes", 1, true) or low:find("perahu", 1, true) or low:find("rakit", 1, true) then
                    local okBox, cf, sz = pcall(function() return desc:GetBoundingBox() end)
                    if okBox and cf and sz then
                        highSpots[#highSpots + 1] = cf.Position + Vector3.new(0, sz.Y * 0.5, 0)
                    end
                elseif not isUnderSafeModel(desc, bahaya) and not isSafeBahayaName(low) then
                    local isCreature = desc:GetAttribute("MakhlukJenis") ~= nil
                    local primary = desc.PrimaryPart or desc:FindFirstChild("HumanoidRootPart") or desc:FindFirstChild("Akar") or desc:FindFirstChildWhichIsA("BasePart")
                    if primary then
                        local okBox, cf, sz = pcall(function() return desc:GetBoundingBox() end)
                        local center = (okBox and cf) and cf.Position or primary.Position
                        local sx = (okBox and sz) and sz.X or primary.Size.X
                        local sy = (okBox and sz) and sz.Y or primary.Size.Y
                        local szz = (okBox and sz) and sz.Z or primary.Size.Z
                        local maxXZ = math.max(sx, szz)
                        local minXZ = math.min(sx, szz)
                        local topY = center.Y + sy * 0.5

                        if minXZ < 90 then
                            -- Only suppress child BaseParts if this Model is a compact single entity (<= 24 studs)
                            if maxXZ <= 24 and minXZ <= 24 then
                                trackedModelSet[desc] = true
                            end
                            local vel = primary.AssemblyLinearVelocity
                            if maxXZ >= 18 and (maxXZ / math.max(1, minXZ)) >= 2.2 and okBox and cf then
                                -- Long/stretched hazard model (Gempa crack, Whoosh train, Konvoi, Luffy arm) -> oriented box!
                                lines[#lines + 1] = {
                                    CF = cf + Vector3.new(vel.X, 0, vel.Z) * 0.35,
                                    PosY = center.Y,
                                    HalfX = sx * 0.5 + 4.5 * scale,
                                    HalfZ = szz * 0.5 + 4.5 * scale,
                                    Weight = 225,
                                }
                            else
                                local leadPos = center + Vector3.new(vel.X, 0, vel.Z) * 0.42
                                local baseRad = math.clamp(maxXZ * 0.55 + (isCreature and 12 or 8.5), 8.5, 38)
                                pushCircle(leadPos, topY, isAerialHazardName(low) or topY > 18, baseRad * scale, isCreature and 210 or 190)
                            end
                        end
                    end
                end
            end
        end

        -- Pass 2: Scan EVERY BasePart inside Workspace.Bahaya (catches ALL standalone fire/acid/hole/crack/peel/warning/projectile parts regardless of name!)
        for _, desc in ipairs(bahaya:GetDescendants()) do
            if desc:IsA("BasePart") then
                local low = desc.Name:lower()
                if Config.AutoCollectHeals and desc.CanTouch ~= false and not low:find("mbg", 1, true) and not low:find("nampan", 1, true) then
                    local isHeal = false
                    for _, hk in ipairs(HEAL_KEYWORDS) do
                        if low:find(hk, 1, true) then
                            heals[#heals + 1] = desc.Position
                            isHeal = true
                            break
                        end
                    end
                    if isHeal then continue end
                end

                if not isUnderSafeModel(desc, bahaya) and not isSafeBahayaName(low) then
                    local isWarn = low:find("peringatan", 1, true) or low:find("cahayabahaya", 1, true)
                        or low:find("garisperingatan", 1, true) or low:find("cahayagaris", 1, true) or low:find("panahgaris", 1, true)
                    -- Always scan warning parts, OR any standalone BasePart not already represented by a compact tracked Model
                    local parentModel = desc:FindFirstAncestorOfClass("Model")
                    if isWarn or (not parentModel) or (not trackedModelSet[parentModel]) then
                        local topChild = desc
                        while topChild.Parent and topChild.Parent ~= bahaya do
                            topChild = topChild.Parent
                        end
                        addPartAsThreat(desc, topChild.Name:lower())
                    end
                end
            end
        end
    end

    -- Pass 3: Volcano crater LavaMenyala + Official game danger tag ("PetunjukBahaya"), crumbling tiles, & slippery ice
    local pulau = workspace:FindFirstChild("Pulau")
    local gunung = pulau and pulau:FindFirstChild("Gunung")
    local lavaCrater = gunung and gunung:FindFirstChild("LavaMenyala")
    if lavaCrater and lavaCrater:IsA("BasePart") then
        local rad = math.max(lavaCrater.Size.X, lavaCrater.Size.Z) * 0.55 + 5
        pushCircle(lavaCrater.Position, lavaCrater.Position.Y + lavaCrater.Size.Y * 0.5 + 8, true, rad, 320)
    end
    for _, inst in ipairs(CollectionService:GetTagged("PetunjukBahaya")) do
        if inst:IsA("BasePart") and inst.Position.Y < 200 then
            if not (inst.Parent and inst.Parent.Name:lower():find("menara", 1, true)) then
                addPartAsThreat(inst, inst.Parent and inst.Parent.Name:lower() or "")
            end
        end
    end
    -- PulauRuntuh (tag is on Ubin Models, NOT just BaseParts!) + live red-warning Ubin scan in Workspace.Pulau
    for _, inst in ipairs(CollectionService:GetTagged("PulauRuntuh")) do
        local part = inst:IsA("BasePart") and inst or (inst:IsA("Model") and (inst:FindFirstChild("Top") or inst:FindFirstChild("Alas") or inst:FindFirstChildWhichIsA("BasePart")))
        if part and isRedCrumbleTile(inst:IsA("Model") and inst or inst.Parent, part) then
            local rad = math.max(part.Size.X, part.Size.Z) * 0.6 + 6.5
            pushCircle(part.Position, part.Position.Y + part.Size.Y * 0.5 + 6, false, rad, 320)
        end
    end
    if pulau then
        for _, child in ipairs(pulau:GetChildren()) do
            if child.Name == "Ubin" and child:IsA("Model") then
                local top = child:FindFirstChild("Top") or child:FindFirstChild("Alas")
                if top and top:IsA("BasePart") and isRedCrumbleTile(child, top) then
                    local rad = math.max(top.Size.X, top.Size.Z) * 0.6 + 6.5
                    pushCircle(top.Position, top.Position.Y + top.Size.Y * 0.5 + 6, false, rad, 320)
                end
            end
        end
    end
    for _, inst in ipairs(CollectionService:GetTagged("EsLicin")) do
        if inst:IsA("BasePart") then
            local rad = math.max(inst.Size.X, inst.Size.Z) * 0.5 + 3.0
            pushCircle(inst.Position, inst.Position.Y + 3, false, rad, 95)
        end
    end

    -- Scan additional Sembuh / Heal pickups by BillboardGui text or Model name in Bahaya / Workspace
    if Config.AutoCollectHeals then
        local seenHealPos = {}
        local function addHealPos(p)
            local key = math.floor(p.X * 0.5) .. ":" .. math.floor(p.Z * 0.5)
            if not seenHealPos[key] then
                seenHealPos[key] = true
                heals[#heals + 1] = p
            end
        end
        for _, hp in ipairs(heals) do
            seenHealPos[math.floor(hp.X * 0.5) .. ":" .. math.floor(hp.Z * 0.5)] = true
        end

        local function scanHealContainer(rootObj)
            if not rootObj then return end
            for _, desc in ipairs(rootObj:GetDescendants()) do
                if desc:IsA("Model") then
                    local low = desc.Name:lower()
                    if not low:find("mbg", 1, true) and not low:find("nampan", 1, true) and desc:GetAttribute("Used") ~= true then
                        local isHealModel = false
                        for _, hk in ipairs(HEAL_KEYWORDS) do
                            if low:find(hk, 1, true) then isHealModel = true break end
                        end
                        if isHealModel then
                            local prim = desc.PrimaryPart or desc:FindFirstChildWhichIsA("BasePart")
                            if prim and prim.Position.Y < 200 then
                                addHealPos(prim.Position)
                            end
                        end
                    end
                elseif desc:IsA("BillboardGui") and desc.Enabled then
                    local host = desc.Adornee or desc.Parent
                    if host and not host:IsDescendantOf(LocalPlayer.Character or game) then
                        for _, lbl in ipairs(desc:GetDescendants()) do
                            if lbl:IsA("TextLabel") and lbl.Visible then
                                local up = tostring(lbl.Text or ""):upper()
                                if up:find("SEMBUH", 1, true) or up:find("PULIH", 1, true) or up:find("+HP", 1, true) or up:find("HEAL", 1, true) or up:find("NYAWA", 1, true) then
                                    local p = host:IsA("BasePart") and host.Position or (host:IsA("Model") and host:GetPivot().Position)
                                    if p and p.Y < 200 then
                                        addHealPos(p)
                                    end
                                    break
                                end
                            end
                        end
                    end
                end
            end
        end

        scanHealContainer(bahaya)
        scanHealContainer(workspace:FindFirstChild("Efek"))
    end

    GameState.ThreatCount = #circles + #lines
    GameState.ThreatCacheAt = now
    GameState.ThreatCache = { circles, lines, heals, highSpots }
    return circles, lines, heals, highSpots
end

local WATER_BAD_KEYWORDS = {
    "dasarlaut", "airlaut", "air", "lava", "banjir", "cliff", "rocks", "rootlets",
}

local FLAT_BAD_KEYWORDS = {
    "tangga", "stair", "step", "atap", "roof", "genteng", "daun", "leaf", "pagar", "fence",
}

local function makeRayParams(ignoreList)
    local rp = RaycastParams.new()
    rp.FilterType = Enum.RaycastFilterType.Exclude
    rp.FilterDescendantsInstances = ignoreList
    rp.RespectCanCollide = true
    rp.IgnoreWater = false
    return rp
end

-- Cast from slightly above current elevation so we NEVER pick water; allow roofs/stairs ONLY during high-ground flood challenge
local function sampleWalkableGround(x, z, refY, rp, waterY, allowHighCast, allowElevatedStructures)
    local startY = allowHighCast and math.max(refY + 14, 24) or (refY + 4.5)
    local downDist = allowHighCast and (startY + 18) or 14
    local res = workspace:Raycast(Vector3.new(x, startY, z), Vector3.new(0, -downDist, 0), rp)
    if not res or not res.Instance then
        return nil
    end
    -- Hard-reject Terrain water, CrackedLava, red crumbling Ubin tiles, and anything at or below water/lava surface!
    if res.Material == Enum.Material.Water or res.Material == Enum.Material.CrackedLava then
        return nil
    end
    local hitModel = res.Instance.Parent
    if hitModel and hitModel:IsA("Model") and hitModel.Name == "Ubin" and isRedCrumbleTile(hitModel, res.Instance) then
        return nil
    end
    if res.Position.Y <= (waterY + 0.15) then
        return nil
    end
    -- Reject steep walls/slopes (normal.Y < 0.65 means > ~50 deg incline)
    if res.Normal.Y < 0.65 then
        return nil
    end
    local nm = res.Instance.Name:lower()
    for _, bad in ipairs(WATER_BAD_KEYWORDS) do
        if nm:find(bad, 1, true) then
            return nil
        end
    end
    if not allowElevatedStructures then
        for _, bad in ipairs(FLAT_BAD_KEYWORDS) do
            if nm:find(bad, 1, true) then
                return nil
            end
        end
        -- Reject parts inside buildings/houses/stairs during normal survival
        local anc = res.Instance.Parent
        if anc and anc:IsA("Model") then
            local anm = anc.Name:lower()
            if anm:find("tangga", 1, true) or anm:find("rumah", 1, true) or anm:find("warung", 1, true)
                or anm:find("langgar", 1, true) or anm:find("posronda", 1, true) or anm:find("pohon", 1, true) then
                return nil
            end
        end
    end
    return res.Position
end

-- Check vertical headroom above a floor point (detects underside of stairs / low overhangs)
local function checkHeadroom(groundPos, rp)
    local origin = groundPos + Vector3.new(0, 1.0, 0)
    local hit = workspace:Raycast(origin, Vector3.new(0, 18, 0), rp)
    if not hit then
        return 18, false -- completely open sky
    end
    local gap = hit.Distance + 1.0
    return gap, true -- ceiling at `gap` studs above floor
end

-- Measure horizontal open clearance around a point (4 cardinal directions, up to 11 studs)
local function measureClearance(groundPos, rp)
    local origin = groundPos + Vector3.new(0, 2.8, 0)
    local dirs = {
        Vector3.new(11, 0, 0),
        Vector3.new(-11, 0, 0),
        Vector3.new(0, 0, 11),
        Vector3.new(0, 0, -11),
    }
    local sum, closeWalls = 0, 0
    for _, d in ipairs(dirs) do
        local hit = workspace:Raycast(origin, d, rp)
        local dist = hit and hit.Distance or 11
        sum = sum + dist
        if dist < 5.5 then
            closeWalls = closeWalls + 1
        end
    end
    return sum * 0.25, closeWalls
end

-- Check straight-line walkability from myPos to target (rejects targets behind walls/stairs)
local function isDirectLineClear(fromPos, toPos, rp)
    local a = fromPos + Vector3.new(0, 2.5, 0)
    local b = toPos + Vector3.new(0, 2.5, 0)
    local delta = b - a
    if delta.Magnitude < 1.5 then
        return true
    end
    local hit = workspace:Raycast(a, delta, rp)
    return hit == nil
end

local function isBlacklistedSpot(pos, now)
    for i = #GameState.BadSpots, 1, -1 do
        local b = GameState.BadSpots[i]
        if now >= b.Until then
            table.remove(GameState.BadSpots, i)
        elseif (Vector2.new(pos.X - b.Pos.X, pos.Z - b.Pos.Z)).Magnitude < 10 then
            return true
        end
    end
    return false
end

function SurviveEngine.ScorePoint(pos, myPos, rp, circles, lines, heals, needHighGround, needShelter, stayLow, safeNormRadius, waterY, wantHeal, checkLOS, now)
    local score = 0
    local xz = Vector2.new(pos.X, pos.Z)
    local normDist = islandNormalizedRadius(pos.X, pos.Z)

    -- 0) Hard-penalize anything near or under water surface
    if pos.Y <= waterY + 0.2 then
        score = score - 900
    end

    -- 1) Stay strictly inside live dry coastline (using exact IslandLayout EdgeFactor)
    if normDist > safeNormRadius then
        score = score - (normDist - safeNormRadius) * 35 - 350
    elseif normDist > safeNormRadius - 15 then
        score = score - (normDist - (safeNormRadius - 15)) * 8
    else
        score = score + 22
    end

    -- 2) Avoid Volcano crater unless seeking high ground
    local vDist = (xz - SurviveEngine.VOLCANO).Magnitude
    if vDist < SurviveEngine.VOLCANO_RADIUS then
        score = score - (SurviveEngine.VOLCANO_RADIUS - vDist) * (needHighGround and 2 or 14)
    end

    -- 3) Strongly avoid river channel
    local rDist = distToRiver(pos.X, pos.Z)
    if rDist < 13 then
        score = score - (13 - rDist) * 26 - 80
    end

    -- 4) Penalize recently stuck spots
    if isBlacklistedSpot(pos, now) then
        score = score - 260
    end

    -- 5) Strict Anti-Stairs / Headroom check
    local headroom, hasCeiling = checkHeadroom(pos, rp)
    if headroom < 6.8 then
        -- Cramped space (under stairs, low porch beam, narrow overhang) -> NEVER go here!
        score = score - 500
    elseif needShelter then
        -- For Acid Rain / Hail, prefer standing-height roof (7..18 studs)
        if hasCeiling and headroom >= 7.0 then
            score = score + 85
        end
    else
        -- Normally prefer open sky so we never hide inside/under structures
        if hasCeiling then
            score = score - 120
        else
            score = score + 20
        end
    end

    -- 6) Open-space clearance check (skip 4-raycast clearance on far tiles for instant low-latency dodges)
    local avgClear, closeWalls = 8, 0
    if checkLOS then
        avgClear, closeWalls = measureClearance(pos, rp)
        score = score + avgClear * 4.0
        if closeWalls >= 2 then
            score = score - 95 * closeWalls
        elseif closeWalls == 1 then
            score = score - 25
        end
    end

    -- 7) Direct line-of-sight & step-height check for local dodge points
    if checkLOS then
        local dy = pos.Y - myPos.Y
        if dy > 4.2 then
            score = score - 260
        end
        if not isDirectLineClear(myPos, pos, rp) then
            score = score - 280
        end
    end

    -- 8) Evaluate circular hazards, red warnings & creatures (strict 3D tower check + PATH SEGMENT + RETREAT VECTOR!)
    local nearDanger = false
    local pathDanger = false
    local my2D = Vector2.new(myPos.X, myPos.Z)
    local pos2D = Vector2.new(pos.X, pos.Z)
    local moveLen = (pos2D - my2D).Magnitude

    for _, c in ipairs(circles) do
        -- ONLY ignore ground hazards when genuinely high up on a tower (Y >= 15 and 12+ studs above hazard)
        if not c.IsAerial and pos.Y >= 15 and pos.Y > ((c.TopY or c.Pos.Y) + 12.0) then
            continue
        end
        local c2D = Vector2.new(c.Pos.X, c.Pos.Z)
        local d = (pos2D - c2D).Magnitude
        local dNow = (my2D - c2D).Magnitude

        -- Endpoint inside or right next to danger zone
        if d < c.Radius + 2.0 then
            nearDanger = true
            local pen = (1 - d / math.max(1, c.Radius + 2.0))
            score = score - c.Weight * (1.8 + pen * 2.6) - 450
        elseif d < c.Radius + 16 then
            score = score - (c.Weight * 0.5) * (1 - (d - c.Radius) / 16)
        end

        -- Path-segment check: NEVER walk THROUGH a threat circle to reach a spot behind it!
        if moveLen > 1.5 then
            local segDist = distToSegment2D(c2D, my2D, pos2D)
            if segDist < c.Radius + 3.0 and segDist < dNow - 0.3 then
                pathDanger = true
                score = score - 950 - c.Weight * 2.0
            end
            -- Strong anti-approach / retreat vector: NEVER walk TOWARD a nearby danger!
            if dNow < c.Radius + 32 then
                local delta = d - dNow
                if delta < -0.8 then
                    pathDanger = pathDanger or (d < c.Radius + 10)
                    score = score - math.abs(delta) * 32 - 320
                elseif delta > 1.0 then
                    score = score + math.min(delta, 24) * 10
                end
            end
        end
    end

    -- 9) Evaluate oriented warning lines / charge lanes (strict 3D tower check + 3 path midpoints!)
    for _, ln in ipairs(lines) do
        if pos.Y >= 15 and pos.Y > ((ln.PosY or 0) + 14.0) then
            continue
        end
        local rel = ln.CF:PointToObjectSpace(pos)
        if math.abs(rel.X) <= (ln.HalfX + 1.5) and math.abs(rel.Z) <= (ln.HalfZ + 1.5) then
            nearDanger = true
            local edge = math.min(ln.HalfX - math.abs(rel.X), ln.HalfZ - math.abs(rel.Z))
            score = score - ln.Weight * (1.8 + math.clamp(edge / 8, 0, 1)) - 450
        elseif moveLen > 1.5 then
            for _, t in ipairs({ 0.25, 0.5, 0.75 }) do
                local mid = myPos:Lerp(pos, t)
                local mrel = ln.CF:PointToObjectSpace(mid)
                if math.abs(mrel.X) <= ln.HalfX + 2.0 and math.abs(mrel.Z) <= ln.HalfZ + 2.0 then
                    pathDanger = true
                    score = score - 920 - ln.Weight * 1.5
                    break
                end
            end
        end
    end

    -- 10) High ground bonus during flood/tsunami/lava, OR stay-low bonus during lightning (Petir)
    if needHighGround then
        score = score + pos.Y * 24
        if pos.Y < waterY + 1.0 then
            score = score - 220
        elseif pos.Y < 4.5 then
            score = score - 70
        end
    elseif stayLow and pos.Y > 4.0 then
        score = score - (pos.Y - 4.0) * 20
    end

    -- 11) Safe heal / coin bonus when hurt
    if wantHeal and not nearDanger and #heals > 0 then
        local bestH = 999
        for _, hp in ipairs(heals) do
            local d = (Vector2.new(pos.X - hp.X, pos.Z - hp.Z)).Magnitude
            if d < bestH then bestH = d end
        end
        if bestH < 34 then
            score = score + (34 - bestH) * 1.2
        end
    end

    -- 12) Mild distance tie-breaker so we pick smooth, natural dodges
    local stepDist = (Vector2.new(pos.X - myPos.X, pos.Z - myPos.Z)).Magnitude
    score = score - stepDist * 0.22

    return score, nearDanger, headroom, avgClear, pathDanger
end

local function requestAsyncPath(fromPos, toPos, now)
    if GameState.PathBusy or (now - GameState.LastPathAt) < 0.9 then
        return
    end
    GameState.PathBusy = true
    GameState.LastPathAt = now
    task.spawn(function()
        local okP, path = pcall(function()
            local p = PathfindingService:CreatePath({ AgentRadius = 2.2, AgentHeight = 5.5, AgentCanJump = true })
            p:ComputeAsync(fromPos, toPos)
            return p
        end)
        if Session.Alive and okP and path and path.Status == Enum.PathStatus.Success then
            local wps = path:GetWaypoints()
            if #wps >= 2 then
                GameState.CurrentWaypoints = wps
                GameState.CurrentWaypointIdx = 2
            end
        end
        GameState.PathBusy = false
    end)
end

function SurviveEngine.StepWaterJump()
    if not GameState.WantWaterJump or GameState.GodActive then
        return
    end
    if (not Config.AutoSurvive and not GameState.GodNeedLightningDodge) or not isInMatch() or not isAliveInMatch() then
        GameState.WantWaterJump = false
        return
    end
    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not char or not root or not hum or hum.Health <= 0 then
        return
    end
    if hum:GetState() == Enum.HumanoidStateType.Climbing then
        return
    end

    -- Continuously hold Jump EVERY Heartbeat frame (required by Roblox Terrain Swimming!)
    hum.Jump = true

    local now = os.clock()
    if (now - GameState.LastWaterHopAt) >= 0.36 then
        local waterY = getLiveWaterSurfaceY()
        local st = hum:GetState()
        if st == Enum.HumanoidStateType.Swimming or (root.Position.Y - 2.6) <= (waterY + 1.0) then
            GameState.LastWaterHopAt = now
            pcall(function()
                hum:ChangeState(Enum.HumanoidStateType.Jumping)
                local vel = root.AssemblyLinearVelocity
                local boostY = math.max(vel.Y, 48)
                local target = GameState.CommittedTarget
                if target then
                    local dir = Vector3.new(target.X - root.Position.X, 0, target.Z - root.Position.Z)
                    if dir.Magnitude > 0.5 then
                        local u = dir.Unit
                        local spd = math.max(20, hum.WalkSpeed)
                        root.AssemblyLinearVelocity = Vector3.new(u.X * spd, boostY, u.Z * spd)
                        return
                    end
                end
                root.AssemblyLinearVelocity = Vector3.new(vel.X, boostY, vel.Z)
            end)
        end
    end
end

local function isLockedTargetModel(model)
    local sel = Config.BantalTargetPlayer
    if not sel or sel == "" or sel == "Near" then
        return true, false
    end
    local targetName = sel:match("^%[Bot%]%s*(.+)$") or sel
    return model.Name == targetName, true
end

function SurviveEngine.Step()
    if GameState.GodActive then
        GameState.WantWaterJump = false
        return
    end
    local wantBantalFollow = (Config.BantalAutoFollow == true) or (Config.BantalForceFollow == true)
    if (not Config.AutoSurvive and not GameState.GodNeedLightningDodge and not wantBantalFollow) or not isInMatch() or not isAliveInMatch() then
        if not Config.GodMode then
            GameState.SurviveAction = "Idle"
        end
        GameState.OverheadText = nil
        GameState.ThreatCount = 0
        GameState.CommittedTarget = nil
        GameState.CurrentWaypoints = nil
        GameState.WantWaterJump = false
        return
    end

    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not char or not root or not hum or hum.Health <= 0 then
        return
    end
    if root.Position.Y > 250 then
        GameState.SurviveAction = "Waiting for Island"
        return
    end

    local now = os.clock()
    local activeSet = getActiveHazardSet()
    local waterY = getLiveWaterSurfaceY(activeSet)
    local challenge = readOverheadChallenge(char, waterY, activeSet)
    GameState.OverheadText = challenge.RawText

    local needHighGround = challenge.NeedHighGround
    local needShelter = challenge.NeedShelter
    local needWarm = challenge.NeedWarm
    local keepMoving = challenge.KeepMoving
    local stayLow = challenge.StayLow

    SurviveEngine.RefreshDryTiles(waterY, now, activeSet.PulauRuntuh == true or activeSet.Longsor == true)
    local safeNormRadius = activeSet.PulauRuntuh and math.min(GameState.LiveSafeNormRadius, 82) or GameState.LiveSafeNormRadius
    local hpPct = (hum.Health / math.max(1, hum.MaxHealth)) * 100
    local wantHeal = Config.AutoCollectHeals and (hpPct <= (Config.HealThreshold or 85))
    local circles, lines, heals = SurviveEngine.ScanThreats()

    local myPos = root.Position
    local inWater = isPlayerInWater(char, root, hum, waterY) or challenge.EscapeWater
    local isClimbing = hum:GetState() == Enum.HumanoidStateType.Climbing
    GameState.WantWaterJump = inWater and not isClimbing

    -- Selective ignore list: ignore creatures/warnings/bots, but KEEP climbable structures (MenaraDarurat, Rakit, Kopdes, Borobudur)!
    local ignoreList = { char }
    local bots = workspace:FindFirstChild("PemainBot")
    if bots then table.insert(ignoreList, bots) end
    local bahaya = workspace:FindFirstChild("Bahaya")
    if bahaya then
        for _, child in ipairs(bahaya:GetChildren()) do
            local clow = child.Name:lower()
            if not (clow:find("rintangan", 1, true) or clow:find("menara", 1, true)
                or clow:find("perahu", 1, true) or clow:find("rakit", 1, true)
                or clow:find("kopdes", 1, true) or clow:find("borobudur", 1, true)) then
                table.insert(ignoreList, child)
            end
        end
    end
    local rp = makeRayParams(ignoreList)

    -- Ground position directly under our feet for accurate scoring
    local myFloor = Vector3.new(myPos.X, myPos.Y - 2.8, myPos.Z)
    local curScore, curInDanger, curHeadroom, curClear = SurviveEngine.ScorePoint(
        myFloor, myFloor, rp, circles, lines, heals, needHighGround, needShelter, stayLow, safeNormRadius, waterY, wantHeal, false, now
    )

    -- =========================================================================
    -- PRIORITY 0: FORCE FOLLOW (Ignore Hazards - nonstop direct chase for Bantal!)
    -- =========================================================================
    if Config.BantalForceFollow then
        local maxFollow = math.clamp(tonumber(Config.BantalFollowRange) or 65, 15, 150)
        local mode = Config.BantalPriority or "Nearest"
        local bestTargetRoot, bestScore, bestName = nil, -1e9, nil
        local my2D = Vector2.new(myPos.X, myPos.Z)

        local function evalForce(model)
            if not model or model == char or model:GetAttribute("Hantu") == true then return end
            local okLock, isLocked = isLockedTargetModel(model)
            if not okLock then return end
            local tRoot = model:FindFirstChild("HumanoidRootPart")
            local tHum = model:FindFirstChildOfClass("Humanoid")
            if not tRoot or not tHum or tHum.Health <= 0 then return end
            local tPos = tRoot.Position
            if tPos.Y > 235 or tPos.Y < -25 then return end
            local dist = (Vector2.new(tPos.X, tPos.Z) - my2D).Magnitude
            if (not isLocked) and dist > maxFollow then return end
            local sc = 0
            if mode == "Near Edge / Water" then
                sc = islandNormalizedRadius(tPos.X, tPos.Z) * 2.5 - dist * 0.9
            elseif mode == "Lowest HP" then
                sc = (100 - tHum.Health) * 3.5 - dist * 0.8
            else
                sc = 200 - dist
            end
            if sc > bestScore then
                bestScore = sc
                bestTargetRoot = tRoot
                bestName = model.Name
            end
        end

        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= LocalPlayer and plr.Character then evalForce(plr.Character) end
        end
        if Config.BantalTargetBots then
            local bots = workspace:FindFirstChild("PemainBot")
            if bots then
                for _, bot in ipairs(bots:GetChildren()) do
                    if bot:IsA("Model") then evalForce(bot) end
                end
            end
        end

        if bestTargetRoot and bestTargetRoot.Parent then
            local tPos = bestTargetRoot.Position
            local tVel = bestTargetRoot.AssemblyLinearVelocity
            local leadPos = tPos + Vector3.new(tVel.X, 0, tVel.Z) * 0.25
            local chaseDist = (Vector2.new(leadPos.X - myPos.X, leadPos.Z - myPos.Z)).Magnitude
            GameState.CommittedTarget = leadPos
            GameState.CurrentWaypoints = nil
            GameState.SurviveAction = "Force Follow -> " .. tostring(bestName)
            if chaseDist > 2.8 then
                hum:MoveTo(leadPos)
            end
            if (tPos.Y - myPos.Y) > 2.0 and (now - GameState.LastJumpAt) >= 0.65 then
                GameState.LastJumpAt = now
                hum.Jump = true
            end
            GameState.LastPos = myPos
            return
        end
    end

    -- =========================================================================
    -- PRIORITY 1: OVERHEAD CHALLENGE "NAIK KE TEMPAT TINGGI!" (Flood / Tsunami / Lava)
    -- =========================================================================
    if needHighGround then
        local alreadySafeHigh = (not inWater) and (not isClimbing) and (myFloor.Y >= waterY + 1.2) and (not curInDanger)
        if alreadySafeHigh then
            GameState.CommittedTarget = nil
            GameState.CurrentWaypoints = nil
            GameState.StuckSince = nil
            GameState.SurviveAction = (challenge.RawText and (challenge.RawText .. " (Safe High)") or "Holding High Ground")
            GameState.LastPos = myPos
            return
        end

        SurviveEngine.RefreshHighSpots(waterY, activeSet, safeNormRadius, rp, now)

        -- Score all live climbable high spots (Towers with TrussPart ladders, Floating Rafts, Volcano Slopes, Elevated Platforms, High Ubin)
        local bestSpot = nil
        local bestSpotScore = -1e9

        local function evalThreatPenalty(pos)
            local pen = 0
            for _, c in ipairs(circles) do
                local d = (Vector2.new(pos.X - c.Pos.X, pos.Z - c.Pos.Z)).Magnitude
                if d < c.Radius then pen = pen + c.Weight end
            end
            for _, ln in ipairs(lines) do
                local rel = ln.CF:PointToObjectSpace(pos)
                if math.abs(rel.X) <= ln.HalfX and math.abs(rel.Z) <= ln.HalfZ then
                    pen = pen + ln.Weight
                end
            end
            return pen
        end

        for _, sp in ipairs(GameState.HighSpots) do
            local pos = sp.TopPos
            if sp.Kind == "Raft" and sp.Part and sp.Part.Parent and sp.Part.CanCollide then
                pos = Vector3.new(sp.Part.Position.X, sp.Part.Position.Y + sp.Part.Size.Y * 0.5, sp.Part.Position.Z)
                sp.TopPos = pos
                sp.TopY = pos.Y
            elseif sp.Kind == "Tower" and (not sp.Platform or not sp.Platform.Parent or not sp.Platform.CanCollide) then
                pos = nil
            elseif sp.Kind == "Platform" and sp.Part and (not sp.Part.Parent or not sp.Part.CanCollide) then
                pos = nil
            end

            if pos and not isBlacklistedSpot(pos, now) then
                local margin = pos.Y - waterY
                local minMargin = (sp.Kind == "Raft") and -0.5 or 0.9
                if margin >= minMargin then
                    local dist = (Vector2.new(pos.X - myPos.X, pos.Z - myPos.Z)).Magnitude
                    local sc = 0
                    if sp.Kind == "Tower" then
                        sc = 320 + math.min(margin, 20) * 8 - dist * 1.1
                    elseif sp.Kind == "Raft" then
                        sc = (inWater and 360 or 260) - dist * 1.25
                    elseif sp.Kind == "Slope" then
                        sc = 250 + math.min(margin, 15) * 9 - dist * 1.05
                    else
                        -- Platform / building roof: reachable via 10-stud climb teleport!
                        sc = 220 + math.min(margin, 14) * 7 - dist * 1.1
                    end
                    sc = sc - evalThreatPenalty(pos)
                    if sc > bestSpotScore then
                        bestSpotScore = sc
                        bestSpot = sp
                    end
                end
            end
        end

        -- Also consider high dry Ubin tiles (great when Lava/Flood is low: Y = 2..4.5)
        for _, t in ipairs(GameState.DryTiles) do
            if t.TopY > waterY + 0.9 and t.Norm <= safeNormRadius and not isBlacklistedSpot(t.Pos, now) then
                local dist = (Vector2.new(t.Pos.X - myPos.X, t.Pos.Z - myPos.Z)).Magnitude
                local sc = 230 + (t.TopY - waterY) * 14 - dist * 1.15 - evalThreatPenalty(t.Pos)
                if sc > bestSpotScore then
                    bestSpotScore = sc
                    bestSpot = { Kind = "Ubin", Name = "HighGround", TopPos = t.Pos, TopY = t.TopY }
                end
            end
        end

        if bestSpot then
            local targetPos = bestSpot.TopPos
            GameState.CommittedTarget = targetPos
            local actionPrefix = challenge.RawText and (challenge.RawText .. " -> ") or ""

            -- Close-range auto-climb teleport: when within 10 studs of the building/tower/raft/platform edge, hop cleanly onto top!
            local edgeHalf = 0
            local refPart = bestSpot.Platform or bestSpot.Part
            if refPart and refPart:IsA("BasePart") then
                edgeHalf = math.max(refPart.Size.X, refPart.Size.Z) * 0.5
            end
            local horizToTop = (Vector2.new(targetPos.X - myPos.X, targetPos.Z - myPos.Z)).Magnitude
            local distToEdge = math.max(0, horizToTop - edgeHalf)
            if targetPos.Y > (myPos.Y + 1.2) and distToEdge <= 10.5 then
                pcall(function()
                    root.AssemblyLinearVelocity = Vector3.zero
                    root.AssemblyAngularVelocity = Vector3.zero
                    char:PivotTo(CFrame.new(targetPos + Vector3.new(0, 3.2, 0)))
                end)
                GameState.WantWaterJump = false
                GameState.CurrentWaypoints = nil
                GameState.StuckSince = nil
                GameState.SurviveAction = actionPrefix .. "Teleported Onto Top"
                GameState.LastPos = targetPos + Vector3.new(0, 3.2, 0)
                return
            end

            if bestSpot.Kind == "Tower" and bestSpot.Trusses and #bestSpot.Trusses > 0 then
                -- Pick nearest intact TrussPart ladder
                local bestTruss, bestTDist = nil, 1e9
                for _, tr in ipairs(bestSpot.Trusses) do
                    if tr and tr.Parent and tr.CanCollide then
                        local td = (Vector2.new(tr.Position.X - myPos.X, tr.Position.Z - myPos.Z)).Magnitude
                        if td < bestTDist then
                            bestTDist = td
                            bestTruss = tr
                        end
                    end
                end

                if myPos.Y >= bestSpot.TopY - 1.8 then
                    -- Reached top of ladder -> step onto Panggung platform center!
                    targetPos = bestSpot.TopPos
                    GameState.SurviveAction = actionPrefix .. "Stepping Onto Tower"
                    hum:MoveTo(targetPos)
                    if (now - GameState.LastJumpAt) >= 0.7 and myPos.Y < bestSpot.TopY + 0.5 then
                        GameState.LastJumpAt = now
                        hum.Jump = true
                    end
                elseif bestTruss and (isClimbing or bestTDist <= 4.8) then
                    -- Actively climbing the TrussPart! Push straight into ladder toward platform, do NOT jump off mid-climb!
                    local toPlat = Vector3.new(bestSpot.TopPos.X - bestTruss.Position.X, 0, bestSpot.TopPos.Z - bestTruss.Position.Z)
                    local pushDir = toPlat.Magnitude > 0.1 and toPlat.Unit or Vector3.zero
                    targetPos = Vector3.new(bestTruss.Position.X, myPos.Y, bestTruss.Position.Z) + pushDir * 1.6
                    GameState.CommittedTarget = targetPos
                    GameState.SurviveAction = actionPrefix .. "Climbing Ladder"
                    hum:MoveTo(targetPos)
                    if inWater and not isClimbing and (now - GameState.LastJumpAt) >= 0.45 then
                        GameState.LastJumpAt = now
                        hum.Jump = true
                    end
                elseif bestTruss then
                    -- Approach the base/waterline of the TrussPart ladder
                    targetPos = Vector3.new(bestTruss.Position.X, math.max(waterY, myPos.Y), bestTruss.Position.Z)
                    GameState.CommittedTarget = targetPos
                    GameState.SurviveAction = actionPrefix .. "Heading to Tower"
                    hum:MoveTo(targetPos)
                    if inWater and (now - GameState.LastJumpAt) >= 0.45 then
                        GameState.LastJumpAt = now
                        hum.Jump = true
                    end
                end
            else
                -- Raft, Volcano Slope, High Ubin, or Elevated Platform
                GameState.SurviveAction = actionPrefix .. (
                    bestSpot.Kind == "Raft" and "Boarding Raft"
                    or (bestSpot.Kind == "Slope" and "Climbing Volcano Slope"
                    or "Climbing High Ground")
                )
                local moveTarget = targetPos
                local dist2D = (Vector2.new(targetPos.X - myPos.X, targetPos.Z - myPos.Z)).Magnitude
                if (not inWater) and dist2D > 20 then
                    if (not GameState.CurrentWaypoints) or (now - GameState.LastPathAt) >= 1.2 then
                        GameState.LastPathAt = now
                        local okP, path = pcall(function()
                            local p = PathfindingService:CreatePath({ AgentRadius = 2.2, AgentHeight = 5.5, AgentCanJump = true })
                            p:ComputeAsync(myPos, targetPos)
                            return p
                        end)
                        if okP and path and path.Status == Enum.PathStatus.Success then
                            local wps = path:GetWaypoints()
                            if #wps >= 2 then
                                GameState.CurrentWaypoints = wps
                                GameState.CurrentWaypointIdx = 2
                            end
                        end
                    end
                    if GameState.CurrentWaypoints then
                        while GameState.CurrentWaypointIdx <= #GameState.CurrentWaypoints do
                            local wp = GameState.CurrentWaypoints[GameState.CurrentWaypointIdx]
                            if (Vector2.new(wp.Position.X - myPos.X, wp.Position.Z - myPos.Z)).Magnitude <= 4.0 then
                                GameState.CurrentWaypointIdx = GameState.CurrentWaypointIdx + 1
                            else
                                moveTarget = wp.Position
                                if wp.Action == Enum.PathWaypointAction.Jump and (now - GameState.LastJumpAt) >= 0.6 then
                                    GameState.LastJumpAt = now
                                    hum.Jump = true
                                end
                                break
                            end
                        end
                    end
                end
                hum:MoveTo(moveTarget)
                if (inWater or (targetPos.Y - myPos.Y) > 1.2) and (now - GameState.LastJumpAt) >= 0.45 then
                    GameState.LastJumpAt = now
                    hum.Jump = true
                end
            end

            -- Anti-stuck while climbing high ground (skip stuck check while actively climbing upward on TrussPart!)
            if GameState.LastPos and not isClimbing then
                local moved3D = (myPos - GameState.LastPos).Magnitude
                if moved3D < 0.7 then
                    if not GameState.StuckSince then
                        GameState.StuckSince = now
                    elseif (now - GameState.StuckSince) >= 0.6 and (now - GameState.LastJumpAt) >= 0.65 then
                        GameState.LastJumpAt = now
                        hum.Jump = true
                    end
                    if GameState.StuckSince and (now - GameState.StuckSince) >= 1.8 then
                        table.insert(GameState.BadSpots, { Pos = bestSpot.TopPos, Until = now + 6 })
                        GameState.CurrentWaypoints = nil
                        GameState.StuckSince = nil
                    end
                else
                    GameState.StuckSince = nil
                end
            else
                GameState.StuckSince = nil
            end

            GameState.LastPos = myPos
            return
        end
    end

    -- =========================================================================
    -- PRIORITY 1.5: AUTO TAKE SEMBUH (Teleport & Return OR Safe Walk; NEVER steps into lava/hazards!)
    -- =========================================================================
    if wantHeal and (not inWater) and (not curInDanger) and (not GameState.HealTPBusy) and #heals > 0 then
        local healMode = Config.HealMethod or "Teleport & Return"
        if healMode == "Teleport & Return" or not needHighGround then
            local bestHeal, bestHealDist = nil, 1e9
            local my2D = Vector2.new(myPos.X, myPos.Z)
            for _, hp in ipairs(heals) do
                -- Strict floor & lava/water check: NEVER grab heals submerged in lava/flood or sitting on CrackedLava!
                if hp.Y > (waterY + 0.5) and not isBlacklistedSpot(hp, now) then
                    if islandNormalizedRadius(hp.X, hp.Z) <= safeNormRadius + 8 then
                        local h2D = Vector2.new(hp.X, hp.Z)
                        local d = (h2D - my2D).Magnitude
                        local maxRange = (healMode == "Teleport & Return") and 220 or 130
                        if d < bestHealDist and d <= maxRange and (healMode == "Teleport & Return" or hp.Y < myPos.Y + 12) then
                            -- Raycast directly under heal to reject CrackedLava / Water / Lava / Api / Asam floors
                            local floorHit = workspace:Raycast(hp + Vector3.new(0, 2.5, 0), Vector3.new(0, -7, 0), rp)
                            local badSurface = false
                            if floorHit then
                                local fnm = floorHit.Instance and floorHit.Instance.Name:lower() or ""
                                if floorHit.Material == Enum.Material.Water or floorHit.Material == Enum.Material.CrackedLava
                                    or fnm:find("lava", 1, true) or fnm:find("magma", 1, true) or fnm:find("api", 1, true)
                                    or fnm:find("asam", 1, true) or fnm:find("banjir", 1, true) then
                                    badSurface = true
                                end
                            end
                            local blockedByThreat = badSurface
                            if not blockedByThreat then
                                for _, c in ipairs(circles) do
                                    local skipG = (not c.IsAerial) and hp.Y >= 15 and hp.Y > ((c.TopY or c.Pos.Y) + 12.0)
                                    if not skipG then
                                        local c2D = Vector2.new(c.Pos.X, c.Pos.Z)
                                        if (h2D - c2D).Magnitude < (c.Radius + 4.5) then
                                            blockedByThreat = true
                                            break
                                        end
                                        if healMode == "Walk" and distToSegment2D(c2D, my2D, h2D) < (c.Radius + 3.0) then
                                            blockedByThreat = true
                                            break
                                        end
                                    end
                                end
                            end
                            if not blockedByThreat then
                                for _, ln in ipairs(lines) do
                                    local skipL = hp.Y >= 15 and hp.Y > ((ln.PosY or 0) + 14.0)
                                    if not skipL then
                                        local rel = ln.CF:PointToObjectSpace(hp)
                                        if math.abs(rel.X) <= (ln.HalfX + 3.5) and math.abs(rel.Z) <= (ln.HalfZ + 3.5) then
                                            blockedByThreat = true
                                            break
                                        end
                                        if healMode == "Walk" then
                                            for _, t in ipairs({ 0.25, 0.5, 0.75 }) do
                                                local mid = myPos:Lerp(hp, t)
                                                local mrel = ln.CF:PointToObjectSpace(mid)
                                                if math.abs(mrel.X) <= (ln.HalfX + 2.5) and math.abs(mrel.Z) <= (ln.HalfZ + 2.5) then
                                                    blockedByThreat = true
                                                    break
                                                end
                                            end
                                            if blockedByThreat then break end
                                        end
                                    end
                                end
                            end
                            if not blockedByThreat then
                                bestHealDist = d
                                bestHeal = hp
                            end
                        end
                    end
                end
            end

            if bestHeal then
                if healMode == "Teleport & Return" then
                    if (now - GameState.LastHealTP) >= 0.9 then
                        GameState.LastHealTP = now
                        GameState.HealTPBusy = true
                        local returnCF = root.CFrame
                        GameState.SurviveAction = ("Heal TP & Return (HP %d%%)"):format(math.floor(hpPct))
                        task.spawn(function()
                            pcall(function()
                                root.AssemblyLinearVelocity = Vector3.zero
                                root.AssemblyAngularVelocity = Vector3.zero
                                char:PivotTo(CFrame.new(bestHeal + Vector3.new(0, 1.8, 0)))
                            end)
                            task.wait(0.14)
                            if Session.Alive and LocalPlayer.Character == char and root.Parent and hum.Health > 0 then
                                pcall(function()
                                    root.AssemblyLinearVelocity = Vector3.zero
                                    root.AssemblyAngularVelocity = Vector3.zero
                                    char:PivotTo(returnCF)
                                end)
                            end
                            GameState.HealTPBusy = false
                        end)
                        GameState.LastPos = myPos
                        return
                    end
                else
                    -- Mode: Walk (strictly safe path verified above)
                    GameState.CommittedTarget = bestHeal
                    GameState.SurviveAction = ("Taking Sembuh [Walk] (HP %d%%)"):format(math.floor(hpPct))
                    local moveTarget = bestHeal
                    if bestHealDist > 22 or not isDirectLineClear(myFloor, bestHeal, rp) then
                        if (not GameState.CurrentWaypoints) or (now - GameState.LastPathAt) >= 1.1 then
                            GameState.LastPathAt = now
                            local okP, path = pcall(function()
                                local p = PathfindingService:CreatePath({ AgentRadius = 2.2, AgentHeight = 5.5, AgentCanJump = true })
                                p:ComputeAsync(myPos, bestHeal)
                                return p
                            end)
                            if okP and path and path.Status == Enum.PathStatus.Success then
                                local wps = path:GetWaypoints()
                                if #wps >= 2 then
                                    GameState.CurrentWaypoints = wps
                                    GameState.CurrentWaypointIdx = 2
                                end
                            end
                        end
                        if GameState.CurrentWaypoints then
                            while GameState.CurrentWaypointIdx <= #GameState.CurrentWaypoints do
                                local wp = GameState.CurrentWaypoints[GameState.CurrentWaypointIdx]
                                if (Vector2.new(wp.Position.X - myPos.X, wp.Position.Z - myPos.Z)).Magnitude <= 3.8 then
                                    GameState.CurrentWaypointIdx = GameState.CurrentWaypointIdx + 1
                                else
                                    moveTarget = wp.Position
                                    if wp.Action == Enum.PathWaypointAction.Jump and (now - GameState.LastJumpAt) >= 0.65 then
                                        GameState.LastJumpAt = now
                                        hum.Jump = true
                                    end
                                    break
                                end
                            end
                        end
                    end
                    hum:MoveTo(moveTarget)
                    if (moveTarget.Y - myPos.Y) > 1.8 and (now - GameState.LastJumpAt) >= 0.8 then
                        GameState.LastJumpAt = now
                        hum.Jump = true
                    end
                    GameState.LastPos = myPos
                    return
                end
            end
        end
    end

    -- =========================================================================
    -- PRIORITY 1.75: SAFE AUTO FOLLOW TARGET (Smooth pursuit for Bantal while avoiding all hazards!)
    -- =========================================================================
    if wantBantalFollow and (not inWater) and (not curInDanger) and (not needHighGround) and (not GameState.HealTPBusy) then
        local maxFollow = math.clamp(tonumber(Config.BantalFollowRange) or 65, 15, 150)
        local mode = Config.BantalPriority or "Nearest"
        local bestTargetRoot, bestChaseScore, bestTargetName = nil, -1e9, nil
        local my2D = Vector2.new(myPos.X, myPos.Z)

        local function evalFollowCandidate(model)
            if not model or model == char or model:GetAttribute("Hantu") == true then return end
            local okLock, isLocked = isLockedTargetModel(model)
            if not okLock then return end
            local tRoot = model:FindFirstChild("HumanoidRootPart")
            local tHum = model:FindFirstChildOfClass("Humanoid")
            if not tRoot or not tHum or tHum.Health <= 0 then return end
            local tPos = tRoot.Position
            if tPos.Y > 235 or tPos.Y <= (waterY + 0.3) or math.abs(tPos.Y - myPos.Y) > 14 then return end
            -- Allow chasing opponents near island edge (great for Bantal knockoff!) while staying out of sea
            if islandNormalizedRadius(tPos.X, tPos.Z) > (safeNormRadius + 16) then return end

            local t2D = Vector2.new(tPos.X, tPos.Z)
            local dist = (t2D - my2D).Magnitude
            if (not isLocked) and dist > maxFollow then return end

            -- Reject target if target itself is standing in water/lava/red tile or directly inside a hazard
            local floorHit = workspace:Raycast(tPos + Vector3.new(0, 2, 0), Vector3.new(0, -8, 0), rp)
            if floorHit then
                local fnm = floorHit.Instance and floorHit.Instance.Name:lower() or ""
                local fModel = floorHit.Instance and floorHit.Instance.Parent
                if floorHit.Material == Enum.Material.Water or floorHit.Material == Enum.Material.CrackedLava
                    or fnm:find("lava", 1, true) or fnm:find("api", 1, true) or fnm:find("asam", 1, true)
                    or (fModel and fModel:IsA("Model") and fModel.Name == "Ubin" and isRedCrumbleTile(fModel, floorHit.Instance)) then
                    return
                end
            end

            for _, c in ipairs(circles) do
                local skipG = (not c.IsAerial) and tPos.Y >= 15 and tPos.Y > ((c.TopY or c.Pos.Y) + 12.0)
                if not skipG then
                    local c2D = Vector2.new(c.Pos.X, c.Pos.Z)
                    if (t2D - c2D).Magnitude < (c.Radius + 1.0) then
                        return
                    end
                end
            end
            for _, ln in ipairs(lines) do
                local skipL = tPos.Y >= 15 and tPos.Y > ((ln.PosY or 0) + 14.0)
                if not skipL then
                    local rel = ln.CF:PointToObjectSpace(tPos)
                    if math.abs(rel.X) <= (ln.HalfX + 1.0) and math.abs(rel.Z) <= (ln.HalfZ + 1.0) then
                        return
                    end
                end
            end

            local sc = 0
            if mode == "Near Edge / Water" then
                sc = islandNormalizedRadius(tPos.X, tPos.Z) * 2.5 - dist * 0.9
            elseif mode == "Lowest HP" then
                sc = (100 - tHum.Health) * 3.5 - dist * 0.8
            else
                sc = 200 - dist
            end
            if sc > bestChaseScore then
                bestChaseScore = sc
                bestTargetRoot = tRoot
                bestTargetName = model.Name
            end
        end

        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= LocalPlayer and plr.Character then
                evalFollowCandidate(plr.Character)
            end
        end
        if Config.BantalTargetBots then
            local bots = workspace:FindFirstChild("PemainBot")
            if bots then
                for _, bot in ipairs(bots:GetChildren()) do
                    if bot:IsA("Model") then evalFollowCandidate(bot) end
                end
            end
        end

        if bestTargetRoot and bestTargetRoot.Parent then
            local tPos = bestTargetRoot.Position
            local tVel = bestTargetRoot.AssemblyLinearVelocity
            -- Smooth predictive lead so we run fluidly without stop-start jitter
            local leadPos = tPos + Vector3.new(tVel.X, 0, tVel.Z) * 0.25
            local chaseDist = (Vector2.new(leadPos.X - myPos.X, leadPos.Z - myPos.Z)).Magnitude
            local moveTarget = leadPos

            -- Lateral obstacle avoidance: if a hazard sits on the straight line to target, curve smoothly around it!
            local target2D = Vector2.new(leadPos.X, leadPos.Z)
            for _, c in ipairs(circles) do
                local skipG = (not c.IsAerial) and myPos.Y >= 15 and myPos.Y > ((c.TopY or c.Pos.Y) + 12.0)
                if not skipG then
                    local c2D = Vector2.new(c.Pos.X, c.Pos.Z)
                    local segD = distToSegment2D(c2D, my2D, target2D)
                    if segD < (c.Radius + 2.5) and (my2D - c2D).Magnitude < chaseDist + c.Radius then
                        local toTarget = target2D - my2D
                        if toTarget.Magnitude > 0.5 then
                            local dir = toTarget.Unit
                            local perp1 = Vector2.new(-dir.Y, dir.X)
                            local perp2 = Vector2.new(dir.Y, -dir.X)
                            local p1 = my2D + dir * 10 + perp1 * (c.Radius + 6)
                            local p2 = my2D + dir * 10 + perp2 * (c.Radius + 6)
                            local chosen = ((p1 - c2D).Magnitude >= (p2 - c2D).Magnitude) and p1 or p2
                            moveTarget = Vector3.new(chosen.X, myPos.Y, chosen.Y)
                        end
                        break
                    end
                end
            end

            GameState.CommittedTarget = moveTarget
            GameState.CurrentWaypoints = nil
            GameState.SurviveAction = "Follow -> " .. tostring(bestTargetName)

            if chaseDist > 3.2 then
                hum:MoveTo(moveTarget)
            end
            if (tPos.Y - myPos.Y) > 2.2 and (now - GameState.LastJumpAt) >= 0.75 then
                GameState.LastJumpAt = now
                hum.Jump = true
            end
            GameState.LastPos = myPos
            return
        end
    end

    -- =========================================================================
    -- PRIORITY 2: NORMAL SURVIVAL, WATER ESCAPE, COLD SHELTER, & HAZARD DODGING
    -- =========================================================================
    local bestPos = nil
    local needActionNow = inWater or curInDanger or curHeadroom < 6.8 or curClear < 6 or keepMoving or (needWarm and curHeadroom >= 17)
    local bestScore = curScore + (needActionNow and -50 or 18)
    local usePathfinding = false

    if GameState.CommittedTarget and now < GameState.CommittedUntil and not curInDanger and not inWater then
        local cDist = (Vector2.new(GameState.CommittedTarget.X - myPos.X, GameState.CommittedTarget.Z - myPos.Z)).Magnitude
        if cDist > 4.0 and GameState.CommittedTarget.Y > waterY + 0.15 and not isBlacklistedSpot(GameState.CommittedTarget, now) then
            local cScore, cDanger, _, _, cPathDanger = SurviveEngine.ScorePoint(
                GameState.CommittedTarget, myFloor, rp, circles, lines, heals, needHighGround, needShelter, stayLow, safeNormRadius, waterY, wantHeal, false, now
            )
            if not cDanger and not cPathDanger and cScore > curScore - 5 then
                bestPos = GameState.CommittedTarget
                bestScore = cScore + 20
            end
        end
    end

    -- Sample reachable dry open rings around player (direct unobstructed dodges; HARD-REJECT dangerous points when currently safe!)
    if not inWater then
        for _, radius in ipairs(SurviveEngine.RINGS) do
            for a = 1, SurviveEngine.ANGLES do
                local theta = (a / SurviveEngine.ANGLES) * math.pi * 2
                local cx = myPos.X + math.cos(theta) * radius
                local cz = myPos.Z + math.sin(theta) * radius
                if islandNormalizedRadius(cx, cz) <= safeNormRadius + 4 then
                    local ground = sampleWalkableGround(cx, cz, myPos.Y, rp, waterY, false, needHighGround)
                    if ground then
                        local sc, gDanger, _, _, gPathDanger = SurviveEngine.ScorePoint(
                            ground, myFloor, rp, circles, lines, heals, needHighGround, needShelter, stayLow, safeNormRadius, waterY, wantHeal, true, now
                        )
                        if (curInDanger or (not gDanger and not gPathDanger)) and sc > bestScore then
                            bestScore = sc
                            bestPos = ground
                            usePathfinding = false
                        end
                    end
                end
            end
        end
    end

    -- Evaluate live dry tiles from Workspace.Pulau (guaranteed dry land, shelter, or escape from water/stairs!)
    local needTileFallback = inWater or needHighGround or needShelter or curHeadroom < 6.8 or curClear < 6 or curInDanger or keepMoving or not bestPos
    if needTileFallback and #GameState.DryTiles > 0 then
        -- When inWater, check ALL dry tiles to find the exact nearest climbable shore ledge!
        local tileStep = inWater and 1 or math.max(1, math.floor(#GameState.DryTiles / 40))
        for i = 1, #GameState.DryTiles, tileStep do
            local t = GameState.DryTiles[i]
            if t.Norm <= safeNormRadius and t.TopY > waterY + 0.25 then
                local sc, tDanger, _, _, tPathDanger = SurviveEngine.ScorePoint(
                    t.Pos, myFloor, rp, circles, lines, heals, needHighGround, needShelter, stayLow, safeNormRadius, waterY, wantHeal, false, now
                )
                if inWater then
                    local d = (Vector2.new(t.Pos.X - myPos.X, t.Pos.Z - myPos.Z)).Magnitude
                    -- Strongly prefer the closest low-ledge dry shore tile so we jump right onto land!
                    local ledgeBonus = (t.TopY <= waterY + 5.5) and 140 or 20
                    sc = sc + 260 + ledgeBonus - d * 2.4
                end
                if (inWater or curInDanger or (not tDanger and not tPathDanger)) and sc > bestScore then
                    bestScore = sc
                    bestPos = t.Pos
                    usePathfinding = (not inWater) and (Vector2.new(t.Pos.X - myPos.X, t.Pos.Z - myPos.Z)).Magnitude > 22
                end
            end
        end
    elseif inWater and not bestPos then
        -- Fallback if Pulau tiles haven't loaded: head to SpawnPulau / island inland center
        local sp = workspace:FindFirstChild("SpawnPulau")
        bestPos = (sp and sp:IsA("BasePart")) and sp.Position or Vector3.new(36, 4, -30)
    end

    if bestPos then
        local moveDist = (Vector2.new(bestPos.X - myPos.X, bestPos.Z - myPos.Z)).Magnitude
        if moveDist > 3.5 or inWater then
            if GameState.CommittedTarget ~= bestPos then
                GameState.CommittedTarget = bestPos
                GameState.CommittedUntil = now + ((inWater or curInDanger) and 0.6 or 1.4)
                GameState.CurrentWaypoints = nil
                GameState.CurrentWaypointIdx = 1
            end

            local prefix = challenge.RawText and (challenge.RawText .. " -> ") or ""
            GameState.SurviveAction = prefix .. (
                inWater and "Escaping Water"
                or (curInDanger and "Dodging Threat"
                or (needWarm and "Warming / Shelter"
                or (needShelter and "Seeking Shelter"
                or (stayLow and "Staying Low"
                or (curHeadroom < 6.8 and "Leaving Tight Spot"
                or (keepMoving and "Keeping Moving" or "Moving to Open Ground"))))))
            )

            local moveTarget = bestPos
            if (not inWater) and (not curInDanger) and (usePathfinding or moveDist > 26 or not isDirectLineClear(myFloor, bestPos, rp)) then
                if (not GameState.CurrentWaypoints) or (now - GameState.LastPathAt) >= 1.1 then
                    requestAsyncPath(myPos, bestPos, now)
                end
                if GameState.CurrentWaypoints then
                    while GameState.CurrentWaypointIdx <= #GameState.CurrentWaypoints do
                        local wp = GameState.CurrentWaypoints[GameState.CurrentWaypointIdx]
                        if (Vector2.new(wp.Position.X - myPos.X, wp.Position.Z - myPos.Z)).Magnitude <= 4.0 then
                            GameState.CurrentWaypointIdx = GameState.CurrentWaypointIdx + 1
                        else
                            -- Never follow a Pathfinding waypoint straight into an active threat circle/line!
                            local wpDanger = false
                            for _, c in ipairs(circles) do
                                local dx = wp.Position.X - c.Pos.X
                                local dz = wp.Position.Z - c.Pos.Z
                                if (dx * dx + dz * dz) < ((c.Radius + 1.5) * (c.Radius + 1.5)) then
                                    wpDanger = true
                                    break
                                end
                            end
                            if not wpDanger then
                                for _, ln in ipairs(lines) do
                                    local rel = ln.CF:PointToObjectSpace(wp.Position)
                                    if math.abs(rel.X) <= ln.HalfX + 1.0 and math.abs(rel.Z) <= ln.HalfZ + 1.0 then
                                        wpDanger = true
                                        break
                                    end
                                end
                            end
                            if wpDanger then
                                GameState.CurrentWaypoints = nil
                                moveTarget = bestPos
                                break
                            end
                            moveTarget = wp.Position
                            if wp.Action == Enum.PathWaypointAction.Jump and (now - GameState.LastJumpAt) >= 0.65 then
                                GameState.LastJumpAt = now
                                hum.Jump = true
                            end
                            break
                        end
                    end
                end
            end

            hum:MoveTo(moveTarget)

            -- Jump actively to climb out of water onto shore
            if inWater and (now - GameState.LastJumpAt) >= 0.45 then
                GameState.LastJumpAt = now
                hum.Jump = true
            end

            -- Anti-stuck: jump first, then blacklist blocked spot & repick immediately
            if GameState.LastPos then
                local moved = (Vector2.new(myPos.X - GameState.LastPos.X, myPos.Z - GameState.LastPos.Z)).Magnitude
                if moved < 0.75 then
                    if not GameState.StuckSince then
                        GameState.StuckSince = now
                    elseif (now - GameState.StuckSince) >= 0.55 and (now - GameState.LastJumpAt) >= 0.7 then
                        GameState.LastJumpAt = now
                        hum.Jump = true
                    end
                    if GameState.StuckSince and (now - GameState.StuckSince) >= 1.1 then
                        table.insert(GameState.BadSpots, { Pos = bestPos, Until = now + 5 })
                        GameState.CommittedTarget = nil
                        GameState.CurrentWaypoints = nil
                        GameState.StuckSince = nil
                    end
                else
                    GameState.StuckSince = nil
                end
            end
            if (moveTarget.Y - myPos.Y) > 2.2 and moveDist <= 10.5 then
                -- Close-range ledge/building hop so character never gets stuck below an elevated target
                pcall(function()
                    root.AssemblyLinearVelocity = Vector3.zero
                    root.AssemblyAngularVelocity = Vector3.zero
                    char:PivotTo(CFrame.new(bestPos + Vector3.new(0, 3.0, 0)))
                end)
                GameState.CurrentWaypoints = nil
                GameState.StuckSince = nil
            elseif (moveTarget.Y - myPos.Y) > 1.8 and (now - GameState.LastJumpAt) >= 0.85 then
                GameState.LastJumpAt = now
                hum.Jump = true
            end
        else
            GameState.CommittedTarget = nil
            GameState.CurrentWaypoints = nil
            GameState.StuckSince = nil
            GameState.SurviveAction = challenge.RawText and (challenge.RawText .. " (Safe)") or "Open & Safe"
        end
    else
        GameState.CommittedTarget = nil
        GameState.CurrentWaypoints = nil
        GameState.StuckSince = nil
        GameState.SurviveAction = challenge.RawText and (challenge.RawText .. " (Safe)") or "Open & Safe"
    end

    GameState.LastPos = myPos
end

-- =========================================================================
-- GOD MODE ENGINE (Safe Sky Platform + Anti-Ragdoll / Anti-Knockback / Anti-Touch)
-- =========================================================================
local GodEngine = {}

local function getSafeLandingPos()
    local now = os.clock()
    local waterY = getLiveWaterSurfaceY()
    SurviveEngine.RefreshDryTiles(waterY, now, activeSet.PulauRuntuh == true or activeSet.Longsor == true)
    local bestTile, bestScore = nil, -1e9
    for _, t in ipairs(GameState.DryTiles) do
        if t.TopY > waterY + 0.4 and t.Norm <= math.max(55, GameState.LiveSafeNormRadius) then
            local sc = t.TopY * 10 - t.Norm * 0.25
            if sc > bestScore then
                bestScore = sc
                bestTile = t.Pos
            end
        end
    end
    if bestTile then
        return bestTile + Vector3.new(0, 3.5, 0)
    end
    local sp = workspace:FindFirstChild("SpawnPulau")
    if sp and sp:IsA("BasePart") then
        return sp.Position + Vector3.new(0, sp.Size.Y * 0.5 + 3.5, 0)
    end
    return Vector3.new(24, math.max(6, waterY + 5), -22)
end

function GodEngine.EnsurePad()
    if GameState.GodPad and GameState.GodPad.Parent then
        return GameState.GodPad
    end
    local pad = Instance.new("Part")
    pad.Name = "_StealthX_GodPad"
    pad.Size = Vector3.new(16, 1, 16)
    pad.Anchored = true
    pad.CanCollide = true
    pad.CanTouch = false
    pad.CanQuery = false
    pad.Transparency = 1
    pad.CastShadow = false
    pad.Parent = workspace
    GameState.GodPad = pad
    return pad
end

function GodEngine.DestroyPad(safeDrop)
    if GameState.GodPad then
        pcall(function() GameState.GodPad:Destroy() end)
        GameState.GodPad = nil
    end
    local wasActive = GameState.GodActive
    GameState.GodActive = false
    if safeDrop and wasActive and isInMatch() and isAliveInMatch() then
        local char = LocalPlayer.Character
        local root = char and char:FindFirstChild("HumanoidRootPart")
        if char and root and root.Position.Y > 40 and root.Position.Y < 240 then
            local landPos = getSafeLandingPos()
            pcall(function()
                root.AssemblyLinearVelocity = Vector3.zero
                root.AssemblyAngularVelocity = Vector3.zero
                char:PivotTo(CFrame.new(landPos))
            end)
        end
    end
end

function GodEngine.ApplyProtection(char, root, hum, now)
    -- 1) Anti-Ragdoll & Anti-Knockback
    if Config.GodMode or Config.AntiRagdoll then
        if hum.PlatformStand then
            pcall(function() hum.PlatformStand = false end)
        end
        if hum.Sit then
            pcall(function() hum.Sit = false end)
        end
        local st = hum:GetState()
        if st == Enum.HumanoidStateType.Ragdoll or st == Enum.HumanoidStateType.FallingDown or st == Enum.HumanoidStateType.Physics then
            pcall(function() hum:ChangeState(Enum.HumanoidStateType.Running) end)
        end
        for _, child in ipairs(root:GetChildren()) do
            if child:IsA("BodyVelocity") or child:IsA("BodyForce") or child:IsA("LinearVelocity") or child:IsA("VectorForce") then
                pcall(function() child:Destroy() end)
            end
        end
        local vel = root.AssemblyLinearVelocity
        if vel.Magnitude > 65 then
            pcall(function()
                root.AssemblyLinearVelocity = Vector3.zero
                root.AssemblyAngularVelocity = Vector3.zero
            end)
        end
    end

    -- 2) Disable client-side CanTouch on hazard parts (skip heals & safe climbable structures)
    if Config.GodMode and (now - GameState.GodLastTouchClean) >= 0.45 then
        GameState.GodLastTouchClean = now
        local bahaya = workspace:FindFirstChild("Bahaya")
        if bahaya then
            for _, desc in ipairs(bahaya:GetDescendants()) do
                if desc:IsA("BasePart") and desc.CanTouch then
                    local low = desc.Name:lower()
                    local keep = false
                    for _, hk in ipairs(HEAL_KEYWORDS) do
                        if low:find(hk, 1, true) then keep = true break end
                    end
                    if not keep and not low:find("tangga", 1, true) and not low:find("panggung", 1, true) then
                        pcall(function() desc.CanTouch = false end)
                    end
                end
            end
        end
    end
end

-- 3D height-aware threat check: ONLY ignores ground hazards when genuinely high on a tower (Y >= 15)!
local function isPosThreatened(pos, circles, lines, extraPad)
    local pad = extraPad or 3.5
    for _, c in ipairs(circles) do
        local skipGround = (not c.IsAerial) and pos.Y >= 15 and pos.Y > ((c.TopY or c.Pos.Y) + 12.0)
        if not skipGround then
            local dx = pos.X - c.Pos.X
            local dz = pos.Z - c.Pos.Z
            local r = c.Radius + pad
            if (dx * dx + dz * dz) < (r * r) then
                return true
            end
        end
    end
    for _, ln in ipairs(lines) do
        local skipLine = pos.Y >= 15 and pos.Y > ((ln.PosY or 0) + 14.0)
        if not skipLine then
            local rel = ln.CF:PointToObjectSpace(pos)
            if math.abs(rel.X) <= (ln.HalfX + pad) and math.abs(rel.Z) <= (ln.HalfZ + pad) then
                return true
            end
        end
    end
    return false
end

-- Auto-use owned server-side heal & invincibility items (KotakP3K, Plester, GelembungSabun)
-- ItemService.RF.Use requires the actual equipped Tool instance (tool.Parent == Character)!
local function findReadyItemTool(char, itemId)
    local bp = LocalPlayer:FindFirstChildOfClass("Backpack")
    local srvNow = workspace:GetServerTimeNow()
    for _, container in ipairs({ char, bp }) do
        if container then
            for _, child in ipairs(container:GetChildren()) do
                if child:IsA("Tool") and child:GetAttribute("ItemId") == itemId then
                    if child:GetAttribute("Used") ~= true then
                        local readyAt = child:GetAttribute("ReadyAt")
                        if type(readyAt) ~= "number" or readyAt <= (srvNow + 0.05) then
                            return child
                        end
                    end
                end
            end
        end
    end
    return nil
end

local function invokeOwnedTool(char, hum, tool, useRF)
    if not tool or not tool.Parent then return end
    local prevTool = char:FindFirstChildOfClass("Tool")
    local needEquip = (tool.Parent ~= char)
    if needEquip then
        pcall(function() hum:EquipTool(tool) end)
        task.wait(0.08)
    end
    if tool.Parent == char then
        pcall(function() useRF:InvokeServer(tool, nil, nil) end)
        task.wait(0.06)
    end
    if needEquip then
        local bp = LocalPlayer:FindFirstChildOfClass("Backpack")
        if prevTool and prevTool ~= tool and bp and prevTool.Parent == bp then
            pcall(function() hum:EquipTool(prevTool) end)
        elseif tool.Parent == char then
            pcall(function() hum:UnequipTools() end)
        end
    end
end

function GodEngine.AutoUseHealShield(char, hum, now, threatened)
    if not Config.AutoUseItems or (now - GameState.LastItemUseAt) < 1.5 then
        return
    end
    local useRF = getServiceRemote("ItemService", "RF", "Use")
    if not useRF or not useRF:IsA("RemoteFunction") then
        return
    end
    local maxHp = math.max(1, hum.MaxHealth)
    local hpPct = (hum.Health / maxHp) * 100
    local thresh = math.clamp(tonumber(Config.HealThreshold) or 85, 30, 99)
    local chosenTool = nil
    if hum.Health < (maxHp - 0.5) and hpPct <= thresh then
        if hpPct <= math.min(60, thresh) then
            chosenTool = findReadyItemTool(char, "KotakP3K") or findReadyItemTool(char, "Plester")
        else
            chosenTool = findReadyItemTool(char, "Plester") or findReadyItemTool(char, "KotakP3K")
        end
    end
    if not chosenTool and (threatened or hpPct <= math.min(65, thresh)) then
        chosenTool = findReadyItemTool(char, "GelembungSabun")
    end
    if chosenTool then
        GameState.LastItemUseAt = now
        task.spawn(function()
            invokeOwnedTool(char, hum, chosenTool, useRF)
        end)
    end
end

-- Pick the safest dry ground / tower / raft spot for non-floating Ground Blink or Tower Perch
local function pickSafeRealSpot(myPos, waterY, activeSet, preferTower, circles, lines, now)
    SurviveEngine.RefreshDryTiles(waterY, now, activeSet.PulauRuntuh == true or activeSet.Longsor == true)
    local safeNorm = activeSet.PulauRuntuh and math.min(GameState.LiveSafeNormRadius, 82) or GameState.LiveSafeNormRadius
    local needHigh = waterY > 0.85 or preferTower
    if not needHigh then
        for id in pairs(HIGH_GROUND_HAZARDS) do
            if activeSet[id] then needHigh = true break end
        end
    end
    local stayLow = activeSet.Petir and waterY < 1.0

    local bestPos, bestScore = nil, -1e9

    local function evalDangerPen(p)
        local pen = 0
        for _, c in ipairs(circles) do
            local dx = p.X - c.Pos.X
            local dz = p.Z - c.Pos.Z
            local d = math.sqrt(dx * dx + dz * dz)
            if d < c.Radius + 5 then
                pen = pen + c.Weight * 3
            elseif d < c.Radius + 16 then
                pen = pen + c.Weight * 0.4
            end
        end
        for _, ln in ipairs(lines) do
            local rel = ln.CF:PointToObjectSpace(p)
            if math.abs(rel.X) <= ln.HalfX + 5 and math.abs(rel.Z) <= ln.HalfZ + 5 then
                pen = pen + ln.Weight * 3
            end
        end
        return pen
    end

    -- 1) Real Towers / Rafts / Elevated Structures when high ground or Tower Perch is desired (and not lightning!)
    if needHigh and not stayLow then
        SurviveEngine.RefreshHighSpots(waterY, activeSet, safeNorm, nil, now)
        for _, sp in ipairs(GameState.HighSpots) do
            local pos = sp.TopPos
            if sp.Kind == "Raft" and sp.Part and sp.Part.Parent and sp.Part.CanCollide then
                pos = Vector3.new(sp.Part.Position.X, sp.Part.Position.Y + sp.Part.Size.Y * 0.5, sp.Part.Position.Z)
            elseif sp.Kind == "Tower" and (not sp.Platform or not sp.Platform.Parent or not sp.Platform.CanCollide) then
                pos = nil
            elseif sp.Kind == "Platform" and sp.Part and (not sp.Part.Parent or not sp.Part.CanCollide) then
                pos = nil
            end
            if pos and pos.Y >= (sp.Kind == "Raft" and (waterY - 0.5) or (waterY + 1.0)) then
                local dist = (Vector2.new(pos.X - myPos.X, pos.Z - myPos.Z)).Magnitude
                local bonus = sp.Kind == "Tower" and 420 or (sp.Kind == "Raft" and 320 or 260)
                local sc = bonus + pos.Y * 6 - evalDangerPen(pos) - dist * 0.35
                if sc > bestScore then
                    bestScore = sc
                    bestPos = pos + Vector3.new(0, 3.2, 0)
                end
            end
        end
    end

    -- 2) Dry Ubin inland tiles (always scanned so Ground Blink stays naturally on the island!)
    if #GameState.DryTiles > 0 then
        local step = math.max(1, math.floor(#GameState.DryTiles / 48))
        for i = 1, #GameState.DryTiles, step do
            local t = GameState.DryTiles[i]
            if t.TopY > waterY + 0.35 and t.Norm <= safeNorm then
                local rDist = distToRiver(t.Pos.X, t.Pos.Z)
                local vDist = (Vector2.new(t.Pos.X, t.Pos.Z) - SurviveEngine.VOLCANO).Magnitude
                if rDist >= 11 and (vDist >= SurviveEngine.VOLCANO_RADIUS or not activeSet.GunungMeletus) then
                    local dist = (Vector2.new(t.Pos.X - myPos.X, t.Pos.Z - myPos.Z)).Magnitude
                    local sc = 220 - evalDangerPen(t.Pos)
                    -- Prefer spots 18..55 studs away so blink clearly clears threats without flying across the whole map
                    if dist < 14 then
                        sc = sc - (14 - dist) * 6
                    else
                        sc = sc - dist * 0.5
                    end
                    if needHigh then sc = sc + t.TopY * 18 end
                    if stayLow and t.TopY > 4.0 then sc = sc - (t.TopY - 4.0) * 20 end
                    if sc > bestScore then
                        bestScore = sc
                        bestPos = t.Pos + Vector3.new(0, 3.2, 0)
                    end
                end
            end
        end
    end

    return bestPos
end

function GodEngine.Step(dt)
    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    local hum = char and char:FindFirstChildOfClass("Humanoid")

    if not char or not root or not hum or hum.Health <= 0 or not isInMatch() or not isAliveInMatch() then
        GameState.GodNeedLightningDodge = false
        if GameState.GodPad or GameState.GodActive then
            GodEngine.DestroyPad(false)
        end
        return
    end

    local now = os.clock()
    GodEngine.ApplyProtection(char, root, hum, now)
    if root.Position.Y < 240 then
        GodEngine.AutoUseHealShield(char, hum, now, false)
    end

    if not Config.GodMode then
        GameState.GodNeedLightningDodge = false
        if GameState.GodPad or GameState.GodActive then
            GodEngine.DestroyPad(true)
            if not Config.AutoSurvive then
                GameState.SurviveAction = "Idle"
            end
        end
        return
    end

    -- Wait until dropped from Lobby onto Match Island (Lobby is Y > 250)
    if root.Position.Y > 240 then
        GameState.GodNeedLightningDodge = false
        if GameState.GodPad or GameState.GodActive then
            GodEngine.DestroyPad(false)
        end
        GameState.SurviveAction = "God Mode (Waiting)"
        return
    end

    local style = Config.GodModeStyle or "Ground Blink (No Float)"
    local activeSet = getActiveHazardSet()
    local waterY = getLiveWaterSurfaceY(activeSet)
    local myPos = root.Position

    -- MODE 1: Ground Defense (No TP, No Float) -> pure anti-ragdoll/knockback/touch + auto heal/shield items
    if style == "Ground Defense (No TP)" then
        GameState.GodNeedLightningDodge = false
        if GameState.GodPad or GameState.GodActive then
            GodEngine.DestroyPad(true)
        end
        GodEngine.AutoUseHealShield(char, hum, now, false)
        if not Config.AutoSurvive then
            GameState.SurviveAction = "God Mode (Ground Defense)"
        end
        return
    end

    -- MODE 2: Ground Blink (No Float) -> stay normally on ground; smooth 3D-aware blink ONLY when a real threat at your height hits!
    if style == "Ground Blink (No Float)" then
        GameState.GodNeedLightningDodge = false
        if GameState.GodPad or GameState.GodActive then
            GodEngine.DestroyPad(true)
        end
        if (now - GameState.GodLastThreatScan) >= 0.12 then
            GameState.GodLastThreatScan = now
            local circles, lines = SurviveEngine.ScanThreats()
            local inWater = isPlayerInWater(char, root, hum, waterY)
            local floodedHere = (waterY > 0.85) and ((myPos.Y - 2.6) <= (waterY + 1.0))
            local edgeOut = islandNormalizedRadius(myPos.X, myPos.Z) > (GameState.LiveSafeNormRadius + 8)
            local threatened3D = isPosThreatened(myPos, circles, lines, 3.8)
            GodEngine.AutoUseHealShield(char, hum, now, threatened3D)
            local dangerNow = inWater or floodedHere or edgeOut or threatened3D

            if dangerNow and (now - GameState.GodLastBlink) >= 0.55 then
                local safeSpot = pickSafeRealSpot(myPos, waterY, activeSet, floodedHere, circles, lines, now)
                if safeSpot then
                    GameState.GodLastBlink = now
                    pcall(function()
                        root.AssemblyLinearVelocity = Vector3.zero
                        root.AssemblyAngularVelocity = Vector3.zero
                        char:PivotTo(CFrame.new(safeSpot))
                    end)
                    GameState.SurviveAction = floodedHere and "God Blink -> High Ground" or "God Blink -> Dodged!"
                end
            elseif not Config.AutoSurvive then
                GameState.SurviveAction = "God Mode (Ground Blink)"
            end
        end
        return
    end

    -- MODE 3: Tower Perch (No Float) -> calm, natural perch on real map towers (MenaraDarurat); ignores ground monsters below!
    if style == "Tower Perch (No Float)" then
        if GameState.GodPad then
            pcall(function() GameState.GodPad:Destroy() end)
            GameState.GodPad = nil
        end
        if activeSet.Petir and waterY < 1.0 then
            GameState.GodActive = false
            GameState.GodNeedLightningDodge = true
            if myPos.Y > 10 and (now - GameState.GodLastBlink) >= 1.2 then
                local circles, lines = SurviveEngine.ScanThreats()
                local lowSpot = pickSafeRealSpot(myPos, waterY, activeSet, false, circles, lines, now)
                if lowSpot then
                    GameState.GodLastBlink = now
                    pcall(function()
                        root.AssemblyLinearVelocity = Vector3.zero
                        char:PivotTo(CFrame.new(lowSpot))
                    end)
                end
            end
            GameState.SurviveAction = "God Mode (Low for Lightning)"
            return
        end

        GameState.GodNeedLightningDodge = false
        GameState.GodActive = true
        if (now - GameState.GodLastThreatScan) >= 0.18 then
            GameState.GodLastThreatScan = now
            local circles, lines = SurviveEngine.ScanThreats()
            local inWater = isPlayerInWater(char, root, hum, waterY)
            local fallenOff = (myPos.Y < math.max(11, waterY + 3.5))
            -- Only consider REAL threats reaching our tower height (ignores ground monsters walking underneath!)
            local threatenedAtHeight = isPosThreatened(myPos, circles, lines, 4.0)
            GodEngine.AutoUseHealShield(char, hum, now, threatenedAtHeight)

            local cooldown = (inWater or fallenOff) and 0.6 or 1.8
            if (inWater or fallenOff or threatenedAtHeight) and (now - GameState.GodLastBlink) >= cooldown then
                local perch = pickSafeRealSpot(myPos, waterY, activeSet, true, circles, lines, now)
                if perch then
                    -- Don't blink to the exact same spot we're already standing on
                    local dSame = (Vector2.new(perch.X - myPos.X, perch.Z - myPos.Z)).Magnitude
                    if dSame > 6.0 or fallenOff or inWater then
                        GameState.GodLastBlink = now
                        pcall(function()
                            root.AssemblyLinearVelocity = Vector3.zero
                            root.AssemblyAngularVelocity = Vector3.zero
                            char:PivotTo(CFrame.new(perch))
                        end)
                    end
                end
            end
            GameState.SurviveAction = "God Mode (Tower Perch)"
        end
        return
    end

    -- Skip Sky Hold briefly while Auto Collect Coins (Teleport) grabs a coin
    if Config.AutoCollectCoins and Config.CoinMethod == "Teleport" and now < GameState.CoinHoldUntil then
        return
    end

    -- MODE 4: Safe Sky (Float) -> invisible orbiting platform in the sky with auto-sidestep & smart Petir drop
    if activeSet.Petir and waterY < 1.0 then
        GameState.GodNeedLightningDodge = true
        if GameState.GodPad or GameState.GodActive then
            GodEngine.DestroyPad(true)
        end
        GameState.SurviveAction = "God Mode (Low for Lightning)"
        return
    end

    GameState.GodNeedLightningDodge = false
    local alt = math.clamp(tonumber(Config.GodAltitude) or 115, 65, 180)
    local centerX, centerZ = 24, -22
    local orbitR = 28
    GameState.GodOrbitAngle = (GameState.GodOrbitAngle + (dt or 0.016) * 0.62) % (math.pi * 2)

    local tx = centerX + math.cos(GameState.GodOrbitAngle) * orbitR
    local tz = centerZ + math.sin(GameState.GodOrbitAngle) * orbitR

    -- Instantly sidestep any active warning circle / sky strike targeting our XZ
    local bahaya = workspace:FindFirstChild("Bahaya")
    if bahaya then
        for _, desc in ipairs(bahaya:GetDescendants()) do
            if desc:IsA("BasePart") then
                local low = desc.Name:lower()
                if low:find("peringatan", 1, true) or low:find("cahayabahaya", 1, true) then
                    local dx = tx - desc.Position.X
                    local dz = tz - desc.Position.Z
                    local warnRad = math.max(desc.Size.X, desc.Size.Z) * 0.5 + 14
                    if (dx * dx + dz * dz) < (warnRad * warnRad) then
                        GameState.GodOrbitAngle = (GameState.GodOrbitAngle + 1.15) % (math.pi * 2)
                        tx = centerX + math.cos(GameState.GodOrbitAngle) * orbitR
                        tz = centerZ + math.sin(GameState.GodOrbitAngle) * orbitR
                        break
                    end
                end
            end
        end
    end

    local pad = GodEngine.EnsurePad()
    pad.CFrame = CFrame.new(tx, alt - 3.5, tz)

    local targetPos = Vector3.new(tx, alt, tz)
    local lookAheadAngle = GameState.GodOrbitAngle + 0.15
    local lookPos = Vector3.new(
        centerX + math.cos(lookAheadAngle) * orbitR,
        alt,
        centerZ + math.sin(lookAheadAngle) * orbitR
    )

    pcall(function()
        root.AssemblyLinearVelocity = Vector3.zero
        root.AssemblyAngularVelocity = Vector3.zero
        root.CFrame = CFrame.lookAt(targetPos, lookPos)
    end)

    GameState.GodActive = true
    GameState.SurviveAction = ("God Mode (Safe Sky Y=%d)"):format(math.floor(alt))
end

-- =========================================================================
-- AUTO COLLECT COINS ENGINE (HujanDuit, Bansos, Konvoi, Losi, PanjatPinang, etc.)
-- =========================================================================
local CoinEngine = {}

local COIN_KEYWORDS = {
    "koin", "coin", "uang", "duit", "receh", "cash", "gold", "emas",
    "bansos", "losi", "hadiah", "harta", "pinang",
}

local function getInstPos(inst)
    if inst:IsA("BasePart") then return inst.Position end
    if inst:IsA("Attachment") then return inst.WorldPosition end
    if inst:IsA("Model") then
        local prim = inst.PrimaryPart or inst:FindFirstChildWhichIsA("BasePart")
        if prim then return prim.Position end
        local ok, cf = pcall(function() return inst:GetPivot() end)
        if ok and cf then return cf.Position end
    end
    return nil
end

function CoinEngine.ScanCoins(waterY)
    local coins = {}
    local seen = {}
    local srvNow = workspace:GetServerTimeNow()

    local function pushCoin(pos, val, kind, inst)
        if not pos or pos.Y > 230 or pos.Y <= (waterY + 0.1) then return end
        local key = math.floor(pos.X * 0.5) .. ":" .. math.floor(pos.Z * 0.5)
        if seen[key] then return end
        seen[key] = true
        coins[#coins + 1] = { Pos = pos, Value = val or 5, Kind = kind or "Coin", Inst = inst }
    end

    -- 1) Official Hujan Duit server markers (Tag: "KoinHujan", Uang=+25, Koin=+10)
    for _, inst in ipairs(CollectionService:GetTagged("KoinHujan")) do
        if inst:GetAttribute("HujanDipungut") == nil then
            local landAt = inst:GetAttribute("HujanMendarat")
            if type(landAt) ~= "number" or landAt <= (srvNow + 0.25) then
                local pos = getInstPos(inst)
                local val = tonumber(inst:GetAttribute("HujanNilai")) or 10
                local kind = tostring(inst:GetAttribute("HujanJenis") or "Koin")
                pushCoin(pos, val, kind, inst)
            end
        end
    end

    -- 2) Match coin drops & coin-giving NPCs/crates in Workspace.Bahaya & Workspace.Efek
    local function scanContainer(rootObj)
        if not rootObj then return end
        for _, desc in ipairs(rootObj:GetDescendants()) do
            if desc:IsA("Model") or desc:IsA("BasePart") then
                local low = desc.Name:lower()
                if not low:find("koinhujanlokal", 1, true) and not low:find("bayangan", 1, true)
                    and not low:find("peringatan", 1, true) and not low:find("mbg", 1, true)
                    and desc:GetAttribute("Used") ~= true and desc:GetAttribute("HujanDipungut") == nil then
                    local matched = false
                    for _, ck in ipairs(COIN_KEYWORDS) do
                        if low:find(ck, 1, true) then matched = true break end
                    end
                    if matched then
                        if desc:IsA("BasePart") and desc.Size.Magnitude > 30 then
                            continue
                        end
                        local pos = getInstPos(desc)
                        if pos then
                            local val = low:find("bansos", 1, true) and 25
                                or (low:find("pinang", 1, true) and 40
                                or (low:find("uang", 1, true) and 25
                                or (low:find("losi", 1, true) and 15 or 8)))
                            pushCoin(pos, val, desc.Name, desc)
                        end
                    end
                end
            end
        end
    end

    scanContainer(workspace:FindFirstChild("Bahaya"))
    scanContainer(workspace:FindFirstChild("Efek"))

    GameState.CoinCount = #coins
    return coins
end

function CoinEngine.Step()
    if not Config.AutoCollectCoins or not isInMatch() or not isAliveInMatch() then
        GameState.CoinCount = 0
        return false
    end

    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not char or not root or not hum or hum.Health <= 0 or root.Position.Y > 240 then
        return false
    end

    local now = os.clock()
    local activeSet = getActiveHazardSet()
    local waterY = getLiveWaterSurfaceY(activeSet)
    local coins = CoinEngine.ScanCoins(waterY)
    if #coins == 0 then
        return false
    end

    local myPos = root.Position
    local circles, lines = {}, {}
    if Config.SafeCoinOnly then
        circles, lines = SurviveEngine.ScanThreats()
    end

    local bestCoin, bestScore = nil, -1e9
    for _, c in ipairs(coins) do
        local safe = true
        if Config.SafeCoinOnly and isPosThreatened(c.Pos, circles, lines, 2.8) then
            safe = false
        end
        if safe and islandNormalizedRadius(c.Pos.X, c.Pos.Z) <= (GameState.LiveSafeNormRadius + 16) then
            local dist = (Vector2.new(c.Pos.X - myPos.X, c.Pos.Z - myPos.Z)).Magnitude
            local sc = (c.Value * 6) - dist
            if sc > bestScore then
                bestScore = sc
                bestCoin = c
            end
        end
    end

    if not bestCoin then
        return false
    end

    if Config.CoinMethod == "Teleport" then
        local delay = math.clamp(tonumber(Config.CoinTPDelay) or 0.25, 0.1, 1.5)
        if (now - GameState.LastCoinTP) >= delay then
            GameState.LastCoinTP = now
            GameState.CoinHoldUntil = now + 0.18
            local tpPos = bestCoin.Pos + Vector3.new(0, 2.0, 0)
            pcall(function()
                root.AssemblyLinearVelocity = Vector3.zero
                root.AssemblyAngularVelocity = Vector3.zero
                char:PivotTo(CFrame.new(tpPos))
            end)
            if type(firetouchinterest) == "function" and bestCoin.Inst then
                local part = bestCoin.Inst:IsA("BasePart") and bestCoin.Inst or bestCoin.Inst:FindFirstChildWhichIsA("BasePart")
                if part then
                    pcall(firetouchinterest, root, part, 0)
                    pcall(firetouchinterest, root, part, 1)
                end
            end
            GameState.SurviveAction = ("Collect Coin [TP] (%d left)"):format(#coins)
        end
        return true
    else
        -- Method: Walk (yield if currently in water or immediate danger!)
        local inWater = isPlayerInWater(char, root, hum, waterY)
        if inWater or (Config.SafeCoinOnly and isPosThreatened(myPos, circles, lines, 3.0)) then
            return false
        end
        GameState.CommittedTarget = bestCoin.Pos
        GameState.SurviveAction = ("Collect Coin [Walk] (%d left)"):format(#coins)
        local dist = (Vector2.new(bestCoin.Pos.X - myPos.X, bestCoin.Pos.Z - myPos.Z)).Magnitude
        local moveTarget = bestCoin.Pos
        if dist > 24 then
            if (not GameState.CurrentWaypoints) or (now - GameState.LastPathAt) >= 1.1 then
                GameState.LastPathAt = now
                local okP, path = pcall(function()
                    local p = PathfindingService:CreatePath({ AgentRadius = 2.2, AgentHeight = 5.5, AgentCanJump = true })
                    p:ComputeAsync(myPos, bestCoin.Pos)
                    return p
                end)
                if okP and path and path.Status == Enum.PathStatus.Success then
                    local wps = path:GetWaypoints()
                    if #wps >= 2 then
                        GameState.CurrentWaypoints = wps
                        GameState.CurrentWaypointIdx = 2
                    end
                end
            end
            if GameState.CurrentWaypoints then
                while GameState.CurrentWaypointIdx <= #GameState.CurrentWaypoints do
                    local wp = GameState.CurrentWaypoints[GameState.CurrentWaypointIdx]
                    if (Vector2.new(wp.Position.X - myPos.X, wp.Position.Z - myPos.Z)).Magnitude <= 3.8 then
                        GameState.CurrentWaypointIdx = GameState.CurrentWaypointIdx + 1
                    else
                        moveTarget = wp.Position
                        if wp.Action == Enum.PathWaypointAction.Jump and (now - GameState.LastJumpAt) >= 0.65 then
                            GameState.LastJumpAt = now
                            hum.Jump = true
                        end
                        break
                    end
                end
            end
        end
        hum:MoveTo(moveTarget)
        if (moveTarget.Y - myPos.Y) > 1.8 and (now - GameState.LastJumpAt) >= 0.75 then
            GameState.LastJumpAt = now
            hum.Jump = true
        end
        return true
    end
end

-- =========================================================================
-- COMBAT ENGINE (Auto Hit Bantal Melee at Nearby Opponent Players / Bots)
-- =========================================================================
local CombatEngine = {}

function CombatEngine.PickTarget(myPos)
    local maxRange = math.clamp(tonumber(Config.BantalRange) or 14, 6, 24)
    local mode = Config.BantalPriority or "Nearest"
    local bestRoot, bestScore = nil, -1e9

    local function evalCandidate(model)
        if not model or model == LocalPlayer.Character then return end
        if model:GetAttribute("Hantu") == true then return end
        local okLock = isLockedTargetModel(model)
        if not okLock then return end
        local root = model:FindFirstChild("HumanoidRootPart")
        local hum = model:FindFirstChildOfClass("Humanoid")
        if not root or not hum or hum.Health <= 0 then return end
        local pos = root.Position
        if pos.Y > 235 or pos.Y < -20 then return end
        local dist = (pos - myPos).Magnitude
        if dist > maxRange then return end

        local sc = 0
        if mode == "Near Edge / Water" then
            local normR = islandNormalizedRadius(pos.X, pos.Z)
            sc = normR * 3.0 - dist * 1.5
        elseif mode == "Lowest HP" then
            sc = (100 - hum.Health) * 4.0 - dist * 1.2
        else
            -- Nearest
            sc = 100 - dist * 3.0
        end
        if sc > bestScore then
            bestScore = sc
            bestRoot = root
        end
    end

    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer and plr.Character then
            evalCandidate(plr.Character)
        end
    end

    if Config.BantalTargetBots then
        local bots = workspace:FindFirstChild("PemainBot")
        if bots then
            for _, bot in ipairs(bots:GetChildren()) do
                if bot:IsA("Model") then
                    evalCandidate(bot)
                end
            end
        end
    end

    return bestRoot
end

function CombatEngine.Step()
    if not Config.AutoBantal or GameState.BantalBusy or not isInMatch() or not isAliveInMatch() then
        return
    end
    local now = os.clock()
    if (now - GameState.LastBantalAt) < 0.25 then
        return
    end

    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not char or not root or not hum or hum.Health <= 0 or root.Position.Y > 240 then
        return
    end

    local tool = findReadyItemTool(char, "Bantal")
    if not tool then
        return
    end

    local useRF = getServiceRemote("ItemService", "RF", "Use")
    if not useRF or not useRF:IsA("RemoteFunction") then
        return
    end

    local targetRoot = CombatEngine.PickTarget(root.Position)
    if not targetRoot or not targetRoot.Parent then
        return
    end

    GameState.LastBantalAt = now
    GameState.BantalBusy = true

    task.spawn(function()
        local prevTool = char:FindFirstChildOfClass("Tool")
        local needEquip = (tool.Parent ~= char)
        if needEquip then
            pcall(function() hum:EquipTool(tool) end)
        end

        if Session.Alive and tool.Parent == char and targetRoot.Parent and root.Parent then
            local aimPos = targetRoot.Position
            -- Only snap facing when standing still so running/following stays 100% fluid without micro-stutter
            if hum.MoveDirection.Magnitude < 0.1 then
                pcall(function()
                    local lookAt = Vector3.new(aimPos.X, root.Position.Y, aimPos.Z)
                    if (lookAt - root.Position).Magnitude > 0.3 then
                        root.CFrame = CFrame.lookAt(root.Position, lookAt)
                    end
                end)
            end
            pcall(function()
                useRF:InvokeServer(tool, aimPos, nil)
            end)
        end

        if needEquip then
            local bp = LocalPlayer:FindFirstChildOfClass("Backpack")
            if prevTool and prevTool ~= tool and bp and prevTool.Parent == bp then
                pcall(function() hum:EquipTool(prevTool) end)
            elseif tool.Parent == char then
                pcall(function() hum:UnequipTools() end)
            end
        end
        GameState.BantalBusy = false
    end)
end

-- =========================================================================
-- LOBBY JOIN PAD MOVEMENT
-- =========================================================================
local function teleportToPad(pad)
    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if not char or not root or not pad or not pad:IsDescendantOf(workspace) then
        return false
    end
    local rx = (math.random() * 0.6 - 0.3) * pad.Size.X
    local rz = (math.random() * 0.6 - 0.3) * pad.Size.Z
    local pos = pad.Position + Vector3.new(rx, pad.Size.Y * 0.5 + 3.2, rz)
    local look = Vector3.new(pad.CFrame.LookVector.X, 0, pad.CFrame.LookVector.Z)
    local dir = look.Magnitude > 0.01 and look.Unit or Vector3.new(0, 0, 1)
    root.AssemblyLinearVelocity = Vector3.zero
    root.AssemblyAngularVelocity = Vector3.zero
    char:PivotTo(CFrame.lookAt(pos, pos + dir))
    return true
end

local function walkToPad(pad)
    if GameState.Walking then return false end
    local char = LocalPlayer.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    local root = char and char:FindFirstChild("HumanoidRootPart")
    if not char or not hum or hum.Health <= 0 or not root or not pad or not pad:IsDescendantOf(workspace) then
        return false
    end
    GameState.Walking = true
    local target = pad.Position + Vector3.new(0, pad.Size.Y * 0.5 + 1.5, 0)
    local okPath, path = pcall(function()
        local p = PathfindingService:CreatePath({ AgentRadius = 2, AgentHeight = 5, AgentCanJump = true })
        p:ComputeAsync(root.Position, target)
        return p
    end)

    if okPath and path and path.Status == Enum.PathStatus.Success then
        for _, wp in ipairs(path:GetWaypoints()) do
            if not Session.Alive or LocalPlayer.Character ~= char or hum.Health <= 0 or isInMatch() or isReadyOnPad() then
                break
            end
            if wp.Action == Enum.PathWaypointAction.Jump then
                hum.Jump = true
            end
            hum:MoveTo(wp.Position)
            local stepDeadline = os.clock() + 1.8
            while Session.Alive and LocalPlayer.Character == char and hum.Health > 0 and os.clock() < stepDeadline do
                if (root.Position - wp.Position).Magnitude <= 3.5 or isPhysicallyOnPad(root, pad) then
                    break
                end
                task.wait(0.08)
            end
            if isPhysicallyOnPad(root, pad) then break end
        end
    else
        hum:MoveTo(target)
        local deadline = os.clock() + 4
        while Session.Alive and LocalPlayer.Character == char and hum.Health > 0 and os.clock() < deadline do
            if isPhysicallyOnPad(root, pad) or isReadyOnPad() or isInMatch() then break end
            task.wait(0.1)
        end
    end
    GameState.Walking = false
    return isPhysicallyOnPad(root, pad) or isReadyOnPad()
end

local function moveToJoinPad(manual)
    if GameState.Departing ~= nil then
        if manual then notify("Join Game", "Currently departing to server...", "info", 2) end
        return false
    end
    if GameState.Role == "Match" then
        if manual then notify("Join Game", "You are already on a Match server.", "warning", 2.5) end
        return false
    end
    if isInMatch() then
        if manual then notify("Join Game", "You are currently in an active match.", "info", 2.5) end
        return false
    end
    local pad = getJoinPad()
    if not pad then
        if manual then notify("Join Game", "Join pad (LobiKampung) not found yet.", "warning", 3) end
        return false
    end
    armTeleportReload()
    if Config.MoveMode == "Walk" then
        return walkToPad(pad)
    end
    return teleportToPad(pad)
end

local function invokeBackToLobby(manual)
    local rf = getServiceRemote("MatchHostService", "RF", "BackToLobby")
    if not rf or not rf:IsA("RemoteFunction") then
        if manual then notify("Lobby", "BackToLobby service unavailable.", "warning", 3) end
        return false
    end
    armTeleportReload()
    local ok, res = pcall(function() return rf:InvokeServer() end)
    if ok and res == true then
        if manual then notify("Lobby", "Returning to lobby...", "check", 2.5) end
        return true
    end
    if manual then
        notify("Lobby", "Cannot return yet (wait until eliminated or match ends).", "warning", 3)
    end
    return false
end

-- =========================================================================
-- STEALTH-X UI WINDOW
-- =========================================================================
local okWin, Window = pcall(function()
    return StealthX:Window({
        Title = "Stealth-X  |  Survive Indonesia",
        Footer = StealthX.SupportsAnimatedFooter and {
            Texts = { "Developed by Naell", "Survive Indonesia", ".gg/stealth-x" },
            TypeSpeed = 0.055,
            EraseSpeed = 0.03,
            HoldTime = 2.0,
        } or "Developed by Naell",
        Icon = "87395407706954",
        FloatingIcon = "https://raw.githubusercontent.com/naells/NaellUI/refs/heads/main/img/stealthxlogo.jpg",
        Topbar = { ButtonsType = "Default" },
        ElementShape = "Pill",
        GlassEffect = true,
        HoverEffect = true,
        ThemeTransparency = 0,
        OverlayTransparency = 0.35,
        Color = ACCENT_COLOR,
        Transparency = 0.1,
        ["Tab Width"] = 160,
        FeatureSpacing = 4,
        CardColor = Color3.fromRGB(30, 30, 30),
        CardTransparency = 0.12,
        ButtonColor = Color3.fromRGB(14, 14, 14),
        ButtonTransparency = 0.12,
        ControlColor = Color3.fromRGB(14, 14, 14),
        ControlTransparency = 0.12,
        GlobalChat = true,
        AnnouncePopup = false,
        ChatAll = true,
        DisableDefaultToggleKey = false,
        ToggleKey = Enum.KeyCode.G,
        Version = "1.1",
        User = {
            Enabled = true,
            Anonymous = false,
        },
    })
end)

if not okWin or not Window then
    warn("[Stealth-X Survive Indonesia] Failed to create window: " .. tostring(Window))
    Session:Cleanup()
    return
end

Session.Window = Window
if type(Window.OnDestroy) == "function" then
    Window:OnDestroy(function()
        Session:Cleanup()
    end)
end

Window:Tag({
    Title = "Survive ID",
    Icon = "crown-line-bold",
    Color = Color3.fromHex("#A78BFA"),
})

-- Main Tab
local MainTab = Window:AddTab({
    Name = "Main",
    Icon = "gamepad-bold",
})

-- Status & Auto Join Section
local JoinSection = MainTab:Section({
    Title = "Auto Join",
    Icon = "play-bold",
    Box = true,
    BoxBorder = true,
    Opened = false,
})

local statusParagraph = JoinSection:AddParagraph({
    Title = "Live Status",
    Content = "Initializing...",
    Icon = "info-square-bold",
})

local lastStatusText = ""
local function updateStatus()
    local state = GameState.Round
    local phase = state and tostring(state.Phase or "Unknown") or "Syncing"
    local padCount = state and tonumber(state.PadCount) or 0
    local readyText = GameState.Departing and ("Departing (" .. tostring(GameState.Departing) .. ")")
        or (isInMatch() and (isAliveInMatch() and "In Match (Alive)" or "In Match (Dead)"))
        or (isReadyOnPad() and "Ready on Pad" or "Idle")

    local timerText = ""
    if state and phase == "Intermission" and type(state.EndsAt) == "number" and padCount > 0 then
        local left = math.max(0, math.ceil(state.EndsAt - workspace:GetServerTimeNow()))
        timerText = " | Start: " .. left .. "s"
    end

    local idxPct = GameState.IndexTotal > 0 and math.floor((GameState.IndexFound / GameState.IndexTotal) * 100) or 0
    local text = string.format(
        "Server: %s | Phase: %s | Pad: %d%s\nState: %s | Survive: %s (%d threats)\nIndex: %d/%d (%d%%) | Last Word: %s",
        tostring(GameState.Role),
        phase,
        padCount,
        timerText,
        readyText,
        tostring(GameState.SurviveAction),
        GameState.ThreatCount,
        GameState.IndexFound,
        GameState.IndexTotal,
        idxPct,
        tostring(GameState.LastWrittenWord)
    )
    if text ~= lastStatusText then
        lastStatusText = text
        pcall(function()
            if statusParagraph and type(statusParagraph.Set) == "function" then
                statusParagraph:Set({ Title = "Live Status", Content = text })
            elseif statusParagraph and type(statusParagraph.SetContent) == "function" then
                statusParagraph:SetContent(text)
            end
        end)
    end
end

JoinSection:AddToggle({
    Title = "Auto Join Game",
    Content = "Step onto the lobby join pad automatically.",
    ConfigKey = "SurviveID_AutoJoin",
    Default = false,
    Callback = function(value)
        Config.AutoJoin = value == true
        if Config.AutoJoin then armTeleportReload() end
    end,
})

JoinSection:AddDropdown({
    Title = "Move Mode",
    Content = "How to reach the join pad.",
    ConfigKey = "SurviveID_MoveMode",
    Options = { "Teleport", "Walk" },
    Default = "Teleport",
    Callback = function(value)
        if value == "Teleport" or value == "Walk" then Config.MoveMode = value end
    end,
})

JoinSection:AddToggle({
    Title = "Stay On Pad",
    Content = "Return to the pad if pushed off.",
    ConfigKey = "SurviveID_StayOnPad",
    Default = true,
    Callback = function(value) Config.StayOnPad = value == true end,
})

JoinSection:AddToggle({
    Title = "Auto Return to Lobby",
    Content = "Return to lobby from Match server automatically.",
    ConfigKey = "SurviveID_AutoReturn",
    Default = false,
    Callback = function(value)
        Config.AutoReturn = value == true
        GameState.ReturnReadySince = nil
        if Config.AutoReturn then armTeleportReload() end
    end,
})

JoinSection:AddDropdown({
    Title = "Return Timing",
    Content = "When to leave the Match server.",
    ConfigKey = "SurviveID_ReturnTiming",
    Options = { "Match End", "On Eliminated" },
    Default = "Match End",
    Callback = function(value)
        if value == "Match End" or value == "On Eliminated" then
            Config.ReturnTiming = value
            GameState.ReturnReadySince = nil
        end
    end,
})

JoinSection:AddSlider({
    Title = "Return Delay (s)",
    Content = "Delay before leaving to lobby.",
    ConfigKey = "SurviveID_ReturnDelay",
    Min = 0,
    Max = 10,
    Increment = 1,
    Default = 2,
    Callback = function(value)
        local n = tonumber(value)
        if n then Config.ReturnDelay = math.clamp(math.floor(n), 0, 10) end
    end,
})

JoinSection:AddButtonGroup({
    Buttons = {
        {
            Title = "Join Now",
            Icon = "play-bold",
            Callback = function()
                task.spawn(function()
                    if moveToJoinPad(true) then notify("Join Game", "Moved to join pad.", "check", 2) end
                end)
            end,
        },
        {
            Title = "Back to Lobby",
            Icon = "home-bold",
            Callback = function()
                task.spawn(function() invokeBackToLobby(true) end)
            end,
        },
    },
})

-- Auto Write Word Section
local WriteSection = MainTab:Section({
    Title = "Auto Write Word",
    Icon = "pen-new-square-bold",
    Box = true,
    BoxBorder = true,
    Opened = false,
})

WriteSection:AddToggle({
    Title = "Auto Write Word",
    Content = "Auto-submit top priority word on your writer turn.",
    ConfigKey = "SurviveID_AutoWrite",
    Default = false,
    Callback = function(value)
        Config.AutoWrite = value == true
    end,
})

WriteSection:AddToggle({
    Title = "Auto Index Kata",
    Content = "Auto-write words NOT yet unlocked in Buku Kata / Index first.",
    ConfigKey = "SurviveID_AutoIndex",
    Default = false,
    Callback = function(value)
        Config.AutoIndex = value == true
        if Config.AutoIndex then
            task.spawn(function()
                IndexEngine.SyncProfile()
                updateStatus()
            end)
        end
    end,
})

WriteSection:AddToggle({
    Title = "Auto Claim Index Coins",
    Content = "Automatically claim unlocked 25%/50%/75%/100% Index coin rewards.",
    ConfigKey = "SurviveID_AutoClaimIndex",
    Default = true,
    Callback = function(value)
        Config.AutoClaimIndex = value == true
    end,
})

WriteSection:AddDropdown({
    Title = "Word Priority",
    Content = "Priority ranking used when choosing a word.",
    ConfigKey = "SurviveID_WordPriority",
    Options = {
        "Deadliest (D5 -> D3)",
        "Secret & Bosses",
        "Survival & Heal",
        "Suggested Choices",
        "Custom List",
    },
    Default = "Deadliest (D5 -> D3)",
    Callback = function(value)
        if type(value) == "string" and value ~= "" then
            Config.WordPriority = value
        end
    end,
})

WriteSection:AddToggle({
    Title = "Smart Heal (Low HP)",
    Content = "Prioritize heal/clear words when HP <= 50%.",
    ConfigKey = "SurviveID_SmartHealLowHP",
    Default = true,
    Callback = function(value) Config.SmartHealLowHP = value == true end,
})

WriteSection:AddToggle({
    Title = "Avoid Active Words",
    Content = "Skip hazards already active to stack new effects.",
    ConfigKey = "SurviveID_AvoidActiveWords",
    Default = true,
    Callback = function(value) Config.AvoidActiveWords = value == true end,
})

WriteSection:AddInput({
    Title = "Custom Priority",
    Content = "Comma-separated words for Custom List mode.",
    ConfigKey = "SurviveID_CustomWords",
    Placeholder = "caseoh, eren, goku, tsunami, gunungmeletus",
    Default = "caseoh, eren, goku, tsunami, gunungmeletus",
    Callback = function(value)
        if type(value) == "string" then Config.CustomWords = value end
    end,
})

WriteSection:AddSlider({
    Title = "Typing Delay (s)",
    Content = "Natural typing delay before sending word.",
    ConfigKey = "SurviveID_TypingDelay",
    Min = 0,
    Max = 5,
    Increment = 0.2,
    Default = 1.0,
    Callback = function(value)
        local n = tonumber(value)
        if n then Config.TypingDelay = math.clamp(n, 0, 5) end
    end,
})

WriteSection:AddButtonGroup({
    Buttons = {
        {
            Title = "Write Now",
            Icon = "pen-new-square-bold",
            Callback = function()
                task.spawn(function()
                    if WordEngine.PerformWrite(true) then
                        notify("Auto Write", "Submitted: " .. tostring(GameState.LastWrittenWord), "check", 2)
                    end
                end)
            end,
        },
        {
            Title = "Claim Index",
            Icon = "star-bold",
            Callback = function()
                task.spawn(function()
                    IndexEngine.SyncProfile()
                    IndexEngine.ClaimAll(true)
                    updateStatus()
                end)
            end,
        },
    },
})

-- God Mode Section (in Main Tab)
local GodSection = MainTab:Section({
    Title = "God Mode",
    Icon = "shield-star-bold",
    Box = true,
    BoxBorder = true,
    Opened = false,
})

GodSection:AddToggle({
    Title = "God Mode",
    Content = "Protect character in match using selected God Mode Style.",
    ConfigKey = "SurviveID_GodMode",
    Default = false,
    Callback = function(value)
        Config.GodMode = value == true
        if not Config.GodMode then
            GameState.GodNeedLightningDodge = false
            GodEngine.DestroyPad(true)
            if not Config.AutoSurvive then
                GameState.SurviveAction = "Idle"
            end
        end
    end,
})

GodSection:AddDropdown({
    Title = "God Mode Style",
    Content = "Choose ground (no float) or sky protection mode.",
    ConfigKey = "SurviveID_GodModeStyle",
    Options = {
        "Ground Blink (No Float)",
        "Tower Perch (No Float)",
        "Ground Defense (No TP)",
        "Safe Sky (Float)",
    },
    Default = "Ground Blink (No Float)",
    Callback = function(value)
        if type(value) == "string" and value ~= "" then
            Config.GodModeStyle = value
            if value ~= "Safe Sky (Float)" and GameState.GodPad then
                GodEngine.DestroyPad(true)
            end
        end
    end,
})

GodSection:AddSlider({
    Title = "Sky Altitude",
    Content = "Hover height for Safe Sky (Float) mode (65 - 180).",
    ConfigKey = "SurviveID_GodAltitude",
    Min = 65,
    Max = 180,
    Increment = 5,
    Default = 115,
    Callback = function(value)
        local n = tonumber(value)
        if n then Config.GodAltitude = math.clamp(math.floor(n), 65, 180) end
    end,
})

GodSection:AddToggle({
    Title = "Anti-Ragdoll & Knockback",
    Content = "Block ragdoll, platform stand & extreme knockback impulses.",
    ConfigKey = "SurviveID_AntiRagdoll",
    Default = true,
    Callback = function(value)
        Config.AntiRagdoll = value == true
    end,
})

GodSection:AddToggle({
    Title = "Auto Use Heal / Shield Items",
    Content = "Auto-use owned KotakP3K, Plester & GelembungSabun when hurt/threatened.",
    ConfigKey = "SurviveID_AutoUseItems",
    Default = true,
    Callback = function(value)
        Config.AutoUseItems = value == true
    end,
})

-- Smart Auto Survive Section
local SurviveSection = MainTab:Section({
    Title = "Smart Auto Survive",
    Icon = "shield-check-bold",
    Box = true,
    BoxBorder = true,
    Opened = false,
})

SurviveSection:AddToggle({
    Title = "Smart Auto Survive",
    Content = "Walk smartly to dodge hazards, creatures & cliffs.",
    ConfigKey = "SurviveID_AutoSurvive",
    Default = false,
    Callback = function(value)
        Config.AutoSurvive = value == true
        if not Config.AutoSurvive then
            GameState.SurviveAction = "Idle"
        end
    end,
})

SurviveSection:AddToggle({
    Title = "Speed Walk (No Stamina)",
    Content = "Boost base walk speed via WalkBase without using Shift stamina.",
    ConfigKey = "SurviveID_SpeedWalk",
    Default = true,
    Callback = function(value)
        Config.SpeedWalk = value == true
        if not Config.SpeedWalk then
            SurviveEngine.RestoreWalkSpeed()
        end
    end,
})

SurviveSection:AddSlider({
    Title = "Walk Speed",
    Content = "Custom walk speed (16 = default, max 40).",
    ConfigKey = "SurviveID_WalkSpeed",
    Min = 16,
    Max = 40,
    Increment = 1,
    Default = 28,
    Callback = function(value)
        local n = tonumber(value)
        if n then Config.WalkSpeed = math.clamp(math.floor(n), 16, 40) end
    end,
})

SurviveSection:AddToggle({
    Title = "Seek High Ground",
    Content = "Climb hills/towers during Flood, Tsunami or Lava.",
    ConfigKey = "SurviveID_SeekHighGround",
    Default = true,
    Callback = function(value) Config.SeekHighGround = value == true end,
})

SurviveSection:AddToggle({
    Title = "Auto Take Sembuh (Heal)",
    Content = "Collect safe Sembuh / Mangkuk / Bansos / Warung / RumahSakit / Losi heals when hurt.",
    ConfigKey = "SurviveID_AutoCollectHeals",
    Default = true,
    Callback = function(value) Config.AutoCollectHeals = value == true end,
})

SurviveSection:AddDropdown({
    Title = "Heal Collect Method",
    Content = "Teleport & Return (instant grab + back to safe spot) or Walk.",
    ConfigKey = "SurviveID_HealMethod",
    Options = { "Teleport & Return", "Walk" },
    Default = "Teleport & Return",
    Callback = function(value)
        if value == "Teleport & Return" or value == "Walk" then
            Config.HealMethod = value
        end
    end,
})

SurviveSection:AddSlider({
    Title = "Heal Trigger HP (%)",
    Content = "Seek Sembuh & auto-use Plester/KotakP3K when HP <= this %.",
    ConfigKey = "SurviveID_HealThreshold",
    Min = 30,
    Max = 99,
    Increment = 1,
    Default = 85,
    Callback = function(value)
        local n = tonumber(value)
        if n then Config.HealThreshold = math.clamp(math.floor(n), 30, 99) end
    end,
})

SurviveSection:AddSlider({
    Title = "Dodge Margin",
    Content = "Safety distance multiplier around hazards.",
    ConfigKey = "SurviveID_DodgeScale",
    Min = 0.8,
    Max = 2.0,
    Increment = 0.1,
    Default = 1.2,
    Callback = function(value)
        local n = tonumber(value)
        if n then Config.DodgeScale = math.clamp(n, 0.8, 2.0) end
    end,
})

-- Auto Collect Coins Section (in Main Tab)
local CoinSection = MainTab:Section({
    Title = "Auto Collect Coins",
    Icon = "star-bold",
    Box = true,
    BoxBorder = true,
    Opened = false,
})

CoinSection:AddToggle({
    Title = "Auto Collect Coins",
    Content = "Collect Hujan Duit (Koin/Uang), Bansos, Konvoi, Losi & PanjatPinang.",
    ConfigKey = "SurviveID_AutoCollectCoins",
    Default = false,
    Callback = function(value)
        Config.AutoCollectCoins = value == true
        if not Config.AutoCollectCoins and not Config.AutoSurvive and not Config.GodMode then
            GameState.SurviveAction = "Idle"
        end
    end,
})

CoinSection:AddDropdown({
    Title = "Collect Method",
    Content = "Choose Teleport (instant) or Walk (natural).",
    ConfigKey = "SurviveID_CoinMethod",
    Options = { "Teleport", "Walk" },
    Default = "Teleport",
    Callback = function(value)
        if value == "Teleport" or value == "Walk" then
            Config.CoinMethod = value
        end
    end,
})

CoinSection:AddToggle({
    Title = "Skip Dangerous Coins",
    Content = "Ignore coins inside active hazards, lava or water.",
    ConfigKey = "SurviveID_SafeCoinOnly",
    Default = true,
    Callback = function(value)
        Config.SafeCoinOnly = value == true
    end,
})

CoinSection:AddSlider({
    Title = "Teleport Delay (s)",
    Content = "Delay between coin teleports (Teleport method).",
    ConfigKey = "SurviveID_CoinTPDelay",
    Min = 0.1,
    Max = 1.5,
    Increment = 0.05,
    Default = 0.25,
    Callback = function(value)
        local n = tonumber(value)
        if n then Config.CoinTPDelay = math.clamp(n, 0.1, 1.5) end
    end,
})

-- Combat (Bantal) Section (in Main Tab)
local CombatSection = MainTab:Section({
    Title = "Combat (Bantal)",
    Icon = "bolt-bold",
    Box = true,
    BoxBorder = true,
    Opened = false,
})

CombatSection:AddToggle({
    Title = "Auto Hit Bantal",
    Content = "Auto-equip & swing Bantal at nearby opponents to ragdoll them (no FPS lock).",
    ConfigKey = "SurviveID_AutoBantal",
    Default = false,
    Callback = function(value)
        Config.AutoBantal = value == true
    end,
})

CombatSection:AddToggle({
    Title = "Auto Follow Target",
    Content = "Safely chase opponent players for Bantal while dodging all hazards.",
    ConfigKey = "SurviveID_BantalAutoFollow",
    Default = false,
    Callback = function(value)
        Config.BantalAutoFollow = value == true
    end,
})

CombatSection:AddToggle({
    Title = "Force Follow (Ignore Hazards)",
    Content = "Chase opponent nonstop without avoiding hazards, lava or warnings.",
    ConfigKey = "SurviveID_BantalForceFollow",
    Default = false,
    Callback = function(value)
        Config.BantalForceFollow = value == true
    end,
})

local function buildTargetPlayerOptions()
    local opts = { "Near" }
    local names = {}
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer then
            names[#names + 1] = plr.Name
        end
    end
    table.sort(names)
    for _, n in ipairs(names) do
        opts[#opts + 1] = n
    end
    if Config.BantalTargetBots then
        local bots = workspace:FindFirstChild("PemainBot")
        if bots then
            local bNames = {}
            for _, bot in ipairs(bots:GetChildren()) do
                if bot:IsA("Model") then
                    bNames[#bNames + 1] = "[Bot] " .. bot.Name
                end
            end
            table.sort(bNames)
            for _, bn in ipairs(bNames) do
                opts[#opts + 1] = bn
            end
        end
    end
    return opts
end

local targetPlayerDropdown = CombatSection:AddDropdown({
    Title = "Target Player",
    Content = "Select 'Near' for nearest opponent, or lock onto 1 specific player.",
    ConfigKey = "SurviveID_BantalTargetPlayer",
    Options = buildTargetPlayerOptions(),
    Default = "Near",
    Callback = function(value)
        if type(value) == "string" and value ~= "" then
            Config.BantalTargetPlayer = value
        else
            Config.BantalTargetPlayer = "Near"
        end
    end,
})

local function refreshTargetPlayers()
    if not targetPlayerDropdown then return end
    local opts = buildTargetPlayerOptions()
    pcall(function()
        if type(targetPlayerDropdown.SetValues) == "function" then
            targetPlayerDropdown:SetValues(opts)
        elseif type(targetPlayerDropdown.SetOptions) == "function" then
            targetPlayerDropdown:SetOptions(opts)
        end
    end)
end

Session:AddConnection(Players.PlayerAdded:Connect(function()
    task.defer(refreshTargetPlayers)
end))
Session:AddConnection(Players.PlayerRemoving:Connect(function(plr)
    if Config.BantalTargetPlayer == plr.Name then
        Config.BantalTargetPlayer = "Near"
    end
    task.defer(refreshTargetPlayers)
end))

CombatSection:AddButton({
    Title = "Refresh Target List",
    Content = "Update player & bot list in Target Player dropdown.",
    Icon = "loop",
    Callback = function()
        refreshTargetPlayers()
        notify("Combat", "Target player list updated.", "check", 2)
    end,
})

CombatSection:AddSlider({
    Title = "Follow Range",
    Content = "Max distance to safely follow an opponent (15 - 150).",
    ConfigKey = "SurviveID_BantalFollowRange",
    Min = 15,
    Max = 150,
    Increment = 5,
    Default = 65,
    Callback = function(value)
        local n = tonumber(value)
        if n then Config.BantalFollowRange = math.clamp(math.floor(n), 15, 150) end
    end,
})

CombatSection:AddDropdown({
    Title = "Target Priority",
    Content = "Which nearby opponent to hit with Bantal first.",
    ConfigKey = "SurviveID_BantalPriority",
    Options = { "Nearest", "Near Edge / Water", "Lowest HP" },
    Default = "Nearest",
    Callback = function(value)
        if type(value) == "string" and value ~= "" then
            Config.BantalPriority = value
        end
    end,
})

CombatSection:AddToggle({
    Title = "Include Bots (PemainBot)",
    Content = "Also swing Bantal at AI bots when playing solo/mixed.",
    ConfigKey = "SurviveID_BantalTargetBots",
    Default = true,
    Callback = function(value)
        Config.BantalTargetBots = value == true
    end,
})

CombatSection:AddSlider({
    Title = "Hit Range",
    Content = "Maximum melee distance to swing Bantal (6 - 24).",
    ConfigKey = "SurviveID_BantalRange",
    Min = 6,
    Max = 24,
    Increment = 1,
    Default = 14,
    Callback = function(value)
        local n = tonumber(value)
        if n then Config.BantalRange = math.clamp(math.floor(n), 6, 24) end
    end,
})

-- Settings Tab
local UtilTab = Window:AddTab({
    Name = "Settings",
    Icon = "settings-bold",
})

local UtilSection = UtilTab:Section({
    Title = "Session & Teleport",
    Icon = "settings-bold",
    Box = true,
    BoxBorder = true,
    Opened = false,
})

UtilSection:AddToggle({
    Title = "Anti-AFK",
    Content = "Prevent 20-minute idle disconnect.",
    ConfigKey = "SurviveID_AntiAFK",
    Default = true,
    Callback = function(value) Config.AntiAFK = value == true end,
})

local hasQot = type(queue_on_teleport or (syn and syn.queue_on_teleport) or queueonteleport) == "function"
UtilSection:AddToggle({
    Title = "Auto Execute on Teleport",
    Content = hasQot and "Reload loader when switching Lobby & Match servers." or "Unsupported on this executor.",
    ConfigKey = "SurviveID_ReloadOnTP",
    Default = true,
    Callback = function(value)
        Config.ReloadOnTP = value == true
        saveReloadPref()
        if Config.ReloadOnTP then armTeleportReload() end
    end,
})

local ConfigAPI = StealthX.Config
if type(ConfigAPI) == "table" then
    local CfgSection = UtilTab:Section({
        Title = "Config Manager",
        Icon = "folder-with-files-bold",
        Box = true,
        BoxBorder = true,
        Opened = false,
    })

    local configName = "default"
    CfgSection:AddInput({
        Title = "Profile Name",
        Placeholder = "default",
        Default = "default",
        Callback = function(value)
            if type(value) == "string" and value:match("%S") then configName = value end
        end,
    })

    CfgSection:AddButtonGroup({
        Buttons = {
            {
                Title = "Save Config",
                Icon = "check",
                Callback = function()
                    if type(ConfigAPI.Save) ~= "function" then return end
                    local ok, msg = ConfigAPI:Save(configName)
                    notify("Config", ok and ("Saved '" .. tostring(msg) .. "'") or tostring(msg), ok and "check" or "warning", 3)
                end,
            },
            {
                Title = "Load Config",
                Icon = "loop",
                Callback = function()
                    if type(ConfigAPI.Load) ~= "function" then return end
                    local ok, msg = ConfigAPI:Load(configName)
                    notify("Config", ok and ("Loaded '" .. tostring(msg) .. "'") or tostring(msg), ok and "check" or "warning", 3)
                end,
            },
        },
    })

    CfgSection:AddButtonGroup({
        Buttons = {
            {
                Title = "Set Auto-Load",
                Icon = "star-bold",
                Callback = function()
                    if type(ConfigAPI.SetAutoLoad) ~= "function" then return end
                    local ok, msg = ConfigAPI:SetAutoLoad(configName)
                    notify("Auto-Load", ok and ("Auto-load set to '" .. tostring(msg) .. "'") or tostring(msg), ok and "check" or "warning", 3)
                end,
            },
            {
                Title = "Clear Auto-Load",
                Icon = "close",
                Callback = function()
                    if type(ConfigAPI.ClearAutoLoad) ~= "function" then return end
                    ConfigAPI:ClearAutoLoad()
                    notify("Auto-Load", "Auto-load cleared.", "info", 2)
                end,
            },
        },
    })
end

-- Bind Knit Remote Events
local function bindGameRemotes()
    local roleChanged = getServiceRemote("MatchHostService", "RE", "RoleChanged")
    if roleChanged and roleChanged:IsA("RemoteEvent") then
        Session:AddConnection(roleChanged.OnClientEvent:Connect(function(role)
            if role == "Lobby" or role == "Match" or role == "Local" then
                GameState.Role = role
                updateStatus()
            end
        end))
    end

    local departing = getServiceRemote("MatchHostService", "RE", "Departing")
    if departing and departing:IsA("RemoteEvent") then
        Session:AddConnection(departing.OnClientEvent:Connect(function(kind)
            if kind == "Match" or kind == "Home" then
                GameState.Departing = kind
                armTeleportReload()
                updateStatus()
            end
        end))
    end

    local departFailed = getServiceRemote("MatchHostService", "RE", "DepartFailed")
    if departFailed and departFailed:IsA("RemoteEvent") then
        Session:AddConnection(departFailed.OnClientEvent:Connect(function()
            GameState.Departing = nil
            updateStatus()
        end))
    end

    local stateChanged = getServiceRemote("RoundService", "RE", "StateChanged")
    if stateChanged and stateChanged:IsA("RemoteEvent") then
        Session:AddConnection(stateChanged.OnClientEvent:Connect(function(state)
            if type(state) == "table" then
                GameState.Round = state
                if state.Phase == "Waiting" or state.Phase == "Result" then
                    table.clear(GameState.RecentWritten)
                    GameState.LastWriteTurn = -1
                end
                updateStatus()
            end
        end))
    end

    local choicesRE = getServiceRemote("RoundService", "RE", "Choices")
    if choicesRE and choicesRE:IsA("RemoteEvent") then
        Session:AddConnection(choicesRE.OnClientEvent:Connect(function(payload)
            if type(payload) == "table" then
                GameState.Choices = payload
            end
        end))
    end

    local profileChanged = getServiceRemote("ProfileService", "RE", "DataChanged")
    if profileChanged and profileChanged:IsA("RemoteEvent") then
        Session:AddConnection(profileChanged.OnClientEvent:Connect(function(data)
            if type(data) == "table" then
                IndexEngine.ApplyProfileData(data)
                updateStatus()
            end
        end))
    end
end

-- Speed Walk, Water Escape Jump (60Hz), & God Mode Heartbeat keeper
Session:AddConnection(RunService.Heartbeat:Connect(function(dt)
    if not Session.Alive then return end
    SurviveEngine.ApplySpeedWalk()
    SurviveEngine.StepWaterJump()
    GodEngine.Step(dt)
end))

-- Restore WalkBase & cleanup God Mode pad on unload
local origCleanup = Session.Cleanup
function Session:Cleanup()
    pcall(function() GodEngine.DestroyPad(true) end)
    pcall(SurviveEngine.RestoreWalkSpeed)
    origCleanup(self)
end

-- Anti-AFK
Session:AddConnection(LocalPlayer.Idled:Connect(function()
    if not Session.Alive or not Config.AntiAFK then return end
    pcall(function()
        VirtualUser:CaptureController()
        VirtualUser:ClickButton2(Vector2.new(0, 0))
    end)
end))

-- Initial Sync
bindGameRemotes()
Session:AddThread(task.spawn(function()
    syncRole()
    syncRoundState()
    IndexEngine.SyncProfile()
    updateStatus()
end))

-- Worker 1: Auto Join, Auto Return & Auto Write / Auto Index Word
Session:AddThread(task.spawn(function()
    local lastResync = 0
    local lastProfileSync = 0
    while Session.Alive do
        local now = os.clock()
        if now - lastResync >= 6 then
            lastResync = now
            syncRole()
            if not GameState.Round then syncRoundState() end
        end
        if now - lastProfileSync >= 18 then
            lastProfileSync = now
            IndexEngine.SyncProfile()
            if Config.AutoClaimIndex then
                IndexEngine.ClaimAll(false)
            end
        end

        updateStatus()

        -- 1) Auto Join in Lobby / Local
        if Config.AutoJoin and GameState.Departing == nil and GameState.Role ~= "Match" and not isInMatch() then
            local state = GameState.Round
            local phaseOpen = (state == nil) or (LOBBY_PHASES[state.Phase] == true)
            if phaseOpen then
                local pad = getJoinPad()
                local char = LocalPlayer.Character
                local root = char and char:FindFirstChild("HumanoidRootPart")
                local hum = char and char:FindFirstChildOfClass("Humanoid")
                if pad and root and hum and hum.Health > 0 then
                    local needsMove = (not isReadyOnPad()) or (Config.StayOnPad and not isPhysicallyOnPad(root, pad))
                    local cooldown = Config.MoveMode == "Walk" and 2.0 or 1.2
                    if needsMove and (now - GameState.LastJoinAttempt) >= cooldown then
                        GameState.LastJoinAttempt = now
                        moveToJoinPad(false)
                    end
                end
            end
        end

        -- 2) Auto Return to Lobby in Match server
        if Config.AutoReturn and canLeaveMatch() then
            if not GameState.ReturnReadySince then
                GameState.ReturnReadySince = now
            elseif (now - GameState.ReturnReadySince) >= Config.ReturnDelay
                and (now - GameState.LastReturnAttempt) >= 4 then
                GameState.LastReturnAttempt = now
                invokeBackToLobby(false)
            end
        else
            GameState.ReturnReadySince = nil
        end

        -- 3) Auto Write / Auto Index Word on Writer Turn
        if (Config.AutoWrite or Config.AutoIndex) and not GameState.WritingBusy and isLocalWriter() then
            local turn = GameState.Round and GameState.Round.Turn or 0
            if turn ~= GameState.LastWriteTurn then
                task.spawn(function()
                    WordEngine.PerformWrite(false)
                end)
            end
        end

        task.wait(0.3)
    end
end))

-- Worker 2: Auto Collect Coins, Combat (Bola Kasti) & Smart Auto Survive (0.08s ultra-responsive loop)
Session:AddThread(task.spawn(function()
    while Session.Alive do
        pcall(CombatEngine.Step)
        local okC, handledCoin = pcall(CoinEngine.Step)
        if not (okC and handledCoin and Config.CoinMethod == "Walk") then
            pcall(SurviveEngine.Step)
        end
        task.wait(0.08)
    end
end))
