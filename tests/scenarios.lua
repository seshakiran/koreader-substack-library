local Main = require("main")
local native = require("substack_native")
local Client = require("substack_client")
local Utils = require("substack_utils")
-- A separate statistics instance per book shares the global preference.
local globalStats = { is_enabled = true }
local statsPrototype = { settings = globalStats }
function statsPrototype:onReaderReady()
    if self.settings.is_enabled then
        self:initData()
    end
end
function statsPrototype:initData()
    self.tracking = true
end

local function open(path, noStatistics)
    local ui = {
        menu = { registerToMainMenu = function() end },
        document = path and { file = path },
        showFileManager = function(_, file)
            oldfile = file
        end,
        setLastDirForFileBrowser = function(_, p)
            lastdir = p
        end,
    }
    local plugin = Main:new({ ui = ui })
    if path then
        if not noStatistics then
            ui.statistics = setmetatable({ document = ui.document }, { __index = statsPrototype })
        end
        plugin:onDocSettingsLoad({}, ui.document)
        -- Statistics may receive ReaderReady before or after Substack.
        if ui.statistics then
            ui.statistics:onReaderReady()
        end
        plugin:onReaderReady()
    end
    return plugin
end
local function write(path, bytes)
    local f = assert(io.open(path, "wb"))
    assert(f:write(bytes or ""))
    f:close()
end
local function option(plugin, feed, name)
    assert(shown == feed and feed.owner == plugin)
    feed:paintTo(bb, 0, 0)
    local offset = math.floor(27 * S)
    feed:onFeedTap(nil, { pos = { x = W - offset, y = offset } })
    assert(shown ~= feed and shown.title == "Substack", "Options must open above the feed")
    for _, row in ipairs(shown.buttons) do
        if row[1].text:sub(1, #name) == name then
            row[1].callback()
            return
        end
    end
    error("Missing option " .. name)
end
local function confirm()
    local dialog = shown
    require("ui/uimanager"):close(dialog)
    dialog.ok_callback()
end
local function close(path)
    local reader = open(path)
    reader:onCloseDocument()
    reader:onCloseWidget()
    return reader
end
online = true
local fresh = open()
local menus = {}
fresh:addToMainMenu(menus)
assert(menus.substack.sorting_hint == "tools")
menus.substack.callback()
assert(fresh.feed and fresh.feed.status == "No session")
option(fresh, fresh.feed, "Close")
assert(shown == fresh.feed)
option(fresh, fresh.feed, "Post limit")
assert(shown.keyboard_open and shown.input == "20", "Post limit must open above the feed")
shown.buttons[1][1].callback()
assert(shown == fresh.feed)
print("PASS  Menu tap, close, reopen, post limit dialog and cancel")
fresh.feed:paintTo(bb, 0, 0)
-- Tap the welcome screen call to action without ever supplying a session.
local sampleButton = fresh.feed.hits[#fresh.feed.hits]
fresh.feed:onFeedTap(nil, { pos = { x = sampleButton.x + 10, y = sampleButton.y + 10 } })
assert(opened and attributes(opened) and #fresh.db:list() == 0 and calls == 0)
local sampleReader = open(opened)
assert(not sampleReader.ui.statistics.tracking)
sampleReader.ui.statistics:initData() -- rebuilding the DB must not start tracking
assert(not sampleReader.ui.statistics.tracking)
assert(open(opened, true).ui.statistics == nil)
assert(open(root .. "/post-123.epub").ui.statistics.tracking)
assert(open(root .. "/substack_native/personal.epub").ui.statistics.tracking)
close(opened)
assert(shown == nil, "No hidden dialog should appear when leaving the feed")
assert(attributes(opened))
print("PASS  First run, menu and offline sample without an account")

local client = Client:new("demo")
assert(not Client:new("bad\nheader").sid and not Client:new("key=x; other=y").sid)
assert(Client:new("substack.sid=demo==").sid == "demo==")
assert(not Client:new():request("/reader/posts"))
assert(not client:fetch("http://substack.com/api/v1/posts", true))
assert(not client:fetch("https://substack.com.example.org/api/v1/posts", true))
assert(not client:fetch("https://pictures.example.org/file", false))
names = { "example.org" }
assert(not client:request("/reader/posts") and calls == 0)
names = nil
respond = function(url, cookie)
    if url:find("/reader/") then
        assert(cookie == "substack.sid=demo")
    else
        assert(not cookie)
    end
    return 302, "", "https://other.example.org/redirect"
end
assert(not client:request("/reader/posts") and calls == 1)
assert(not client:fetch("https://substack.com/api/v1/image", false) and calls == 2)
respond = function(url, cookie)
    assert(not cookie)
    if url:find("next") then
        return 200, png
    end
    return 302, "", "/next"
end
assert(client:fetch("https://images.substackcdn.com/pic", false) == png)
respond = function()
    return 200, string.rep("x", 2097153)
end
assert(not client:fetch("https://images.substackcdn.com/large", false))
assert(require("ssl.https").TIMEOUT == 60)
print("PASS  Missing session, certificate hostname, destinations, redirects and size limits")

local publication = { id = 1, name = "Field notes", subdomain = "fieldnotes" }
local post =
    { id = 123, title = "A walk & a book", publication_id = 1, slug = "walking", post_date = "2026-08-27" }
post.body_html = "This should never reach the list cache"
local posts = { post }
for i = 1, 24 do
    posts[i + 1] = { post = { id = i, title = "Letter " .. i, publication_id = 1, post_date = "2026-07-01" } }
end
respond = function(url, cookie)
    if url:find("images.substackcdn.com", 1, true) then
        assert(not cookie)
        return 200, png
    end
    assert(cookie == "substack.sid=demo")
    if url:find("/subscriptions") then
        return 200, encode_json({ publications = { publication, publication } })
    end
    if url:find("inboxType=saved") then
        return 200, encode_json({ posts = { post } })
    end
    if url:find("/posts?limit", 1, true) then
        return 200, encode_json({ posts = posts, publications = { publication } })
    end
    return 200,
        encode_json({
            post = {
                title = "A walk & a book",
                body_html = [[
        <h2>Notes &amp; maps</h2><p>The <b>first</b> pages<span> & more</p>
        <img src="https://images.substackcdn.com/pic" />
        <script>forbidden</script><a href="javascript:forbidden()">plain text</a>]],
            },
        })
end
write(root .. "/substack_cookie.txt", "demo\n")
write(root .. "/substack_settings.json", '{"cookie":"obsolete"}')
local f = open()
f:onSubstackOpen()
local feed = f.feed
assert(not Utils.readJSON(root .. "/substack_settings.json").cookie)
assert(feed and #feed.rows == 20 and feed.mode == "inbox" and feed.rows[1].publication == "Field notes")
feed:paintTo(bb, 0, 0)
assert(feed.pages >= 2)
assert(not Utils.readJSON(f.cache.inbox).posts[1].body_html)
local success = respond
respond = function()
    return 401, ""
end
f:loadFeed(feed, "inbox", nil, true)
assert(#feed.rows == 20 and #Utils.readJSON(f.cache.inbox).posts == 25)
respond = success
assert(shown.timeout)
require("ui/uimanager"):close(shown)
feed:paintTo(bb, 0, 0)
print("PASS  Feed data minimization and fallback on expired session")
feed:onFeedSwipe(nil, { direction = "west" })
assert(feed.page == 2)
feed:onFeedSwipe(nil, { direction = "east" })
feed:onFeedTap(nil, { pos = { x = 450, y = 201 } })
assert(feed.mode == "saved" and #feed.rows == 1)
feed:onFeedTap(nil, { pos = { x = 760, y = 201 } })
assert(feed.mode == "following" and #feed.rows == 1 and feed.rows[1].pub)
feed:paintTo(bb, 0, 0)
feed:onFeedTap(nil, { pos = { x = 1130, y = 400 } })
assert(feed.rows[1].fav)
feed:onFeedTap(nil, { pos = { x = 200, y = 400 } })
assert(feed.pub.name == "Field notes")
feed:onFeedBack()
assert(not feed.pub and feed.mode == "following")
for _, dims in ipairs({
    { 1236, 1648, 2.75 },
    { 1648, 1236, 2.75 },
    { 1236, 1648, 3.3 },
    { 600, 800, 1.4 },
    {
        1236,
        1648,
        2.1,
    },
}) do
    W, H, S = unpack(dims)
    feed:onSetDimensions({ w = W, h = H })
    option(f, feed, "Close")
    assert(shown == feed)
    f:loadFeed(feed, "inbox")
    for page = 1, 10 do
        feed:paintTo(bb, 0, 0)
        feed:turn(1)
    end
    f:loadFeed(feed, "saved")
    feed:paintTo(bb, 0, 0)
end
print("PASS  Inbox, Saved, Following, stars, publication pages, paging, taps and rotation")
feed:onFeedTap(nil, { pos = { x = 100, y = 350 } })
local dir = root .. "/substack_native/"
assert(opened == dir .. "post-123.epub" and attributes(opened) and not f.feed)
assert(#f.db:list() == 1 and f.db:getImagesForPost("123")[1].data == png)
removed = nil
local reader = open(opened)
assert(not reader.ui.statistics.tracking and globalStats.is_enabled)
reader:onPreserveCurrentSession()
reader:onCloseDocument()
reader:onCloseWidget()
assert(attributes(opened) and not removed)
reader = close(opened)
assert(not reader.ui.statistics.tracking)
assert(not removed and attributes(opened))
reader.ui:showFileManager(opened)
assert(lastdir == "/books" and oldfile == nil)
local other = root .. "/post-123.epub"
write(other)
close(other)
assert(attributes(other))
write(opened)
write(opened .. ".part")
mkdir(dir .. "post-123.sdr")
write(dir .. "personal.epub")
native.sweep(opened)
assert(attributes(opened))
native.sweep(nil)
assert(attributes(opened) and not attributes(opened .. ".part"))
assert(attributes(dir .. "post-123.sdr") and attributes(dir .. "personal.epub"))
print("PASS  Reload, persistent EPUBs, last directory, sidecars and unrelated books")

local before = calls
online = false
f:onSubstackOpen()
feed = f.feed
option(f, feed, "Local library")
assert(#feed.rows == 1 and feed.rows[1].cached)
feed:paintTo(bb, 0, 0)
local path = assert(f:prepare(feed.rows[1]))
assert(path == opened and calls == before)
local excluded = open(path)
assert(not excluded.ui.statistics.tracking)
option(f, feed, "Exclude from statistics")
assert(Utils.readJSON(f.settings_file).exclude_from_statistics == false)
assert(not excluded.ui.statistics.tracking) -- changes apply on next open
local included = open(path)
assert(included.ui.statistics.tracking)
globalStats.is_enabled = false
assert(not open(path).ui.statistics.tracking and not globalStats.is_enabled)
option(f, feed, "Exclude from statistics")
assert(Utils.readJSON(f.settings_file).exclude_from_statistics == true)
assert(not open(path).ui.statistics.tracking and not globalStats.is_enabled)
globalStats.is_enabled = true
assert(not open(path).ui.statistics.tracking)
assert(open(other).ui.statistics.tracking and included.ui.statistics.tracking)
assert(globalStats.is_enabled and calls == before)
print("PASS  Statistics default, opt-in, reload, downloads, no statistics plugin and regular books")
close(path)
f:forget(feed, feed.rows[1])
confirm()
assert(#feed.rows == 0 and #f.db:list() == 0 and #f.db:getImagesForPost("123") == 0)
if shown~=feed then require("ui/uimanager"):close(shown) end
option(f, feed, "Download images")
assert(not f.settings.show_images)
-- Every opened article is retained, even if an earlier version disabled it.
f.settings.keep_downloads = false
online = true
local row = { post = post, publication = "Field notes", subdomain = "fieldnotes" }
path = assert(f:prepare(row))
assert(calls == before + 1 and #f.db:list() == 1 and row.cached)
close(path)
assert(attributes(path))
option(f, feed, "Offline mode")
before = calls
f:loadFeed(feed, "inbox", nil, true)
assert(calls == before and #feed.rows == 20)
if shown.timeout then
    require("ui/uimanager"):close(shown)
end
option(f, feed, "Clear offline cache")
confirm()
assert(#f.db:list() == 0 and not attributes(f.cache.inbox))
assert(attributes(dir .. "post-123.sdr") and attributes(root .. "/substack_cookie.txt"))
local legacy = native.create({ id = 999 }, {
    title = "Older post",
    html_content = "<body><div class='header-title'>forbidden</div><hr/><p>Old article</p></body>",
}, {})
close(legacy)
print("PASS  Offline reading, selective removal, retention settings, full cache clear and v1.0.3 HTML")
