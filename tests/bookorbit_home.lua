local Home = require("substack_bookorbit_home")
local Bridge = require("substack_bookorbit")
local Native = require("substack_native")
local DB = require("substack_db")
local Utils = require("substack_utils")
local UI = require("ui/uimanager")
while shown do UI:close(shown) end
local database = DB:new(root .. "/substack_cache.sqlite3")
local records = {
    { id = "8001", title = "AI software", publication = "Example letters", metadata = {}, html_content = "<p>Machine learning notes.</p>" },
    { id = "8002", title = "Investing and banking", publication = "Example letters", metadata = {}, html_content = "<p>Finance notes.</p>" },
}
for _, record in ipairs(records) do database:savePost(record, {}) end
local paths = { Native.create({ id = 8001 }, records[1], {}), Native.create({ id = 8002 }, records[2], {}) }
local function read(path)
    local f = assert(io.open(path, "rb")); local value = f:read("*a"); f:close(); return value
end
local epub_before = read(paths[1])
local annotation_file = paths[1] .. ".annotations-test"
local f = assert(io.open(annotation_file, "wb")); f:write("highlight, note, position 42"); f:close()
local annotations_before = read(annotation_file)
local destination = "https://library.example.org/api/v1\nnative-user\n1"
local state = { records = {} }
for index, path in ipairs(paths) do state.records[destination .. "\n" .. path] = {
    destination = destination, path = path, category = index == 1 and "Technology" or "Business & Finance",
    book_id = 700 + index, state = "saved",
} end
state.records.other_account = { destination = "another-account", path = paths[1], category = "Technology", book_id = 704, state = "saved" }
assert(Utils.saveJSON(root .. "/substack_bookorbit.json", state))
local store = { config = { server_url = "https://library.example.org/api/v1" }, jobs = {
    { origin = "substack", target = destination, book_id = 703 },
    { origin = "kindlefetch", target = destination, book_id = 99 },
} }
package.loaded["api.bookorbitqueue"] = { destination = function() return destination end, isActive = function() return false end }
package.loaded["api.bookorbitstore"] = { load = function() return store end }
package.loaded["api.bookorbitclient"] = {}
local client = { server_url = store.config.server_url, username = "sync-user" }
local ids, list = Bridge.exportedIds(client)
assert(#list == 3 and ids[701] and ids[702] and ids[703] and not ids[704] and not ids[99])
local other_ids = Bridge.exportedIds({ server_url = "https://different.example.org/api/v1" })
assert(next(other_ids) == nil)
local library = Bridge.library()
assert(#library == 2)
for _, article in ipairs(library) do assert(article.path == Native.path({ id = article.id })) end
online = false
Bridge.resume()
assert(Bridge.status(paths[1]).state == "organizing", "Upgrade must migrate existing saved collections")
local collections = { { id = 1, name = "Substack", isOwner = true, isPublic = false },
    { id = 2, name = "Substack · Technology", isOwner = true, isPublic = false } }
local renames, members = 0, 0
local migration_client = { request = function(_, method, url, body)
    if method == "GET" then return collections end
    if method == "PATCH" then
        renames = renames + 1
        assert(body.name:find("Substack Saved Articles", 1, true))
        return { id = tonumber(url:match("(%d+)$")), name = body.name }
    end
    assert(method == "POST" and url:match("/books$") and body.bookIds[1] == 701)
    members = members + 1
    return { id = 1 }
end }
assert(Bridge.organize(migration_client, { category = "Technology", book_id = 701 }))
assert(renames == 2 and members == 2)
print("PASS  Saved article grouping, account-scoped exclusions and migration of existing collections")

local source = { { id = 701 }, { id = 702 }, { id = 703 }, { id = 10 }, { id = 11 }, { id = 12 }, { id = 13 } }
local requests, posts = 0, 0
local function page(items, params)
    local out = { items = {}, total = #items, page = params.page or 1, size = params.size or 20 }
    local offset = params.offset or ((out.page - 1) * out.size)
    for i = offset + 1, math.min(#items, offset + out.size) do out.items[#out.items + 1] = items[i] end
    out.hasNext, out.hasPrevious = offset + out.size < #items, offset > 0
    return out
end
local original = function(_, params) requests = requests + 1; return page(source, params) end
client.request = function(_, method, url, params)
    assert(method == "POST" and url == "/koreader/plugin/catalog/books/query")
    assert(#params.excludeIds == 3)
    posts = posts + 1
    local remaining = {}; for _, book in ipairs(source) do if not ids[book.id] then remaining[#remaining + 1] = book end end
    return page(remaining, params)
end
local supports = true
package.loaded["bookorbit_capabilities"] = { supports = function() return supports end }
local query = { sort = "recently_added", page = 1, size = 2 }
local result = assert(Home.catalogPage(client, query, original))
assert(result.items[1].id == 10 and result.items[2].id == 11 and result.total == 4 and result.hasNext)
assert(not query.excludeIds and posts == 1)
result = assert(Home.catalogPage(client, { sort = "recently_added", offset = 1, size = 2 }, original))
assert(result.items[1].id == 11 and result.items[2].id == 12)
supports = false
result = assert(Home.catalogPage(client, { sort = "recently_added", page = 2, size = 2 }, original))
assert(result.items[1].id == 12 and result.items[2].id == 13 and result.total == 4 and not result.hasNext)
for _, query2 in ipairs({ { collectionId = 1 }, { ids = "701" }, { q = "AI" }, { sort = "title" } }) do
    local before = requests
    Home.catalogPage(client, query2, original)
    assert(requests == before + 1)
end
local offline = Home.filterBody({ items = source, total = 7 }, ids)
assert(#offline.items == 4 and #source == 7)
local failed = Home.catalogPage(client, query, function() return nil, "network failure" end)
assert(failed == nil)
local many, hidden = {}, {}
for i = 1, 120 do many[#many + 1] = { id = i }; hidden[i] = true end
for i = 1001, 1030 do many[#many + 1] = { id = i } end
local fetched = 0
local filled = assert(Home.legacyPage(client, { page = 1, size = 12 }, hidden, function(_, params)
    fetched = fetched + 1
    return page(many, params)
end))
assert(fetched == 2 and #filled.items == 12 and filled.items[1].id == 1001 and filled.total == 30)
local stalled = Home.legacyPage(client, query, hidden, function()
    return { items = { { id = 1 } }, total = 1000, hasNext = true }
end)
assert(stalled == nil)
print("PASS  Recently Added excludes articles with filled pages, exact totals, offsets and legacy pagination safeguards")

-- Check installed dashboard contracts, including a custom layout, without
-- changing BookOrbit's original arrays or saved preferences.
local settings = { custom = "preserve this" }
local initial_pages = { { id = "home", base = { { type = "hero" }, { type = "link" } }, extras = {} },
    { id = "library", base = { { type = "shelf" } }, extras = {} } }
local Catalog = {
    boardItemAction = function(_, item) return { kind = item.type } end,
    boardRun = function() return "original action" end,
    listSavedPage = function() return { body = { items = source } } end,
    dashboardBooks = function(body) return body and body.continueReading or {} end,
    boardHeader = function() end,
    boardFooter = function() end,
}
local Store = { pages = function() return initial_pages, true end }
local Widgets = { W = { hero = function() end } }
local Data = { build = function(_, context)
    local shelves = { ["recently-added"] = source, random = source }
    for key,books in pairs(context and context.dashboard and context.dashboard.boardShelves or {}) do shelves[key]=books end
    return { shelves=shelves,continue_reading=context and context.dashboard and context.dashboard.continueReading or {} }
end }
local Api = { catalogBooks = original, catalogDashboard = function() return {continueReading={unpack(source,1,5)}} end }
package.loaded.bookorbit_catalog, package.loaded.bookorbit_board_store = Catalog, Store
package.loaded.bookorbit_board_widgets, package.loaded.bookorbit_board_data, package.loaded.bookorbit_api = Widgets, Data, Api
package.loaded.bookorbit_board_metrics = { px = function(n) return n end }
package.loaded.bookorbit_board_ui = {
    text = function(value, opts) return { text = value, opts = opts } end,
    flex = function() return false end,
    vstack = function(opts, children) return { opts = opts, children = children } end,
}
assert(Home.install())
-- Cover prefetch must include books beyond the five-item hero preview, and
-- completion-only widgets. Deduplication preserves the original book object.
local hero = {id=11,hasCover=true,updatedAt="v1"}
local reading = {id=12,hasCover=true,updatedAt="v2"}
local finished = {id=13,hasCover=true,updatedAt="v3"}
local covers = {continueReading={hero},_substack_reading={scope="account-A",items={hero,reading}},finishedThisYear={finished}}
local function originalCoverList(body) return body.continueReading end
local queued=Home.coverBooks(covers,originalCoverList,"account-A")
assert(#queued==3 and queued[1]==hero and queued[2]==reading and queued[3]==finished)
assert(#Catalog.dashboardBooks(covers)==3,"Installed cover queue hook must include the extra reading and finished pools")
assert(#Home.coverBooks(covers,originalCoverList,"account-B")==2,"Never prefetch another account's reading pool")
assert(#covers.continueReading==1 and #covers._substack_reading.items==2,"Cover enumeration must not mutate dashboard data")
local wrapped = Store.pages
assert(Home.install() and Store.pages == wrapped, "Installing twice must not stack wrappers")
for _, cols in ipairs({ 2, 4, 6 }) do
    local pages, custom = Store.pages(settings, cols)
    assert(custom and pages[1].base[1].type == "hero" and #pages[1].base == 2)
    assert(#initial_pages[1].base == 2 and settings.custom == "preserve this")
end
local data = Data.build({ client = client })
assert(#data.shelves["recently-added"] == 4 and #data.shelves.random == 7)
local enrichedDashboard=assert(Api.catalogDashboard(client))
assert(enrichedDashboard._substack_reading.total==4 and #enrichedDashboard.continueReading==5)
local readingData=Data.build({client=client},{dashboard=enrichedDashboard})
assert(#readingData.reading_books==4 and readingData.reading_books[1].id==10 and readingData.reading_books_total==4,
    "Installed API and native data hooks must connect the refilled book pool to the renderer")
assert(readingData.continue_reading[1].id==701,"The hero remains the actual most-recent item")
local saved_page = Catalog.listSavedPage({ client = client }, query)
assert(#saved_page.body.items == 4)
assert(Widgets.W.substack_saved == nil, "No added dashboard tile may displace the original layout")
assert(Catalog.boardItemAction({}, { type = "substack_saved" }).kind == "substack_saved")
assert(Catalog.boardRun({}, { kind = "unrelated" }) == "original action")
print("PASS  Compact dashboard hooks install once, preserve the original grid, and filter cached/offline Recent shelves")

local Main = require("main")
local plugin = Main:new({ ui = { menu = { registerToMainMenu = function() end } } })
active_plugin = plugin
online = false
local closed_catalog = false
Home.showTopics({ close_callback = function() closed_catalog = true end })
assert(shown.title == "Substack Saved Articles" and #shown.item_table == 5)
local technology
for _, item in ipairs(shown.item_table) do if item.text:find("Technology", 1, true) then technology = item end end
assert(technology); technology.callback()
assert(closed_catalog and plugin.feed.saved_articles and plugin.feed.topic == "Technology")
assert(#plugin.feed.rows == 1 and plugin.feed.rows[1].title == "AI software")
plugin:openPost(plugin.feed, plugin.feed.rows[1])
assert(opened == paths[1] and read(paths[1]) == epub_before and read(annotation_file) == annotations_before)
local resumed = Main:new({ ui = { menu = { registerToMainMenu = function() end } } })
active_plugin = resumed
resumed:onSubstackResume()
assert(resumed.feed.saved_articles and resumed.feed.topic == "Technology" and #resumed.feed.rows == 1)
resumed.feed:onFeedBack()
assert(shown.title == "Substack Saved Articles")
UI:close(shown)
resumed:onSubstackBookOrbitArticle(8001)
assert(opened == paths[1])
assert(Utils.readJSON(root .. "/substack_settings.json").last_feed.saved_articles)
assert(read(paths[1]) == epub_before and read(annotation_file) == annotations_before)
print("PASS  Shortcut -> topics -> saved list -> original EPUB, with topic restoration and unchanged highlights")

-- Optional compatibility check against an actual installed BookOrbit snapshot.
if bookorbit_reference then
    local RealStore = dofile(bookorbit_reference .. "/bookorbit_board_store.lua")
    local Layout = dofile(bookorbit_reference .. "/bookorbit_board_layout.lua")
    for _, cols in ipairs({ 2, 4, 6 }) do
        for _, preset in ipairs({ "reader", "stats", "library" }) do
            for _, landscape in ipairs({ false, true }) do
                local original_pages = RealStore.starterPages(cols, preset, false, landscape)
                local pages = Home.pages(original_pages, cols)
                for index, p in ipairs(pages) do
                    local packed, before = Layout.pack(p.base, cols), Layout.pack(original_pages[index].base, cols)
                    assert(encode_json(packed) == encode_json(before), "Every original tile must retain its position and size")
                end
            end
        end
    end
    print("PASS  Actual installed BookOrbit grids are identical: all column counts, presets and orientations")
end
package.loaded["api.bookorbitqueue"], package.loaded["api.bookorbitstore"], package.loaded["api.bookorbitclient"] = nil, nil, nil
active_plugin = nil
database:clearCache()
