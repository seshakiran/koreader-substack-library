-- Optional BookOrbit 2.x dashboard adapter. No BookOrbit files or user layouts
-- are rewritten: hooks are installed once per KOReader process and disappear
-- when this plugin is disabled and KOReader restarts.
local UI = require("ui/uimanager")
local Event = require("ui/event")
local Menu = require("ui/widget/menu")
local Screen = require("device").screen
local Bridge = require("substack_bookorbit")
local _ = require("gettext")
local Tabs = require("substack_bookorbit_tabs")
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
local function notice(text)
    UI:show(require("ui/widget/infomessage"):new({text=text,timeout=6,modal=true}))
end
function Home.cleanupStatus()
    local counts,err=Bridge.cleanupStatus()
    if not counts then notice(err);return end
    notice(_("BookOrbit cleanup").."\n".._("Pending: ")..counts.pending.." · ".._("Failed: ")..counts.failed
        .."\n".._("Removed: ")..counts.removed.." · ".._("Unconfirmed uploads to review: ")..counts.unknown)
end
function Home.confirmRemoval(path,after)
    local plan,err=Bridge.removalPlan(path)
    if not plan then notice(err);return end
    if #plan.paths==0 then notice(_("No tracked Substack imports to remove in the current BookOrbit library."));return end
    local text=(path and _("Remove this Substack article from BookOrbit?") or _("Clear all tracked Substack articles from the current BookOrbit library?"))
        .."\n\n"..#plan.ids.._(" server item(s) will be permanently deleted. Local EPUBs, highlights and notes are kept.")
        .."\n".._("Matching pending uploads and upload history will be cleared to prevent re-upload.")
    if plan.unknown>0 then text=text.."\n"..plan.unknown.._(" unconfirmed upload(s) have no server ID and require review in BookOrbit.") end
    UI:show(require("ui/widget/confirmbox"):new({modal=true,text=text,ok_text=path and _("Remove from BookOrbit") or _("Clear from BookOrbit"),
        ok_callback=function()
            local result,why=Bridge.removeFromBookOrbit(plan)
            if not result then notice(why);return end
            notice(_("Cleanup queued: ")..result.server.._(" server item(s). Local copies and highlights are kept. Check Cleanup status for completion or retry errors."))
            if after then after() end
        end,
    }))
end
function Home.localRemovalPlan(path)
    if path and not require("substack_native").owns(path) then return nil,"Choose a saved Substack article." end
    local ok,articles=pcall(Bridge.library)
    if not ok then return nil,"Could not read the local article library." end
    local plan={path=path,paths={},ids={}}
    for _,article in ipairs(articles) do
        if not path or article.path==path then plan.paths[#plan.paths+1]=article.path;plan.ids[#plan.ids+1]=article.id end
    end
    return plan
end
function Home.executeLocalRemoval(plan,serverPlan)
    if type(plan)~="table" then return nil,"Review the local removal selection first." end
    local current,why=Home.localRemovalPlan(plan.path)
    if not current then return nil,why end
    local selected={};for index,path in ipairs(current.paths) do selected[path]=tostring(current.ids[index]) end
    if #current.paths~=#plan.paths then return nil,"The local library changed. Review removal again." end
    for index,path in ipairs(plan.paths) do
        if selected[path]~=tostring(plan.ids[index]) then return nil,"The local library changed. Review removal again." end
    end
    if serverPlan and #serverPlan.paths>0 then
        local result,err=Bridge.removeFromBookOrbit(serverPlan)
        if not result then return nil,err end
    end
    local ok,err=Bridge.cancelLocalUploads(plan.paths)
    if not ok then return nil,err end
    local db=require("substack_db"):new(require("datastorage"):getSettingsDir().."/substack_cache.sqlite3")
    local Native=require("substack_native")
    local count=0
    for index,path in ipairs(plan.paths) do
        local done=pcall(function() Native.remove(path);db:removePost(plan.ids[index]) end)
        if not done then return nil,"Could not clear every local article. "..count.." cleared; retry the remaining articles." end
        count=count+1
    end
    return count
end
function Home.confirmLocalRemoval(path,catalog,both,owner)
    local plan,err=Home.localRemovalPlan(path)
    if not plan then notice(err);return end
    local serverPlan
    if both then
        serverPlan,err=Bridge.removalPlan(path)
        if not serverPlan then notice(err);return end
    end
    if #plan.paths==0 and (not serverPlan or #serverPlan.paths==0) then notice(_("No saved articles to clear."));return end
    local text=(path and _("Remove this saved article?") or _("Clear all locally saved Substack articles?"))
        .."\n\n"..#plan.paths.._(" local article(s) will be removed. KOReader highlights and notes are kept. Download the articles again to read them.")
    if serverPlan then
        text=text.."\n"..#serverPlan.ids.._(" tracked BookOrbit item(s) will also be permanently deleted.")
        if serverPlan.unknown>0 then text=text.."\n"..serverPlan.unknown.._(" unconfirmed upload(s) have no server ID and require review in BookOrbit.") end
    else text=text.."\n".._("Existing BookOrbit copies will stay on the server.") end
    UI:show(require("ui/widget/confirmbox"):new({modal=true,text=text,ok_text=both and _("Remove both") or _("Clear local copies"),
        ok_callback=function()
            if catalog then if catalog.close_callback then catalog.close_callback() else UI:close(catalog) end end
            UI:nextTick(function()
                if owner then owner:onSubstackClearLocal(plan,serverPlan) else UI:broadcastEvent(Event:new("SubstackClearLocal",plan,serverPlan)) end
            end)
        end,
    }))
end
function Home.removalOptions(path,catalog,owner)
    local dialog
    local function choose(fn) return function() UI:close(dialog);fn() end end
    dialog=require("ui/widget/buttondialog"):new({modal=true,title=path and _("Remove article") or _("Clear saved Substack articles"),buttons={
        {{text=path and _("Remove local copy…") or _("Clear all local articles…"),callback=choose(function() Home.confirmLocalRemoval(path,catalog,false,owner) end)}},
        {{text=path and _("Remove from BookOrbit…") or _("Clear all from BookOrbit…"),callback=choose(function() Home.confirmRemoval(path) end)}},
        {{text=path and _("Remove both copies…") or _("Clear local and BookOrbit…"),callback=choose(function() Home.confirmLocalRemoval(path,catalog,true,owner) end)}},
        {{text=_("Cancel"),callback=function() UI:close(dialog) end}},
    }})
    UI:show(dialog)
end
function Home.articleActions(catalog,book)
    local dialog
    dialog=require("ui/widget/buttondialog"):new({modal=true,title=book.title or _("Substack article"),buttons={
        {{text=_("Read article"),callback=function() UI:close(dialog);Tabs.openArticle(catalog,book) end}},
        {{text=_("Removal options…"),callback=function() UI:close(dialog);Home.removalOptions(book._substack_path,catalog) end}},
        {{text=_("Cancel"),callback=function() UI:close(dialog) end}},
    }})
    UI:show(dialog)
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
    items[#items+1]={text=_("Clear saved articles…"),callback=function() Home.removalOptions() end}
    items[#items+1]={text=_("BookOrbit cleanup status"),callback=Home.cleanupStatus}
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
function Home.separates(params)
    params = params or {}
    return recent(params) or params._substack_tab == "books"
        or (not params.ids and not params.collectionId and not params.smartScopeId and not params.author and not params.series and not params.seriesId
            and not (params.q and params.q ~= ""))
end
function Home.catalogPage(client, params, original)
    params = params or {}
    local query_params = copy(params); query_params._substack_tab = nil
    local segregate = Home.separates(params)
    if not segregate then return original(client, query_params) end
    params = query_params
    local ids, list = Bridge.exportedIds(client)
    if #list == 0 then return original(client, params) end
    local capabilities = package.loaded["bookorbit_capabilities"]
    local supported = capabilities and capabilities.supports(client, "catalogBooksQuery")
    if supported then
        local query = copy(params); query.excludeIds = list
        -- BookOrbit validates this flag as query-string text and refuses the number 1.
        if query.buckets ~= nil then query.buckets = tostring(query.buckets) end
        local body, err = client:request("POST", "/koreader/plugin/catalog/books/query", query)
        if body then return Home.filterBody(body, ids) end
        if err ~= 404 and err ~= 405 then return nil, err end
        if capabilities.markUnsupported then capabilities.markUnsupported(client, "catalogBooksQuery") end
    end
    return Home.legacyPage(client, params, ids, original)
end
-- The server's Continue Reading preview contains only five mixed entries.
-- Fetch books separately with exclusions applied BEFORE pagination, retaining
-- that preview for the hero. The entire enriched response is cached by
-- BookOrbit, so rendering and tab switches never start network work.
local READING_SHELF = "_substack-reading-books"
function Home.readingScope(client)
    return tostring(client and client.server_url or "") .. "\n" .. tostring(client and client.username or "")
end
function Home.dashboardPage(client, original, originalBooks)
    local body, err = original(client)
    if type(body) ~= "table" or type(body.continueReading) ~= "table" then return body, err end
    local _, ids = Bridge.exportedIds(client)
    if #ids == 0 then return body, err end
    local books, why = Home.catalogPage(client, {
        sort = "recently_read", readStatus = "reading", order = "desc", page = 1, size = 12, _substack_tab = "books",
    }, originalBooks)
    -- Do not cache a fresh dashboard with a failed/empty substitute for the
    -- reading pool. The catalog's normal failure path retains its last cache.
    if type(books) ~= "table" or type(books.items) ~= "table" then return nil, why or "Invalid reading list response" end
    local out = copy(body)
    out._substack_reading = { items = books.items, total = books.total, scope = Home.readingScope(client) }
    return out
end
function Home.readingContext(catalog, context)
    local body = context and context.dashboard
    local pool = body and body._substack_reading
    if type(pool) ~= "table" or type(pool.items) ~= "table" or pool.scope ~= Home.readingScope(catalog.client) then return context end
    local prepared = copy(context)
    prepared.dashboard = copy(body)
    prepared.dashboard.boardShelves = copy(body.boardShelves)
    prepared.dashboard.boardShelves[READING_SHELF] = pool.items
    return prepared, pool
end
-- Include every additional source drawn by the adapter in the native cover
-- queue. Rendering a copied dashboard alone does not schedule these images.
function Home.coverBooks(dashboard, original, scope)
    local books, seen = {}, {}
    local function add(book)
        if type(book) == "table" and book.id ~= nil and not seen[book.id] then
            seen[book.id] = true
            books[#books + 1] = book
        end
    end
    for _, book in ipairs(original(dashboard) or {}) do add(book) end
    local pool = dashboard and dashboard._substack_reading
    if type(pool) == "table" and pool.scope == scope then
        for _, book in ipairs(pool.items or {}) do add(book) end
    end
    for _, book in ipairs(dashboard and dashboard.finishedThisYear or {}) do add(book) end
    return books
end
function Home.pages(pages, cols)
    local result = {}
    for index, page in ipairs(pages or {}) do
        result[index] = copy(page)
        result[index].base, result[index].extras = {}, copy(page.extras)
        for _, item in ipairs(page.base or {}) do
            if item.type ~= "substack_saved" then result[index].base[#result[index].base + 1] = item end
        end
    end
    return result
end
-- Both shortcuts use existing chrome/padding; the dashboard grid is unchanged.
function Home.header(catalog, original, data, width, mode, page_name)
    if mode == "edit" then return original(catalog, data, width, mode, page_name) end
    local B, M = require("bookorbit_board_ui"), require("bookorbit_board_metrics")
    local slot = M.px(30)
    local header = original(catalog, data, width - slot, mode, page_name)
    local size = header:getSize()
    local button = B.hit(B.hstack({ w = slot, h = size.h }, {
        B.flex(0), B.circle(M.px(22), { border = math.max(1, M.px(0.75)), border_col = M.INK.g8 },
            Tabs.logo(M.px(12))), B.flex(0),
    }), { kind = "substack_saved" })
    return B.hstack({ w = size.w + slot, h = size.h }, { header, button })
end

function Home.hero(original, context, width, height)
    local B, M = require("bookorbit_board_ui"), require("bookorbit_board_metrics")
    local content = original(context, width, height)
    -- The upstream hero reserves 16dp in tall layouts and 12dp otherwise.
    -- Keep the link entirely inside that bottom margin, away from its book,
    -- progress and Resume controls. No tile or content height is taken away.
    local tall = height >= M.px(170)
    local pad = M.px(tall and 16 or 12)
    local link_w, link_h = M.px(82), pad - M.px(2)
    local link = B.hit(B.hstack({ w = link_w, h = link_h }, {
        B.flex(0), Tabs.logo(M.px(tall and 8 or 6)), B.space(M.px(3), 1),
        B.text(_("Substack ›"), { s = tall and 9 or 7, col = M.INK.gb }), B.flex(0),
    }), { kind = "substack_saved" })
    return B.overlay(width, height, {
        { widget = content },
        { widget = link, x = width - M.px(12) - link_w, y = height - pad },
    })
end

function Home.footer(catalog, width, page)
    local B, M = require("bookorbit_board_ui"), require("bookorbit_board_metrics")
    local Store = require("bookorbit_board_store")
    local cols = catalog._board_geometry and catalog._board_geometry.cols or 2
    local names = catalog:boardPageNames(cols)
    local count, height = Store.PAGE_COUNT or #names, M.px(40)
    local side = math.min(M.px(44), math.floor(width / 4))
    local middle = width - 2 * side
    local function arrow(icon, enabled, delta)
        return B.hit(B.hstack({ w = side, h = height }, {
            B.flex(0), B.icon(icon, M.px(20), { col = enabled and "black" or "gb", sw = 2.5 }), B.flex(0),
        }), enabled and { kind = "page", delta = delta } or { kind = "noop" })
    end
    local dots = {}
    for index = 1, count do dots[#dots + 1] = B.dot(M.px(7), index == page, { off = M.INK.g8 }) end
    local center = B.vstack({ w = middle, h = height, align = "center" }, {
        B.flex(0),
        B.text(names[page] or "", { s = 12, b = true, w = middle, align = "center" }),
        B.space(nil, M.px(3)),
        B.hstack({ w = middle, h = M.px(7) }, {
            B.flex(0), B.hstack({ gap = M.px(6) }, dots), B.flex(0),
        }),
        B.flex(0),
    })
    return B.hstack({ w = width, h = height }, {
        arrow("chevron-left", page > 1, -1), center, arrow("chevron-right", page < count, 1),
    })
end

-- KOReader Menu keeps its own footer layered over the custom dashboard.
-- Icon hiding differs across builds: suppress that inherited layer's paint
-- and input on this instance for every view that owns its custom footer.
function Home.ownsFooter(catalog)
    return (catalog.dashboardMode and catalog:dashboardMode())
        or (catalog.listMode and catalog:listMode()) or (catalog.detailMode and catalog:detailMode())
end
function Home.hideInheritedFooter(catalog)
    for _, name in ipairs({ "page_info", "return_button" }) do
        local group = catalog[name]
        if group and not group._substack_footer_owner and type(group.paintTo) == "function" then
            group._substack_footer_owner = catalog
            local paint, propagate = group.paintTo, group.propagateEvent
            group.paintTo = function(widget, ...)
                if Home.ownsFooter(catalog) then return end
                return paint(widget, ...)
            end
            if type(propagate) == "function" then
                group.propagateEvent = function(widget, ...)
                    if Home.ownsFooter(catalog) then return false end
                    return propagate(widget, ...)
                end
            end
        end
    end
end

function Home.install()
    local Catalog, Store = package.loaded["bookorbit_catalog"], package.loaded["bookorbit_board_store"]
    local Widgets, Data = package.loaded["bookorbit_board_widgets"], package.loaded["bookorbit_board_data"]
    local Api = package.loaded["bookorbit_api"]
    if not Catalog or not Store or not Widgets or not Widgets.W or not Data or not Api
        or not Catalog.boardItemAction or not Catalog.boardRun or not Catalog.boardHeader or not Catalog.boardFooter
        or not Widgets.W.hero or not Store.pages or not Data.build or not Api.catalogBooks then
        return false
    end
    if Catalog._substack_saved_articles then Tabs.install(Catalog, Widgets); return true end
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
    local originalCoverBooks = Catalog.dashboardBooks
    if originalCoverBooks then
        Catalog.dashboardBooks = function(dashboard)
            -- This helper is called as a plain function by BookOrbit. The
            -- enriched pool already carries its account scope from the API.
            local pool = dashboard and dashboard._substack_reading
            return Home.coverBooks(dashboard, originalCoverBooks, pool and pool.scope)
        end
    end
    local originalBuild = Data.build
    Data.build = function(catalog, context, ...)
        local prepared, pool = Home.readingContext(catalog, context)
        local data = originalBuild(catalog, prepared, ...)
        if pool then
            data.reading_books = data.shelves[READING_SHELF] or {}
            data.reading_books_total = tonumber(pool.total)
        end
        Tabs.mark(data, catalog.client)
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
    if Api.catalogDashboard then
        local originalDashboard = Api.catalogDashboard
        Api.catalogDashboard = function(client) return Home.dashboardPage(client, originalDashboard, originalCatalogBooks) end
    end
    -- Protect pages cached before this adapter was installed, including offline opens.
    if Catalog.listSavedPage then
        local savedPage = Catalog.listSavedPage
        Catalog.listSavedPage = function(self, query, ...)
            local saved = savedPage(self, query, ...)
            if saved and Home.separates(query) then
                saved = copy(saved)
                saved.body = Home.filterBody(saved.body, Bridge.exportedIds(self.client))
            end
            return saved
        end
    end
    if Catalog.updatePageInfo then
        local updatePageInfo = Catalog.updatePageInfo
        Catalog.updatePageInfo = function(catalog, ...)
            local result = updatePageInfo(catalog, ...)
            Home.hideInheritedFooter(catalog)
            return result
        end
    end
    local originalHeader, originalFooter, originalHero = Catalog.boardHeader, Catalog.boardFooter, Widgets.W.hero
    Catalog.boardHeader = function(catalog, data, width, mode, page_name)
        return Home.header(catalog, originalHeader, data, width, mode, page_name)
    end
    Catalog.boardFooter = function(catalog, width, page, mode)
        if mode == "edit" then return originalFooter(catalog, width, page, mode) end
        return Home.footer(catalog, width, page)
    end
    Widgets.W.hero = function(context, width, height) return Home.hero(originalHero, context, width, height) end
    Tabs.install(Catalog, Widgets)
    return true
end
return Home
