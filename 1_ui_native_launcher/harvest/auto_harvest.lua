-- ============================================================================
-- GLOBAL ENGINE FORWARD DECLARATIONS (SAFETY FALLBACK)
-- ============================================================================
_G.checkAndDropIfFull = function(...)
    if checkAndDropIfFull then return checkAndDropIfFull(...) end
    return true
end
_G.updateInvPreview = function(...)
    if updateInvPreview then return updateInvPreview(...) end
end
-- ============================================================================
-- BOREN STORE - AUTO HARVEST PRO (STANDALONE SCRIPT)
-- File: script/script code/auto_harvest.lua
-- Repo: https://github.com/rendhi69/sc_harvest_growlauncher.git
-- Fitur:
--   1. Multi-World Farm List (WORLD:DOOR:ITEM_ID) + Item ID Harvest (auto Block & Seed ID)
--   2. Multi-World Save Block/Seed Table (pilihan ALL / BLOCK / SEED) + Limit per World (10k/20k/Custom)
--      + Posisi drop rapi (skip White Door/Lock, otomatis pindah baris & tile)
--   3. Ignore Gems (blokir collect Gems ID 112 via onSendPacketRaw)
--   4. Mode 3-Zigzag Serpentine & 1-by-1
--   5. Auto Collect Block & Seed hasil harvest
--   6. Multi-World Save khusus Event / Mooncake dengan Limit Total Item
--   7. Custom List ID Item Event (Mooncake default 1058,1094,1096,1098,1828)
--   8. Unified Magni + Fuel Pack (1252 & 1746) + Gear Equip ID List (DCS 6840 / Harvester 1966/1830)
--   9. Opsional Take Floating (sapu sisa block/seed/event setelah pohon habis)
--  10. Dual UI: Dear ImGui Standalone Window + Native Growlauncher 5-Tab Menu
-- ============================================================================


local function sendPacketSafe(t, str)
    local fn = sendPacket or SendPacket
    if fn and type(fn) == "function" then
        local ok = pcall(fn, t, str)
        if ok then return true end
    end
    if growtopia and growtopia.sendPacket then
        local ok = pcall(growtopia.sendPacket, t, str)
        if ok then return true end
    end
    return false
end

local function resolveItemName(itemID)
    local id = tonumber(itemID) or 0
    if id <= 0 then return "None" end
    if getItemInfo and type(getItemInfo) == "function" then
        local ok, info = pcall(getItemInfo, id)
        if ok and info and info.name and info.name ~= "" then return tostring(info.name) end
    end
    if growtopia and growtopia.getItemName then
        local ok, nm = pcall(growtopia.getItemName, id)
        if ok and nm and nm ~= "" then return tostring(nm) end
    end
    return "ID " .. tostring(id)
end

local function logMsg(msg)
    if LogToConsole then pcall(LogToConsole, "`e[BOREN HARVEST] `w" .. tostring(msg)) end
end

local function notifyMsg(msg)
    if sendNotification then pcall(sendNotification, tostring(msg))
    elseif growtopia and growtopia.notify then pcall(growtopia.notify, tostring(msg)) end
end
local HV = {
    id      = "harvest",
    label   = "Harvest",
    VERSION = "1.2.0",
    META    = {
        type    = "boren_gl_feature",
        id      = "harvest",
        label   = "Harvest",
        order   = 15,
        enabled = true,
    },
}

HV.CFG = {
    default_item_id    = 4584,          -- Block genap / Seed ganjil (auto pair)
    drop_threshold     = 200,           -- Default 200 block (permintaan user)
    default_save_limit = 20000,         -- Default limit save world
    default_ev_limit   = 10000,         -- Default limit event world
    ignore_gems        = true,          -- Blokir collect Gems (ID 112)
    ignore_take_drop   = true,          -- Ignore take block/seed saat drop di save/event world
    harvest_mode       = "1by1",        -- "1by1" (Default: Halus & Cepat 1 Tree) | "3zigzag"
    harvest_delay      = 70,
    step_delay         = 45,
    warp_delay         = 4500,
    use_modfly         = true,
    loop_enabled       = false,
    auto_collect       = true,
    collect_range      = 4,
    take_block         = true,          -- Opsi ambil block hasil panen sesuai ID
    take_seed          = true,          -- Opsi ambil seed hasil panen sesuai ID,
    event_ids_raw      = "1058,1094,1096,1098,1828", -- Mooncakes default
    event_threshold    = 150,
    gear_world         = "",            -- 1 world khusus Magni / Fuel Pack / Gear
    auto_magni_fuel    = false,         -- Auto ambil Magni (1252) & Fuel Pack (1746)
    fuel_target_amt    = 100,
    stop_if_no_fuel    = true,          -- Proteksi: stop aman jika Fuel Pack habis di tas & Gear World
    gear_equip_ids     = "6840, 1966",  -- List ID alat/gear to equip (DCS, Harvester, dll.)
    use_dcs_harvester  = false,          -- Default OFF: Gunakan DCS & Harvester (Hand/Back)
    take_floating      = true,          -- Sapu sisa block/seed/event setelah tree habis
}

HV.STATE = {
    enabled          = false,
    running          = false,
    status_text      = "Idle",
    rows             = {},              -- { { name="W", door="D", item_id=4584, status="Ready" }, ... }
    selected_idx     = 0,
    save_rows        = {},              -- { { name="W", door="D", save_type="ALL"|"BLOCK"|"SEED", limit=20000, count=0, status="Ready" }, ... }
    selected_save    = 0,
    event_rows       = {},              -- { { name="W", door="D", limit=10000, count=0, status="Ready" }, ... }
    selected_ev      = 0,
    in_save_world    = false,
    in_event_world   = false,
    anti_take        = false,
    is_dropping      = false,
    pending_drop_id  = 0,
    pending_drop_amt = 0,
    drop_confirmed   = false,
    need_fuel        = false,
    total_harvested  = 0,
    total_dropped    = 0,
    logs             = {},
    inv_preview      = { block = 0, seed = 0, ev = 0, fuel = 0 },
}

local HUB_REF = nil
local activeSub = "farms"

-- UI Buffers
local addFarmWorldBuf = ""
local addFarmItemBuf  = "4584"

local addSaveWorldBuf = ""
local addSaveTypeBuf  = "ALL"           -- "ALL" | "BLOCK" | "SEED"
local addSaveLimitBuf = "20000"

local addEventWorldBuf = ""
local addEventLimitBuf = "10000"

local uiNotice    = ""
local CACHED_PATH = nil

-- ============================================================================
-- 1. ITEM IDs & SAFE HELPERS
-- ============================================================================
local ITEM = {
    PUNCH     = 18,
    MAIN_DOOR = 6,
    DOOR      = 8,
    GEMS      = 112,
    MAGNI     = 1252,
    DCS       = 6840,
    HARVESTER = 1830,
    SORROWS   = 1966,
    FUEL_PACK = 1746,
}

local LOCK_OR_DOOR_IDS = {
    [6] = true, [8] = true, [12] = true, [30] = true, [60] = true, [202] = true, [204] = true,
    [206] = true, [224] = true, [226] = true, [242] = true, [544] = true, [546] = true,
    [1796] = true, [2810] = true, [4428] = true, [4802] = true, [4994] = true, [7188] = true,
}

local function trimStr(s)
    local res = tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")
    return res
end

local function cleanWorldName(s)
    return trimStr(s):gsub("[^%w_]", ""):upper()
end

local function normalizeHarvestPair(itemID)
    local id = tonumber(itemID) or 4584
    if id <= 0 then id = 4584 end
    if id % 2 == 1 then return id - 1, id end
    return id, id + 1
end

local function addLog(msg)
    local clean = tostring(msg or ""):gsub("`[0-9a-zA-Z!]", "")
    local ts = ""
    if os and os.date then
        local okD, d = pcall(os.date, "[%H:%M:%S] ")
        if okD and d then ts = d end
    end
    local entry = ts .. "[HARVEST] " .. clean
    table.insert(HV.STATE.logs, 1, entry)
    if #HV.STATE.logs > 60 then table.remove(HV.STATE.logs) end
    if HUB_REF and HUB_REF.addLog then HUB_REF.addLog(entry) end
end

local function safeSleep(ms)
    local d = tonumber(ms) or 100
    if Sleep then pcall(Sleep, d)
    elseif sleep then pcall(sleep, d) end
end

local function runAsync(fn)
    if runCoroutine then pcall(runCoroutine, fn)
    else coroutine.resume(coroutine.create(fn)) end
end

-- ============================================================================
-- 2. PERSISTENCE (SAVE / LOAD KONFIGURASI & WORLD LISTS)
-- ============================================================================
local function isSystemWindows()
    if package and package.config and package.config:sub(1, 1) == "\\" then return true end
    if os and type(os.getenv) == "function" then
        local ok, env = pcall(os.getenv, "OS")
        if ok and env and tostring(env):lower():find("windows", 1, true) then return true end
    end
    return false
end

local function splitColons(str)
    local parts = {}
    for seg in (tostring(str or "") .. ":"):gmatch("([^:]*):") do
        table.insert(parts, trimStr(seg))
    end
    if #parts > 0 and parts[#parts] == "" then
        table.remove(parts)
    end
    return parts
end

local function getStorageCandidates(customFn)
    local fn = customFn or "boren_hub_harvest_data.txt"
    if isSystemWindows() then
        return { fn, "script/" .. fn, "script/dialog/harvest/" .. fn }
    end
    return {
        "/storage/emulated/0/Download/" .. fn,
        "/sdcard/Download/" .. fn,
        "/storage/emulated/0/Android/media/launcher.powerkuy.growlauncher/ScriptLua/" .. fn,
        "/storage/emulated/0/Android/data/launcher.powerkuy.growlauncher/files/ScriptLua/" .. fn,
        fn,
        "script/" .. fn,
        "script/dialog/harvest/" .. fn,
    }
end

local function readStorageContent(customFn)
    local fn = customFn or "boren_hub_harvest_data.txt"
    -- 0. Coba baca dari saved:get jika tersedia
    if saved and saved.get and fn == "boren_hub_harvest_data.txt" then
        local ok, sVal = pcall(function() return saved:get("boren_harvest_hub_data", "") end)
        if ok and type(sVal) == "string" and (sVal:find("ROW=", 1, true) or #sVal > 15) then
            return sVal
        end
    end

    local candidates = getStorageCandidates(fn)
    -- 1. Baca via readFile native GrowLauncher jika tersedia
    if readFile and type(readFile) == "function" then
        for _, path in ipairs(candidates) do
            local ok, txt = pcall(readFile, path)
            if ok and type(txt) == "string" and (txt:find("ROW=", 1, true) or #txt > 10) then
                return txt
            end
        end
    end
    -- 2. Baca via io.open
    if io and io.open then
        for _, path in ipairs(candidates) do
            local ok, f = pcall(io.open, path, "r")
            if ok and f then
                local txt = nil
                pcall(function() txt = f:read("*a"); f:close() end)
                if txt and type(txt) == "string" and (txt:find("ROW=", 1, true) or #txt > 10) then
                    return txt
                end
            end
        end
    end
    -- 3. Fallback: baca file apa pun yang berhasil terbuka dan tidak kosong
    if io and io.open then
        for _, path in ipairs(candidates) do
            local ok, f = pcall(io.open, path, "r")
            if ok and f then
                local txt = nil
                pcall(function() txt = f:read("*a"); f:close() end)
                if txt and type(txt) == "string" and txt ~= "" then
                    return txt
                end
            end
        end
    end
    return nil
end

local function writeStorageContent(content, customFn)
    local fn = customFn or "boren_hub_harvest_data.txt"
    local candidates = getStorageCandidates(fn)
    local wroteAny = false

    -- 1. Tulis via native writeFile jika tersedia di engine
    if writeFile and type(writeFile) == "function" then
        for _, path in ipairs(candidates) do
            local ok = pcall(writeFile, path, content)
            if ok then wroteAny = true end
        end
    end
    if writeToLocal and type(writeToLocal) == "function" then
        pcall(writeToLocal, fn, content)
        wroteAny = true
    end

    -- 2. Tulis via io.open ke seluruh direktori yang dapat diakses (Download HP, media, local)
    if io and io.open then
        for _, path in ipairs(candidates) do
            local ok, f = pcall(io.open, path, "w")
            if ok and f then
                pcall(function()
                    f:write(content .. "\n")
                    f:close()
                end)
                wroteAny = true
            end
        end
    end

    -- 3. Simpan juga ke saved:set jika tersedia di Growlauncher
    if saved and saved.set and fn == "boren_hub_harvest_data.txt" then
        pcall(function()
            saved:set("boren_harvest_hub_data", content)
            if saved.save then saved:save() end
        end)
    end

    return wroteAny
end

local function getDataPath()
    local candidates = getStorageCandidates()
    for _, path in ipairs(candidates) do
        local ok, f = pcall(io.open, path, "r")
        if ok and f then f:close(); return path end
    end
    for _, path in ipairs(candidates) do
        local ok, f = pcall(io.open, path, "a")
        if ok and f then f:close(); return path end
    end
    return "boren_hub_harvest_data.txt"
end

local function parseWorldDoor(raw)
    local s = trimStr(raw):gsub("|", ":")
    if s == "" or s:sub(1, 1) == "#" then return nil end
    local parts = splitColons(s)
    local w = cleanWorldName(parts[1] or "")
    if w == "" then return nil end
    local door = cleanWorldName(parts[2] or "")
    return { name = w, door = door }
end

local function parseWorldList(raw)
    local list = {}
    for tok in tostring(raw or ""):gmatch("[^,\r\n;]+") do
        local p = parseWorldDoor(tok)
        if p then table.insert(list, p) end
    end
    return list
end

local function parseFarmRow(raw)
    local s = trimStr(raw):gsub("|", ":")
    if s == "" or s:sub(1, 1) == "#" then return nil end
    local parts = splitColons(s)
    local w = cleanWorldName(parts[1] or "")
    if w == "" then return nil end
    local door = cleanWorldName(parts[2] or "")
    local iid = math.floor(tonumber(parts[3]) or tonumber(HV.CFG.default_item_id) or 4584)
    if iid <= 0 then iid = 4584 end
    return { name = w, door = door, item_id = iid, status = "Ready" }
end

local function parseSaveRow(raw)
    local s = trimStr(raw):gsub("|", ":")
    if s == "" or s:sub(1, 1) == "#" then return nil end
    local parts = splitColons(s)
    local w = cleanWorldName(parts[1] or "")
    if w == "" then return nil end
    local door = cleanWorldName(parts[2] or "")
    local stype = (parts[3] or "ALL"):upper()
    if stype ~= "BLOCK" and stype ~= "SEED" and stype ~= "ALL" then
        local n = tonumber(stype)
        if n then
            local lim = math.floor(n)
            return { name = w, door = door, save_type = "ALL", limit = lim, count = 0, status = "Ready" }
        end
        stype = "ALL"
    end
    local lim = tonumber(parts[4]) or tonumber(HV.CFG.default_save_limit) or 20000
    local cur = tonumber(parts[5]) or 0
    return { name = w, door = door, save_type = stype, limit = math.max(0, math.floor(lim)), count = cur, status = "Ready" }
end

local function parseEventRow(raw)
    local s = trimStr(raw):gsub("|", ":")
    if s == "" or s:sub(1, 1) == "#" then return nil end
    local parts = splitColons(s)
    local w = cleanWorldName(parts[1] or "")
    if w == "" then return nil end
    local door = cleanWorldName(parts[2] or "")
    local lim = tonumber(parts[3]) or tonumber(HV.CFG.default_ev_limit) or 10000
    local cur = tonumber(parts[4]) or 0
    return { name = w, door = door, limit = math.max(0, math.floor(lim)), count = cur, status = "Ready" }
end

local function parseEventIDs()
    local map, list = {}, {}
    for tok in tostring(HV.CFG.event_ids_raw or ""):gmatch("[^,%s;|]+") do
        local id = math.floor(tonumber(tok) or 0)
        if id > 0 and not map[id] then map[id] = true; table.insert(list, id) end
    end
    return list, map
end

local function parseEquipIDs(raw)
    local list = {}
    for tok in tostring(raw or ""):gmatch("[^,%s;|]+") do
        local id = math.floor(tonumber(tok) or 0)
        if id > 0 then table.insert(list, id) end
    end
    return list
end

function HV.saveData()
    local c = HV.CFG
    local lines = {
        "DEFID="    .. tostring(c.default_item_id),
        "DROPTH="   .. tostring(c.drop_threshold or 200),
        "SAVELIM="  .. tostring(c.default_save_limit or 20000),
        "EVLIM="    .. tostring(c.default_ev_limit or 10000),
        "IGEMS="    .. (c.ignore_gems and "1" or "0"),
        "MODE="     .. tostring(c.harvest_mode),
        "HDELAY="   .. tostring(c.harvest_delay),
        "SDELAY="   .. tostring(c.step_delay),
        "MODFLY="   .. (c.use_modfly and "1" or "0"),
        "LOOP="     .. (c.loop_enabled and "1" or "0"),
        "ACOL="     .. (c.auto_collect and "1" or "0"),
        "EVIDS="    .. tostring(c.event_ids_raw or ""),
        "EVTH="     .. tostring(c.event_threshold),
        "GEARW="    .. tostring(c.gear_world or ""),
        "AMAGFUEL=" .. (c.auto_magni_fuel and "1" or "0"),
        "USEDCS="   .. (c.use_dcs_harvester and "1" or "0"),
        "GEAREQUIP=".. tostring(c.gear_equip_ids or ""),
        "FUELAMT="  .. tostring(c.fuel_target_amt),
        "STPFUEL="  .. (c.stop_if_no_fuel and "1" or "0"),
        "FLOAT="    .. (c.take_floating and "1" or "0"),
        "TAKEBLOCK=".. (c.take_block ~= false and "1" or "0"),
        "TAKESEED=" .. (c.take_seed ~= false and "1" or "0"),
        "IGNTAKEDROP=" .. (c.ignore_take_drop ~= false and "1" or "0"),
    }

    local farmBackupLines = {}
    for _, r in ipairs(HV.STATE.rows) do
        table.insert(lines, string.format("ROW=%s:%s:%d|%s", r.name, r.door or "", r.item_id or c.default_item_id, r.status or "Ready"))
        table.insert(farmBackupLines, string.format("%s:%s:%d", r.name, r.door or "", r.item_id or c.default_item_id))
    end

    local saveBackupLines = {}
    for _, r in ipairs(HV.STATE.save_rows) do
        table.insert(lines, string.format("SAVEROW=%s:%s:%s:%d:%d|%s", r.name, r.door or "", r.save_type or "ALL", r.limit or 20000, r.count or 0, r.status or "Ready"))
        table.insert(saveBackupLines, string.format("%s:%s:%s:%d", r.name, r.door or "", r.save_type or "ALL", r.limit or 20000))
    end

    for _, r in ipairs(HV.STATE.event_rows) do
        table.insert(lines, string.format("EVROW=%s:%s:%d:%d|%s", r.name, r.door or "", r.limit or 10000, r.count or 0, r.status or "Ready"))
    end

    local textContent = table.concat(lines, "\n")
    writeStorageContent(textContent, "boren_hub_harvest_data.txt")

    -- Backup cadangan agar world list tidak pernah hilang
    if #farmBackupLines > 0 then
        writeStorageContent(table.concat(farmBackupLines, "\n"), "boren_harvest_farms.txt")
    end
    if #saveBackupLines > 0 then
        writeStorageContent(table.concat(saveBackupLines, "\n"), "boren_harvest_storages.txt")
    end
end

function HV.loadData()
    local txt = readStorageContent()
    if not txt or txt == "" then return end
    local c = HV.CFG

    local loadedRows, loadedSaveRows, loadedEventRows = {}, {}, {}
    local legacySaveStr, legacyEventStr = "", ""

    for line in txt:gmatch("[^\r\n]+") do
        local k, v = line:match("^([A-Z]+)=(.*)$")
        if k == "DEFID" then c.default_item_id = tonumber(v) or 4584
        elseif k == "DROPTH" then c.drop_threshold = tonumber(v) or 200
        elseif k == "SAVELIM" then c.default_save_limit = tonumber(v) or 20000
        elseif k == "EVLIM" then c.default_ev_limit = tonumber(v) or 10000
        elseif k == "IGEMS" then c.ignore_gems = (v ~= "0")
        elseif k == "MODE" and (v == "teleport" or v == "3zigzag" or v == "1by1") then c.harvest_mode = v
        elseif k == "HDELAY" then c.harvest_delay = tonumber(v) or 180
        elseif k == "SDELAY" then c.step_delay = tonumber(v) or 110
        elseif k == "MODFLY" then c.use_modfly = (v ~= "0")
        elseif k == "LOOP" then c.loop_enabled = (v == "1")
        elseif k == "ACOL" then c.auto_collect = (v ~= "0")
        elseif k == "EVIDS" then c.event_ids_raw = trimStr(v)
        elseif k == "EVTH" then c.event_threshold = tonumber(v) or 150
        elseif k == "GEARW" then c.gear_world = trimStr(v)
        elseif k == "AMAGFUEL" then c.auto_magni_fuel = (v == "1")
        elseif k == "USEDCS" then c.use_dcs_harvester = (v == "1")
        elseif k == "GEAREQUIP" then c.gear_equip_ids = trimStr(v)
        elseif k == "FUELAMT" then c.fuel_target_amt = tonumber(v) or 100
        elseif k == "STPFUEL" then c.stop_if_no_fuel = (v ~= "0")
        elseif k == "FLOAT" then c.take_floating = (v ~= "0")
        elseif k == "TAKEBLOCK" then c.take_block = (v ~= "0")
        elseif k == "TAKESEED"  then c.take_seed  = (v ~= "0")
        elseif k == "IGNTAKEDROP" then c.ignore_take_drop = (v ~= "0")
        elseif k == "MAGNI" or k == "FUEL" then if v == "1" then c.auto_magni_fuel = true end
        elseif k == "SAVEW" then legacySaveStr = trimStr(v)
        elseif k == "EVW" then legacyEventStr = trimStr(v)
        elseif k == "ROW" then
            local wd, st = v:match("^(.-)|(.*)$")
            local p = parseFarmRow(wd or v)
            if p then p.status = (st and st ~= "") and st or "Ready"; table.insert(loadedRows, p) end
        elseif k == "SAVEROW" then
            local wd, st = v:match("^(.-)|(.*)$")
            local p = parseSaveRow(wd or v)
            if p then p.status = (st and st ~= "") and st or "Ready"; table.insert(loadedSaveRows, p) end
        elseif k == "EVROW" then
            local wd, st = v:match("^(.-)|(.*)$")
            local p = parseEventRow(wd or v)
            if p then p.status = (st and st ~= "") and st or "Ready"; table.insert(loadedEventRows, p) end
        end
    end

    -- Migrasi format legacy ke list tables bila sebelumnya berupa string
    if #loadedSaveRows == 0 and legacySaveStr ~= "" then
        for _, sw in ipairs(parseWorldList(legacySaveStr)) do
            table.insert(loadedSaveRows, { name = sw.name, door = sw.door or "", save_type = "ALL", limit = c.default_save_limit, count = 0, status = "Ready" })
        end
    end
    if #loadedEventRows == 0 and legacyEventStr ~= "" then
        for _, ew in ipairs(parseWorldList(legacyEventStr)) do
            table.insert(loadedEventRows, { name = ew.name, door = ew.door or "", limit = c.default_ev_limit, count = 0, status = "Ready" })
        end
    end

    -- Fallback cadangan: Jika loadedRows kosong, coba baca dari boren_harvest_farms.txt
    if #loadedRows == 0 then
        local rawFarms = readStorageContent("boren_harvest_farms.txt")
        if rawFarms and rawFarms ~= "" then
            for line in rawFarms:gmatch("[^\r\n]+") do
                local p = parseFarmRow(line)
                if p then table.insert(loadedRows, p) end
            end
        end
    end

    -- Fallback cadangan: Jika loadedSaveRows kosong, coba baca dari boren_harvest_storages.txt
    if #loadedSaveRows == 0 then
        local rawSaves = readStorageContent("boren_harvest_storages.txt")
        if rawSaves and rawSaves ~= "" then
            for line in rawSaves:gmatch("[^\r\n]+") do
                local p = parseSaveRow(line)
                if p then table.insert(loadedSaveRows, p) end
            end
        end
    end

    -- Update state HANYA jika hasil load berisi data valid (JANGAN hapus antrean di memori jika file kosong!)
    if #loadedRows > 0 then
        HV.STATE.rows = loadedRows
    end
    if #loadedSaveRows > 0 then
        HV.STATE.save_rows = loadedSaveRows
    end
    if #loadedEventRows > 0 then
        HV.STATE.event_rows = loadedEventRows
    end

    addFarmItemBuf   = tostring(c.default_item_id)
    addSaveLimitBuf  = tostring(c.default_save_limit)
    addEventLimitBuf = tostring(c.default_ev_limit)
end

-- ============================================================================
-- 3. GAME API, CONN GUARD, MOVEMENT & OBJECT HELPERS
-- ============================================================================
local function getLocalSafe()
    if not getLocal then return nil end
    local ok, p = pcall(getLocal)
    return (ok and p) and p or nil
end

local function getPlayerPos()
    local p = getLocalSafe()
    if not p then return 0, 0 end
    local px = p.posX or (p.pos and p.pos.x) or 0
    local py = p.posY or (p.pos and p.pos.y) or 0
    return math.floor((px + 10) / 32), math.floor((py + 10) / 32)
end

local function getCurrentWorldSafe()
    if getCurrentWorldName and type(getCurrentWorldName) == "function" then
        local ok, n = pcall(getCurrentWorldName)
        if ok and n and type(n) == "string" and n ~= "" then
            local c = cleanWorldName(n)
            if c ~= "" and c ~= "EXIT" then return c end
        end
    end
    if getWorld and type(getWorld) == "function" then
        local ok, w = pcall(function()
            local obj = getWorld()
            if obj then
                if type(obj) == "string" then return obj end
                return obj.name
            end
        end)
        if ok and w and type(w) == "string" and w ~= "" then
            local c = cleanWorldName(w)
            if c ~= "" and c ~= "EXIT" then return c end
        end
    end
    if GetWorldName and type(GetWorldName) == "function" then
        local ok, n = pcall(GetWorldName)
        if ok and n and type(n) == "string" and n ~= "" then
            local c = cleanWorldName(n)
            if c ~= "" and c ~= "EXIT" then return c end
        end
    end
    if getLocal and type(getLocal) == "function" then
        local ok, w = pcall(function()
            local p = getLocal()
            if p then return p.world end
        end)
        if ok and w and type(w) == "string" and w ~= "" then
            local c = cleanWorldName(w)
            if c ~= "" and c ~= "EXIT" then return c end
        end
    end
    return "EXIT"
end
_G.getCurrentWorld = getCurrentWorldSafe
getCurrentWorld = getCurrentWorldSafe

local function getInvCount(itemID)
    if not itemID or itemID <= 0 then return 0 end
    local total = 0
    if getInventory then
        local ok, inv = pcall(getInventory)
        if ok and type(inv) == "table" then
            for _, it in ipairs(inv) do
                local id = it.id or it.itemid or it.itemID
                local c  = it.count or it.amount or it.itemCount or 0
                if id and tonumber(id) == itemID then total = total + (tonumber(c) or 0) end
            end
            return total
        end
    end
    if findItem then
        local ok, c = pcall(findItem, itemID)
        if ok and tonumber(c) then return math.floor(tonumber(c)) end
    end
    return 0
end

local function setCollectCheats(enable)
    local v = enable == true
    if cheat and cheat.collect then pcall(cheat.collect, v) end
    if setCheat then
        pcall(setCheat, "collect", v)
        pcall(setCheat, "autocollect", v)
        pcall(setCheat, "Auto Collect", v)
        pcall(setCheat, "AutoCollect", v)
    end
    if autoCollect then pcall(autoCollect, v) end
    if bot then
        pcall(function()
            if bot.auto_collect ~= nil then bot.auto_collect = v end
            if bot.collect ~= nil then bot.collect = v end
            if bot.anti_collect ~= nil then bot.anti_collect = not v end
        end)
    end
    if editToggle then
        pcall(editToggle, "Auto Collect", v)
        pcall(editToggle, "AutoCollect", v)
        pcall(editToggle, "Anti Collect", not v)
        pcall(editToggle, "Anti-Collect", not v)
        pcall(editToggle, "AntiCollect", not v)
        if HV.CFG.use_modfly ~= false and v then
            pcall(editToggle, "ModFly", true)
            pcall(editToggle, "Anti Lava", true)
            pcall(editToggle, "No Lava", true)
        end
    end
end

local function setConnWarping(isWarping)
    if HUB_REF and HUB_REF.conn and HUB_REF.conn.STATE then
        HUB_REF.conn.STATE.warping = (isWarping == true)
        if isWarping and HUB_REF.conn.touchActivity then pcall(HUB_REF.conn.touchActivity) end
    end
end

local function getTileSafe(x, y)
    if not getTile and not getTiles then return nil end
    if getTile then
        local ok, t = pcall(getTile, x, y)
        if ok and t then return t end
    end
    if getTiles then
        local ok, tiles = pcall(getTiles)
        if ok and type(tiles) == "table" then
            local idx = (y * 100) + x + 1
            if tiles[idx] then return tiles[idx] end
        end
    end
    return nil
end

local function forEachWorldObject(callback)
    local getFn = getObjectList or getObjects or getWorldObjects
    if not getFn then return end
    local ok, objs = pcall(getFn)
    if not ok or type(objs) ~= "table" then return end
    local container = objs
    pcall(function()
        if type(objs) == "table" and objs.objects then container = objs.objects end
    end)

    for _, o in pairs(container) do
        if type(o) == "table" or type(o) == "userdata" then
            local itemID = tonumber(o.itemid or o.itemId or o.itemID or o.item_id)
            local objUID = tonumber(o.id or o.oid or o.uid or o.objID)
            local amt    = tonumber(o.count or o.amount or 1) or 1
            local ox     = (o.pos and tonumber(o.pos.x)) or tonumber(o.posX or o.x) or 0
            local oy     = (o.pos and tonumber(o.pos.y)) or tonumber(o.posY or o.y) or 0
            if itemID and objUID then
                callback(itemID, objUID, amt, ox, oy)
            end
        end
    end
end

local function countDroppedObjectsInWorld(allowedSet)
    local total = 0
    forEachWorldObject(function(oid, _, amt)
        if (not allowedSet) or allowedSet[oid] then total = total + amt end
    end)
    return total
end

local function isTileBlocked(x, y)
    local t = getTileSafe(x, y)
    if not t then return true end
    local fg = tonumber(t.fg) or 0
    if fg > 0 and LOCK_OR_DOOR_IDS[fg] then return true end
    return false
end

local function moveSafeTo(tx, ty, exact)
    if not HV.STATE.running then return false end
    tx = math.max(0, math.min(99, math.floor(tx or 0)))
    ty = math.max(0, math.min(53, math.floor(ty or 0)))

    local curPx, curPy = getPlayerPos()
    if exact then
        if curPx == tx and curPy == ty then return true end
    else
        if curPx and curPy and math.abs(curPx - tx) <= 1 and math.abs(curPy - ty) <= 1 then
            return true
        end
    end

    local sx, sy = tx, ty
    if not exact then
        local t = getTileSafe(tx, ty)
        if t and t.collidable then
            local tUp = getTileSafe(tx, ty - 1)
            if tUp and not tUp.collidable then sx, sy = tx, ty - 1 end
        end
    end

    local pFn = FindPath or findPath
    if not pFn then return false end
    if HV.CFG.use_modfly and editToggle then
        pcall(editToggle, "ModFly", true)
        pcall(editToggle, "Anti Lava", true)
        pcall(editToggle, "No Lava", true)
    end

    local startPx, startPy = getPlayerPos()
    local totalDist = math.max(math.abs((startPx or 0) - sx), math.abs((startPy or 0) - sy))

    if totalDist <= 3 then
        pcall(pFn, sx, sy)
        local maxWait = math.max(160, (tonumber(HV.CFG.step_delay) or 110) * 3)
        local waited = 0
        while waited < maxWait and HV.STATE.running do
            local px, py = getPlayerPos()
            if exact then
                if px == sx and py == sy then
                    safeSleep(HV.CFG.step_delay or 40)
                    return true
                end
            else
                if px and py and math.abs(px - sx) <= 1 and math.abs(py - sy) <= 1 then
                    safeSleep(HV.CFG.step_delay or 40)
                    return true
                end
            end
            safeSleep(25)
            waited = waited + 25
        end
        local fx, fy = getPlayerPos()
        if exact then
            return (fx == sx and fy == sy)
        else
            return (fx and fy and math.abs(fx - sx) <= 1 and math.abs(fy - sy) <= 1)
        end
    end

    pcall(pFn, sx, sy)
    local maxWaitFar = math.max(2500, math.min(15000, totalDist * 180))
    local waitedFar = 0
    local lastPx, lastPy = startPx, startPy
    local stuckTicks = 0

    while waitedFar < maxWaitFar and HV.STATE.running do
        safeSleep(60)
        waitedFar = waitedFar + 60
        local nx, ny = getPlayerPos()
        if nx and ny then
            if exact then
                if nx == sx and ny == sy then
                    safeSleep(HV.CFG.step_delay or 50)
                    return true
                end
            else
                if math.abs(nx - sx) <= 1 and math.abs(ny - sy) <= 1 then
                    safeSleep(HV.CFG.step_delay or 50)
                    return true
                end
            end
            if nx == lastPx and ny == lastPy then
                stuckTicks = stuckTicks + 1
                if stuckTicks >= 10 then
                    pcall(pFn, sx, sy)
                    stuckTicks = 0
                end
            else
                stuckTicks = 0
                lastPx, lastPy = nx, ny
            end
        end
    end
    local fx, fy = getPlayerPos()
    if exact then
        return (fx == sx and fy == sy)
    else
        return (fx and fy and math.abs(fx - sx) <= 1 and math.abs(fy - sy) <= 1)
    end
end

local function isPlayerOnlineInWorld()
    local p = getLocalSafe()
    if not p then return false, "OFFLINE" end
    local w = getCurrentWorldSafe()
    if w == "" or w == "EXIT" then return false, "DISCONNECTED" end
    return true, w
end

local function waitForWorldTiles(maxWaitMs)
    local maxWait = maxWaitMs or 4000
    local elapsed = 0
    while elapsed < maxWait and HV.STATE.running do
        local onlineNow = isPlayerOnlineInWorld()
        if not onlineNow then return false end
        local t0 = getTileSafe(0, 0)
        local tSpawn = getTileSafe(2, 2)
        if t0 or tSpawn then return true end
        safeSleep(200)
        elapsed = elapsed + 200
    end
    return true
end

local function ensureHVOnlineInWorld(targetWorld, doorID)
    local maxWait = 25000
    local waited = 0
    while waited < maxWait and HV.STATE.running do
        local online, curW = isPlayerOnlineInWorld()
        if online and curW == targetWorld then
            return true
        end
        if not online then
            HV.STATE.status_text = "Menunggu Reconnect..."
            addLog(string.format("[Koneksi Terputus] Menunggu koneksi pulih sebelum masuk ke %s (%ds)...", targetWorld, math.floor(waited / 1000)))
            safeSleep(2000)
            waited = waited + 2000
        else
            return true
        end
    end
    local finalOnline = isPlayerOnlineInWorld()
    return finalOnline == true
end

local function warpToWorldInner(wName, doorID)
    doorID = doorID or ""
    if wName == "" then return false end
    wName = wName:upper():gsub("%s+", "")
    doorID = doorID:gsub("%s+", "")

    -- Cek status koneksi: jika sedang disconnect, tunggu reconnect dahulu
    local onlineInit, curInit = isPlayerOnlineInWorld()
    if not onlineInit then
        addLog(string.format("[Warp Ditahan] Player sedang offline/disconnect (World: '%s'). Menunggu reconnect sebelum warp ke %s...", curInit, wName))
        if not ensureHVOnlineInWorld(wName, doorID) then
            return false
        end
        if getCurrentWorldSafe() == wName then
            waitForWorldTiles(3000)
            return true
        end
    end

    if getCurrentWorldSafe() == wName and doorID == "" then return true end

    local joinStr = (doorID ~= "") and (wName .. "|" .. doorID) or wName
    local warpDelay = math.max(4000, tonumber(HV.CFG.warp_delay) or 4500)

    for attempt = 1, 4 do
        if not HV.STATE.running then return false end
        local onlineNow, cur = isPlayerOnlineInWorld()
        if not onlineNow then
            addLog(string.format("[Warp DC] Terputus saat proses warp ke %s! Menunggu koneksi pulih...", wName))
            ensureHVOnlineInWorld(wName, doorID)
            cur = getCurrentWorldSafe()
            if cur == wName then
                waitForWorldTiles(3500)
                return true
            end
        end

        if cur ~= wName then
            addLog(string.format("`9[Warp] Warp ke %s (Percobaan %d/4)...", joinStr, attempt))
            local sent = sendPacketSafe(3, "action|join_request\nname|" .. joinStr .. "\ninvitedWorld|0\n")
            if not sent and growtopia and growtopia.warpTo then
                pcall(growtopia.warpTo, joinStr)
            end

            local elapsed = 0
            while elapsed < warpDelay and HV.STATE.running do
                safeSleep(250)
                elapsed = elapsed + 250
                local checkOnline, checkW = isPlayerOnlineInWorld()
                if checkOnline and checkW == wName then
                    safeSleep(500)
                    waitForWorldTiles(3500)
                    return true
                end
            end
        else
            waitForWorldTiles(2000)
            return true
        end
    end

    local finalOnline, finalW = isPlayerOnlineInWorld()
    if not finalOnline then
        addLog(string.format("[Warp DC] Gagal masuk ke %s karena koneksi terputus (bukan world inaccessible).", wName))
        return false
    end
    return finalW == wName
end

local function warpToWorld(wName, doorID)
    setConnWarping(true)
    local ok = warpToWorldInner(wName, doorID)
    setConnWarping(false)
    return ok
end

local function ensureHVOnline(row, resumeCollect)
    local conn = HUB_REF and HUB_REF.conn
    if not conn or not conn.ensureOnline then return true end
    local tw = row and row.name or ""
    local td = row and row.door or ""
    if not conn.needsReconnect(tw) then return true end
    HV.STATE.status_text = "RECONNECTING..."
    if row then row.status = "Reconnecting..." end
    local okOn = conn.ensureOnline({
        world     = tw,
        door      = td,
        isRunning = function() return HV.STATE.running end,
        onResume  = function() setCollectCheats(resumeCollect == true) end,
        warpFn    = function(w, d) return warpToWorld(w, d) end,
    })
    return okOn == true
end

local function punchTile(tx, ty)
    if not sendPacketRaw and not punch then return false end
    if HUB_REF and HUB_REF.conn and HUB_REF.conn.STATE and HUB_REF.conn.STATE.reconnecting then return false end
    local p = getLocalSafe()
    local px = (p and (p.posX or (p.pos and p.pos.x))) or (tx * 32)
    local py = (p and (p.posY or (p.pos and p.pos.y))) or (ty * 32)
    local state = (px > (tx * 32)) and 48 or 32
    if sendPacketRaw then
        pcall(sendPacketRaw, false, {
            type  = 3,
            value = 18,
            px    = tx,
            py    = ty,
            x     = px,
            y     = py,
            state = state,
        })
    end
    if punch then pcall(punch, tx, ty) end
    return true
end

local function collectNearbyAllowed(allowedSet, radiusTiles)
    if not HV.CFG.auto_collect then return end
    if HV.STATE.in_save_world or HV.STATE.in_event_world or HV.STATE.anti_take or HV.STATE.is_dropping then
        return
    end
    local px, py = getPlayerPos()
    local rad = radiusTiles or (tonumber(HV.CFG.collect_range) or 4)
    forEachWorldObject(function(oid, uid, _, ox, oy)
        if HV.CFG.ignore_gems and oid == ITEM.GEMS then return end
        local otx = math.floor((ox + 10) / 32)
        local oty = math.floor((oy + 10) / 32)
        if math.abs(otx - px) <= rad and math.abs(oty - py) <= rad then
            if sendPacketRaw then
                pcall(sendPacketRaw, false, { type = 11, value = uid, x = ox, y = oy })
            end
            if collectObject then pcall(collectObject, uid)
            elseif CollectObject then pcall(CollectObject, uid) end
        end
    end)
end

-- ============================================================================
-- 3. DIALOG & VARIANT HOOKS (AUTO CONFIRM DROP & DIALOG HANDLERS)
-- ============================================================================
local function parseDropDialogPacket(dlgText, fallbackID, dropAmt)
    local embedLines = {}
    local dName = dlgText:match("end_dialog|([^|\r\n]+)") or "drop_item"
    for k, v in dlgText:gmatch("embed_data|([^|\r\n]+)|([^\r\n|]*)") do
        table.insert(embedLines, k .. "|" .. v)
    end
    local countField = dlgText:match("add_text_input|([^|\r\n]+)|") or "count"
    local out = { "action|dialog_return", "dialog_name|" .. dName }
    for _, l in ipairs(embedLines) do table.insert(out, l) end
    if not dlgText:find("itemID|", 1, true) then
        table.insert(out, "itemID|" .. tostring(fallbackID) .. "|")
    end
    table.insert(out, countField .. "|" .. tostring(dropAmt))
    return table.concat(out, "\n") .. "\n"
end

local function extractDialogPayload(var)
    if not var then return nil end
    local v0 = tostring(var.v0 or var.v1 or var[0] or var[1] or "")
    local v1 = tostring(var.v1 or var.v2 or var[1] or var[2] or "")
    if v0 == "OnDialogRequest" then
        return (v1 ~= "" and v1) or tostring(var.v2 or var[2] or "")
    elseif v1 == "OnDialogRequest" then
        return tostring(var.v2 or var[2] or var[0] or "")
    else
        for _, k in ipairs({ 0, 1, 2, 3, "v0", "v1", "v2", "v3" }) do
            local val = tostring(var[k] or "")
            if val:find("end_dialog", 1, true) or val:find("add_text_input", 1, true) then
                return val
            end
        end
    end
    return nil
end

local function onVariantHook(var, pkt)
    if not var then return false end
    local ok, shouldBlock = pcall(function()
        local raw = extractDialogPayload(var)
        if raw and raw ~= "" and (raw:find("drop", 1, true) or raw:find("Drop", 1, true)) then
            local itmId = tonumber(raw:match("itemID|(%d+)")) or HV.STATE.pending_drop_id or 0
            local itmAmt = HV.STATE.pending_drop_amt or 200
            if itmAmt <= 0 then itmAmt = 200 end
            local dropPkt = parseDropDialogPacket(raw, itmId, itmAmt)
            if sendPacket then
                pcall(sendPacket, 2, dropPkt)
                HV.STATE.drop_confirmed = true
            end
            return true -- Consume and block native dialog from remaining open on screen
        end
        return false
    end)
    if ok and shouldBlock then return true end
    return false
end

local function onSendPacketRawHook(raw)
    if not HV.STATE.running then return end
    -- Blokir packet pickup (11) selama bot sedang drop atau berada di save/event world
    if raw and raw.type == 11 then
        if HV.STATE.in_save_world or HV.STATE.in_event_world or HV.STATE.is_dropping or HV.STATE.anti_take then
            return true
        end
        if HV.CFG.ignore_take_drop and (HV.STATE.in_save_world or HV.STATE.in_event_world) then
            return true
        end
    end
    if raw and raw.type == 10 and raw.value then
        if raw.value == ITEM.SORROWS or raw.value == ITEM.HARVESTER then
            if not HV.STATE.need_fuel then addLog("`2[Harvester] Berhasil equip Harvester!") end
        end
    end
    if HV.CFG.ignore_gems and raw and raw.type == 11 and raw.value then
        local targetUID = raw.value
        local isGems = false
        forEachWorldObject(function(oid, uid)
            if uid == targetUID and oid == ITEM.GEMS then isGems = true end
        end)
        if isGems then return true end
    end
end

local activeNativeDialogs = {}
_G.__BOREN_ACTIVE_NATIVE_DIALOGS = _G.__BOREN_ACTIVE_NATIVE_DIALOGS or {}

local function sanitizeDialogVal(s)
    local res = tostring(s or ""):gsub("[\r\n|]+", " "):gsub("^%s+", ""):gsub("%s+$", "")
    return res
end

local function showClientDialog(dText)
    if not dText or dText == "" then return false end
    if growtopia and type(growtopia.sendDialog) == "function" then
        local ok = pcall(growtopia.sendDialog, dText)
        if ok then return true end
    end
    if sendVariant then
        local ok0 = pcall(sendVariant, { v0 = "OnDialogRequest", v1 = dText })
        if ok0 then return true end
        local ok1 = pcall(sendVariant, { v1 = "OnDialogRequest", v2 = dText })
        if ok1 then return true end
        local okNum = pcall(sendVariant, { [0] = "OnDialogRequest", [1] = dText })
        if okNum then return true end
    end
    if sendVariantList then
        local okList = pcall(sendVariantList, { [0] = "OnDialogRequest", [1] = dText })
        if okList then return true end
    end
    if sendDialog then
        pcall(sendDialog, dText)
        return true
    end
    return false
end

local function openNativeInputDialog(dialogId, title, fields, submitLabel, onSubmit)
    activeNativeDialogs[dialogId] = onSubmit
    _G.__BOREN_ACTIVE_NATIVE_DIALOGS = _G.__BOREN_ACTIVE_NATIVE_DIALOGS or {}
    _G.__BOREN_ACTIVE_NATIVE_DIALOGS[dialogId] = onSubmit
    local lines = {
        "set_default_color|`o",
        "add_label_with_icon|big|`cBOREN HARVEST - " .. sanitizeDialogVal(title) .. "|left|3802|",
        "add_spacer|small|",
    }
    for _, f in ipairs(fields or {}) do
        local fid = tostring(f.id or "f")
        local flb = sanitizeDialogVal(f.label or fid)
        local fdv = sanitizeDialogVal(f.default or "")
        local fln = tonumber(f.maxLen) or 48
        lines[#lines + 1] = string.format("add_text_input|%s|%s:|%s|%d|", fid, flb, fdv, fln)
    end
    lines[#lines + 1] = "add_spacer|small|"
    lines[#lines + 1] = "add_smalltext|`7Ketik dengan keyboard HP Anda lalu tekan tombol di bawah.|"
    lines[#lines + 1] = "end_dialog|" .. dialogId .. "|Batal|" .. sanitizeDialogVal(submitLabel or "Masukkan ke Form") .. "|"
    local dText = table.concat(lines, "\n")
    if HV and HV.STATE and HV.STATE.show_ui ~= nil then
        HV.STATE._saved_ui_state = HV.STATE.show_ui
        HV.STATE.show_ui = false
    end
    showClientDialog(dText)
end

local function onSendPacketHook(p1, p2)
    local packet = (type(p2) == "string") and p2 or ((type(p1) == "string") and p1 or nil)
    if not packet then return false end
    if packet:find("action|dialog_return", 1, true) then
        local dlgName = packet:match("dialog_name|([^\r\n|]+)")
        if dlgName then
            local cb = activeNativeDialogs[dlgName] or (_G.__BOREN_ACTIVE_NATIVE_DIALOGS and _G.__BOREN_ACTIVE_NATIVE_DIALOGS[dlgName])
            if cb then
                activeNativeDialogs[dlgName] = nil
                if _G.__BOREN_ACTIVE_NATIVE_DIALOGS then _G.__BOREN_ACTIVE_NATIVE_DIALOGS[dlgName] = nil end
                local fields = {}
                for line in packet:gmatch("[^\r\n]+") do
                    local k, v = line:match("^([^|]+)|(.*)$")
                    if k and k ~= "" then
                        k = k:gsub("^%s+", ""):gsub("%s+$", "")
                        v = tostring(v or ""):gsub("|$", ""):gsub("^%s+", ""):gsub("%s+$", "")
                        fields[k] = v
                    end
                end
                local btn = tostring(fields.buttonClicked or ""):lower()
                if btn ~= "batal" and btn ~= "cancel" and btn ~= "close" then
                    pcall(cb, fields)
                end
                if HV and HV.STATE and HV.STATE._saved_ui_state ~= nil then
                    HV.STATE.show_ui = HV.STATE._saved_ui_state
                    HV.STATE._saved_ui_state = nil
                elseif HV and HV.STATE and HV.STATE.show_ui ~= nil then
                    HV.STATE.show_ui = true
                end
                return true
            end
        end
    end
    return false
end

-- Registrasi Global & Engine Hooks
if AddHook then
    pcall(AddHook, "OnSendPacketRaw", "boren_hv_raw_hook", onSendPacketRawHook)
    pcall(AddHook, "OnVariantList", "boren_hv_var_hook", onVariantHook)
    pcall(AddHook, "OnVariant", "boren_hv_var_hook2", onVariantHook)
    pcall(AddHook, "OnSendPacket", "boren_hv_send_hook", onSendPacketHook)
elseif addHook then
    pcall(addHook, onSendPacketRawHook, "onsendpacketraw")
    pcall(addHook, "onSendPacketRaw", "boren_hv_raw_hook", onSendPacketRawHook)
    pcall(addHook, "OnSendPacketRaw", "boren_hv_raw_hook", onSendPacketRawHook)
    pcall(addHook, onVariantHook, "onvariant")
    pcall(addHook, onVariantHook, "onvariantlist")
    pcall(addHook, "onVariant", "boren_hv_var_hook", onVariantHook)
    pcall(addHook, "OnVariant", "boren_hv_var_hook", onVariantHook)
    pcall(addHook, "onVariantList", "boren_hv_var_hook", onVariantHook)
    pcall(addHook, "OnVariantList", "boren_hv_var_hook", onVariantHook)
    pcall(addHook, onSendPacketHook, "onsendpacket")
    pcall(addHook, "onSendPacket", "boren_hv_send_hook", onSendPacketHook)
    pcall(addHook, "OnSendPacket", "boren_hv_send_hook", onSendPacketHook)
end
onVariant = onVariantHook
OnVariant = onVariantHook
onVariantList = onVariantHook
OnVariantList = onVariantHook
onSendPacketRaw = onSendPacketRawHook
OnSendPacketRaw = onSendPacketRawHook
onSendPacket = onSendPacketHook
OnSendPacket = onSendPacketHook
if applyHook then pcall(applyHook) end
if ApplyHook then pcall(ApplyHook) end


-- ============================================================================
-- 4. DROP ENGINE (DROP DI KANAN DOOR ID, URUT & RAPI, MAX 4K PER TILE / SPOT KOSONG)
-- ============================================================================
local function getSpawnDoorPos()
    local px, py = getPlayerPos()
    if not px or not py then
        return 2, 2
    end
    px = math.floor(px)
    py = math.floor(py)

    -- 1. Cek tepat di posisi spawn bot
    local t0 = getTileSafe(px, py)
    if t0 then
        local fg0 = tonumber(t0.fg) or 0
        if fg0 == 6 or fg0 == 8 or fg0 == 12 or fg0 == 242 or LOCK_OR_DOOR_IDS[fg0] then
            return px, py
        end
    end

    -- 2. Cek radius 1-2 tile di sekitar spawn bot (karena saat spawn, bot bisa berdiri di samping door)
    local offsets = {
        {0, 0}, {0, 1}, {0, -1}, {1, 0}, {-1, 0},
        {1, 1}, {-1, 1}, {1, -1}, {-1, -1},
        {0, 2}, {0, -2}, {2, 0}, {-2, 0}
    }
    for _, off in ipairs(offsets) do
        local tx, ty = px + off[1], py + off[2]
        local t = getTileSafe(tx, ty)
        if t then
            local fg = tonumber(t.fg) or 0
            if fg == 6 or fg == 8 or fg == 12 or fg == 242 or LOCK_OR_DOOR_IDS[fg] then
                return tx, ty
            end
        end
    end

    return px, py
end

local function inspectTileDropped(tx, ty)
    local total = 0
    local itemCounts = {}
    forEachWorldObject(function(oid, uid, amt, ox, oy)
        local otx = math.floor((ox or 0) / 32)
        local oty = math.floor((oy or 0) / 32)
        if otx == tx and oty == ty then
            local count = tonumber(amt) or 1
            total = total + count
            if oid then itemCounts[oid] = (itemCounts[oid] or 0) + count end
        end
    end)
    return total, itemCounts
end

local function countDroppedOnTile(tx, ty)
    local total, _ = inspectTileDropped(tx, ty)
    return total
end

local function isTileCleanForDrop(tx, ty, doorX, doorY)
    if tx < 1 or tx > 97 or ty < 1 or ty > 53 then return false end
    if tx == doorX and ty == doorY then return false end
    if isTileBlocked(tx, ty) then return false end
    local t = getTileSafe(tx, ty)
    if t then
        local fg = tonumber(t.fg) or 0
        if LOCK_OR_DOOR_IDS[fg] then return false end
        if fg > 0 and t.collidable then return false end
    end
    return true
end

local function isTileCleanForStand(tx, ty, doorX, doorY)
    if tx < 1 or tx > 98 or ty < 1 or ty > 53 then return false end
    if tx == doorX and ty == doorY then return false end
    if isTileBlocked(tx, ty) then return false end
    local t = getTileSafe(tx, ty)
    if t then
        local fg = tonumber(t.fg) or 0
        if LOCK_OR_DOOR_IDS[fg] then return false end
        if fg > 0 and t.collidable then return false end
    end
    return true
end

local function faceLeft(standX, standY)
    if sendPacketRaw then
        pcall(sendPacketRaw, false, {
            type  = 0,
            pos   = { x = standX * 32, y = standY * 32 },
            x     = standX * 32,
            y     = standY * 32,
            state = 48 -- 48 = Flipped / Menghadap ke kiri
        })
    end
end

local function faceRight(standX, standY)
    if sendPacketRaw then
        pcall(sendPacketRaw, false, {
            type  = 0,
            pos   = { x = standX * 32, y = standY * 32 },
            x     = standX * 32,
            y     = standY * 32,
            state = 0 -- 0 = Normal / Menghadap ke kanan
        })
    end
end

local function moveToStand(standX, standY, faceDir)
    if not HV.STATE.running then return false end
    standX = math.max(1, math.min(98, math.floor(standX or 0)))
    standY = math.max(1, math.min(53, math.floor(standY or 0)))

    if editToggle then
        pcall(editToggle, "ModFly", true)
        pcall(editToggle, "Anti Lava", true)
        pcall(editToggle, "No Lava", true)
    end

    local curPx, curPy = getPlayerPos()
    if curPx == standX and curPy == standY then
        if faceDir == "right" then faceRight(standX, standY) else faceLeft(standX, standY) end
        return true
    end

    local pFn = FindPath or findPath
    if pFn then
        pcall(pFn, standX, standY)
        local waited = 0
        while waited < 800 and HV.STATE.running do
            safeSleep(30)
            waited = waited + 30
            local px, py = getPlayerPos()
            if px == standX and py == standY then
                if faceDir == "right" then faceRight(standX, standY) else faceLeft(standX, standY) end
                safeSleep(20)
                return true
            end
        end
    end

    moveSafeTo(standX, standY, true)
    if faceDir == "right" then faceRight(standX, standY) else faceLeft(standX, standY) end
    safeSleep(30)
    local fx, fy = getPlayerPos()
    return (fx == standX and fy == standY) or (fx and fy and math.abs(fx - standX) <= 1 and math.abs(fy - standY) <= 1)
end

local function executeDropBatch(itemID, batch)
    if not HV.STATE.running then return false, 0 end
    local cur = getInvCount(itemID)
    if cur <= 0 then return true, 0 end
    batch = math.min(batch, math.min(200, cur))

    HV.STATE.is_dropping = true
    HV.STATE.anti_take = true
    HV.STATE.drop_confirmed = false
    HV.STATE.pending_drop_id = itemID
    HV.STATE.pending_drop_amt = batch

    setCollectCheats(false)
    safeSleep(20)

    -- Metode 1: Standard action|drop (memicu OnDialogRequest di server)
    if sendPacket then
        pcall(sendPacket, 2, "action|drop\n|itemID|" .. tostring(itemID))
    end

    -- Metode 2: C++ engine direct drop confirmation
    if growtopia and growtopia.confirmDropItem then
        pcall(growtopia.confirmDropItem, itemID, batch)
    end

    -- Metode 3: Standard packet drop_item / drop dialog return
    if sendPacket then
        pcall(sendPacket, 2, string.format("action|dialog_return\ndialog_name|drop_item\nitemID|%d\ncount|%d\n", itemID, batch))
        pcall(sendPacket, 2, string.format("action|dialog_return\ndialog_name|drop\nitemID|%d\ncount|%d\n", itemID, batch))
    end

    local waited = 0
    while waited < 650 and HV.STATE.running do
        safeSleep(30)
        waited = waited + 30
        if getInvCount(itemID) < cur or HV.STATE.drop_confirmed then
            break
        end
    end

    HV.STATE.pending_drop_id = 0
    HV.STATE.pending_drop_amt = 0
    HV.STATE.is_dropping = false
    if not (HV.STATE.in_save_world or HV.STATE.in_event_world) then
        HV.STATE.anti_take = false
    end

    local after = getInvCount(itemID)
    if after < cur then
        local delta = cur - after
        return true, delta
    end
    return false, 0
end

local function dropOntoTile(dropX, dropY, itemID, maxCanDrop, doorX, doorY)
    local existingOnTile, itemCounts = inspectTileDropped(dropX, dropY)
    if existingOnTile >= 4000 then
        return false, 0, true
    end

    -- Jika tile sudah ada item lain yang bukan itemID ini, geser ke spot berikutnya agar rapi
    for oid, _ in pairs(itemCounts) do
        if oid ~= itemID then
            return false, 0, true
        end
    end

    -- Tentukan posisi berdiri bot:
    -- 1. Berdiri di kanan dropX (dropX + 1) menghadap ke kiri (prioritas utama, rapi di kanan pintu)
    -- 2. Jika dropX + 1 terhalang tembok, berdiri di kiri (dropX - 1) menghadap kanan
    -- 3. Berdiri tepat di atas tile dropX
    local chosenStandX = nil
    local chosenFace = "left"

    if (dropX + 1) <= 98 and isTileCleanForStand(dropX + 1, dropY, doorX, doorY) then
        chosenStandX = dropX + 1
        chosenFace = "left"
    elseif (dropX - 1) >= 1 and (dropX - 1 ~= doorX or dropY ~= doorY) and isTileCleanForStand(dropX - 1, dropY, doorX, doorY) then
        chosenStandX = dropX - 1
        chosenFace = "right"
    elseif isTileCleanForStand(dropX, dropY, doorX, doorY) then
        chosenStandX = dropX
        chosenFace = "left"
    end

    if not chosenStandX then
        return false, 0, false
    end

    if not moveToStand(chosenStandX, dropY, chosenFace) then
        return false, 0, false
    end
    if chosenFace == "right" then faceRight(chosenStandX, dropY) else faceLeft(chosenStandX, dropY) end

    local droppedOnTile = 0
    local failCount = 0

    while HV.STATE.running and failCount < 2 do
        local curInv = getInvCount(itemID)
        if curInv <= 0 then
            return true, droppedOnTile, false
        end

        local tileSpace = 4000 - (existingOnTile + droppedOnTile)
        if tileSpace <= 0 then
            return true, droppedOnTile, true
        end

        local batch = math.min(200, math.min(curInv, tileSpace))
        if maxCanDrop and maxCanDrop > 0 then
            local remainQuota = maxCanDrop - droppedOnTile
            if remainQuota <= 0 then
                return true, droppedOnTile, false
            end
            batch = math.min(batch, remainQuota)
        end

        HV.STATE.status_text = string.format("Drop %d ke (%d,%d)...", batch, dropX, dropY)
        if chosenFace == "right" then faceRight(chosenStandX, dropY) else faceLeft(chosenStandX, dropY) end
        local ok, delta = executeDropBatch(itemID, batch)
        if ok and delta > 0 then
            droppedOnTile = droppedOnTile + delta
            HV.STATE.total_dropped = HV.STATE.total_dropped + delta
            failCount = 0
            safeSleep(100)
            if (existingOnTile + droppedOnTile) >= 4000 then
                return true, droppedOnTile, true
            end
        else
            failCount = failCount + 1
            safeSleep(120)
        end
    end

    local tileFull = (failCount >= 2) or ((existingOnTile + droppedOnTile) >= 4000)
    return (droppedOnTile > 0), droppedOnTile, tileFull
end

local dropOntoTileFromRight = dropOntoTile -- Alias backward compatibility

local function dropItemAllInCurrentWorld(itemID, label, maxQuota)
    local cur = getInvCount(itemID)
    if cur <= 0 then return true, 0 end

    if editToggle then
        pcall(editToggle, "ModFly", true)
        pcall(editToggle, "Anti Lava", true)
        pcall(editToggle, "No Lava", true)
    end
    setCollectCheats(false)

    -- Deteksi titik spawn Door ID (lokasi bot mendarat saat warp)
    local doorX, doorY = getSpawnDoorPos()
    local totalDropped = 0

    -- ========================================================================
    -- PRIORITAS UTAMA: SEJAJAR DOOR ID (rowY = doorY) DARI KANAN DOOR (doorX + 1 .. 97)
    -- Bot berdiri di kanan tile menghadap kiri, drop urut rapi max 4000 item per spot.
    -- ========================================================================
    local startX = math.max(1, doorX + 1)
    for dropX = startX, 97 do
        if getInvCount(itemID) <= 0 or not HV.STATE.running then break end
        if maxQuota and maxQuota > 0 and totalDropped >= maxQuota then break end

        if isTileCleanForDrop(dropX, doorY, doorX, doorY) then
            local quotaLeft = (maxQuota and maxQuota > 0) and (maxQuota - totalDropped) or nil
            local ok, droppedAmt, tileFull = dropOntoTile(dropX, doorY, itemID, quotaLeft, doorX, doorY)
            if droppedAmt > 0 then
                totalDropped = totalDropped + droppedAmt
            end
        end
    end

    -- ========================================================================
    -- CADANGAN OPSIONAL: HANYA JIKA SEMUA TILE DI BARISAN DOOR SUDAH 100% PENUH (4K)
    -- atau terblokir, DAN bot MASIH memiliki sisa item di tas (getInvCount > 0)!
    -- Mengisi baris atas (doorY - 1 .. 1), lalu baris bawah (doorY + 1 .. 53)
    -- ========================================================================
    if getInvCount(itemID) > 0 and HV.STATE.running and (not maxQuota or totalDropped < maxQuota) then
        addLog(string.format("`e[Drop] Barisan Door ID (Y=%d) telah penuh! Mengisi baris atas sebagai cadangan...", doorY))
        local fallbackRows = {}
        for y = doorY - 1, 1, -1 do table.insert(fallbackRows, y) end
        for y = doorY + 1, 53 do table.insert(fallbackRows, y) end

        for _, rowY in ipairs(fallbackRows) do
            if getInvCount(itemID) <= 0 or not HV.STATE.running then break end
            if maxQuota and maxQuota > 0 and totalDropped >= maxQuota then break end

            for dropX = startX, 97 do
                if getInvCount(itemID) <= 0 or not HV.STATE.running then break end
                if maxQuota and maxQuota > 0 and totalDropped >= maxQuota then break end

                if isTileCleanForDrop(dropX, rowY, doorX, doorY) then
                    local quotaLeft = (maxQuota and maxQuota > 0) and (maxQuota - totalDropped) or nil
                    local ok, droppedAmt, tileFull = dropOntoTile(dropX, rowY, itemID, quotaLeft, doorX, doorY)
                    if droppedAmt > 0 then
                        totalDropped = totalDropped + droppedAmt
                    end
                end
            end
        end
    end

    HV.STATE.is_dropping = false
    if not (HV.STATE.in_save_world or HV.STATE.in_event_world) then
        HV.STATE.anti_take = false
    end
    local remaining = getInvCount(itemID)
    return (remaining == 0), totalDropped
end

local function dropToSaveWorlds(blockID, seedID, returnFarm)
    local bCnt = getInvCount(blockID)
    local sCnt = getInvCount(seedID)
    if bCnt <= 0 and sCnt <= 0 then return true end

    local rows = HV.STATE.save_rows
    if #rows == 0 then
        addLog("`e[Save World] World penyimpanan belum diatur (opsional) - tas penuh tapi panen tetap dilanjutkan.")
        return true
    end

    -- Kunci anti_take & in_save_world selama di Save World
    HV.STATE.in_save_world = true
    HV.STATE.anti_take = true
    setCollectCheats(false)

    local itemsToDrop = {}
    if bCnt > 0 then table.insert(itemsToDrop, { id = blockID, name = "Block", isBlock = true }) end
    if sCnt > 0 then table.insert(itemsToDrop, { id = seedID, name = "Seed", isBlock = false }) end

    for _, itm in ipairs(itemsToDrop) do
        local curAmt = getInvCount(itm.id)
        while curAmt > 0 and HV.STATE.running do
            local targetRow = nil
            for _, r in ipairs(rows) do
                if r.status ~= "Full" and r.status ~= "Inaccessible" then
                    local t = (r.save_type or "ALL"):upper()
                    if itm.isBlock and (t == "ALL" or t == "BLOCK") then
                        targetRow = r; break
                    elseif (not itm.isBlock) and (t == "ALL" or t == "SEED") then
                        targetRow = r; break
                    end
                end
            end

            if not targetRow then
                addLog(string.format("`e[Save World] Semua world untuk %s sudah penuh / tidak tersedia - melanjutkan panen.", itm.name))
                break
            end

            HV.STATE.status_text = "Drop " .. itm.name .. " -> " .. targetRow.name
            if warpToWorld(targetRow.name, targetRow.door) then
                setCollectCheats(false)
                safeSleep(350)

                local filterSet = {}
                local t = (targetRow.save_type or "ALL"):upper()
                if t == "BLOCK" then filterSet[blockID] = true
                elseif t == "SEED" then filterSet[seedID] = true
                else filterSet[blockID] = true; filterSet[seedID] = true end

                local lim = math.max(0, math.floor(tonumber(targetRow.limit) or 0))
                local curInWorld = countDroppedObjectsInWorld(filterSet)
                targetRow.count = curInWorld

                if lim > 0 and curInWorld >= lim then
                    addLog(string.format("`e[Save World] %s capai limit (%d/%d) -> lanjut next world!", targetRow.name, curInWorld, lim))
                    targetRow.status = "Full"
                    HV.saveData()
                else
                    local quotaLeft = (lim > 0) and math.max(0, lim - curInWorld) or nil
                    local okD = dropItemAllInCurrentWorld(itm.id, itm.name, quotaLeft)
                    local afterInWorld = countDroppedObjectsInWorld(filterSet)
                    targetRow.count = afterInWorld
                    if lim > 0 and afterInWorld >= lim then
                        targetRow.status = "Full"
                    end
                    HV.saveData()
                    if not okD then
                        targetRow.status = "Full"
                        HV.saveData()
                    end
                end
            else
                addLog("`4[Save World] Gagal warp ke " .. targetRow.name)
                targetRow.status = "Inaccessible"
                HV.saveData()
            end
            curAmt = getInvCount(itm.id)
        end
    end

    if returnFarm and HV.STATE.running then
        warpToWorld(returnFarm.name, returnFarm.door)
        HV.STATE.in_save_world = false
        HV.STATE.anti_take = false
        setCollectCheats(true)
    else
        HV.STATE.in_save_world = false
        HV.STATE.anti_take = false
    end
    return true
end

local function dropToEventWorlds(returnFarm)
    local evList, evMap = parseEventIDs()
    local toDrop = {}
    for _, id in ipairs(evList) do
        if getInvCount(id) > 0 then table.insert(toDrop, id) end
    end
    if #toDrop == 0 then return true end

    local rows = HV.STATE.event_rows
    if #rows == 0 then
        addLog("`e[Event World] World Event belum diatur (opsional)     melewati drop event.")
        return true
    end

    -- Kunci anti_take & in_event_world selama di Event World
    HV.STATE.in_event_world = true
    HV.STATE.anti_take = true
    setCollectCheats(false)

    for _, itmID in ipairs(toDrop) do
        local curAmt = getInvCount(itmID)
        while curAmt > 0 and HV.STATE.running do
            local targetRow = nil
            for _, r in ipairs(rows) do
                if r.status ~= "Full" and r.status ~= "Inaccessible" then
                    targetRow = r; break
                end
            end

            if not targetRow then
                addLog("`e[Event World] Semua World Event penuh / tidak tersedia     drop event dilewati.")
                return true
            end

            HV.STATE.status_text = "Drop Event -> " .. targetRow.name
            if warpToWorld(targetRow.name, targetRow.door) then
                setCollectCheats(false)
                safeSleep(350)

                local lim = math.max(0, math.floor(tonumber(targetRow.limit) or 0))
                local curInWorld = countDroppedObjectsInWorld(evMap)
                targetRow.count = curInWorld

                if lim > 0 and curInWorld >= lim then
                    addLog(string.format("`e[Event World] %s capai limit total (%d/%d) -> pindah world event!", targetRow.name, curInWorld, lim))
                    targetRow.status = "Full"
                    HV.saveData()
                else
                    local quotaLeft = (lim > 0) and math.max(0, lim - curInWorld) or nil
                    local okD = dropItemAllInCurrentWorld(itmID, "Item " .. itmID, quotaLeft)
                    local afterInWorld = countDroppedObjectsInWorld(evMap)
                    targetRow.count = afterInWorld
                    if lim > 0 and afterInWorld >= lim then
                        targetRow.status = "Full"
                    end
                    HV.saveData()
                    if not okD then
                        targetRow.status = "Full"
                        HV.saveData()
                    end
                end
            else
                addLog("`4[Event World] Gagal warp ke " .. targetRow.name)
                targetRow.status = "Inaccessible"
                HV.saveData()
            end
            curAmt = getInvCount(itmID)
        end
    end

    if returnFarm and HV.STATE.running then
        warpToWorld(returnFarm.name, returnFarm.door)
        HV.STATE.in_event_world = false
        HV.STATE.anti_take = false
        setCollectCheats(true)
    else
        HV.STATE.in_event_world = false
        HV.STATE.anti_take = false
    end
    return true
end

-- ============================================================================
-- 5. GEAR WORLD (MAGNI + FUEL TERPADU & LIST ID EQUIP ALAT)
-- ============================================================================
local function equipItem(itemID)
    if not sendPacketRaw or getInvCount(itemID) <= 0 then return false end
    return pcall(sendPacketRaw, false, { type = 10, value = itemID })
end

local function ensureGearAndFuel(returnFarm)
    local c = HV.CFG
    local needed = {}

    -- 1. Magni & Fuel Pack dijadikan satu
    if c.auto_magni_fuel then
        if getInvCount(ITEM.MAGNI) <= 0 then
            table.insert(needed, { id = ITEM.MAGNI, amt = 1, equip = true, name = "Magnifying Glass" })
        end
        local fuelCount = getInvCount(ITEM.FUEL_PACK)
        if HV.STATE.need_fuel and fuelCount > 0 then
            equipItem(ITEM.FUEL_PACK)
            HV.STATE.need_fuel = false
            safeSleep(250)
            fuelCount = getInvCount(ITEM.FUEL_PACK)
        end
        local targetFuel = math.max(1, math.min(200, tonumber(c.fuel_target_amt) or 100))
        if fuelCount < targetFuel or HV.STATE.need_fuel then
            table.insert(needed, { id = ITEM.FUEL_PACK, amt = targetFuel, equip = false, name = "Fuel Pack" })
        end
    end

    -- 2. Daftar ID Alat untuk Di-equip (DCS, Harvester, dll.) HANYA jika toggle Gunakan DCS aktif!
    local equipIDs = c.use_dcs_harvester and parseEquipIDs(c.gear_equip_ids) or {}
    for _, eqID in ipairs(equipIDs) do
        if getInvCount(eqID) <= 0 then
            table.insert(needed, { id = eqID, amt = 1, equip = true, name = "Gear " .. tostring(eqID) })
        end
    end

    -- Jika semua perlengkapan sudah ada di tas
    if #needed == 0 then
        if c.auto_magni_fuel and getInvCount(ITEM.MAGNI) > 0 then equipItem(ITEM.MAGNI); safeSleep(100) end
        if c.use_dcs_harvester then
            for _, eqID in ipairs(equipIDs) do if getInvCount(eqID) > 0 then equipItem(eqID); safeSleep(100) end end
        end
        return true
    end

    local gw = parseWorldDoor(c.gear_world)
    if not gw or trimStr(c.gear_world or "") == "" then
        -- Gear World opsional! Equip perlengkapan yang ada di tas bila tersedia
        if c.auto_magni_fuel and getInvCount(ITEM.MAGNI) > 0 then equipItem(ITEM.MAGNI); safeSleep(100) end
        if getInvCount(ITEM.FUEL_PACK) > 0 and HV.STATE.need_fuel then equipItem(ITEM.FUEL_PACK); HV.STATE.need_fuel = false; safeSleep(100) end
        if c.use_dcs_harvester then
            for _, eqID in ipairs(equipIDs) do if getInvCount(eqID) > 0 then equipItem(eqID); safeSleep(100) end end
        end
        return true
    end

    HV.STATE.status_text = "Gear World: " .. gw.name
    addLog("[Gear] Ambil perlengkapan / fuel di " .. gw.name)
    if not warpToWorld(gw.name, gw.door) then
        addLog("`e[Gear] Gagal warp ke Gear World " .. gw.name .. "     melanjutkan harvest (Gear World opsional).")
        return true
    end

    setCollectCheats(true)
    safeSleep(450)
    for _, req in ipairs(needed) do
        if not HV.STATE.running then return false end
        forEachWorldObject(function(oid, uid, _, ox, oy)
            if not HV.STATE.running then return end
            if oid == req.id and getInvCount(req.id) < req.amt then
                if moveSafeTo(math.floor((ox + 10) / 32), math.floor((oy + 10) / 32)) then
                    if sendPacketRaw then pcall(sendPacketRaw, false, { type = 11, value = uid, x = ox, y = oy }) end
                    safeSleep(220)
                end
            end
        end)
        if req.equip and getInvCount(req.id) > 0 then
            equipItem(req.id); safeSleep(180)
            addLog("`2[Gear] Equip " .. req.name)
        elseif req.id == ITEM.FUEL_PACK and getInvCount(ITEM.FUEL_PACK) > 0 then
            addLog("`2[Gear] Fuel Pack terambil: " .. getInvCount(ITEM.FUEL_PACK))
            if HV.STATE.need_fuel then equipItem(ITEM.FUEL_PACK); HV.STATE.need_fuel = false; safeSleep(200) end
        end
    end

    if c.auto_magni_fuel and c.stop_if_no_fuel and getInvCount(ITEM.FUEL_PACK) <= 0 and (gw and trimStr(c.gear_world or "") ~= "") then
        addLog("`4[Fuel Guard] Stok Fuel Pack habis di tas & Gear World     bot berhenti aman!")
        HV.STATE.status_text = "No Fuel Pack"
        return false
    end

    if returnFarm and HV.STATE.running then
        warpToWorld(returnFarm.name, returnFarm.door)
        setCollectCheats(true)
    end
    return true
end

-- ============================================================================
-- 6. HARVEST ENGINE (PER-TREE TELEPORT + FAST TAKE + ZERO MISS AUDIT)
-- ============================================================================
local function isTileTreeReady(t)
    if not t then return false end
    local fg = tonumber(t.fg) or 0
    if fg <= 0 or (fg % 2 == 0) then return false end -- Pohon selalu bernilai ganjil (Seed ID)

    -- 1. Explicit ready flags (Growlauncher standard)
    if t.readyharvest == true or t.readyharvest == 1 or t.readyharvest == "true" then return true end
    if type(t.readyharvest) == "function" then
        local ok, r = pcall(t.readyharvest, t)
        if ok and (r == true or r == 1) then return true end
        local ok2, r2 = pcall(t.readyharvest)
        if ok2 and (r2 == true or r2 == 1) then return true end
    end

    if t.ready_to_harvest == true or t.ready_to_harvest == 1 or t.ready_to_harvest == "true" then return true end
    if t.ready_harvest == true or t.ready_harvest == 1 or t.ready_harvest == "true" then return true end
    if t.ready == true or t.ready == 1 or t.ready == "true" then return true end
    if t.isReady == true or t.is_ready == true then return true end

    -- 2. canHarvest / can_harvest (boolean / method)
    if t.canHarvest ~= nil then
        if type(t.canHarvest) == "function" then
            local ok, res = pcall(t.canHarvest, t)
            if ok and (res == true or res == 1) then return true end
        elseif t.canHarvest == true or t.canHarvest == 1 then
            return true
        end
    end
    if t.can_harvest ~= nil then
        if type(t.can_harvest) == "function" then
            local ok, res = pcall(t.can_harvest, t)
            if ok and (res == true or res == 1) then return true end
        elseif t.can_harvest == true or t.can_harvest == 1 then
            return true
        end
    end

    -- 3. Tile flag (Growtopia mature tree bit: 0x10 = 16 atau 0x20 = 32)
    local fl = tonumber(t.flag or t.flags)
    if fl and fl > 0 then
        if bit32 and bit32.band(fl, 0x10) ~= 0 then return true end
        if (fl % 32 >= 16) or (fl % 64 >= 32) then return true end
    end

    -- 4. Progress (>= 1.0 float atau >= 100 percentage)
    local prog = tonumber(t.progress)
    if prog and (prog >= 1.0 or prog >= 100) then return true end

    -- 5. Direct fruit count on tile
    local directFruits = tonumber(t.fruitcount or t.fruit_count or t.fruits or t.fruit) or 0
    if directFruits > 0 then return true end

    -- 6. Extra table / userdata (fruit count > 0 atau growth <= 0)
    if t.extra and (type(t.extra) == "table" or type(t.extra) == "userdata") then
        local okF, fCount = pcall(function()
            return tonumber(t.extra.fruitcount or t.extra.fruit_count or t.extra.fruits or t.extra.fruit)
        end)
        if okF and fCount and fCount > 0 then return true end

        local okG, growth = pcall(function()
            return tonumber(t.extra.growth or t.extra.time_left or t.extra.grow_time)
        end)
        if okG and growth and growth <= 0 then return true end
    end

    -- 7. Direct growth <= 0
    local directGrowth = tonumber(t.growth or t.time_left)
    if directGrowth and directGrowth <= 0 then return true end

    -- 8. Fallback GTPS / Private Server:
    -- Jika di world terdapat pohon seed yang ditanam (fg % 2 == 1), anggap siap dipanen
    return true
end

local function isReadyTree(tx, ty, seedID, blockID)
    local t = getTileSafe(tx, ty)
    if not t then return false end
    local fg = tonumber(t.fg) or 0
    if fg <= 0 or (fg % 2 == 0) then return false end

    -- Cocokkan fg dengan seedID atau blockID bila disediakan
    local matchesID = false
    if seedID and seedID > 0 and fg == seedID then matchesID = true end
    if (not matchesID) and blockID and blockID > 0 and (fg == blockID or fg == blockID + 1) then matchesID = true end

    -- Jika ID diberikan dan tidak cocok dengan fg, bukan pohon target
    if (seedID and seedID > 0) and not matchesID then return false end

    return isTileTreeReady(t)
end

local function isTreeBroken(tx, ty, seedID, blockID)
    local t = getTileSafe(tx, ty)
    if not t then return true end
    local fg = tonumber(t.fg) or 0
    if fg <= 0 then return true end
    if seedID and seedID > 0 and fg ~= seedID and fg ~= blockID then
        return true
    end
    return not isTileTreeReady(t)
end

local function teleportToTree(tx, ty)
    if not HV.STATE.running then return false end
    HV.STATE.in_save_world = false
    HV.STATE.in_event_world = false
    HV.STATE.anti_take = false
    HV.STATE.is_dropping = false
    if editToggle and HV.CFG.use_modfly ~= false then
        pcall(editToggle, "ModFly", true)
        pcall(editToggle, "Anti Lava", true)
        pcall(editToggle, "No Lava", true)
    end

    local curX, curY = getPlayerPos()
    if curX == tx and curY == ty then return true end

    local pFn = FindPath or findPath
    if pFn then
        pcall(pFn, tx, ty)
    end
    safeSleep(HV.CFG.step_delay or 40)
    return true
end

local function fastTakeAround(allowedSet, rad)
    if HV.STATE.in_save_world or HV.STATE.in_event_world or HV.STATE.anti_take or HV.STATE.is_dropping then return end
    rad = rad or 3
    local px, py = getPlayerPos()
    if not px or not py then return end
    if collect then pcall(collect, rad) pcall(collect) end
    forEachWorldObject(function(oid, uid, amt, ox, oy)
        if HV.CFG.ignore_gems and oid == ITEM.GEMS then return end
        local otx = math.floor(((ox or 0) + 10) / 32)
        local oty = math.floor(((oy or 0) + 10) / 32)
        if math.abs(otx - px) <= rad and math.abs(oty - py) <= rad then
            if sendPacketRaw then
                pcall(sendPacketRaw, false, { type = 11, value = uid, x = ox, y = oy })
            end
            if collectObject then pcall(collectObject, uid)
            elseif CollectObject then pcall(CollectObject, uid) end
            if takeObject then pcall(takeObject, uid) end
        end
    end)
end

-- Validasi pukulan pohon: memastikan pohon benar-benar telah dipanen (hancur), responsif dan cepat
local function harvestTreeTile(tx, ty, seedID, blockID, hDelay, allowedSet)
    if not isReadyTree(tx, ty, seedID, blockID) then return true end
    local curPx, curPy = getPlayerPos()
    if not curPx or not curPy or math.max(math.abs(curPx - tx), math.abs(curPy - ty)) > 1 then
        moveSafeTo(tx, ty, false)
    end
    local pDelay = math.max(40, math.min(100, tonumber(hDelay) or 60))
    for hit = 1, 3 do
        if not HV.STATE.running then return false end
        punchTile(tx, ty)
        safeSleep(pDelay)
        if not isReadyTree(tx, ty, seedID, blockID) then
            HV.STATE.total_harvested = HV.STATE.total_harvested + 1
            fastTakeAround(nil, 3)
            return true
        end
    end
    fastTakeAround(nil, 3)
    return not isReadyTree(tx, ty, seedID, blockID)
end

local function scanWorldReadyTrees(seedID, blockID)
    local trees = {}
    for ty = 1, 53 do
        for tx = 2, 97 do
            if isReadyTree(tx, ty, seedID, blockID) then
                table.insert(trees, { x = tx, y = ty })
            end
        end
    end
    -- Urutkan baris per baris (y=1..53) secara serpentine untuk minim jarak teleport antar pohon
    table.sort(trees, function(a, b)
        if a.y ~= b.y then
            return a.y < b.y
        end
        if (a.y % 2 == 1) then
            return a.x < b.x
        else
            return a.x > b.x
        end
    end)
    return trees
end

local function scanRemainingReadyTrees(seedID, blockID)
    return scanWorldReadyTrees(seedID, blockID)
end

local function updateInvPreview(blockID, seedID, eventList)
    HV.STATE.inv_preview.block = getInvCount(blockID)
    HV.STATE.inv_preview.seed  = getInvCount(seedID)
    HV.STATE.inv_preview.fuel  = getInvCount(ITEM.FUEL_PACK)
    local evSum = 0
    for _, eid in ipairs(eventList or {}) do evSum = evSum + getInvCount(eid) end
    HV.STATE.inv_preview.ev = evSum
end
_G.updateInvPreview = updateInvPreview

local function checkAndDropIfFull(row, blockID, seedID, eventList, forceDrop)
    updateInvPreview(blockID, seedID, eventList)
    local c = HV.CFG
    local th  = math.max(20, math.min(200, tonumber(c.drop_threshold) or 200))
    local eth = math.max(10, math.min(200, tonumber(c.event_threshold) or 150))

    -- 1. Cek Fuel Pack proaktif jika memakai harvester & fuel
    if (not forceDrop) and c.auto_magni_fuel and (HV.STATE.need_fuel or getInvCount(ITEM.FUEL_PACK) <= 0) then
        if not ensureGearAndFuel(row) then return false end
    end

    -- 2. Drop Item Event bila ada di tas
    local needEventDrop = false
    for _, eid in ipairs(eventList) do
        local cnt = getInvCount(eid)
        if (forceDrop and cnt > 0) or cnt >= eth then needEventDrop = true; break end
    end
    if needEventDrop and #HV.STATE.event_rows > 0 then
        pcall(dropToEventWorlds, forceDrop and nil or row)
    end

    -- 3. Drop Block & Seed
    local bCnt, sCnt = getInvCount(blockID), getInvCount(seedID)
    if (forceDrop and (bCnt > 0 or sCnt > 0)) or bCnt >= th or sCnt >= th then
        pcall(dropToSaveWorlds, blockID, seedID, forceDrop and nil or row)
    end

    updateInvPreview(blockID, seedID, eventList)
    return true
end
_G.checkAndDropIfFull = checkAndDropIfFull

local function harvestAllTreesSmooth(row, seedID, blockID, hDelay, allowedSet, eventList)
    local pFn = FindPath or findPath
    local sDelay = math.max(25, math.min(80, tonumber(HV.CFG.step_delay) or 35))
    local pDelay = math.max(40, math.min(100, tonumber(hDelay) or 60))

    if editToggle and HV.CFG.use_modfly ~= false then
        pcall(editToggle, "ModFly", true)
        pcall(editToggle, "Anti Lava", true)
        pcall(editToggle, "No Lava", true)
    end
    HV.STATE.in_save_world = false
    HV.STATE.in_event_world = false
    HV.STATE.anti_take = false
    HV.STATE.is_dropping = false
    setCollectCheats(true)

    local maxPasses = 2
    for pass = 1, maxPasses do
        if not HV.STATE.running then return false end
        local treeList = scanWorldReadyTrees(seedID, blockID)
        local totalCount = #treeList
        if totalCount == 0 then
            if pass == 1 then
                addLog(string.format("`e[Harvest] Tidak ditemukan pohon siap panen di %s.", row.name))
            else
                addLog(string.format("`2[Validasi Pohon] Selesai 100%%! Tidak ada pohon tersisa di %s.", row.name))
            end
            break
        end

        addLog(string.format("`a[Harvest] Memanen %d pohon di %s (Pass %d/%d)...", totalCount, row.name, pass, maxPasses))

        for i, tr in ipairs(treeList) do
            if not HV.STATE.running then return false end
            if not ensureHVOnline(row, true) then return false end

            if isReadyTree(tr.x, tr.y, seedID, blockID) then
                -- Cek tas & auto drop jika tas penuh
                checkAndDropIfFull(row, blockID, seedID, eventList, false)

                HV.STATE.status_text = string.format("Panen [%d/%d] (%d,%d)...", i, totalCount, tr.x, tr.y)

                local curPx, curPy = getPlayerPos()
                local dist = math.max(math.abs((curPx or 0) - tr.x), math.abs((curPy or 0) - tr.y))

                -- Jika berdekatan (1 tile), cukup gerak cepat micro-step
                if dist == 1 then
                    if pFn then pcall(pFn, tr.x, tr.y) end
                    safeSleep(sDelay)
                elseif dist > 1 then
                    -- Jika ada gap atau pindah baris, gunakan moveSafeTo agar PASTI tiba di tile pohon
                    moveSafeTo(tr.x, tr.y, false)
                end

                -- Pastikan bot benar-benar dalam jangkauan punch (<= 1 tile)
                local nearPx, nearPy = getPlayerPos()
                if nearPx and nearPy and math.max(math.abs(nearPx - tr.x), math.abs(nearPy - tr.y)) > 1 then
                    moveSafeTo(tr.x, tr.y, false)
                end

                -- Pukul pohon hingga pecah dan serap item drop seketika
                harvestTreeTile(tr.x, tr.y, seedID, blockID, pDelay, allowedSet)
            end
        end

        -- Sapu area akhir pass
        fastTakeAround(nil, 4)
        safeSleep(100)
    end

    return true
end

local function harvest1By1Serpentine(row, seedID, blockID, hDelay, allowedSet, eventList)
    return harvestAllTreesSmooth(row, seedID, blockID, hDelay, allowedSet, eventList)
end

local function harvestAllTreesPerTree(row, seedID, blockID, hDelay, allowedSet, eventList)
    return harvestAllTreesSmooth(row, seedID, blockID, hDelay, allowedSet, eventList)
end

local function auditAndFinishRemainingTrees(row, seedID, blockID, hDelay, allowedSet, eventList)
    local remaining = scanWorldReadyTrees(seedID, blockID)
    if #remaining == 0 then return true end
    addLog(string.format("`e[Audit Pohon] Ditemukan %d sisa pohon matang - membersihkan...", #remaining))
    return harvestAllTreesSmooth(row, seedID, blockID, hDelay, allowedSet, eventList)
end

local function sweepFloatingObjects(row, blockID, seedID, allowedSet, eventList)
    if not HV.CFG.take_floating then return true end
    HV.STATE.status_text = row.name .. " Take Floating..."
    addLog("[Floating] Sapu sisa drop block/seed/event di " .. row.name)
    HV.STATE.in_save_world = false
    HV.STATE.in_event_world = false
    HV.STATE.anti_take = false
    HV.STATE.is_dropping = false
    setCollectCheats(true)

    local pass = 0
    while pass < 6 and HV.STATE.running do
        pass = pass + 1
        if not ensureHVOnline(row, true) then return false end
        local targets = {}
        forEachWorldObject(function(oid, uid, _, ox, oy)
            if HV.CFG.ignore_gems and oid == ITEM.GEMS then return end
            table.insert(targets, { oid = oid, uid = uid, ox = ox, oy = oy, tx = math.floor((ox + 10) / 32), ty = math.floor((oy + 10) / 32) })
        end)
        if #targets == 0 then break end
        for _, obj in ipairs(targets) do
            if not HV.STATE.running then return false end
            if not ensureHVOnline(row, true) then return false end
            if not checkAndDropIfFull(row, blockID, seedID, eventList, false) then return false end
            if moveSafeTo(obj.tx, obj.ty) then
                if sendPacketRaw then pcall(sendPacketRaw, false, { type = 11, value = obj.uid, x = obj.ox, y = obj.oy }) end
                if collectObject then pcall(collectObject, obj.uid) elseif CollectObject then pcall(CollectObject, obj.uid) end
                fastTakeAround(nil, 3)
                safeSleep(80)
            end
        end
    end
    return true
end

local function processFarmWorld(row)
    local blockID, seedID = normalizeHarvestPair(row.item_id or HV.CFG.default_item_id)
    if blockID <= 0 then row.status = "Invalid ID"; HV.saveData(); return false end

    local eventList, eventMap = parseEventIDs()
    local allowedSet = {}
    if HV.CFG.take_block ~= false then allowedSet[blockID] = true end
    if HV.CFG.take_seed ~= false then allowedSet[seedID] = true end
    for id in pairs(eventMap) do allowedSet[id] = true end

    if not ensureGearAndFuel(nil) then return false end

    row.status = "Warping..."
    HV.STATE.status_text = "Warp: " .. row.name
    addLog(string.format("`9[Warp] Memulai warp ke world %s...", row.name))

    if not warpToWorld(row.name, row.door) then
        local _hvOnline = isPlayerOnlineInWorld()
        if not _hvOnline then
            row.status = "DC/Retry"
            addLog("[Warp DC] Koneksi terputus saat warp ke " .. row.name .. " -- world ditahan, bukan Inaccessible.")
            HV.saveData()
            return false
        end
        row.status = "Inaccessible"; HV.saveData(); return false
    end

    if editToggle and HV.CFG.use_modfly ~= false then
        pcall(editToggle, "ModFly", true)
        pcall(editToggle, "Anti Lava", true)
        pcall(editToggle, "No Lava", true)
    end
    setCollectCheats(true)
    -- Pastikan world tiles telah termuat sempurna sebelum scan pohon
    waitForWorldTiles(4000)
    safeSleep(600)
    addLog(string.format("`2[Warp] Berhasil masuk ke world %s. Memeriksa pohon matang...", row.name))

    -- Auto-Detect: Cek pohon matang di world. Scan bertahap untuk akurasi maksimal.
    local initialReady = 0
    for testY = 1, 53 do
        for testX = 2, 97 do
            if isReadyTree(testX, testY, seedID, blockID) then
                initialReady = initialReady + 1
                if initialReady >= 2 then break end
            end
        end
        if initialReady >= 2 then break end
    end

    -- Jika pohon sesuai row.item_id tidak ditemukan, jalankan full auto-detect pohon matang di world
    if initialReady == 0 then
        local detectedCounts = {}
        for scY = 1, 53 do
            for scX = 2, 97 do
                local t = getTileSafe(scX, scY)
                if t and isTileTreeReady(t) then
                    local fg = tonumber(t.fg) or 0
                    if fg > 0 and (fg % 2 == 1) then -- hanya seed/tree (ganjil)
                        detectedCounts[fg] = (detectedCounts[fg] or 0) + 1
                    end
                end
            end
        end

        local bestFg, bestCnt = nil, 0
        for fg, cnt in pairs(detectedCounts) do
            if cnt > bestCnt then bestFg = fg; bestCnt = cnt end
        end

        if bestFg and bestCnt > 0 then
            blockID, seedID = normalizeHarvestPair(bestFg)
            row.item_id = blockID
            allowedSet[blockID] = (HV.CFG.take_block ~= false)
            allowedSet[seedID] = (HV.CFG.take_seed ~= false)
            HV.saveData()
            addLog(string.format("`a[Auto-Detect] Terdeteksi %d pohon %s di %s (Seed: %d, Block: %d)", bestCnt, resolveItemName(seedID), row.name, seedID, blockID))
        else
            addLog(string.format("`e[Auto-Detect] Tidak terdeteksi pohon matang yang siap panen di %s.", row.name))
        end
    else
        addLog(string.format("`a[Harvest] Menemukan pohon target %s di %s (Seed: %d, Block: %d)", resolveItemName(seedID), row.name, seedID, blockID))
    end

    local hDelay = math.max(35, tonumber(HV.CFG.harvest_delay) or 70)
    local mode = HV.CFG.harvest_mode or "1by1"

    if mode == "3zigzag" then
        -- Mode 3-Zigzag Klasik
        local treeRows = {}
        for testY = 1, 53 do
            local hasTree = false
            for testX = 2, 97 do
                if isReadyTree(testX, testY, seedID, blockID) then
                    hasTree = true
                    break
                end
            end
            if hasTree then
                table.insert(treeRows, testY)
            end
        end

        local rowCount = 0
        for _, ty in ipairs(treeRows) do
            if not HV.STATE.running then return false end
            rowCount = rowCount + 1
            local l2r = (rowCount % 2 == 1)
            local startX = l2r and 2 or 97
            local endX   = l2r and 97 or 2
            local stepX  = l2r and 1 or -1
            local py = ty + 1

            if not ensureHVOnline(row, true) then return false end
            local x = startX
            while (l2r and x <= endX) or ((not l2r) and x >= endX) do
                if not HV.STATE.running then return false end
                if not ensureHVOnline(row, true) then return false end

                local t1 = isReadyTree(x, ty, seedID, blockID)
                local t2 = isReadyTree(x + stepX, ty, seedID, blockID)
                local t3 = isReadyTree(x + (stepX * 2), ty, seedID, blockID)

                if t1 or t2 or t3 then
                    checkAndDropIfFull(row, blockID, seedID, eventList, false)
                    local standY = py
                    local tFloor = getTileSafe(x, py)
                    if tFloor and tFloor.collidable then standY = ty end
                    moveSafeTo(x, standY)
                    fastTakeAround(allowedSet, 4)

                    if t1 then harvestTreeTile(x, ty, seedID, blockID, hDelay, allowedSet) end
                    if t2 then harvestTreeTile(x + stepX, ty, seedID, blockID, hDelay, allowedSet) end
                    if t3 then harvestTreeTile(x + (stepX * 2), ty, seedID, blockID, hDelay, allowedSet) end

                    fastTakeAround(allowedSet, 4)
                    x = x + (stepX * 3)
                else
                    x = x + stepX
                end
            end
        end
        auditAndFinishRemainingTrees(row, seedID, blockID, hDelay, allowedSet, eventList)
    else
        -- Mode 1-By-1 Tree Serpentine (Default: Halus, Cepat, Auto Collect Tiap Pohon)
        harvest1By1Serpentine(row, seedID, blockID, hDelay, allowedSet, eventList)
        auditAndFinishRemainingTrees(row, seedID, blockID, hDelay, allowedSet, eventList)
    end

    -- Sapu sisa floating block / seed / event jika opsi take_floating aktif
    sweepFloatingObjects(row, blockID, seedID, allowedSet, eventList)

    -- Force drop semua hasil yang tersisa di tas sebelum pindah farm
    checkAndDropIfFull(row, blockID, seedID, eventList, true)

    local remainingTrees = #scanWorldReadyTrees(seedID, blockID)
    if not HV.STATE.running then
        row.status = "Ready"
        HV.saveData()
        addLog(string.format("`eWorld %s: Panen dihentikan sebelum selesai (Pohon tersisa: %d).", row.name, remainingTrees))
        return false
    end
    if remainingTrees == 0 and HV.STATE.total_harvested == 0 then
        row.status = "No Ready Trees"
        HV.saveData()
        addLog(string.format("`eWorld %s: Tidak ada pohon matang untuk dipanen.", row.name))
        return true
    end

    row.status = "Done"
    HV.saveData()
    addLog(string.format("`2World %s SELESAI dipanen (Pohon tersisa: %d)!", row.name, remainingTrees))
    return true
end

local function harvestLoopRunner()
    HV.STATE.running = true
    HV.STATE.enabled = true
    if editToggle and HV.CFG.use_modfly ~= false then
        pcall(editToggle, "ModFly", true)
        pcall(editToggle, "Anti Lava", true)
        pcall(editToggle, "No Lava", true)
    end
    setCollectCheats(true)
    addLog("`2Auto Harvest dimulai...")

    while HV.STATE.running do
        local allDone = true
        for i, row in ipairs(HV.STATE.rows) do
            if not HV.STATE.running then break end
            if row.status ~= "Done" and row.status ~= "Inaccessible" and row.status ~= "Invalid ID" then
                allDone = false
                HV.STATE.selected_idx = i
                local ok = processFarmWorld(row)
                if not ok and not HV.STATE.running then break end
                safeSleep(1000)
            end
        end

        if not HV.STATE.running then break end
        if allDone then
            if HV.CFG.loop_enabled and #HV.STATE.rows > 0 then
                addLog("`eSemua farm selesai, looping antrean diulang!")
                for _, r in ipairs(HV.STATE.rows) do
                    if r.status == "Done" then r.status = "Ready" end
                end
                HV.saveData()
                safeSleep(2000)
            else
                addLog("`2Semua antrean Farm Harvest telah selesai!")
                HV.STATE.status_text = "Done All"
                break
            end
        end
    end

    HV.STATE.running = false
    HV.STATE.enabled = false
    setCollectCheats(false)
    HV.STATE.status_text = "Idle"
    HV.saveData()
    addLog("`eAuto Harvest berhenti.")
end

function HV.start()
    if HV.STATE.running then
        addLog("`eAuto Harvest sudah berjalan!")
        return false
    end

    if LogToConsole then pcall(LogToConsole, "`2[BOREN HARVEST] Start Auto Harvest dipicu!") end

    -- Jika daftar farm masih kosong, otomatis masukkan world aktif saat ini
    local curW = getCurrentWorldSafe()
    if #HV.STATE.rows == 0 then
        if curW and curW ~= "" and curW ~= "EXIT" then
            table.insert(HV.STATE.rows, { name = curW, door = "", item_id = HV.CFG.default_item_id, status = "Ready" })
            HV.saveData()
            addLog("`2[Auto] World aktif " .. curW .. " otomatis dimasukkan ke antrean farm!")
        else
            addLog("`4Daftar Farm kosong! Tambahkan world di tab Farm List atau masuk ke world farm.")
            notifyMsg("Daftar Farm kosong!")
            return false
        end
    end

    -- Selalu reset status world agar bisa langsung jalan tanpa tertahan status lama
    for _, r in ipairs(HV.STATE.rows) do
        if curW and r.name == curW then
            r.status = "Ready"
        elseif r.status == "Done" or r.status == "No Ready Trees" or r.status == "DC/Retry" then
            r.status = "Ready"
        end
    end
    HV.saveData()
    addLog("`a[Auto] Status antrean farm di-reset ke Ready!")

    HV.STATE.in_save_world = false
    HV.STATE.in_event_world = false
    HV.STATE.anti_take = false
    HV.STATE.is_dropping = false

    if editToggle and HV.CFG.use_modfly ~= false then
        pcall(editToggle, "ModFly", true)
        pcall(editToggle, "Anti Lava", true)
        pcall(editToggle, "No Lava", true)
    end
    setCollectCheats(true)

    -- Jalankan coroutine dengan pcall pelindung agar error tidak hilang diam-diam
    if runCoroutine then
        local okCoro, errCoro = pcall(runCoroutine, function()
            local okMain, errMain = pcall(harvestLoopRunner)
            if not okMain then
                HV.STATE.running = false
                HV.STATE.enabled = false
                addLog("`4[Runtime Error] " .. tostring(errMain))
                notifyMsg("Harvest Error: " .. tostring(errMain))
            end
        end)
        if not okCoro then
            HV.STATE.running = false
            addLog("`4[Coroutine Error] " .. tostring(errCoro))
            return false
        end
    else
        runAsync(harvestLoopRunner)
    end
    return true
end

function HV.stop()
    if not HV.STATE.running then
        HV.STATE.enabled = false
        return false
    end
    HV.STATE.running = false
    HV.STATE.enabled = false
    setCollectCheats(false)
    HV.STATE.status_text = "Stopping..."
    addLog("Menghentikan bot...")
    return true
end

function HV.init(hub)
    HUB_REF = hub
    HV.loadData()
end

-- ============================================================================

-- ============================================================================
-- 9. NATIVE GROWLAUNCHER MULTI-TAB MENU & ONVALUE HANDLER
-- ============================================================================
local function createNativeUI(subName, icon)
    if UserInterface and UserInterface.new then
        local ok, ui = pcall(UserInterface.new, subName, icon or "PlayArrow")
        if ok and ui then return ui end
    end
    local dummy = { items = {} }
    function dummy:addLabelApp(t, ic) table.insert(self.items, string.format('{"type":"labelapp","text":"%s","icon":"%s"}', t, ic or "Storefront")) end
    function dummy:addButton(t, al) table.insert(self.items, string.format('{"type":"button","text":"%s","alias":"%s"}', t, al)) end
    function dummy:addToggleButton(t, d, al) table.insert(self.items, string.format('{"type":"toggle_button","text":"%s","default":%s,"alias":"%s"}', t, d and "true" or "false", al)) end
    function dummy:addToggle(t, d, al, ov) table.insert(self.items, string.format('{"type":"toggle","text":"%s","default":%s,"alias":"%s"}', t, d and "true" or "false", al)) end
    function dummy:addDivider() table.insert(self.items, '{"type":"divider"}') end
    function dummy:addLabel(t) table.insert(self.items, string.format('{"type":"label","text":"%s"}', t)) end
    function dummy:addInputString(t, v, l, h, ic, al) table.insert(self.items, string.format('{"type":"input_string","text":"%s","value":"%s","label":"%s","hint":"%s","icon":"%s","alias":"%s"}', t, v or "", l or "", h or "", ic or "Public", al)) end
    function dummy:addInputInt(t, v, l, h, ic, al) table.insert(self.items, string.format('{"type":"input_int","text":"%s","value":"%s","label":"%s","hint":"%s","icon":"%s","alias":"%s"}', t, tostring(v or "0"), l or "", h or "", ic or "FormatListNumbered", al)) end
    function dummy:addSlider(t, mn, mx, v, stp, f, al) table.insert(self.items, string.format('{"type":"slider","text":"%s","min":%d,"max":%d,"value":%d,"step":%d,"alias":"%s"}', t, mn, mx, v, stp or 1, al)) end
    function dummy:addTooltip(t, s, ic, bg) table.insert(self.items, string.format('{"type":"tooltip","text":"%s","support_text":"%s","icon":"%s"}', t, s or "", ic or "Info")) end
    function dummy:addDisplayList(t, s, al) table.insert(self.items, string.format('{"type":"display_list","text":"%s","style":"%s","alias":"%s"}', t, s or "Default", al)) end
    function dummy:generateJSON() return string.format('{"sub_name":"%s","icon":"%s","menu":[%s]}', subName, icon or "PlayArrow", table.concat(self.items, ",")) end
    return dummy
end

local function registerNativeHarvestUI()
    if not addCategory or not addIntoModule then return end

    -- TAB 1: START & FARM
    local uiFarm = createNativeUI("1. Start & Farm", "PlayArrow")
    uiFarm:addLabelApp("Boren Harvest Pro v" .. HV.VERSION, "Storefront")
    uiFarm:addButton("Start Bot", "hv_btn_start")
    uiFarm:addButton("Stop Bot", "hv_btn_stop")
    uiFarm:addToggleButton("Start / Stop", HV.STATE.running, "hv_run_power")
    uiFarm:addDivider()
    uiFarm:addInputString("Farm World", HV.STATE.input_add_world, "World", "FARMWORLD", "Public", "hv_manual_world_input")
    uiFarm:addInputString("Door ID", HV.STATE.input_add_door, "Door ID", "Optional", "DoorFront", "hv_manual_door_input")
    uiFarm:addInputInt("Item ID", tostring(HV.STATE.input_add_id or HV.CFG.default_item_id), "Item ID", "4584", "Category", "hv_manual_item_input")
    uiFarm:addButton("+ Add Farm", "hv_btn_add_farm")
    uiFarm:addButton("Use Current World", "hv_btn_add_cur_farm")
    uiFarm:addButton("Reset Queue", "hv_btn_reset_status")
    uiFarm:addButton("Clear Farms", "hv_btn_clear_farms")

    -- TAB 2: SAVE & LIMIT
    local uiSave = createNativeUI("2. Save & Limit", "Archive")
    uiSave:addLabelApp("Save World & Limits", "Archive")
    uiSave:addInputString("Save World", HV.STATE.input_save_w, "World", "SAVEBLOCK1", "CloudUpload", "hv_input_save_w")
    uiSave:addTooltip("Warning", "Opsional: jika kosong, bot tetap lanjut panen tanpa drop ke save world.", "Error", false)
    uiSave:addInputString("Door ID", HV.STATE.input_save_d, "Door ID", "Optional", "DoorFront", "hv_input_save_d")
    uiSave:addInputInt("World Limit", tostring(HV.STATE.input_save_lim or HV.CFG.default_save_limit), "Limit", "0 = Unlimited", "FormatListNumbered", "hv_input_save_lim")
    uiSave:addLabel("Save Type: " .. tostring(HV.STATE.input_save_type or "ALL"))
    uiSave:addButton("Type: ALL", "hv_btn_stype_all")
    uiSave:addButton("Type: BLOCK", "hv_btn_stype_block")
    uiSave:addButton("Type: SEED", "hv_btn_stype_seed")
    uiSave:addButton("+ Add Save", "hv_btn_add_save")
    uiSave:addButton("Use Current World", "hv_btn_add_cur_save")
    uiSave:addButton("Reset Full Flag", "hv_btn_reset_save_status")
    uiSave:addButton("Clear Saves", "hv_btn_clear_save")
    uiSave:addDivider()
    uiSave:addSlider("Drop Limit", 50, 200, HV.CFG.drop_threshold or 200, 10, false, "hv_slider_drop_threshold")

    -- TAB 3: EVENT
    local uiEvent = createNativeUI("3. Event Save", "Celebration")
    uiEvent:addLabelApp("Event & Mooncake Save", "Celebration")
    uiEvent:addInputString("Event World", HV.STATE.input_ev_w, "World", "WORLDEVENT1", "Event", "hv_input_ev_w")
    uiEvent:addInputString("Door ID", HV.STATE.input_ev_d, "Door ID", "Optional", "DoorFront", "hv_input_ev_d")
    uiEvent:addInputInt("World Limit", tostring(HV.STATE.input_ev_lim or HV.CFG.default_ev_limit), "Limit", "10000", "FormatListNumbered", "hv_input_ev_lim")
    uiEvent:addButton("+ Add Event", "hv_btn_add_ev")
    uiEvent:addButton("Use Current World", "hv_btn_add_cur_ev")
    uiEvent:addButton("Reset Event Flag", "hv_btn_reset_ev_status")
    uiEvent:addButton("Clear Events", "hv_btn_clear_ev")
    uiEvent:addDivider()
    uiEvent:addInputString("Event IDs", HV.CFG.event_ids_raw or "", "IDs", "1058,1094,1096", "Stars", "hv_input_event_ids")
    uiEvent:addButton("Mooncake Preset", "hv_btn_preset_mooncake")
    uiEvent:addSlider("Event Drop Limit", 20, 200, HV.CFG.event_threshold or 150, 10, false, "hv_slider_event_threshold")

    -- TAB 4: GEAR & FUEL
    local uiGear = createNativeUI("4. Gear & Fuel", "Build")
    uiGear:addLabelApp("Gear & Fuel", "Build")
    uiGear:addInputString("Gear World", HV.CFG.gear_world or "", "World:Door", "GEARWORLD:DOOR", "Home", "hv_input_gear_world")
    uiGear:addButton("Use Current World", "hv_btn_add_cur_gear")
    uiGear:addDivider()
    uiGear:addToggle("Auto Magni & Fuel", HV.CFG.auto_magni_fuel == true, "hv_toggle_magni_fuel", false)
    uiGear:addTooltip("Warning", "Wajib isi Gear World berisi Magni (1252) & Fuel Pack (1746) jika diaktifkan.", "Error", false)
    uiGear:addToggle("Fuel Guard", HV.CFG.stop_if_no_fuel ~= false, "hv_toggle_stop_no_fuel", false)
    uiGear:addTooltip("Warning", "Bot otomatis berhenti jika Fuel Pack habis agar tidak rugi block/seed.", "Error", false)
    uiGear:addSlider("Fuel Target", 25, 200, HV.CFG.fuel_target_amt or 100, 25, false, "hv_slider_fuel_target")
    uiGear:addDivider()
    uiGear:addInputString("Gear IDs", HV.CFG.gear_equip_ids or "6840, 1966", "IDs", "6840, 1966", "Settings", "hv_input_gear_equip_ids")
    uiGear:addButton("Preset: DCS + Harv", "hv_btn_gear_preset_both")
    uiGear:addButton("Preset: Harvester", "hv_btn_gear_preset_harv")
    uiGear:addButton("Preset: DCS", "hv_btn_gear_preset_dcs")

    -- TAB 5: SETTINGS
    local uiSet = createNativeUI("5. Settings", "Tune")
    uiSet:addLabelApp("Harvest Settings", "Tune")
    uiSet:addToggle("Ignore Gems", HV.CFG.ignore_gems ~= false, "hv_toggle_ignore_gems", false)
    uiSet:addToggle("Anti-Take Drop", HV.CFG.ignore_take_drop ~= false, "hv_toggle_ignore_take_drop", false)
    uiSet:addToggle("Auto Collect", HV.CFG.auto_collect ~= false, "hv_toggle_auto_collect", false)
    uiSet:addToggle("Sweep Floating", HV.CFG.take_floating ~= false, "hv_toggle_take_floating", false)
    uiSet:addToggle("Fast Path Mode", HV.CFG.harvest_mode == "teleport", "hv_toggle_mode_teleport", false)
    uiSet:addToggle("ModFly", HV.CFG.use_modfly ~= false, "hv_toggle_modfly", false)
    uiSet:addToggle("Loop Farms", HV.CFG.loop_enabled == true, "hv_toggle_loop", false)
    uiSet:addDivider()
    uiSet:addSlider("Harvest Delay (ms)", 90, 500, HV.CFG.harvest_delay or 180, 10, false, "hv_slider_harvest_delay")
    uiSet:addSlider("Step Delay (ms)", 50, 400, HV.CFG.step_delay or 110, 10, false, "hv_slider_step_delay")
    uiSet:addSlider("Warp Delay (ms)", 1000, 10000, HV.CFG.warp_delay or 4500, 500, false, "hv_slider_warp_delay")

    pcall(addCategory, "Boren Harvest Pro", "Agriculture")
    pcall(addIntoModule, uiFarm:generateJSON(), "Boren Harvest Pro")
    pcall(addIntoModule, uiSave:generateJSON(), "Boren Harvest Pro")
    pcall(addIntoModule, uiEvent:generateJSON(), "Boren Harvest Pro")
    pcall(addIntoModule, uiGear:generateJSON(), "Boren Harvest Pro")
    pcall(addIntoModule, uiSet:generateJSON(), "Boren Harvest Pro")
end

local lastAliasEventTime = {}

local function handleUIValue(vtype, name, value)
    if type(vtype) == "string" and (name == nil or type(name) ~= "string" or (type(name) == "string" and vtype:sub(1, 3) == "hv_")) then
        value = name
        name = vtype
        vtype = 0
    end
    name = tostring(name or "")
    if name == "" then return end

    local now = safeClock()
    local isButton = (name:sub(1, 7) == "hv_btn_")
    if isButton then
        if lastAliasEventTime[name] and (now - lastAliasEventTime[name]) < 0.25 then
            return
        end
        lastAliasEventTime[name] = now
    end

    local val = value

    local c = HV.CFG
    local st = HV.STATE

    if name == "hv_btn_start" then
        HV.start()
    elseif name == "hv_btn_stop" then
        HV.stop()
    elseif name == "hv_run_power" then
        if val == true or val == "true" or val == 1 then HV.start() else HV.stop() end
    -- FARM TAB
    elseif name == "hv_manual_world_input" then
        st.input_add_world = trimStr(val or "")
    elseif name == "hv_manual_door_input" then
        st.input_add_door = trimStr(val or "")
    elseif name == "hv_manual_item_input" then
        local n = tonumber(val)
        if n and n > 0 then st.input_add_id = tostring(math.floor(n)) end
    elseif name == "hv_btn_add_farm" then
        local w = cleanWorldName(st.input_add_world)
        if w ~= "" then
            local iid = tonumber(st.input_add_id) or c.default_item_id or 4584
            table.insert(st.rows, { name = w, door = cleanWorldName(st.input_add_door), item_id = iid, status = "Ready" })
            st.input_add_world = ""
            st.input_add_door  = ""
            HV.saveData()
            addLog("Farm ditambah: " .. w)
        end
    elseif name == "hv_btn_add_cur_farm" then
        local cw = getCurrentWorldSafe()
        if cw ~= "" and cw ~= "EXIT" then
            local iid = tonumber(st.input_add_id) or c.default_item_id or 4584
            table.insert(st.rows, { name = cw, door = "", item_id = iid, status = "Ready" })
            HV.saveData()
            addLog("Farm saat ini ditambah: " .. cw)
        end
    elseif name == "hv_btn_reset_status" then
        for _, r in ipairs(st.rows) do r.status = "Ready" end
        HV.saveData()
        addLog("Status semua farm di-reset ke Ready.")
    elseif name == "hv_btn_clear_farms" then
        st.rows = {}
        HV.saveData()
        addLog("Daftar farm dikosongkan.")

    -- SAVE TAB
    elseif name == "hv_input_save_w" then
        st.input_save_w = trimStr(val or "")
    elseif name == "hv_input_save_d" then
        st.input_save_d = trimStr(val or "")
    elseif name == "hv_input_save_lim" then
        local n = tonumber(val)
        if n and n >= 0 then st.input_save_lim = tostring(math.floor(n)) end
    elseif name == "hv_btn_stype_all" then
        st.input_save_type = "ALL"
    elseif name == "hv_btn_stype_block" then
        st.input_save_type = "BLOCK"
    elseif name == "hv_btn_stype_seed" then
        st.input_save_type = "SEED"
    elseif name == "hv_btn_add_save" then
        local w = cleanWorldName(st.input_save_w)
        if w ~= "" then
            local lim = tonumber(st.input_save_lim) or c.default_save_limit or 20000
            table.insert(st.save_rows, { name = w, door = cleanWorldName(st.input_save_d), save_type = st.input_save_type or "ALL", limit = lim, count = 0, status = "Ready" })
            st.input_save_w = ""
            st.input_save_d = ""
            HV.saveData()
            addLog("Save World ditambah: " .. w .. " (" .. (st.input_save_type or "ALL") .. ")")
        end
    elseif name == "hv_btn_add_cur_save" then
        local cw = getCurrentWorldSafe()
        if cw ~= "" and cw ~= "EXIT" then
            local lim = tonumber(st.input_save_lim) or c.default_save_limit or 20000
            table.insert(st.save_rows, { name = cw, door = "", save_type = st.input_save_type or "ALL", limit = lim, count = 0, status = "Ready" })
            HV.saveData()
            addLog("Save World aktif ditambah: " .. cw)
        end
    elseif name == "hv_btn_reset_save_status" then
        for _, r in ipairs(st.save_rows) do r.status = "Ready" end
        HV.saveData()
        addLog("Status semua save world di-reset.")
    elseif name == "hv_btn_clear_save" then
        st.save_rows = {}
        HV.saveData()
        addLog("Daftar save world dikosongkan.")
    elseif name == "hv_slider_drop_threshold" then
        local n = tonumber(val)
        if n and n >= 20 then c.drop_threshold = math.floor(n); HV.saveData() end

    -- EVENT TAB
    elseif name == "hv_input_ev_w" then
        st.input_ev_w = trimStr(val or "")
    elseif name == "hv_input_ev_d" then
        st.input_ev_d = trimStr(val or "")
    elseif name == "hv_input_ev_lim" then
        local n = tonumber(val)
        if n and n >= 0 then st.input_ev_lim = tostring(math.floor(n)) end
    elseif name == "hv_btn_add_ev" then
        local w = cleanWorldName(st.input_ev_w)
        if w ~= "" then
            local lim = tonumber(st.input_ev_lim) or c.default_ev_limit or 10000
            table.insert(st.event_rows, { name = w, door = cleanWorldName(st.input_ev_d), limit = lim, count = 0, status = "Ready" })
            st.input_ev_w = ""
            st.input_ev_d = ""
            HV.saveData()
            addLog("Event World ditambah: " .. w)
        end
    elseif name == "hv_btn_add_cur_ev" then
        local cw = getCurrentWorldSafe()
        if cw ~= "" and cw ~= "EXIT" then
            local lim = tonumber(st.input_ev_lim) or c.default_ev_limit or 10000
            table.insert(st.event_rows, { name = cw, door = "", limit = lim, count = 0, status = "Ready" })
            HV.saveData()
            addLog("Event World aktif ditambah: " .. cw)
        end
    elseif name == "hv_btn_reset_ev_status" then
        for _, r in ipairs(st.event_rows) do r.status = "Ready" end
        HV.saveData()
        addLog("Status semua event world di-reset.")
    elseif name == "hv_btn_clear_ev" then
        st.event_rows = {}
        HV.saveData()
        addLog("Daftar event world dikosongkan.")
    elseif name == "hv_input_event_ids" then
        c.event_ids_raw = trimStr(val or "")
        HV.saveData()
    elseif name == "hv_btn_preset_mooncake" then
        c.event_ids_raw = "1058,1094,1096,1098,1828"
        HV.saveData()
        addLog("Preset Mooncake 5 jenis diterapkan.")
    elseif name == "hv_slider_event_threshold" then
        local n = tonumber(val)
        if n and n >= 10 then c.event_threshold = math.floor(n); HV.saveData() end

    -- GEAR TAB
    elseif name == "hv_input_gear_world" then
        c.gear_world = trimStr(val or "")
        HV.saveData()
    elseif name == "hv_btn_add_cur_gear" then
        local cw = getCurrentWorldSafe()
        if cw ~= "" and cw ~= "EXIT" then
            c.gear_world = cw .. ":"
            HV.saveData()
            addLog("Gear World diset ke: " .. cw)
        end
    elseif name == "hv_toggle_magni_fuel" then
        c.auto_magni_fuel = (val == true)
        HV.saveData()
    elseif name == "hv_toggle_stop_no_fuel" then
        c.stop_if_no_fuel = (val == true)
        HV.saveData()
    elseif name == "hv_slider_fuel_target" then
        local n = tonumber(val)
        if n and n >= 10 then c.fuel_target_amt = math.floor(n); HV.saveData() end
    elseif name == "hv_input_gear_equip_ids" then
        c.gear_equip_ids = trimStr(val or "")
        HV.saveData()
    elseif name == "hv_btn_gear_preset_both" then
        c.gear_equip_ids = "6840, 1966"
        HV.saveData()
        addLog("Preset Gear: DCS + Harvester.")
    elseif name == "hv_btn_gear_preset_harv" then
        c.gear_equip_ids = "1966"
        HV.saveData()
        addLog("Preset Gear: Harvester Sorrows saja.")
    elseif name == "hv_btn_gear_preset_dcs" then
        c.gear_equip_ids = "6840"
        HV.saveData()
        addLog("Preset Gear: DCS saja.")

    -- SETTINGS TAB
    elseif name == "hv_toggle_ignore_gems" then
        c.ignore_gems = (val == true)
        HV.saveData()
    elseif name == "hv_toggle_ignore_take_drop" then
        c.ignore_take_drop = (val == true)
        HV.saveData()
    elseif name == "hv_toggle_auto_collect" then
        c.auto_collect = (val == true)
        HV.saveData()
    elseif name == "hv_toggle_take_floating" then
        c.take_floating = (val == true)
        HV.saveData()
    elseif name == "hv_toggle_mode_zigzag" then
        c.harvest_mode = (val == true) and "3zigzag" or "1by1"
        HV.saveData()
    elseif name == "hv_toggle_mode_teleport" then
        c.harvest_mode = (val == true) and "teleport" or "3zigzag"
        HV.saveData()
    elseif name == "hv_toggle_modfly" then
        c.use_modfly = (val == true)
        HV.saveData()
    elseif name == "hv_toggle_loop" then
        c.loop_enabled = (val == true)
        HV.saveData()
    elseif name == "hv_slider_harvest_delay" then
        local n = tonumber(val)
        if n and n >= 80 then c.harvest_delay = math.floor(n); HV.saveData() end
    elseif name == "hv_slider_step_delay" then
        local n = tonumber(val)
        if n and n >= 50 then c.step_delay = math.floor(n); HV.saveData() end
    elseif name == "hv_slider_warp_delay" then
        local n = tonumber(val)
        if n and n >= 1000 then c.warp_delay = math.floor(n); HV.saveData() end
    end
end
onValue = OnValue

function OnValue(a1, a2, a3)
    pcall(handleUIValue, a1, a2, a3)
end
onValue = OnValue
_G.OnValue = OnValue
_G.onValue = OnValue

-- Global hook setup
if setOnValue then
    local aliases = {
        "hv_btn_start", "hv_btn_stop", "hv_run_power", "hv_show_ui",
        "hv_manual_world_input", "hv_manual_door_input", "hv_manual_item_input",
        "hv_btn_add_farm", "hv_btn_add_cur_farm", "hv_btn_reset_status", "hv_btn_clear_farms",
        "hv_input_save_w", "hv_input_save_d", "hv_input_save_lim",
        "hv_btn_stype_all", "hv_btn_stype_block", "hv_btn_stype_seed",
        "hv_btn_add_save", "hv_btn_add_cur_save", "hv_btn_reset_save_status", "hv_btn_clear_save",
        "hv_slider_drop_threshold",
        "hv_input_ev_w", "hv_input_ev_d", "hv_input_ev_lim",
        "hv_btn_add_ev", "hv_btn_add_cur_ev", "hv_btn_reset_ev_status", "hv_btn_clear_ev",
        "hv_input_event_ids", "hv_btn_preset_mooncake", "hv_slider_event_threshold",
        "hv_input_gear_world", "hv_btn_add_cur_gear", "hv_toggle_magni_fuel", "hv_toggle_stop_no_fuel",
        "hv_slider_fuel_target", "hv_input_gear_equip_ids", "hv_btn_gear_preset_both", "hv_btn_gear_preset_harv", "hv_btn_gear_preset_dcs",
        "hv_toggle_ignore_gems", "hv_toggle_ignore_take_drop", "hv_toggle_auto_collect", "hv_toggle_take_floating",
        "hv_toggle_mode_zigzag", "hv_toggle_modfly", "hv_toggle_loop",
        "hv_slider_harvest_delay", "hv_slider_step_delay", "hv_slider_warp_delay",
    }
    for _, aliasName in ipairs(aliases) do
        pcall(setOnValue, aliasName, function(a1, a2, a3)
            if a2 == aliasName then
                OnValue(a1, a2, a3)
            elseif a1 == aliasName then
                OnValue(0, a1, a2)
            else
                OnValue(0, aliasName, a1)
            end
        end)
    end
end

-- Load persisted configuration & register Native Menu
HV.loadData()
registerNativeHarvestUI()

logMsg("`2BOREN HARVEST PRO v" .. HV.VERSION .. " SIAP!")
notifyMsg("BOREN HARVEST PRO Siap!")

if LogToConsole then
    pcall(LogToConsole, "`5[BOREN HARVEST] `2Buka menu Native GL `e'Boren Harvest' `wdi sidebar GrowLauncher.")
end
if sendNotification then
    pcall(sendNotification, "Boren Auto Harvest Siap! Buka menu Native GL.")
end

-- Mode Native GL: Menu utama menempel resmi di kategori "Boren Harvest Pro" GrowLauncher.
-- Dialog popup hanya dibuka manual jika user mengetik /hv atau /harvest di chat.

_G.HV = HV
return HV
