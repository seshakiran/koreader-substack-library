-- Optional BookOrbit 2.x dashboard adapter. No BookOrbit files or user layouts
-- are rewritten: hooks are installed once per KOReader process and disappear
-- when this plugin is disabled and KOReader restarts.
local UI = require("ui/uimanager")
local Event = require("ui/event")
local Menu = require("ui/widget/menu")
local Screen = require("device").screen
local Bridge = require("substack_bookorbit")
local _ = require("gettext")
local Home = { TITLE = "Substack Saved Articles" }
local function copy(t)
    local out = {}; for k, v in pairs(t or {}) do out[k] = v end; return out
end
local function recent(params)
    return (params.sort or "recently_added") == "recently_added"
        and not params.collectionId and not params.ids and not params.smartScopeId
        and not (params.q and params.q ~= "")
end
Home.isRecent = recent
function Home.filterBody(body, ids)
    if type(body) ~= "table" then return body end
    local out = copy(body)
    out.items = {}
    for _, item in ipairs(body.items or {}) do
        if not ids[tonumber(item.id)] then out.items[#out.items + 1] = item end
    end
    return out
end
function Home.open(catalog, topic)
    if catalog then
        if catalog.close_callback then catalog.close_callback() else UI:close(catalog) end
    end
    UI:nextTick(function() UI:broadcastEvent(Event:new("SubstackSavedArticles", topic)) end)
end
function Home.showTopics(catalog)
    local ok, articles = pcall(Bridge.library)
    if not ok then
        UI:show(require("ui/widget/infomessage"):new({ text = _("Cannot read saved Substack articles. Check local storage."), timeout = 4 }))
        return
    end
    local counts = {}
    for _, article in ipairs(articles) do counts[article.category] = (counts[article.category] or 0) + 1 end
    local names = {}; for name in pairs(counts) do names[#names + 1] = name end; table.sort(names)
    local menu
    local function choose(topic)
        UI:close(menu)
        Home.open(catalog, topic)
    end
    local items = { { text = _("All saved articles") .. " (" .. #articles .. ")", callback = function() choose() end } }
    for _, name in ipairs(names) do
        local topic = name
        items[#items + 1] = { text = topic .. " (" .. counts[topic] .. ")", callback = function() choose(topic) end }
    end
    menu = Menu:new({ title = _(Home.TITLE), item_table = items, width = Screen:getWidth(),
        height = Screen:getHeight(), covers_fullscreen = true, modal = true })
    UI:show(menu)
end

-- The old-server path enumerates the filtered source completely before
-- repaginating it, so removed articles never produce empty first pages or
-- incorrect totals. A finite bound makes an unsupported huge catalog fail
-- explicitly instead of silently leaking articles back into Recently Added.
function Home.legacyPage(client, params, ids, original)
    local books, seen, sample = {}, {}, nil
    for page = 1, 100 do
        local query = copy(params)
        query.page, query.offset, query.size = page, nil, 100
        local body, err = original(client, query)
        if not body then return nil, err end
        sample = sample or body
        local added = 0
        for _, item in ipairs(body.items or {}) do
            local id = tonumber(item.id)
            if id and not seen[id] then
                seen[id], added = true, added + 1
                if not ids[id] then books[#books + 1] = item end
            end
        end
        local done = body.hasNext == false or #(body.items or {}) == 0
            or (tonumber(body.total) and page * 100 >= tonumber(body.total))
        if done then
            local out = copy(sample)
            local size = math.max(1, math.min(100, tonumber(params.size) or 20))
            local offset = tonumber(params.offset) or ((tonumber(params.page) or 1) - 1) * size
            out.items = {}
            for i = offset + 1, math.min(#books, offset + size) do out.items[#out.items + 1] = books[i] end
            out.total, out.size, out.page = #books, size, tonumber(params.page) or 1
            out.hasNext, out.hasPrevious = offset + size < #books, offset > 0
            out.nextUrl, out.previousUrl, out.buckets = nil, nil, nil
            if params.offset ~= nil then out.offset = offset end
            return out
        end
        if added == 0 then return nil, "BookOrbit pagination did not advance while filtering Substack articles." end
    end
    return nil, "Update BookOrbit server to filter a catalog larger than 10,000 entries."
end
function Home.catalogPage(client, params, original)
    params = params or {}
    if not recent(params) then return original(client, params) end
    local ids, list = Bridge.exportedIds(client)
    if #list == 0 then return original(client, params) end
    local capabilities = package.loaded["bookorbit_capabilities"]
    local supported = capabilities and capabilities.supports(client, "catalogBooksQuery")
    if supported then
        local query = copy(params); query.excludeIds = list
        local body, err = client:request("POST", "/koreader/plugin/catalog/books/query", query)
        if body then return Home.filterBody(body, ids) end
        if err ~= 404 and err ~= 405 then return nil, err end
        if capabilities.markUnsupported then capabilities.markUnsupported(client, "catalogBooksQuery") end
    end
    return Home.legacyPage(client, params, ids, original)
end
function Home.pages(pages, cols)
    local result, target = {}, 1
    for index, page in ipairs(pages or {}) do
        result[index] = copy(page)
        result[index].base, result[index].extras = {}, copy(page.extras)
        for _, item in ipairs(page.base or {}) do
            if item.type ~= "substack_saved" then result[index].base[#result[index].base + 1] = item end
        end
        if page.id == "home" then target = index end
    end
    if result[target] then
        table.insert(result[target].base, 1, { type = "substack_saved", cw = cols, rh = 1, chrome = "fill" })
    end
    return result
end
function Home.install()
    local Catalog, Store = package.loaded["bookorbit_catalog"], package.loaded["bookorbit_board_store"]
    local Widgets, Data = package.loaded["bookorbit_board_widgets"], package.loaded["bookorbit_board_data"]
    local Api = package.loaded["bookorbit_api"]
    if not Catalog or not Store or not Widgets or not Widgets.W or not Data or not Api
        or not Catalog.boardItemAction or not Catalog.boardRun or not Store.pages or not Data.build or not Api.catalogBooks then
        return false
    end
    if Catalog._substack_saved_articles then return true end
    Catalog._substack_saved_articles = true
    local originalPages = Store.pages
    Store.pages = function(settings, cols, ...)
        local pages, custom = originalPages(settings, cols, ...)
        return Home.pages(pages, cols), custom
    end
    local itemAction, runAction = Catalog.boardItemAction, Catalog.boardRun
    Catalog.boardItemAction = function(self, item, ...)
        if item.type == "substack_saved" then return { kind = "substack_saved" } end
        return itemAction(self, item, ...)
    end
    Catalog.boardRun = function(self, action, ...)
        if action.kind == "substack_saved" then Home.showTopics(self); return true end
        return runAction(self, action, ...)
    end
    local originalBuild = Data.build
    Data.build = function(catalog, ...)
        local data = originalBuild(catalog, ...)
        local ids = Bridge.exportedIds(catalog.client)
        for name, books in pairs(data.shelves or {}) do
            if name:match("^recently%-added") then
                local filtered = {}; for _, book in ipairs(books) do
                    if not ids[tonumber(book.id)] then filtered[#filtered + 1] = book end
                end
                data.shelves[name] = filtered
            end
        end
        return data
    end
    local originalCatalogBooks = Api.catalogBooks
    Api.catalogBooks = function(client, params) return Home.catalogPage(client, params, originalCatalogBooks) end
    -- Protect pages cached before this adapter was installed, including offline opens.
    if Catalog.listSavedPage then
        local savedPage = Catalog.listSavedPage
        Catalog.listSavedPage = function(self, query, ...)
            local saved = savedPage(self, query, ...)
            if saved and recent(query) then
                saved = copy(saved)
                saved.body = Home.filterBody(saved.body, Bridge.exportedIds(self.client))
            end
            return saved
        end
    end
    Widgets.SIG = Widgets.SIG or {}
    Widgets.SIG.substack_saved = function()
        local ok, articles = pcall(Bridge.library)
        if not ok then return "unavailable" end
        local parts = {}
        for _, article in ipairs(articles) do parts[#parts + 1] = article.id .. ":" .. article.category end
        return table.concat(parts, "|")
    end
    Widgets.W.substack_saved = function(ctx, w, h)
        local BoardUI, Metrics = require("bookorbit_board_ui"), require("bookorbit_board_metrics")
        local ok, articles = pcall(Bridge.library)
        articles = ok and articles or {}
        local topics = {}; for _, article in ipairs(articles) do topics[article.category] = true end
        local total = 0; for _ in pairs(topics) do total = total + 1 end
        return BoardUI.vstack({ w = w, h = h, pad = Metrics.px(12) }, {
            BoardUI.text(_(Home.TITLE), { s = 16, b = true, w = w - Metrics.px(24) }),
            BoardUI.flex(0),
            BoardUI.text(string.format(_("%d saved articles · %d topics"), #articles, total),
                { s = 12, w = w - Metrics.px(24) }),
        })
    end
    return true
end
return Home
