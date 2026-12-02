-- AHelper: price alerts. Checked against the lowest listing after every full scan.
local _, ns = ...
local A = {}
ns.Alerts = A

-- "3g50s", "3g 50s 20c", "75s", "3.5" (gold) -> copper
function ns.ParseMoney(text)
    if not text then return nil end
    text = text:lower():gsub("%s+", "")
    if text == "" then return nil end
    local g, s, c = text:match("(%d+)g"), text:match("(%d+)s"), text:match("(%d+)c")
    if g or s or c then
        return (tonumber(g) or 0) * 10000 + (tonumber(s) or 0) * 100 + (tonumber(c) or 0)
    end
    local n = tonumber(text)
    return n and math.floor(n * 10000 + 0.5) or nil
end

-- copper -> "3g50s" for edit boxes
function ns.MoneyPlain(copper)
    if not copper then return "" end
    local g, s, c = math.floor(copper / 10000), math.floor(copper % 10000 / 100), copper % 100
    local out = (g > 0 and (g .. "g") or "") .. (s > 0 and (s .. "s") or "") .. (c > 0 and (c .. "c") or "")
    return out ~= "" and out or "0c"
end

local function store()
    AHelperDB.alerts = AHelperDB.alerts or {}
    return AHelperDB.alerts
end

function A.Get(id) return store()[id] end

function A.Set(id, below, above)
    if not below and not above then store()[id] = nil return end
    store()[id] = { below = below, above = above }
end

local function notify(msg)
    ns.Print("|cffffcc00ALERT|r " .. msg)
    if RaidNotice_AddMessage and RaidWarningFrame and ChatTypeInfo then
        RaidNotice_AddMessage(RaidWarningFrame, "AHelper: " .. msg, ChatTypeInfo["RAID_WARNING"])
    end
    if ns.settings.popupSound then
        PlaySound(SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959, "Master")
    end
end

function A.Check()
    for id, a in pairs(store()) do
        local cur = ns.Data.current[id]
        if cur and cur.min then
            local name = ns.ItemInfo(id) or ("item " .. id)
            if a.below and cur.min <= a.below then
                notify(string.format("%s is %s (below %s)", name, ns.Money(cur.min), ns.Money(a.below)))
            elseif a.above and cur.min >= a.above then
                notify(string.format("%s is %s (above %s)", name, ns.Money(cur.min), ns.Money(a.above)))
            end
        end
    end
end
