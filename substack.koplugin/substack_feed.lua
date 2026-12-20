-- Touch-friendly, full-screen feed built with standard KOReader widgets.
local InputContainer = require("ui/widget/container/inputcontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local UIManager = require("ui/uimanager")
local BookOrbitHome = require("substack_bookorbit_home")
local Screen = require("device").screen
local Font = require("ui/font")
local TextWidget = require("ui/widget/textwidget")
local TextBoxWidget = require("ui/widget/textboxwidget")
local IconWidget = require("ui/widget/iconwidget")
local BB = require("ffi/blitbuffer")
local Input = require("device/input")
local _ = require("gettext")
local Feed = InputContainer:extend({
    name = "substack_feed",
    covers_fullscreen = true,
    modal = true,
    stop_events_propagation = true,
})
local black, white, muted = BB.COLOR_BLACK, BB.COLOR_WHITE, BB.COLOR_DARK_GRAY
local tabs = { _("Inbox"), _("Saved"), _("Following"), _("Library") }
local modes = { "inbox", "saved", "following", "downloads" }
local function int(n)
    return math.floor(n + 0.5)
end
local function scale(n)
    return Screen:scaleBySize(n)
end
local function face(size)
    return Font:getFace("cfont", size)
end
function Feed:init()
    self.dimen = Geom:new({ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() })
    self.ges_events = {}
    for key, kind in pairs({ FeedTap = "tap", FeedHold = "hold", FeedSwipe = "swipe" }) do
        self.ges_events[key] = {
            GestureRange:new({
                ges = kind,
                range = function()
                    return self.dimen
                end,
            }),
        }
    end
    self.key_events = { FeedBack = { { Input.group.Back } } }
    self.rows, self.page, self.mode, self.hits = {}, 1, "inbox", {}
end
function Feed:refresh()
    if not self.closed then
        UIManager:setDirty(self, "ui", self.dimen)
    end
end
function Feed:onCloseWidget()
    self.owner:rememberFeed(self)
    self.closed = true
    if self.owner.feed == self then
        self.owner.feed = nil
        self.owner.api = nil
    end
    UIManager:setDirty(nil, "full")
end
function Feed:onFeedBack()
    if self.mode == "downloads" and self.saved_articles then
        UIManager:close(self)
        BookOrbitHome.showTopics()
    elseif self.mode == "downloads" then
        self.owner:loadFeed(self, "inbox")
    elseif self.pub then
        self.owner:loadFeed(self, "following", nil, false, self.followPage)
    else
        UIManager:close(self)
    end
    return true
end
function Feed:onSetDimensions(d)
    self.dimen.w, self.dimen.h = d.w, d.h
    self:refresh()
end
function Feed:turn(n)
    self.page = math.max(1, math.min(self.pages or 1, self.page + n))
    self:refresh()
    return true
end
function Feed:onFeedSwipe(_, g)
    if g.direction == "west" or g.direction == "north" then
        self:turn(1)
    elseif g.direction == "east" or g.direction == "south" then
        self:turn(-1)
    end
    return true
end
function Feed:touch(g, held)
    if self.closed or self.busy then
        return true
    end
    local x, y = g.pos.x - self.dimen.x, g.pos.y - self.dimen.y
    for _, r in ipairs(self.hits) do
        if x >= r.x and x < r.x + r.w and y >= r.y and y < r.y + r.h then
            if held then
                if r.hold then
                    r.hold()
                end
            else
                r.tap()
            end
            break
        end
    end
    return true
end
function Feed:onFeedTap(_, g)
    return self:touch(g, false)
end
function Feed:onFeedHold(_, g)
    return self:touch(g, true)
end
function Feed:paintTo(bb, ox, oy)
    self.dimen.x, self.dimen.y = ox, oy
    local W, H = self.dimen.w, self.dimen.h
    self.hits = {}
    local function hit(x, y, w, h, tap, hold)
        self.hits[#self.hits + 1] = { x = x, y = y, w = w, h = h, tap = tap, hold = hold }
    end
    local function rect(x, y, w, h, c)
        bb:paintRect(ox + x, oy + y, w, h, c)
    end
    local function label(str, x, y, w, h, size, bold, align, color)
        if w <= 0 then
            return
        end
        local t = TextWidget:new({
            text = tostring(str or ""),
            padding = 0,
            face = face(size),
            max_width = w,
            bold = bold or false,
            fgcolor = color or black,
        })
        local sz = t:getSize()
        if align == "center" then
            x = x + int((w - sz.w) / 2)
        elseif align == "right" then
            x = x + w - sz.w
        end
        t:paintTo(bb, ox + x, oy + y + int((h - sz.h) / 2))
        t:free()
    end
    local function icon(stock, x, y, w, h, size)
        local view = IconWidget:new({ width = size, height = size, alpha = true, icon = stock })
        view:paintTo(bb, ox + x + int((w - size) / 2), oy + y + int((h - size) / 2))
        view:free()
    end
    rect(0, 0, W, H, white)
    local pad, head, tabH, foot = scale(17), scale(54), scale(38), scale(48)
    local width = W - pad * 2
    icon((self.pub or self.mode == "downloads") and "chevron.left" or "close", 0, 0, head, head, scale(26))
    hit(0, 0, head, head, function()
        self:onFeedBack()
    end)
    label(
        self.mode == "downloads" and (self.saved_articles and (self.topic or _("Substack Saved Articles")) or _("Local library")) or self.pub and self.pub.name or "Substack",
        head,
        0,
        W - 3 * head,
        head,
        24,
        true
    )
    icon("cre.render.reload", W - 2 * head, 0, head, head, scale(24))
    hit(W - 2 * head, 0, head, head, function()
        self.owner:loadFeed(self, self.mode, self.pub, true)
    end)
    icon("appbar.menu", W - head, 0, head, head, scale(25))
    hit(W - head, 0, head, head, function()
        self.owner:options(self)
    end)
    local selected = self.mode == "inbox" and 1
        or self.mode == "saved" and 2
        or self.mode == "following" and 3
        or self.mode == "downloads" and 4
        or 0
    for i, tab in ipairs(tabs) do
        local x = pad + int(width * (i - 1) / #tabs)
        local w = pad + int(width * i / #tabs) - x
        if i == selected then
            rect(x, head, w, tabH, black)
        end
        bb:paintBorder(ox + x, oy + head, w, tabH, scale(1), black)
        label(tab, x, head, w, tabH, 16, false, "center", i == selected and white or black)
        local mode = modes[i]
        hit(x, head, w, tabH, function()
            self.owner:loadFeed(self, mode)
        end)
    end
    local top = head + tabH
    local strip = scale(35)
    local list = top + strip
    local available = H - list - foot
    local following = self.mode == "following" and not self.pub
    local count = math.max(1, math.floor(available / scale(following and 60 or 82)))
    self.pages = math.max(1, math.ceil(#self.rows / count))
    self.page = math.max(1, math.min(self.page, self.pages))
    local status = self.status or ""
    local ntext = following and _("Newsletters") or _("Posts")
    label(ntext .. "  ·  " .. #self.rows, pad, top, int(width * 0.42), strip, 14, true)
    label(status, pad + int(width * 0.42), top, int(width * 0.58), strip, 14, false, "right", muted)
    local fg = BB.COLOR_LIGHT_GRAY
    rect(pad, list, width, scale(1), black)
    if #self.rows == 0 then
        local mid = list + math.max(0, int((available - scale(self.offerSample and 120 or 62)) / 2))
        label(self.empty or _("No posts yet"), pad, mid, width, scale(32), 19, true, "center")
        label(
            self.hint or _("Tap refresh to check again."),
            pad,
            mid + scale(32),
            width,
            scale(30),
            15,
            false,
            "center",
            muted
        )
        if self.offerSample and available >= scale(120) then
            local w, h = math.min(width, scale(222)), scale(43)
            local x, y = int((W - w) / 2), mid + scale(73)
            rect(x, y, w, h, black)
            label(_("Open sample article"), x, y, w, h, 16, true, "center", white)
            hit(x, y, w, h, function()
                self.owner:openPost(self, { sample = true, cached = true })
            end)
        end
    end
    for slot = 1, count do
        local row = self.rows[(self.page - 1) * count + slot]
        if not row then
            break
        end
        local y = list + int((slot - 1) * available / count)
        local h = list + int(slot * available / count) - y
        if row.pub then
            local function fav()
                self.owner:toggleFavourite(row.pub, self)
            end
            local star = scale(48)
            label(row.title, pad, y, width - star, h, 19, true)
            icon(row.fav and "star.full" or "star.empty", W - pad - star, y, star, h, scale(24))
            hit(W - pad - star, y, star + pad, h, fav)
            hit(0, y, W - pad - star, h, function()
                self.followPage = self.page
                self.owner:loadFeed(self, "following", row.pub)
            end, fav)
        else
            local metaH = scale(27)
            local rhs = row.date
                .. (row.cached and (row.date ~= "" and "   ·   " or "") .. _("Offline") or "")
            local rhsW = rhs == "" and 0 or math.min(scale(146), int(width * 0.43))
            label(row.publication, pad, y + scale(3), width - rhsW, metaH, 14, true, "left", muted)
            if rhsW > 0 then
                label(rhs, W - pad - rhsW, y + scale(3), rhsW, metaH, 13, false, "right", muted)
            end
            local title = TextBoxWidget:new({
                face = face(19),
                bold = true,
                text = row.title,
                width = width,
                height = math.max(scale(22), h - metaH - scale(8)),
                height_adjust = true,
                height_overflow_show_ellipsis = true,
                line_height = 0.22,
                alignment = "left",
                auto_para_direction = true,
            })
            title:paintTo(bb, ox + pad, oy + y + metaH + scale(3))
            title:free()
            hit(0, y, W, h, function()
                self.owner:openPost(self, row)
            end, function()
                self.owner:articleActions(self, row)
            end)
        end
        rect(pad, y + h - scale(1), width, scale(1), fg)
    end
    local fy = H - foot
    if self.page > 1 then
        icon("chevron.left", 0, fy, head, foot, scale(27))
        hit(0, fy, int(W * 0.35), foot, function()
            self:turn(-1)
        end)
    end
    label(self.page .. "  /  " .. self.pages, 0, fy, W, foot, 16, false, "center")
    if self.page < self.pages then
        icon("chevron.right", W - head, fy, head, foot, scale(27))
        hit(int(W * 0.65), fy, int(W * 0.35), foot, function()
            self:turn(1)
        end)
    end
end
return Feed
