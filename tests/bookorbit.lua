local Topics = require("substack_topics")
local Bridge = require("substack_bookorbit")
local Native = require("substack_native")
local Utils = require("substack_utils")
local DB = require("substack_db")
local UI = require("ui/uimanager")
assert(Topics.infer({ title = "What she said yesterday" }) == "General")
assert(Topics.infer({ title = "AI software and machine learning" }) == "Technology")
assert(Topics.infer({ title = "Investing in stocks and banking" }) == "Business & Finance")
assert(Topics.infer({ title = "Quantum physics in space" }) == "Science")
assert(Topics.valid("Arts & Culture") and not Topics.valid("unknown category"))
print("PASS  Local topic inference, word boundaries, category validation and fallback")
local db = DB:new(root .. "/substack_cache.sqlite3")
local record = { id = "6001", title = "Investing in stocks", publication = "Example letters",
    subdomain = "example", metadata = {}, html_content = "<p>Banking and investment notes.</p>" }
db:savePost(record, {})
local path = Native.create({ id = 6001 }, record, {})
local ok, err = Bridge.enqueue(path)
assert(not ok and err:find("Kindle Fetch"))
local destination = "https://library.example.org/api/v1\ndemo\n1"
local store = { config = { access_token = "fictional-private-token" }, jobs = {} }
local watchers, uploads, kicks, http_calls = {}, 0, 0, 0
local queue = {
    destination = function() return destination end,
    isActive = function() return false end,
    kick = function() kicks = kicks + 1 end,
    enqueue = function(p, book, manual, opts)
        assert(p == path and manual and opts.origin == "substack" and opts.file_type == "epub")
        assert(book.title == record.title)
        for _, j in ipairs(store.jobs) do if j.path == p then return true, nil, j end end
        uploads = uploads + 1
        local job = { path = p, target = destination, state = "pending" }
        store.jobs[#store.jobs + 1] = job
        return true, nil, job
    end,
    watch = function(job, fn)
        watchers[job] = fn
        if job.state == "uploaded" or job.state == "uncertain" then fn(job) end
    end,
}
local remote, memberships, expired = {}, {}, false
local function request(_, method, url, body)
    http_calls = http_calls + 1
    if expired then return nil, "Sign-in expired", 401 end
    if url == "/collections" and method == "GET" then return remote end
    if url == "/collections" and method == "POST" then
        assert(body.isPublic == false and not body.cookie and not body.body_html)
        local collection = { id = #remote + 1, name = body.name, isPublic = false, isOwner = true }
        remote[#remote + 1] = collection
        return collection
    end
    local collection_id = assert(tonumber(url:match("^/collections/(%d+)/books$")))
    assert(body.bookIds[1] == 32 and (method == "POST" or method == "DELETE"))
    memberships[collection_id] = method == "POST"
    return { id = collection_id }
end
package.loaded["api.bookorbitqueue"] = queue
package.loaded["api.bookorbitstore"] = { load = function() return store end, save = function() return true end }
package.loaded["api.bookorbitclient"] = { new = function(config)
    assert(config.access_token == "fictional-private-token")
    return { request = request }
end }
package.loaded["ui/trapper"] = {
    wrap = function(_, fn) fn() end,
    dismissableRunInSubprocess = function(_, fn) return true, fn() end,
}
online = false
local item = assert(Bridge.enqueue(path))
assert(item.category == "Business & Finance" and uploads == 1 and http_calls == 0)
assert(Bridge.enqueue(path) and uploads == 1)
local persisted = assert(io.open(root .. "/substack_bookorbit.json", "rb"))
local bytes = persisted:read("*a"); persisted:close()
assert(not bytes:find("fictional%-private%-token") and not bytes:find("substack%.sid"))
local job = store.jobs[1]
job.state, job.book_id = "uploaded", 32
watchers[job](job)
assert(Bridge.status(path).book_id == 32 and Bridge.status(path).state == "organizing")
Bridge.enqueue(path)
assert(uploads == 1 and http_calls == 0)
online = true
Bridge.kick()
assert(Bridge.status(path).state == "saved" and #remote == 2 and memberships[1] and memberships[2])
local before = http_calls
Bridge.enqueue(path)
assert(uploads == 1 and http_calls == before)
print("PASS  Durable offline enqueue, deduplication, confirmed upload IDs and private topic collections")

expired = true
Bridge.enqueue(path, "Science")
assert(Bridge.status(path).state == "category_failed" and Bridge.status(path).book_id == 32)
assert(uploads == 1)
expired = false
Bridge.enqueue(path)
assert(Bridge.status(path).state == "saved" and Bridge.category(path) == "Science")
assert(#remote == 3 and memberships[3] and not memberships[2] and memberships[1])
assert(uploads == 1)
-- A public/shared collection is never used to publish subscription articles.
remote[1].isPublic = true
local private_ok = Bridge.organize({ request = request }, { category = "Science", book_id = 32 })
assert(private_ok and #remote == 4 and remote[4].name == "Substack Saved Articles" and not remote[4].isPublic)
print("PASS  Category retry without re-upload, manual override, old-topic removal and private collection isolation")

-- Account/library changes create a distinct association, not reuse another account's book ID.
destination = "https://library.example.org/api/v1\nother-user\n2"
online = false
assert(Bridge.status(path) == nil)
-- Restore the fixture before testing automatic save in ReaderReady.
destination = "https://library.example.org/api/v1\ndemo\n1"
local Main = require("main")
local plugin = Main:new({ ui = { document = { file = path }, back = {},
    menu = { registerToMainMenu = function() end }, showFileManager = function() end } })
plugin:onReaderReady()
assert(Bridge.status(path) and uploads == 1)
local menu = {}; plugin:addToMainMenu(menu)
assert(menu.substack_bookorbit.text == "Save to BookOrbit")
menu.substack_bookorbit.callback()
assert(shown.modal and shown.title == "Substack → BookOrbit")
UI:close(shown)
print("PASS  Destination isolation, reader auto-save, direct reading menu and modal BookOrbit section")

package.loaded["api.bookorbitqueue"], package.loaded["api.bookorbitstore"], package.loaded["api.bookorbitclient"] = nil, nil, nil
package.loaded["ui/trapper"] = nil
db:clearCache()
