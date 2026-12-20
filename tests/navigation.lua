-- Exercise the complete FM -> reader -> FM lifecycle with deferred callbacks.
-- A reader instance may never reopen a modal feed after that reader is closed.
local UI = require("ui/uimanager")
while shown do UI:close(shown) end
local Main = require("main")
local Native = require("substack_native")
local Utils = require("substack_utils")
local DB = require("substack_db")
local FMUtil = require("apps/filemanager/filemanagerutil")
local function write(path, bytes)
    local f = assert(io.open(path, "wb")); assert(f:write(bytes)); f:close()
end
local function read(path)
    local f = assert(io.open(path, "rb")); local bytes = f:read("*a"); f:close(); return bytes
end
local queue = {}
local immediate = UI.nextTick
UI.nextTick = function(_, fn) queue[#queue + 1] = fn end
local function tick()
    local count = 0
    while #queue > 0 do
        count = count + 1
        assert(count < 30, "Navigation scheduled itself in a loop")
        table.remove(queue, 1)()
    end
end
local database = DB:new(root .. "/substack_cache.sqlite3")
local posts = {}
for i = 1, 20 do
    posts[i] = { id = 1000 + i, title = "Offline letter " .. i, post_date = "2026-12-19" }
    database:savePost({ id = tostring(posts[i].id), title = posts[i].title,
        publication = "Test publication", subdomain = "example", metadata = {},
        html_content = "<p>Locally saved letter " .. i .. ". Highlight these words.</p>" }, {})
end
Utils.saveJSON(root .. "/substack_settings.json", { post_limit = 20 })
Utils.saveJSON(root .. "/substack_inbox_cache.json", { posts = posts })
online = false
local requests_before, closed, flushes, broadcasts = calls, 0, 0, 0
local fm, reader, newFM, newReader
newFM = function()
    local ui = { menu = { registerToMainMenu = function() end } }
    fm = Main:new({ ui = ui })
    active_plugin = fm
    return fm
end
newReader = function(path)
    local ui = { document = { file = path }, back = { onBack = function() return "ordinary-back" end },
        menu = { registerToMainMenu = function() end, onTapCloseMenu = function() end } }
    function ui:setLastDirForFileBrowser(dir) self.last_dir = dir end
    function ui:showFileManager(file)
        assert(self.closed, "Reader must flush annotations before showing FileManager")
        assert(file == nil, "Do not browse the article's settings directory")
        newFM()
    end
    function ui:onClose()
        assert(not self.closed, "Reader closed twice")
        -- Simulate KOReader's sidecar flush; production calls the real onClose.
        local metadata = path .. ".annotations-test"
        write(metadata, self.annotations or "highlight: locally saved words; note: keep this; position: 42")
        flushes, closed, self.closed = flushes + 1, closed + 1, true
        reader:onCloseDocument()
        reader:onCloseWidget()
    end
    reader = Main:new({ ui = ui })
    -- KOReader can build the main menu before the ReaderReady event.
    local items = {}; reader:addToMainMenu(items)
    if Native.owns(path) then
        assert(items.substack.text == "Back to Substack list" and items.substack_next)
    end
    reader:onReaderReady()
    active_plugin = reader
    return reader
end
local originalOpen = FMUtil.openFile
FMUtil.openFile = function(ui, path, _, flag)
    assert(flag and active_plugin.ui == ui, "Never use a stale FileManager/ReaderUI")
    if ui.document then ui:onClose() else active_plugin:onCloseWidget() end
    opened = path
    newReader(path)
end
local originalBroadcast = UI.broadcastEvent
UI.broadcastEvent = function(self, event)
    broadcasts = broadcasts + 1
    assert(not active_plugin.ui.document, "Reopen the list through the new FM plugin")
    return originalBroadcast(self, event)
end

newFM():onSubstackOpen()
assert(fm.feed and #fm.feed.rows == 20)
fm.feed:paintTo(bb, 0, 0)
fm.feed:turn(1)
local page, first = fm.feed.page, fm.feed.rows[1]
assert(page == 2)
fm:openPost(fm.feed, first)
assert(not reader, "Opening an article must be deferred")
tick()
local first_path = opened
assert(reader.article == first_path and not fm.feed)
reader.ui.back:onBack()
assert(not reader.ui.closed, "Back must defer teardown until event dispatch completes")
tick()
assert(fm.feed and fm.feed.mode == "inbox" and fm.feed.page == page)
assert(attributes(first_path) and flushes == 1 and broadcasts == 1)
local annotations = read(first_path .. ".annotations-test")
fm:openPost(fm.feed, fm.feed.rows[2]); tick()
local second_path = opened
assert(second_path ~= first_path)
-- Match KOReader's actual file-browser button: close, then showFileManager.
local old = reader
old.ui:onClose(); old.ui:showFileManager(second_path); tick()
assert(fm.feed and fm.feed.page == page and flushes == 2)
fm:openPost(fm.feed, fm.feed.rows[1]); tick()
assert(opened == first_path and read(first_path .. ".annotations-test") == annotations)
local bytes = read(first_path)
local items = {}; reader:addToMainMenu(items)
assert(not items.substack_previous.enabled_func() and items.substack_next.enabled_func())
items.substack_next.callback(); tick()
assert(opened == second_path and not fm.feed and flushes == 3)
items = {}; reader:addToMainMenu(items)
assert(items.substack_previous.enabled_func())
items.substack_previous.callback(); tick()
assert(opened == first_path and flushes == 4)
items = {}; reader:addToMainMenu(items)
items.substack.callback(); tick()
assert(fm.feed and fm.feed.page == page and flushes == 5)
assert(read(first_path) == bytes and read(first_path .. ".annotations-test") == annotations)
assert(calls == requests_before, "Saved articles must reopen with zero network requests")
print("PASS  Repeated article/list navigation, Android Back, file-browser button, previous/next and sidecar flush order")

-- Local library is directly accessible through its fourth tab.
local feed = fm.feed
feed:paintTo(bb, 0, 0)
feed:onFeedTap(nil, { pos = { x = math.floor(W * 0.85), y = math.floor(70 * S) } })
assert(feed.mode == "downloads" and #feed.rows == 20)
-- Hold opens actions above the modal feed, including explicit offline saving.
fm:articleActions(feed, feed.rows[1])
assert(shown.modal and shown.title == feed.rows[1].title)
shown.buttons[2][1].callback()
assert(shown.text == "Saved to Local library.")
UI:close(shown)
UI:close(feed)
newFM():onSubstackOpen()
assert(fm.feed.mode == "downloads", "Restore the last tab from disk in a fresh plugin instance")
assert(#fm.feed.rows == 20 and calls == requests_before)
UI:close(fm.feed)
print("PASS  Local library tab, save action above modal feed, offline reopen and persisted list state")

-- No reader class/global preference changes, and no return-to-list on exit/reload.
local ordinary = newReader(root .. "/personal.epub")
assert(ordinary.ui.back:onBack() == "ordinary-back" and not ordinary.article)
assert(not ordinary:adjacentRow(100))
local closed_before, broadcasts_before = closed, broadcasts
local article = newReader(first_path)
article:onPreserveCurrentSession()
article.ui:onClose(); tick()
assert(closed == closed_before + 1 and broadcasts == broadcasts_before)
assert(attributes(first_path) and read(first_path) == bytes)
print("PASS  Regular books unchanged; exit/reload retains EPUB and never resurrects the list")

UI.nextTick, UI.broadcastEvent = immediate, originalBroadcast
FMUtil.openFile, active_plugin = originalOpen, nil
database:clearCache()
