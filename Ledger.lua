-- AHelper: ledger. Records every auction house buy and sale (plus vendor sales) and summarizes them per item.
--
-- Sources:
--   * Auction buys/sales: read from the AH invoice when you take the item/gold out of the "Auction won" /
--     "Auction successful" mail (works with Postal, TSM mail, "Open all", etc.). This is how TSM Accounting works.
--   * Vendor sales: right-clicking a bag item while a merchant is open.
-- Everything is recorded for all items, so adding an item to the tracked list later still shows its history.
local _, ns = ...
local L = {}
ns.Ledger = L

local MAX_TX = 20000

local function db()
    local l = AHelperDB.ledger
    if not l then
        l = { tracked = {}, tx = {} }
        AHelperDB.ledger = l
    end
    return l
end
L.DB = db

---------------------------------------------------------------------------
-- Item helpers
---------------------------------------------------------------------------
local function resolveName(name)
    if not name or name == "" then return nil end
    return ns.ResolveItem and ns.ResolveItem(name) or nil
end

local function txKey(tx) return tx.id or ("n:" .. (tx.name or "?")) end
L.TxKey = txKey

---------------------------------------------------------------------------
-- Recording
---------------------------------------------------------------------------
-- tx = { type = "buy"|"sell"|"vsell", id, name, qty, total (copper paid or received, net of AH cut), fee, other }
function L.Record(tx)
    local l = db()
    tx.t = tx.t or time()
    tx.realm = tx.realm or ns.RealmKey()
    tx.char = tx.char or UnitName("player")
    tx.id = tx.id or resolveName(tx.name)
    if tx.id and not tx.name then tx.name = ns.ItemInfo(tx.id) end
    table.insert(l.tx, tx)
    while #l.tx > MAX_TX do table.remove(l.tx, 1) end
    if l.tracked[tx.id] or ns.settings.ledgerChat then
        local verb = tx.type == "buy" and "bought" or (tx.type == "vsell" and "vendored" or "sold")
        ns.Print(string.format("ledger: %s %dx %s for %s", verb, tx.qty, tx.name or "?", ns.Money(tx.total)))
    end
    if ns.UI and ns.UI.Refresh then ns.UI.Refresh() end
end

function L.Track(id, on)
    if not id then return end
    db().tracked[id] = on and true or nil
end

function L.IsTracked(id) return id and db().tracked[id] ~= nil end

---------------------------------------------------------------------------
-- Mail invoices
---------------------------------------------------------------------------
local recent = {}

local function mailKey(i)
    local _, _, sender, subject, money, _, daysLeft = GetInboxHeaderInfo(i)
    return table.concat({ sender or "", subject or "", money or 0, string.format("%.4f", daysLeft or 0) }, "|")
end

-- quantity from "Auction successful: Runecloth (20)" style subjects
local function qtyFromSubject(i)
    local _, _, _, subject = GetInboxHeaderInfo(i)
    local n = subject and subject:match("%((%d+)%)%s*$")
    return n and tonumber(n)
end

local function attachmentCount(i)
    local a, b, c, d = GetInboxItem(i, 1)
    if type(b) == "number" and type(d) == "number" then return d end -- modern: name, itemID, texture, count
    if type(c) == "number" then return c end                          -- old: name, texture, count
end

local function handleMail(i, kind)
    if not i or not GetInboxInvoiceInfo then return end
    local invType, itemName, player, bid, buyout, _, consignment, _, _, count = GetInboxInvoiceInfo(i)
    if invType ~= "buyer" and invType ~= "seller" then return end
    if invType == "buyer" and kind == "money" then return end
    if invType == "seller" and kind == "item" then return end
    local key = invType .. "|" .. mailKey(i)
    local now = GetTime()
    if recent[key] and now - recent[key] < 120 then return end
    recent[key] = now

    if invType == "buyer" then
        local link = GetInboxItemLink and GetInboxItemLink(i, 1)
        local paid = (bid and bid > 0) and bid or buyout or 0
        L.Record({ type = "buy", id = ns.ItemIDFromLink(link), name = itemName,
                   qty = attachmentCount(i) or count or qtyFromSubject(i) or 1, total = paid, other = player })
    else
        local gross = bid or 0
        local fee = consignment or 0
        L.Record({ type = "sell", name = itemName, qty = count or qtyFromSubject(i) or 1,
                   total = gross - fee, fee = fee, other = player })
    end
end

-- Hook after the call: the mail is still readable until the server confirms and the inbox refreshes.
if TakeInboxMoney then hooksecurefunc("TakeInboxMoney", function(i) pcall(handleMail, i, "money") end) end
if TakeInboxItem then hooksecurefunc("TakeInboxItem", function(i) pcall(handleMail, i, "item") end) end
if AutoLootMailItem then hooksecurefunc("AutoLootMailItem", function(i) pcall(handleMail, i, "all") end) end

---------------------------------------------------------------------------
-- Vendor sales
---------------------------------------------------------------------------
local merchantOpen = false
ns.On("MERCHANT_SHOW", function() merchantOpen = true end)
ns.On("MERCHANT_CLOSED", function() merchantOpen = false end)

local function onUseContainerItem(bag, slot)
    if not merchantOpen or (MerchantFrame and not MerchantFrame:IsShown()) then return end
    local id, count
    if C_Container and C_Container.GetContainerItemInfo then
        local info = C_Container.GetContainerItemInfo(bag, slot)
        if info then id, count = info.itemID, info.stackCount end
    elseif GetContainerItemInfo then
        local _, c, _, _, _, _, link = GetContainerItemInfo(bag, slot)
        id, count = ns.ItemIDFromLink(link), c
    end
    if not id then return end
    local _, _, _, vendor = ns.ItemInfo(id)
    if not vendor or vendor <= 0 then return end
    count = count or 1
    L.Record({ type = "vsell", id = id, qty = count, total = vendor * count, other = "vendor" })
end

if C_Container and C_Container.UseContainerItem then
    hooksecurefunc(C_Container, "UseContainerItem", function(bag, slot) pcall(onUseContainerItem, bag, slot) end)
elseif UseContainerItem then
    hooksecurefunc("UseContainerItem", function(bag, slot) pcall(onUseContainerItem, bag, slot) end)
end

---------------------------------------------------------------------------
-- Summaries
---------------------------------------------------------------------------
-- true when a transaction belongs to another realm/faction and should be hidden
local function otherRealm(tx) return not ns.settings.ledgerAllRealms and tx.realm ~= ns.RealmKey() end

-- Per-item stats. Returns map key -> stats
function L.Stats()
    local out = {}
    for _, tx in ipairs(db().tx) do
        if not otherRealm(tx) then
            local k = txKey(tx)
            local s = out[k]
            if not s then
                s = { key = k, id = tx.id, name = tx.name, boughtQty = 0, spent = 0, soldQty = 0, revenue = 0,
                      fees = 0, vendorQty = 0, vendorRevenue = 0, buys = 0, sells = 0, first = tx.t, last = tx.t }
                out[k] = s
            end
            s.id = s.id or tx.id
            s.name = s.name or tx.name
            if tx.type == "buy" then
                s.boughtQty = s.boughtQty + tx.qty
                s.spent = s.spent + tx.total
                s.buys = s.buys + 1
            elseif tx.type == "sell" then
                s.soldQty = s.soldQty + tx.qty
                s.revenue = s.revenue + tx.total
                s.fees = s.fees + (tx.fee or 0)
                s.sells = s.sells + 1
            elseif tx.type == "vsell" then
                s.vendorQty = s.vendorQty + tx.qty
                s.vendorRevenue = s.vendorRevenue + tx.total
                s.sells = s.sells + 1
            end
            if tx.t < s.first then s.first = tx.t end
            if tx.t > s.last then s.last = tx.t end
        end
    end
    for _, s in pairs(out) do
        s.avgBuy = s.boughtQty > 0 and s.spent / s.boughtQty or nil
        local soldAll = s.soldQty + s.vendorQty
        local income = s.revenue + s.vendorRevenue
        s.soldAll, s.income = soldAll, income
        s.avgSell = soldAll > 0 and income / soldAll or nil
        -- realized profit: what you sold minus what those units cost you (average cost)
        if s.avgBuy then
            s.profit = income - s.avgBuy * math.min(soldAll, s.boughtQty)
        else
            s.profit = income -- farmed / unknown cost
        end
        s.cash = income - s.spent
        s.margin = (s.avgBuy and s.avgSell) and ((s.avgSell / s.avgBuy - 1) * 100) or nil
        if s.id then
            s.have = GetItemCount(s.id, true) or 0
            local mkt = ns.Data.Market(s.id)
            s.holdValue = mkt and s.have * mkt or nil
        end
    end
    return out
end

function L.Totals(onlyTracked)
    local t = { spent = 0, income = 0, fees = 0, profit = 0, holdValue = 0, items = 0 }
    local tracked = db().tracked
    for _, s in pairs(L.Stats()) do
        if not onlyTracked or (s.id and tracked[s.id]) then
            t.spent = t.spent + s.spent
            t.income = t.income + s.income
            t.fees = t.fees + s.fees
            t.profit = t.profit + s.profit
            t.holdValue = t.holdValue + (s.holdValue or 0)
            t.items = t.items + 1
        end
    end
    t.cash = t.income - t.spent
    return t
end

-- Rows for the Ledger tab
function L.Rows(showAll)
    local rows = {}
    local stats = L.Stats()
    local tracked = db().tracked
    local seen = {}
    for _, s in pairs(stats) do
        if showAll or (s.id and tracked[s.id]) then
            s.name = s.name or (s.id and ns.ItemInfo(s.id)) or "?"
            table.insert(rows, s)
            if s.id then seen[s.id] = true end
        end
    end
    -- tracked items with no transactions yet
    for id in pairs(tracked) do
        if not seen[id] then
            table.insert(rows, { id = id, name = ns.ItemInfo(id) or ("item:" .. id), boughtQty = 0, spent = 0,
                soldAll = 0, income = 0, profit = 0, have = GetItemCount(id, true) or 0 })
        end
    end
    return rows
end

-- Rows for the History tab (newest first), optionally for one item
function L.History(filterKey)
    local rows = {}
    for _, tx in ipairs(db().tx) do
        if not otherRealm(tx) and (not filterKey or txKey(tx) == filterKey) then
            table.insert(rows, {
                id = tx.id, name = tx.name or (tx.id and ns.ItemInfo(tx.id)) or "?", t = tx.t,
                when = date("%m/%d %H:%M", tx.t),
                kind = tx.type == "buy" and "buy" or (tx.type == "vsell" and "vendor" or "sell"),
                qty = tx.qty, each = tx.qty > 0 and tx.total / tx.qty or nil, total = tx.total,
                fee = tx.fee, other = tx.other, char = tx.char,
            })
        end
    end
    return rows
end

-- Manual entry, e.g. for things bought in trade chat: /ahh ledger buy <qty> <gold> <item>
function L.Manual(kind, qty, gold, item)
    local id = ns.ResolveItem and ns.ResolveItem(item)
    if not id or not qty or not gold then return false end
    L.Record({ type = kind == "buy" and "buy" or "sell", id = id, qty = qty,
               total = math.floor(gold * 10000 + 0.5), other = "manual" })
    return true
end
