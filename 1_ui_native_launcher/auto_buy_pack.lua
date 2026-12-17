local _BP = {}
local PREF_STORE = nil
local LOCAL_CFG_STORE = {}

do
    if Preferences and Preferences.new then
        local ok, p = pcall(function() return Preferences:new("boren_buy_pack.json") end)
        if ok and p then PREF_STORE = p end
    end
    if not PREF_STORE then
        local okReq, PrefMod = pcall(require, "Preferences")
        if okReq and PrefMod and PrefMod.new then
            local ok, p = pcall(function() return PrefMod:new("boren_buy_pack.json") end)
            if ok and p then PREF_STORE = p end
        end
    end
end

local function getConfigTxtPaths()
    local paths = {
        "/storage/emulated/0/Download/boren_bp_config.txt",
        "/storage/emulated/0/Android/media/launcher.powerkuy.growlauncher/ScriptLua/boren_bp_config.txt",
        "/storage/emulated/0/Android/data/launcher.powerkuy.growlauncher/files/ScriptLua/boren_bp_config.txt",
    }
    if os and os.getenv then
        local up = os.getenv("USERPROFILE")
        if up and up ~= "" then
            table.insert(paths, up:gsub("\\", "/") .. "/Downloads/boren_bp_config.txt")
        end
    end
    table.insert(paths, "boren_bp_config.txt")
    return paths
end

do
    if io and io.open then
        for _, p in ipairs(getConfigTxtPaths()) do
            local ok, fh = pcall(io.open, p, "r")
            if ok and fh then
                local okR, raw = pcall(function() local s = fh:read("*a"); fh:close(); return s end)
                if okR and type(raw) == "string" and raw ~= "" then
                    for line in raw:gmatch("[^\r\n]+") do
                        local k, v = line:match("^([^=]+)=(.*)$")
                        if k then
                            LOCAL_CFG_STORE[k:gsub("^%s+", ""):gsub("%s+$", "")] = v:gsub("^%s+", ""):gsub("%s+$", "")
                        end
                    end
                    break
                end
            end
        end
    end
end

local function loadPref(key, defaultVal)
    if PREF_STORE and PREF_STORE.get then
        local ok, val = pcall(function() return PREF_STORE:get(key, defaultVal) end)
        if ok and val ~= nil then return val end
    end
    if LOCAL_CFG_STORE[key] ~= nil then
        local raw = LOCAL_CFG_STORE[key]
        if type(defaultVal) == "number" then return tonumber(raw) or defaultVal
        elseif type(defaultVal) == "boolean" then return (raw == "true" or raw == "1")
        else return tostring(raw) end
    end
    return defaultVal
end

local function savePrefs(cfg)
    for k, v in pairs(cfg) do
        local tv = type(v)
        if tv == "string" or tv == "number" or tv == "boolean" then
            LOCAL_CFG_STORE[k] = tostring(v)
            if PREF_STORE and PREF_STORE.set then
                pcall(function() PREF_STORE:set(k, v) end)
            end
        end
    end
    if PREF_STORE and PREF_STORE.save then
        pcall(function() PREF_STORE:save() end)
    end
    local lines = {}
    for k, v in pairs(LOCAL_CFG_STORE) do
        table.insert(lines, tostring(k) .. "=" .. tostring(v))
    end
    table.sort(lines)
    local outStr = table.concat(lines, "\n") .. "\n"
    if io and io.open then
        for _, p in ipairs(getConfigTxtPaths()) do
            local ok, fh = pcall(io.open, p, "w")
            if ok and fh then
                pcall(function() fh:write(outStr); fh:close() end)
            end
        end
    end
    if writeToLocal then pcall(writeToLocal, "boren_bp_config.txt", outStr) end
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
    "https://raw.githubusercontent.com/rendhi69/ui_growlauncher/main/1_ui_native_launcher/debugpack.txt",
    "https://cdn.jsdelivr.net/gh/rendhi69/ui_growlauncher@main/1_ui_native_launcher/debugpack.txt",
    "https://raw.githubusercontent.com/rendhi69/data-_id_item/main/debugpack.txt",
    "https://cdn.jsdelivr.net/gh/rendhi69/data-_id_item@main/debugpack.txt",
    "https://raw.githubusercontent.com/rendhi69/data-_id_item/refs/heads/main/debugpack.txt",
    "https://fastly.jsdelivr.net/gh/rendhi69/data-_id_item@main/debugpack.txt",
}

local FALLBACK_MINIMAL_PACKS = [=[
5-pack of Grow Spray Fertilizer:grow_spray:200:228
Adventure Pack:adventure_pack:20000:4780,1704,1692,1698,1696,1702,1694,4706,4704,1706,1684,1682
Advertisers Pack:anzu_pack1:10000:10874,10872,10870,10876
Alien Scanner Pack:alien_scanner:35000:11406
Ambulance:ambulance:25000:1272
Antigravity Generator:antigravity_generator:450000:4992
Astro Pack:astro_pack:5000:1152,1154,1130,1128,1160,1162,1164,1146,1144,1142,1140,1148
B.O.O Training Pack:boo_pack:10000:3710,3714,3716,3720
Bag Of Mutant Mixers:gross_mixers:10000:8396,8398,8392,8394,8390,9102,9104,9106,9108
Basic Splicing Kit:basic_splice:200:101,21,1139,381,17,57,13,3567,11
Beach Blast Bingo:summer_pack:20000:834,836,830,11044,12352
Beach Party Ticket:beach_party_ticket:5000:12266
Beach Party Training Ticket:beach_party_ticket_tacky:500:13596
Big Lock:big_lock:200:204
Bountiful Blast:bountiful_blast:5000:8738
Bountiful Seed Pack:bountiful_seed_pack:1000:8970
Builder Locks:builders_lock:50000:4994
Building Block Machine:building_blocks_machine:8000:8196
Carrot Sword:carrot_sword:15000:2908
Cave Blast:cave_blast:30000:3562
Change Of Addres:change_addr:20000:2580
Chemsynth Pack:chemsynth:10000:4442,4434,4440,4438,4436,4432,4430
Cinema Pack:cinema_pack:6000:1596,1608,1606,1604,1600,1598,1594,1590,1592,1588
City Pack:city_pack:8000:994,986,992,990,996,998,988,1004,1006,1002,1008
Clothes Pack:clothes:50:370,3578,372,374,42,40,130,270,236,142,694,10034,140,76,48,34,36,122,238,66,38,90,208,272,144,2938,354,138,214,11202,342,1846,210,234
Clothes Pack (alt ID):clothes_pack:50:234,210,1846,342,11202,214,138,354,2938,144,272,208,90,38,66,238,122,36,34,44,48,76,140,10034,694,142,236,270,130,40,68,42,374,372,3578,370
Composer's Pack:music_pack:5000:418,416,414,426,424,422,420,412
Contact Lens Pack:contact_lenses:15000:6676,6674,6672,6670,6678
Cracker's:crackers:12500:5402
Crime Wave:crime_wave:5000:2320,2322,2324,2326,2328,2292,2294,2296,2298,2300,2332,2334,2336,2338,2340,2308,2310,2312,2314,2316,2382
CyBlocks Command Pack:robot_command_pack:2000:5704,5702,5698,5700,5696,5694,5690,5692,5688,5686,5682,5684,5680,5678,5676,5672,5674
CyBlocks Starter Pack:robot_starter_pack:5000:5668,5680,5676,5672,5678,5674
CyBot Pack:robot_pack:15000:5670,5710,5708
Dabstep Low Top Sneakers:dabstep_shoes:30000:6790
Dark Ticket:dark_ticket:6000:9018
Deluxe Grow Spray:deluxe_grow_spray:900:1778
Diamond Builder Bonanza:diamond_provider:45000:10450
DigiVend Machine:digi_vend:12000:9268
Door And Sign Hello Pack:door_pack:12:12,20
Door Mover:door_mover:5000:1404
Dragon Hand:dragon_hand:50000:900
Dungeon Pack:dungeon_pack:10000:692,696,694,690,688,686,684,682,680
EctoJuicer:ectojuicer:30000:6096
Education Pack:school_pack:5000:678,672,670,676,658,654,650,652,674,8872,8870,8876,8874
Eye Drop Pack:eye_drops:30000:5468,5466,5464,5462,5460,5458
Fantasy Pack:fantasy_pack:5000:583,596,598,606,608,604,594,600
Farm Pack:farm_pack:15000:866,872,880,884,888,886,890,892,894,896,898
Fashion Pack:fashion_pack:5000:11800,11206,10080,2672,2684,2660,2648,2708,2646
Fire Truck:fire_truck:50000:3068
Firefighter Pack:firefighter:10000:3072,3066,3052,3060,3056,3048
Fish Flakes:fish_flakes:7500:5536
Fish Medicine:fish_medicine:1500:5532
Fish Reviver:fish_reviver:5000:5534
Fish Train' Pack:fish_training_pack:10000:5536,5532,5530
Fishin' Pack:fishin_pack:10000:2912,2914,5522,5524,3044,3004,822,3002
Galactic Goodies:star_supplies:15000:6416,6520,6538,6522,6528,6540,6518,6530,6524,6536,6534,6532,6526
Game Pack:game_pack:50000:1658,1656,1622,1618,1616,1660
Gangland Style:gang_pack:5000:462,464,466,468,474,476,470,472,480,478
Garuda Chest:garuda_chest:25000:12566
Geiger Counter:geiger:25000:2204
Ghost Hunter's Pack:ghost_hunting:10000:13820
Gift Of Grow:growganoth:20000:10386
Growley Motorcycle:motorcycle:50000:1950
Harvest Blast:harvest_pack:10000:1060
Harvest Seed Crate:harvest_seed_pack:15000:13888
Home Pack:home_pack:50000:1474,1476,1478,1454,1472,1450,1480,1448,1482
Huge Lock:huge_lock:500:206
Imperial Starship Blast:starship_blast:10000:6420
Infernal Shades:infernal_shades:25000:12474
Little Red Corvette:corvette:25000:766
Mad Science Kit:science_pack:5000:918,920,924,914,916,930,904,12494,770,772,912,928
Mars Blast:mars_blast:15000:1136
Master Surgeon's Tools:surg_value_pack:45000:1270,4316,4310,1258,4312,4318,4308,1260,1268,4314,1264,1266,1262,4296
Mid-Pacific Owl:owl:30000:1540
Monkey On Your Back:monkey_on_back:50000:2900
Mooncake Magnificence:mooncake_mag:5000:10158
Mooncake Magnificence Sale:mooncake_sale:12500:10158
Offering Table:offering_alter_hoa:5000:12598
Painter's Pack:paintbrush:30000:3494,3480,3490,3488,3478,3492,3486,3482,3484
Paleontologist's Kit:paleo_kit:20000:4132,3932,3934,4128,3938
Pet Slime:pet_slime:100000:3166
Pinata Whistle:pinata_whistle:7500:722
Pineapple Guzzler Power Pack:pineapple_guzzler_pack:7500:10924,11002
Pleiadian Star Ship:star_ship:25000:760
Prehistoric Pack:prehistoric_pack:5000:1328,1324,1322,1326,1342,1340,1332,1334,1338,1330,1336
Pristine Bonesaw:pristine_forceps:3500:6250
Pristine Cultivator:pristine_cultivator:5000:6834
Pristine Hammer:pristine_hammer:5000:6238
Pristine Rolling:pristine_spatula:3500:7308
Pristine Scanner:pristine_scanner:5000:6940
Pristine Scythe:pristine_scythe:5000:6244
Pristine Trowel:pristine_trowel:5000:6828
Punch Jammer:punch_jammer:15000:1276
Racing Action Pack:race_pack:3500:486,484,482,410,430,428,496,356,488,490,494,492
Rare Clothes Pack:rare_clothes:500:250,1716,82,78,94,662,754,146,356,72,46,124,1720,92,1122,212,84,1722,1844,2718,70,4966,288,232,788,148,96,3932,448,98,134,50,74,1504,494,266,852,132,2954,3934,3060,3056,1800,88,2960,1022,2578,3164,86,302,1332,304,1116,6788,894,492,1690,316,1850,1718,1838,1032,1860,1026,3048,352,724,1590,798,488,1342,794,268,1502,8884,1858,594,3466,1314,1688,1312,3590,446,1856,1854,1516,1316,2700,4968,4964,6796,1862,310,290,296,6674,1864,4954,1476,896,1848,496,136,158,2958,2576,1954,152,1126,796,1524,2928,80,2934,150,1120,1142,1478,154,9356,452,258,2882,156,1140,3530,312,1124,890,1330,3052,294,1650,1652,348,1736,576,5016,1708,292,1146,1028,1762,600,11204
Rare Seed Pack:rare_seed:1000:2293,2295,2297,2299,2301,2305,2629,2309,2311,2313,2315,2317,2321,2323,2325,2327,2329,2333,2335,2337,2339,2341,2319,2331,2343,4697,2447,2519,2629,2727,231,487,483,2019,427,1757,2009,281,781,329,459,1041,421,2787,2789,1043,2797,181,613,65,4983,283,553,425,4635,987,627,2017,989,61,4639,973,3523,331,265,859,433,253,339,1105,439,4567,333,677,5673,1427,5603,183,10533,5731,7223,10833,6035,6813,1113,1047,653,2811,4703,1429,847,665,485,1613,833,2025,1775,3931,429,3831,423,437,1773,4767,1299,361,667,2815,3473,301,4637,5683,2709,415,955,461,861,9389,5467,2791,2815,1803,419,2027,685,555,741,10531,5729,7221,10831,6033,6811,621,6401,1107,359,3471,855,309,1685,1449,1309,441,1111,221,1431,3065,9307,1257,1501,1109,4641,3587,1103,417,743,431,3823,2949,1131,3825,727,5379,729,187,787,5459,3423,3261,3521,5461,3721,327,247,63,3479,445,4783,299,863,8935,1451,261,1871,1499,455,9391,683,1159,551,1745,411,3005,557,687,4799,559,4643,3899,1605,9309,567,565,1155,3827,1327,1767,993,1157,563,4721,115,1423,10515,1329,6545,287,669,777,5463,1655,1599,561,4585,3413,4745,1771,2011,1161,1729,3757,3753,321,3265,3263,623,775,6397,129,4667,759,3767,1529,6543,4707,3835,1435,651,8929,569,527,3287,1595,6063,2795,1003,1731,4943,4963,597,4669,1531,1523,625,4297,599,657,571,873,3755,2969,1725,4603,1447,3267,5375,1683
Red Bicycle:red_bicycle:30000:2974
Riding Raptor:raptor:25000:1320
Rockin' Pack:rockin_pack:9999:1726,1730,1728,1724,1720,1722,1732,1718,1714,1712,1710
Shop Pack:shop_pack:10000:1420,1434,1446,1430,1432,1428,1426,1422,1436
Signal Jammer:signal_jammer:2000:226
Silkworm:silkworn:7000:3316
Small Lock:small_lock:50:202
Small Seed Pack:5seed:100:5706
Small Seed Pack Collection:ssp_10_pack:1000:5706
Solar Collector:sollar_collector:8000:3078
Sportsball Pack:sportsball_pack:20000:13600,6676,6670,2906,2888,2884,2880,6672,2882,2878,2890,2886,6668,2894,2892,2898,2896,6674,2904,2902
StarBoard:starboard:30000:1740
Steampack:steampack:20000:3292,3280,3284,3282,3270,3260
Stick Horse:stick_horse:25000:1012
Superhero Pack:superhero:10000:6684,7148,2196,2200,2202,2198,2194,6694,2162,2164,2160,2158,6696,6686,2126,2128,2124,2122,6692,6682,2102,2104,2100,2098,2114,2116,2112,2110,6690,6680,2174,2176,2172,2170,2078,2080,2076,2074,6688,6678,2138,2140,2136,2134,2186,2188,2184,2182,2150,2152,2148,2146,2208
Surgery Starter Pack:surg_starter_pack:5000:1240,1256,1242,1244,1246,1248
Surgical Kit:surgical_kit:12000:1258,1260,1262,1264,1266,1268,1270,4308,4310,4312,4314,4316,4318,4296
SurgWorld Blast:surg_blast:15000:8556,8554,14668
Thanks Giving Bells:thanksgiving_bell:7599:7342
Thermonuclear Blast:thermo_blast:15000:1402
Tidal Shades:tidal_shades:25000:12476
Tiny Horsie:tiny_horsie:25000:592
Transmutabooth:transmutation_device:25000:9170
Treasure Blast:treasure_blast:10000:7588
Tropical Fruit Crate:tropical_fruits_crate:10000:13550
Tropical Panic Pack:tropical_panic_pack_0_0:18000:13550
Turkey Hunting Pack:thanksgiving_bell_pack:20000:7342,10192
Turtle Hat:nyan_hat:25000:574
Undersea Blast:undersea_blast:15000:1532
Unicorn Garland:unicorn:50000:1648
Valentine's Goodies:valentines:7500:3402,5664
Valentine's Weather:valentines_weather:10000:5654
Vegas Pack:vegas_pack:20000:798,796,794,758,756,754,456,752,1582,740,1922,1920,1924,1918,1916,743,747,749,744
Vending Hub-Checkout Counter:checkout_counter:50000:9270
Vending Machine:vending_machine:8000:2978
Verdant Shades:verdant_shades:25000:12478
Weather Machine-Arid:weather_arid:10000:946
Weather Machine-Background:weather_backgd:150000:5000
Weather Machine-Digital:digital_rain_weather:30000:6854
Weather Machine-Infinity:infinity_weather_machine:50000:10058
Weather Machine-Jungle:weather_jungle:20000:4776
Weather Machine-Night:weather_night:10000:934
Weather Machine-Rainy:weather_rainy:10000:984
Weather Machine-Stuff:weather_stuff:50000:3832
Weather Machine-Sunny:weather_sunny:1000:932
Weather Machine-Warp Speed:weather_warp:10000:1750
Well of Love:wishing_well:5000:10656
Wild West Pack:west_pack:8000:1016,1020,1048,1046,1044,1042,1040,1038,1032,1034,1036,1028,1026,1024,1030,1022
Winterfest calendar-2024:winterfest_calendar_2024:65000:15010
Wonder Provider:wonder_provider:50000:12680
World Lock:world_lock:2000:242
World Lock 10:world_lock_10_pack:20000:242
Zombie Jammer:zombie_jammer:15000:1278
]=]

local DEBUGPACK_CACHE_PATHS = {
    "debugpack.txt",
    "ScriptLua/debugpack.txt",
    "/storage/emulated/0/Download/debugpack.txt",
    "/storage/emulated/0/Android/media/launcher.powerkuy.growlauncher/ScriptLua/debugpack.txt",
    "/storage/emulated/0/Android/data/launcher.powerkuy.growlauncher/files/ScriptLua/debugpack.txt",
}

local CUSTOM_PACK_PATHS = {
    "/storage/emulated/0/Download/boren_custom_packs.txt",
    "/storage/emulated/0/Android/media/launcher.powerkuy.growlauncher/ScriptLua/boren_custom_packs.txt",
    "/storage/emulated/0/Android/data/launcher.powerkuy.growlauncher/files/ScriptLua/boren_custom_packs.txt",
    "ScriptLua/boren_custom_packs.txt",
    "boren_custom_packs.txt",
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

local function writeLocalFileAll(paths, content)
    local anyOk, firstPath, lastErr = false, nil, nil
    if not (io and io.open) then
        return false, nil, "io.open tidak tersedia di environment ini"
    end
    for _, p in ipairs(paths) do
        local ok, f, openErr = pcall(io.open, p, "w")
        if ok and f then
            local okW, writeErr = pcall(function() f:write(tostring(content or "")) end)
            pcall(function() f:close() end)
            if okW then
                anyOk = true
                if not firstPath then firstPath = p end
            else
                lastErr = tostring(writeErr or "gagal menulis isi file")
            end
        else
            lastErr = tostring(openErr or (not ok and f) or ("gagal membuka " .. tostring(p)))
        end
    end
    return anyOk, firstPath, lastErr
end

local function parsePackLineSmart(rawLine, isCustom)
    local ln = trimStr(rawLine)
    if ln == "" or ln:sub(1, 2) == "--" or ln:sub(1, 1) == "#" or ln == "]]" or ln:find("^packs%s*=") then
        return nil
    end
    ln = trimStr(ln:gsub("%]%]%s*$", ""))
    if ln == "" then return nil end

    local sep = ":"
    if (not ln:find(":", 1, true)) and ln:find("|", 1, true) then
        sep = "|"
    end

    local parts = {}
    local startIdx = 1
    while true do
        local pos = ln:find(sep, startIdx, true)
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
    local lowCode = code:lower()
    if code == "" or code == "0" or lowCode == "nil" or lowCode == "null" or lowCode == "false" then
        return nil
    end
    if title == "" or title == "0" then title = code end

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
        local okP, entry = pcall(parsePackLineSmart, line, isCustom)
        if okP and entry then
            upsertPackEntry(entry, isCustom == true)
            count = count + 1
        end
    end
    return count
end

local function serializeCustomPacks()
    local lines = {}
    for _, cp in ipairs(CUSTOM_PACKS) do
        table.insert(lines, string.format("%s:%s:%d:%s",
            sanitizeDialogText(cp.title),
            sanitizeDialogText(cp.code),
            math.floor(tonumber(cp.price) or 0),
            tostring(cp.ids or "")
        ))
    end
    if #lines == 0 then
        return "-- Boren Custom Packs (Format: Nama:DebugCode:HargaGems:ID1,ID2)\n"
    end
    return "-- Boren Custom Packs (Format: Nama:DebugCode:HargaGems:ID1,ID2)\n" .. table.concat(lines, "\n") .. "\n"
end

local function saveCustomPacksToLocal()
    local serialized = serializeCustomPacks()
    local okFile, savedPath, fileErr = writeLocalFileAll(CUSTOM_PACK_PATHS, serialized)
    local okWriteLocal = false
    if writeToLocal then
        local okWL = pcall(writeToLocal, "boren_custom_packs.txt", serialized)
        if okWL then okWriteLocal = true end
    end
    local singleParts = {}
    for _, cp in ipairs(CUSTOM_PACKS) do
        table.insert(singleParts, string.format("%s:%s:%d:%s",
            sanitizeDialogText(cp.title),
            sanitizeDialogText(cp.code),
            math.floor(tonumber(cp.price) or 0),
            tostring(cp.ids or "")
        ))
    end
    local singleStr = table.concat(singleParts, ";")
    LOCAL_CFG_STORE["custom_packs_raw"] = singleStr
    local okPref, prefErr = false, "Preferences store tidak tersedia"
    if PREF_STORE and PREF_STORE.set then
        local okSet, setErr = pcall(function() PREF_STORE:set("custom_packs_raw", singleStr) end)
        if okSet then
            okPref = true
            prefErr = nil
            if PREF_STORE.save then
                local okSv, svErr = pcall(function() PREF_STORE:save() end)
                if not okSv then
                    prefErr = tostring(svErr or "Preferences save gagal")
                end
            end
        else
            prefErr = tostring(setErr or "Preferences set gagal")
        end
    end
    local anySaved = (okFile == true) or (okWriteLocal == true) or (okPref == true)
    return anySaved, {
        ok_file        = (okFile == true),
        saved_path     = savedPath,
        file_err       = fileErr,
        ok_write_local = okWriteLocal,
        ok_pref        = okPref,
        pref_err       = prefErr,
    }
end

local function loadCustomPacksFromLocal()
    CUSTOM_PACKS = {}
    local rawTxt = readLocalFileAny(CUSTOM_PACK_PATHS)
    local loaded = 0
    local seenCustom = {}
    local dirtyInvalid = false
    local function ingestRaw(src)
        for line in tostring(src or ""):gmatch("[^;\r\n]+") do
            local trimLine = trimStr(line)
            if trimLine ~= "" and trimLine:sub(1, 1) ~= "#" then
                local entry = parsePackLineSmart(trimLine, true)
                if entry then
                    if not seenCustom[entry.code:lower()] then
                        seenCustom[entry.code:lower()] = true
                        table.insert(CUSTOM_PACKS, entry)
                        upsertPackEntry(entry, true)
                        loaded = loaded + 1
                    end
                else
                    dirtyInvalid = true
                end
            end
        end
    end
    ingestRaw(rawTxt)
    if loaded == 0 then
        ingestRaw(tostring(loadPref("custom_packs_raw", "") or ""))
    end
    if dirtyInvalid then
        saveCustomPacksToLocal()
    end
    return loaded
end

local function fetchDebugPacksFromGitHub()
    local fetchers = {}
    if type(fetch) == "function" then table.insert(fetchers, fetch) end
    if http and type(http.get) == "function" then table.insert(fetchers, http.get) end
    if client and type(client.fetch) == "function" then table.insert(fetchers, client.fetch) end
    if growtopia and type(growtopia.fetch) == "function" then table.insert(fetchers, growtopia.fetch) end
    if type(httpRequest) == "function" then table.insert(fetchers, httpRequest) end
    if #fetchers == 0 then return nil, "Fetcher tidak tersedia" end

    local stamp = "1"
    if os and type(os.time) == "function" then
        local okT, ts = pcall(os.time)
        if okT and ts then stamp = tostring(ts) end
    end

    for idx, baseUrl in ipairs(GITHUB_DEBUGPACK_URLS) do
        local candidates = (idx == 1) and { baseUrl .. "?v=" .. stamp, baseUrl } or { baseUrl }
        for _, url in ipairs(candidates) do
            for _, fFn in ipairs(fetchers) do
                local okF, res = pcall(fFn, url)
                if okF and res then
                    local body = nil
                    if type(res) == "string" then
                        body = res
                    elseif type(res) == "table" then
                        body = res.body or res.data or res.content or res[1]
                    end
                    if type(body) == "string" and #body > 80
                        and (not body:match("^404"))
                        and (not body:match("^Not Found"))
                        and (not body:match("^%s*<"))
                        and body:find(":", 1, true)
                    then
                        return body, url
                    end
                end
            end
        end
    end
    return nil, "Gagal fetch dari GitHub"
end

local function reloadAllPackSources(allowNetwork)
    PACK_CATALOG = {}
    PACK_BY_CODE = {}

    -- Selalu muat database bawaan terbaru (149 pack) sebagai basis
    pcall(loadPacksIntoCatalog, FALLBACK_MINIMAL_PACKS, false)
    local sourceTag = "Built-in"

    local ghRaw = nil
    if allowNetwork then
        local okNet, rawRes = pcall(fetchDebugPacksFromGitHub)
        if okNet and type(rawRes) == "string" then
            ghRaw = rawRes
        end
    end

    if ghRaw then
        pcall(loadPacksIntoCatalog, ghRaw, false)
        if #ghRaw >= #FALLBACK_MINIMAL_PACKS then
            pcall(writeLocalFileAny, DEBUGPACK_CACHE_PATHS, ghRaw)
        end
        sourceTag = "Online"
    else
        local cacheRaw = readLocalFileAny(DEBUGPACK_CACHE_PATHS)
        if type(cacheRaw) == "string" and #cacheRaw > 0 then
            pcall(loadPacksIntoCatalog, cacheRaw, false)
            sourceTag = "Cache Lokal"
        end
    end

    -- Muat custom pack milik user agar selalu berada di daftar teratas & prioritas
    local okC, cCount = pcall(loadCustomPacksFromLocal)
    return #PACK_CATALOG, (okC and tonumber(cCount) or #CUSTOM_PACKS), sourceTag
end

-- Muat database pack (GitHub + Custom Pack Lokal)
local initialTotalPacks, initialCustomCount, initialPackSrc = 0, 0, "Offline"
do
    local okReload, tCnt, cCnt, sTag = pcall(reloadAllPackSources, true)
    if okReload then
        initialTotalPacks = tonumber(tCnt) or #PACK_CATALOG
        initialCustomCount = tonumber(cCnt) or #CUSTOM_PACKS
        initialPackSrc = tostring(sTag or "Offline")
    else
        pcall(loadPacksIntoCatalog, FALLBACK_MINIMAL_PACKS, false)
        initialTotalPacks = #PACK_CATALOG
        initialCustomCount = #CUSTOM_PACKS
        initialPackSrc = "Offline"
    end
end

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
    detail               = string.format("%d pack + %d custom lokal siap!", initialTotalPacks, initialCustomCount),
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
    ignore_ui_sync       = false,
    cp_q_dirty           = false,
    cp_t_dirty           = false,
    cp_c_dirty           = false,
    cp_i_dirty           = false,
    cp_p_dirty           = false,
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

function _BP.showWarningPopup(title, msg, alias)
    local t = tostring(title or "Warning")
    local m = tostring(msg or "")
    notifyUser(m)
    if sendDialog then
        pcall(sendDialog, {
            title   = t,
            alias   = tostring(alias or "bp_warning_pop"),
            message = m,
            confirm = "Tutup",
        })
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
end

updateCustomPackList = function()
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

function _BP.hasAnyInvAt200(beforeSnap, trackedIDs)
    if not getInventory then return false, nil end
    local snap = snapshotInventory()
    for _, id in ipairs(trackedIDs or {}) do
        if (snap[id] or 0) >= 200 then
            return true, id
        end
    end
    if type(beforeSnap) == "table" then
        for id, amt in pairs(snap) do
            if amt >= 200 and (beforeSnap[id] or 0) < amt then
                return true, id
            end
        end
    end
    return false, nil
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
        for _, vt in ipairs({ 2, 5 }) do
            local ok, v = pcall(getValue, vt, alias)
            if ok and type(v) == "string" then
                local s = trimStr(v)
                if s ~= "" then return s end
                sawEmpty = true
            end
        end
        local ok0, v0 = pcall(getValue, alias)
        if ok0 and type(v0) == "string" then
            local s0 = trimStr(v0)
            if s0 ~= "" then return s0 end
            sawEmpty = true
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

local function classifyPackBucket(entry)
    if not entry then return 6 end
    if entry.is_custom then return 0 end
    local hay = (tostring(entry.title or "") .. " " .. tostring(entry.code or "")):lower()
    if hay:find("summer") or hay:find("beach_party") or hay:find("pineapple_guzzler")
        or hay:find("tropical") or hay:find("pinata") or hay:find("carrot_sword")
        or hay:find("harvest_") or hay:find("mooncake") or hay:find("thanksgiving")
        or hay:find("turkey") or hay:find("dark_ticket") or hay:find("growganoth")
        or hay:find("offering_alter") or hay:find("valentine") or hay:find("wishing_well")
        or hay:find("winterfest") or hay:find("garuda") or hay:find("dragon_hand")
        or hay:find("wonder_provider") or hay:find("crackers") or hay:find("carnival")
        or hay:find("halloween") or hay:find("easter") or hay:find("lunar")
        or hay:find("event") then
        return 1
    elseif hay:find("lock") or hay:find("door") or hay:find("vend") or hay:find("jammer")
        or hay:find("upgrade_backpack") or hay:find("checkout") or hay:find("change_addr")
        or hay:find("antigravity") or hay:find("building_blocks") or hay:find("advertiser")
        or hay:find("sign") then
        return 2
    elseif hay:find("seed") or hay:find("spray") or hay:find("splice") or hay:find("farm")
        or hay:find("weather") or hay:find("blast") then
        return 3
    elseif hay:find("surg") or hay:find("fish") or hay:find("crime") or hay:find("silkwor")
        or hay:find("geiger") or hay:find("zombie") or hay:find("boo_pack") or hay:find("ecto")
        or hay:find("ghost") or hay:find("chem") or hay:find("science") or hay:find("robot")
        or hay:find("steampack") or hay:find("firefighter") or hay:find("paleo")
        or hay:find("paintbrush") or hay:find("startopia") or hay:find("pristine") then
        return 4
    elseif hay:find("clothe") or hay:find("fashion") or hay:find("shade") or hay:find("lens")
        or hay:find("eye_drop") or hay:find("hat") or hay:find("gang") or hay:find("suit")
        or hay:find("ninja") or hay:find("rock") or hay:find("royal") or hay:find("shoes") then
        return 5
    end
    return 6
end

local function matchPackCategory(entry, catId)
    if not catId or catId == "" or catId == "all" then return true end
    if catId == "custom" then return entry.is_custom == true end
    local bNum = tonumber(catId)
    if bNum then return classifyPackBucket(entry) == bNum end
    return true
end

local function buildFilteredPackList(queryStr, catId)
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
        if matchPackCategory(item, catId) then
            local sc = scorePackMatch(item, q, words, isNumericQ)
            if sc then
                table.insert(scored, { item = item, score = sc, origIdx = origIdx })
            end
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
    local prevIgnore = STATE.ignore_ui_sync
    STATE.ignore_ui_sync = true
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
    STATE.ignore_ui_sync = prevIgnore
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

-- Legacy GT dialog helper replaced with Clean Native UI sendDialog popups
local function openPackPickerDialog(queryStr, catId)
    if queryStr ~= nil then
        CFG.shop_search = trimStr(queryStr)
        savePrefs(CFG)
    end
    local items = buildFilteredPackList(CFG.shop_search, catId)
    local lines = {}
    local limit = math.min(25, #items)
    for i = 1, limit do
        local it = items[i]
        local pTxt = (tonumber(it.price) or 0) > 0 and (tostring(it.price) .. "g") or "Store"
        table.insert(lines, string.format("%d. %s [%s] (%s | ID: %s)", i, sanitizeDialogText(it.title), sanitizeDialogText(it.code), pTxt, it.ids ~= "" and it.ids or "Auto"))
    end
    local msg = (#lines > 0) and table.concat(lines, "\n") or ("Tidak ada pack cocok untuk: " .. tostring(CFG.shop_search))
    if #items > limit then
        msg = msg .. string.format("\n\n...dan %d pack lainnya. Ketik kata lebih spesifik di Search Pack.", #items - limit)
    end
    if sendDialog then
        pcall(sendDialog, { title = string.format("Search Results (%d)", #items), alias = "bp_search_live_pop", message = msg })
    else
        notifyUser(string.format("Ditemukan %d pack.", #items))
    end
    return true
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
        if low:find("not enough gems") or low:find("don't have enough gems") or low:find("insufficient gems") or low:find("need more gems") then
            STATE.no_gems_flag = true
        elseif low:find("backpack is full") or low:find("inventory is full") or low:find("can't carry") or low:find("not enough space") or low:find("more space") then
            STATE.backpack_full_flag = true
        elseif low:find("unknown item") or low:find("cannot purchase") or low:find("not available") or low:find("invalid item") then
            STATE.unknown_pack_flag = true
        elseif low:find("purchased") or low:find("bought") or low:find("success") then
            STATE.buy_server_confirmed = true
        end
        if shouldSuppressStoreUI() then
            return true
        end
    elseif v1Low == "onconsolemessage" or v1Low == "ontextoverlay" then
        local cleanMsg = trimStr(payload:gsub("`.", ""))
        if STATE.running and cleanMsg ~= "" and (low:find("gem") or low:find("buy") or low:find("pack") or low:find("store") or low:find("wait") or low:find("full") or low:find("space") or low:find("unknown") or low:find("bought") or low:find("purchased")) then
            STATE.last_store_msg = cleanMsg
            logMsg("Server: " .. cleanMsg)
        end
        if low:find("not enough gems") or low:find("don't have enough gems") or low:find("insufficient gems") or low:find("need more gems") then
            STATE.no_gems_flag = true
        elseif low:find("backpack is full") or low:find("inventory is full") or low:find("can't carry") or low:find("not enough space") then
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

    if type(addHook) == "function" then
        pcall(addHook, onVariantHook, "onvariant")
        pcall(addHook, onVariantHook, "onVariant")
        pcall(addHook, onSendPacketHook, "onsendpacket")
        pcall(addHook, onSendPacketHook, "onSendPacket")
        pcall(addHook, onSendPacketRawHook, "onsendpacketraw")
        pcall(addHook, onSendPacketRawHook, "onSendPacketRaw")
    end
    if type(AddHook) == "function" then
        pcall(AddHook, onVariantHook, "onvariant")
        pcall(AddHook, onVariantHook, "onVariant")
        pcall(AddHook, onSendPacketHook, "onsendpacket")
        pcall(AddHook, onSendPacketHook, "onSendPacket")
        pcall(AddHook, onSendPacketRawHook, "onsendpacketraw")
        pcall(AddHook, onSendPacketRawHook, "onSendPacketRaw")
    end
    if type(applyHook) == "function" then pcall(applyHook) end
    if type(ApplyHook) == "function" then pcall(ApplyHook) end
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
        _BP.showWarningPopup("Warning", "Cari & pilih pack (atau isi Debug Pack) terlebih dahulu sebelum mulai!", "bp_err_input_pop")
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
        local itemTypeCnt = math.max(1, #itemIDs)
        local estTotalItems = maxBuyCap * itemTypeCnt
        if (not STATE.warned_cap_this_run) and (maxBuyCap > 200 or estTotalItems > 200 or #itemIDs > 1 or CFG.target_packs == 0) then
            STATE.warned_cap_this_run = true
            _BP.showWarningPopup(
                "Peringatan Kapasitas Backpack",
                string.format("Anda membeli '%s' (%d jenis ID terdeteksi, target %d pack) TANPA World Save / Auto Drop.\n\n1 pack dapat memberi lebih dari 1 jenis/jumlah item sehingga total item bisa melebihi 200 sebelum target selesai.\nBot akan otomatis berhenti jika backpack penuh atau item mencapai 200!", packCode, itemTypeCnt, maxBuyCap),
                "bp_warn_cap_pop"
            )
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
                _BP.showWarningPopup("Gagal Masuk World Save", "Gagal warp ke World Save '" .. dropW .. "'. Periksa nama world & Door ID!", "bp_err_warp_pop")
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
                    local gMsg = string.format("Gems habis! Sisa gems (%d) < harga pack (%d).", curGems, CFG.pack_price)
                    setStatus("Gems Habis", gMsg)
                    _BP.showWarningPopup("Gems Habis", gMsg .. "\nTotal pack dibeli: " .. tostring(STATE.packs_bought), "bp_no_gems_pop")
                    return true
                end
                return false
            end)() then
                break
            elseif STATE.no_gems_flag then
                local gMsg = "Gems tidak cukup / habis menurut respon server."
                setStatus("Gems Habis", gMsg)
                _BP.showWarningPopup("Gems Habis", gMsg .. "\nTotal pack dibeli: " .. tostring(STATE.packs_bought), "bp_no_gems_pop")
                break
            elseif STATE.unknown_pack_flag then
                local uMsg = "Kode debug '" .. packCode .. "' ditolak server!"
                setStatus("Pack Tidak Valid", uMsg)
                _BP.showWarningPopup("Pembelian Gagal", uMsg, "bp_bad_pack_pop")
                break
            else
                local checkThresh = nil
                if not doAutoDrop then
                    checkThresh = 200
                end
                local needDrop, fullId = hasReachedDropThreshold(itemIDs, checkThresh)
                local any200, any200Id = false, nil
                if not doAutoDrop then
                    any200, any200Id = _BP.hasAnyInvAt200(lastBeforeInv, itemIDs)
                end
                if STATE.backpack_full_flag or needDrop or any200 then
                    STATE.backpack_full_flag = false
                    local hitId = fullId or any200Id
                    if doAutoDrop then
                        if CFG.anti_retake then applyDropCollectGuard(true) end
                        setStatus("Drop Item", hitId and (getItemNameSafe(hitId) .. " mencapai batas drop, drop di " .. dropW) or "Tas penuh, drop di " .. dropW)
                        if not dropPackItemsToWorld(itemIDs) then
                            _BP.showWarningPopup("Gagal Drop", "Gagal drop item ke World Save '" .. dropW .. "' (tile penuh / gagal warp). Pembelian dihentikan!", "bp_err_drop_pop")
                            break
                        end
                        -- Tetap kunci anti-take setelah drop untuk siklus pembelian berikutnya!
                        if CFG.anti_retake then applyDropCollectGuard(true) end
                    else
                        local fullMsg = hitId
                            and ("Backpack penuh / item " .. getItemNameSafe(hitId) .. " mencapai 200 (tanpa World Save / Auto Drop OFF). Pembelian dihentikan otomatis!")
                            or "Backpack penuh (tanpa World Save / Auto Drop OFF). Pembelian dihentikan otomatis!"
                        setStatus("Backpack Full", fullMsg)
                        _BP.showWarningPopup("Backpack Full", fullMsg .. "\nPack dibeli: " .. tostring(STATE.packs_bought), "bp_full_stop_pop")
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
                            _BP.showWarningPopup("Pembelian Gagal", "Gagal beli pack '" .. packCode .. "':\n" .. errTxt, "bp_fail_buy_pop")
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
    STATE.warned_cap_this_run = false
    STATE.running = true
    updateStatusList()

    local function runner()
        local ok, err = pcall(runBuyPackLoop)
        if not ok then
            setStatus("Error", tostring(err))
            _BP.showWarningPopup("Error Buy Pack", tostring(err), "bp_err_run_pop")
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
-- 9. GROWLAUNCHER CLEAN NATIVE UI (COMPACT 5-PER-PAGE LIST + POPUPS)
-- ============================================================================
local function initBuyPackNativeUI()
    local selectedCustomIdx = nil
    local customPage = 1
    local visibleCustomMap = {}
    local visibleSearchMap = {}
    local registeredAliases = {}
    local activePackAlias = nil
    local activeSearchAlias = nil

    local ALL_BP_ALIASES = {
        "bp_run_power", "bp_shop_search", "bp_btn_filter_list", "bp_btn_open_search_popup",
        "bp_btn_view_status",
        "bp_pack_name", "bp_pack_price", "bp_target_packs",
        "bp_auto_learn", "bp_item_ids",
        "bp_drop_world", "bp_drop_door", "bp_btn_fill_cur_drop", "bp_drop_thresh",
        "bp_auto_drop", "bp_use_gl_drop", "bp_anti_retake", "bp_btn_set_drop_pos", "bp_btn_reset_drop_pos",
        "bp_max_stacks", "bp_delay_buy", "bp_delay_drop", "bp_delay_warp",
        "bp_custom_quick", "bp_custom_title", "bp_custom_code", "bp_custom_ids", "bp_custom_price",
        "bp_btn_add_custom_pack", "bp_btn_clear_custom_packs", "bp_btn_pick_custom_popup", "bp_btn_refresh_ui",
        "bp_cp_slot_1", "bp_cp_slot_2", "bp_cp_slot_3", "bp_cp_slot_4", "bp_cp_slot_5",
        "bp_cp_del_mode", "bp_btn_cp_apply", "bp_btn_cp_prev", "bp_btn_cp_next"
    }
    for s = 1, 15 do
        table.insert(ALL_BP_ALIASES, "bp_sr_" .. tostring(s))
    end
    for d = 1, math.max(160, #PACK_CATALOG + 40) do
        table.insert(ALL_BP_ALIASES, "bp_dp_" .. tostring(d))
    end

    local function registerSingleAlias(aliasName)
        if not setOnValue or not aliasName or aliasName == "" then return end
        if registeredAliases[aliasName] then return end
        registeredAliases[aliasName] = true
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

    local function selectPackFromUI(entry, clickedAlias)
        if not entry then return end
        local prevPack = activePackAlias
        local prevSearch = activeSearchAlias
        local prevIgnore = STATE.ignore_ui_sync
        STATE.ignore_ui_sync = true

        if clickedAlias:sub(1, 6) == "bp_dp_" then
            activePackAlias = clickedAlias
            activeSearchAlias = nil
            if prevPack and prevPack ~= clickedAlias and editToggle then
                pcall(editToggle, prevPack, false)
            end
            if prevSearch and editToggle then
                pcall(editToggle, prevSearch, false)
            end
        else
            activeSearchAlias = clickedAlias
            local realIdx = PACK_BY_CODE[tostring(entry.code or ""):lower()]
            local paired = realIdx and ("bp_dp_" .. tostring(realIdx)) or nil
            activePackAlias = paired
            if prevSearch and prevSearch ~= clickedAlias and editToggle then
                pcall(editToggle, prevSearch, false)
            end
            if prevPack and prevPack ~= paired and editToggle then
                pcall(editToggle, prevPack, false)
            end
            if paired and editToggle then
                pcall(editToggle, paired, true)
            end
        end

        STATE.ignore_ui_sync = prevIgnore
        applySelectedPack(entry)
    end

    local function buildBuyTabJSON()
        local uiBuy = UserInterface.new("1. Buy Pack", "ShoppingCart")
        uiBuy:addLabelApp("Boren Buy Pack", "ShoppingCart")
        uiBuy:addToggleButton("Start / Stop", STATE.running, "bp_run_power")

        if uiBuy.addDialog then
            -- 1. Kotak Search Pack (hasil hingga 15 teratas pakai alias unik bp_sr_*)
            local searchList = buildFilteredPackList(CFG.shop_search, "all")
            local searchShown = math.min(#searchList, 15)
            visibleSearchMap = {}
            local dlgSelect = uiBuy:addDialog("Search Pack", string.format("Cari pack (%d cocok | tampil %d)", #searchList, searchShown), {})
            if dlgSelect and dlgSelect.menu then
                local sm = dlgSelect.menu
                if uiBuy.addChildInputString then
                    uiBuy:addChildInputString(sm, "Search Pack", CFG.shop_search or "", "Search", "world_lock / seed", "Search", "bp_shop_search")
                end
                if #searchList == 0 then
                    if uiBuy.addChildTooltip then
                        uiBuy:addChildTooltip(sm, "Kosong", "Tidak ada pack cocok dengan kata kunci pencarian ini.", "Info", false)
                    end
                elseif uiBuy.addChildToggle then
                    for i = 1, searchShown do
                        local it = searchList[i]
                        visibleSearchMap[i] = it
                        local pTxt = (tonumber(it.price) or 0) > 0 and (tostring(it.price) .. "g") or "Store"
                        local isSelected = (tostring(CFG.pack_name or ""):lower() == tostring(it.code or ""):lower())
                        local rowLabel = string.format("%d. %s - %s", i, sanitizeDialogText(it.title), pTxt)
                        local sAlias = "bp_sr_" .. tostring(i)
                        if isSelected then activeSearchAlias = sAlias end
                        uiBuy:addChildToggle(sm, rowLabel, isSelected, sAlias)
                        registerSingleAlias(sAlias)
                    end
                end
                if uiBuy.addChildButton then
                    uiBuy:addChildButton(sm, "Apply Search", "bp_btn_filter_list")
                    uiBuy:addChildButton(sm, "View List", "bp_btn_open_search_popup")
                end
            end

            -- 2. Kotak List Pack -> berisi kotak-kotak kategori (termasuk Event Packs & sortir A-Z)
            local dlgListPack = uiBuy:addDialog("List Pack", string.format("Pilih kategori pack (%d pack tersedia)", #PACK_CATALOG), {})
            if dlgListPack and dlgListPack.menu then
                local bucketDefs = {
                    [0] = { title = "Custom Local Packs", sub = "Pack lokal tersimpan" },
                    [1] = { title = "Event Packs", sub = "Summer, Harvest, Halloween, Valentine, Winterfest" },
                    [2] = { title = "Locks & Basics", sub = "WL, Small Lock, Vend, Jammer" },
                    [3] = { title = "Seeds & Farm", sub = "SSP, Rare Seed, Spray, Blast" },
                    [4] = { title = "Professions & Jobs", sub = "Surgery, Fishing, Crime, Geiger, Pristine" },
                    [5] = { title = "Style & Wearables", sub = "Clothes, Shades, Lens, Hats" },
                    [6] = { title = "Theme & Misc", sub = "Astro, Vehicles, Toys, Special" },
                }
                local buckets = { [0] = {}, [1] = {}, [2] = {}, [3] = {}, [4] = {}, [5] = {}, [6] = {} }
                for idx, entry in ipairs(PACK_CATALOG) do
                    local bk = classifyPackBucket(entry)
                    table.insert(buckets[bk], { idx = idx, entry = entry })
                end
                for b = 0, 6 do
                    local listB = buckets[b]
                    if b >= 1 and #listB > 1 then
                        table.sort(listB, function(a, c)
                            return tostring(a.entry.title or ""):lower() < tostring(c.entry.title or ""):lower()
                        end)
                    end
                    if #listB > 0 then
                        local cm = {}
                        if uiBuy.addChildToggle then
                            for pos = 1, #listB do
                                local itemRef = listB[pos]
                                local it = itemRef.entry
                                local pTxt = (tonumber(it.price) or 0) > 0 and (tostring(it.price) .. "g") or "Store"
                                local isSelected = (tostring(CFG.pack_name or ""):lower() == tostring(it.code or ""):lower())
                                local rowLabel = string.format("%d. %s - %s", pos, sanitizeDialogText(it.title), pTxt)
                                local al = "bp_dp_" .. tostring(itemRef.idx)
                                if isSelected then activePackAlias = al end
                                uiBuy:addChildToggle(cm, rowLabel, isSelected, al)
                                registerSingleAlias(al)
                            end
                        end
                        table.insert(dlgListPack.menu, {
                            type = "dialog",
                            text = bucketDefs[b].title,
                            support_text = string.format("%s (%d pack | Scroll ke bawah)", bucketDefs[b].sub, #listB),
                            menu = cm,
                        })
                    end
                end
            end

            local dlgBuyCfg = uiBuy:addDialog("Buy Settings", "Atur kode debug pack, harga, dan target beli", {})
            if dlgBuyCfg and dlgBuyCfg.menu then
                local bm = dlgBuyCfg.menu
                if uiBuy.addChildInputString then
                    uiBuy:addChildInputString(bm, "Debug Pack", CFG.pack_name or "", "Debug Pack", "world_lock", "ShoppingBag", "bp_pack_name")
                end
                if uiBuy.addChildTooltip then
                    uiBuy:addChildTooltip(bm, "Warning", "Harus sesuai kode debug store agar server memproses pembelian langsung tanpa buka shop.", "Error", false)
                end
                if uiBuy.addChildInputInt then
                    uiBuy:addChildInputInt(bm, "Price (Gems)", tostring(CFG.pack_price or 0), "Price", "2000", "Diamond", "bp_pack_price")
                    uiBuy:addChildInputInt(bm, "Buy Target", tostring(CFG.target_packs or 0), "Target", "0 = Max", "Flag", "bp_target_packs")
                end
                if uiBuy.addChildTooltip then
                    uiBuy:addChildTooltip(bm, "Warning", "Isi 0 = beli sampai gems habis. Jika >200 item pack tanpa Save World, bot otomatis berhenti saat backpack penuh.", "Error", false)
                end
                if uiBuy.addChildToggle then
                    uiBuy:addChildToggle(bm, "Auto Learn IDs", CFG.auto_learn_items == true, "bp_auto_learn")
                end
                if uiBuy.addChildInputString then
                    uiBuy:addChildInputString(bm, "Item IDs", CFG.pack_item_ids_text or "", "IDs", "242", "FormatListNumbered", "bp_item_ids")
                end
            end

            local dlgStatus = uiBuy:addDialog("Bot Status", "Lihat status, gems, dan statistik pembelian", {})
            if dlgStatus and dlgStatus.menu and uiBuy.addChildButton then
                uiBuy:addChildButton(dlgStatus.menu, "View Bot Status", "bp_btn_view_status")
            end
        end

        return uiBuy:generateJSON()
    end

    local function buildSaveTabJSON()
        local uiDrop = UserInterface.new("2. Save World", "Inventory")
        uiDrop:addLabelApp("Save World & Drop", "Inventory")

        if uiDrop.addDialog then
            local dlgWorld = uiDrop:addDialog("Save World Setup", "Atur world penyimpanan dan door ID", {})
            if dlgWorld and dlgWorld.menu then
                local wm = dlgWorld.menu
                if uiDrop.addChildInputString then
                    uiDrop:addChildInputString(wm, "Save World", CFG.drop_world or "", "World", "WORLD atau WORLD|DOOR", "Public", "bp_drop_world")
                    uiDrop:addChildInputString(wm, "Door ID", CFG.drop_door or "", "Door ID", "Optional", "DoorFront", "bp_drop_door")
                end
                if uiDrop.addChildButton then
                    uiDrop:addChildButton(wm, "Use Current World", "bp_btn_fill_cur_drop")
                end
                if uiDrop.addChildTooltip then
                    uiDrop:addChildTooltip(wm, "Warning", "Jika kosong: beli di world saat ini tanpa drop otomatis dan berhenti saat tas penuh / 200 item.", "Error", false)
                end
                if uiDrop.addChildInputInt then
                    uiDrop:addChildInputInt(wm, "Drop Limit", tostring(math.max(1, math.min(200, tonumber(CFG.drop_threshold) or 200))), "Limit", "200", "Layers", "bp_drop_thresh")
                end
            end

            local dlgOpts = uiDrop:addDialog("Drop & Delays", "Atur auto drop, anti-take, posisi, dan delay", {})
            if dlgOpts and dlgOpts.menu then
                local om = dlgOpts.menu
                if uiDrop.addChildToggle then
                    uiDrop:addChildToggle(om, "Auto Drop", CFG.auto_drop == true, "bp_auto_drop")
                end
                if uiDrop.addChildTooltip then
                    uiDrop:addChildTooltip(om, "Warning", "Jika OFF di Save World, bot otomatis berhenti saat backpack penuh tanpa drop ke lantai.", "Error", false)
                end
                if uiDrop.addChildToggle then
                    uiDrop:addChildToggle(om, "Fast Drop (GL)", CFG.use_gl_drop == true, "bp_use_gl_drop")
                    uiDrop:addChildToggle(om, "Anti-Take", CFG.anti_retake == true, "bp_anti_retake")
                end
                if uiDrop.addChildTooltip then
                    uiDrop:addChildTooltip(om, "Warning", "Mengunci collect saat beli banyak & drop agar hasil beli tidak tersedot lagi.", "Error", false)
                end
                if uiDrop.addChildButton then
                    uiDrop:addChildButton(om, "Set Drop Pos", "bp_btn_set_drop_pos")
                    uiDrop:addChildButton(om, "Reset Drop Pos", "bp_btn_reset_drop_pos")
                end
                if uiDrop.addChildSlider then
                    uiDrop:addChildSlider(om, "Max Tile Stack", 5, 19, math.max(5, math.min(19, math.floor(tonumber(CFG.max_stacks_per_tile) or 18))), 1, false, "bp_max_stacks")
                    uiDrop:addChildSlider(om, "Buy Delay (ms)", 500, 3000, math.max(500, math.min(3000, math.floor(tonumber(CFG.delay_buy) or 1000))), 100, false, "bp_delay_buy")
                    uiDrop:addChildSlider(om, "Drop Delay (ms)", 200, 1500, math.max(200, math.min(1500, math.floor(tonumber(CFG.delay_drop) or 350))), 50, false, "bp_delay_drop")
                    uiDrop:addChildSlider(om, "Warp Delay (ms)", 3000, 8000, math.max(3000, math.min(8000, math.floor(tonumber(CFG.delay_warp) or 4500))), 250, false, "bp_delay_warp")
                end
            end
        end

        return uiDrop:generateJSON()
    end

    local function buildCustomTabJSON()
        local uiCustom = UserInterface.new("3. Custom Pack", "AddCircle")
        uiCustom:addLabelApp("Custom Pack (Local)", "AddCircle")
        uiCustom:addButton("Refresh Custom & Pack Lists", "bp_btn_refresh_ui")

        if uiCustom.addDialog then
            local dlgAdd = uiCustom:addDialog("Add Custom Pack", "Tambah pack baru & simpan permanen ke lokal", {})
            if dlgAdd and dlgAdd.menu then
                local am = dlgAdd.menu
                if uiCustom.addChildInputString then
                    uiCustom:addChildInputString(am, "Quick Add", CFG.custom_quick_buf or "", "debug:id", "world_lock:242", "Edit", "bp_custom_quick")
                end
                if uiCustom.addChildTooltip then
                    uiCustom:addChildTooltip(am, "Warning", "Format cepat 1 baris: debug_pack:id_pack atau nama:debug_pack:harga:id_pack.", "Error", false)
                end
                if uiCustom.addChildInputString then
                    uiCustom:addChildInputString(am, "Pack Label", CFG.custom_title_buf or "", "Label", "Optional", "Label", "bp_custom_title")
                    uiCustom:addChildInputString(am, "Debug Code", CFG.custom_code_buf or "", "Debug Code", "world_lock", "ShoppingBag", "bp_custom_code")
                    uiCustom:addChildInputString(am, "Item IDs", CFG.custom_ids_buf or "", "IDs", "242 / 1058,1094", "FormatListNumbered", "bp_custom_ids")
                end
                if uiCustom.addChildInputInt then
                    uiCustom:addChildInputInt(am, "Price (Gems)", tostring(CFG.custom_price_buf or "0"), "Price", "0", "Diamond", "bp_custom_price")
                end
                if uiCustom.addChildButton then
                    uiCustom:addChildButton(am, "+ Add & Save", "bp_btn_add_custom_pack")
                    uiCustom:addChildButton(am, "Clear Custom Packs", "bp_btn_clear_custom_packs")
                end
            end

            local totalC = #(CUSTOM_PACKS or {})
            local cPer = 5
            local cPages = math.max(1, math.ceil(totalC / cPer))
            if customPage < 1 then customPage = 1 end
            if customPage > cPages then customPage = cPages end
            local cStart = (customPage - 1) * cPer + 1
            local cEnd = math.min(totalC, cStart + cPer - 1)
            visibleCustomMap = {}

            local dlgList = uiCustom:addDialog("Custom Pack List", string.format("Hal %d/%d (%d pack) | Pilih atau hapus", customPage, cPages, totalC), {})
            if dlgList and dlgList.menu then
                local lm = dlgList.menu
                if totalC == 0 then
                    if uiCustom.addChildTooltip then
                        uiCustom:addChildTooltip(lm, "Custom List Kosong", "Tambahkan pack lewat 'Add Custom Pack' agar tersimpan di lokal.", "Info", false)
                    end
                elseif uiCustom.addChildToggle then
                    local slotN = 0
                    for i = cStart, cEnd do
                        slotN = slotN + 1
                        local cp = CUSTOM_PACKS[i]
                        visibleCustomMap[slotN] = i
                        local pTxt = (cp.price > 0) and (tostring(cp.price) .. "g") or "0g"
                        local lbl = string.format("%d. %s - %s", i, sanitizeDialogText(cp.title), pTxt)
                        uiCustom:addChildToggle(lm, lbl, selectedCustomIdx == i, "bp_cp_slot_" .. tostring(slotN))
                    end
                    uiCustom:addChildToggle(lm, "Delete Mode", STATE.cp_del_mode == true, "bp_cp_del_mode")
                end
                if uiCustom.addChildButton then
                    uiCustom:addChildButton(lm, "Apply Use / Delete", "bp_btn_cp_apply")
                    if cPages > 1 then
                        uiCustom:addChildButton(lm, "< Prev 5", "bp_btn_cp_prev")
                        uiCustom:addChildButton(lm, "Next 5 >", "bp_btn_cp_next")
                    end
                    uiCustom:addChildButton(lm, "View Live List", "bp_btn_pick_custom_popup")
                end
            end
        end

        return uiCustom:generateJSON()
    end

    local uiReady = false

    local function rebuildBuyAndCustomTabs()
        if not uiReady or not addIntoModule then return end
        local ok1, j1 = pcall(buildBuyTabJSON)
        if ok1 and j1 then pcall(addIntoModule, j1, "Auto Buy By Boren") end
        local ok3, j3 = pcall(buildCustomTabJSON)
        if ok3 and j3 then pcall(addIntoModule, j3, "Auto Buy By Boren") end
    end

    local function buildUI()
        if not (UserInterface and UserInterface.new and addIntoModule) then
            return
        end
        if addCategory then
            pcall(addCategory, "Auto Buy By Boren", "ShoppingCart")
        end
        local ok1, j1 = pcall(buildBuyTabJSON)
        if ok1 and j1 then pcall(addIntoModule, j1, "Auto Buy By Boren") end
        local ok2, j2 = pcall(buildSaveTabJSON)
        if ok2 and j2 then pcall(addIntoModule, j2, "Auto Buy By Boren") end
        local ok3, j3 = pcall(buildCustomTabJSON)
        if ok3 and j3 then pcall(addIntoModule, j3, "Auto Buy By Boren") end
    end

    local lastBtnTime = {}

    local function applySearchQuery(newQuery, notifyIfMultiple)
        CFG.shop_search = trimStr(newQuery)
        STATE.last_seen_search_gl = readGLRawString("bp_shop_search")
        local found = buildFilteredPackList(CFG.shop_search, "all")
        local qL = CFG.shop_search:lower()
        if qL ~= "" and (#found == 1 or (found[1] and (found[1].code:lower() == qL or found[1].title:lower() == qL))) then
            applySelectedPack(found[1])
        elseif notifyIfMultiple then
            notifyUser(string.format("Ditemukan %d pack untuk '%s'!", #found, CFG.shop_search))
        end
        rebuildBuyAndCustomTabs()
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
        local function cleanCustomField(v)
            local s = trimStr(v)
            if s == "0" or s:lower() == "nil" then return "" end
            return s
        end
        local function readCustomFieldBest(alias, bufVal, isDirty)
            local glVal = cleanCustomField(readGLRawString(alias))
            local bufClean = cleanCustomField(bufVal)
            if glVal ~= "" and (not isDirty or bufClean == "") then
                return glVal
            end
            if bufClean ~= "" then
                return bufClean
            end
            return glVal
        end

        local okRun, runErr = pcall(function()
            local qQuick = readCustomFieldBest("bp_custom_quick", CFG.custom_quick_buf, STATE.cp_q_dirty)
            local qTitle = readCustomFieldBest("bp_custom_title", CFG.custom_title_buf, STATE.cp_t_dirty)
            local qCode  = readCustomFieldBest("bp_custom_code",  CFG.custom_code_buf,  STATE.cp_c_dirty)
            local qIds   = readCustomFieldBest("bp_custom_ids",   CFG.custom_ids_buf,   STATE.cp_i_dirty)
            local bufPrice = tonumber((tostring(CFG.custom_price_buf or ""):gsub("[,%s]", ""))) or 0
            local glPrice = readGLInt("bp_custom_price")
            local qPrice = (STATE.cp_p_dirty and bufPrice > 0) and bufPrice or (glPrice or bufPrice)

            local function parseCodeInput(codeRaw)
                if codeRaw:find(":", 1, true) or codeRaw:find("|", 1, true) then
                    return parsePackLineSmart(codeRaw, true)
                end
                local safeTitle = sanitizeDialogText(qTitle):gsub(":", " ")
                local safeCode  = sanitizeDialogText(codeRaw):gsub(":", "_")
                local combined = string.format("%s:%s:%d:%s",
                    (safeTitle ~= "" and safeTitle or safeCode),
                    safeCode,
                    math.max(0, math.floor(tonumber(qPrice) or 0)),
                    qIds
                )
                return parsePackLineSmart(combined, true)
            end

            local useQuick = (qQuick ~= "") and (STATE.cp_q_dirty or qCode == "")
            local newEntry = nil
            if useQuick then
                newEntry = parsePackLineSmart(qQuick, true)
                if (not newEntry) and qCode ~= "" then
                    useQuick = false
                    newEntry = parseCodeInput(qCode)
                end
            elseif qCode ~= "" then
                newEntry = parseCodeInput(qCode)
            end

            if newEntry then
                if qTitle ~= "" and (newEntry.title == newEntry.code or not useQuick) then
                    newEntry.title = sanitizeDialogText(qTitle)
                end
                if qIds ~= "" and trimStr(newEntry.ids) == "" then
                    local resolved = parsePackItemIDs(qIds)
                    local outIds = {}
                    for _, nid in ipairs(resolved) do table.insert(outIds, tostring(nid)) end
                    newEntry.ids = table.concat(outIds, ",")
                end
                if qPrice > 0 and (tonumber(newEntry.price) or 0) == 0 then
                    newEntry.price = math.max(0, math.floor(qPrice))
                end
            end

            if not newEntry then
                local reason
                if qQuick == "" and qCode == "" then
                    reason = "Kolom 'Quick Add' dan 'Debug Code' terbaca kosong.\n\n"
                        .. "Tips: Pastikan ketik lalu tekan Enter/Done di keyboard sebelum tekan '+ Add & Save'."
                else
                    reason = string.format(
                        "Format input tidak valid atau memakai kode terlarang ('0' / 'nil').\n\nTerbaca:\n- Quick Add: %s\n- Debug Code: %s\n- Pack Label: %s\n- Item IDs: %s",
                        qQuick ~= "" and qQuick or "(kosong)",
                        qCode ~= "" and qCode or "(kosong)",
                        qTitle ~= "" and qTitle or "(kosong)",
                        qIds ~= "" and qIds or "(kosong)"
                    )
                end
                setStatus("Gagal Simpan Custom Pack", reason)
                _BP.showWarningPopup("Gagal Menyimpan Pack", "Alasan:\n" .. reason, "bp_custom_save_fail_pop")
                return
            end

            local prevList = {}
            for i, cp in ipairs(CUSTOM_PACKS) do prevList[i] = cp end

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

            local okSave, saveInfo = saveCustomPacksToLocal()
            if not okSave then
                CUSTOM_PACKS = prevList
                local reason = string.format(
                    "Semua media penyimpanan gagal ditulis!\n\n- File Lokal: %s\n- Preferences: %s",
                    tostring(saveInfo and saveInfo.file_err or "gagal"),
                    tostring(saveInfo and saveInfo.pref_err or "gagal")
                )
                setStatus("Gagal Simpan Custom Pack", reason)
                _BP.showWarningPopup("Gagal Menyimpan Pack", reason, "bp_custom_save_fail_pop")
                return
            end

            upsertPackEntry(newEntry, true)

            CFG.custom_quick_buf = ""
            CFG.custom_title_buf = ""
            CFG.custom_code_buf  = ""
            CFG.custom_ids_buf   = ""
            CFG.custom_price_buf = "0"
            STATE.cp_q_dirty = false
            STATE.cp_t_dirty = false
            STATE.cp_c_dirty = false
            STATE.cp_i_dirty = false
            STATE.cp_p_dirty = false
            local prevIgnore = STATE.ignore_ui_sync
            STATE.ignore_ui_sync = true
            if editValue then
                pcall(editValue, "bp_custom_quick", "")
                pcall(editValue, "bp_custom_title", "")
                pcall(editValue, "bp_custom_code", "")
                pcall(editValue, "bp_custom_ids", "")
                pcall(editValue, "bp_custom_price", "0")
            end
            STATE.ignore_ui_sync = prevIgnore

            selectedCustomIdx = nil
            customPage = 1
            pcall(applySelectedPack, newEntry)
            pcall(rebuildBuyAndCustomTabs)

            local fileStatus = saveInfo.ok_file
                and ("Tersimpan (" .. tostring(saveInfo.saved_path or "file lokal") .. ")")
                or (saveInfo.ok_write_local and "Tersimpan (writeToLocal)"
                or ("Lewati (" .. tostring(saveInfo.file_err or "tidak bisa tulis file") .. ")"))
            local prefStatus = saveInfo.ok_pref
                and "Tersimpan (Preferences)"
                or ("Gagal (" .. tostring(saveInfo.pref_err or "-") .. ")")

            local detailMsg = string.format(
                "%s berhasil %s!\n\nNama: %s\nDebug Code: %s\nHarga: %d Gems\nItem IDs: %s\nTotal Custom Pack: %d\n\nPenyimpanan:\n- File: %s\n- Pref: %s",
                newEntry.title,
                updated and "diperbarui" or "ditambahkan",
                newEntry.title,
                newEntry.code,
                tonumber(newEntry.price) or 0,
                (newEntry.ids ~= "" and newEntry.ids or "Auto-Deteksi"),
                #CUSTOM_PACKS,
                fileStatus,
                prefStatus
            )
            logMsg(string.format("Custom Pack '%s' [%s] tersimpan!", newEntry.title, newEntry.code))
            _BP.showWarningPopup("Berhasil Menyimpan Pack!", detailMsg, "bp_custom_save_ok_pop")
        end)

        if not okRun then
            local errMsg = "Terjadi error internal saat menyimpan:\n" .. tostring(runErr)
            setStatus("Error Simpan Pack", tostring(runErr))
            _BP.showWarningPopup("Gagal Menyimpan (Error)", errMsg, "bp_custom_save_err_pop")
        end
    end

    local function handleBuyPackUIValue(vtype, name, value)
        if not uiReady or STATE.ignore_ui_sync then return end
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
                _BP.showWarningPopup("Bot Dihentikan", "Auto Buy Pack dihentikan.\nTotal dibeli: " .. tostring(STATE.packs_bought) .. " pack.", "bp_stop_pop")
            end
        elseif name:sub(1, 6) == "bp_dp_" then
            local idx = tonumber(name:sub(7))
            local wantOn = (value == true or value == 1 or value == "true" or value == "1")
            if idx and PACK_CATALOG[idx] and (wantOn or value == nil) then
                selectPackFromUI(PACK_CATALOG[idx], name)
            end
        elseif name:sub(1, 6) == "bp_sr_" then
            local slotS = tonumber(name:sub(7))
            local wantOn = (value == true or value == 1 or value == "true" or value == "1")
            if slotS and visibleSearchMap[slotS] and (wantOn or value == nil) then
                selectPackFromUI(visibleSearchMap[slotS], name)
            end
        elseif name:sub(1, 11) == "bp_cp_slot_" then
            local slotN = tonumber(name:sub(12))
            local wantOn = (value == true or value == 1 or value == "true" or value == "1")
            local realIdx = slotN and visibleCustomMap[slotN]
            if realIdx and CUSTOM_PACKS[realIdx] then
                if wantOn then
                    selectedCustomIdx = realIdx
                    local prevIgnore = STATE.ignore_ui_sync
                    STATE.ignore_ui_sync = true
                    if editToggle then
                        for k = 1, 5 do
                            if k ~= slotN then pcall(editToggle, "bp_cp_slot_" .. tostring(k), false) end
                        end
                    end
                    STATE.ignore_ui_sync = prevIgnore
                    notifyUser("Dipilih: " .. tostring(CUSTOM_PACKS[realIdx].title) .. " (tekan Apply Use / Delete)")
                elseif selectedCustomIdx == realIdx then
                    selectedCustomIdx = nil
                end
            end
        elseif name == "bp_cp_del_mode" then
            STATE.cp_del_mode = (value == true or value == 1 or value == "true" or value == "1")
        elseif name == "bp_btn_cp_prev" then
            customPage = math.max(1, customPage - 1)
            rebuildBuyAndCustomTabs()
        elseif name == "bp_btn_cp_next" then
            local cPages = math.max(1, math.ceil(#(CUSTOM_PACKS or {}) / 5))
            customPage = math.min(cPages, customPage + 1)
            rebuildBuyAndCustomTabs()
        elseif name == "bp_btn_cp_apply" then
            if not selectedCustomIdx or not CUSTOM_PACKS[selectedCustomIdx] then
                notifyUser("Pilih dulu salah satu pack dari Custom Pack List!")
            elseif STATE.cp_del_mode then
                local rem = table.remove(CUSTOM_PACKS, selectedCustomIdx)
                selectedCustomIdx = nil
                STATE.cp_del_mode = false
                if editToggle then
                    local prevIgnore = STATE.ignore_ui_sync
                    STATE.ignore_ui_sync = true
                    pcall(editToggle, "bp_cp_del_mode", false)
                    STATE.ignore_ui_sync = prevIgnore
                end
                saveCustomPacksToLocal()
                reloadAllPackSources(false)
                rebuildBuyAndCustomTabs()
                notifyUser("Custom Pack dihapus: " .. tostring(rem and rem.title or ""))
            else
                applySelectedPack(CUSTOM_PACKS[selectedCustomIdx])
            end
        elseif name == "bp_shop_search" then
            applySearchQuery(value, false)
        elseif name == "bp_btn_filter_list" then
            ensureHooks()
            applySearchQuery(resolveLatestSearchQuery(), true)
        elseif name == "bp_btn_open_search_popup" then
            ensureHooks()
            CFG.shop_search = trimStr(resolveLatestSearchQuery())
            openPackPickerDialog(CFG.shop_search, "all")
        elseif name == "bp_btn_view_status" then
            local gemStr = "-"
            if getGems then
                local okG, g = pcall(getGems)
                if okG and g then gemStr = tostring(g) end
            end
            local msg = string.format("Status: %s\nDetail: %s\nPack: %s (%d Gems)\nDibeli: %d | Target: %s\nDropped: %d | Gems: %s",
                STATE.running and "BERJALAN" or "BERHENTI",
                tostring(STATE.detail or "-"),
                tostring(CFG.pack_name or "-"),
                tonumber(CFG.pack_price) or 0,
                tonumber(STATE.packs_bought) or 0,
                (CFG.target_packs > 0) and tostring(CFG.target_packs) or "Sampai Habis",
                tonumber(STATE.items_dropped) or 0,
                gemStr)
            if sendDialog then
                pcall(sendDialog, { title = "Bot Status", alias = "bp_status_live_pop", message = msg })
            else
                notifyUser(msg)
            end
        elseif name == "bp_custom_quick" then
            CFG.custom_quick_buf = trimStr(value)
            STATE.cp_q_dirty = true
        elseif name == "bp_custom_title" then
            CFG.custom_title_buf = trimStr(value)
            STATE.cp_t_dirty = true
        elseif name == "bp_custom_code" then
            CFG.custom_code_buf = trimStr(value)
            STATE.cp_c_dirty = true
        elseif name == "bp_custom_ids" then
            CFG.custom_ids_buf = trimStr(value)
            STATE.cp_i_dirty = true
        elseif name == "bp_custom_price" then
            CFG.custom_price_buf = trimStr(value)
            STATE.cp_p_dirty = true
        elseif name == "bp_btn_add_custom_pack" then
            handleAddCustomPackFromUI()
        elseif name == "bp_btn_pick_custom_popup" then
            if #CUSTOM_PACKS == 0 then
                notifyUser("Belum ada Custom Pack lokal!")
            else
                local lines = {}
                for i, cp in ipairs(CUSTOM_PACKS) do
                    local pTxt = (tonumber(cp.price) or 0) > 0 and (tostring(cp.price) .. "g") or "0g"
                    table.insert(lines, string.format("%d. %s [%s] (%s | ID: %s)", i, sanitizeDialogText(cp.title), sanitizeDialogText(cp.code), pTxt, cp.ids ~= "" and cp.ids or "Auto"))
                end
                if sendDialog then
                    pcall(sendDialog, { title = string.format("Custom Pack (%d)", #CUSTOM_PACKS), alias = "bp_custom_live_pop", message = table.concat(lines, "\n") })
                end
            end
        elseif name == "bp_btn_clear_custom_packs" then
            CUSTOM_PACKS = {}
            selectedCustomIdx = nil
            saveCustomPacksToLocal()
            reloadAllPackSources(false)
            rebuildBuyAndCustomTabs()
            notifyUser("Semua Custom Pack lokal berhasil dihapus.")
        elseif name == "bp_btn_refresh_ui" then
            rebuildBuyAndCustomTabs()
            notifyUser(string.format("Daftar diperbarui (%d custom pack lokal)!", #CUSTOM_PACKS))
        elseif name == "bp_pack_name" then
            local newInput = trimStr(value)
            local changed = (newInput:lower() ~= trimStr(CFG.pack_name):lower())
            if changed then STATE.user_edited_price = false end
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
        elseif name == "bp_target_packs" then
            local n = tonumber((tostring(value):gsub("[,%s]", "")))
            if n and n >= 0 then
                CFG.target_packs = math.floor(n)
                STATE.user_set_target = (CFG.target_packs > 0)
            end
        elseif name == "bp_drop_world" then
            CFG.drop_world = trimStr(value):upper()
        elseif name == "bp_drop_door" then
            CFG.drop_door = trimStr(value)
        elseif name == "bp_btn_fill_cur_drop" then
            local curW = getCurrentWorldSafe()
            if curW ~= "" and curW ~= "EXIT" then
                CFG.drop_world = curW
                if editValue then pcall(editValue, "bp_drop_world", curW) end
                notifyUser("Save World diisi world aktif: " .. curW)
            else
                notifyUser("Anda belum masuk ke dalam world!")
            end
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
            pcall(registerSingleAlias, aliasName)
        end
    end

    if applyHook then
        pcall(applyHook)
    end
    uiReady = true
end

local okInitBP, errInitBP = pcall(initBuyPackNativeUI)
if not okInitBP and LogToConsole then
    pcall(LogToConsole, "[Auto Buy By Boren] Init Err: " .. tostring(errInitBP))
end
