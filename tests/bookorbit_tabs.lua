local Tabs = require("substack_bookorbit_tabs")
local Bridge = require("substack_bookorbit")
local Home = require("substack_bookorbit_home")
local old_library, old_ids = Bridge.library, Bridge.exportedIds
Bridge.library = function()
    local articles = {}
    for i=1,5 do articles[i] = { id = tostring(9000+i), book_id = 700+i, title = "Article "..i,
        publication = "Letters", path = root.."/substack_native/post-"..(9000+i)..".epub", category = i<3 and "Technology" or "General" } end
    return articles
end
Bridge.exportedIds = function() return { [701]=true,[702]=true,[703]=true,[704]=true,[705]=true }, {701,702,703,704,705} end
local saved = {}
local function put(name,value) saved[name] = {package.loaded[name]}; package.loaded[name]=value end
local function node(w,h,fields)
    local n = fields or {}; n.w,n.h=w,h; n.getSize=function(self) return {w=self.w,h=self.h} end; return n
end
local B = {
    rect=function(w,h) return node(w,h) end,
    text=function(str,opts) return node(opts.w or #str*opts.s/2,opts.s,{text=str}) end,
    hstack=function(o,kids) return node(o.w or 1,o.h or 1,{children=kids}) end,
    vstack=function(o,kids) return node(o.w or 1,44,{children=kids}) end,
    space=function(w,h) return node(w,h) end,
    icon=function(name,size) return node(size,size) end,
    flex=function() return node(0,0) end,
    hit=function(child,action) child.action=action; return child end,
    overlay=function(w,h,layers) return node(w,h,{layers=layers}) end,
    box=function(o,child) return node(o.w,o.h,{child=child,branded=true}) end,
    cover=function(book,w,h) return node(w,h,{regular=true}) end,
    fitTitle=function() return {s=8,lines=2} end,
}
put("bookorbit_board_ui",B)
put("bookorbit_board_metrics",{px=function(x) return math.ceil(x) end,lh1=function() return 18 end,INK={black=0,white=255,gb=180,g4=64}})
put("bookorbit_board_store",{shelfKey=function(p) return p.source end})
local LV = {viewToggle=function() return node(66,32) end,toolbar=function() return node(300,44) end,offlineBand=function() return node(300,32) end,header=function(w) return node(w,64) end, region=function(child,action) child.action=action;return child end}
put("bookorbit_list_view",LV)
put("bookorbit_catalog_widgets",{buildCoverWidget=function(book,w,h,path) return node(w,h,{art=path}) end})
local captures, network, local_shows = {},0,0
local Catalog = {
    listHeader=function() return {title="In progress",sub="5 books"} end,
    listToolbar=function() return {{label="Sort"}} end,
    listRun=function(self,a) self.delegated=a.kind end,
    listModel=function(self,ctx) return {entries=ctx.books or {}} end,
    listBookPageSize=function() return 2 end,
    loadBooks=function(self,p,title,push) network=network+1; self.remote=p end,
    fetchBookPage=function() error("Local article fetch must never use the server") end,
    showBookPage=function(self,body,p,title,push)
        local_shows=local_shows+1; self.body=body; self.current_context={kind="books",params=p,books=body.items,title=title}
        self:prefetchNextPage(p,2)
    end,
    prefetchNextPage=function() error("Local article pages must never be remotely prefetched") end,
    listReload=function(self,opts)
        local p={};for k,v in pairs(self.current_context.params) do p[k]=v end
        for k,v in pairs(opts.params or {}) do p[k]=v end
        p.page=opts.page or 1;p.size=nil;return self:loadBooks(p,self.current_context.title,false)
    end,
    boardRun=function(self,a) self.delegated=a.kind end,
    updateItems=function(self) self.redraw=(self.redraw or 0)+1 end,
    thumbnailDisplay=function() return "regular-cover.png" end,
    isOnDevice=function() return false end,
    close_callback=function() captures.closed=true end,
}
local widgets={W={also=function(ctx,w,h) captures.also=ctx.d;return node(w,h) end,
    shelf=function(ctx,w,h) captures.discover=ctx.d;return node(w,h) end}}
assert(Tabs.install(Catalog,widgets))
local wrapper=Catalog.loadBooks;assert(not Tabs.install(Catalog,widgets) and Catalog.loadBooks==wrapper)
local cat=setmetatable({client={},current_context={params={sort="recently_read",readStatus="reading"}}},{__index=Catalog})
local data={continue_reading={{id=701,title="Article lead"},{id=10,title="Book A"},{id=702,title="Article 2"},{id=11,title="Book B"}},counts={in_progress=4},shelves={random={{id=701},{id=10}}}}
Tabs.mark(data,cat.client)
assert(data.continue_reading[1]._substack_article and data.continue_reading[1]._substack_id=="9001")
assert(not data.continue_reading[2]._substack_article)
assert(B.cover(data.continue_reading[1],60,90).branded and B.cover(data.continue_reading[2],60,90,{path="real-cover.jpg"}).regular)
assert(cat:thumbnailDisplay(data.continue_reading[1])=="substack:local-cover")
local coverWidgets=package.loaded["bookorbit_catalog_widgets"]
assert(coverWidgets.buildCoverWidget(data.continue_reading[1],60,90,"substack:local-cover").branded,"Article rows must render the logo, not an invalid image path")
assert(coverWidgets.buildCoverWidget(data.continue_reading[2],60,90,"real.jpg").art=="real.jpg","Catalog must retain real cover art")
assert(coverWidgets.buildCoverWidget(data.continue_reading[2],60,90,nil,"missing",{always_quiet=true}).child,"Missing covers must stay identifiable even in quiet list rows")
assert(Tabs.selected(cat,"also")=="books")
widgets.W.also({d=data,menu=cat},300,180)
assert(#captures.also.continue_reading==3 and captures.also.continue_reading[2].id==10 and captures.also.continue_reading[3].id==11)
assert(#data.continue_reading==4,"Rendering a tab must not mutate the hero's reading list")
-- Regression: recent Substack reads can occupy every slot in the server's
-- five-item hero preview. Books farther down must still fill Also reading.
local saturated={continue_reading={{id=701},{id=702},{id=703},{id=704},{id=705}},
    reading_books={{id=20,title="Earlier book A"},{id=21,title="Earlier book B"}},
    reading_books_total=2,counts={in_progress=7},shelves={}}
widgets.W.also({d=saturated,menu=cat},300,180)
assert(#captures.also.continue_reading==3 and captures.also.continue_reading[2].id==20,
    "Books must be refilled beyond the five-item mixed Continue Reading preview")
assert(#saturated.continue_reading==5 and saturated.continue_reading[1].id==701,
    "Filling Also reading must preserve the hero's actual most-recent article")
cat:boardRun({kind="substack-tab",section="also",tab="substack"})
assert(cat.redraw==1 and Tabs.selected(cat,"also")=="substack")
widgets.W.also({d=data,menu=cat},300,180)
assert(#captures.also.continue_reading==6 and captures.also.continue_reading[2]._substack_path)
widgets.W.shelf({d=data,menu=cat},300,180,{source="random"})
assert(#captures.discover.shelves.random==1 and captures.discover.shelves.random[1].id==10)
cat:boardRun({kind="substack-tab",section="discover",tab="substack"})
widgets.W.shelf({d=data,menu=cat},300,180,{source="random"})
assert(#captures.discover.shelves.random==5 and captures.discover.shelves.random[1].id<0)
cat:boardRun({kind="substack-list",section="also",tab="substack"})
assert(network==0 and local_shows==1 and cat.body.total==5 and #cat.body.items==2 and cat.body.hasNext)
assert(cat.current_context.params.readStatus=="reading")
cat:listReload({page=3})
assert(network==0 and cat.body.page==3 and #cat.body.items==1 and not cat.body.hasNext and cat.body.hasPrevious)
cat:listReload({params={q="Article 4"}})
assert(cat.body.total==1 and cat.body.items[1].title=="Article 4")
local buttons=cat:listToolbar("reading",cat.current_context)
assert(buttons._substack_tab=="substack")
local screen=LV.toolbar(300,buttons,"list")
assert(screen.w==300 and screen.h==44)
local cells=screen.children[1].children
assert(cells[1].action.tab=="books" and cells[2].action.tab=="substack")
local model=cat:listModel(cat.current_context,"reading")
assert(not model.select and model.groupOf(model.entries[1])=="General")
cat:listRun({kind="select-all"});assert(cat.delegated==nil)
local emitted
local UI=require("ui/uimanager");local broadcast=UI.broadcastEvent
UI.broadcastEvent=function(_,event) emitted=event end
cat:listRun({kind="open-book",book=cat.body.items[1]})
assert(captures.closed and emitted.handler=="onSubstackBookOrbitArticle" and emitted.args[1]=="9004")
UI.broadcastEvent=broadcast
cat:listRun({kind="substack-list-tab",tab="books"})
assert(network==1 and cat.remote._substack_tab=="books" and cat.remote.page==1)
-- All Books and In Progress exclude saved IDs with exact server pagination;
-- the UI-only tab marker must never be sent to the API.
local posted
put("bookorbit_capabilities",{supports=function() return true end})
local client={request=function(_,method,path,body) posted=body;return {items={{id=10}},total=1} end}
Home.catalogPage(client,{sort="recently_read",readStatus="reading",_substack_tab="books"},function() error("Expected exclusion query") end)
assert(posted.excludeIds[1]==701 and posted._substack_tab==nil and posted.readStatus=="reading")
Home.catalogPage(client,{sort="title"},function() error("All books must default to Books") end)
assert(posted.excludeIds[1]==701)
-- Title lists ask for the jump index; BookOrbit 3.13 refuses a numeric flag.
local titleQuery={sort="title",buckets=1}
Home.catalogPage(client,titleQuery,function() error("All books must default to Books") end)
assert(posted.buckets=="1" and titleQuery.buckets==1,"Send buckets as text without changing the caller's query")
-- Dashboard fill happens in the existing background fetch, never a render.
local heroPreview={{id=701},{id=702},{id=703},{id=704},{id=705}}
local dashboard={continueReading=heroPreview,browseCounts={inProgress=8},boardShelves={random={{id=77}}}}
local olderBooks={{id=20,title="Earlier A"},{id=21,title="Earlier B"},{id=22,title="Earlier C"}}
local rootCalls,bookCalls=0,0
local dashboardClient={server_url="https://books.example.org",username="reader"}
local function rootFetch() rootCalls=rootCalls+1;return dashboard end
function dashboardClient:request(method,path,query)
    bookCalls=bookCalls+1
    assert(method=="POST" and query.readStatus=="reading" and query.sort=="recently_read" and query.order=="desc")
    assert(query.excludeIds[1]==701 and query._substack_tab==nil)
    return {items=olderBooks,total=3}
end
local enriched=assert(Home.dashboardPage(dashboardClient,rootFetch,function() error("Modern server handles exclusions before its limit") end))
assert(rootCalls==1 and bookCalls==1 and #enriched.continueReading==5)
assert(enriched.continueReading==heroPreview and dashboard._substack_reading==nil,"Do not rewrite the original hero payload")
assert(enriched._substack_reading.total==3 and #enriched._substack_reading.items==3)
local context={dashboard=enriched,stale=true}
local prepared,pool=Home.readingContext({client=dashboardClient},context)
assert(pool.total==3 and prepared.stale and prepared.dashboard.boardShelves["_substack-reading-books"][1].id==20)
assert(context.dashboard.boardShelves["_substack-reading-books"]==nil,"Preparing render data must not modify persisted cache")
local cached=decode_json(encode_json(enriched))
local cachedContext,cachedPool=Home.readingContext({client=dashboardClient},{dashboard=cached,stale=true})
assert(cachedPool and #cachedPool.items==3,"Filled book pool survives cache serialization and an offline reopen")
local callsBefore=bookCalls
assert(#Tabs.alsoBooks({continue_reading=heroPreview,reading_books=cachedPool.items},Bridge.exportedIds())==3)
assert(bookCalls==callsBefore,"Rendering a filled cached pool performs no HTTP requests")
local duplicateHero=Tabs.alsoBooks({continue_reading={{id=20}},reading_books=olderBooks},Bridge.exportedIds())
assert(#duplicateHero==2 and duplicateHero[1].id==21,"A book already in the hero is not duplicated in Also reading")
local _,foreignPool=Home.readingContext({client={server_url="https://other.example.org",username="reader"}},context)
assert(foreignPool==nil,"A different BookOrbit destination cannot reuse the separate pool")
local realRequest=dashboardClient.request
dashboardClient.request=function() return nil,503 end
local failed,err=Home.dashboardPage(dashboardClient,rootFetch,function() error("No unfiltered fallback on server error") end)
assert(failed==nil and err==503,"Failed book refresh must not replace a cached reading pool with an empty result")
-- Exercise the installed catalog's real failure/cache path when available.
if bookorbit_reference then
    put("bookorbit_dashboard_sections",{})
    local Dashboard=dofile(bookorbit_reference.."/bookorbit_catalog_dashboard.lua")
    local catalog=setmetatable({settings={catalog_dashboard_cache=cached},title="BookOrbit",
        client={catalogDashboard=function() return Home.dashboardPage(dashboardClient,rootFetch,function() error("No unfiltered request") end) end},
        fetch=function(_,_,fn) return fn() end},{__index=Dashboard})
    local _,retained=catalog:dashboardRootFetch()
    assert(retained.stale and retained.dashboard._substack_reading.items[1].id==20,
        "Installed BookOrbit retains its filled offline reading pool after a refresh error")
end
dashboardClient.request=realRequest
-- Old servers still fetch beyond a first page containing only articles.
put("bookorbit_capabilities",{supports=function() return false end})
local manyIds,manyList={},{}
for i=1,120 do manyIds[i]=true;manyList[i]=i end
Bridge.exportedIds=function() return manyIds,manyList end
local legacyCalls=0
local function legacyBooks(_,query)
    legacyCalls=legacyCalls+1
    local body={items={},total=123,hasNext=query.page==1}
    for i=(query.page-1)*100+1,math.min(query.page*100,123) do body.items[#body.items+1]={id=i} end
    return body
end
local legacy=assert(Home.dashboardPage(dashboardClient,rootFetch,legacyBooks))
assert(legacyCalls==2 and legacy._substack_reading.total==3 and legacy._substack_reading.items[1].id==121)
Bridge.exportedIds=function() return {},{} end
local untouched=Home.dashboardPage(dashboardClient,rootFetch,function() error("No extra request without Substack exports") end)
assert(untouched==dashboard)
print("PASS  Saturated five-article preview refills older books; hero, exact totals, offline cache and failure retention stay intact")
for name,prev in pairs(saved) do package.loaded[name]=prev[1] end
Bridge.library,Bridge.exportedIds=old_library,old_ids
print("PASS  Books-default reading/Discover tabs, local article paging/search, branded covers, original EPUB dispatch and API isolation")
