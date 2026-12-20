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
local Bridge = { ROOT_COLLECTION = "Substack Saved Articles" }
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
    local function collection(name, legacy)
        for _, c in ipairs(collections) do
            -- Never reuse a public or another user's collection for private articles.
            if c.name == name and c.isPublic == false and c.isOwner == true and tonumber(c.id) then return c.id end
        end
        if legacy then
            for _, c in ipairs(collections) do
                if c.name == legacy and c.isPublic == false and c.isOwner == true and tonumber(c.id) then
                    local renamed, why = request("PATCH", "/collections/" .. c.id, { name = name })
                    if not renamed then return nil, why end
                    return c.id
                end
            end
        end
        local created, why = request("POST", "/collections", {
            name = name, icon = "book-open", isPublic = false,
            description = "Articles saved from Substack Reader. Categorized locally by topic.",
        })
        if not created or not tonumber(created.id) then return nil, why or "Collection creation was not confirmed." end
        return created.id
    end
    for _, names in ipairs({ { Bridge.ROOT_COLLECTION, "Substack" },
        { Bridge.ROOT_COLLECTION .. " · " .. item.category, "Substack · " .. item.category } }) do
        local id, why = collection(names[1], names[2])
        if not id then return nil, why end
        local added; added, why = request("POST", "/collections/" .. id .. "/books", { bookIds = { tonumber(item.book_id) } })
        if not added then return nil, why end
    end
    if item.previous_category and item.previous_category ~= item.category then
        for _, c in ipairs(collections) do
            if (c.name == "Substack · " .. item.previous_category or c.name == Bridge.ROOT_COLLECTION .. " · " .. item.previous_category) and c.isPublic == false and c.isOwner == true then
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
    if active or Bridge.cleanupBusy and Bridge.cleanupBusy() or not Network:isConnected() then return end
    local d = deps()
    local data = load()
    if not d or not data then return end
    local chosen, item
    for k, candidate in pairs(data.records) do
        if candidate.destination == d.queue.destination() and not candidate.block_auto and candidate.book_id and candidate.state == "organizing" then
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
            if result.ok then record.previous_category = nil; record.collection_root = Bridge.ROOT_COLLECTION end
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
        if item.block_auto then
            -- A previously queued completion may arrive after removal intent.
            -- Never turn a removal tombstone back into an organizing upload.
            if done.state == "uploaded" and tonumber(done.book_id) then
                local known=false;for _,n in ipairs(item.removed_ids or {}) do if n==tonumber(done.book_id) then known=true end end
                if not known then
                    item.remove_ids=item.remove_ids or {};local present=false
                    for _,n in ipairs(item.remove_ids) do if n==tonumber(done.book_id) then present=true end end
                    if not present then item.remove_ids[#item.remove_ids+1]=tonumber(done.book_id) end
                    item.removal,item.state="pending","removing"
                    save(data)
                end
            end
            return
        end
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
function Bridge.enqueue(path, category, manual)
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
    if item.local_removed then
        if manual == false then return item end
        if item.unconfirmed_upload and not item.book_id then return nil,"An earlier upload was unconfirmed. Review BookOrbit before saving again." end
        item.local_removed=nil
    end
    if item.block_auto then
        if manual == false then return item end
        if item.removal ~= "removed" then return nil, "Finish or retry BookOrbit cleanup before saving this article again." end
        item.block_auto,item.removal,item.book_id,item.remove_ids,item.remove_unknown=nil,nil,nil,nil,nil
        item.state="pending"
    end
    if Bridge.cleanupBusy and Bridge.cleanupBusy() then return nil,"BookOrbit cleanup is running. Try saving again after it finishes." end
    category = Topics.valid(category) and category or item.category or Topics.infer(record)
    if item.category and item.category ~= category then
        item.previous_category, item.state = item.category, item.book_id and "organizing" or "pending"
    elseif item.state == "category_failed" then item.state = "organizing" end
    item.category = category
    item.title, item.publication = record.title, record.publication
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
    if Bridge.resumeRemoval then Bridge.resumeRemoval() end
    local store = d.store.load()
    if not store then return end
    local migrated = false
    for _, item in pairs(data.records) do
        if item.destination == d.queue.destination() and not item.block_auto and item.book_id and item.state == "saved"
            and item.collection_root ~= Bridge.ROOT_COLLECTION then
            item.state = "organizing"
            migrated = true
        end
    end
    if migrated and not save(data) then return end
    for k, item in pairs(data.records) do
        if item.destination == d.queue.destination() and not item.block_auto and not item.local_removed and not item.book_id then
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
-- Local library paths are reused verbatim; neither EPUBs nor sidecars are moved.
function Bridge.library()
    local database = DB:new(DataStorage:getSettingsDir() .. "/substack_cache.sqlite3")
    local d, data = deps(), load()
    local destination = d and d.queue.destination()
    local articles = database:list()
    for _, article in ipairs(articles) do
        article.path = Native.path({ id = article.id, download_key = article.id })
        local saved = data and destination and data.records[key(destination, article.path)]
        article.category = saved and saved.category or Topics.infer(database:getPost(article.id) or article)
        article.book_id = saved and saved.book_id
    end
    return articles
end
local function server(url)
    return type(url) == "string" and url:gsub("/+$", ""):gsub("/api/v1/koreader$", ""):gsub("/api/v1$", "") or nil
end
function Bridge.exportedIds(client)
    local set, ids = {}, {}
    local d, data = deps(), load()
    if not d then return set, ids end
    local store = d.store.load()
    if not store or not client or server(client.server_url) ~= server(store.config.server_url) then return set, ids end
    local destination = d.queue.destination()
    local function add(value)
        local id = tonumber(value)
        if id and id > 0 and id == math.floor(id) and not set[id] then set[id] = true; ids[#ids + 1] = id end
    end
    for _, item in pairs(data and data.records or {}) do
        if item.destination == destination then
            add(item.book_id)
            for _,n in ipairs(item.removed_ids or {}) do add(n) end
            for _,n in ipairs(item.remove_ids or {}) do add(n) end
        end
    end
    for _, job in ipairs(store.jobs or {}) do
        if job.origin == "substack" and job.target == destination then add(job.book_id) end
    end
    table.sort(ids)
    return set, ids
end
require("substack_bookorbit_cleanup").install(Bridge,{deps=deps,load=load,save=save,key=key,busy=function() return active~=nil end,
    localDeps=function()
        local q,s=package.loaded["api.bookorbitqueue"],package.loaded["api.bookorbitstore"]
        if q and s then return {queue=q,store=s} end
    end})
return Bridge
