local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local Widget = require("ui/widget/container/widgetcontainer")
local Dispatcher = require("dispatcher")
local Network = require("ui/network/manager")
local Info = require("ui/widget/infomessage")
local Dialog = require("ui/widget/buttondialog")
local Confirm = require("ui/widget/confirmbox")
local Input = require("ui/widget/inputdialog")
local DataStorage = require("datastorage")
local FileManagerUtil = require("apps/filemanager/filemanagerutil")
local lfs = require("libs/libkoreader-lfs")
local util = require("util")
local API = require("substack_api")
local DB = require("substack_db")
local Utils = require("substack_utils")
local Native = require("substack_native")
local BookOrbit = require("substack_bookorbit")
local BookOrbitHome = require("substack_bookorbit_home")
pcall(BookOrbitHome.install)
local Topics = require("substack_topics")
local Feed = require("substack_feed")
local _ = require("gettext")
local Substack = Widget:extend({ name = "substack" })
local TITLE = _("Substack Reader")
local last = { mode = "inbox", page = 1 }
local reading = { rows = {} }
local pendingLocalCleanup
local pendingBookOrbitArticle
local function resumeBookOrbit()
    pcall(BookOrbitHome.install)
    local ok = pcall(BookOrbit.resume)
    if not ok then require("logger").warn("Substack: BookOrbit resume failed") end
end

local function message(text)
    UIManager:show(Info:new({ text = text, timeout = 4 }))
end
local function label(s)
    return (util.htmlEntitiesToUtf8(tostring(s or "")):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", ""))
end
local function postid(p)
    return Native.key(p) or ""
end
local function shortDate(s)
    local m, d = tostring(s or ""):match("^%d+%-(%d+)%-(%d+)")
    local months = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }
    return m and months[tonumber(m)] and (tonumber(d) .. " " .. months[tonumber(m)]) or ""
end

function Substack:onDispatcherRegisterActions()
    Dispatcher:registerAction(
        "substack_open",
        { category = "none", event = "SubstackOpen", title = TITLE, general = true }
    )
    Dispatcher:registerAction("substack_save_bookorbit", {
        category = "none", event = "SubstackSaveBookOrbit", title = _("Save Substack article to BookOrbit"), general = true,
    })
end
function Substack:init()
    self:onDispatcherRegisterActions()
    self.ui.menu:registerToMainMenu(self)
    -- This upgrade makes server saving manual, as requested. A later explicit
    -- opt-in remains available. Never overwrite unreadable existing settings.
    local settings_file=DataStorage:getSettingsDir() .. "/substack_settings.json"
    local settings=Utils.readJSON(settings_file)
    if settings or not lfs.attributes(settings_file) then
        settings=settings or {}
        if not settings.bookorbit_saving_v2 then
            settings.bookorbit_auto,settings.bookorbit_saving_v2=false,true
            Utils.saveJSON(settings_file,settings)
        end
    end
    UIManager:nextTick(resumeBookOrbit)
end
function Substack:addToMainMenu(items)
    local article = self.article or Native.owns(self.ui.document and self.ui.document.file)
    items.substack = {
        text = article and _("Back to Substack list") or TITLE,
        sorting_hint = "tools",
        callback = function()
            self:onSubstackMain()
        end,
    }
    if article then
        items.substack_bookorbit = {
            text = _("Save to BookOrbit"), sorting_hint = "tools",
            callback = function() self:bookOrbitOptions(self.article) end,
        }
        for _, item in ipairs({ { "previous", -1, _("Previous Substack article") }, { "next", 1, _("Next Substack article") } }) do
            local direction = item[2]
            items["substack_" .. item[1]] = {
                text = item[3], sorting_hint = "tools",
                enabled_func = function()
                    return self:adjacentRow(direction) ~= nil
                end,
                callback = function() self:moveArticle(direction) end,
            }
        end
    end
end
function Substack:onSubstackSavedArticles(topic)
    local file = DataStorage:getSettingsDir() .. "/substack_settings.json"
    local settings = Utils.readJSON(file) or {}
    settings.last_feed = { mode = "downloads", page = 1, topic = Topics.valid(topic) and topic or nil, saved_articles = true }
    if not Utils.saveJSON(file, settings) then message(_("Could not remember the saved article list.")); return true end
    if self.article then return self:returnToList() end
    self:onSubstackMain()
    if self.feed then self:downloads(self.feed, 1, topic, true) end
    return true
end
-- BookOrbit uses the original saved-article reader flow, including Back,
-- adjacent articles and the stable EPUB/annotation path.
function Substack:onSubstackBookOrbitArticle(id)
    if self.article then
        pendingBookOrbitArticle = id
        return self:onSubstackSavedArticles()
    end
    self:onSubstackSavedArticles()
    if not self.feed then return true end
    for _, row in ipairs(self.feed.rows or {}) do
        if row.post and tostring(row.post.id) == tostring(id) then
            self:openPost(self.feed, row)
            return true
        end
    end
    return true
end
function Substack:onSubstackClearLocal(plan,serverPlan)
    -- A hidden FileManager may still be in the window stack beneath ReaderUI.
    -- Only the visible owner handles this event, so it cannot unlink an EPUB
    -- before the active reader has flushed its annotations and closed.
    local top=UIManager.getTopmostVisibleWidget and UIManager:getTopmostVisibleWidget()
    if top and top~=self.ui and top~=self.feed then return end
    if self.article and (not plan.path or plan.path==self.article) then
        pendingLocalCleanup={plan=plan,serverPlan=serverPlan}
        return self:returnToList()
    end
    local count,err=BookOrbitHome.executeLocalRemoval(plan,serverPlan)
    if self.feed then self:downloads(self.feed,1,self.feed.topic,self.feed.saved_articles) end
    if count then message(tostring(count).._(" local article(s) cleared. Highlights and notes kept.")
        ..(serverPlan and _(" BookOrbit cleanup is queued; check Cleanup status.") or ""))
    else message(err or _("Could not clear local articles.")) end
    return true
end
function Substack:onSubstackResume()
    if not self.ui.document then
        if pendingLocalCleanup then
            local job=pendingLocalCleanup;pendingLocalCleanup=nil
            self:onSubstackSavedArticles()
            return self:onSubstackClearLocal(job.plan,job.serverPlan)
        end
        if pendingBookOrbitArticle then
            local id = pendingBookOrbitArticle; pendingBookOrbitArticle = nil
            return self:onSubstackBookOrbitArticle(id)
        end
        self:onSubstackMain()
        return true
    end
end
function Substack:onSubstackOpen()
    self:onSubstackMain()
end
function Substack:save()
    if not Utils.saveJSON(self.settings_file, self.settings) then
        message(_("Could not save Substack settings."))
    end
end

-- Don't touch account data during ordinary book opens. Re-read the session
-- file at every launch of the feed and keep it out of the preferences.
function Substack:connect()
    local dir = DataStorage:getSettingsDir()
    self.settings_file = dir .. "/substack_settings.json"
    local settings = Utils.readJSON(self.settings_file)
    self.settings = type(settings) == "table" and settings or {}
    if type(self.settings.favourites) ~= "table" then
        self.settings.favourites = {}
    end
    self.settings.post_limit =
        math.min(100, math.max(1, math.floor(tonumber(self.settings.post_limit) or 20)))
    if self.settings.cookie ~= nil then
        self.settings.cookie = nil
        self:save()
    end
    local saved = self.settings.last_feed
    if type(saved) == "table" and ({ inbox = true, saved = true, following = true, downloads = true })[saved.mode] then
        last = { mode = saved.mode, page = math.max(1, math.floor(tonumber(saved.page) or 1)) }
        if type(saved.pub) == "table" and type(saved.pub.subdomain) == "string"
            and saved.pub.subdomain:match("^[%w%-]+$") then
            last.pub = saved.pub
        end
        last.followPage = tonumber(saved.followPage)
        last.topic = Topics.valid(saved.topic) and saved.topic or nil
        last.saved_articles = saved.saved_articles == true
    end
    self.api = API:new(Utils.read_txt(dir .. "/substack_cookie.txt"))
    self.db = DB:new(dir .. "/substack_cache.sqlite3")
    self.cache = {
        inbox = dir .. "/substack_inbox_cache.json",
        saved = dir .. "/substack_saved_cache.json",
        following = dir .. "/substack_subscriptions_cache.json",
    }
    self.pubdir = dir .. "/substack_pub_posts_cache"
    if not lfs.attributes(self.pubdir) then
        assert(lfs.mkdir(self.pubdir))
    end
end
function Substack:online()
    return self.api:hasSession() and not self.settings.debug_offline and Network:isConnected()
end

-- DocSettingsLoad runs after ReaderUI creates all plugins and before any
-- ReaderReady handler can register a book. ReaderUI creates a fresh statistics
-- instance per document. Only override that instance, never its shared settings.
local function skipArticleStats() end

function Substack:onDocSettingsLoad(_, document)
    local stats = self.ui.statistics
    if not document or not stats or stats.document ~= document or not Native.owns(document.file) then
        return
    end
    local settings = Utils.readJSON(DataStorage:getSettingsDir() .. "/substack_settings.json")
    if type(settings) == "table" and settings.exclude_from_statistics == false then
        return
    end

    -- Keep the same inactive state as a non-tracked document. The second
    -- guard covers KOReader recreating its statistics database mid-session.
    stats.onReaderReady = skipArticleStats
    stats.initData = skipArticleStats
end

-- Scope navigation to this ReaderUI instance. Closing/switching a document
-- always goes through KOReader so highlights and reading position flush first.
function Substack:onReaderReady()
    local ui = self.ui
    local path = ui.document and ui.document.file
    if not Native.owns(path) then return end
    self.article = path
    UIManager:nextTick(function()
        local settings = Utils.readJSON(DataStorage:getSettingsDir() .. "/substack_settings.json") or {}
        if settings.bookorbit_saving_v2 and settings.bookorbit_auto == true then pcall(BookOrbit.enqueue, path, nil, false) end
    end)
    local original = ui.showFileManager
    ui.showFileManager = function(reader, file, ...)
        if file ~= nil and file ~= path then
            return original(reader, file, ...)
        end
        reader:setLastDirForFileBrowser(FileManagerUtil.getHomeFolder())
        local result = original(reader, nil, ...)
        -- FileManager has its own fresh plugin instance. Never show a feed
        -- owned by a ReaderUI that has already been torn down.
        UIManager:nextTick(function()
            UIManager:broadcastEvent(Event:new("SubstackResume"))
        end)
        return result
    end
    if ui.back then
        ui.back.onBack = function() return self:returnToList() end
    end
end

function Substack:returnToList()
    if self.returning then return true end
    self.returning = true
    local ui, path = self.ui, self.article
    if ui.menu.onTapCloseMenu then ui.menu:onTapCloseMenu() end
    UIManager:nextTick(function()
        ui:onClose()
        ui:showFileManager(path)
    end)
    return true
end

function Substack:adjacentRow(direction)
    if not reading.index then return end
    return reading.rows[reading.index + direction]
end

function Substack:moveArticle(direction)
    local row = self:adjacentRow(direction)
    if not row then return end
    if not pcall(self.connect, self) then
        message(_("Cannot open Substack storage."))
        return
    end
    local path, err = self:busy({}, _("Opening article…"), function() return self:prepare(row) end)
    if not path then
        message(err or _("Unable to open article."))
        return
    end
    reading.index = reading.index + direction
    if self.ui.menu.onTapCloseMenu then self.ui.menu:onTapCloseMenu() end
    UIManager:nextTick(function()
        FileManagerUtil.openFile(self.ui, path, nil, true)
    end)
end

function Substack:onNetworkConnected() resumeBookOrbit() end
function Substack:onSuspend() BookOrbit.cleanupSuspend() end
function Substack:onResume() BookOrbit.cleanupWake();resumeBookOrbit() end

function Substack:onSubstackSaveBookOrbit()
    if not self.article then message(_("Open a Substack article first.")); return end
    self:saveToBookOrbit(self.article)
end
function Substack:saveToBookOrbit(path, category)
    local ok, item, err = pcall(BookOrbit.enqueue, path, category, true)
    if not ok then message(_("Could not queue this article. Check Kindle Fetch BookOrbit settings.")); return end
    message(item and (item.state == "saved" and _("Saved in BookOrbit · ") .. item.category
        or _("Queued for BookOrbit · ") .. item.category) or err or _("Could not save to BookOrbit."))
end
function Substack:bookOrbitOptions(path)
    local file = DataStorage:getSettingsDir() .. "/substack_settings.json"
    local settings = Utils.readJSON(file) or {}
    local dialog
    local function action(text, fn)
        return { { text = text, callback = function() UIManager:close(dialog); fn() end } }
    end
    local buttons = {}
    if path then
        buttons[#buttons + 1] = action(_("Save to BookOrbit · ") .. BookOrbit.category(path), function()
            self:saveToBookOrbit(path)
        end)
        buttons[#buttons + 1] = action(_("Choose BookOrbit category"), function()
            local chooser
            local choices = {}
            for _, name in ipairs(Topics.list()) do
                local category = name
                choices[#choices + 1] = { { text = category, callback = function()
                    UIManager:close(chooser)
                    self:saveToBookOrbit(path, category)
                end } }
            end
            choices[#choices + 1] = { { text = _("Cancel"), callback = function() UIManager:close(chooser) end } }
            chooser = Dialog:new({ modal = true, title = _("BookOrbit category"), buttons = choices })
            UIManager:show(chooser)
        end)
        buttons[#buttons + 1] = action(_("Transfer status"), function()
            local item, err = BookOrbit.status(path)
            message(item and (item.state .. " · " .. item.category .. (item.error and "\n" .. item.error or ""))
                or err or _("This article has not been sent to BookOrbit."))
        end)
    end
    if path then
        buttons[#buttons+1]=action(_("Remove this article…"),function() BookOrbitHome.removalOptions(path,nil,self) end)
    end
    buttons[#buttons+1]=action(_("Clear saved Substack articles…"),function() BookOrbitHome.removalOptions(nil,nil,self) end)
    buttons[#buttons+1]=action(_("Cleanup status"),BookOrbitHome.cleanupStatus)
    buttons[#buttons+1]=action(_("Retry BookOrbit cleanup"),function()
        local ok,err=BookOrbit.retryRemoval();message(ok and _("Cleanup resumed. Check Transfer status for any errors.") or err)
    end)
    buttons[#buttons + 1] = action(_("Save automatically on open") .. " · " .. (settings.bookorbit_auto == true and _("On") or _("Off")), function()
        settings.bookorbit_auto = settings.bookorbit_auto ~= true
        settings.bookorbit_saving_v2 = true
        if not Utils.saveJSON(file, settings) then message(_("Could not save Substack settings.")) end
        if self.settings then self.settings.bookorbit_auto = settings.bookorbit_auto end
    end)
    buttons[#buttons + 1] = action(_("About BookOrbit saving"), function()
        message(_("Uses Kindle Fetch's configured BookOrbit account and library. Only explicit Save to BookOrbit sends a new article by default. Server removal keeps local copies and highlights and stops queued re-uploads. Categories use local keywords; choose a category to override. Manage uploads and sign-in in Kindle Fetch settings."))
    end)
    buttons[#buttons + 1] = action(_("Close"), function() end)
    dialog = Dialog:new({ modal = true, title = _("Substack → BookOrbit"), buttons = buttons })
    UIManager:show(dialog)
end

function Substack:rememberFeed(feed)
    last = { mode = feed.mode, pub = feed.pub, page = feed.page, followPage = feed.followPage,
        topic = feed.topic, saved_articles = feed.saved_articles }
    if self.settings then
        self.settings.last_feed = last
        self:save()
    end
end

function Substack:onPreserveCurrentSession()
    self.reloading = true
end
function Substack:onCloseDocument()
    -- EPUBs and KOReader sidecars are permanent until explicitly removed.
end
function Substack:onCloseWidget()
    if self.feed and not self.feed.closed then UIManager:close(self.feed) end
    self.api = nil
end
function Substack:onSubstackMain()
    if self.article then return self:returnToList() end
    if self.feed and not self.feed.closed then
        return
    end
    local current = self.ui.document and self.ui.document.file
    if not pcall(self.connect, self) then
        message(_("Cannot open Substack storage. Check free space and the settings folder."))
        return
    end
    pcall(Native.sweep, current)
    local feed = Feed:new({ owner = self })
    self.feed = feed
    feed.followPage = last.followPage
    UIManager:show(feed)
    self:loadFeed(feed, last.mode, last.pub, false, last.page, true)
end

function Substack:busy(feed, title, fn)
    if feed.busy or feed.closed then
        return
    end
    feed.busy = true
    local info = Info:new({ text = title })
    UIManager:show(info)
    UIManager:forceRePaint()
    local ok, result, err = pcall(fn)
    UIManager:close(info)
    feed.busy = false
    if not ok then
        require("logger").warn("Substack: operation failed")
        return nil, _("Could not prepare this item. Try refreshing the feed.")
    end
    return result, err
end

function Substack:buildRows(mode, pub, data)
    local rows = {}
    if mode == "following" and not pub then
        local subs = data.publications or data.subscriptions or data.follows or data
        local seen = {}
        for _, entry in pairs(subs) do
            if type(entry) == "table" then
                local item = entry.publication or entry
                if type(item) == "table" and item.name then
                    local pid = tostring(item.id or item.subdomain or item.name)
                    if not seen[pid] then
                        rows[#rows + 1] = {
                            pub = item,
                            title = label(item.name),
                            fav = self.settings.favourites[pid] == true,
                        }
                        seen[pid] = true
                    end
                end
            end
        end
        table.sort(rows, function(a, b)
            if a.fav ~= b.fav then
                return a.fav
            end
            return a.title:lower() < b.title:lower()
        end)
        return rows
    end
    local cached = {}
    for _, post in ipairs(self.db:list()) do
        cached[post.id] = true
    end
    local pubs, dates = {}, {}
    for _, v in ipairs(data.publications or {}) do
        pubs[tostring(v.id)] = v
    end
    for _, v in ipairs(data.inboxItems or {}) do
        local id = v.post_id or (v.content_key or ""):match("post:(%d+)")
        if id then
            dates[tostring(id)] = v.saved_at or v.inbox_date or v.content_date
        end
    end
    local posts = data.posts or data
    for _, entry in ipairs(posts) do
        local p = entry.post or entry
        local id = postid(p)
        local publication = pub
            or pubs[tostring(p.publication_id or entry.publication_id)]
            or entry.publication
            or {}
        if id ~= "" then
            rows[#rows + 1] = {
                post = entry,
                title = label(p.title or _("Untitled")),
                publication = label(publication.name or Utils.get_pub_name(entry)),
                subdomain = publication.subdomain,
                date = shortDate(p.post_date or dates[id]),
                sort = tostring(dates[id] or p.post_date or ""),
                cached = cached[id],
            }
        end
    end
    table.sort(rows, function(a, b)
        return a.sort > b.sort
    end)
    while #rows > self.settings.post_limit do
        table.remove(rows)
    end
    return rows
end

local function requestError(err)
    if err == 401 or err == "session" then
        return _("Check substack_cookie.txt and reopen Substack.")
    end
    if err == 403 or err == "content" then
        return _("Check access to this post and your sign-in.")
    end
    if err == 429 then
        return _("Too many requests. Try again later.")
    end
    if err == "size" then
        return _("Response too large. Try a smaller post limit.")
    end
    if err == "connection" then
        return _("Check Wi-Fi, the device clock and KOReader updates.")
    end
    if err == "proxy" then
        return _("HTTP proxies are unsupported.")
    end
    return _("Could not load this item. Check sign-in or try again later.")
end

function Substack:downloads(feed, page, topic, saved_articles)
    feed.offerSample = false
    feed.topic, feed.saved_articles = Topics.valid(topic) and topic or nil, saved_articles == true
    feed.rows, feed.pub, feed.mode, feed.page = {}, nil, "downloads", page or 1
    feed.status, feed.empty, feed.hint =
        _("On this device"), _("No downloads yet"), _("Articles you open or save stay here for offline reading.")
    local ok, list = pcall(BookOrbit.library)
    if not ok then
        feed.empty, feed.hint = _("Cannot read downloads."), _("Check the offline cache.")
    else
        for _, item in ipairs(list) do
            if not feed.topic or item.category == feed.topic then
                feed.rows[#feed.rows + 1] = {
                    post = { id = item.id, title = item.title, download_key = item.id },
                    title = label(item.title),
                    publication = label(item.publication),
                    subdomain = item.subdomain,
                    cached = true,
                    date = item.time and os.date("%d %b", tonumber(item.time)) or "",
                }
            end
        end
    end
    feed:refresh()
end

-- List endpoints can also return article bodies and account metadata. Persist
-- only the fields used for listing posts, sorting and opening an article.
local function compact(data, following)
    local function publication(v)
        if type(v) == "table" then
            return { id = v.id, name = v.name, subdomain = v.subdomain }
        end
    end
    local result = { publications = {} }
    local pubs = data.publications or (following and (data.subscriptions or data.follows or data)) or {}
    for _, v in pairs(pubs) do
        if type(v) == "table" then
            result.publications[#result.publications + 1] = publication(v.publication or v)
        end
    end
    if following then
        return result
    end
    result.posts = {}
    result.inboxItems = {}
    for _, v in ipairs(data.inboxItems or {}) do
        result.inboxItems[#result.inboxItems + 1] = {
            post_id = v.post_id,
            content_key = v.content_key,
            saved_at = v.saved_at,
            inbox_date = v.inbox_date,
            content_date = v.content_date,
        }
    end
    for _, entry in ipairs(data.posts or data) do
        local v = entry.post or entry
        result.posts[#result.posts + 1] = {
            id = v.id,
            slug = v.slug,
            publication_id = v.publication_id or entry.publication_id,
            title = v.title,
            subtitle = v.subtitle,
            publication = publication(entry.publication or v.publication),
            post_date = v.post_date,
            canonical_url = v.canonical_url or v.url,
            language = v.language,
        }
    end
    return result
end

function Substack:loadFeed(feed, mode, pub, force, page, opening)
    if feed.closed then
        return
    end
    if mode == "downloads" then
        local state = opening and last or (page and feed or {})
        return self:downloads(feed, page, state.topic, state.saved_articles)
    end
    feed.topic, feed.saved_articles = nil, false
    local failure
    local file = self.cache[mode]
    if pub then
        if not tostring(pub.subdomain or ""):match("^[%w%-]+$") then
            message(_("This publication has no Substack address."))
            return
        end
        file = self.pubdir .. "/" .. pub.subdomain .. ".json"
    end
    local data = Utils.readJSON(file)
    local online = self:online()
    local modified = lfs.attributes(file, "modification")
    local stale = not modified or os.time() - modified > 1800
    if online and (force or type(data) ~= "table" or (stale and (opening or not page))) then
        local fresh, err = self:busy(feed, _("Updating Substack…"), function()
            local limit = self.settings.post_limit
            if pub then
                return self.api:getPublicationPosts(pub.subdomain, limit)
            end
            if mode == "inbox" then
                return self.api:getInbox(limit)
            end
            if mode == "saved" then
                return self.api:getSaved(limit)
            end
            return self.api:getSubscriptions()
        end)
        if
            type(fresh) == "table"
            and not fresh.errors
            and (
                fresh.posts
                or fresh.publications
                or fresh.follows
                or fresh.subscriptions
                or #fresh > 0
                or not next(fresh)
            )
        then
            local ok, reduced = pcall(compact, fresh, mode == "following" and not pub)
            if ok then
                data = reduced
            end
            if not ok then
                failure = requestError("format")
            elseif not Utils.saveJSON(file, data) then
                message(_("Could not save this list for offline use."))
            end
        else
            failure = requestError(err)
            if data then
                message(_("Showing cached results.") .. " " .. failure)
            end
        end
    elseif force then
        message(
            self.api:hasSession() and _("Connect to Wi-Fi and turn off offline mode to refresh.")
                or requestError("session")
        )
    end
    feed.mode, feed.pub, feed.page = mode, pub, page or 1
    feed.rows = {}
    feed.empty, feed.hint, feed.offerSample = nil, nil, false
    if type(data) == "table" then
        local ok, rows = pcall(self.buildRows, self, mode, pub, data)
        if ok then
            feed.rows = rows
        else
            feed.empty = _("Could not read this list.")
        end
    elseif not self.api:hasSession() then
        feed.empty = _("Connect your Substack account")
        feed.hint = _("See the README for account setup.")
        feed.offerSample = true
    else
        feed.empty = online and _("Could not load posts.") or _("No offline list yet.")
        feed.hint = failure
            or online and _("Check your sign-in, then tap refresh.")
            or _("Connect to Wi-Fi and tap refresh.")
    end
    local ts = lfs.attributes(file, "modification")
    feed.status = not self.api:hasSession() and _("No session")
        or not online and _("Offline")
        or ts and os.date("%d %b   %H:%M", ts)
        or ""
    feed:refresh()
end
function Substack:toggleFavourite(pub, feed)
    local id = tostring(pub.id or pub.subdomain or pub.name)
    self.settings.favourites[id] = not self.settings.favourites[id] or nil
    self:save()
    self:loadFeed(feed, "following")
end
function Substack:options(feed)
    local dialog
    local function option(text, fn)
        return {
            {
                text = text,
                callback = function()
                    UIManager:close(dialog)
                    fn()
                end,
            },
        }
    end
    local function reload()
        self:loadFeed(feed, feed.mode, feed.pub, false, feed.page)
    end
    local function toggle(key, text, default)
        local enabled = self.settings[key]
        if enabled == nil then
            enabled = default
        end
        return option(text .. "  ·  " .. (enabled and _("On") or _("Off")), function()
            self.settings[key] = not enabled
            self:save()
        end)
    end
    -- The feed is modal. KOReader stacks ordinary dialogs underneath it.
    dialog = Dialog:new({
        modal = true,
        title = "Substack",
        buttons = {
            option(_("Local library"), function()
                self:downloads(feed)
            end),
            option(_("BookOrbit"), function() self:bookOrbitOptions() end),
            option(_("Clear saved articles…"),function() BookOrbitHome.removalOptions(nil,nil,self) end),
            option(_("Articles are saved automatically"), function()
                message(_("Every article you open is saved in Local library, with its highlights and reading position."))
            end),
            toggle("show_images", _("Download images"), true),
            toggle("exclude_from_statistics", _("Exclude from statistics"), true),
            option(
                self.settings.debug_offline and _("Offline mode  ·  On") or _("Offline mode  ·  Off"),
                function()
                    self.settings.debug_offline = not self.settings.debug_offline
                    self:save()
                    reload()
                end
            ),
            option(_("Post limit") .. "  ·  " .. self.settings.post_limit, function()
                local input
                input = Input:new({
                    modal = true,
                    title = _("Post limit (1–100)"),
                    input = tostring(self.settings.post_limit),
                    text_type = "number",
                    buttons = {
                        {
                            {
                                text = _("Cancel"),
                                callback = function()
                                    UIManager:close(input)
                                end,
                            },
                            {
                                text = _("Save"),
                                is_enter_default = true,
                                callback = function()
                                    local n = tonumber(input:getInputValue())
                                    if not n or n < 1 or n > 100 or n ~= math.floor(n) then
                                        message(_("Choose 1–100."))
                                        return
                                    end
                                    self.settings.post_limit = n
                                    UIManager:close(input)
                                    self:save()
                                    self:loadFeed(feed, feed.mode, feed.pub, true)
                                end,
                            },
                        },
                    },
                })
                UIManager:show(input)
                input:onShowKeyboard()
            end),
            option(_("Clear offline cache"), function()
                UIManager:show(Confirm:new({
                    modal = true,
                    text = _(
                        "Remove all locally saved Substack articles and lists? KOReader highlights and notes are kept, but articles must be downloaded again to read them."
                    ),
                    ok_text = _("Clear"),
                    ok_callback = function()
                        if self.article then message(_("Close the open article before clearing cached lists, or use Clear saved articles."));return end
                        local paths={};for _,item in ipairs(self.db:list()) do paths[#paths+1]=Native.path({id=item.id,download_key=item.id}) end
                        local stopped,why=BookOrbit.cancelLocalUploads(paths)
                        if not stopped then message(why);return end
                        local ok = pcall(function()
                            for _, item in ipairs(self.db:list()) do
                                Native.remove(Native.path({ id = item.id, download_key = item.id }))
                            end
                            self.db:clearCache()
                            local function remove(path)
                                if lfs.attributes(path, "mode") == "file" then
                                    assert(os.remove(path))
                                end
                            end
                            for _, file in pairs(self.cache) do
                                remove(file)
                                remove(file .. ".part")
                            end
                            for file in lfs.dir(self.pubdir) do
                                if file:match("^[%w%-]+%.json$") or file:match("^[%w%-]+%.json%.part$") then
                                    remove(self.pubdir .. "/" .. file)
                                end
                            end
                        end)
                        if not ok then
                            message(_("Could not clear all downloads. Check free space."))
                            return
                        end
                        feed.rows, feed.status, feed.empty, feed.hint =
                            {}, "", _("Offline cache cleared."), _("Tap refresh to fetch a new list.")
                        feed:refresh()
                    end,
                }))
            end),
            option(_("Open sample article"), function()
                self:openPost(feed, { sample = true, cached = true })
            end),
            option(_("Close"), function() end),
        },
    })
    UIManager:show(dialog)
end

function Substack:articleActions(feed, row)
    local dialog
    local function action(text, fn)
        return { { text = text, callback = function() UIManager:close(dialog); fn() end } }
    end
    local buttons = {
        action(_("Read article"), function() self:openPost(feed, row) end),
        action(_("Save for offline reading"), function()
            local path, err = self:busy(feed, _("Saving article…"), function() return self:prepare(row) end)
            feed:refresh()
            message(path and _("Saved to Local library.") or err or _("Could not save article."))
        end),
    }
    buttons[#buttons + 1] = action(_("Save to BookOrbit"), function()
        local path, err = self:busy(feed, _("Saving article…"), function() return self:prepare(row) end)
        if path then self:saveToBookOrbit(path) else message(err or _("Could not save article.")) end
        feed:refresh()
    end)
    if row.post then
        buttons[#buttons+1]=action(_("Removal options…"),function()
            BookOrbitHome.removalOptions(Native.path(row.post),nil,self)
        end)
    end
    if row.cached then
        buttons[#buttons + 1] = action(_("Remove local copy"), function() self:forget(feed, row) end)
    end
    buttons[#buttons + 1] = action(_("Cancel"), function() end)
    dialog = Dialog:new({ modal = true, title = row.title, buttons = buttons })
    UIManager:show(dialog)
end

function Substack:forget(feed,row)
    if not row.cached then message(_("Open this post first to download it."));return end
    BookOrbitHome.confirmLocalRemoval(Native.path(row.post),nil,false,self)
end

local function sample()
    return Native.create({ slug = "sample", publication_id = "local" }, {
        title = "A walk before breakfast",
        publication = "Substack Reader  ·  Sample",
        metadata = { subtitle = "A short tour of native reading, available without Wi-Fi." },
        html_content = [[
            <p>At six, even the bakery was quiet. One light burned over the counter and a blackbird was practising the first three notes of a song.</p>
            <p>By the canal I had found a bench, a warm loaf and ten minutes to read.</p>
            <h2>Make this page yours</h2>
            <p>Tap the bottom of the page to change the type size or spacing. Hold a word for the dictionary, or drag to highlight a line.</p>
            <h2>Back to your inbox</h2>
            <p>Use Back or the file browser button to return to your Substack list. Your reading position and highlights stay with this article.</p>
        ]],
    }, {})
end

function Substack:download(row, p, id)
    if not self.api:hasSession() then
        return nil, requestError("session")
    end
    if not self:online() then
        return nil, _("Connect to Wi-Fi and turn off offline mode first.")
    end
    local full, err = self.api:getPostByUrl(p.canonical_url or p.url, p.id, row.subdomain, p.slug)
    if not full then
        return nil, requestError(err)
    end
    local fp = full.post or full
    local html = fp.body_html or ""
    if html == "" then
        return nil, requestError("content")
    end
    local pictures, total, attempts = {}, 0, 0
    html = html:gsub("<img%s[^>]*>", function(tag)
        if self.settings.show_images == false or attempts >= 12 or total >= 6 * 1024 * 1024 then
            return ""
        end
        local url = tag:match('%ssrc%s*=%s*"([^"]+)"') or tag:match("%ssrc%s*=%s*'([^']+)'")
        if not url or not url:match("^https://") then
            return ""
        end
        url = util.htmlEntitiesToUtf8(url):gsub("f_auto", "f_jpg"):gsub("f_webp", "f_jpg")
        attempts = attempts + 1
        local ok, bytes = pcall(self.api.downloadData, self.api, url)
        if not ok or type(bytes) ~= "string" or total + #bytes > 6 * 1024 * 1024 then
            return ""
        end
        local ext = Native.imageType(bytes)
        if not ext then
            return ""
        end
        total = total + #bytes
        local hash = id:gsub("[^%w%-]", "") .. "_" .. (#pictures + 1)
        pictures[#pictures + 1] = { url_hash = hash, data = bytes, extension = ext }
        return '<img src="images/' .. hash .. "." .. ext .. '" />'
    end)
    local record = {
        id = id,
        title = fp.title or row.title,
        publication = row.publication,
        subdomain = row.subdomain or "",
        html_content = html,
        metadata = {
            post_date = fp.post_date or p.post_date,
            canonical_url = fp.canonical_url or p.canonical_url,
            publishedBylines = fp.publishedBylines,
            subtitle = fp.subtitle or p.subtitle,
            language = fp.language or p.language,
        },
    }
    return record, pictures
end

function Substack:prepare(row)
    if row.sample then
        return sample()
    end
    local p = row.post.post or row.post
    local id = postid(p)
    local existing = Native.path(row.post)
    if lfs.attributes(existing, "mode") == "file" then
        row.cached = true
        return existing
    end
    local record = self.db:getPost(id)
    if
        record
        and (
            (record.html_content or ""):find("(No content found.)", 1, true)
            or (record.html_content or ""):find("(Post is paywalled. Check cookie.)", 1, true)
        )
    then
        record = nil
    end
    if record then
        row.cached = true
        return Native.create(row.post, record, self.db:getImagesForPost(id))
    end
    local fresh, pictures = self:download(row, p, id)
    if not fresh then
        return nil, pictures
    end
    -- Save source and images before generating the stable EPUB. A failed EPUB
    -- write can be retried offline without losing the downloaded article.
    self.db:savePost(fresh, pictures)
    local path = Native.create(row.post, fresh, pictures)
    row.cached = true
    return path
end
function Substack:openPost(feed, row)
    local path, err = self:busy(
        feed,
        row.cached and _("Opening article…") or _("Downloading article…"),
        function()
            return self:prepare(row)
        end
    )
    if not path then
        message(err or _("Unable to open article."))
        return
    end
    self:rememberFeed(feed)
    reading = { rows = {} }
    for _, candidate in ipairs(feed.rows) do
        if candidate.post then
            reading.rows[#reading.rows + 1] = candidate
            if candidate == row then reading.index = #reading.rows end
        end
    end
    UIManager:close(feed)
    UIManager:nextTick(function()
        FileManagerUtil.openFile(self.ui, path, nil, true)
    end)
end
return Substack
