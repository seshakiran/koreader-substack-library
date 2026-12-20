-- Optional bridge to Kindle Fetch's existing durable, authenticated upload queue.
-- Substack cookies never enter BookOrbit's client, queue or collection requests.
local DataStorage = require("datastorage")
local UI = require("ui/uimanager")
local Network = require("ui/network/manager")
local JSON = require("json")
local Utils = require("substack_utils")
local Native = require("substack_native")
local Topics = require("substack_topics")
local DB = require("substack_db")
local lfs = require("libs/libkoreader-lfs")
local Bridge = {}
local active, scheduled
local function deps()
    local q, s, c = package.loaded["api.bookorbitqueue"], package.loaded["api.bookorbitstore"], package.loaded["api.bookorbitclient"]
    if not q or not s or not c then return nil, "Enable Kindle Fetch with BookOrbit uploads configured." end
    if not q.destination() then return nil, "Sign in and choose a library in Kindle Fetch → Settings → BookOrbit uploads." end
    return { queue = q, store = s, client = c }
end
local function file() return DataStorage:getSettingsDir() .. "/substack_bookorbit.json" end
local function load()
    local data = Utils.readJSON(file())
    if data == nil and not lfs.attributes(file()) then return { records = {} } end
    if type(data) ~= "table" or type(data.records) ~= "table" then
        return nil, "Cannot read Substack BookOrbit status. Preserve the settings file."
    end
    for _, item in pairs(data.records) do
        if type(item) ~= "table" or type(item.path) ~= "string" or type(item.destination) ~= "string"
            or not Topics.valid(item.category) then
            return nil, "Cannot read Substack BookOrbit status. Preserve the settings file."
        end
    end
    return data
end
local function save(data)
    return Utils.saveJSON(file(), data)
end
local function key(destination, path) return destination .. "\n" .. path end
function Bridge.record(path)
    if not Native.owns(path) then return end
    local id = path:match("/post%-([%w_%-]+)%.epub$")
    return DB:new(DataStorage:getSettingsDir() .. "/substack_cache.sqlite3"):getPost(id)
end
function Bridge.category(path)
    local d = deps()
    local data = load()
    local item = d and data and data.records[key(d.queue.destination(), path)]
    if item and Topics.valid(item.category) then return item.category end
    return Topics.infer(Bridge.record(path) or {})
end
function Bridge.status(path)
    local d, err = deps()
    if not d then return nil, err end
    local data; data, err = load()
    if not data then return nil, err end
    return data.records[key(d.queue.destination(), path)]
end

-- Executed in a subprocess. All writes are idempotent collection membership
-- operations; an uncertain EPUB upload is held by Kindle Fetch, never replayed.
function Bridge.organize(client, item)
    local function request(method, path, body)
        local data, err, code = client:request(method, path, body)
        return data, err, code
    end
    local collections, err = request("GET", "/collections")
    if not collections then return nil, err end
    local function collection(name)
        for _, c in ipairs(collections) do
            -- Never reuse a public or another user's collection for private articles.
            if c.name == name and c.isPublic == false and c.isOwner == true and tonumber(c.id) then return c.id end
        end
        local created, why = request("POST", "/collections", {
            name = name, icon = "book-open", isPublic = false,
            description = "Articles saved from Substack Reader. Categorized locally by topic.",
        })
        if not created or not tonumber(created.id) then return nil, why or "Collection creation was not confirmed." end
        return created.id
    end
    for _, name in ipairs({ "Substack", "Substack · " .. item.category }) do
        local id, why = collection(name)
        if not id then return nil, why end
        local added; added, why = request("POST", "/collections/" .. id .. "/books", { bookIds = { tonumber(item.book_id) } })
        if not added then return nil, why end
    end
    if item.previous_category and item.previous_category ~= item.category then
        for _, c in ipairs(collections) do
            if c.name == "Substack · " .. item.previous_category and c.isPublic == false and c.isOwner == true then
                local removed, why = request("DELETE", "/collections/" .. c.id .. "/books", { bookIds = { tonumber(item.book_id) } })
                if not removed then return nil, why end
            end
        end
    end
    return true
end
local function later()
    if scheduled then return end
    scheduled = true
    UI:scheduleIn(2, function() scheduled = nil; Bridge.resume() end)
end
function Bridge.kick()
    if active or not Network:isConnected() then return end
    local d = deps()
    local data = load()
    if not d or not data then return end
    local chosen, item
    for k, candidate in pairs(data.records) do
        if candidate.destination == d.queue.destination() and candidate.book_id and candidate.state == "organizing" then
            chosen, item = k, candidate; break
        end
    end
    if not item then return end
    -- The queue owns token rotation. Collection calls never refresh or write its session.
    if d.queue.isActive() then later(); return end
    local store = d.store.load()
    if not store then return end
    local config = {}
    for k, v in pairs(store.config) do config[k] = v end
    active = true
    local Trapper = require("ui/trapper")
    Trapper:wrap(function()
        local widget = { text = "Organizing Substack in BookOrbit…" }
        local ran, encoded = Trapper:dismissableRunInSubprocess(function()
            local ok, result, why = pcall(Bridge.organize, d.client.new(config), item)
            return JSON.encode({ ok = ok and result == true,
                error = ok and why or "BookOrbit categorization failed. The uploaded article is retained." })
        end, widget, true)
        active = nil
        local decoded, result = pcall(JSON.decode, encoded or "")
        local current = load()
        if not current or not current.records[chosen] then return end
        local record = current.records[chosen]
        if d.queue.destination() ~= item.destination then return end
        if record.category ~= item.category then
            record.state = "organizing"
            save(current)
            later()
            return
        end
        if ran and decoded and type(result) == "table" then
            record.state = result.ok and "saved" or "category_failed"
            record.error = result.error
            if result.ok then record.previous_category = nil end
        else
            record.state, record.error = "category_failed", "Categorization interrupted. Retry from the Substack BookOrbit menu."
        end
        save(current)
        later()
    end)
end
local function watch(d, job, record_key)
    d.queue.watch(job, function(done)
        local data = load()
        local item = data and data.records[record_key]
        if not item then return end
        if done.state == "uploaded" and tonumber(done.book_id) then
            item.book_id = tonumber(done.book_id)
            if item.state ~= "saved" then item.state = "organizing" end
            item.error = nil
        elseif done.state == "failed" or done.state == "uncertain" then
            item.state = done.state
            item.error = "Review this transfer in Kindle Fetch → BookOrbit uploads."
        end
        if save(data) then Bridge.kick() end
    end)
end
function Bridge.enqueue(path, category)
    local d, err = deps()
    if not d then return nil, err end
    if not Native.owns(path) then return nil, "Open a saved Substack article first." end
    local record = Bridge.record(path)
    if not record then return nil, "The sample cannot be uploaded. Open a Substack article first." end
    local data; data, err = load()
    if not data then return nil, err end
    local destination = d.queue.destination()
    local k = key(destination, path)
    local item = data.records[k] or { destination = destination, path = path, state = "pending" }
    category = Topics.valid(category) and category or item.category or Topics.infer(record)
    if item.category and item.category ~= category then
        item.previous_category, item.state = item.category, item.book_id and "organizing" or "pending"
    elseif item.state == "category_failed" then item.state = "organizing" end
    item.category = category
    data.records[k] = item
    if not save(data) then return nil, "Could not save the BookOrbit transfer status." end
    if item.book_id then d.queue.kick(); Bridge.kick(); return item end
    local ok, why, job = d.queue.enqueue(path, { id = record.id, title = record.title, file_type = "epub" }, true,
        { origin = "substack", source_id = record.id, file_type = "epub" })
    if not ok or not job then return nil, why or "Could not queue this article." end
    watch(d, job, k)
    return item
end
function Bridge.resume()
    local d = deps()
    local data = load()
    if not d or not data then return end
    local store = d.store.load()
    if not store then return end
    for k, item in pairs(data.records) do
        if item.destination == d.queue.destination() and not item.book_id then
            local found
            for _, job in ipairs(store.jobs) do
                if job.path == item.path and job.target == item.destination then
                    found = true
                    watch(d, job, k)
                    break
                end
            end
            -- Recover a restart between saving our intent and enqueueing the file.
            if not found and lfs.attributes(item.path, "mode") == "file" then
                Bridge.enqueue(item.path, item.category)
            end
        end
    end
    Bridge.kick()
end
return Bridge
