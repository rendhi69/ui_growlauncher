local MODULE_CATEGORY = "UI Showcase"

local STATE = {
    running = false,
    auto_drop = true,
    anti_take = true,
    fast_mode = false,
    safe_mode = false,
    save_world = "SAVELOCK:DOOR1",
    pack_code = "world_lock",
    world_line_buf = "",
    target_count = 50,
    action_delay = 250,
    item_id = 242,
    selected_worlds = {},
    selected_pack_idx = 1,
    syncing_ui = false,
}

local SAMPLE_WORLDS = {
    { name = "SAVELOCK", door = "DOOR1", status = "Ready" },
    { name = "FARM01", door = "MAIN", status = "Queued" },
    { name = "FARM02", door = "MAIN", status = "Queued" },
    { name = "FARM03", door = "SUB2", status = "Ready" },
    { name = "FARM04", door = "SUB2", status = "Failed" },
    { name = "FARM05", door = "A1", status = "Ready" },
    { name = "FARM06", door = "A2", status = "Ready" },
    { name = "FARM07", door = "B1", status = "Queued" },
    { name = "SEEDHUB", door = "VIP", status = "Ready" },
    { name = "VEND01", door = "SHOP", status = "Ready" },
    { name = "BLAST99", door = "-", status = "Failed" },
    { name = "BANKWL", door = "VAULT", status = "Ready" },
}

local SAMPLE_PACKS = {
    { label = "World Lock", code = "world_lock", price = "2000g" },
    { label = "Small Seed Pack", code = "small_seed_pack", price = "100g" },
    { label = "Rare Seed Pack", code = "rare_seed_pack", price = "500g" },
    { label = "Surgery Pack", code = "surg_pack", price = "12000g" },
    { label = "Crime Pack", code = "crime_pack", price = "5000g" },
    { label = "Fishing Pack", code = "fishing_pack", price = "5000g" },
    { label = "Geiger Charger", code = "geiger_charger", price = "15000g" },
    { label = "City Pack", code = "city_pack", price = "10000g" },
    { label = "Signal Jammer", code = "signal_jammer", price = "2000g" },
    { label = "Vending Machine", code = "vending_machine", price = "8000g" },
    { label = "Door Mover", code = "door_mover", price = "5000g" },
    { label = "Change Address", code = "change_address", price = "20000g" },
}

-- ── Helpers ──

local function logUI(msg)
    if log then
        pcall(log, "`9[Native UI] `0" .. tostring(msg))
    end
end

local function toastUI(msg)
    if sendNotification then
        pcall(sendNotification, tostring(msg))
    end
end

local function safeEditValue(alias, val)
    if editValue then
        pcall(editValue, alias, val)
    end
end

local function escapeJsonStr(s)
    return tostring(s or ""):gsub("\\", "\\\\"):gsub('"', '\\"'):gsub("\n", "\\n"):gsub("\r", "")
end

local function encodeJsonRows(rows)
    local out = {}
    for _, row in ipairs(rows) do
        if type(row) == "table" then
            local cols = {}
            for _, col in ipairs(row) do
                table.insert(cols, '"' .. escapeJsonStr(col) .. '"')
            end
            table.insert(out, "[" .. table.concat(cols, ",") .. "]")
        else
            table.insert(out, '"' .. escapeJsonStr(row) .. '"')
        end
    end
    return "[" .. table.concat(out, ",") .. "]"
end

local function refreshDisplayList(alias, rows)
    safeEditValue(alias, encodeJsonRows(rows))
end

local function statusIconName(status)
    local low = tostring(status or ""):lower()
    if low == "ready" or low == "done" then
        return "Verified"
    elseif low == "failed" or low == "gagal" then
        return "Error"
    end
    return "Info"
end

-- ── Status & List Updaters ──

local function buildWorldRows()
    local rows = {}
    for i, w in ipairs(SAMPLE_WORLDS) do
        table.insert(rows, {
            string.format("%d. %s:%s:%s", i, w.name, w.door, w.status),
            string.format("World: %s | Door: %s | Status: %s", w.name, w.door, w.status),
        })
    end
    return rows
end

local function refreshListSummary()
    local readyCount, queuedCount, failedCount = 0, 0, 0
    for _, w in ipairs(SAMPLE_WORLDS) do
        local st = tostring(w.status or ""):lower()
        if st == "ready" then
            readyCount = readyCount + 1
        elseif st == "failed" then
            failedCount = failedCount + 1
        else
            queuedCount = queuedCount + 1
        end
    end
    refreshDisplayList("ex_list_summary", {
        { "Total Worlds: " .. tostring(#SAMPLE_WORLDS), string.format("Ready: %d | Queued: %d | Failed: %d", readyCount, queuedCount, failedCount) },
        { "Active World: " .. (STATE.save_world ~= "" and STATE.save_world or "(Kosong)"), "Active Pack: " .. STATE.pack_code },
    })
end

local function refreshLiveStatus()
    local modeLabel = STATE.fast_mode and "FAST" or (STATE.safe_mode and "SAFE" or "NORMAL")
    local stateTitle = STATE.running and ("STATUS: RUNNING (" .. modeLabel .. ")") or ("STATUS: STANDBY (" .. modeLabel .. ")")
    local worldTxt = (STATE.save_world ~= "") and STATE.save_world or "(Kosong)"
    local targetTxt = (STATE.target_count > 0) and tostring(STATE.target_count) or "0 (Max Gems)"

    local rows = {
        { stateTitle, string.format("Drop: %s | Anti-Take: %s | Delay: %dms", STATE.auto_drop and "ON" or "OFF", STATE.anti_take and "ON" or "OFF", STATE.action_delay) },
        { "Save World: " .. worldTxt, "Pack: " .. STATE.pack_code .. " | Target: " .. targetTxt },
    }
    if STATE.save_world == "" then
        table.insert(rows, { "PERINGATAN KONDISI KHUSUS", "Save World kosong: maks 200 item & Auto Drop nonaktif" })
    elseif STATE.target_count == 0 then
        table.insert(rows, { "INFO TARGET UNLIMITED", "Target = 0: beli terus sampai gems habis" })
    end
    refreshDisplayList("ex_status_list", rows)
    refreshListSummary()
end

-- ── Clean Native UI Builder (All Forms via Popups) ──

local function buildShowcaseUI()
    if not (UserInterface and UserInterface.new and addIntoModule) then
        logUI("`4UserInterface API tidak ditemukan.")
        return
    end

    if addCategory then
        pcall(addCategory, MODULE_CATEGORY, "Dashboard")
    end

    -- Tab 1: Clean Dashboard (Control + Kotak Status + Popup Forms)
    local uiMain = UserInterface.new("1. Dashboard", "Dashboard")
    uiMain:addLabelApp("Boren Clean UI (Via Popups)", "Dashboard")
    uiMain:addToggleButton("Start / Stop", STATE.running, "ex_run")
    uiMain:addDisplayList("Status Box", "[]", "ex_status_list")
    uiMain:addDivider()

    if uiMain.addDialog then
        local dlgWorld = uiMain:addDialog("World & Drop", "Isi Save World, Auto Drop, Anti-Take", {})
        if dlgWorld and dlgWorld.menu then
            if uiMain.addChildInputString then
                uiMain:addChildInputString(dlgWorld.menu, "Save World", STATE.save_world, "World", "WORLD:DOOR", "Public", "ex_pop_world")
            end
            if uiMain.addChildTooltip then
                uiMain:addChildTooltip(dlgWorld.menu, "Warning", "Jika kosong, maksimal 200 item tanpa auto-drop.", "Error", false)
            end
            if uiMain.addChildToggle then
                uiMain:addChildToggle(dlgWorld.menu, "Auto Drop", STATE.auto_drop, "ex_auto_drop")
                uiMain:addChildToggle(dlgWorld.menu, "Anti-Take", STATE.anti_take, "ex_anti_take")
            end
            if uiMain.addChildTooltip then
                uiMain:addChildTooltip(dlgWorld.menu, "Warning", "Anti-Take mengunci collect saat proses drop berlangsung.", "Error", false)
            end
            if uiMain.addChildButton then
                uiMain:addChildButton(dlgWorld.menu, "Apply World", "ex_btn_apply_world")
            end
        end

        local dlgBuy = uiMain:addDialog("Buy & Mode", "Atur Pack, Target, Fast / Safe Mode", {})
        if dlgBuy and dlgBuy.menu then
            if uiMain.addChildInputString then
                uiMain:addChildInputString(dlgBuy.menu, "Pack Code", STATE.pack_code, "Code", "world_lock", "ShoppingBag", "ex_pack_code")
            end
            if uiMain.addChildInputInt then
                uiMain:addChildInputInt(dlgBuy.menu, "Buy Target", tostring(STATE.target_count), "Target", "0 = Max Gems", "Flag", "ex_target")
            end
            if uiMain.addChildTooltip then
                uiMain:addChildTooltip(dlgBuy.menu, "Warning", "Isi 0 jika ingin beli terus sampai gems habis.", "Error", false)
            end
            if uiMain.addChildToggle then
                uiMain:addChildToggle(dlgBuy.menu, "Fast Mode", STATE.fast_mode, "ex_fast_mode")
                uiMain:addChildToggle(dlgBuy.menu, "Safe Mode", STATE.safe_mode, "ex_safe_mode")
            end
            if uiMain.addChildTooltip then
                uiMain:addChildTooltip(dlgBuy.menu, "Warning", "Safe Mode otomatis mengaktifkan Anti-Take & delay 600ms.", "Error", false)
            end
            if uiMain.addChildButton then
                uiMain:addChildButton(dlgBuy.menu, "Apply Buy", "ex_btn_apply_buy")
            end
        end

        local dlgDelay = uiMain:addDialog("Delay & Item", "Atur Delay (ms) dan Target Item", {})
        if dlgDelay and dlgDelay.menu then
            if uiMain.addChildSlider then
                uiMain:addChildSlider(dlgDelay.menu, "Delay (ms)", 100, 1500, STATE.action_delay, 50, false, "ex_delay")
            end
            if uiMain.addChildInputInt then
                uiMain:addChildInputInt(dlgDelay.menu, "Delay Manual", tostring(STATE.action_delay), "ms", "100 - 1500", "Timer", "ex_delay_input")
            end
            if uiMain.addChildItemPicker then
                uiMain:addChildItemPicker(dlgDelay.menu, "Target Item", "World Lock", tostring(STATE.item_id), "ex_item_picker")
            end
            if uiMain.addChildButton then
                uiMain:addChildButton(dlgDelay.menu, "Apply Delay", "ex_btn_apply_delay")
            end
        end
    end

    -- Tab 2: Clean Lists & Status Popups
    local uiList = UserInterface.new("2. Lists", "List")
    uiList:addLabelApp("World & Pack Popups", "List")
    uiList:addDisplayList("Summary Box", "[]", "ex_list_summary")
    uiList:addDivider()

    if uiList.addDialog then
        local dlgAdd = uiList:addDialog("Add World", "Tambah baris format world:id_door:status", {})
        if dlgAdd and dlgAdd.menu then
            if uiList.addChildInputString then
                uiList:addChildInputString(dlgAdd.menu, "World Line", STATE.world_line_buf, "Format", "WORLD:DOOR:Ready", "Public", "ex_world_line_input")
            end
            if uiList.addChildTooltip then
                uiList:addChildTooltip(dlgAdd.menu, "Format Input", "Gunakan world:id_door:status (contoh: FARM9:D1:Ready).", "Info", false)
            end
            if uiList.addChildButton then
                uiList:addChildButton(dlgAdd.menu, "+ Add World", "ex_btn_add_item")
                uiList:addChildButton(dlgAdd.menu, "Reset Sample List", "ex_btn_reset_list")
            end
        end

        if uiList.addChildTooltip then
            local dlgStatusCards = uiList:addDialog("World Status Cards", "Kotak status tiap world (Ready / Queued / Failed)", {})
            if dlgStatusCards and dlgStatusCards.menu then
                for idx, w in ipairs(SAMPLE_WORLDS) do
                    local title = string.format("%d. %s:%s", idx, w.name, w.door)
                    local sub = string.format("Status: %s", tostring(w.status):upper())
                    uiList:addChildTooltip(dlgStatusCards.menu, title, sub, statusIconName(w.status), true)
                end
                if uiList.addChildButton then
                    uiList:addChildButton(dlgStatusCards.menu, "Refresh Summary", "ex_btn_refresh_summary")
                end
            end
        end

        if uiList.addChildToggle then
            local dlgSelectWorlds = uiList:addDialog("Select Worlds", "Pilih world aktif via switch (" .. tostring(#SAMPLE_WORLDS) .. ")", {})
            if dlgSelectWorlds and dlgSelectWorlds.menu then
                for idx, w in ipairs(SAMPLE_WORLDS) do
                    local lbl = string.format("%d. %s:%s:%s", idx, w.name, w.door, w.status)
                    uiList:addChildToggle(dlgSelectWorlds.menu, lbl, idx <= 2, "ex_pw_tgl_" .. tostring(idx))
                    STATE.selected_worlds[idx] = (idx <= 2)
                end
                if uiList.addChildButton then
                    uiList:addChildButton(dlgSelectWorlds.menu, "Apply Selected", "ex_pw_apply")
                end
            end

            local dlgPacks = uiList:addDialog("Pack Catalog", "Pilih pack (" .. tostring(#SAMPLE_PACKS) .. ")", {})
            if dlgPacks and dlgPacks.menu then
                for idx, pk in ipairs(SAMPLE_PACKS) do
                    local lbl = string.format("%s (%s)", pk.label, pk.price)
                    uiList:addChildToggle(dlgPacks.menu, lbl, idx == STATE.selected_pack_idx, "ex_pp_tgl_" .. tostring(idx))
                end
                if uiList.addChildButton then
                    uiList:addChildButton(dlgPacks.menu, "Confirm Pack", "ex_pp_apply")
                end
            end
        end
    end

    uiList:addDivider()
    uiList:addDisplayList("World Queue (Live)", "[]", "ex_world_queue")

    pcall(addIntoModule, uiMain:generateJSON(), MODULE_CATEGORY)
    pcall(addIntoModule, uiList:generateJSON(), MODULE_CATEGORY)

    refreshLiveStatus()
    refreshDisplayList("ex_world_queue", buildWorldRows())
end

-- ── Event Handlers ──

local function handleShowcaseValue(valType, name, value)
    if STATE.syncing_ui then
        return
    end
    local key = tostring(name or "")
    local isTrue = (value == true or value == "true" or value == 1)

    local function withSync(fn)
        STATE.syncing_ui = true
        local ok, err = pcall(fn)
        STATE.syncing_ui = false
        if not ok then
            logUI("Sync error: " .. tostring(err))
        end
    end

    if key == "ex_run" then
        STATE.running = isTrue
        toastUI(isTrue and "Showcase: RUNNING" or "Showcase: STANDBY")
        logUI("Start/Stop -> " .. tostring(STATE.running))
        refreshLiveStatus()
    elseif key == "ex_auto_drop" then
        STATE.auto_drop = isTrue
        logUI("Auto Drop -> " .. tostring(STATE.auto_drop))
        refreshLiveStatus()
    elseif key == "ex_anti_take" then
        STATE.anti_take = isTrue
        logUI("Anti-Take -> " .. tostring(STATE.anti_take))
        refreshLiveStatus()
    elseif key == "ex_fast_mode" then
        STATE.fast_mode = isTrue
        if isTrue then
            STATE.safe_mode = false
            STATE.action_delay = 150
            withSync(function()
                safeEditValue("ex_safe_mode", false)
                safeEditValue("ex_delay", 150)
                safeEditValue("ex_delay_input", "150")
            end)
            toastUI("Fast Mode ON -> Delay 150ms")
        end
        logUI("Fast Mode -> " .. tostring(STATE.fast_mode))
        refreshLiveStatus()
    elseif key == "ex_safe_mode" then
        STATE.safe_mode = isTrue
        if isTrue then
            STATE.fast_mode = false
            STATE.anti_take = true
            STATE.action_delay = 600
            withSync(function()
                safeEditValue("ex_fast_mode", false)
                safeEditValue("ex_anti_take", true)
                safeEditValue("ex_delay", 600)
                safeEditValue("ex_delay_input", "600")
            end)
            toastUI("Safe Mode ON -> Anti-Take ON & Delay 600ms")
        end
        logUI("Safe Mode -> " .. tostring(STATE.safe_mode))
        refreshLiveStatus()
    elseif key == "ex_pop_world" then
        STATE.save_world = tostring(value or ""):gsub("^%s+", ""):gsub("%s+$", "")
        withSync(function()
            if STATE.save_world == "" and STATE.auto_drop then
                STATE.auto_drop = false
                safeEditValue("ex_auto_drop", false)
                toastUI("Save World kosong: Auto Drop OFF")
            end
        end)
        logUI("Save World -> " .. (STATE.save_world ~= "" and STATE.save_world or "(Kosong)"))
        refreshLiveStatus()
    elseif key == "ex_pack_code" then
        STATE.pack_code = tostring(value or "")
        logUI("Pack Code -> " .. STATE.pack_code)
        refreshLiveStatus()
    elseif key == "ex_target" then
        STATE.target_count = math.max(0, math.floor(tonumber(value) or 0))
        withSync(function()
            safeEditValue("ex_target", tostring(STATE.target_count))
        end)
        logUI("Buy Target -> " .. tostring(STATE.target_count))
        refreshLiveStatus()
    elseif key == "ex_delay" then
        local d = math.max(100, math.min(1500, math.floor(tonumber(value) or 250)))
        STATE.action_delay = d
        withSync(function()
            safeEditValue("ex_delay_input", tostring(d))
        end)
        logUI("Delay Slider -> " .. tostring(d) .. " ms")
        refreshLiveStatus()
    elseif key == "ex_delay_input" then
        local d = math.max(100, math.min(1500, math.floor(tonumber(value) or 250)))
        STATE.action_delay = d
        withSync(function()
            safeEditValue("ex_delay", d)
            safeEditValue("ex_delay_input", tostring(d))
        end)
        logUI("Delay Manual -> " .. tostring(d) .. " ms")
        refreshLiveStatus()
    elseif key == "ex_btn_apply_world" then
        toastUI("World disimpan: " .. (STATE.save_world ~= "" and STATE.save_world or "(Kosong)"))
        refreshLiveStatus()
    elseif key == "ex_btn_apply_buy" then
        toastUI("Buy disimpan: " .. STATE.pack_code .. " x" .. tostring(STATE.target_count))
        refreshLiveStatus()
    elseif key == "ex_btn_apply_delay" then
        toastUI("Delay disimpan: " .. tostring(STATE.action_delay) .. " ms")
        refreshLiveStatus()
    elseif key == "ex_world_line_input" then
        STATE.world_line_buf = tostring(value or ""):gsub("^%s+", ""):gsub("%s+$", "")
    elseif key == "ex_btn_add_item" then
        local raw = STATE.world_line_buf
        if raw == "" and getValue then
            local okG, v = pcall(getValue, 2, "ex_world_line_input")
            if okG and type(v) == "string" then
                raw = v:gsub("^%s+", ""):gsub("%s+$", "")
            end
        end
        local wName, wDoor, wStatus = raw:match("^([^:|]+)[:|]([^:|]*)[:|]?(.*)$")
        if not wName or wName == "" then
            if raw ~= "" then
                wName, wDoor, wStatus = raw, "-", "Ready"
            else
                local n = #SAMPLE_WORLDS + 1
                wName, wDoor, wStatus = "EXTRA" .. tostring(n), "D1", "Ready"
            end
        end
        if not wDoor or wDoor == "" then wDoor = "-" end
        if not wStatus or wStatus == "" then wStatus = "Ready" end
        table.insert(SAMPLE_WORLDS, { name = wName:upper(), door = wDoor:upper(), status = wStatus })
        STATE.world_line_buf = ""
        safeEditValue("ex_world_line_input", "")
        refreshDisplayList("ex_world_queue", buildWorldRows())
        refreshListSummary()
        toastUI("Ditambah: " .. wName:upper() .. ":" .. wDoor:upper() .. ":" .. wStatus)
        logUI("World Queue ditambah -> " .. wName:upper() .. ":" .. wDoor:upper() .. ":" .. wStatus)
    elseif key == "ex_btn_reset_list" then
        while #SAMPLE_WORLDS > 12 do
            table.remove(SAMPLE_WORLDS)
        end
        refreshDisplayList("ex_world_queue", buildWorldRows())
        refreshListSummary()
        toastUI("List di-reset ke 12 sample world")
        logUI("World Queue di-reset.")
    elseif key == "ex_btn_refresh_summary" then
        refreshListSummary()
        toastUI("Summary diperbarui")
    elseif key:match("^ex_pw_tgl_%d+$") then
        local idx = tonumber(key:match("^ex_pw_tgl_(%d+)$"))
        if idx and SAMPLE_WORLDS[idx] then
            STATE.selected_worlds[idx] = isTrue
            logUI("World switch: " .. SAMPLE_WORLDS[idx].name .. " -> " .. tostring(isTrue))
        end
    elseif key == "ex_pw_apply" then
        local picked = {}
        for i, w in ipairs(SAMPLE_WORLDS) do
            if STATE.selected_worlds[i] then
                table.insert(picked, w.name)
            end
        end
        toastUI("World dipilih: " .. tostring(#picked))
        logUI("World terpilih (" .. tostring(#picked) .. "): " .. (#picked > 0 and table.concat(picked, ", ") or "(kosong)"))
    elseif key:match("^ex_pp_tgl_%d+$") then
        local idx = tonumber(key:match("^ex_pp_tgl_(%d+)$"))
        if idx and SAMPLE_PACKS[idx] and isTrue then
            STATE.selected_pack_idx = idx
            STATE.pack_code = SAMPLE_PACKS[idx].code
            withSync(function()
                for j = 1, #SAMPLE_PACKS do
                    if j ~= idx then
                        safeEditValue("ex_pp_tgl_" .. tostring(j), false)
                    end
                end
                safeEditValue("ex_pack_code", STATE.pack_code)
            end)
            refreshLiveStatus()
            logUI("Pack switch -> " .. SAMPLE_PACKS[idx].label .. " [" .. STATE.pack_code .. "]")
        end
    elseif key == "ex_pp_apply" then
        local pk = SAMPLE_PACKS[STATE.selected_pack_idx]
        toastUI("Pack: " .. (pk and pk.label or STATE.pack_code))
        logUI("Confirm Pack -> " .. (pk and (pk.label .. " (" .. pk.code .. ")") or STATE.pack_code))
        refreshLiveStatus()
    elseif key ~= "" then
        logUI(key .. " -> " .. tostring(value))
    end
end

function OnValue(a, b, c)
    local t, n, v = a, b, c
    if type(a) == "string" and c == nil then
        t, n, v = 0, a, b
    end
    handleShowcaseValue(t, n, v)
end
onValue = OnValue

local ALL_SHOWCASE_ALIASES = {
    "ex_run", "ex_auto_drop", "ex_anti_take", "ex_fast_mode", "ex_safe_mode",
    "ex_pop_world", "ex_pack_code", "ex_target", "ex_delay", "ex_delay_input", "ex_item_picker",
    "ex_btn_apply_world", "ex_btn_apply_buy", "ex_btn_apply_delay",
    "ex_world_line_input", "ex_btn_add_item", "ex_btn_reset_list", "ex_btn_refresh_summary",
    "ex_pw_apply", "ex_pp_apply",
}
for idx = 1, #SAMPLE_WORLDS do
    table.insert(ALL_SHOWCASE_ALIASES, "ex_pw_tgl_" .. tostring(idx))
end
for idx = 1, #SAMPLE_PACKS do
    table.insert(ALL_SHOWCASE_ALIASES, "ex_pp_tgl_" .. tostring(idx))
end

buildShowcaseUI()

if addHook then
    pcall(addHook, OnValue, "onvalue")
end
if setOnValue then
    for _, aliasName in ipairs(ALL_SHOWCASE_ALIASES) do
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
logUI("Showcase Clean UI siap! Buka menu '" .. MODULE_CATEGORY .. "' di GrowLauncher.")
