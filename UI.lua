-- AHelper: main window ("terminal" layout: sidebar navigation, table views, chart view)
local _, ns = ...
local UI = {}
ns.UI = UI

local W, H = 1010, 580
local SIDEBAR_W = 118
local ROW_H = 18
local MAX_ROWS = 26

-- theme
local T = {
    bg = { 0.045, 0.043, 0.04, 0.97 },
    panel = { 0.075, 0.07, 0.062, 0.96 },
    border = { 0.36, 0.29, 0.16, 1 },
    gold = { 1, 0.82, 0.25 },
    navBg = { 0.13, 0.12, 0.10, 1 },
    navSel = { 0.42, 0.33, 0.10, 1 },
}
UI.Theme = T

local frame, content, statusText, scanBtn, snipeBtn, navButtons
local list, header, infoText, hourChart, settingsPanel, ledgerPanel
local currentView = "overview"
local data, offset = {}, 0
local sortKey, sortAsc = nil, false
local statusMsg, statusAt = nil, 0
local visibleRows = 20

-- 1px bordered dark panel
function UI.Panel(parent, bg)
    local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    local c = bg or T.panel
    f:SetBackdropColor(c[1], c[2], c[3], c[4])
    f:SetBackdropBorderColor(T.border[1], T.border[2], T.border[3], T.border[4])
    return f
end

-- flat button in the terminal style
function UI.FlatButton(parent, text, w, h)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetSize(w or 90, h or 22)
    b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    b:SetBackdropColor(T.navBg[1], T.navBg[2], T.navBg[3], 1)
    b:SetBackdropBorderColor(0.25, 0.21, 0.13, 1)
    local fs = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetPoint("CENTER")
    fs:SetText(text or "")
    b:SetFontString(fs)
    b:SetHighlightTexture("Interface\\Buttons\\WHITE8X8")
    b:GetHighlightTexture():SetVertexColor(1, 0.85, 0.4, 0.08)
    function b:SetSelected(on)
        if on then
            self:SetBackdropColor(T.navSel[1], T.navSel[2], T.navSel[3], 1)
            self:SetBackdropBorderColor(1, 0.82, 0.25, 1)
        else
            self:SetBackdropColor(T.navBg[1], T.navBg[2], T.navBg[3], 1)
            self:SetBackdropBorderColor(0.25, 0.21, 0.13, 1)
        end
    end
    return b
end

---------------------------------------------------------------------------
-- Formatters
---------------------------------------------------------------------------
local fmt = {}
function fmt.money(v) return ns.Money(v, true) end
function fmt.pct(v) return v and ns.Pct(v) or "-" end
function fmt.num(v) if not v then return "-" end if v >= 10 then return tostring(math.floor(v + 0.5)) end return string.format("%.1f", v) end
function fmt.hour(v) return v and string.format("%02d:00", v) or "-" end
function fmt.text(v) return v and tostring(v) or "" end
function fmt.trend(v)
    if not v then return "-" end
    local c = v > 5 and "|cff40ff40" or v < -5 and "|cffff5050" or "|cffcccccc"
    return string.format("%s%+d%%|r", c, math.floor(v + 0.5))
end
function fmt.kind(v)
    local c = { buy = "|cffff8080", sell = "|cff40ff40", vendor = "|cff40ff40", market = "|cffffcc00", dip = "|cff66ccff", ["cross-realm"] = "|cffff80ff", region = "|cffff9933" }
    return (c[v] or "") .. (v or "") .. "|r"
end
function fmt.z(v)
    if not v then return "-" end
    if v >= 4 then return "|cff40ff40strong|r" elseif v >= 3 then return "|cffffcc00good|r" end
    return "|cffccccccweak|r"
end


---------------------------------------------------------------------------
-- Table views
---------------------------------------------------------------------------
local TABS = {
    {
        name = "Ledger",
        info = function()
            local t = ns.Ledger.Totals(not UI.ledgerAll)
            return string.format("%s  Spent %s   Income %s   Profit %s   AH fees %s   Holding %s",
                UI.ledgerAll and "All items:" or "Tracked:", ns.Money(t.spent, true), ns.Money(t.income, true),
                ns.Money(t.profit, true), ns.Money(t.fees, true), ns.Money(t.holdValue, true))
        end,
        rows = function() return ns.Ledger.Rows(UI.ledgerAll) end,
        sort = "profit",
        bottomHeight = 34,
        cols = {
            { key = "name", label = "Item", w = 150, f = "text", align = "LEFT" },
            { key = "boughtQty", label = "Bought", w = 50, f = "num" },
            { key = "avgBuy", label = "Avg buy", w = 75, f = "money" },
            { key = "spent", label = "Spent", w = 75, f = "money" },
            { key = "soldAll", label = "Sold", w = 45, f = "num" },
            { key = "avgSell", label = "Avg sell", w = 75, f = "money" },
            { key = "income", label = "Income", w = 75, f = "money" },
            { key = "profit", label = "Profit", w = 80, f = "money" },
            { key = "margin", label = "Margin", w = 50, f = "pct" },
            { key = "have", label = "Have", w = 45, f = "num" },
        },
    },
    {
        name = "History",
        info = function()
            if UI.historyFilter then
                return "Showing one item (click an item on the Ledger tab to switch, 'All items' to clear). Sells are after the 5% AH cut."
            end
            return "Every recorded buy and sale, newest first. Sells are after the 5% AH cut. Recorded when you loot AH mail."
        end,
        rows = function() return ns.Ledger.History(UI.historyFilter) end,
        sort = "t",
        cols = {
            { key = "when", label = "When", w = 80, f = "text", align = "LEFT", sortKey = "t" },
            { key = "name", label = "Item", w = 170, f = "text", align = "LEFT" },
            { key = "kind", label = "Type", w = 55, f = "kind" },
            { key = "qty", label = "Qty", w = 45, f = "num" },
            { key = "each", label = "Each", w = 85, f = "money" },
            { key = "total", label = "Total", w = 90, f = "money" },
            { key = "fee", label = "AH fee", w = 75, f = "money" },
            { key = "other", label = "With", w = 110, f = "text", align = "LEFT" },
        },
    },
    {
        name = "Deals",
        info = "Listings from your last full scan below vendor price or far below market. 'Queue all' loads them into the buy popup; press your Buy key for each.",
        rows = function() return ns.Analysis.Deals() end,
        sort = "profit",
        cols = {
            { key = "name", label = "Item", w = 190, f = "text", align = "LEFT" },
            { key = "kind", label = "Type", w = 60, f = "kind" },
            { key = "min", label = "Lowest", w = 85, f = "money" },
            { key = "mkt", label = "Market", w = 85, f = "money" },
            { key = "vendor", label = "Vendor", w = 70, f = "money" },
            { key = "units", label = "Units", w = 45, f = "num" },
            { key = "spend", label = "Cost", w = 85, f = "money" },
            { key = "profit", label = "Profit", w = 85, f = "money" },
        },
    },
    {
        name = "Flips",
        info = "Buy everything under 80% of market, relist at ~97%. 'Days' = how many days of normal sales it takes to sell what you'd buy (lower = safer).",
        rows = function() return ns.Analysis.Flips() end,
        sort = "profit",
        cols = {
            { key = "name", label = "Item", w = 180, f = "text", align = "LEFT" },
            { key = "buyUnder", label = "Buy under", w = 80, f = "money" },
            { key = "sellAt", label = "Sell at", w = 80, f = "money" },
            { key = "units", label = "Units", w = 45, f = "num" },
            { key = "spend", label = "Cost", w = 80, f = "money" },
            { key = "profit", label = "Profit", w = 80, f = "money" },
            { key = "roi", label = "ROI", w = 50, f = "pct" },
            { key = "sold", label = "Sold/d", w = 50, f = "num" },
            { key = "days", label = "Days", w = 40, f = "num" },
        },
    },
    {
        name = "Farming",
        info = "Open-world farmables. 'Gold/day' = estimated sales per day x market price: how much gold the market absorbs daily. Toggle 'all items' to rank everything.",
        rows = function() return ns.Analysis.Farming(UI.farmAll) end,
        sort = "turnover",
        cols = {
            { key = "name", label = "Item", w = 150, f = "text", align = "LEFT" },
            { key = "cat", label = "Type", w = 60, f = "text" },
            { key = "mkt", label = "Market", w = 75, f = "money" },
            { key = "stack", label = "Stack", w = 70, f = "money" },
            { key = "sold", label = "Sold/d", w = 50, f = "num" },
            { key = "turnover", label = "Gold/day", w = 70, f = "money" },
            { key = "trend", label = "7d vs 30d", w = 60, f = "trend" },
            { key = "where", label = "Where", w = 170, f = "text", align = "LEFT" },
        },
    },
    {
        name = "Time of Day",
        info = "Items whose price is consistently different by hour (server-local hours of YOUR clock). Buy at the cheap hour, post at the expensive one. Needs scans at many different hours over several days.",
        rows = function() return ns.Analysis.TimeOfDay() end,
        sort = "spread",
        topHeight = 70,
        cols = {
            { key = "name", label = "Item", w = 190, f = "text", align = "LEFT" },
            { key = "buyHour", label = "Buy at", w = 60, f = "hour" },
            { key = "loPrice", label = "Price", w = 85, f = "money" },
            { key = "sellHour", label = "Sell at", w = 60, f = "hour" },
            { key = "hiPrice", label = "Price", w = 85, f = "money" },
            { key = "spread", label = "Spread", w = 60, f = "pct" },
            { key = "z", label = "Consistency", w = 80, f = "z" },
            { key = "samples", label = "Samples", w = 60, f = "num" },
        },
    },
    {
        name = "Investments",
        info = "cross-realm: cheaper than other realms (alts' scans / fetch_prices.py). region: cheaper than TSM's region average. dip: well below its own 30-day average.",
        rows = function() return ns.Analysis.Investments() end,
        sort = "upside",
        cols = {
            { key = "name", label = "Item", w = 190, f = "text", align = "LEFT" },
            { key = "kind", label = "Type", w = 80, f = "kind" },
            { key = "now", label = "Now", w = 85, f = "money" },
            { key = "ref", label = "Reference", w = 85, f = "money" },
            { key = "upside", label = "Upside", w = 60, f = "pct" },
            { key = "sold", label = "Sold/d", w = 55, f = "num" },
            { key = "note", label = "Basis", w = 100, f = "text" },
        },
    },
}

-- Overview: the watchlist at a glance
table.insert(TABS, 1, {
    name = "Overview",
    info = "Your watchlist at a glance. Click an item to open its chart. Add items on the Chart page or with right-click in any list.",
    rows = function()
        local rows = {}
        for id in pairs(AHelperDB.watch) do
            local cur = ns.Data.current[id]
            local rec = ns.RealmDB().items[id]
            local alert = ns.Alerts.Get(id)
            local alertText = ""
            if alert then
                alertText = (alert.below and ("< " .. ns.MoneyPlain(alert.below)) or "") ..
                    (alert.above and ("  > " .. ns.MoneyPlain(alert.above)) or "")
            end
            table.insert(rows, {
                id = id, name = ns.Analysis.ItemName(id),
                price = cur and cur.min or (rec and rec.last and rec.last.min),
                d1 = ns.Data.Change(id, 1), d7 = ns.Data.Change(id, 7),
                mkt = ns.Data.Market(id), listed = cur and cur.qty or (rec and rec.last and rec.last.qty),
                sold = ns.Data.SoldPerDay(id), alert = alertText,
            })
        end
        return rows
    end,
    sort = "name",
    cols = {
        { key = "name", label = "Item", w = 210, f = "text", align = "LEFT" },
        { key = "price", label = "Price", w = 95, f = "money" },
        { key = "d1", label = "1d", w = 60, f = "trend" },
        { key = "d7", label = "7d", w = 60, f = "trend" },
        { key = "mkt", label = "Market", w = 95, f = "money" },
        { key = "listed", label = "Listed", w = 60, f = "num" },
        { key = "sold", label = "Sold/d", w = 60, f = "num" },
        { key = "alert", label = "Alerts", w = 150, f = "text", align = "LEFT" },
    },
})

local TAB_BY_NAME = {}
for _, t in ipairs(TABS) do TAB_BY_NAME[t.name] = t end

-- sidebar layout: sections and views
local NAV = {
    { section = "Market" },
    { view = "overview", label = "Overview", tab = "Overview" },
    { view = "chart", label = "Chart" },
    { section = "Opportunities" },
    { view = "deals", label = "Deals", tab = "Deals" },
    { view = "flips", label = "Flips", tab = "Flips" },
    { view = "farming", label = "Farming", tab = "Farming" },
    { view = "tod", label = "Time of Day", tab = "Time of Day" },
    { view = "invest", label = "Investments", tab = "Investments" },
    { section = "Portfolio" },
    { view = "ledger", label = "Ledger", tab = "Ledger" },
    { view = "history", label = "History", tab = "History" },
}
local VIEW = {}
for _, n in ipairs(NAV) do if n.view then VIEW[n.view] = n end end
VIEW.settings = { view = "settings", label = "Settings" }

local function currentTab()
    local v = VIEW[currentView]
    return v and v.tab and TAB_BY_NAME[v.tab]
end

---------------------------------------------------------------------------
-- List rendering
---------------------------------------------------------------------------
local function sortData()
    if not sortKey then return end
    table.sort(data, function(a, b)
        local x, y = a[sortKey], b[sortKey]
        if x == nil and y == nil then return (a.name or "") < (b.name or "") end
        if x == nil then return false end
        if y == nil then return true end
        if type(x) ~= type(y) then x, y = tostring(x), tostring(y) end
        if x == y then return (a.name or "") < (b.name or "") end
        if sortAsc then return x < y else return x > y end
    end)
end

local function renderRows()
    local tab = currentTab()
    if not tab then return end
    local maxOff = math.max(0, #data - visibleRows)
    if offset > maxOff then offset = maxOff end
    for i = 1, MAX_ROWS do
        local row = list.rows[i]
        local r = i <= visibleRows and data[i + offset]
        if r then
            row.data = r
            for c, col in ipairs(tab.cols) do
                local text = fmt[col.f](r[col.key])
                if col.key == "name" then
                    local _, _, q = ns.ItemInfo(r.id)
                    local color = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
                    if color then text = color.hex .. text .. "|r" end
                    if AHelperDB.watch[r.id] then text = "|TInterface\\RaidFrame\\ReadyCheck-Ready:12|t" .. text end
                end
                row.cells[c]:SetText(text)
            end
            row:Show()
        else
            row.data = nil
            row:Hide()
        end
    end
    list.count:SetText(#data > 0 and string.format("%d-%d of %d", offset + 1, math.min(#data, offset + visibleRows), #data) or "no results")
end

local function layoutColumns()
    local tab = currentTab()
    for _, h in ipairs(header.btns) do h:Hide() end
    for _, row in ipairs(list.rows) do for _, c in ipairs(row.cells) do c:Hide() end end
    if not tab then return end
    local x = 0
    for c, col in ipairs(tab.cols) do
        local h = header.btns[c]
        h:ClearAllPoints()
        h:SetPoint("TOPLEFT", header, "TOPLEFT", x, 0)
        h:SetWidth(col.w)
        local sk = col.sortKey or col.key
        h.text:SetText(col.label .. (sortKey == sk and (sortAsc and " ^" or " v") or ""))
        h.text:SetJustifyH(col.align or "RIGHT")
        h.key = sk
        h:Show()
        for _, row in ipairs(list.rows) do
            local fs = row.cells[c]
            fs:ClearAllPoints()
            fs:SetPoint("LEFT", row, "LEFT", x + 4, 0)
            fs:SetWidth(col.w - 6)
            fs:SetJustifyH(col.align or "RIGHT")
            fs:Show()
        end
        x = x + col.w
    end
end

local function drawHourChart()
    local hours = ns.Analysis.MarketHours()
    local lo, hi
    for h = 0, 23 do
        local v = hours[h]
        if v then lo = math.min(lo or v, v); hi = math.max(hi or v, v) end
    end
    for h = 0, 23 do
        local bar = hourChart.bars[h]
        local v = hours[h]
        if v and lo and hi and hi > lo then
            local t = (v - lo) / (hi - lo)
            bar:SetHeight(4 + t * 36)
            bar:SetColorTexture(0.2 + 0.8 * t, 1 - 0.7 * t, 0.2, 0.9)
        else
            bar:SetHeight(2)
            bar:SetColorTexture(0.4, 0.4, 0.4, 0.6)
        end
    end
end

---------------------------------------------------------------------------
-- View switching / refresh
---------------------------------------------------------------------------
local function scanAge()
    local realm = ns.RealmDB()
    if not realm.lastScan or realm.lastScan == 0 then return "|cffff5555●|r No scans yet" end
    local age = time() - realm.lastScan
    local txt = age < 60 and "just now" or age < 3600 and (math.floor(age / 60) .. "m ago")
        or age < 86400 and (math.floor(age / 3600) .. "h ago") or (math.floor(age / 86400) .. "d ago")
    local dot = age < 1800 and "|cff40ff40●|r" or age < 86400 and "|cffffcc00●|r" or "|cffff5555●|r"
    return string.format("%s Scanned %s  ·  %d scans", dot, txt, realm.scans or 0)
end

local function updateTopBar()
    if not frame then return end
    if statusMsg and GetTime() - statusAt < 8 then
        statusText:SetText(statusMsg)
    else
        statusText:SetText(scanAge())
    end
    local last = ns.RealmDB().lastScan or 0
    local wait = 900 - (time() - last)
    if ns.Scanner.state ~= "idle" then
        scanBtn:SetText("Scanning...")
    elseif wait > 0 then
        scanBtn:SetText(string.format("Scan in %d:%02d", math.floor(wait / 60), wait % 60))
    else
        scanBtn:SetText("Full scan")
    end
    snipeBtn:SetText(ns.Scanner.sniper and "Stop sniper" or "Sniper")
    local open = ns.Scanner.ahOpen
    scanBtn:SetEnabled(open)
    snipeBtn:SetEnabled(open)
    scanBtn:SetAlpha(open and 1 or 0.5)
    snipeBtn:SetAlpha(open and 1 or 0.5)
end

function UI.Refresh()
    if not frame or not frame:IsShown() then return end
    for _, b in ipairs(navButtons) do b:SetSelected(b.view == currentView) end
    local tab = currentTab()
    local isChart, isSettings = currentView == "chart", currentView == "settings"

    ns.ChartView.SetShown(isChart)
    settingsPanel:SetShown(isSettings)
    list:SetShown(tab ~= nil)
    header:SetShown(tab ~= nil)
    infoText:SetShown(tab ~= nil)
    list.count:SetShown(tab ~= nil)
    hourChart:SetShown(tab ~= nil and tab.topHeight ~= nil)
    ledgerPanel:SetShown(tab ~= nil and (tab.name == "Ledger" or tab.name == "History"))
    UI.farmToggle:SetShown(tab ~= nil and tab.name == "Farming")
    UI.queueBtn:SetShown(tab ~= nil and tab.name == "Deals")

    if isChart then ns.ChartView.Refresh() return end
    if isSettings then settingsPanel.Refresh() return end
    if not tab then return end

    ledgerPanel.track:SetShown(tab.name == "Ledger")
    ledgerPanel.allBtn:SetShown(tab.name == "History")
    ledgerPanel.importBtn:SetShown(tab.name == "History")
    local info = tab.info
    if type(info) == "function" then info = info() end
    infoText:SetText(info or "")

    local top = -26 - (tab.topHeight or 0)
    header:ClearAllPoints()
    header:SetPoint("TOPLEFT", content, "TOPLEFT", 8, top)
    header:SetPoint("RIGHT", content, "RIGHT", -8, 0)
    local bottomSpace = 40
    visibleRows = math.min(MAX_ROWS, math.floor((content:GetHeight() + top - 20 - bottomSpace) / ROW_H))
    if tab.topHeight then drawHourChart() end
    data = tab.rows() or {}
    sortData()
    layoutColumns()
    renderRows()
end

function UI.SetStatus(msg)
    statusMsg, statusAt = msg, GetTime()
    if statusText then updateTopBar() end
end

function UI.UpdateButtons() updateTopBar() end

function UI.SelectView(view)
    if not VIEW[view] then return end
    currentView = view
    local tab = currentTab()
    if tab then
        sortKey = tab.sort
        sortAsc = (sortKey == "name")
        offset = 0
    end
    UI.Refresh()
end

-- Open the chart page for an item
function UI.ShowItem(id)
    if not id then return end
    if not frame then UI.Build() end
    ns.ChartView.Select(id)
    frame:Show()
    UI.SelectView("chart")
end

---------------------------------------------------------------------------
-- Row actions
---------------------------------------------------------------------------
local function searchAH(id)
    local name = ns.ItemInfo(id) or (ns.RealmDB().items[id] or {}).name
    if not name then return end
    -- modern auction house (WoW Forever / C_AuctionHouse)
    if AuctionHouseFrame and AuctionHouseFrame:IsShown() then
        local bar = AuctionHouseFrame.SearchBar
        if bar and bar.SetSearchText and bar.StartSearch then
            if AuctionHouseFrame.SetDisplayMode and AuctionHouseFrameDisplayMode then
                pcall(AuctionHouseFrame.SetDisplayMode, AuctionHouseFrame, AuctionHouseFrameDisplayMode.Buy)
            end
            bar:SetSearchText(name)
            bar:StartSearch()
        end
        return
    end
    if not AuctionFrame or not AuctionFrame:IsShown() then return end
    if AuctionFrameTab1 and AuctionFrameTab_OnClick then AuctionFrameTab_OnClick(AuctionFrameTab1) end
    if BrowseName then
        BrowseName:SetText(name)
        if ExactMatchCheckButton then ExactMatchCheckButton:SetChecked(true) end
        if AuctionFrameBrowse_Search then AuctionFrameBrowse_Search() end
    end
end


UI.SearchAH = searchAH

local function rowClick(self, button)
    local r = self.data
    if not r then return end
    local tab = currentTab()
    local tabName = tab and tab.name
    if tabName == "Ledger" and button == "RightButton" then
        if r.id then
            ns.Ledger.Track(r.id, not ns.Ledger.IsTracked(r.id))
            ns.Print(ns.Ledger.IsTracked(r.id) and "tracking" or "stopped tracking", r.name)
            UI.Refresh()
        end
        return
    elseif tabName == "Ledger" and not IsShiftKeyDown() and not IsAltKeyDown() then
        UI.historyFilter = r.key or r.id
        UI.SelectView("history")
        return
    end
    if IsShiftKeyDown() then
        local _, link = ns.ItemInfo(r.id)
        if link then ChatEdit_InsertLink(link) end
    elseif IsAltKeyDown() and r.id then
        ns.Ledger.Track(r.id, not ns.Ledger.IsTracked(r.id))
        ns.Print(ns.Ledger.IsTracked(r.id) and "tracking in ledger:" or "removed from ledger:", r.name)
    elseif IsControlKeyDown() then
        AHelperDB.ignore[r.id] = not AHelperDB.ignore[r.id] or nil
        ns.Print(AHelperDB.ignore[r.id] and "ignoring" or "unignored", r.name)
        UI.Refresh()
    elseif button == "RightButton" then
        if AHelperDB.watch[r.id] then
            AHelperDB.watch[r.id] = nil
            ns.Print("removed from watchlist:", r.name)
        else
            AHelperDB.watch[r.id] = {}
            ns.Print("added to watchlist:", r.name)
        end
        UI.Refresh()
    elseif r.id then
        UI.ShowItem(r.id)
    end
end

---------------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------------
local SETTINGS = {
    { key = "vendorPopup", label = "Popup: auctions cheaper than vendor price", type = "bool" },
    { key = "vendorMinProfit", label = "  Min vendor-flip profit (copper)", type = "num" },
    { key = "dealPopup", label = "Popup: auctions far below market value", type = "bool" },
    { key = "dealMaxPct", label = "  Max % of market to count as a deal", type = "num" },
    { key = "dealMinProfit", label = "  Min deal profit (copper)", type = "num" },
    { key = "dealMinSamples", label = "  Days of data needed before trusting market", type = "num" },
    { key = "maxPopupSpend", label = "Never offer a buy above (copper)", type = "num" },
    { key = "popupSound", label = "Play sound on popup", type = "bool" },
    { key = "snipeInterval", label = "Sniper delay between items (sec)", type = "num" },
    { key = "investMinPct", label = "Investment: min % below reference", type = "num" },
    { key = "hourMinSamples", label = "Time of day: samples per hour needed", type = "num" },
    { key = "hourMinSpreadPct", label = "Time of day: min spread %", type = "num" },
    { key = "undercut", label = "Undercut by (copper)", type = "num" },
    { key = "historyDays", label = "Days of history to keep", type = "num" },
    { key = "tooltip", label = "Show prices in item tooltips", type = "bool" },
    { key = "useAuctionator", label = "Use Auctionator prices when AHelper has none", type = "bool" },
    { key = "minimap", label = "Show minimap button", type = "bool", onChange = function() ns.Minimap.Update() end },
    { key = "useTSM", label = "Use TradeSkillMaster price & sales data", type = "bool" },
    { key = "showPct", label = "Show % of market on AH listings", type = "bool" },
    { key = "pctOffset", label = "  % label position (more negative = left)", type = "num" },
}

local function buildSettings()
    settingsPanel = CreateFrame("Frame", nil, content)
    settingsPanel:SetPoint("TOPLEFT", 16, -16)
    settingsPanel:SetPoint("BOTTOMRIGHT", -16, 16)
    settingsPanel.widgets = {}
    for i, s in ipairs(SETTINGS) do
        local col = (i > 10) and 1 or 0
        local y = -((i - 1) % 10) * 30
        local x = col * 370
        if s.type == "bool" then
            local cb = CreateFrame("CheckButton", nil, settingsPanel, "UICheckButtonTemplate")
            cb:SetSize(24, 24)
            cb:SetPoint("TOPLEFT", x, y)
            local t = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            t:SetPoint("LEFT", cb, "RIGHT", 4, 0)
            t:SetText(s.label)
            cb:SetScript("OnClick", function(self)
                ns.settings[s.key] = self:GetChecked() and true or false
                if s.onChange then s.onChange() end
            end)
            cb.refresh = function() cb:SetChecked(ns.settings[s.key]) end
            settingsPanel.widgets[i] = cb
        else
            local eb = CreateFrame("EditBox", nil, settingsPanel, "InputBoxTemplate")
            eb:SetSize(70, 20)
            eb:SetPoint("TOPLEFT", x + 6, y - 2)
            eb:SetAutoFocus(false)
            local t = eb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            t:SetPoint("LEFT", eb, "RIGHT", 8, 0)
            t:SetText(s.label)
            local function commit(self)
                local v = tonumber(self:GetText())
                if v then ns.settings[s.key] = v end
                self:SetText(tostring(ns.settings[s.key]))
                self:ClearFocus()
            end
            eb:SetScript("OnEnterPressed", commit)
            eb:SetScript("OnEditFocusLost", commit)
            eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
            eb.refresh = function() eb:SetText(tostring(ns.settings[s.key])) end
            settingsPanel.widgets[i] = eb
        end
    end
    local note = settingsPanel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    note:SetPoint("BOTTOMLEFT", 0, 0)
    note:SetPoint("RIGHT", 0, 0)
    note:SetJustifyH("LEFT")
    note:SetText("1g = 10000 copper. Purchases made through AHelper are logged in AHelperDB.purchases. /ahh for chat commands.")
    settingsPanel.Refresh = function()
        for _, w in pairs(settingsPanel.widgets) do w.refresh() end
    end
end


---------------------------------------------------------------------------
-- Ledger panel (track box / show all / import)
---------------------------------------------------------------------------
local function buildLedgerPanel()
    ledgerPanel = CreateFrame("Frame", nil, content)
    ledgerPanel:SetPoint("BOTTOMLEFT", 8, 4)
    ledgerPanel:SetPoint("BOTTOMRIGHT", -110, 4)
    ledgerPanel:SetHeight(28)

    local track = CreateFrame("Frame", nil, ledgerPanel)
    track:SetAllPoints()
    ledgerPanel.track = track
    local l1 = track:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    l1:SetPoint("LEFT", 0, 0)
    l1:SetText("Track item:")
    local box = CreateFrame("EditBox", nil, track, "InputBoxTemplate")
    box:SetSize(220, 20)
    box:SetPoint("LEFT", l1, "RIGHT", 10, 0)
    box:SetAutoFocus(false)
    local add = CreateFrame("Button", nil, track, "UIPanelButtonTemplate")
    add:SetSize(70, 22)
    add:SetPoint("LEFT", box, "RIGHT", 8, 0)
    add:SetText("Track")
    local function doAdd()
        local id = ns.ResolveItem(box:GetText())
        if not id then ns.Print("unknown item (shift-click an item link into the box)") return end
        ns.Ledger.Track(id, true)
        ns.Print("tracking", ns.ItemInfo(id) or id)
        box:SetText("")
        box:ClearFocus()
        UI.Refresh()
    end
    add:SetScript("OnClick", doAdd)
    box:SetScript("OnEnterPressed", doAdd)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    hooksecurefunc("ChatEdit_InsertLink", function(link)
        if box:HasFocus() and link then box:SetText(link) end
    end)
    local all = CreateFrame("CheckButton", nil, track, "UICheckButtonTemplate")
    all:SetSize(22, 22)
    all:SetPoint("LEFT", add, "RIGHT", 16, 0)
    local at = all:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    at:SetPoint("LEFT", all, "RIGHT", 2, 0)
    at:SetText("show all items, not just tracked")
    all:SetScript("OnClick", function(self) UI.ledgerAll = self:GetChecked() UI.Refresh() end)

    local allBtn = CreateFrame("Button", nil, ledgerPanel, "UIPanelButtonTemplate")
    allBtn:SetSize(90, 22)
    allBtn:SetPoint("LEFT", 0, 0)
    allBtn:SetText("All items")
    allBtn:SetScript("OnClick", function() UI.historyFilter = nil UI.Refresh() end)
    ledgerPanel.allBtn = allBtn

    local imp = CreateFrame("Button", nil, ledgerPanel, "UIPanelButtonTemplate")
    imp:SetSize(130, 22)
    imp:SetPoint("RIGHT", 0, 0)
    imp:SetText("Import from TSM")
    imp:SetScript("OnClick", function() ns.Ledger.PromptTSMImport() end)
    ledgerPanel.importBtn = imp
end


---------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------
local function buildTableView()
    infoText = content:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    infoText:SetPoint("TOPLEFT", 10, -8)
    infoText:SetPoint("RIGHT", -10, 0)
    infoText:SetJustifyH("LEFT")
    infoText:SetHeight(14)

    hourChart = CreateFrame("Frame", nil, content)
    hourChart:SetPoint("TOPLEFT", 10, -26)
    hourChart:SetPoint("RIGHT", -10, 0)
    hourChart:SetHeight(64)
    local hl = hourChart:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hl:SetPoint("TOPLEFT", 0, 0)
    hl:SetText("Whole market by hour (green = cheap, red = expensive):")
    hourChart.bars = {}
    for h = 0, 23 do
        local bar = hourChart:CreateTexture(nil, "ARTWORK")
        bar:SetWidth(24)
        bar:SetPoint("BOTTOMLEFT", hourChart, "BOTTOMLEFT", 4 + h * 34, 12)
        bar:SetColorTexture(0.4, 0.4, 0.4, 0.6)
        bar:SetHeight(2)
        hourChart.bars[h] = bar
        local lbl = hourChart:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        lbl:SetPoint("TOP", bar, "BOTTOM", 0, -1)
        lbl:SetText(h)
    end

    header = CreateFrame("Frame", nil, content)
    header:SetHeight(ROW_H)
    local hbg = header:CreateTexture(nil, "BACKGROUND")
    hbg:SetAllPoints()
    hbg:SetColorTexture(0.16, 0.13, 0.08, 0.9)
    header.btns = {}
    for c = 1, 10 do
        local h = CreateFrame("Button", nil, header)
        h:SetHeight(ROW_H)
        h.text = h:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        h.text:SetPoint("LEFT", 4, 0)
        h.text:SetPoint("RIGHT", -2, 0)
        h:SetHighlightTexture("Interface\\Buttons\\WHITE8X8")
        h:GetHighlightTexture():SetVertexColor(1, 0.85, 0.4, 0.08)
        h:SetScript("OnClick", function(self)
            if sortKey == self.key then sortAsc = not sortAsc else sortKey = self.key; sortAsc = (self.key == "name") end
            sortData() layoutColumns() renderRows()
        end)
        header.btns[c] = h
    end

    list = CreateFrame("Frame", nil, content)
    list:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -1)
    list:SetPoint("RIGHT", content, "RIGHT", -8, 0)
    list:SetHeight(MAX_ROWS * ROW_H)
    list.rows = {}
    for i = 1, MAX_ROWS do
        local row = CreateFrame("Button", nil, list)
        row:SetHeight(ROW_H)
        row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
        row:SetPoint("RIGHT", list, "RIGHT", 0, 0)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row:SetHighlightTexture("Interface\\Buttons\\WHITE8X8")
        row:GetHighlightTexture():SetVertexColor(1, 0.85, 0.4, 0.10)
        if i % 2 == 0 then
            local bg = row:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints()
            bg:SetColorTexture(1, 1, 1, 0.03)
        end
        row.cells = {}
        for c = 1, 10 do
            local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            fs:SetWordWrap(false)
            row.cells[c] = fs
        end
        row:SetScript("OnClick", rowClick)
        row:SetScript("OnEnter", function(self)
            if not self.data or not self.data.id then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetHyperlink("item:" .. self.data.id)
            GameTooltip:AddLine(" ")
            local tab = currentTab()
            if tab and tab.name == "Ledger" then
                GameTooltip:AddLine("Click: history   Right: track/untrack   Shift: link", 0.6, 0.6, 0.6)
            else
                GameTooltip:AddLine("Click: chart   Right: watchlist   Shift: link   Alt: ledger   Ctrl: ignore", 0.6, 0.6, 0.6)
            end
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", GameTooltip_Hide)
        list.rows[i] = row
    end
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(_, delta)
        offset = math.max(0, offset - delta * 3)
        renderRows()
    end)
    list.count = content:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    list.count:SetPoint("BOTTOMRIGHT", -10, 8)

    UI.farmToggle = CreateFrame("CheckButton", nil, content, "UICheckButtonTemplate")
    UI.farmToggle:SetSize(20, 20)
    UI.farmToggle:SetPoint("BOTTOMLEFT", 8, 6)
    local ft = UI.farmToggle:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ft:SetPoint("LEFT", UI.farmToggle, "RIGHT", 2, 0)
    ft:SetText("rank all items, not just farmables")
    UI.farmToggle:SetScript("OnClick", function(self) UI.farmAll = self:GetChecked() UI.Refresh() end)

    UI.queueBtn = UI.FlatButton(content, "Queue all", 100, 22)
    UI.queueBtn:SetPoint("BOTTOMLEFT", 8, 6)
    UI.queueBtn:SetScript("OnClick", function()
        if not ns.Scanner.ahOpen then ns.Print("open the auction house first") return end
        local n = ns.Scanner.QueueDeals()
        if n == 0 then
            ns.Print("no deals to queue - do a full scan first")
        else
            ns.Print(n .. " deals queued. Press your Buy key (Key Bindings > AddOns > AHelper) or click Buy for each.")
        end
    end)
end

function UI.Build()
    if frame then return end
    frame = CreateFrame("Frame", "AHelperFrame", UIParent, "BackdropTemplate")
    frame:SetSize(W, H)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("HIGH")
    frame:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = false, edgeSize = 24,
        insets = { left = 6, right = 6, top = 6, bottom = 6 },
    })
    frame:SetBackdropColor(T.bg[1], T.bg[2], T.bg[3], T.bg[4])
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:SetClampedToScreen(true)
    table.insert(UISpecialFrames, "AHelperFrame")
    frame:Hide()

    -- title strip
    local strip = frame:CreateTexture(nil, "ARTWORK")
    strip:SetPoint("TOPLEFT", 7, -7)
    strip:SetPoint("TOPRIGHT", -7, -7)
    strip:SetHeight(24)
    strip:SetColorTexture(0.16, 0.10, 0.05, 1)
    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", 0, -11)
    title:SetText("AHelper Terminal")
    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)

    -- top bar
    scanBtn = UI.FlatButton(frame, "Full scan", 110, 24)
    scanBtn:SetPoint("TOPRIGHT", -14, -38)
    scanBtn:SetScript("OnClick", function() ns.Scanner.StartFullScan() end)
    snipeBtn = UI.FlatButton(frame, "Sniper", 90, 24)
    snipeBtn:SetPoint("RIGHT", scanBtn, "LEFT", -6, 0)
    snipeBtn:SetScript("OnClick", function() ns.Scanner.ToggleSniper() end)
    statusText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    statusText:SetPoint("RIGHT", snipeBtn, "LEFT", -14, 0)
    statusText:SetPoint("LEFT", frame, "LEFT", SIDEBAR_W + 30, 0)
    statusText:SetJustifyH("RIGHT")
    statusText:SetWordWrap(false)

    -- sidebar
    local side = UI.Panel(frame)
    side:SetPoint("TOPLEFT", 12, -36)
    side:SetPoint("BOTTOMLEFT", 12, 12)
    side:SetWidth(SIDEBAR_W)
    navButtons = {}
    local y = -8
    for _, n in ipairs(NAV) do
        if n.section then
            local fs = side:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            fs:SetPoint("TOPLEFT", 10, y - 4)
            fs:SetText(n.section)
            y = y - 22
        else
            local b = UI.FlatButton(side, n.label, SIDEBAR_W - 16, 22)
            b:GetFontString():ClearAllPoints()
            b:GetFontString():SetPoint("LEFT", 10, 0)
            b:SetPoint("TOPLEFT", 8, y)
            b.view = n.view
            b:SetScript("OnClick", function() UI.SelectView(n.view) end)
            table.insert(navButtons, b)
            y = y - 25
        end
    end
    local setBtn = UI.FlatButton(side, "Settings", SIDEBAR_W - 16, 22)
    setBtn:GetFontString():ClearAllPoints()
    setBtn:GetFontString():SetPoint("LEFT", 10, 0)
    setBtn:SetPoint("BOTTOMLEFT", 8, 26)
    setBtn.view = "settings"
    setBtn:SetScript("OnClick", function() UI.SelectView("settings") end)
    table.insert(navButtons, setBtn)
    local ver = side:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    ver:SetPoint("BOTTOMLEFT", 10, 8)
    ver:SetText("v" .. ns.version)

    -- content area
    content = UI.Panel(frame)
    content:SetPoint("TOPLEFT", side, "TOPRIGHT", 6, -32)
    content:SetPoint("BOTTOMRIGHT", -12, 12)
    UI.content = content

    buildTableView()
    buildSettings()
    buildLedgerPanel()
    ns.ChartView.Build(content)

    -- top bar ticker
    local elapsed = 0
    frame:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed >= 1 then elapsed = 0 updateTopBar() end
    end)
    frame:SetScript("OnShow", function() updateTopBar() UI.Refresh() end)
    UI.SelectView(currentView)
end

function UI.Toggle()
    if not frame then UI.Build() end
    frame:SetShown(not frame:IsShown())
end

function UI.OnAHShow()
    if not frame then UI.Build() end
    updateTopBar()
    local ahFrame = AuctionHouseFrame or AuctionFrame
    if ahFrame and not UI.ahButton then
        local b = CreateFrame("Button", nil, ahFrame, "UIPanelButtonTemplate")
        b:SetSize(80, 20)
        if ahFrame == AuctionHouseFrame then
            b:SetPoint("TOPRIGHT", ahFrame, "TOPRIGHT", -30, -1)
        else
            b:SetPoint("TOPRIGHT", ahFrame, "TOPRIGHT", -60, -14)
        end
        b:SetText("AHelper")
        b:SetScript("OnClick", UI.Toggle)
        UI.ahButton = b
    end
end

ns.On("AUCTION_HOUSE_CLOSED", function() if frame then updateTopBar() end end)
