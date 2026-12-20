-- One adaptive cover fallback for dashboard shelves and full catalog lists.
-- Real artwork always wins; generated covers never change files or metadata.
local Covers = {}
function Covers.draw(book, w, h)
    local B, M = require("bookorbit_board_ui"), require("bookorbit_board_metrics")
    local border = math.max(1, M.px(0.5))
    local pad = math.max(1, math.floor(math.min(w, h) * 0.08))
    local iw, ih = math.max(1, w - 2*border), math.max(1, h - 2*border)
    local tw = iw - 2*pad
    local layers = {{widget=B.rect(iw,ih,M.INK.white)}}
    local spine = math.max(1, math.floor(iw * 0.07))
    layers[#layers+1] = {widget=B.rect(spine,ih,M.INK.g4)}
    if tw >= M.px(8) and ih >= M.lh1(6)+2*pad then
        local size = math.max(6, math.min(18, math.floor(tw / M.px(1) / 5)))
        local title = tostring(book and book.title or "Book")
        local fit = B.fitTitle(title,{b=true,serif=true},tw,{size,math.max(6,size-2),6},4,ih-2*pad)
        local text = B.text(title,{s=fit.s,lines=fit.lines,w=tw,b=true,serif=true,align="center",data=true})
        local th = text:getSize().h
        if th <= ih-2*pad then layers[#layers+1] = {widget=text,x=pad,y=math.floor((ih-th)/2)} end
    end
    return B.box({w=w,h=h,border=border,border_col=M.INK.gb,bg=M.INK.white},B.overlay(iw,ih,layers))
end
-- A private, manually matched artwork cache also works when the server has
-- no active media slot (e.g. an old catalog entry with a missing source file).
-- Require the account, original title and a fixed local filename to agree.
function Covers.cached(catalog, book)
    if not book or not tonumber(book.id) or tonumber(book.id) <= 0 then return end
    local client = catalog.client or {}
    local scope = tostring(client.server_url or "") .. "\n" .. tostring(client.username or "")
    if catalog._substack_cover_scope ~= scope then
        local DataStorage = require("datastorage")
        catalog._substack_cover_art = require("substack_utils").readJSON(DataStorage:getSettingsDir() .. "/bookorbit_matched_covers.json") or {}
        catalog._substack_cover_scope = scope
    end
    local data = catalog._substack_cover_art or {}
    if data.version ~= 1 or data.scope ~= scope or type(data.records) ~= "table" then return end
    local record = data.records[tostring(book.id)]
    if type(record) ~= "table" or record.title ~= book.title then return end
    local filename = record.filename
    if type(filename) ~= "string" or not (filename:match("^book%-%d+%.jpg$") or filename:match("^book%-%d+%.png$")) then return end
    local path = require("datastorage"):getDataDir() .. "/cache/bookorbit/matched-covers/" .. filename
    if require("libs/libkoreader-lfs").attributes(path,"mode") == "file" then return path end
end
function Covers.install(Catalog, B, Tabs)
    if B._substack_cover_fallback then return end
    B._substack_cover_fallback = true
    local thumbnail = Catalog.thumbnailDisplay
    if thumbnail then
        Catalog.thumbnailDisplay = function(self, book, ...)
            local path, state = thumbnail(self, book, ...)
            if path or Tabs.isArticle(book) then return path, state end
            local matched = Covers.cached(self, book)
            if matched then return matched, "ready" end
            return path, state
        end
    end
    local cover = B.cover
    B.cover = function(book,w,h,opts)
        if book and not Tabs.isArticle(book) and not (opts and opts.path) then return Covers.draw(book,w,h) end
        return cover(book,w,h,opts)
    end
    local Widgets = package.loaded["bookorbit_catalog_widgets"]
    if Widgets and Widgets.buildCoverWidget then
        local build = Widgets.buildCoverWidget
        Widgets.buildCoverWidget = function(book,w,h,path,state,opts)
            if Tabs.isArticle(book) then return B.cover(book,w,h,{}) end
            if book and not path then return Covers.draw(book,w,h) end
            return build(book,w,h,path,state,opts)
        end
    end
end
return Covers
