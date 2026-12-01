--[[
    Auto Buy By Boren - Auto Buy Pack & Anti-Retake World Drop (GrowLauncher Android/PC)
    Fitur:
    1. Pencarian pack langsung dari List Debug (tanpa buka/render Shop).
       Nama pack, nama debug (Pack ID), harga gems, dan seluruh ID item isi pack otomatis terisi.
    2. Mendukung Price (harga 1 pack) & How Many (target pack, 0 = sampai gems habis).
    3. Auto Buy langsung via packet (action|buy\nitem|<debug_name>\n) di World Save + Drop Anti-Take.
]]

-- ============================================================================
-- 1. SAFE HELPERS & JSON / PREFERENCES
-- ============================================================================
local function loadPrefsObj()
    if Preferences and Preferences.new then
        local ok, p = pcall(function() return Preferences:new("boren_buy_pack.json") end)
        if ok and p then return p end
    end
    local okReq, PrefMod = pcall(require, "Preferences")
    if okReq and PrefMod and PrefMod.new then
        local ok, p = pcall(function() return PrefMod:new("boren_buy_pack.json") end)
        if ok and p then return p end
    end
    return nil
end

local PREF_STORE = loadPrefsObj()

local function loadPref(key, defaultVal)
    if PREF_STORE and PREF_STORE.get then
        local ok, val = pcall(function() return PREF_STORE:get(key, defaultVal) end)
        if ok and val ~= nil then return val end
    end
    return defaultVal
end

local function savePrefs(cfg)
    if not (PREF_STORE and PREF_STORE.set) then return end
    for k, v in pairs(cfg) do
        local tv = type(v)
        if tv == "string" or tv == "number" or tv == "boolean" then
            pcall(function() PREF_STORE:set(k, v) end)
        end
    end
    if PREF_STORE.save then
        pcall(function() PREF_STORE:save() end)
    end
end

local function escapeJsonStr(s)
    s = tostring(s or "")
    s = s:gsub("\\", "\\\\"):gsub('"', '\\"'):gsub("\n", "\\n"):gsub("\r", "\\r"):gsub("\t", "\\t")
    return '"' .. s .. '"'
end

local function encodeJsonValue(v)
    local tv = type(v)
    if tv == "nil" then return "null"
    elseif tv == "boolean" then return v and "true" or "false"
    elseif tv == "number" then return tostring(v)
    elseif tv == "string" then return escapeJsonStr(v)
    elseif tv == "table" then
        local isArr = true
        local maxIdx = 0
        for k, _ in pairs(v) do
            if type(k) ~= "number" or k < 1 or math.floor(k) ~= k then
                isArr = false
                break
            end
            if k > maxIdx then maxIdx = k end
        end
        if isArr then
            local parts = {}
            for i = 1, maxIdx do
                table.insert(parts, encodeJsonValue(v[i]))
            end
            return "[" .. table.concat(parts, ",") .. "]"
        else
            local parts = {}
            for k, val in pairs(v) do
                table.insert(parts, escapeJsonStr(k) .. ":" .. encodeJsonValue(val))
            end
            return "{" .. table.concat(parts, ",") .. "}"
        end
    end
    return "null"
end

-- ============================================================================
-- 2. GITHUB PACK DATABASE + LOCAL CUSTOM PACKS & RUNTIME STATE
-- ============================================================================
local GITHUB_DEBUGPACK_URLS = {
    "https://raw.githubusercontent.com/rendhi69/data-_id_item/main/debugpack.txt",
    "https://cdn.jsdelivr.net/gh/rendhi69/data-_id_item@main/debugpack.txt",
    "https://raw.githubusercontent.com/rendhi69/data-_id_item/refs/heads/main/debugpack.txt",
    "https://fastly.jsdelivr.net/gh/rendhi69/data-_id_item@main/debugpack.txt",
}

local FALLBACK_MINIMAL_PACKS = [=[
World Lock:world_lock:2000:242
World Lock Pack:world_lock_10_pack:20000:242
Small Seed Pack:5seed:100:5706
]=]

local DEBUGPACK_CACHE_PATHS = {
    "debugpack.txt",
    "ScriptLua/debugpack.txt",
    "/storage/emulated/0/Download/debugpack.txt",
    "/storage/emulated/0/Android/media/launcher.powerkuy.growlauncher/ScriptLua/debugpack.txt",
    "/storage/emulated/0/Android/data/launcher.powerkuy.growlauncher/files/ScriptLua/debugpack.txt",
}

local CUSTOM_PACK_PATHS = {
    "boren_custom_packs.txt",
    "ScriptLua/boren_custom_packs.txt",
    "/storage/emulated/0/Download/boren_custom_packs.txt",
    "/storage/emulated/0/Android/media/launcher.powerkuy.growlauncher/ScriptLua/boren_custom_packs.txt",
    "/storage/emulated/0/Android/data/launcher.powerkuy.growlauncher/files/ScriptLua/boren_custom_packs.txt",
}

local PACK_CATALOG = {}
local PACK_BY_CODE = {}
local CUSTOM_PACKS = {}

local function trimStr(s)
    local res = tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")
    return res
end

local function sanitizeDialogText(s)
    local noCol = tostring(s or ""):gsub("`.", "")
    local res = trimStr(noCol):gsub("[|\r\n]+", " ")
    return res
end

local function readLocalFileAny(paths)
    if not (io and io.open) then return nil, nil end
    for _, p in ipairs(paths) do
        local ok, f = pcall(io.open, p, "r")
        if ok and f then
            local okR, content = pcall(function() return f:read("*a") end)
            pcall(function() f:close() end)
            if okR and type(content) == "string" and trimStr(content) ~= "" then
                return content, p
            end
        end
    end
    return nil, nil
end

local function writeLocalFileAny(paths, content)
    if not (io and io.open) then return false, nil end
    for _, p in ipairs(paths) do
        local ok, f = pcall(io.open, p, "w")
        if ok and f then
            local okW = pcall(function() f:write(tostring(content or "")) end)
            pcall(function() f:close() end)
            if okW then return true, p end
        end
    end
    return false, nil
end

local function parsePackLineSmart(rawLine, isCustom)
    local ln = trimStr(rawLine)
    if ln == "" or ln:sub(1, 2) == "--" or ln:sub(1, 1) == "#" or ln == "]]" or ln:find("^packs%s*=") then
        return nil
    end

    local parts = {}
    local startIdx = 1
    while true do
        local pos = ln:find(":", startIdx, true)
        if not pos then
            table.insert(parts, trimStr(ln:sub(startIdx)))
            break
        end
        table.insert(parts, trimStr(ln:sub(startIdx, pos - 1)))
        startIdx = pos + 1
    end

    local title, code, priceNum, idsStr = "", "", 0, ""

    if #parts >= 4 then
        -- Format Standar 4 kolom: Nama:DebugCode:Harga:ID1,ID2
        title    = parts[1]
        code     = parts[2]
        priceNum = tonumber((parts[3]:gsub("[,%s]", ""))) or 0
        idsStr   = table.concat(parts, ",", 4)
    elseif #parts == 3 then
        -- Format 3 kolom: Nama:DebugCode:ID1,ID2
        title  = parts[1]
        code   = parts[2]
        idsStr = parts[3]
    elseif #parts == 2 then
        -- Format Ringkas 2 kolom: debug_pack:id_pack
        code   = parts[1]
        title  = parts[1]
        idsStr = parts[2]
    elseif #parts == 1 and parts[1] ~= "" then
        code   = parts[1]
        title  = parts[1]
    end

    code  = trimStr(code)
    title = trimStr(title)
    if title == "" then title = code end
    if code == "" then return nil end

    local cleanIds = {}
    local seenId = {}
    for tok in tostring(idsStr or ""):gmatch("[^,%s;]+") do
        local n = tonumber(tok)
        if n and n > 0 then
            local fn = math.floor(n)
            if not seenId[fn] then
                seenId[fn] = true
                table.insert(cleanIds, tostring(fn))
            end
        end
    end

    return {
        title     = title,
        code      = code,
        price     = math.max(0, math.floor(tonumber(priceNum) or 0)),
        ids       = table.concat(cleanIds, ","),
        is_custom = (isCustom == true),
    }
end

local function upsertPackEntry(entry, putAtFront)
    if not entry or trimStr(entry.code) == "" then return end
    local key = entry.code:lower()
    local existingIdx = PACK_BY_CODE[key]
    if existingIdx and PACK_CATALOG[existingIdx] then
        -- Pertahankan is_custom jika memang custom
        if PACK_CATALOG[existingIdx].is_custom and (not entry.is_custom) then
            return
        end
        PACK_CATALOG[existingIdx] = entry
    elseif putAtFront then
        table.insert(PACK_CATALOG, 1, entry)
        -- Rebuild index map
        PACK_BY_CODE = {}
        for i, item in ipairs(PACK_CATALOG) do
            PACK_BY_CODE[item.code:lower()] = i
        end
    else
        table.insert(PACK_CATALOG, entry)
        PACK_BY_CODE[key] = #PACK_CATALOG
    end
end

local function loadPacksIntoCatalog(rawText, isCustom)
    local count = 0
    for line in tostring(rawText or ""):gmatch("[^\r\n]+") do
        local entry = parsePackLineSmart(line, isCustom)
        if entry then
            upsertPackEntry(entry, isCustom == true)
            count = count + 1
        end
    end
    return count
end

local function serializeCustomPacks()
    local lines = {
        "-- Boren Custom Packs (Format: Nama:DebugCode:HargaGems:ID1,ID2)"
    }
    for _, cp in ipairs(CUSTOM_PACKS) do
        table.insert(lines, string.format("%s:%s:%d:%s",
            sanitizeDialogText(cp.title),
            sanitizeDialogText(cp.code),
            math.floor(tonumber(cp.price) or 0),
            tostring(cp.ids or "")
        ))
    end
    return table.concat(lines, "\n") .. "\n"
end

local function saveCustomPacksToLocal()
    local serialized = serializeCustomPacks()
    local okW, savedPath = writeLocalFileAny(CUSTOM_PACK_PATHS, serialized)
    if PREF_STORE and PREF_STORE.set then
        pcall(function() PREF_STORE:set("custom_packs_raw", serialized) end)
        if PREF_STORE.save then pcall(function() PREF_STORE:save() end) end
    end
    return okW, savedPath
end

local function loadCustomPacksFromLocal()
    CUSTOM_PACKS = {}
    local rawTxt = readLocalFileAny(CUSTOM_PACK_PATHS)
    if (not rawTxt or trimStr(rawTxt) == "") then
        rawTxt = tostring(loadPref("custom_packs_raw", "") or "")
    end
    local loaded = 0
    local seenCustom = {}
    for line in tostring(rawTxt or ""):gmatch("[^\r\n]+") do
        local entry = parsePackLineSmart(line, true)
        if entry and not seenCustom[entry.code:lower()] then
            seenCustom[entry.code:lower()] = true
            table.insert(CUSTOM_PACKS, entry)
            upsertPackEntry(entry, true)
            loaded = loaded + 1
        end
    end
    return loaded
end

local function fetchDebugPacksFromGitHub()
    local fetcher = fetch or (http and http.get) or (client and client.fetch) or (growtopia and growtopia.fetch)
    if not fetcher then return nil, "Fetcher tidak tersedia" end
    local stamp = tostring(os and os.time and os.time() or 1)
    for _, baseUrl in ipairs(GITHUB_DEBUGPACK_URLS) do
        local url = baseUrl .. "?v=" .. stamp
        local okF, res = pcall(fetcher, url)
        if okF and res then
            local body = nil
            if type(res) == "string" then body = res
            elseif type(res) == "table" and res.body then body = res.body end
            if body and #body > 80 and (not body:match("^404")) and (not body:match("^<!DOCTYPE")) and body:find(":", 1, true) then
                return body, baseUrl
            end
        end
    end
    return nil, "Gagal fetch dari GitHub"
end

local function reloadAllPackSources(allowNetwork)
    PACK_CATALOG = {}
    PACK_BY_CODE = {}

    local sourceTag = "GitHub"
    local ghRaw, ghSrc = nil, nil
    if allowNetwork then
        ghRaw, ghSrc = fetchDebugPacksFromGitHub()
    end

    if ghRaw then
        loadPacksIntoCatalog(ghRaw, false)
        writeLocalFileAny(DEBUGPACK_CACHE_PATHS, ghRaw)
        sourceTag = "GitHub (data-_id_item)"
    else
        local cacheRaw = readLocalFileAny(DEBUGPACK_CACHE_PATHS)
        if cacheRaw then
            loadPacksIntoCatalog(cacheRaw, false)
            sourceTag = "Cache Lokal"
        else
            loadPacksIntoCatalog(FALLBACK_MINIMAL_PACKS, false)
            sourceTag = "Minimal Offline"
        end
    end

    -- Muat custom pack milik user agar selalu berada di daftar teratas & prioritas
    local cCount = loadCustomPacksFromLocal()
    return #PACK_CATALOG, cCount, sourceTag
end

-- Muat database pack (GitHub + Custom Pack Lokal)
local initialTotalPacks, initialCustomCount, initialPackSrc = reloadAllPackSources(true)

local CFG = {
    pack_name           = tostring(loadPref("pack_name", "world_lock") or "world_lock"),
    pack_item_ids_text  = tostring(loadPref("pack_item_ids_text", "242") or "242"),
    pack_price          = tonumber(loadPref("pack_price", 2000)) or 2000,
    target_packs        = tonumber(loadPref("target_packs", 0)) or 0,

    drop_world          = tostring(loadPref("drop_world", "") or ""),
    drop_door           = tostring(loadPref("drop_door", "") or ""),

    drop_anchor_x       = tonumber(loadPref("drop_anchor_x", 0)) or 0,
    drop_anchor_y       = tonumber(loadPref("drop_anchor_y", 0)) or 0,
    drop_threshold      = tonumber(loadPref("drop_threshold", 200)) or 200,
    max_stacks_per_tile = tonumber(loadPref("max_stacks_per_tile", 18)) or 18,

    use_gl_drop         = (loadPref("use_gl_drop", true) ~= false),
    auto_drop           = (loadPref("auto_drop", true) ~= false),
    anti_retake         = (loadPref("anti_retake", true) ~= false),
    auto_learn_items    = (loadPref("auto_learn_items", true) ~= false),
    shop_search         = tostring(loadPref("shop_search", "") or ""),

    -- Buffer Form Add Custom Pack
    custom_quick_buf    = "",
    custom_title_buf    = "",
    custom_code_buf     = "",
    custom_ids_buf      = "",
    custom_price_buf    = "0",

    delay_buy           = tonumber(loadPref("delay_buy", 1000)) or 1000,
    delay_drop          = tonumber(loadPref("delay_drop", 350)) or 350,
    delay_warp          = tonumber(loadPref("delay_warp", 4500)) or 4500,
}

local STATE = {
    running              = false,
    step                 = "SIAP",
    detail               = string.format("Sumber: %s (%d pack + %d custom lokal) siap!", initialPackSrc, initialTotalPacks, initialCustomCount),
    packs_bought         = 0,
    items_dropped        = 0,
    full_drop_tiles      = {},
    backpack_full_flag   = false,
    no_gems_flag         = false,
    unknown_pack_flag    = false,
    pending_drop_id      = nil,
    pending_drop_amt     = nil,
    hooks_installed      = false,
    saved_ac_toggle      = nil,
    saved_anti_toggle    = nil,
    last_dialog_items    = {},
    dialog_page          = 1,
    anti_take_active     = false,
    last_store_msg       = "",
    buy_server_confirmed = false,
    in_coroutine         = false,
    ignore_power_event   = false,
    user_edited_price    = false,
    user_set_target      = false,
    last_seen_search_gl  = nil,
    buying_now           = false,
    suppress_store_until = 0,
    logged_store_block   = false,
    pack_source_label    = initialPackSrc,
}

local function notifyUser(msg)
    msg = tostring(msg or "")
    if growtopia and growtopia.notify then
        pcall(growtopia.notify, msg)
    elseif sendNotification then
        pcall(sendNotification, msg)
    end
end

local function logMsg(msg)
    msg = "[Auto Buy By Boren] " .. tostring(msg or "")
    if LogToConsole then
        pcall(LogToConsole, msg)
    elseif log then
        pcall(log, msg)
    end
end

local function safeSleep(ms)
    local waitMs = math.max(0, tonumber(ms) or 0)
    if waitMs == 0 then return end
    if STATE.in_coroutine and CSleep then
        pcall(CSleep, waitMs)
    elseif sleep then
        pcall(sleep, waitMs)
    elseif CSleep then
        pcall(CSleep, waitMs)
    end
end

local function runInCoroutineSafe(fn)
    local wrapped = function()
        STATE.in_coroutine = true
        local ok, err = pcall(fn)
        STATE.in_coroutine = false
        if not ok then
            logMsg("Coroutine Error: " .. tostring(err))
        end
    end
    if runCoroutine then
        local okC, errC = pcall(runCoroutine, wrapped)
        if not okC then
            STATE.in_coroutine = false
            logMsg("Gagal runCoroutine: " .. tostring(errC))
            wrapped()
        end
    else
        wrapped()
    end
end

local updateStatusList
local updateCustomPackList

local function setStatus(step, detail)
    STATE.step = tostring(step or "Berjalan")
    STATE.detail = tostring(detail or "")
    logMsg(STATE.step .. " - " .. STATE.detail)
    if updateStatusList then
        pcall(updateStatusList)
    end
end

updateStatusList = function()
    if not editValue then return end
    local gemStr = "-"
    if getGems then
        local okG, g = pcall(getGems)
        if okG and g then gemStr = tostring(g) end
    end
    local runLabel = STATE.running and ("BERJALAN: " .. STATE.step) or ("BERHENTI (" .. STATE.step .. ")")
    local targetTxt = (CFG.target_packs > 0) and (tostring(STATE.packs_bought) .. "/" .. tostring(CFG.target_packs)) or (tostring(STATE.packs_bought) .. " (Habis)")
    local rows = {
        { runLabel, STATE.detail },
        { "How Many: " .. targetTxt .. " | Price: " .. tostring(CFG.pack_price), "Gems: " .. gemStr .. " | Drop: " .. tostring(STATE.items_dropped) },
    }
    pcall(editValue, "bp_status_list", encodeJsonValue(rows))
end

updateCustomPackList = function()
    if not editValue then return end
    local rows = {}
    if #CUSTOM_PACKS == 0 then
        table.insert(rows, { "(Belum ada Custom Pack lokal)", "Gunakan form di atas untuk tambah pack baru" })
    else
        for i, cp in ipairs(CUSTOM_PACKS) do
            local pTxt = (cp.price > 0) and (tostring(cp.price) .. "g") or "0g"
            local idTxt = (cp.ids ~= "") and cp.ids or "Auto-Learn"
            table.insert(rows, { string.format("%d. %s", i, sanitizeDialogText(cp.title)), string.format("Buy: %s | ID: %s | %s", cp.code, idTxt, pTxt) })
        end
    end
    pcall(editValue, "bp_custom_list", encodeJsonValue(rows))
end

-- ============================================================================
-- 3. PARSERS & WORLD / INVENTORY HELPERS
-- ============================================================================
local function parseWorldAndDoor(rawWorld, rawDoor)
    local w = trimStr(rawWorld)
    local d = trimStr(rawDoor)
    if w:find("|", 1, true) then
        local wn, wd = w:match("^([^|]+)|(.*)$")
        w = trimStr(wn)
        if trimStr(wd) ~= "" then d = trimStr(wd) end
    elseif w:find(":", 1, true) then
        local wn, wd = w:match("^([^:]+):(.*)$")
        w = trimStr(wn)
        if trimStr(wd) ~= "" then d = trimStr(wd) end
    end
    return w:upper(), d
end

local function parsePackItemIDs(rawText)
    local ids = {}
    local seen = {}
    for token in tostring(rawText or ""):gmatch("[^,\r\n;%s]+") do
        local subId = tonumber(token)
        if subId and subId > 0 then
            subId = math.floor(subId)
            if not seen[subId] then
                seen[subId] = true
                table.insert(ids, subId)
            end
        elseif trimStr(token):lower() ~= "nul" and trimStr(token):lower() ~= "null" then
            if findItemID then
                local ok, id = pcall(findItemID, trimStr(token))
                if ok and tonumber(id) and tonumber(id) > 0 then
                    local fid = math.floor(tonumber(id))
                    if not seen[fid] then
                        seen[fid] = true
                        table.insert(ids, fid)
                    end
                end
            end
        end
    end
    return ids
end

local function getItemNameSafe(itemID)
    if getItemInfoByID then
        local ok, info = pcall(getItemInfoByID, itemID)
        if ok and info and info.name and info.name ~= "" then
            return tostring(info.name)
        end
    end
    if growtopia and growtopia.getItemName then
        local ok, nm = pcall(growtopia.getItemName, itemID)
        if ok and nm and nm ~= "" then
            return tostring(nm)
        end
    end
    return "ID " .. tostring(itemID)
end

local function getCurrentWorldSafe()
    if getCurrentWorldName then
        local ok, w = pcall(getCurrentWorldName)
        if ok and type(w) == "string" and w ~= "" then return w:upper() end
    end
    if getWorld then
        local ok, w = pcall(getWorld)
        if ok and w and w.name then return tostring(w.name):upper() end
    end
    return ""
end

local function isOnlineInWorld()
    if getLocal then
        local ok, p = pcall(getLocal)
        if not ok or not p then return false end
    end
    local w = getCurrentWorldSafe()
    return (w ~= "" and w ~= "EXIT")
end

local function getPlayerTilePos()
    if not getLocal then return nil, nil end
    local ok, p = pcall(getLocal)
    if not ok or not p then return nil, nil end
    local px = p.posX or (p.pos and p.pos.x)
    local py = p.posY or (p.pos and p.pos.y)
    if not px or not py then return nil, nil end
    return math.floor((px + 10) / 32), math.floor((py + 10) / 32)
end

local function snapshotInventory()
    local snap = {}
    if getInventory then
        local ok, inv = pcall(getInventory)
        if ok and type(inv) == "table" then
            for _, item in pairs(inv) do
                local id = tonumber(item.id or item.itemID or item.itemid)
                local amt = tonumber(item.amount or item.count) or 0
                if id and id > 0 and id ~= 112 and amt > 0 then
                    snap[id] = (snap[id] or 0) + amt
                end
            end
        end
    end
    return snap
end

local function getInvCount(itemID)
    if growtopia and growtopia.checkInventoryCount then
        local ok, cnt = pcall(growtopia.checkInventoryCount, itemID)
        if ok and type(cnt) == "number" then
            return cnt
        end
    end
    if getInventory then
        local ok, inv = pcall(getInventory)
        if ok and type(inv) == "table" then
            for _, item in pairs(inv) do
                if (item.id or item.itemID or item.itemid) == itemID then
                    return tonumber(item.amount or item.count) or 0
                end
            end
        end
    end
    return 0
end

local function hasAnyTrackedItem(itemIDs)
    if getInventory then
        local snap = snapshotInventory()
        for _, id in ipairs(itemIDs) do
            if (snap[id] or 0) > 0 then return true end
        end
        return false
    end
    for _, id in ipairs(itemIDs) do
        if getInvCount(id) > 0 then return true end
    end
    return false
end

local function hasReachedDropThreshold(itemIDs, overrideThresh)
    local thresh = overrideThresh or math.max(1, math.min(200, tonumber(CFG.drop_threshold) or 200))
    if getInventory then
        local snap = snapshotInventory()
        for _, id in ipairs(itemIDs) do
            if (snap[id] or 0) >= thresh then return true, id end
        end
        return false, nil
    end
    for _, id in ipairs(itemIDs) do
        if getInvCount(id) >= thresh then return true, id end
    end
    return false, nil
end

local function readGLRawString(alias)
    if getValue then
        local sawEmpty = false
        for _, vt in ipairs({ 2, 5, 1 }) do
            local ok, v = pcall(getValue, vt, alias)
            if ok and v ~= nil then
                local s = trimStr(tostring(v))
                if s ~= "" then return s end
                sawEmpty = true
            end
        end
        if sawEmpty then return "" end
    end
    return nil
end

local function readGLString(alias, fallback)
    local s = readGLRawString(alias)
    if s ~= nil and s ~= "" then return s end
    return fallback
end

local function readGLInt(alias)
    if getValue then
        for _, vt in ipairs({ 1, 2, 5 }) do
            local ok, v = pcall(getValue, vt, alias)
            if ok and v ~= nil then
                local cleaned = trimStr(tostring(v)):gsub("[,%s]", "")
                local n = tonumber(cleaned)
                if n then return math.floor(n) end
            end
        end
    end
    return nil
end

local function readGLBool(alias, fallback)
    if getValue then
        local ok, v = pcall(getValue, 0, alias)
        if ok and type(v) == "boolean" then return v end
    end
    return fallback
end

local function syncInputsFromGL()
    local pName = readGLString("bp_pack_name", "")
    if pName ~= "" then CFG.pack_name = trimStr(pName) end

    local iIds = readGLString("bp_item_ids", "")
    if iIds ~= "" then CFG.pack_item_ids_text = trimStr(iIds) end

    local pPrice = readGLInt("bp_pack_price")
    if pPrice and (pPrice > 0 or not STATE.user_edited_price) and pPrice >= 0 then
        CFG.pack_price = pPrice
    end

    local tPacks = readGLInt("bp_target_packs")
    if tPacks and (tPacks > 0 or not STATE.user_set_target) and tPacks >= 0 then
        CFG.target_packs = tPacks
    end

    local dWorld = readGLString("bp_drop_world", "")
    if dWorld ~= "" then CFG.drop_world = trimStr(dWorld):upper() end

    local dDoor = readGLString("bp_drop_door", "")
    if dDoor ~= "" then CFG.drop_door = trimStr(dDoor) end

    local dThresh = readGLInt("bp_drop_thresh")
    if dThresh and dThresh >= 1 then CFG.drop_threshold = math.min(200, dThresh) end

    CFG.use_gl_drop = readGLBool("bp_use_gl_drop", CFG.use_gl_drop)
    CFG.auto_drop   = readGLBool("bp_auto_drop", CFG.auto_drop)
    CFG.anti_retake = readGLBool("bp_anti_retake", CFG.anti_retake)
    CFG.auto_learn_items = readGLBool("bp_auto_learn", CFG.auto_learn_items)
end

local function learnNewPackItems(beforeInv, itemIDs)
    if not beforeInv then return false end
    local afterInv = snapshotInventory()
    local seen = {}
    for _, id in ipairs(itemIDs) do
        seen[id] = true
    end
    local addedAny = false
    for id, afterAmt in pairs(afterInv) do
        local prevAmt = beforeInv[id] or 0
        if afterAmt > prevAmt and (not seen[id]) then
            seen[id] = true
            table.insert(itemIDs, id)
            addedAny = true
            logMsg(string.format("Auto-Deteksi Isi Pack: +%s (ID %d)", getItemNameSafe(id), id))
        end
    end
    if addedAny then
        local strs = {}
        for _, id in ipairs(itemIDs) do
            table.insert(strs, tostring(id))
        end
        CFG.pack_item_ids_text = table.concat(strs, ", ")
        if editValue then pcall(editValue, "bp_item_ids", CFG.pack_item_ids_text) end
        savePrefs(CFG)
    end
    return addedAny
end

-- ============================================================================
-- 4. SEARCH & SELECT PACK DARI DEBUG LIST (TANPA RENDER SHOP)
-- ============================================================================
local function scorePackMatch(entry, q, words, isNumericQ)
    local titleL = entry.title:lower()
    local codeL = entry.code:lower()
    if q == "" then return 100 end

    -- 1. Cocok persis (exact match)
    if codeL == q or titleL == q then return 1000 end
    -- 2. Diawali query (prefix match)
    if titleL:sub(1, #q) == q or codeL:sub(1, #q) == q then return 800 end
    -- 3. Awal kata cocok (word boundary match)
    if (" " .. titleL):find(" " .. q, 1, true) or ("_" .. codeL):find("_" .. q, 1, true) then
        return 600
    end
    -- 4. Substring di judul atau kode debug
    if titleL:find(q, 1, true) or codeL:find(q, 1, true) then
        return 450
    end
    -- 5. Multi-kata (semua kata ada di judul atau kode debug, tidak tembus ke ratusan ID acak)
    if #words > 1 then
        local textHay = titleL .. " " .. codeL
        local allOk = true
        for _, w in ipairs(words) do
            if not textHay:find(w, 1, true) then
                allOk = false
                break
            end
        end
        if allOk then return 350 end
    end
    -- 6. Khusus query angka murni: cocokkan persis per token ID item (mis. "242", "5706")
    if isNumericQ then
        local idsHay = "," .. tostring(entry.ids or "") .. ","
        if idsHay:find("," .. q .. ",", 1, true) then
            return 200
        end
    end
    return nil
end

local function buildFilteredPackList(queryStr)
    local q = trimStr(queryStr):lower()
    local words = {}
    if q ~= "" then
        for w in q:gmatch("%S+") do
            table.insert(words, w)
        end
    end
    local isNumericQ = (q ~= "" and q:match("^%d+$") ~= nil)

    local scored = {}
    for origIdx, item in ipairs(PACK_CATALOG) do
        local sc = scorePackMatch(item, q, words, isNumericQ)
        if sc then
            table.insert(scored, { item = item, score = sc, origIdx = origIdx })
        end
    end

    if q ~= "" then
        table.sort(scored, function(a, b)
            if a.score ~= b.score then return a.score > b.score end
            if #a.item.title ~= #b.item.title then return #a.item.title < #b.item.title end
            return a.origIdx < b.origIdx
        end)
    end

    local list = {}
    for _, s in ipairs(scored) do
        table.insert(list, s.item)
    end
    return list
end

local function updatePackResultsList()
    if not editValue then return end
    local q = trimStr(CFG.shop_search)
    local items = buildFilteredPackList(q)
    local rows = {}
    if q == "" then
        table.insert(rows, { string.format("Ketik nama di 'Cari Pack' (%d pack siap)", #PACK_CATALOG), "Atau pilih langsung dari kategori 'Pilih Pack' di bawah" })
        local limit = math.min(10, #items)
        for i = 1, limit do
            local it = items[i]
            local priceTxt = (tonumber(it.price) or 0) > 0 and (tostring(it.price) .. "g") or "Store"
            table.insert(rows, { string.format("%d. %s", i, sanitizeDialogText(it.title)), sanitizeDialogText(it.code) .. " | " .. priceTxt })
        end
    else
        local limit = math.min(25, #items)
        for i = 1, limit do
            local it = items[i]
            local priceTxt = (tonumber(it.price) or 0) > 0 and (tostring(it.price) .. " Gems") or "Store"
            table.insert(rows, { string.format("%d. %s", i, sanitizeDialogText(it.title)), "Kode: " .. sanitizeDialogText(it.code) .. " | " .. priceTxt })
        end
        if #rows == 0 then
            table.insert(rows, { "Tidak ada pack cocok: " .. q, "Coba kata lain mis: seed / surg / lock" })
        end
    end
    pcall(editValue, "bp_shop_results_list", encodeJsonValue(rows))
    return items
end

local function applySelectedPack(entry)
    if not entry then return end
    CFG.pack_name = entry.code
    if entry.is_custom or (tonumber(entry.price) or 0) > 0 then
        CFG.pack_price = math.max(0, math.floor(tonumber(entry.price) or 0))
        STATE.user_edited_price = false
        if editValue then pcall(editValue, "bp_pack_price", tostring(CFG.pack_price)) end
    end

    CFG.pack_item_ids_text = trimStr(entry.ids or "")
    CFG.auto_learn_items = true
    if editToggle then pcall(editToggle, "bp_auto_learn", true) end

    if editValue then
        pcall(editValue, "bp_pack_name", CFG.pack_name)
        pcall(editValue, "bp_item_ids", CFG.pack_item_ids_text)
    end
    savePrefs(CFG)

    local idInfo = (CFG.pack_item_ids_text ~= "") and "ID Otomatis Siap" or "Auto-Deteksi Saat Beli"
    local infoMsg = string.format("Dipilih: %s (%s) | %d Gems | %s",
        entry.title, entry.code, tonumber(entry.price) or 0, idInfo)
    setStatus("Pack Siap", infoMsg)
    notifyUser(infoMsg)
end

local function findBestPackMatch(rawInput)
    local q = trimStr(rawInput):lower()
    if q == "" then return nil end

    local idxNum = tonumber(q)
    if idxNum and idxNum >= 1 and math.floor(idxNum) == idxNum then
        local curFiltered = buildFilteredPackList(CFG.shop_search)
        if curFiltered[idxNum] then return curFiltered[idxNum] end
    end

    for _, it in ipairs(PACK_CATALOG) do
        if it.code:lower() == q then return it end
    end
    for _, it in ipairs(PACK_CATALOG) do
        if it.title:lower() == q then return it end
    end
    local filtered = buildFilteredPackList(rawInput)
    return filtered[1]
end

local function openPackPickerDialog(queryStr, pageOverride)
    if queryStr ~= nil then
        CFG.shop_search = trimStr(queryStr)
        savePrefs(CFG)
    end
    local items = buildFilteredPackList(CFG.shop_search)
    STATE.last_dialog_items = items

    local perPage = 15
    local totalPages = math.max(1, math.ceil(#items / perPage))
    local page = tonumber(pageOverride) or 1
    if page < 1 then page = 1 end
    if page > totalPages then page = totalPages end
    STATE.dialog_page = page

    if growtopia and growtopia.sendDialog then
        local lines = {
            "set_default_color|`o",
            "add_label_with_icon|big|`wAuto Buy By Boren - Cari Pack``|left|112|",
            string.format("add_textbox|`oList Debug: `2%d`o pack | Ditemukan: `2%d`o | Hal `w%d/%d`o.|left|", #PACK_CATALOG, #items, page, totalPages),
            "add_spacer|small|",
            string.format("add_text_input|shop_q|Cari Nama Pack:|%s|32|", sanitizeDialogText(CFG.shop_search or "")),
            "add_button|shop_search|`2Cari|noflags|0|0|",
            "add_button|shop_clear_q|`9Tampilkan Semua|noflags|0|0|",
            "add_spacer|small|",
        }
        if #items == 0 then
            table.insert(lines, "add_textbox|`4Tidak ada pack cocok dengan kata pencarianmu.|left|")
        else
            local startIdx = (page - 1) * perPage + 1
            local endIdx = math.min(#items, startIdx + perPage - 1)
            for i = startIdx, endIdx do
                local it = items[i]
                local priceTxt = (tonumber(it.price) or 0) > 0 and (tostring(it.price) .. " Gems") or "Gratis/Store"
                table.insert(lines, string.format("add_button|shop_pick_%d|`w%s (`5%s`w) [`2%s`w]|noflags|0|0|", i, sanitizeDialogText(it.title), priceTxt, sanitizeDialogText(it.code)))
            end
            if totalPages > 1 then
                if page > 1 then
                    table.insert(lines, "add_button|shop_page_prev|`6<< Sebelumnya|noflags|0|0|")
                end
                if page < totalPages then
                    table.insert(lines, "add_button|shop_page_next|`6Berikutnya >>|noflags|0|0|")
                end
            end
        end
        table.insert(lines, "end_dialog|boren_shop_browser|Tutup||")
        pcall(growtopia.sendDialog, table.concat(lines, "\n"))
        return true
    end
    return false
end

-- ============================================================================
-- 5. ANTI-RETAKE COLLECT GUARD & WARP
-- ============================================================================
local function applyDropCollectGuard(activeNow)
    if not CFG.anti_retake then
        STATE.anti_take_active = false
        return
    end
    local enable = (activeNow == true)
    STATE.anti_take_active = enable
    if enable then
        if STATE.saved_ac_toggle == nil then
            STATE.saved_ac_toggle = readGLBool("Auto Collect", false)
            STATE.saved_anti_toggle = readGLBool("Anti Collect", false)
        end
        if editToggle then
            pcall(editToggle, "Auto Collect", false)
            pcall(editToggle, "AutoCollect", false)
            pcall(editToggle, "Anti Collect", true)
            pcall(editToggle, "Anti-Collect", true)
            pcall(editToggle, "AntiCollect", true)
        end
        if editValue then
            pcall(editValue, "Auto Collect", false)
            pcall(editValue, "AutoCollect", false)
            pcall(editValue, "Anti Collect", true)
            pcall(editValue, "Anti-Collect", true)
            pcall(editValue, "AntiCollect", true)
        end
        if bot then
            pcall(function()
                if bot.auto_collect ~= nil then bot.auto_collect = false end
                if bot.collect ~= nil then bot.collect = false end
                if bot.anti_collect ~= nil then bot.anti_collect = true end
            end)
        end
    else
        if editToggle then
            if STATE.saved_ac_toggle ~= nil then
                pcall(editToggle, "Auto Collect", STATE.saved_ac_toggle)
            end
            if STATE.saved_anti_toggle ~= nil then
                pcall(editToggle, "Anti Collect", STATE.saved_anti_toggle)
            end
        end
        if editValue then
            if STATE.saved_ac_toggle ~= nil then
                pcall(editValue, "Auto Collect", STATE.saved_ac_toggle)
            end
            if STATE.saved_anti_toggle ~= nil then
                pcall(editValue, "Anti Collect", STATE.saved_anti_toggle)
            end
        end
        if bot then
            pcall(function()
                if STATE.saved_ac_toggle ~= nil and bot.auto_collect ~= nil then bot.auto_collect = STATE.saved_ac_toggle end
                if STATE.saved_anti_toggle ~= nil and bot.anti_collect ~= nil then bot.anti_collect = STATE.saved_anti_toggle end
            end)
        end
        STATE.saved_ac_toggle = nil
        STATE.saved_anti_toggle = nil
    end
end

local function warpToWorld(worldName, doorID, forceRewarp)
    worldName = trimStr(worldName):upper()
    doorID = trimStr(doorID)
    if worldName == "" then return false end

    local curW = getCurrentWorldSafe()
    local alreadyHere = (curW == worldName)
    local targetStr = (doorID ~= "") and (worldName .. "|" .. doorID) or worldName
    if alreadyHere and doorID == "" and (not forceRewarp) then
        return true
    end

    local startX, startY = getPlayerTilePos()
    setStatus("Warp World", (doorID ~= "") and ("Menuju " .. worldName .. ":" .. doorID) or ("Menuju " .. worldName))
    if sendPacket then
        pcall(sendPacket, 3, "action|join_request\nname|" .. targetStr .. "\ninvitedWorld|0\n")
    elseif growtopia and growtopia.warpTo then
        pcall(growtopia.warpTo, worldName)
    end

    local maxWait = math.max(2500, tonumber(CFG.delay_warp) or 4500)
    local elapsed = 0
    while STATE.running and elapsed < maxWait do
        safeSleep(250)
        elapsed = elapsed + 250
        if getCurrentWorldSafe() == worldName then
            if (not alreadyHere) or doorID == "" then
                safeSleep(650)
                return true
            end
            local npx, npy = getPlayerTilePos()
            if (startX and npx and (npx ~= startX or npy ~= startY)) or elapsed >= 1000 then
                safeSleep(450)
                return true
            end
        end
    end
    return (getCurrentWorldSafe() == worldName)
end

-- ============================================================================
-- 6. HOOKS (BUY CONFIRMATION / DROP DIALOG / ANTI-TAKE TYPE 11)
-- ============================================================================
local function extractVariantString(val)
    if val == nil then return "" end
    local tv = type(val)
    if tv == "string" or tv == "number" or tv == "boolean" then
        return tostring(val)
    end
    local res = nil
    pcall(function()
        if val.getString then
            res = val:getString()
        elseif val.str then
            res = val.str
        elseif val.text then
            res = val.text
        end
    end)
    if res ~= nil then return tostring(res) end
    local okStr, s = pcall(tostring, val)
    return okStr and s or ""
end

local function extractVariantFields(var)
    if var == nil then return "", "" end
    local raw1, raw2, raw3
    pcall(function() raw1 = var.v1 end)
    pcall(function() raw2 = var.v2 end)
    pcall(function() raw3 = var.v3 end)
    if raw1 == nil then
        pcall(function() raw1 = var[1] or var[0] end)
    end
    if raw2 == nil then
        pcall(function()
            if var[0] ~= nil and var[1] ~= nil then
                raw2 = var[1]
            else
                raw2 = var[2]
            end
        end)
    end
    if raw1 == nil then
        pcall(function()
            if var.get then
                raw1 = var:get(0)
                raw2 = var:get(1)
                raw3 = var:get(2)
            end
        end)
    end
    return extractVariantString(raw1), extractVariantString(raw2), extractVariantString(raw3)
end

local function getClockSec()
    if os and os.clock then
        local ok, c = pcall(os.clock)
        if ok and type(c) == "number" then return c end
    end
    return 0
end

local function shouldSuppressStoreUI()
    if STATE.running then return true end
    local now = getClockSec()
    return now > 0 and STATE.suppress_store_until > now
end

local function onVariantHook(var, pkt)
    if var == nil then return false end
    local v1, v2, v3 = extractVariantFields(var)
    if v1 == "" then return false end
    local v1Low = v1:lower()
    local payload = (v2 ~= "" and v2) or (v3 ~= "" and v3) or ""
    local low = payload:lower()

    if v1Low == "onstorerequest" then
        if shouldSuppressStoreUI() then
            if not STATE.logged_store_block then
                STATE.logged_store_block = true
                logMsg("Tampilan Shop (OnStoreRequest) diblokir agar beli pack tetap di background.")
            end
            return true
        end
    elseif v1Low == "onstorepurchaseresult" then
        local cleanMsg = trimStr(payload:gsub("`.", ""))
        if cleanMsg ~= "" then
            STATE.last_store_msg = cleanMsg
            logMsg("Hasil Beli Store: " .. cleanMsg)
        end
        if low:find("not enough gems") or low:find("don't have enough gems") or low:find("insufficient gems") then
            STATE.no_gems_flag = true
        elseif low:find("backpack is full") or low:find("inventory is full") or low:find("can't carry") then
            STATE.backpack_full_flag = true
        elseif low:find("unknown item") or low:find("cannot purchase") or low:find("not available") then
            STATE.unknown_pack_flag = true
        elseif low:find("purchased") or low:find("bought") or low:find("success") then
            STATE.buy_server_confirmed = true
        end
        if shouldSuppressStoreUI() then
            return true
        end
    elseif v1Low == "onconsolemessage" or v1Low == "ontextoverlay" then
        local cleanMsg = trimStr(payload:gsub("`.", ""))
        if STATE.running and cleanMsg ~= "" and (low:find("gem") or low:find("buy") or low:find("pack") or low:find("store") or low:find("wait") or low:find("full") or low:find("unknown") or low:find("bought") or low:find("purchased")) then
            STATE.last_store_msg = cleanMsg
            logMsg("Server: " .. cleanMsg)
        end
        if low:find("not enough gems") or low:find("don't have enough gems") or low:find("insufficient gems") then
            STATE.no_gems_flag = true
        elseif low:find("backpack is full") or low:find("inventory is full") or low:find("can't carry any more") then
            STATE.backpack_full_flag = true
        elseif low:find("unknown item") or low:find("cannot purchase") or low:find("not available") then
            STATE.unknown_pack_flag = true
        elseif low:find("bought") or low:find("purchased") then
            STATE.buy_server_confirmed = true
        end
    elseif v1Low == "ondialogrequest" then
        if STATE.running and STATE.pending_drop_id and (low:find("drop") or low:find("how many")) then
            local dropAmt = tonumber(STATE.pending_drop_amt) or 1
            local idStr = tostring(STATE.pending_drop_id)
            local dialogName = payload:match("end_dialog|([^|\r\n]+)") or "drop_item"
            if dialogName:lower():find("drop") then
                local countField = payload:match("add_text_input|([^|\r\n]+)|") or "count"
                local out = { "action|dialog_return", "dialog_name|" .. dialogName }
                local hasItemId = false
                for k, v in payload:gmatch("embed_data|([^|\r\n]+)|([^\r\n|]*)") do
                    if k == "itemID" then hasItemId = true end
                    table.insert(out, k .. "|" .. v)
                end
                if not hasItemId then table.insert(out, "itemID|" .. idStr) end
                table.insert(out, countField .. "|" .. tostring(dropAmt))
                if sendPacket then
                    pcall(sendPacket, 2, table.concat(out, "\n") .. "\n")
                end
                return true
            end
        elseif shouldSuppressStoreUI() and (not low:find("boren_shop_browser")) and (low:find("store") or low:find("purchase") or low:find("confirm") or low:find("buy") or (STATE.buying_now and (low:find("spend") or low:find("pack")))) then
            local dialogName = payload:match("end_dialog|([^|\r\n]+)")
            if dialogName and trimStr(dialogName) ~= "" and sendPacket then
                local btnName = payload:match("add_button|([^|\r\n]+)|")
                local extraBtn = (btnName and trimStr(btnName) ~= "" and btnName ~= "cancel" and btnName ~= "back")
                    and ("buttonClicked|" .. trimStr(btnName) .. "\n") or ""
                pcall(sendPacket, 2, "action|dialog_return\ndialog_name|" .. trimStr(dialogName) .. "\n" .. extraBtn)
                logMsg("Konfirmasi beli otomatis: " .. trimStr(dialogName))
            end
            return true
        end
    end
    return false
end

local function onSendPacketHook(ptype, pktStr)
    if type(pktStr) ~= "string" then
        if type(ptype) == "string" then
            pktStr = ptype
        else
            return false
        end
    end

    if pktStr:find("dialog_name|boren_shop_browser", 1, true) then
        local btn = pktStr:match("buttonClicked|([^\n|\r]+)") or ""
        local qIn = pktStr:match("shop_q|([^\n|\r]*)")
        if btn == "shop_clear_q" then
            CFG.shop_search = ""
            if editValue then pcall(editValue, "bp_shop_search", "") end
            savePrefs(CFG)
            updatePackResultsList()
            openPackPickerDialog("", 1)
        elseif btn == "shop_page_prev" then
            openPackPickerDialog(CFG.shop_search, (STATE.dialog_page or 1) - 1)
        elseif btn == "shop_page_next" then
            openPackPickerDialog(CFG.shop_search, (STATE.dialog_page or 1) + 1)
        elseif btn:sub(1, 10) == "shop_pick_" then
            local pidx = tonumber(btn:sub(11))
            local picked = pidx and STATE.last_dialog_items[pidx]
            if picked then
                applySelectedPack(picked)
            end
        elseif btn == "shop_search" or qIn ~= nil then
            CFG.shop_search = trimStr(qIn or CFG.shop_search)
            if editValue then pcall(editValue, "bp_shop_search", CFG.shop_search) end
            savePrefs(CFG)
            updatePackResultsList()
            openPackPickerDialog(CFG.shop_search, 1)
        end
        return true
    end
    return false
end

local function onSendPacketRawHook(pkt)
    if not STATE.anti_take_active or not pkt then return false end
    local pt = nil
    pcall(function() pt = tonumber(pkt.type) end)
    if pt == 11 then
        return true
    end
    return false
end

local function ensureHooks()
    if STATE.hooks_installed then return end
    STATE.hooks_installed = true
    onVariant = onVariantHook
    OnVariant = onVariantHook
    onSendPacket = onSendPacketHook
    OnSendPacket = onSendPacketHook
    onSendPacketRaw = onSendPacketRawHook
    OnSendPacketRaw = onSendPacketRawHook
    _G.onVariant = onVariantHook
    _G.OnVariant = onVariantHook
    _G.onSendPacket = onSendPacketHook
    _G.OnSendPacket = onSendPacketHook
    _G.onSendPacketRaw = onSendPacketRawHook
    _G.OnSendPacketRaw = onSendPacketRawHook

    for _, hFn in ipairs({ addHook, AddHook }) do
        if type(hFn) == "function" then
            pcall(hFn, onVariantHook, "onvariant")
            pcall(hFn, onVariantHook, "onVariant")
            pcall(hFn, onSendPacketHook, "onsendpacket")
            pcall(hFn, onSendPacketHook, "onSendPacket")
            pcall(hFn, onSendPacketRawHook, "onsendpacketraw")
            pcall(hFn, onSendPacketRawHook, "onSendPacketRaw")
        end
    end
    if applyHook then pcall(applyHook) end
    if ApplyHook then pcall(ApplyHook) end
end

-- ============================================================================
-- 7. WORLD DROP ENGINE (ANTI-RETAKE + GL CONFIRM DROP)
-- ============================================================================
local function isTilePassable(tx, ty)
    if tx < 1 or tx > 98 or ty < 1 or ty > 53 then return false end
    if not getTile then return true end
    local ok, t = pcall(getTile, tx, ty)
    if not ok or not t then return true end
    if t.collidable then return false end
    local fg = tonumber(t.fg) or 0
    if fg == 4 or fg == 8 or fg == 2 or fg == 10 or fg == 242 or fg == 202 then
        return false
    end
    return true
end

local function getObjPosCoords(obj)
    if not obj then return nil, nil end
    local rawX = (obj.pos and tonumber(obj.pos.x)) or tonumber(obj.posX or obj.x)
    local rawY = (obj.pos and tonumber(obj.pos.y)) or tonumber(obj.posY or obj.y)
    if not rawX or not rawY then return nil, nil end
    return math.floor((rawX + 10) / 32), math.floor((rawY + 10) / 32)
end

local function isDropTileUsable(tx, ty)
    if not isTilePassable(tx, ty) then return false end
    local key = tostring(tx) .. "," .. tostring(ty)
    if STATE.full_drop_tiles[key] then return false end

    local fn = getObjectList or getObjects or getWorldObjects
    if fn then
        local ok, objs = pcall(fn)
        if ok and type(objs) == "table" then
            local container = objs.objects or objs
            local stackCount = 0
            local totalQty = 0
            for _, obj in pairs(container) do
                local ox, oy = getObjPosCoords(obj)
                if ox == tx and oy == ty then
                    stackCount = stackCount + 1
                    totalQty = totalQty + (tonumber(obj.amount or obj.count) or 1)
                end
            end
            if stackCount >= (tonumber(CFG.max_stacks_per_tile) or 18) or totalQty >= 3600 then
                STATE.full_drop_tiles[key] = true
                return false
            end
        end
    end
    return true
end

local function moveToDropStand(standX, standY, dropX)
    if FindPath then
        local okChk, blocked = pcall(FindPath, standX, standY, true)
        if okChk and blocked == true then return false end
        local okMove = pcall(FindPath, standX, standY)
        if not okMove then return false end
        safeSleep(160)
    end

    local px, py = getPlayerTilePos()
    if px and py and (px ~= standX or py ~= standY) then
        return false
    end

    if sendPacketRaw then
        local faceLeft = (dropX < standX)
        pcall(sendPacketRaw, false, {
            type  = 0,
            state = faceLeft and 48 or 32,
            x     = standX * 32,
            y     = standY * 32,
        })
        safeSleep(70)
    end
    return true
end

local function hasFloorObjectsAt(tx, ty)
    local fn = getObjectList or getObjects or getWorldObjects
    if not fn then return false end
    local ok, objs = pcall(fn)
    if ok and type(objs) == "table" then
        local container = objs.objects or objs
        for _, obj in pairs(container) do
            local ox, oy = getObjPosCoords(obj)
            if ox == tx and oy == ty then
                return true
            end
        end
    end
    return false
end

local function hasCleanHorizontalPath(fromX, toX, ty)
    if not fromX then return true end
    local step = (toX >= fromX) and 1 or -1
    for sx = fromX, toX, step do
        if hasFloorObjectsAt(sx, ty) then
            return false
        end
    end
    return true
end

local function findAntiRetakeDropSlot(anchorX, anchorY)
    local px, py = getPlayerTilePos()
    local offsetsY = { 0, -1, 1, -2, 2 }
    for _, requireCleanFloor in ipairs({ true, false }) do
        if (not requireCleanFloor) and px and py and px >= 1 and px <= 97 and (not hasFloorObjectsAt(px, py)) and isDropTileUsable(px + 1, py) then
            return px + 1, py, px
        end
        for _, dy in ipairs(offsetsY) do
            local ty = anchorY + dy
            if ty >= 2 and ty <= 53 then
                if requireCleanFloor and px and py == ty and px >= 1 and px <= 97 and (not hasFloorObjectsAt(px, ty)) then
                    local dxRight = px + 1
                    if isDropTileUsable(dxRight, ty) and (not hasFloorObjectsAt(dxRight, ty)) then
                        return dxRight, ty, px
                    end
                end
                for dx = 0, -24, -1 do
                    local dropX = anchorX + dx
                    local standX = dropX - 1
                    if dropX >= 2 and dropX <= 98 and standX >= 1 and isTilePassable(standX, ty) and isDropTileUsable(dropX, ty) then
                        local pathOk = (not requireCleanFloor) or ((not hasFloorObjectsAt(standX, ty)) and (not hasFloorObjectsAt(dropX, ty)) and ((py ~= ty) or hasCleanHorizontalPath(px, standX, ty)))
                        if pathOk then
                            return dropX, ty, standX
                        end
                    end
                end
                for dx = 1, 16 do
                    local dropX = anchorX + dx
                    local standX = dropX + 1
                    if dropX >= 1 and dropX <= 97 and standX <= 98 and isTilePassable(standX, ty) and isDropTileUsable(dropX, ty) then
                        local pathOk = (not requireCleanFloor) or ((not hasFloorObjectsAt(standX, ty)) and (not hasFloorObjectsAt(dropX, ty)) and ((py ~= ty) or hasCleanHorizontalPath(px, standX, ty)))
                        if pathOk then
                            return dropX, ty, standX
                        end
                    end
                end
            end
        end
    end
    return nil, nil, nil
end

local function dropSingleItemAntiRetake(itemID, anchorX, anchorY)
    local amt = getInvCount(itemID)
    if amt <= 0 then return true end

    local attempts = 0
    while STATE.running and amt > 0 and attempts < 8 do
        attempts = attempts + 1
        local dropX, dropY, standX = findAntiRetakeDropSlot(anchorX, anchorY)
        if not dropX then
            setStatus("World Drop Penuh", "Tidak ditemukan tile kosong di world drop!")
            return false
        end

        if not moveToDropStand(standX, dropY, dropX) then
            STATE.full_drop_tiles[tostring(dropX) .. "," .. tostring(dropY)] = true
        else
            local beforeAmt = getInvCount(itemID)
            local dropAmt = math.min(200, beforeAmt)
            STATE.pending_drop_id = itemID
            STATE.pending_drop_amt = dropAmt

            local usedConfirmDrop = false
            if CFG.use_gl_drop and growtopia and growtopia.confirmDropItem then
                pcall(growtopia.confirmDropItem, itemID, dropAmt)
                usedConfirmDrop = true
            elseif sendPacket then
                pcall(sendPacket, 2, string.format("action|drop\n|itemID|%d\n", itemID))
            end

            local waited = 0
            local afterAmt = beforeAmt
            while STATE.running and waited < 1400 do
                safeSleep(60)
                waited = waited + 60
                afterAmt = getInvCount(itemID)
                if afterAmt < beforeAmt then break end
            end

            if afterAmt >= beforeAmt and usedConfirmDrop and sendPacket and STATE.running then
                pcall(sendPacket, 2, string.format("action|drop\n|itemID|%d\n", itemID))
                waited = 0
                while STATE.running and waited < 1200 do
                    safeSleep(60)
                    waited = waited + 60
                    afterAmt = getInvCount(itemID)
                    if afterAmt < beforeAmt then break end
                end
            end

            STATE.pending_drop_id = nil
            STATE.pending_drop_amt = nil

            if afterAmt < beforeAmt then
                STATE.items_dropped = STATE.items_dropped + (beforeAmt - afterAmt)
                safeSleep(CFG.delay_drop)
                amt = afterAmt
            else
                STATE.full_drop_tiles[tostring(dropX) .. "," .. tostring(dropY)] = true
                amt = afterAmt
            end
        end
    end

    return (getInvCount(itemID) <= 0)
end

local function dropPackItemsToWorld(itemIDs)
    if not hasAnyTrackedItem(itemIDs) then
        return true
    end

    local dropW, dropD = parseWorldAndDoor(CFG.drop_world, CFG.drop_door)
    if dropW == "" then
        setStatus("Error Drop", "World Save belum diisi!")
        notifyUser("Isi World Save dulu!")
        return false
    end

    applyDropCollectGuard(true)

    if getCurrentWorldSafe() ~= dropW then
        if not warpToWorld(dropW, dropD) then
            setStatus("Gagal Warp Drop", "Gagal masuk ke world save " .. dropW)
            return false
        end
    end

    applyDropCollectGuard(true)
    safeSleep(250)

    local px, py = getPlayerTilePos()
    local anchorX = (tonumber(CFG.drop_anchor_x) or 0) > 0 and math.floor(CFG.drop_anchor_x) or (px or 50)
    local anchorY = (tonumber(CFG.drop_anchor_y) or 0) > 0 and math.floor(CFG.drop_anchor_y) or (py or 23)

    if getInventory then
        local snap = snapshotInventory()
        for _, itemID in ipairs(itemIDs) do
            if not STATE.running then break end
            if (snap[itemID] or 0) > 0 then
                setStatus("Drop Pack", string.format("Drop %s x%d di %s (Anti-Retake)", getItemNameSafe(itemID), snap[itemID], dropW))
                if not dropSingleItemAntiRetake(itemID, anchorX, anchorY) then
                    return false
                end
            end
        end
    else
        for _, itemID in ipairs(itemIDs) do
            if not STATE.running then break end
            local cnt = getInvCount(itemID)
            if cnt > 0 then
                setStatus("Drop Pack", string.format("Drop %s x%d di %s (Anti-Retake)", getItemNameSafe(itemID), cnt, dropW))
                if not dropSingleItemAntiRetake(itemID, anchorX, anchorY) then
                    return false
                end
            end
        end
    end

    local fpx, fpy = getPlayerTilePos()
    if fpx and fpy then
        local stepAwayX = (fpx <= anchorX) and (fpx - 1) or (fpx + 1)
        if stepAwayX >= 1 and stepAwayX <= 98 and isTilePassable(stepAwayX, fpy) and (not hasFloorObjectsAt(stepAwayX, fpy)) then
            if FindPath then pcall(FindPath, stepAwayX, fpy) end
            safeSleep(120)
        end
    end

    return true
end

-- ============================================================================
-- 8. MAIN DIRECT BUY PACK & DROP LOOP (TANPA RENDER SHOP)
-- ============================================================================
local function runBuyPackLoop()
    syncInputsFromGL()
    ensureHooks()

    local packCode = trimStr(CFG.pack_name)
    if packCode == "" and trimStr(CFG.shop_search) ~= "" then
        packCode = trimStr(CFG.shop_search)
    end
    if packCode == "" then
        setStatus("Error Input", "Cari & pilih pack dulu!")
        notifyUser("Cari & pilih pack dulu!")
        return
    end

    -- Auto-cocokkan ke database debugpack (isi nama debug, harga & seluruh ID item otomatis!)
    local matched = findBestPackMatch(packCode)
    if matched and (packCode:find("%s") ~= nil or tonumber(packCode) ~= nil or matched.code:lower() == packCode:lower() or matched.title:lower() == packCode:lower()) then
        packCode = matched.code
        CFG.pack_name = matched.code
        if editValue then pcall(editValue, "bp_pack_name", packCode) end
        if (not STATE.user_edited_price) and (tonumber(matched.price) or 0) > 0 and (CFG.pack_price == 2000 or CFG.pack_price == 0 or packCode ~= "world_lock") then
            CFG.pack_price = math.floor(tonumber(matched.price))
            if editValue then pcall(editValue, "bp_pack_price", tostring(CFG.pack_price)) end
        end
        if trimStr(CFG.pack_item_ids_text) == "" and trimStr(matched.ids or "") ~= "" then
            CFG.pack_item_ids_text = trimStr(matched.ids)
            if editValue then pcall(editValue, "bp_item_ids", CFG.pack_item_ids_text) end
        end
    end

    local itemIDs = parsePackItemIDs(CFG.pack_item_ids_text)
    if #itemIDs == 0 then
        CFG.auto_learn_items = true
    end

    local dropW, dropD = parseWorldAndDoor(CFG.drop_world, CFG.drop_door)
    local hasSaveWorld = (dropW ~= "")
    local doAutoDrop   = hasSaveWorld and (CFG.auto_drop == true)

    -- Batas beli:
    -- 1. Tanpa World Save -> Maksimal 200 pack di world mana saja saat ini, tidak drop otomatis.
    -- 2. Dengan World Save & Auto Drop OFF -> Maksimal 200 pack di World Save, tidak drop otomatis.
    -- 3. Dengan World Save & Auto Drop ON -> Beli sesuai target (0 = sampai gems habis) + auto drop.
    local maxBuyCap = math.max(0, math.floor(tonumber(CFG.target_packs) or 0))
    if not doAutoDrop then
        if maxBuyCap <= 0 or maxBuyCap > 200 then
            maxBuyCap = 200
        end
    end

    STATE.packs_bought         = 0
    STATE.items_dropped        = 0
    STATE.full_drop_tiles      = {}
    STATE.backpack_full_flag   = false
    STATE.no_gems_flag         = false
    STATE.unknown_pack_flag    = false
    STATE.buy_server_confirmed = false
    STATE.last_store_msg       = ""
    STATE.buying_now           = false
    STATE.logged_store_block   = false

    local activeWorld = hasSaveWorld and dropW or getCurrentWorldSafe()
    local targetLabel = (maxBuyCap > 0) and (tostring(maxBuyCap) .. " pack") or "Sampai Habis"
    logMsg(string.format("Mulai Direct Buy: pack=%s | price=%d | target=%s | worldSave=%s | autoDrop=%s",
        packCode, CFG.pack_price, targetLabel, hasSaveWorld and dropW or "(Tanpa Save World)", tostring(doAutoDrop)))

    if hasSaveWorld then
        -- Kunci anti-take SEBELUM masuk World Save agar tidak menyedot drop di spawn/lantai
        if CFG.anti_retake then
            applyDropCollectGuard(true)
        end
        setStatus("Masuk World Save", (dropD ~= "") and ("Warp ke " .. dropW .. ":" .. dropD) or ("Warp ke " .. dropW))
        if getCurrentWorldSafe() ~= dropW or dropD ~= "" then
            if not warpToWorld(dropW, dropD, true) then
                setStatus("Gagal Warp Save", "Gagal masuk ke World Save " .. dropW)
                applyDropCollectGuard(false)
                return
            end
        end
        if CFG.anti_retake then
            applyDropCollectGuard(true)
        end
        if doAutoDrop then
            local reachedPre = hasReachedDropThreshold(itemIDs)
            if reachedPre then
                if not dropPackItemsToWorld(itemIDs) then
                    applyDropCollectGuard(false)
                    return
                end
                if CFG.anti_retake then applyDropCollectGuard(true) end
            end
        end
    else
        applyDropCollectGuard(false)
        setStatus("Siap Beli (Tanpa Save)", string.format("Beli maks %d pack di world %s (Tanpa Auto Drop)", maxBuyCap, activeWorld ~= "" and activeWorld or "saat ini"))
    end

    local lastBeforeInv = nil
    local consecutiveBuyFails = 0
    while STATE.running do
        if not isOnlineInWorld() then
            setStatus("Menunggu Online", "Koneksi terputus, menunggu kembali online...")
            safeSleep(1500)
        else
            local curW = getCurrentWorldSafe()
            if hasSaveWorld and curW ~= dropW then
                if CFG.anti_retake then applyDropCollectGuard(true) end
                if not warpToWorld(dropW, dropD, true) then
                    safeSleep(1000)
                end
                if CFG.anti_retake then applyDropCollectGuard(true) end
            elseif maxBuyCap > 0 and STATE.packs_bought >= maxBuyCap then
                setStatus("Target Tercapai", string.format("Sudah beli %d/%d pack.", STATE.packs_bought, maxBuyCap))
                break
            elseif CFG.pack_price > 0 and getGems and (function()
                local okG, curGems = pcall(getGems)
                if okG and type(curGems) == "number" and curGems < CFG.pack_price then
                    setStatus("Gems Habis", string.format("Sisa gems (%d) < harga pack (%d).", curGems, CFG.pack_price))
                    return true
                end
                return false
            end)() then
                break
            elseif STATE.no_gems_flag then
                setStatus("Gems Habis", "Server melaporkan gems tidak cukup.")
                break
            elseif STATE.unknown_pack_flag then
                setStatus("Pack Tidak Valid", "Kode debug '" .. packCode .. "' ditolak server!")
                notifyUser("Kode pack ditolak server: " .. packCode)
                break
            else
                local checkThresh = nil
                if not doAutoDrop then
                    checkThresh = 200
                end
                local needDrop, fullId = hasReachedDropThreshold(itemIDs, checkThresh)
                if STATE.backpack_full_flag or needDrop then
                    STATE.backpack_full_flag = false
                    if doAutoDrop then
                        if CFG.anti_retake then applyDropCollectGuard(true) end
                        setStatus("Drop Item", fullId and (getItemNameSafe(fullId) .. " mencapai batas drop, drop di " .. dropW) or "Tas penuh, drop di " .. dropW)
                        if not dropPackItemsToWorld(itemIDs) then
                            break
                        end
                        -- Tetap kunci anti-take setelah drop untuk siklus pembelian berikutnya!
                        if CFG.anti_retake then applyDropCollectGuard(true) end
                    else
                        setStatus("Batas Tas (200)", "Tas penuh / mencapai 200 item (Auto Drop nonaktif / tanpa World Save).")
                        break
                    end
                else
                    -- Pastikan anti-take selalu aktif selama di World Save (saat buy banyak pack pun tidak bisa take!)
                    if hasSaveWorld and CFG.anti_retake then
                        applyDropCollectGuard(true)
                    end
                    local targetDisp = (maxBuyCap > 0) and tostring(maxBuyCap) or "Habis"
                    local buyWorldDisp = hasSaveWorld and dropW or (curW ~= "" and curW or "world ini")
                    setStatus("Membeli Pack", string.format("Beli '%s' #%d/%s (%d Gems) di %s", packCode, STATE.packs_bought + 1, targetDisp, CFG.pack_price, buyWorldDisp))

                    local beforeInv = snapshotInventory()
                    local beforeGems = nil
                    if getGems then
                        local okBg, bg = pcall(getGems)
                        if okBg and type(bg) == "number" then beforeGems = bg end
                    end
                    lastBeforeInv = beforeInv
                    STATE.last_store_msg = ""
                    STATE.buy_server_confirmed = false
                    STATE.buying_now = true
                    STATE.suppress_store_until = getClockSec() + 3.0

                    -- Beli langsung via package tanpa render shop
                    if sendPacket then
                        pcall(sendPacket, 2, "action|buy\nitem|" .. packCode .. "\n")
                    end

                    local buyVerified = false
                    local waitBuy = 0
                    local minDelay = math.max(500, tonumber(CFG.delay_buy) or 1000)
                    while STATE.running and waitBuy < math.max(minDelay, 1300) do
                        safeSleep(100)
                        waitBuy = waitBuy + 100
                        if STATE.no_gems_flag or STATE.unknown_pack_flag or STATE.backpack_full_flag then
                            break
                        end
                        local gotNew = learnNewPackItems(beforeInv, itemIDs)
                        local curG = nil
                        if getGems then
                            local okCg, cg = pcall(getGems)
                            if okCg and type(cg) == "number" then curG = cg end
                        end
                        local invGained = gotNew
                        if not invGained then
                            local nowInv = snapshotInventory()
                            for id, nAmt in pairs(nowInv) do
                                if nAmt > (beforeInv[id] or 0) then
                                    invGained = true
                                    break
                                end
                            end
                        end
                        if (beforeGems and curG and curG < beforeGems) or invGained or STATE.buy_server_confirmed then
                            buyVerified = true
                            if waitBuy >= minDelay then
                                break
                            end
                        end
                    end

                    if buyVerified then
                        consecutiveBuyFails = 0
                        STATE.packs_bought = STATE.packs_bought + 1
                        updateStatusList()
                    elseif STATE.no_gems_flag or STATE.unknown_pack_flag or STATE.backpack_full_flag then
                        -- Ditangani iterasi berikutnya
                    else
                        consecutiveBuyFails = consecutiveBuyFails + 1
                        logMsg(string.format("Pembelian #%d belum terkonfirmasi (%d/4). Msg: %s", consecutiveBuyFails, 4, tostring(STATE.last_store_msg)))
                        if consecutiveBuyFails >= 4 then
                            local errTxt = (STATE.last_store_msg ~= "") and STATE.last_store_msg or ("Store tidak merespon kode '" .. packCode .. "'")
                            setStatus("Gagal Beli Pack", errTxt)
                            notifyUser("Gagal beli pack: " .. errTxt)
                            break
                        else
                            safeSleep(600)
                        end
                    end
                    STATE.buying_now = false
                end
            end
        end
    end

    if STATE.running and STATE.packs_bought > 0 then
        safeSleep(650)
        if lastBeforeInv then
            learnNewPackItems(lastBeforeInv, itemIDs)
        end
    end

    if STATE.running and doAutoDrop and hasAnyTrackedItem(itemIDs) then
        if CFG.anti_retake then applyDropCollectGuard(true) end
        setStatus("Drop Akhir", "Drop semua sisa hasil beli ke " .. dropW)
        dropPackItemsToWorld(itemIDs)
    end

    applyDropCollectGuard(false)
    if STATE.running then
        notifyUser(string.format("Auto Buy selesai! Dibeli: %d pack | Dropped: %d item", STATE.packs_bought, STATE.items_dropped))
    end
end

local function setPowerToggleSilent(val)
    if not editToggle then return end
    STATE.ignore_power_event = true
    pcall(editToggle, "bp_run_power", val == true)
    STATE.ignore_power_event = false
end

local function startBuyPack()
    if STATE.running then return end
    ensureHooks()
    STATE.running = true
    updateStatusList()

    local function runner()
        local ok, err = pcall(runBuyPackLoop)
        if not ok then
            setStatus("Error", tostring(err))
            notifyUser("Error Buy Pack: " .. tostring(err))
        end
        STATE.running = false
        applyDropCollectGuard(false)
        setPowerToggleSilent(false)
        updateStatusList()
    end

    runInCoroutineSafe(runner)
end

local function stopBuyPack()
    STATE.running = false
    applyDropCollectGuard(false)
    setPowerToggleSilent(false)
    setStatus("Berhenti", "Dihentikan oleh user.")
end

-- ============================================================================
-- 9. GROWLAUNCHER NATIVE UI (GITHUB SYNC + FORM TAMBAH CUSTOM PACK LOKAL)
-- ============================================================================
local function classifyPackBucket(entry)
    if entry.is_custom then return 0 end
    local hay = (tostring(entry.title or "") .. " " .. tostring(entry.code or "")):lower()
    if hay:find("lock") or hay:find("door") or hay:find("vend") or hay:find("jammer")
        or hay:find("upgrade_backpack") or hay:find("clothes") or hay:find("checkout")
        or hay:find("change_addr") or hay:find("antigravity") or hay:find("building_blocks")
        or hay:find("advertiser") then
        return 1
    elseif hay:find("seed") or hay:find("spray") or hay:find("splice") or hay:find("farm")
        or hay:find("weather") or hay:find("blast") then
        return 2
    elseif hay:find("surg") or hay:find("fish") or hay:find("crime") or hay:find("silkwor")
        or hay:find("geiger") or hay:find("zombie") or hay:find("boo_pack") or hay:find("ecto")
        or hay:find("ghost") or hay:find("chem") or hay:find("science") then
        return 3
    end
    return 4
end

local ALL_BP_ALIASES = {
    "bp_run_power", "bp_shop_search", "bp_btn_filter_list", "bp_btn_open_search_popup",
    "bp_btn_sync_github", "bp_pack_name", "bp_pack_price", "bp_target_packs",
    "bp_auto_learn", "bp_item_ids", "bp_drop_world", "bp_drop_door", "bp_drop_thresh",
    "bp_auto_drop", "bp_use_gl_drop", "bp_anti_retake", "bp_btn_set_drop_pos", "bp_btn_reset_drop_pos",
    "bp_max_stacks", "bp_delay_buy", "bp_delay_drop", "bp_delay_warp",
    "bp_custom_quick", "bp_custom_title", "bp_custom_code", "bp_custom_ids", "bp_custom_price",
    "bp_btn_add_custom_pack", "bp_btn_clear_custom_packs", "bp_btn_pick_custom_popup"
}

local function buildUI()
    if not (UserInterface and UserInterface.new and addIntoModule) then
        return
    end
    if addCategory then
        pcall(addCategory, "Auto Buy By Boren", "ShoppingCart")
    end

    -- Tab 1: Buy Pack + Pilih dari GitHub / Custom
    local uiBuy = UserInterface.new("1. Buy Pack", "ShoppingCart")
    uiBuy:addLabelApp("Auto Buy By Boren (GitHub + Lokal)", "ShoppingCart")
    uiBuy:addToggleButton("START / STOP Buy Pack", false, "bp_run_power")
    uiBuy:addDisplayList("Status Bot (Console)", "[]", "bp_status_list")
    uiBuy:addDivider()
    uiBuy:addInputString("Cari Pack (Ketik Nama/Kode)", CFG.shop_search, "Cari", "Mis: Small Seed / world_lock / custom", "Search", "bp_shop_search")
    uiBuy:addButton("Cari Spesifik di List GL", "bp_btn_filter_list")
    uiBuy:addButton("Pilih Hasil Pencarian (Popup Klik)", "bp_btn_open_search_popup")
    uiBuy:addButton("[SYNC] Update Pack List dari GitHub", "bp_btn_sync_github")
    uiBuy:addDisplayList("Hasil Pencarian Pack", "[]", "bp_shop_results_list")

    if uiBuy.addDialog and uiBuy.addChildButton then
        local bucketDefs = {
            [0] = { title = "Pilih Pack: Custom Lokal Anda", sub = "Pack buatan sendiri di boren_custom_packs.txt" },
            [1] = { title = "Pilih Pack: Locks, Basics & Baju", sub = "World Lock, Small Lock, Vend, Jammer, Baju, Upgrade" },
            [2] = { title = "Pilih Pack: Seeds, Farm, Weather & Blast", sub = "SSP, Rare Seed, Spray, Splice, Weather, Blast" },
            [3] = { title = "Pilih Pack: Profesi (Surg, Fish, Ghost, Crime)", sub = "Surgical Kit, Fishing, Ghost, Crime, Geiger, Science" },
            [4] = { title = "Pilih Pack: Theme Packs & Aksesoris", sub = "Astro, Vegas, Superhero, Shades, Vehicles, dll" },
        }
        local buckets = { [0] = {}, [1] = {}, [2] = {}, [3] = {}, [4] = {} }
        for idx, entry in ipairs(PACK_CATALOG) do
            local b = classifyPackBucket(entry)
            table.insert(buckets[b], { idx = idx, entry = entry })
        end
        for b = 0, 4 do
            if #buckets[b] > 0 then
                local dlg = uiBuy:addDialog(bucketDefs[b].title, string.format("%s (%d pack)", bucketDefs[b].sub, #buckets[b]), {})
                if dlg and dlg.menu then
                    for _, itemRef in ipairs(buckets[b]) do
                        local it = itemRef.entry
                        local pTxt = (tonumber(it.price) or 0) > 0 and (tostring(it.price) .. "g") or "Store"
                        local btnLabel = string.format("%s (%s) [%s]", sanitizeDialogText(it.title), pTxt, sanitizeDialogText(it.code))
                        local al = "bp_dp_" .. tostring(itemRef.idx)
                        uiBuy:addChildButton(dlg.menu, btnLabel, al)
                        table.insert(ALL_BP_ALIASES, al)
                    end
                end
            end
        end
    end

    uiBuy:addDivider()
    uiBuy:addInputString("Kode Buy Terpilih (Debug Pack)", CFG.pack_name, "Debug Pack", "Kode paket yg dikirim ke server", "ShoppingBag", "bp_pack_name")
    uiBuy:addInputInt("Price (Harga 1 Pack Gems)", tostring(CFG.pack_price), "Price", "2000", "Diamond", "bp_pack_price")
    uiBuy:addInputInt("Jumlah Pack yg Dibeli (0 = Habis)", tostring(CFG.target_packs), "Jumlah Pack", "0 = Sampai Gems Habis", "Flag", "bp_target_packs")
    if uiBuy.addExpandableToggle and uiBuy.addChildInputString and uiBuy.addChildToggle then
        local advIds = uiBuy:addExpandableToggle("Pengaturan ID Item Drop (Otomatis)", false, "bp_adv_ids", false, true)
        uiBuy:addChildToggle(advIds.list_child, "Auto-Deteksi ID Tambahan saat Beli", CFG.auto_learn_items, "bp_auto_learn")
        uiBuy:addChildInputString(advIds.list_child, "ID Item Pack (untuk Drop)", CFG.pack_item_ids_text, "ID List", "Pisahkan koma, mis: 242", "FormatListNumbered", "bp_item_ids")
    else
        uiBuy:addInputString("ID Item Pack (untuk Drop)", CFG.pack_item_ids_text, "ID List", "Pisahkan koma, mis: 242", "FormatListNumbered", "bp_item_ids")
        uiBuy:addToggle("Auto-Deteksi ID Tambahan saat Beli", CFG.auto_learn_items, "bp_auto_learn", true)
    end

    -- Tab 2: World Save & Drop Settings
    local uiDrop = UserInterface.new("2. World Save", "Inventory")
    uiDrop:addLabelApp("Auto Buy By Boren - World Save", "Inventory")
    uiDrop:addTooltip("Info World Save", "Jika dikosongkan: beli maksimal 200 pack di world mana saja tanpa auto-drop. Jika diisi: warp ke World Save, bisa aktifkan Auto Drop, dan aktifkan Anti-Take saat Buy & Drop.", "Info", false)
    uiDrop:addInputString("World Save / Drop (Kosongkan = Beli Saja)", CFG.drop_world, "World Save", "NAMAWORLD atau WORLD|DOOR", "Public", "bp_drop_world")
    uiDrop:addInputString("Door ID Save (Opsional)", CFG.drop_door, "Door ID", "Kosongkan jika tanpa ID", "DoorFront", "bp_drop_door")
    uiDrop:addInputInt("Auto-Drop Per (Max 200)", tostring(CFG.drop_threshold), "Batas", "200", "Layers", "bp_drop_thresh")
    uiDrop:addDivider()
    uiDrop:addToggle("Auto Drop ke World Save (Opsional)", CFG.auto_drop, "bp_auto_drop", true)
    uiDrop:addToggle("Pakai Drop GL (Tanpa Popup Allow)", CFG.use_gl_drop, "bp_use_gl_drop", true)
    uiDrop:addToggle("Anti-Take Saat Buy Banyak & Drop", CFG.anti_retake, "bp_anti_retake", true)
    uiDrop:addButton("Set Titik Awal Drop di Posisi Saya", "bp_btn_set_drop_pos")
    uiDrop:addButton("Reset Titik Drop ke Otomatis (0,0)", "bp_btn_reset_drop_pos")
    uiDrop:addSlider("Max Stack Per Tile", 5, 19, CFG.max_stacks_per_tile, 1, false, "bp_max_stacks")
    uiDrop:addSlider("Delay Buy (ms)", 500, 3000, CFG.delay_buy, 100, false, "bp_delay_buy")
    uiDrop:addSlider("Delay Drop (ms)", 200, 1500, CFG.delay_drop, 50, false, "bp_delay_drop")
    uiDrop:addSlider("Delay Warp (ms)", 3000, 8000, CFG.delay_warp, 250, false, "bp_delay_warp")

    -- Tab 3: Tambah Custom Pack Lokal (boren_custom_packs.txt)
    local uiCustom = UserInterface.new("3. Custom Pack", "AddCircle")
    uiCustom:addLabelApp("Tambah Pack Baru (Simpan Lokal)", "AddCircle")
    uiCustom:addTooltip("Panduan Format Pack", "Opsi 1 (Cepat 1 baris): isi 'debug_pack:id_pack' atau 'Nama:debug_pack:harga:id_pack'. Opsi 2 (Form Terpisah): isi kolom di bawah. Jika ID kosong, bot tetap bisa deteksi otomatis saat beli!", "Info", false)
    uiCustom:addInputString("Input Cepat (debug:id / nama:debug:harga:id)", CFG.custom_quick_buf, "Format Cepat", "Contoh: world_lock:242", "Edit", "bp_custom_quick")
    uiCustom:addDivider()
    uiCustom:addLabel("Atau Isi Form Terpisah:")
    uiCustom:addInputString("1. Nama Bebas (Opsional)", CFG.custom_title_buf, "Nama Bebas", "Kosongkan = ikuti Debug Pack", "Label", "bp_custom_title")
    uiCustom:addInputString("2. Kode Debug Pack (Wajib utk Buy)", CFG.custom_code_buf, "Debug Pack", "Contoh: world_lock / 5seed", "ShoppingBag", "bp_custom_code")
    uiCustom:addInputString("3. ID Isi Pack (utk Drop, pisah koma)", CFG.custom_ids_buf, "ID Pack", "Contoh: 242 atau 1058,1094", "FormatListNumbered", "bp_custom_ids")
    uiCustom:addInputInt("4. Harga Pack Gems (Opsional)", CFG.custom_price_buf, "Harga Gems", "0 jika belum tahu", "Diamond", "bp_custom_price")
    uiCustom:addButton("+ TAMBAH & SIMPAN PACK LOKAL", "bp_btn_add_custom_pack")
    uiCustom:addDivider()
    uiCustom:addButton("Pilih dari Daftar Custom Pack Lokal", "bp_btn_pick_custom_popup")
    uiCustom:addButton("[CLEAR] Hapus Semua Custom Pack Lokal", "bp_btn_clear_custom_packs")
    uiCustom:addDisplayList("Daftar Custom Pack Tersimpan", "[]", "bp_custom_list")

    pcall(addIntoModule, uiBuy:generateJSON(), "Auto Buy By Boren")
    pcall(addIntoModule, uiDrop:generateJSON(), "Auto Buy By Boren")
    pcall(addIntoModule, uiCustom:generateJSON(), "Auto Buy By Boren")

    updateStatusList()
    updatePackResultsList()
    updateCustomPackList()
    if runCoroutine then
        runInCoroutineSafe(function()
            safeSleep(450)
            updateStatusList()
            updatePackResultsList()
            updateCustomPackList()
        end)
    end
end

local lastBtnTime = {}

local function applySearchQuery(newQuery, notifyIfMultiple)
    CFG.shop_search = trimStr(newQuery)
    STATE.last_seen_search_gl = readGLRawString("bp_shop_search")
    local found = updatePackResultsList() or buildFilteredPackList(CFG.shop_search)
    local qL = CFG.shop_search:lower()
    if qL ~= "" and (#found == 1 or (found[1] and (found[1].code:lower() == qL or found[1].title:lower() == qL))) then
        applySelectedPack(found[1])
    elseif notifyIfMultiple then
        notifyUser(string.format("Ditemukan %d pack untuk '%s'!", #found, CFG.shop_search))
    end
end

local function resolveLatestSearchQuery()
    local qRaw = readGLRawString("bp_shop_search")
    if qRaw ~= nil and qRaw ~= STATE.last_seen_search_gl then
        STATE.last_seen_search_gl = qRaw
        return qRaw
    end
    return CFG.shop_search
end

local function handleAddCustomPackFromUI()
    -- Sinkronkan isi form dari UI GL jika user mengetik tanpa trigger OnValue per huruf
    local qQuick = (trimStr(CFG.custom_quick_buf) ~= "") and CFG.custom_quick_buf or readGLString("bp_custom_quick", "")
    local qTitle = (trimStr(CFG.custom_title_buf) ~= "") and CFG.custom_title_buf or readGLString("bp_custom_title", "")
    local qCode  = (trimStr(CFG.custom_code_buf) ~= "")  and CFG.custom_code_buf  or readGLString("bp_custom_code", "")
    local qIds   = (trimStr(CFG.custom_ids_buf) ~= "")   and CFG.custom_ids_buf   or readGLString("bp_custom_ids", "")
    local bufPrice = tonumber((tostring(CFG.custom_price_buf or ""):gsub("[,%s]", ""))) or 0
    local glPrice  = readGLInt("bp_custom_price") or 0
    local qPrice   = (bufPrice > 0) and bufPrice or glPrice

    local newEntry = nil
    if trimStr(qQuick) ~= "" then
        newEntry = parsePackLineSmart(qQuick, true)
    elseif trimStr(qCode) ~= "" then
        -- Cegah jika user mengetik format "debug:id" langsung di kotak Debug Pack
        if qCode:find(":", 1, true) then
            newEntry = parsePackLineSmart(qCode, true)
            if newEntry and trimStr(qTitle) ~= "" then newEntry.title = trimStr(qTitle) end
            if newEntry and trimStr(qIds) ~= "" and newEntry.ids == "" then
                local parsedIds = {}
                for tok in qIds:gmatch("[^,%s;]+") do
                    local n = tonumber(tok)
                    if n and n > 0 then table.insert(parsedIds, tostring(math.floor(n))) end
                end
                newEntry.ids = table.concat(parsedIds, ",")
            end
            if newEntry and qPrice > 0 and newEntry.price == 0 then newEntry.price = math.floor(qPrice) end
        else
            local combined = string.format("%s:%s:%d:%s",
                (trimStr(qTitle) ~= "" and trimStr(qTitle) or trimStr(qCode)),
                trimStr(qCode),
                math.max(0, math.floor(tonumber(qPrice) or 0)),
                trimStr(qIds)
            )
            newEntry = parsePackLineSmart(combined, true)
        end
    end

    if not newEntry then
        notifyUser("Isi 'Kode Debug Pack' atau 'Input Cepat (debug:id)' terlebih dahulu!")
        setStatus("Error Custom Pack", "Kode Debug Pack kosong / format tidak valid.")
        return
    end

    -- Update atau tambah ke CUSTOM_PACKS
    local updated = false
    for i, cp in ipairs(CUSTOM_PACKS) do
        if cp.code:lower() == newEntry.code:lower() then
            CUSTOM_PACKS[i] = newEntry
            updated = true
            break
        end
    end
    if not updated then
        table.insert(CUSTOM_PACKS, 1, newEntry)
    end

    upsertPackEntry(newEntry, true)
    saveCustomPacksToLocal()

    -- Reset buffer input form & langsung aktifkan pack baru ini
    CFG.custom_quick_buf = ""
    CFG.custom_title_buf = ""
    CFG.custom_code_buf  = ""
    CFG.custom_ids_buf   = ""
    CFG.custom_price_buf = "0"
    if editValue then
        pcall(editValue, "bp_custom_quick", "")
        pcall(editValue, "bp_custom_title", "")
        pcall(editValue, "bp_custom_code", "")
        pcall(editValue, "bp_custom_ids", "")
        pcall(editValue, "bp_custom_price", "0")
    end

    updateCustomPackList()
    updatePackResultsList()
    applySelectedPack(newEntry)

    local msg = string.format("Custom Pack '%s' [%s] tersimpan di boren_custom_packs.txt!", newEntry.title, newEntry.code)
    logMsg(msg)
    notifyUser(msg)
end

local function handleBuyPackUIValue(vtype, name, value)
    -- Arg shifting: tangani OnValue(alias, value) maupun OnValue(vtype, alias, value)
    if type(vtype) == "string" and (name == nil or type(name) ~= "string" or vtype:sub(1, 3) == "bp_") then
        value = name
        name = vtype
        vtype = 0
    end
    if type(name) ~= "string" or name == "" then return end

    if name:sub(1, 7) == "bp_btn_" then
        local now = getClockSec()
        if lastBtnTime[name] and (now - lastBtnTime[name]) < 0.25 then return end
        lastBtnTime[name] = now
    end

    if name == "bp_run_power" then
        if STATE.ignore_power_event then return end
        local wantOn = (value == true or value == 1 or value == "true" or value == "1")
        if wantOn == STATE.running then return end
        if wantOn then
            startBuyPack()
        else
            stopBuyPack()
        end
    elseif name:sub(1, 6) == "bp_dp_" then
        local idx = tonumber(name:sub(7))
        if idx and PACK_CATALOG[idx] then
            applySelectedPack(PACK_CATALOG[idx])
        end
    elseif name == "bp_shop_search" then
        applySearchQuery(value, false)
    elseif name == "bp_btn_filter_list" then
        ensureHooks()
        applySearchQuery(resolveLatestSearchQuery(), true)
    elseif name == "bp_btn_open_search_popup" then
        ensureHooks()
        CFG.shop_search = trimStr(resolveLatestSearchQuery())
        updatePackResultsList()
        openPackPickerDialog(CFG.shop_search, 1)
    elseif name == "bp_btn_sync_github" then
        runInCoroutineSafe(function()
            setStatus("Sync GitHub", "Mengunduh daftar pack terbaru dari GitHub...")
            local tot, cust, src = reloadAllPackSources(true)
            STATE.pack_source_label = src
            updatePackResultsList()
            updateCustomPackList()
            local msg = string.format("Sync selesai (%s): %d pack + %d custom lokal!", src, tot, cust)
            setStatus("SIAP", msg)
            notifyUser(msg)
        end)
    elseif name == "bp_custom_quick" then
        CFG.custom_quick_buf = trimStr(value)
    elseif name == "bp_custom_title" then
        CFG.custom_title_buf = trimStr(value)
    elseif name == "bp_custom_code" then
        CFG.custom_code_buf = trimStr(value)
    elseif name == "bp_custom_ids" then
        CFG.custom_ids_buf = trimStr(value)
    elseif name == "bp_custom_price" then
        CFG.custom_price_buf = trimStr(value)
    elseif name == "bp_btn_add_custom_pack" then
        handleAddCustomPackFromUI()
    elseif name == "bp_btn_pick_custom_popup" then
        if #CUSTOM_PACKS == 0 then
            notifyUser("Belum ada Custom Pack lokal! Tambah dulu di tab Custom Pack.")
        else
            STATE.last_dialog_items = CUSTOM_PACKS
            if growtopia and growtopia.sendDialog then
                local lines = {
                    "set_default_color|`o",
                    "add_label_with_icon|big|`wPilih Custom Pack Lokal``|left|242|",
                    string.format("add_textbox|`oTersimpan `2%d`o custom pack di file lokal.|left|", #CUSTOM_PACKS),
                    "add_spacer|small|",
                }
                for i, cp in ipairs(CUSTOM_PACKS) do
                    local pTxt = (tonumber(cp.price) or 0) > 0 and (tostring(cp.price) .. "g") or "0g"
                    table.insert(lines, string.format("add_button|shop_pick_%d|`w%s (`5%s`w) [`2%s`w]|noflags|0|0|",
                        i, sanitizeDialogText(cp.title), pTxt, sanitizeDialogText(cp.code)))
                end
                table.insert(lines, "end_dialog|boren_shop_browser|Tutup||")
                pcall(growtopia.sendDialog, table.concat(lines, "\n"))
            end
        end
    elseif name == "bp_btn_clear_custom_packs" then
        CUSTOM_PACKS = {}
        saveCustomPacksToLocal()
        reloadAllPackSources(false)
        updateCustomPackList()
        updatePackResultsList()
        notifyUser("Semua Custom Pack lokal berhasil dihapus.")
    elseif name == "bp_pack_name" then
        local newInput = trimStr(value)
        local changed = (newInput:lower() ~= trimStr(CFG.pack_name):lower())
        if changed then
            STATE.user_edited_price = false
        end
        CFG.pack_name = newInput
        if changed and newInput ~= "" then
            local exact = findBestPackMatch(newInput)
            if exact and (exact.code:lower() == newInput:lower() or exact.title:lower() == newInput:lower() or tonumber(newInput) ~= nil) then
                applySelectedPack(exact)
            end
        end
    elseif name == "bp_auto_learn" then
        CFG.auto_learn_items = (value == true or value == 1 or value == "true" or value == "1")
    elseif name == "bp_item_ids" then
        CFG.pack_item_ids_text = trimStr(value)
    elseif name == "bp_pack_price" then
        local n = tonumber((tostring(value):gsub("[,%s]", "")))
        if n and n >= 0 then
            CFG.pack_price = math.floor(n)
            STATE.user_edited_price = true
        end
        updateStatusList()
    elseif name == "bp_target_packs" then
        local n = tonumber((tostring(value):gsub("[,%s]", "")))
        if n and n >= 0 then
            CFG.target_packs = math.floor(n)
            STATE.user_set_target = (CFG.target_packs > 0)
        end
        updateStatusList()
    elseif name == "bp_drop_world" then
        CFG.drop_world = trimStr(value):upper()
    elseif name == "bp_drop_door" then
        CFG.drop_door = trimStr(value)
    elseif name == "bp_drop_thresh" then
        local n = tonumber(value)
        if n and n >= 1 then CFG.drop_threshold = math.min(200, math.floor(n)) end
    elseif name == "bp_auto_drop" then
        CFG.auto_drop = (value == true or value == 1 or value == "true" or value == "1")
    elseif name == "bp_use_gl_drop" then
        CFG.use_gl_drop = (value == true or value == 1 or value == "true" or value == "1")
    elseif name == "bp_anti_retake" then
        CFG.anti_retake = (value == true or value == 1 or value == "true" or value == "1")
    elseif name == "bp_btn_set_drop_pos" then
        local px, py = getPlayerTilePos()
        if px and py then
            CFG.drop_anchor_x = px
            CFG.drop_anchor_y = py
            notifyUser(string.format("Titik awal drop diset ke (%d, %d)", px, py))
        else
            notifyUser("Masuk ke world dulu untuk set posisi drop!")
        end
    elseif name == "bp_btn_reset_drop_pos" then
        CFG.drop_anchor_x = 0
        CFG.drop_anchor_y = 0
        notifyUser("Titik awal drop direset ke otomatis (0,0)")
    elseif name == "bp_max_stacks" then
        local n = tonumber(value)
        if n then CFG.max_stacks_per_tile = math.max(5, math.min(19, math.floor(n))) end
    elseif name == "bp_delay_buy" then
        local n = tonumber(value)
        if n then CFG.delay_buy = math.max(500, math.floor(n)) end
    elseif name == "bp_delay_drop" then
        local n = tonumber(value)
        if n then CFG.delay_drop = math.max(200, math.floor(n)) end
    elseif name == "bp_delay_warp" then
        local n = tonumber(value)
        if n then CFG.delay_warp = math.max(2500, math.floor(n)) end
    end

    savePrefs(CFG)
end

function OnValue(vtype, name, value)
    local ok, err = pcall(handleBuyPackUIValue, vtype, name, value)
    if not ok then
        logMsg("UI Err: " .. tostring(err))
    end
end
onValue = OnValue
_G.OnValue = OnValue
_G.onValue = OnValue

ensureHooks()
if addHook then
    pcall(addHook, OnValue, "onvalue")
end

pcall(buildUI)

if setOnValue then
    for _, aliasName in ipairs(ALL_BP_ALIASES) do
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

if applyHook then
    pcall(applyHook)
end
