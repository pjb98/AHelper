-- AHelper: Chart page. Watchlist column | item chart (candles, MA 7/25, volume) | market depth + price alerts.
local _, ns = ...
local CV = {}
ns.ChartView = CV

local root, watchCol, center, right
local selected
local days = 30
local mode = "candles"   -- candles | line
local showMA, showUsual = true, false
local series = {}
local hoverIdx

local GREEN = { 0.25, 0.85, 0.35 }
local RED = { 0.95, 0.38, 0.38 }
local DAY_RANGES = { 7, 14, 30, 45 }

local function UI() return ns.UI end

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------
local function fs(parent, font, justify)
    local f = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    if justify then f:SetJustifyH(justify) end
    f:SetWordWrap(false)
    return f
end

local function pctText(v)
    if not v then return "" end
    local c = v >= 0 and "|cff40ff40" or "|cffff6060"
    return string.format("%s%+.1f%%|r", c, v)
end

local function icon(id)
    return (GetItemIcon and GetItemIcon(id)) or select(10, GetItemInfo(id)) or "Interface\\Icons\\INV_Misc_QuestionMark"
end

local function currentPrice(id)
    local cur = ns.Data.current[id]
    if cur and cur.min then return cur.min end
    local rec = ns.RealmDB().items[id]
    return rec and rec.last and rec.last.min
end

local function dayLabel(day) return date("%b %d", day * 86400) end

local function watchedSorted()
    local ids = {}
    for id in pairs(AHelperDB.watch) do ids[#ids + 1] = id end
    table.sort(ids, function(a, b) return (ns.Analysis.ItemName(a) or "") < (ns.Analysis.ItemName(b) or "") end)
    return ids
end

---------------------------------------------------------------------------
-- Drawing pools (textures, lines, labels are reused between redraws)
---------------------------------------------------------------------------
local Pool = {}
Pool.__index = Pool
local function newPool(parent, kind, layer)
    return setmetatable({ parent = parent, kind = kind, layer = layer or "ARTWORK", items = {}, used = 0 }, Pool)
end
function Pool:Reset()
    for i = 1, #self.items do self.items[i]:Hide() end
    self.used = 0
end
function Pool:Get()
    self.used = self.used + 1
    local o = self.items[self.used]
    if not o then
        if self.kind == "tex" then
            o = self.parent:CreateTexture(nil, self.layer)
        elseif self.kind == "line" then
            o = self.parent.CreateLine and self.parent:CreateLine(nil, self.layer) or nil
            if not o then self.used = self.used - 1 return nil end
        else
            o = self.parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        end
        self.items[self.used] = o
    end
    o:ClearAllPoints()
    o:Show()
    return o
end

---------------------------------------------------------------------------
-- Watchlist column
---------------------------------------------------------------------------
local WROW_H = 34
local wOffset = 0

local function addToWatch(text)
    local id = ns.ResolveItem(text)
    if not id then ns.Print("unknown item (shift-click an item link into the box)") return end
    AHelperDB.watch[id] = AHelperDB.watch[id] or {}
    CV.Select(id)
    UI().Refresh()
end

local function renderWatch()
    local ids = watchedSorted()
    local rows = watchCol.rows
    local maxOff = math.max(0, #ids - #rows)
    if wOffset > maxOff then wOffset = maxOff end
    for i, row in ipairs(rows) do
        local id = ids[i + wOffset]
        row.id = id
        if id then
            row.icon:SetTexture(icon(id))
            local name, _, q = ns.ItemInfo(id)
            local color = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
            row.name:SetText((color and color.hex or "|cffffffff") .. (name or ns.Analysis.ItemName(id)) .. "|r")
            row.price:SetText(ns.Money(currentPrice(id), true))
            row.change:SetText(pctText(ns.Data.Change(id, 7)))
            row.sel:SetShown(id == selected)
            row:Show()
        else
            row:Hide()
        end
    end
    watchCol.empty:SetShown(#ids == 0)
end

local function buildWatchCol(parent)
    watchCol = UI().Panel(parent)
    watchCol:SetPoint("TOPLEFT", 6, -6)
    watchCol:SetPoint("BOTTOMLEFT", 6, 6)
    watchCol:SetWidth(176)
    local title = fs(watchCol, "GameFontNormal", "LEFT")
    title:SetPoint("TOPLEFT", 10, -10)
    title:SetText("Watchlist")

    local box = CreateFrame("EditBox", nil, watchCol, "InputBoxTemplate")
    box:SetSize(150, 20)
    box:SetPoint("TOPLEFT", 16, -32)
    box:SetAutoFocus(false)
    local hint = fs(box, "GameFontDisableSmall", "LEFT")
    hint:SetPoint("LEFT", 2, 0)
    hint:SetText("Add item: name or shift-click")
    box:SetScript("OnEditFocusGained", function() hint:Hide() end)
    box:SetScript("OnEditFocusLost", function(self) hint:SetShown(self:GetText() == "") end)
    box:SetScript("OnEnterPressed", function(self)
        addToWatch(self:GetText())
        self:SetText("")
        self:ClearFocus()
    end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    hooksecurefunc("ChatEdit_InsertLink", function(link)
        if box:HasFocus() and link then box:SetText(link) end
    end)

    local h1 = fs(watchCol, "GameFontNormalSmall", "LEFT")
    h1:SetPoint("TOPLEFT", 10, -60)
    h1:SetText("Item")
    local h2 = fs(watchCol, "GameFontNormalSmall", "RIGHT")
    h2:SetPoint("TOPRIGHT", -10, -60)
    h2:SetText("7d %")

    watchCol.rows = {}
    for i = 1, 12 do
        local row = CreateFrame("Button", nil, watchCol)
        row:SetHeight(WROW_H)
        row:SetPoint("TOPLEFT", 2, -74 - (i - 1) * WROW_H)
        row:SetPoint("RIGHT", watchCol, "RIGHT", -2, 0)
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row:SetHighlightTexture("Interface\\Buttons\\WHITE8X8")
        row:GetHighlightTexture():SetVertexColor(1, 0.85, 0.4, 0.08)
        row.sel = row:CreateTexture(nil, "BACKGROUND")
        row.sel:SetAllPoints()
        row.sel:SetColorTexture(0.55, 0.43, 0.10, 0.55)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(26, 26)
        row.icon:SetPoint("LEFT", 6, 0)
        row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        row.name = fs(row, "GameFontHighlightSmall", "LEFT")
        row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 6, 0)
        row.name:SetPoint("RIGHT", -44, 0)
        row.price = fs(row, "GameFontHighlightSmall", "LEFT")
        row.price:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 6, 0)
        row.change = fs(row, "GameFontHighlightSmall", "RIGHT")
        row.change:SetPoint("RIGHT", -6, 0)
        row:SetScript("OnClick", function(self, button)
            if not self.id then return end
            if button == "RightButton" then
                AHelperDB.watch[self.id] = nil
                ns.Print("removed from watchlist:", ns.ItemInfo(self.id) or self.id)
                if selected == self.id then selected = nil end
                CV.Refresh()
            elseif IsShiftKeyDown() then
                local _, link = ns.ItemInfo(self.id)
                if link then ChatEdit_InsertLink(link) end
            else
                CV.Select(self.id)
                CV.Refresh()
            end
        end)
        row:SetScript("OnEnter", function(self)
            if not self.id then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetHyperlink("item:" .. self.id)
            GameTooltip:AddLine("Click: chart   Right-click: remove", 0.6, 0.6, 0.6)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", GameTooltip_Hide)
        watchCol.rows[i] = row
    end
    watchCol:EnableMouseWheel(true)
    watchCol:SetScript("OnMouseWheel", function(_, delta)
        wOffset = math.max(0, wOffset - delta)
        renderWatch()
    end)
    watchCol.empty = fs(watchCol, "GameFontDisableSmall", "LEFT")
    watchCol.empty:SetPoint("TOPLEFT", 12, -80)
    watchCol.empty:SetPoint("RIGHT", -10, 0)
    watchCol.empty:SetWordWrap(true)
    watchCol.empty:SetText("Nothing watched yet. Type an item name above, or right-click an item in any list.")
end

---------------------------------------------------------------------------
-- Center: header, controls, chart, stat tiles
---------------------------------------------------------------------------
local chart, plot, vol, pools, readout, tiles, rangeBtns, modeBtn, maCheck, usualCheck, crossLine, priceTag
local hdr = {}
local PAD_R = 62   -- room for price labels on the right
local VOL_H = 44

local function yFor(p, lo, hi, ph)
    if hi <= lo then return ph / 2 end
    return (p - lo) / (hi - lo) * (ph - 12) + 6
end

local function movingAvg(n)
    local out = {}
    for i = 1, #series do
        if i >= n then
            local s = 0
            for k = i - n + 1, i do s = s + series[k].c end
            out[i] = s / n
        elseif i >= math.min(n, 3) then
            local s = 0
            for k = 1, i do s = s + series[k].c end
            out[i] = s / i
        end
    end
    return out
end

local function setReadout(i)
    local s = series[i]
    if not s then readout:SetText("") return end
    local prev = series[i - 1]
    local chg = prev and prev.c > 0 and ((s.c / prev.c - 1) * 100) or nil
    local ma7 = movingAvg(7)[i]
    readout:SetText(string.format("%s   O %s  H %s  L %s  C %s  %s   sold %d%s",
        dayLabel(s.day), ns.Money(s.o, true), ns.Money(s.h, true), ns.Money(s.l, true), ns.Money(s.c, true),
        pctText(chg), math.floor(s.vol + 0.5), ma7 and ("   |cff66aaffMA7 " .. ns.Money(ma7, true) .. "|r") or ""))
end

local function drawLine(pool, x1, y1, x2, y2, r, g, b, a, thick)
    local l = pool:Get()
    if not l then return end
    l:SetThickness(thick or 1.5)
    l:SetColorTexture(r, g, b, a or 1)
    l:SetStartPoint("BOTTOMLEFT", plot, x1, y1)
    l:SetEndPoint("BOTTOMLEFT", plot, x2, y2)
end

local function drawChart()
    pools.tex:Reset() pools.line:Reset() pools.label:Reset() pools.vol:Reset()
    crossLine:Hide()
    priceTag:Hide()
    local pw, ph = plot:GetWidth(), plot:GetHeight()
    if pw <= 0 or ph <= 0 then return end
    if #series == 0 then
        chart.empty:Show()
        readout:SetText("")
        return
    end
    chart.empty:Hide()

    local lo, hi = math.huge, 0
    for _, s in ipairs(series) do
        lo = math.min(lo, s.l); hi = math.max(hi, s.h)
    end
    local usual = showUsual and ns.Data.Market(selected) or nil
    if usual then lo = math.min(lo, usual); hi = math.max(hi, usual) end
    local span = hi - lo
    if span <= 0 then span = hi * 0.1 + 1 end
    lo = math.max(0, lo - span * 0.08); hi = hi + span * 0.08

    -- grid + price labels
    for k = 0, 4 do
        local p = lo + (hi - lo) * k / 4
        local y = yFor(p, lo, hi, ph)
        local g = pools.tex:Get()
        g:SetColorTexture(1, 1, 1, 0.06)
        g:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", 0, y)
        g:SetSize(pw, 1)
        local lbl = pools.label:Get()
        lbl:SetPoint("LEFT", plot, "BOTTOMRIGHT", 6, y)
        lbl:SetText(ns.Money(p, true))
    end

    local n = #series
    local slot = pw / n
    local bodyW = math.max(2, math.min(18, slot * 0.6))
    local maxVol = 0
    for _, s in ipairs(series) do maxVol = math.max(maxVol, s.vol) end

    local prevX, prevY
    for i, s in ipairs(series) do
        local cx = (i - 0.5) * slot
        local up = s.c >= s.o
        local col = up and GREEN or RED
        if mode == "candles" then
            local wick = pools.tex:Get()
            wick:SetColorTexture(col[1], col[2], col[3], 0.9)
            local yl, yh = yFor(s.l, lo, hi, ph), yFor(s.h, lo, hi, ph)
            wick:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", cx - 0.5, yl)
            wick:SetSize(1, math.max(1, yh - yl))
            local body = pools.tex:Get()
            body:SetColorTexture(col[1], col[2], col[3], 1)
            local yo, yc = yFor(s.o, lo, hi, ph), yFor(s.c, lo, hi, ph)
            body:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", cx - bodyW / 2, math.min(yo, yc))
            body:SetSize(bodyW, math.max(2, math.abs(yc - yo)))
        else
            local y = yFor(s.c, lo, hi, ph)
            if prevX then drawLine(pools.line, prevX, prevY, cx, y, 0.95, 0.8, 0.3, 1, 2) end
            prevX, prevY = cx, y
        end
        -- volume
        if maxVol > 0 and s.vol > 0 then
            local v = pools.vol:Get()
            v:SetColorTexture(col[1], col[2], col[3], 0.55)
            v:SetPoint("BOTTOMLEFT", vol, "BOTTOMLEFT", cx - bodyW / 2, 0)
            v:SetSize(bodyW, math.max(1, s.vol / maxVol * (VOL_H - 4)))
        end
    end

    -- moving averages
    if showMA then
        for _, spec in ipairs({ { 7, 0.4, 0.65, 1 }, { 25, 0.85, 0.5, 1 } }) do
            local ma = movingAvg(spec[1])
            local px, py
            for i = 1, n do
                if ma[i] then
                    local x, y = (i - 0.5) * slot, yFor(ma[i], lo, hi, ph)
                    if px then drawLine(pools.line, px, py, x, y, spec[2], spec[3], spec[4], 0.9, 1.2) end
                    px, py = x, y
                end
            end
        end
    end

    -- usual price (market value) line
    if usual then
        local y = yFor(usual, lo, hi, ph)
        local u = pools.tex:Get()
        u:SetColorTexture(0.7, 0.7, 1, 0.45)
        u:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", 0, y)
        u:SetSize(pw, 1)
        local lbl = pools.label:Get()
        lbl:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", 4, y + 2)
        lbl:SetText("|cffaaaaffusual " .. ns.Money(usual, true) .. "|r")
    end

    -- current price line + tag
    local now = currentPrice(selected) or series[n].c
    local yNow = yFor(now, lo, hi, ph)
    local line = pools.tex:Get()
    line:SetColorTexture(GREEN[1], GREEN[2], GREEN[3], 0.6)
    line:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", 0, yNow)
    line:SetSize(pw, 1)
    priceTag:ClearAllPoints()
    priceTag:SetPoint("LEFT", plot, "BOTTOMRIGHT", 2, yNow)
    priceTag.text:SetText(ns.Money(now, true))
    priceTag:SetWidth(priceTag.text:GetStringWidth() + 8)
    priceTag:Show()

    -- date labels
    local marks = n >= 3 and { 1, math.ceil(n / 2), n } or { 1, n }
    for _, i in ipairs(marks) do
        local lbl = pools.label:Get()
        lbl:SetPoint("TOP", vol, "BOTTOMLEFT", (i - 0.5) * slot, -2)
        lbl:SetText(dayLabel(series[i].day))
    end

    chart.lo, chart.hi, chart.slot = lo, hi, slot
    setReadout(hoverIdx or n)
end

local function setTile(t, label, value)
    t.label:SetText(label)
    t.value:SetText(value)
end

local function refreshCenter()
    local id = selected
    hdr.none:SetShown(not id)
    for _, w in ipairs(hdr.widgets) do w:SetShown(id ~= nil) end
    chart:SetShown(id ~= nil)
    for _, t in ipairs(tiles) do t:SetShown(id ~= nil) end
    if not id then return end

    local name, _, q = ns.ItemInfo(id)
    local color = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    hdr.icon:SetTexture(icon(id))
    hdr.name:SetText((color and color.hex or "|cffffffff") .. (name or ns.Analysis.ItemName(id)) .. "|r")
    local now = currentPrice(id)
    hdr.price:SetText(ns.Money(now) .. "   " .. pctText(ns.Data.Change(id, days)))
    local realm = ns.RealmDB()
    local age = realm.lastScan and realm.lastScan > 0 and (time() - realm.lastScan) or nil
    local mkt, _, src = ns.Data.Market(id)
    hdr.sub:SetText(string.format("showing %dd  ·  %s  ·  market %s%s", days,
        age and (age < 60 and "scanned just now" or ("scanned " .. math.floor(age / 60) .. "m ago")) or "no scans yet",
        ns.Money(mkt, true), src == "tsm" and " (TSM)" or ""))
    hdr.watch:SetChecked(AHelperDB.watch[id] ~= nil)

    for _, b in ipairs(rangeBtns) do b:SetSelected(b.days == days) end
    modeBtn:SetText(mode == "candles" and "Candles" or "Line")
    maCheck:SetChecked(showMA)
    usualCheck:SetChecked(showUsual)

    local tw = (center:GetWidth() - 16 - 18) / 4
    if tw > 0 then for _, t in ipairs(tiles) do t:SetWidth(tw) end end

    series = ns.Data.Series(id, days)
    hoverIdx = nil
    drawChart()

    local hi, lo, sold = nil, nil, 0
    for _, s in ipairs(series) do
        hi = math.max(hi or 0, s.h)
        lo = math.min(lo or math.huge, s.l)
        sold = sold + s.vol
    end
    local cur = ns.Data.current[id]
    local rec = realm.items[id]
    local listed = cur and cur.qty or (rec and rec.last and rec.last.qty)
    local tsmSold = ns.TSM and ns.TSM.SoldPerDay(id)
    setTile(tiles[1], "High (" .. days .. "d)", ns.Money(hi, true))
    setTile(tiles[2], "Low (" .. days .. "d)", ns.Money(lo, true))
    setTile(tiles[3], "Listed now", listed and tostring(listed) or "-")
    if sold > 0 then
        setTile(tiles[4], "Est. sold (" .. days .. "d)", tostring(math.floor(sold + 0.5)))
    elseif tsmSold then
        setTile(tiles[4], "Sold/day (TSM)", string.format("%.1f", tsmSold))
    else
        setTile(tiles[4], "Est. sold", "-")
    end
end

local function buildCenter(parent)
    center = UI().Panel(parent)
    center:SetPoint("TOPLEFT", watchCol, "TOPRIGHT", 6, 0)
    center:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT", -6, 0)
    hdr.widgets = {}
    local function w(x) table.insert(hdr.widgets, x) return x end

    hdr.none = fs(center, "GameFontDisable", "CENTER")
    hdr.none:SetPoint("CENTER")
    hdr.none:SetText("Pick an item from your watchlist, or click any item in another list.")

    hdr.icon = w(center:CreateTexture(nil, "ARTWORK"))
    hdr.icon:SetSize(40, 40)
    hdr.icon:SetPoint("TOPLEFT", 10, -10)
    hdr.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    hdr.name = w(fs(center, "GameFontHighlightLarge", "LEFT"))
    hdr.name:SetPoint("TOPLEFT", hdr.icon, "TOPRIGHT", 10, 0)
    hdr.name:SetPoint("RIGHT", -150, 0)
    hdr.price = w(fs(center, "GameFontHighlightLarge", "LEFT"))
    hdr.price:SetPoint("BOTTOMLEFT", hdr.icon, "BOTTOMRIGHT", 10, 0)
    hdr.sub = w(fs(center, "GameFontDisableSmall", "LEFT"))
    hdr.sub:SetPoint("TOPLEFT", hdr.icon, "BOTTOMLEFT", 0, -6)

    hdr.watch = w(CreateFrame("CheckButton", nil, center, "UICheckButtonTemplate"))
    hdr.watch:SetSize(22, 22)
    hdr.watch:SetPoint("TOPRIGHT", -60, -10)
    local wl = fs(hdr.watch, "GameFontNormal", "LEFT")
    wl:SetPoint("LEFT", hdr.watch, "RIGHT", 2, 0)
    wl:SetText("Watch")
    hdr.watch:SetScript("OnClick", function(self)
        if not selected then return end
        if self:GetChecked() then AHelperDB.watch[selected] = AHelperDB.watch[selected] or {}
        else AHelperDB.watch[selected] = nil end
        renderWatch()
    end)
    local search = w(UI().FlatButton(center, "Search AH", 80, 20))
    search:SetPoint("TOPRIGHT", -10, -36)
    search:SetScript("OnClick", function() if selected then UI().SearchAH(selected) end end)

    -- chart box
    chart = UI().Panel(center, { 0.05, 0.048, 0.045, 1 })
    chart:SetPoint("TOPLEFT", 8, -76)
    chart:SetPoint("BOTTOMRIGHT", -8, 70)

    rangeBtns = {}
    local prev
    for _, d in ipairs(DAY_RANGES) do
        local b = UI().FlatButton(chart, d .. "d", 38, 20)
        if prev then b:SetPoint("LEFT", prev, "RIGHT", 3, 0) else b:SetPoint("TOPLEFT", 8, -6) end
        b.days = d
        b:SetScript("OnClick", function() days = d refreshCenter() end)
        table.insert(rangeBtns, b)
        prev = b
    end
    modeBtn = UI().FlatButton(chart, "Candles", 70, 20)
    modeBtn:SetPoint("LEFT", prev, "RIGHT", 10, 0)
    modeBtn:SetScript("OnClick", function() mode = mode == "candles" and "line" or "candles" refreshCenter() end)
    maCheck = CreateFrame("CheckButton", nil, chart, "UICheckButtonTemplate")
    maCheck:SetSize(20, 20)
    maCheck:SetPoint("LEFT", modeBtn, "RIGHT", 10, 0)
    local mal = fs(maCheck, "GameFontNormalSmall", "LEFT")
    mal:SetPoint("LEFT", maCheck, "RIGHT", 1, 0)
    mal:SetText("MA 7/25")
    maCheck:SetScript("OnClick", function(self) showMA = self:GetChecked() and true or false drawChart() end)
    usualCheck = CreateFrame("CheckButton", nil, chart, "UICheckButtonTemplate")
    usualCheck:SetSize(20, 20)
    usualCheck:SetPoint("LEFT", mal, "RIGHT", 10, 0)
    local ul = fs(usualCheck, "GameFontNormalSmall", "LEFT")
    ul:SetPoint("LEFT", usualCheck, "RIGHT", 1, 0)
    ul:SetText("Usual price")
    usualCheck:SetScript("OnClick", function(self) showUsual = self:GetChecked() and true or false drawChart() end)

    readout = fs(chart, "GameFontHighlightSmall", "LEFT")
    readout:SetPoint("TOPLEFT", 8, -32)
    readout:SetPoint("RIGHT", -8, 0)

    plot = CreateFrame("Frame", nil, chart)
    plot:SetPoint("TOPLEFT", 8, -50)
    plot:SetPoint("BOTTOMRIGHT", -PAD_R, VOL_H + 22)
    vol = CreateFrame("Frame", nil, chart)
    vol:SetPoint("TOPLEFT", plot, "BOTTOMLEFT", 0, -4)
    vol:SetPoint("TOPRIGHT", plot, "BOTTOMRIGHT", 0, -4)
    vol:SetHeight(VOL_H)
    local vbg = vol:CreateTexture(nil, "BACKGROUND")
    vbg:SetAllPoints()
    vbg:SetColorTexture(1, 1, 1, 0.02)

    pools = {
        tex = newPool(plot, "tex", "ARTWORK"),
        line = newPool(plot, "line", "OVERLAY"),
        label = newPool(chart, "label"),
        vol = newPool(vol, "tex", "ARTWORK"),
    }
    crossLine = plot:CreateTexture(nil, "OVERLAY")
    crossLine:SetColorTexture(1, 1, 1, 0.25)
    crossLine:SetWidth(1)
    priceTag = CreateFrame("Frame", nil, chart, "BackdropTemplate")
    priceTag:SetHeight(16)
    priceTag:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8" })
    priceTag:SetBackdropColor(0.1, 0.45, 0.15, 1)
    priceTag.text = fs(priceTag, "GameFontHighlightSmall", "CENTER")
    priceTag.text:SetPoint("CENTER")
    priceTag:SetFrameLevel(plot:GetFrameLevel() + 5)

    plot:SetScript("OnSizeChanged", function() if selected and #series > 0 then drawChart() end end)

    chart.empty = fs(chart, "GameFontDisable", "CENTER")
    chart.empty:SetPoint("CENTER", plot, "CENTER")
    chart.empty:SetText("No price history yet. Full scans at the auction house build it day by day.")

    local hint = fs(chart, "GameFontDisableSmall", "CENTER")
    hint:SetPoint("BOTTOM", 0, 4)
    hint:SetText("Hover a day for details  ·  right-click the chart to set a price alert at that price")

    -- hover + right-click alert
    plot:EnableMouse(true)
    plot:SetScript("OnUpdate", function(self)
        if not self:IsMouseOver() or #series == 0 or not chart.slot then
            if hoverIdx then hoverIdx = nil crossLine:Hide() setReadout(#series) end
            return
        end
        local x = GetCursorPosition() / self:GetEffectiveScale() - self:GetLeft()
        local i = math.max(1, math.min(#series, math.floor(x / chart.slot) + 1))
        if i ~= hoverIdx then
            hoverIdx = i
            crossLine:ClearAllPoints()
            crossLine:SetPoint("TOP", self, "TOPLEFT", (i - 0.5) * chart.slot, 0)
            crossLine:SetPoint("BOTTOM", self, "BOTTOMLEFT", (i - 0.5) * chart.slot, 0)
            crossLine:Show()
            setReadout(i)
        end
    end)
    plot:SetScript("OnMouseUp", function(self, button)
        if button ~= "RightButton" or not selected or not chart.lo then return end
        local _, cy = GetCursorPosition()
        local y = cy / self:GetEffectiveScale() - self:GetBottom()
        local p = chart.lo + (y - 6) / (self:GetHeight() - 12) * (chart.hi - chart.lo)
        p = math.max(1, math.floor(p))
        local a = ns.Alerts.Get(selected) or {}
        local now = currentPrice(selected) or p
        if p < now then a.below = p else a.above = p end
        ns.Alerts.Set(selected, a.below, a.above)
        ns.Print(string.format("alert set: %s %s %s", ns.ItemInfo(selected) or selected,
            p < now and "below" or "above", ns.Money(p)))
        CV.RefreshRight()
    end)

    -- stat tiles
    tiles = {}
    for i = 1, 4 do
        local t = UI().Panel(center, { 0.06, 0.056, 0.05, 1 })
        t:SetHeight(52)
        if i == 1 then t:SetPoint("BOTTOMLEFT", 8, 10) else t:SetPoint("LEFT", tiles[i - 1], "RIGHT", 6, 0) end
        t.label = fs(t, "GameFontNormalSmall", "LEFT")
        t.label:SetPoint("TOPLEFT", 8, -8)
        t.value = fs(t, "GameFontHighlightLarge", "LEFT")
        t.value:SetPoint("BOTTOMLEFT", 8, 8)
        tiles[i] = t
    end
    center:SetScript("OnSizeChanged", function(self, wdt)
        local tw = (wdt - 16 - 18) / 4
        for _, t in ipairs(tiles) do t:SetWidth(tw) end
    end)
end

---------------------------------------------------------------------------
-- Right: market depth + price alerts
---------------------------------------------------------------------------
local depth, alerts
local DEPTH_ROWS = 9

local function refreshDepth()
    local id = selected
    local cur = id and ns.Data.current[id]
    for _, r in ipairs(depth.rows) do r:Hide() end
    depth.count:SetText(cur and (cur.qty .. " listed") or "")
    if not id then depth.note:SetText("") return end
    if not cur then
        depth.note:SetText("Do a full scan this session to see the listings.")
        return
    end
    -- group by price
    local levels, byPrice = {}, {}
    for _, a in ipairs(cur.auctions) do
        local p = math.floor(a[1] + 0.5)
        local lv = byPrice[p]
        if not lv then lv = { price = p, qty = 0 }; byPrice[p] = lv; levels[#levels + 1] = lv end
        lv.qty = lv.qty + a[2]
    end
    table.sort(levels, function(a, b) return a.price < b.price end)
    local maxQty, total = 0, 0
    for i = 1, math.min(DEPTH_ROWS, #levels) do maxQty = math.max(maxQty, levels[i].qty) end
    for i = 1, math.min(DEPTH_ROWS, #levels) do
        local lv, r = levels[i], depth.rows[i]
        total = total + lv.qty
        r.price:SetText(ns.Money(lv.price, true))
        r.qty:SetText(lv.qty)
        r.total:SetText(total)
        r.bar:SetWidth(math.max(1, (r:GetWidth() - 4) * lv.qty / maxQty))
        if i == 1 then r.bar:SetColorTexture(0.75, 0.25, 0.2, 0.55) else r.bar:SetColorTexture(0.55, 0.35, 0.18, 0.35) end
        r:Show()
    end
    -- a "wall": one price level holding far more than its neighbours, close to the lowest price
    local wall
    local avg = 0
    for i = 1, math.min(DEPTH_ROWS, #levels) do avg = avg + levels[i].qty end
    avg = avg / math.max(1, math.min(DEPTH_ROWS, #levels))
    for i = 2, math.min(DEPTH_ROWS, #levels) do
        if levels[i].qty >= avg * 3 and levels[i].qty >= 20 then wall = levels[i] break end
    end
    if wall then
        depth.note:SetText(string.format("Wall at %s: %d listed. Prices above it are hard to reach.", ns.Money(wall.price, true), wall.qty))
    else
        depth.note:SetText("No big wall right now.")
    end
end

local function refreshAlerts()
    local id = selected
    local a = id and ns.Alerts.Get(id)
    local w = id and AHelperDB.watch[id]
    alerts.below:SetText(a and a.below and ns.MoneyPlain(a.below) or "")
    alerts.above:SetText(a and a.above and ns.MoneyPlain(a.above) or "")
    alerts.snipe:SetText(w and w.maxPrice and ns.MoneyPlain(w.maxPrice) or "")
    if not id then
        alerts.status:SetText("")
    elseif a then
        alerts.status:SetText("Alert active.")
    else
        alerts.status:SetText("No alert set for this item.")
    end
    for _, e in ipairs({ alerts.below, alerts.above, alerts.snipe }) do e:SetEnabled(id ~= nil) end
end

function CV.RefreshRight()
    refreshDepth()
    refreshAlerts()
end

local function buildRight(parent)
    right = CreateFrame("Frame", nil, parent)
    right:SetPoint("TOPRIGHT", -6, -6)
    right:SetPoint("BOTTOMRIGHT", -6, 6)
    right:SetWidth(210)

    depth = UI().Panel(right)
    depth:SetPoint("TOPLEFT")
    depth:SetPoint("TOPRIGHT")
    depth:SetHeight(270)
    local t = fs(depth, "GameFontNormal", "LEFT")
    t:SetPoint("TOPLEFT", 10, -10)
    t:SetText("Market Depth")
    depth.count = fs(depth, "GameFontDisableSmall", "RIGHT")
    depth.count:SetPoint("TOPRIGHT", -10, -12)
    local cols = { { "Price", "LEFT", 10 }, { "Qty", "RIGHT", -60 }, { "Total", "RIGHT", -10 } }
    for _, c in ipairs(cols) do
        local h = fs(depth, "GameFontDisableSmall", c[2])
        if c[2] == "LEFT" then h:SetPoint("TOPLEFT", c[3], -32) else h:SetPoint("TOPRIGHT", c[3], -32) end
        h:SetText(c[1])
    end
    depth.rows = {}
    for i = 1, DEPTH_ROWS do
        local r = CreateFrame("Frame", nil, depth)
        r:SetHeight(20)
        r:SetPoint("TOPLEFT", 4, -46 - (i - 1) * 21)
        r:SetPoint("RIGHT", depth, "RIGHT", -4, 0)
        r.bar = r:CreateTexture(nil, "BACKGROUND")
        r.bar:SetPoint("TOPLEFT")
        r.bar:SetPoint("BOTTOMLEFT")
        r.price = fs(r, "GameFontHighlightSmall", "LEFT")
        r.price:SetPoint("LEFT", 6, 0)
        r.qty = fs(r, "GameFontHighlightSmall", "RIGHT")
        r.qty:SetPoint("RIGHT", -56, 0)
        r.total = fs(r, "GameFontHighlightSmall", "RIGHT")
        r.total:SetPoint("RIGHT", -6, 0)
        depth.rows[i] = r
    end
    depth.note = fs(right, "GameFontHighlightSmall", "LEFT")
    depth.note:SetPoint("TOPLEFT", depth, "BOTTOMLEFT", 6, -10)
    depth.note:SetPoint("RIGHT", right, "RIGHT", -6, 0)
    depth.note:SetWordWrap(true)

    alerts = UI().Panel(right)
    alerts:SetPoint("BOTTOMLEFT")
    alerts:SetPoint("BOTTOMRIGHT")
    alerts:SetHeight(176)
    local at = fs(alerts, "GameFontNormal", "LEFT")
    at:SetPoint("TOPLEFT", 10, -10)
    at:SetText("Price Alerts")
    local function field(label, y, onSave)
        local l = fs(alerts, "GameFontHighlightSmall", "LEFT")
        l:SetPoint("TOPLEFT", 10, y)
        l:SetText(label)
        local e = CreateFrame("EditBox", nil, alerts, "InputBoxTemplate")
        e:SetSize(80, 20)
        e:SetPoint("TOPRIGHT", -10, y + 4)
        e:SetAutoFocus(false)
        local function save(self)
            if selected then onSave(ns.ParseMoney(self:GetText())) end
            self:ClearFocus()
            refreshAlerts()
        end
        e:SetScript("OnEnterPressed", save)
        e:SetScript("OnEscapePressed", function(self) self:ClearFocus() refreshAlerts() end)
        return e
    end
    alerts.below = field("Notify below", -36, function(v)
        local a = ns.Alerts.Get(selected) or {}
        ns.Alerts.Set(selected, v, a.above)
    end)
    alerts.above = field("Notify above", -62, function(v)
        local a = ns.Alerts.Get(selected) or {}
        ns.Alerts.Set(selected, a.below, v)
    end)
    alerts.snipe = field("Buy popup below", -88, function(v)
        AHelperDB.watch[selected] = AHelperDB.watch[selected] or {}
        AHelperDB.watch[selected].maxPrice = v
        renderWatch()
    end)
    alerts.status = fs(alerts, "GameFontDisableSmall", "LEFT")
    alerts.status:SetPoint("TOPLEFT", 10, -114)
    local note = fs(alerts, "GameFontDisableSmall", "LEFT")
    note:SetPoint("TOPLEFT", 10, -132)
    note:SetPoint("RIGHT", -10, 0)
    note:SetWordWrap(true)
    note:SetText("Checked on every full scan against the lowest price. Prices like 3g50s. Enter saves, clear the box to remove.")
end

---------------------------------------------------------------------------
-- Public
---------------------------------------------------------------------------
function CV.Build(parent)
    root = CreateFrame("Frame", nil, parent)
    root:SetAllPoints()
    buildWatchCol(root)
    buildRight(root)
    buildCenter(root)
    root:Hide()
end

function CV.SetShown(on) if root then root:SetShown(on) end end

function CV.Select(id)
    selected = id
end

function CV.Refresh()
    if not root or not root:IsShown() then return end
    if not selected then selected = watchedSorted()[1] end
    renderWatch()
    refreshCenter()
    CV.RefreshRight()
end
