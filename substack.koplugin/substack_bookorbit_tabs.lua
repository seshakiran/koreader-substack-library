-- Small, session-local Books/Substack tabs for BookOrbit 2.x. Saved articles
-- always open their existing EPUB; no covers or reading sidecars are rewritten.
local Bridge = require("substack_bookorbit")
local _ = require("gettext")
local Tabs = {}
local function copy(t) local out = {}; for k,v in pairs(t or {}) do out[k] = v end; return out end
local function parts() return require("bookorbit_board_ui"), require("bookorbit_board_metrics") end
function Tabs.logo(size)
    local B, M = parts()
    local line = math.max(1, math.floor(size / 10))
    local top = 4 * line
    local layers = {
        { widget = B.rect(size, line, M.INK.black), y = 0 },
        { widget = B.rect(size, line, M.INK.black), y = 2 * line },
        { widget = B.rect(size, size - top, M.INK.black), y = top },
    }
    -- Bookmark notch, rasterized at the device's pixel density.
    local notch = math.max(1, math.floor(size / 4))
    for row = 1, notch do
        local width = math.max(1, math.floor(size * row / notch))
        layers[#layers + 1] = { widget = B.rect(width, 1, M.INK.white), x = math.floor((size - width) / 2), y = size - notch + row - 1 }
    end
    return B.overlay(size, size, layers)
end
function Tabs.isArticle(book, ids)
    return book and (book._substack_article == true or book._substack_path ~= nil or (ids and ids[tonumber(book.id)])) or false
end
function Tabs.booksOnly(books, ids)
    local out = {}; for _i, b in ipairs(books or {}) do if not Tabs.isArticle(b, ids) then out[#out + 1] = b end end; return out
end
function Tabs.articles(catalog, data)
    local articles = Bridge.library()
    local progress = {}
    for _i, b in ipairs(data and data.continue_reading or {}) do progress[tonumber(b.id)] = b end
    local result = {}
    catalog._substack_article_map = {}
    for _i, a in ipairs(articles) do
        local b = copy(progress[tonumber(a.book_id)])
        b.id = -(tonumber(a.id) or (1000000000000 + _i)) -- Local IDs cannot collide with BookOrbit IDs.
        b.title, b.authors = a.title or _("Substack article"), { a.publication or "Substack" }
        b._substack_path, b._substack_topic, b._substack_id = a.path, a.category, a.id
        b.on_device, b.cover_path = true, nil
        result[#result + 1] = b
        catalog._substack_article_map[b.id] = b
    end
    return result
end
function Tabs.mark(data, client)
    local ids = Bridge.exportedIds(client)
    local paths = {}
    for _i, a in ipairs(Bridge.library()) do if a.book_id then paths[tonumber(a.book_id)] = a end end
    local function mark(books)
        for _i, b in ipairs(books or {}) do
            if ids[tonumber(b.id)] then
                b._substack_article = true
                local a = paths[tonumber(b.id)]
                if a then b._substack_path, b._substack_id = a.path, a.id end
            end
        end
    end
    mark(data.continue_reading)
    for _i, books in pairs(data.shelves or {}) do mark(books) end
end
function Tabs.openArticle(catalog, book)
    if catalog.close_callback then catalog.close_callback() else require("ui/uimanager"):close(catalog) end
    require("ui/uimanager"):nextTick(function()
        require("ui/uimanager"):broadcastEvent(require("ui/event"):new("SubstackBookOrbitArticle", book._substack_id))
    end)
end
function Tabs.selected(catalog, section)
    return catalog._substack_board_tabs and catalog._substack_board_tabs[section] or "books"
end
-- Compact controls replace only the existing section heading, not its body.
function Tabs.sectionHeader(width, section, selected)
    local B, M = parts()
    local h = M.lh1(13)
    local function tab(label, value, w)
        return B.hit(B.hstack({ w = w, h = h }, {
            B.text(label, { s = 11, b = selected == value, col = selected == value and M.INK.black or M.INK.g4 }),
        }), { kind = "substack-tab", section = section, tab = value })
    end
    local label = section == "also" and _("Also reading") or _("Discover")
    local title = width >= M.px(280) and B.text(label, { s = 10, b = true, w = M.px(78) }) or false
    return B.hstack({ w = width, h = h }, {
        title, tab(_("Books"), "books", M.px(43)), tab(_("Substack"), "substack", M.px(64)), B.flex(0),
        B.hit(B.text(_("All ›"), { s = 11, b = true }), { kind = "substack-list", section = section, tab = selected }),
    })
end
function Tabs.alsoBooks(data, ids)
    if type(data.reading_books) ~= "table" then
        return Tabs.booksOnly({ unpack(data.continue_reading or {}, 2) }, ids)
    end
    local result = {}
    local lead = data.continue_reading and data.continue_reading[1]
    for _i, book in ipairs(Tabs.booksOnly(data.reading_books, ids)) do
        -- The native Also reading widget omits the hero. Skip by ID only,
        -- so an article hero does not accidentally consume the first book.
        if not lead or tonumber(book.id) ~= tonumber(lead.id) then result[#result+1] = book end
    end
    return result
end
function Tabs.section(original, context, width, height, section, props, item)
    local B, M = parts()
    local catalog = context.menu
    if not catalog then return original(context, width, height, props, item) end
    local tab = Tabs.selected(catalog, section)
    local ctx, data = copy(context), copy(context.d)
    ctx.d = data
    local ids = Bridge.exportedIds(catalog.client)
    if section == "also" then
        local books = tab == "substack" and Tabs.articles(catalog, context.d) or Tabs.alsoBooks(context.d, ids)
        data.continue_reading = { context.d.continue_reading[1] or {} }
        for _i, b in ipairs(books) do data.continue_reading[#data.continue_reading + 1] = b end
        data.counts = copy(data.counts)
        data.counts.in_progress = tab == "books" and (context.d.reading_books_total or #books) or #books
    else
        local Store = require("bookorbit_board_store")
        local key = Store.shelfKey(props)
        data.shelves = copy(data.shelves)
        data.shelves[key] = tab == "substack" and Tabs.articles(catalog, context.d) or Tabs.booksOnly(data.shelves[key], ids)
    end
    local content = original(ctx, width, height, props, item)
    local pad, hh = M.px(12), M.lh1(13)
    local iw = width - 2 * pad
    return B.overlay(width, height, {
        { widget = content },
        { widget = B.rect(iw, hh, M.INK.white), x = pad, y = pad },
        { widget = Tabs.sectionHeader(iw, section, tab), x = pad, y = pad },
    })
end
local function eligible(kind, context)
    if kind ~= "books" and kind ~= "reading" then return false end
    local p = context and context.params or {}
    return p._substack_tab ~= nil or (not p.collectionId and not p.smartScopeId and not p.ids and not (p.q and p.q ~= ""))
end
function Tabs.localPage(catalog, params)
    local books = Tabs.articles(catalog)
    local query = tostring(params.q or ""):lower()
    if query ~= "" then
        local matched = {}; for _i, b in ipairs(books) do
            if (b.title .. " " .. b.authors[1]):lower():find(query, 1, true) then matched[#matched+1] = b end
        end; books = matched
    end
    if params.sort == "title" then table.sort(books, function(a,b) return a.title:lower() < b.title:lower() end) end
    local size = math.max(1, tonumber(params.size) or catalog:listBookPageSize(params))
    local offset = tonumber(params.offset) or ((tonumber(params.page) or 1) - 1) * size
    local items = {}; for i = offset + 1, math.min(#books, offset + size) do items[#items+1] = books[i] end
    return { items = items, total = #books, page = tonumber(params.page) or 1, size = size,
        offset = params.offset and offset or nil, hasNext = offset + size < #books, hasPrevious = offset > 0 }
end
-- Reuse the existing 44dp toolbar (32dp offline band), keeping the title,
-- content capacity and pager geometry unchanged. Filter opens all original
-- sort/status/library choices; the native List/Grid toggle remains available.
function Tabs.listControls(w, selected, view, offline, ListView)
    local B, M = parts()
    local height = M.px(offline and 32 or 43)
    local function region(widget, action, key)
        return ListView.region(widget, action, "toolbar", key)
    end
    local cells = {}
    for _i, value in ipairs({ "books", "substack" }) do
        local label, width = value == "books" and _("Books") or _("Substack"), M.px(value == "books" and 49 or 72)
        local children = { B.flex(0) }
        if value == "substack" then children[#children+1] = Tabs.logo(M.px(9)); children[#children+1] = B.space(M.px(4),1) end
        children[#children+1] = B.text(label,{s=11,b=selected==value,col=selected==value and M.INK.black or M.INK.g4})
        children[#children+1] = B.flex(0)
        local cell = B.hstack({w=width,h=height},children)
        if selected == value then cell = B.overlay(width,height,{
            {widget=cell},{widget=B.rect(width,M.px(2),M.INK.black),y=height-M.px(2)},
        }) end
        cells[#cells+1] = region(cell,{kind="substack-list-tab",tab=value},"substack-tab-"..value)
    end
    cells[#cells+1] = B.flex(0)
    if offline then
        cells[#cells+1] = B.text(_("Offline"),{s=10,col=M.INK.g4})
    end
    local local_tab = selected == "substack"
    local action = offline and {kind="reconnect"} or local_tab and {kind="substack-topics"} or {kind="sort-sheet",focus="sort"}
    local icon = offline and "refresh-cw" or local_tab and "folder-open" or "list-filter"
    cells[#cells+1] = region(B.hstack({w=M.px(38),h=height},{B.flex(0),B.icon(icon,M.px(18)),B.flex(0)}),action,"substack-filter")
    if view then cells[#cells+1] = ListView.viewToggle(view) end
    local row = B.hstack({w=w,h=height},cells)
    if offline then return row end
    return B.vstack({w=w},{row,B.rect(w,math.max(1,M.px(1)),M.INK.black)})
end
function Tabs.install(Catalog, Widgets)
    if Catalog._substack_tabs or not Catalog.listHeader or not Catalog.loadBooks or not Catalog.fetchBookPage then return false end
    Catalog._substack_tabs = true
    local B, M = parts()
    local cover = B.cover
    B.cover = function(book, w, h, opts)
        if Tabs.isArticle(book) then
            local size = math.max(1, math.floor(math.min(w * 0.55, h * 0.38)))
            local border = math.max(1, M.px(0.75))
            return B.box({ w = w, h = h, border = border, border_col = M.INK.gb, bg = M.INK.white },
                B.hstack({ w = math.max(1,w-2*border), h = math.max(1,h-2*border) }, { B.flex(0), Tabs.logo(size), B.flex(0) }))
        end
        return cover(book, w, h, opts)
    end
    local thumbnail, onDevice = Catalog.thumbnailDisplay, Catalog.isOnDevice
    if thumbnail then Catalog.thumbnailDisplay = function(self, book, ...)
        if Tabs.isArticle(book, Bridge.exportedIds(self.client)) then book._substack_article = true; return "substack:local-cover" end
        return thumbnail(self, book, ...)
    end end
    if onDevice then Catalog.isOnDevice = function(self, book, ...)
        if book and book._substack_path then return true end
        return onDevice(self, book, ...)
    end end
    local also, shelf = Widgets.W.also, Widgets.W.shelf
    if also then Widgets.W.also = function(ctx,w,h) return Tabs.section(also,ctx,w,h,"also") end end
    if shelf then Widgets.W.shelf = function(ctx,w,h,props,item)
        if props.source == "random" then return Tabs.section(shelf,ctx,w,h,"discover",props,item) end
        return shelf(ctx,w,h,props,item)
    end end
    local run = Catalog.boardRun
    Catalog.boardRun = function(self, action, ...)
        if action.kind == "substack-tab" then
            self._substack_board_tabs = self._substack_board_tabs or {}
            self._substack_board_tabs[action.section] = action.tab
            return self:updateItems(nil, true)
        elseif action.kind == "substack-list" then
            local reading = action.section == "also"
            return self:loadBooks({ sort = reading and "recently_read" or "title", readStatus = reading and "reading" or nil,
                _substack_tab = action.tab }, reading and _("In progress") or _("Discover"))
        end
        local b = action.book or (self._substack_article_map and self._substack_article_map[tonumber(action.book_id)])
        if b and b._substack_path then return Tabs.openArticle(self, b) end
        return run(self, action, ...)
    end
    local load, fetch = Catalog.loadBooks, Catalog.fetchBookPage
    Catalog.loadBooks = function(self, params, title, push)
        if params and params._substack_tab == "substack" then return self:fetchBookPage(params,title,push) end
        return load(self,params,title,push)
    end
    Catalog.fetchBookPage = function(self, params, title, push)
        if params and params._substack_tab == "substack" then
            local query = copy(params); query.page = query.page or 1
            query.size = query.size or self:listBookPageSize(query)
            return self:showBookPage(Tabs.localPage(self,query), query, title or _("Saved articles"), push ~= false)
        end
        return fetch(self,params,title,push)
    end
    -- Never prefetch local pages via the remote catalog or cache them there.
    local prefetch = Catalog.prefetchNextPage
    if prefetch then Catalog.prefetchNextPage = function(self, params, ...)
        if params and params._substack_tab == "substack" then return end
        return prefetch(self,params,...)
    end end
    local listToolbar = Catalog.listToolbar
    if listToolbar then Catalog.listToolbar = function(self, kind, context)
        local buttons = listToolbar(self,kind,context)
        if eligible(kind,context) then buttons._substack_tab = (context.params or {})._substack_tab or "books" end
        return buttons
    end end
    local offlineBand = Catalog.listOfflineBand
    if offlineBand then Catalog.listOfflineBand = function(self, context)
        local band = offlineBand(self,context)
        if eligible(self:listKind(context),context) then
            band.note = { _substack_tab = (context.params or {})._substack_tab or "books" }
            band.action = nil -- Inner tabs and reconnect own their tap regions.
        end
        return band
    end end
    local listModel = Catalog.listModel
    if listModel then Catalog.listModel = function(self, context, kind)
        local model = listModel(self,context,kind)
        if (context.params or {})._substack_tab == "substack" then
            model.select, model.rail, model.gutter = false, false, 70
            model.groupOf = function(b) return b._substack_topic or _("General") end
            model.letters, model.present, model.carried = {}, {}, nil
            if #model.entries == 0 then model.empty = { icon = "bookmark", title = _("No saved articles"), body = _("Articles opened in Substack are saved here for offline reading.") } end
        end
        return model
    end end
    local listRun = Catalog.listRun
    Catalog.listRun = function(self, action, region, hold)
        local local_tab = ((self.current_context or {}).params or {})._substack_tab == "substack"
        if local_tab and action.kind:match("^select") then return end
        if action.kind == "substack-topics" then return require("substack_bookorbit_home").showTopics(self) end
        if action.kind == "substack-list-tab" then
            if hold then return end
            return self:listReload({ params = { _substack_tab = action.tab }, page = 1 })
        end
        if action.book and action.book._substack_path then
            if hold then return require("substack_bookorbit_home").articleActions(self,action.book) end
            return Tabs.openArticle(self, action.book)
        end
        return listRun(self,action,region,hold)
    end
    local ListView = require("bookorbit_list_view")
    local toolbar, offline = ListView.toolbar, ListView.offlineBand
    ListView.toolbar = function(w, buttons, view)
        if not buttons._substack_tab then return toolbar(w,buttons,view) end
        return Tabs.listControls(w, buttons._substack_tab, view, false, ListView)
    end
    ListView.offlineBand = function(w, note)
        if type(note) ~= "table" or not note._substack_tab then return offline(w,note) end
        return Tabs.listControls(w,note._substack_tab,nil,true,ListView)
    end
    require("substack_bookorbit_covers").install(Catalog, B, Tabs)
    return true
end
return Tabs
