-- Geometry and input checks for the compact controls. The default fixture
-- models widget sizes; the optional device snapshot runs the real BoardUI
-- stack/fit code as a second compatibility check below.
local Home = require("substack_bookorbit_home")
local Tabs = require("substack_bookorbit_tabs")
local saved_modules = {}
local function substitute(name, value)
    if not saved_modules[name] then saved_modules[name] = { package.loaded[name] } end
    package.loaded[name] = value
end
local dp = 1
local function px(n) return math.ceil(n * dp - 1e-7) end
local Node = {}
Node.__index = Node
function Node:getSize() return { w = self.w, h = self.h } end
local function node(w, h, fields)
    local n = fields or {}; n.w, n.h = w, h; return setmetatable(n, Node)
end
local function text(str, opts)
    local natural = math.ceil(#str * opts.s * dp * 0.58)
    return node(opts.w or natural, math.ceil(opts.s * dp * 1.362), { text = str })
end
local function stack(vertical, opts, children)
    local fixed, count, max_cross = 0, 0, 0
    local present = {}
    for _, child in ipairs(children) do
        if child then
            present[#present + 1] = child
            if child.flex then count = count + 1 else
                fixed = fixed + (vertical and child.h or child.w)
                max_cross = math.max(max_cross, vertical and child.w or child.h)
            end
        end
    end
    local gap = opts.gap or 0
    fixed = fixed + math.max(0, #present - 1) * gap
    local length = (vertical and opts.h or opts.w) or fixed
    local cross = (vertical and opts.w or opts.h) or max_cross
    assert(length + 1 >= fixed, "Controls overflow their row/column")
    assert(cross + 1 >= max_cross, "Controls overflow their cross-axis")
    local position = 0
    for index, child in ipairs(present) do
        if index > 1 then position = position + gap end
        local size = child.flex and math.max(0, (length - fixed) / count) or (vertical and child.h or child.w)
        child.x, child.y = vertical and 0 or position, vertical and position or 0
        if not child.flex then
            if vertical and opts.align == "center" then child.x = (cross - child.w) / 2 end
            if not vertical then child.y = (cross - child.h) / 2 end
        end
        position = position + size
    end
    return node(vertical and cross or length, vertical and length or cross, { children = present })
end
local B = {
    text = text,
    rect = function(w,h) return node(w,h) end,
    box = function(o,child) return node(o.w,o.h,{children={child}}) end,
    flex = function() return node(0, 0, { flex = true }) end,
    hstack = function(opts, children) return stack(false, opts, children) end,
    vstack = function(opts, children) return stack(true, opts, children) end,
    icon = function(name, size) return node(size, size, { icon = name }) end,
    circle = function(size, opts, child) return node(size, size, { children = { child } }) end,
    dot = function(size) return node(size, size) end,
    space = function(w, h) return node(w or 0, h or 0) end,
    hit = function(child, action) return node(child.w, child.h, { children = { child }, action = action }) end,
    overlay = function(w, h, layers)
        local children = {}
        for _, layer in ipairs(layers) do
            layer.widget.x, layer.widget.y = layer.x or 0, layer.y or 0
            assert(layer.widget.x >= 0 and layer.widget.y >= 0)
            assert(layer.widget.x + layer.widget.w <= w and layer.widget.y + layer.widget.h <= h)
            children[#children + 1] = layer.widget
        end
        return node(w, h, { children = children })
    end,
}
local M = { px = px, lh1 = function(s) return math.ceil(s * dp * 1.362) end, INK = { black=0, white=255, g4=64, g8 = 128, gb = 180 } }
substitute("bookorbit_board_ui", B)
substitute("bookorbit_board_metrics", M)
substitute("bookorbit_board_store", { PAGE_COUNT = 4 })
local catalog = { _board_geometry = { cols = 2 }, boardPageNames = function() return { "Home", "Insights", "Library", "Decor" } end }
local checked = 0
for _, scale in ipairs({ 0.78, 1, 1.05, 1.2, 1.8, 2.75, 3.3 }) do
    dp = scale
    for _, width_dp in ipairs({ 268, 320, 418, 560, 900 }) do
        local width = px(width_dp)
        for page = 1, 4 do
            local footer = Home.footer(catalog, width, page)
            local left, center, right = unpack(footer.children)
            assert(left.w + center.w + right.w == width)
            assert(left.x + left.w <= center.x and center.x + center.w <= right.x)
            assert(left.action.kind == (page == 1 and "noop" or "page"))
            assert(right.action.kind == (page == 4 and "noop" or "page"))
            if page > 1 then assert(left.action.delta == -1) end
            if page < 4 then assert(right.action.delta == 1) end
            assert(footer.h == px(40))
            checked = checked + 1
        end
        for _, section in ipairs({ "also", "discover" }) do
            for _, selected in ipairs({ "books", "substack" }) do
                Tabs.sectionHeader(width-px(24),section,selected)
                local kit = {region=function(widget) return widget end,viewToggle=function() return node(2*px(32)+2*math.max(1,px(1.25)),px(32)) end}
                Tabs.listControls(width,selected,"list",false,kit)
                Tabs.listControls(width,selected,nil,true,kit)
            end
        end
        local header = Home.header(catalog, function(_, _, w) return node(w + px(10), px(64)) end,
            {}, width, "normal", "Home")
        assert(header.w == width + px(10) and header.h == px(64))
        assert(header.children[2].action.kind == "substack_saved")
        for _, height_dp in ipairs({ 84, 150, 178, 250 }) do
            local height = px(height_dp)
            local original = node(width, height, { original = true })
            local hero = Home.hero(function() return original end, {}, width, height)
            assert(hero.children[1] == original and hero.w == width and hero.h == height)
            local link = hero.children[2]
            local pad = px(height >= px(170) and 16 or 12)
            assert(link.action.kind == "substack_saved" and link.y >= height - pad)
            assert(link.y + link.h <= height - px(2))
        end
    end
end
print("PASS  " .. checked .. " footer layouts: Home/dots stay separate from arrows; compact shortcuts keep original dimensions")

local paints, events = 0, 0
local dashboard = true
local originalPaint = function() paints = paints + 1 end
local originalEvent = function() events = events + 1; return true end
local menu = { dashboardMode = function() return dashboard end,
    page_info = { paintTo = originalPaint, propagateEvent = originalEvent },
    return_button = { paintTo = originalPaint, propagateEvent = originalEvent } }
Home.hideInheritedFooter(menu)
local wrapper = menu.page_info.paintTo
Home.hideInheritedFooter(menu)
assert(menu.page_info.paintTo == wrapper)
menu.page_info:paintTo(); menu.return_button:paintTo()
assert(not menu.page_info:propagateEvent({}) and paints == 0 and events == 0)
dashboard = false
local list, detail = true, false
menu.listMode, menu.detailMode = function() return list end, function() return detail end
menu.page_info:paintTo(); menu.return_button:paintTo()
assert(not menu.page_info:propagateEvent({}) and paints == 0 and events == 0)
list, detail = false, true
menu.page_info:paintTo(); menu.return_button:paintTo()
assert(not menu.page_info:propagateEvent({}) and paints == 0 and events == 0)
detail = false
menu.page_info:paintTo(); menu.return_button:paintTo()
assert(menu.page_info:propagateEvent({}) and paints == 2 and events == 1)
print("PASS  Inherited KOReader footer cannot paint or capture taps over Home, lists and detail; ordinary Menu views delegate normally")

-- The actual installed stack builders audit padding, clipping and font boxes.
if bookorbit_reference then
    local Widget = {}
    function Widget:extend(proto) return setmetatable(proto or {}, { __index = self }) end
    function Widget:new(opts) return self:extend(opts or {}) end
    function Widget:getSize()
        if self.dimen then return self.dimen end
        if self.kind == "hs" then return { w = self.width or 0, h = 0 } end
        if self.kind == "vs" then return { w = 0, h = self.width or 0 } end
        local w, h = 0, 0
        for _, child in ipairs(self) do
            local s = child:getSize()
            if self.kind == "hg" then w, h = w + s.w, math.max(h, s.h)
            elseif self.kind == "vg" then w, h = math.max(w, s.w), h + s.h
            else w, h = math.max(w, s.w), math.max(h, s.h) end
        end
        local extra = 2 * ((self.padding or 0) + (self.margin or 0) + (self.bordersize or 0))
        return { w = w + extra, h = h + extra }
    end
    function Widget:free() end
    local names = {
        ["ui/widget/widget"] = "base", ["ui/widget/container/widgetcontainer"] = "base",
        ["ui/widget/container/centercontainer"] = "base", ["ui/widget/container/leftcontainer"] = "base",
        ["ui/widget/container/rightcontainer"] = "base", ["ui/widget/container/framecontainer"] = "base",
        ["ui/widget/overlapgroup"] = "base", ["ui/widget/horizontalgroup"] = "hg",
        ["ui/widget/verticalgroup"] = "vg", ["ui/widget/horizontalspan"] = "hs", ["ui/widget/verticalspan"] = "vs",
    }
    for name, kind in pairs(names) do substitute(name, Widget:extend({ kind = kind })) end
    local Text = Widget:extend({})
    function Text:getSize()
        local width = math.ceil(#(self.text or "") * self.face.size * 0.58)
        return { w = self.max_width and math.min(self.max_width, width) or width, h = math.ceil(self.face.size * 1.362) }
    end
    function Text:isTruncated() return self.max_width and #(self.text or "") * self.face.size * 0.58 > self.max_width end
    substitute("ui/widget/textwidget", Text)
    substitute("ui/widget/textboxwidget", Text)
    substitute("ui/font", { getFace = function(_, _, size) return { size = size * dp } end })
    substitute("ui/bidi", { auto = function(value) return value end })
    substitute("ui/renderimage", {})
    substitute("bookorbit_board_icons", { widget = function(_, size) return Widget:new({ dimen = { w = size, h = size } }) end })
    local RealMetrics = dofile(bookorbit_reference .. "/bookorbit_board_metrics.lua")
    substitute("bookorbit_board_metrics", RealMetrics)
    local RealUI = dofile(bookorbit_reference .. "/bookorbit_board_ui.lua")
    substitute("bookorbit_board_ui", RealUI)
    for _, scale in ipairs({ 0.78, 1.05, 1.2, 2.75, 3.3 }) do
        dp = scale
        RealMetrics._setForTest({ dp = dp, adj = 1, scale = 1,
            w = require("device").screen:getWidth(), h = require("device").screen:getHeight() })
        for _, width_dp in ipairs({ 268, 418, 560, 900 }) do
            local width = RealMetrics.px(width_dp)
            for page = 1, 4 do
                local kit = {region=function(widget) return widget end,viewToggle=function() return RealUI.space(2*px(32)+2*math.max(1,px(1.25)),px(32)) end}
                for _, selected in ipairs({"books","substack"}) do
                    for _, offline in ipairs({false,true}) do
                        local ok_fit,_,k,d = RealUI.fits(function() return Tabs.listControls(width,selected,not offline and "list" or nil,offline,kit) end)
                        assert(ok_fit,tostring(k).." "..tostring(d))
                    end
                    local ok_fit = RealUI.fits(function() return Tabs.sectionHeader(width-px(24),"also",selected) end)
                    assert(ok_fit)
                end
                local fit, _, kind, detail = RealUI.fits(function() return Home.footer(catalog, width, page) end)
                assert(fit, tostring(kind) .. ": " .. tostring(detail))
            end
            local fit, _, kind, detail = RealUI.fits(function()
                return Home.header(catalog, function(_, _, w) return RealUI.rect(w + RealMetrics.px(10), RealMetrics.px(64), 0) end,
                    {}, width, "normal", "Home")
            end)
            assert(fit, tostring(kind) .. ": " .. tostring(detail))
            for _, height_dp in ipairs({ 84, 178, 250 }) do
                fit, _, kind, detail = RealUI.fits(function()
                    return Home.hero(function(_, w, h) return RealUI.rect(w, h, 0) end, {}, width, RealMetrics.px(height_dp))
                end)
                assert(fit, tostring(kind) .. ": " .. tostring(detail))
            end
        end
    end
    require("device").screen.getDPI = function() return 300 end
    local Covers = require("substack_bookorbit_covers")
    for _, scale in ipairs({0.78,1,2.75,3.3}) do
        dp=scale
        RealMetrics._setForTest({dp=dp,adj=1,scale=1,w=1404,h=1872})
        for _, dims in ipairs({{18,28},{28,44},{44,66},{90,135},{180,270}}) do
            local fit,coverNode,kind,detail = RealUI.fits(function()
                return Covers.draw({title="A readable book cover with a long title"},RealMetrics.px(dims[1]),RealMetrics.px(dims[2]))
            end)
            assert(fit,tostring(coverNode).." "..tostring(kind).." "..tostring(detail))
        end
    end
    print("PASS  Adaptive title-cover fallback fits row thumbnails and large widget covers across densities")
    print("PASS  Real installed BookOrbit BoardUI fit audits: compact header, hero link and footer across densities and widths")
end
for name, previous in pairs(saved_modules) do package.loaded[name] = previous[1] end
