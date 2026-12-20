-- Confirmed, destination-scoped server cleanup. No local EPUB or .sdr removal.
local UI = require("ui/uimanager")
local Network = require("ui/network/manager")
local JSON = require("json")
local Native = require("substack_native")
local Topics = require("substack_topics")
local Cleanup = {}
local function id(value)
    value=tonumber(value)
    return value and value>0 and value==math.floor(value) and value or nil
end
local function add(list,set,value)
    value=id(value);if value and not set[value] then set[value]=true;list[#list+1]=value end
end
local function same(a,b)
    if #a~=#b then return false end
    local set={};for _,v in ipairs(a) do set[v]=true end
    for _,v in ipairs(b) do if not set[v] then return false end end;return true
end
-- A 204 has no JSON body; Kindle Fetch's JSON-only client still supplies its
-- HTTP status as the third return value. A missing book is confirmed by GET
-- only after DELETE returns 404 (e.g. a retried interrupted deletion).
function Cleanup.perform(client,ids)
    local result={deleted={}}
    for _,book_id in ipairs(ids) do
        local body,err,code=client:request("DELETE","/books",{bookIds={book_id}})
        local removed=code==204 or body~=nil and code and code>=200 and code<300
        if not removed and code==404 then
            local _,_,get_code=client:request("GET","/books/"..book_id)
            removed=get_code==404
        end
        if not removed then
            result.error=code==403 and "BookOrbit did not permit deletion. Check the account's delete-books permission."
                or err or "BookOrbit removal was not confirmed. Retry cleanup."
            break
        end
        result.deleted[#result.deleted+1]=book_id
    end
    return result
end
function Cleanup.install(Bridge,env)
    local running,scheduled,asleep,currentWidget
    function Bridge.cleanupSuspend()
        asleep=true
        if currentWidget and currentWidget.dismiss_callback then currentWidget.dismiss_callback() end
    end
    function Bridge.cleanupWake() asleep=false end
    function Bridge.cleanupBusy() return running==true end
    function Bridge.removalPlan(path)
        local d,err=env.deps();if not d then return nil,err end
        if path and not Native.owns(path) then return nil,"Choose a saved Substack article." end
        local data;data,err=env.load();if not data then return nil,err end
        local store;store,err=d.store.load();if not store then return nil,err end
        local destination=d.queue.destination()
        local entries,selected={},{}
        local function entry(p,record)
            if not Native.owns(p) then return end
            if not entries[p] then
                entries[p]={path=p,title=record and record.title,category=record and record.category or "General",ids={},seen={}}
            end
            return entries[p]
        end
        for _,record in pairs(data.records) do
            if record.destination==destination and (not path or record.path==path) and record.removal~="removed" then
                local e=entry(record.path,record)
                if e then
                    add(e.ids,e.seen,record.book_id)
                    for _,n in ipairs(record.remove_ids or {}) do add(e.ids,e.seen,n) end
                    e.unknown=record.removal=="unknown" or (record.state=="uncertain" or record.unconfirmed_upload) and not record.book_id
                end
            end
        end
        for _,job in ipairs(store.jobs or {}) do
            if job.origin=="substack" and job.target==destination and (not path or job.path==path) then
                local e=entry(job.path,job)
                if e then
                    add(e.ids,e.seen,job.book_id)
                    e.unknown=e.unknown or (job.state=="uncertain" or job.state=="uploading") and not job.book_id
                end
            end
        end
        local ids,set={},{}
        for _,e in pairs(entries) do for _,n in ipairs(e.ids) do add(ids,set,n) end end
        -- A content-hash deduplication can share an ID with another importer.
        -- Never delete an item also tracked as a regular Kindle Fetch book.
        for _,job in ipairs(store.jobs or {}) do
            if job.target==destination and job.origin~="substack" and set[id(job.book_id)] then
                return nil,"A selected server item is also tracked by another importer. Review it in BookOrbit before deleting it."
            end
        end
        -- Cancel every Substack reference to a selected ID, not just one path,
        -- so a duplicate queue/history association cannot resurrect it later.
        for _,record in pairs(data.records) do
            if record.destination==destination and set[id(record.book_id)] then
                local e=entry(record.path,record);if e then add(e.ids,e.seen,record.book_id) end
            end
        end
        for _,job in ipairs(store.jobs or {}) do
            if job.origin=="substack" and job.target==destination and set[id(job.book_id)] then
                local e=entry(job.path,job);if e then add(e.ids,e.seen,job.book_id) end
            end
        end
        local paths,unknown={},0
        for p,e in pairs(entries) do paths[#paths+1]=p;selected[p]=true;if e.unknown then unknown=unknown+1 end end
        table.sort(paths);table.sort(ids)
        local jobs=0
        for _,job in ipairs(store.jobs or {}) do
            if job.origin=="substack" and job.target==destination and selected[job.path] then jobs=jobs+1 end
        end
        return {destination=destination,path=path,paths=paths,entries=entries,ids=ids,queued=jobs,unknown=unknown}
    end
    local function later()
        if scheduled then return end;scheduled=true
        UI:scheduleIn(2,function() scheduled=nil;Bridge.resumeRemoval() end)
    end
    function Bridge.cancelLocalUploads(paths)
        local d=env.localDeps()
        if not d then return true end -- Purely local cleanup needs no server setup.
        if d.queue.isActive() or env.busy() then return nil,"A BookOrbit transfer is active. Wait before clearing local files." end
        local data,err=env.load();if not data then return nil,err end
        local store;store,err=d.store.load();if not store then return nil,err end
        local selected={};for _,p in ipairs(paths) do if Native.owns(p) then selected[p]=true end end
        for _,record in pairs(data.records) do
            if selected[record.path] then record.local_removed=true end
        end
        local kept={}
        for _,job in ipairs(store.jobs or {}) do
            if job.origin=="substack" and selected[job.path] and job.state~="uploaded" then
                local target=type(job.target)=="string" and job.target or d.queue.destination()
                local k=target and env.key(target,job.path)
                local record=k and data.records[k] or {destination=target,path=job.path,category="General",title=job.title}
                record.local_removed=true
                record.state=record.state or "local_removed"
                if not job.book_id and (job.state=="uncertain" or job.state=="uploading") then
                    record.unconfirmed_upload=true
                    if not record.removal then record.state="uncertain";record.error="An earlier upload was unconfirmed. Review BookOrbit before saving again." end
                end
                if k then data.records[k]=record end
            else kept[#kept+1]=job end
        end
        if not env.save(data) then return nil,"Could not save upload cancellation. Local files were kept." end
        local previous=store.jobs;store.jobs=kept
        local ok,why=d.store.save()
        if not ok then store.jobs=previous;return nil,why or "Could not cancel pending uploads. Local files were kept." end
        return true
    end
    function Bridge.cleanupStatus()
        local d,err=env.deps();if not d then return nil,err end
        local data;data,err=env.load();if not data then return nil,err end
        local counts={pending=0,failed=0,removed=0,unknown=0}
        for _,record in pairs(data.records) do
            if record.destination==d.queue.destination() and counts[record.removal]~=nil then counts[record.removal]=counts[record.removal]+1 end
        end
        return counts
    end
    function Bridge.removeFromBookOrbit(plan)
        if type(plan)~="table" then return nil,"Review a removal selection first." end
        local d,err=env.deps();if not d then return nil,err end
        if running or env.busy() or d.queue.isActive() then return nil,"A BookOrbit transfer is active. Wait for it to finish, then retry removal." end
        local current;current,err=Bridge.removalPlan(plan.path)
        if not current then return nil,err end
        if plan.destination~=current.destination or not same(plan.ids,current.ids) or not same(plan.paths,current.paths) then
            return nil,"The article list changed. Review removal again."
        end
        local data;data,err=env.load();if not data then return nil,err end
        local store;store,err=d.store.load();if not store then return nil,err end
        for _,path in ipairs(current.paths) do
            local e=current.entries[path]
            local k=env.key(current.destination,path)
            local record=data.records[k] or {destination=current.destination,path=path,category=Topics.valid(e.category) and e.category or "General",title=e.title}
            record.block_auto=true;record.remove_ids=e.ids;record.remove_unknown=e.unknown==true
            record.removal=#e.ids>0 and "pending" or e.unknown and "unknown" or "removed"
            record.state=record.removal=="removed" and "removed" or record.removal=="unknown" and "remove_unknown" or "removing"
            record.error=nil;data.records[k]=record
        end
        -- Persist intent before touching the upload history or making requests.
        if not env.save(data) then return nil,"Could not save removal intent. No server deletion was started." end
        local kept={}
        local selected={};for _,p in ipairs(current.paths) do selected[p]=true end
        for _,job in ipairs(store.jobs or {}) do
            if not (job.origin=="substack" and job.target==current.destination and selected[job.path]) then kept[#kept+1]=job end
        end
        local previous=store.jobs;store.jobs=kept
        local saved,why=d.store.save()
        if not saved then
            store.jobs=previous
            return nil,why or "Could not cancel queued uploads. Check storage and retry cleanup before restarting."
        end
        UI:nextTick(function() Bridge.resumeRemoval() end)
        return {articles=#current.paths,server=#current.ids,cancelled=current.queued,unknown=current.unknown}
    end
    function Bridge.retryRemoval()
        local d,err=env.deps();if not d then return nil,err end
        local data;data,err=env.load();if not data then return nil,err end
        for _,record in pairs(data.records) do
            if record.destination==d.queue.destination() and record.removal=="failed" then record.removal="pending";record.state="removing";record.error=nil end
        end
        if not env.save(data) then return nil,"Could not save cleanup retry." end
        Bridge.resumeRemoval();return true
    end
    function Bridge.resumeRemoval()
        if running or asleep or env.busy() or not Network:isConnected() then return end
        local d=env.deps();local data=env.load();if not d or not data then return end
        local destination=d.queue.destination()
        -- First cancel any jobs left on disk by an interrupted two-file commit.
        local store=d.store.load();if not store then return end
        local kept,changed={},false
        for _,job in ipairs(store.jobs or {}) do
            local record=data.records[env.key(destination,job.path)]
            if job.origin=="substack" and job.target==destination and record and record.block_auto then
                if d.queue.isActive() then later();return end
                if id(job.book_id) then
                    local seen={};for _,n in ipairs(record.remove_ids or {}) do seen[n]=true end
                    record.remove_ids=record.remove_ids or {};add(record.remove_ids,seen,job.book_id)
                    record.removal,record.state="pending","removing"
                end
                changed=true
            else kept[#kept+1]=job end
        end
        if changed then
            if not env.save(data) then return end
            local previous=store.jobs;store.jobs=kept
            if not d.store.save() then store.jobs=previous;return end
        end
        local ids,set={},{}
        for _,record in pairs(data.records) do
            if record.destination==destination and record.removal=="pending" then
                for _,n in ipairs(record.remove_ids or {}) do add(ids,set,n) end
            end
        end
        -- Recheck after every batch: another importer may have acquired a
        -- reference since the original confirmation while we were waiting.
        for _,job in ipairs(store.jobs or {}) do
            if job.target==destination and job.origin~="substack" and set[id(job.book_id)] then
                for _,record in pairs(data.records) do
                    if record.destination==destination and record.removal=="pending" then
                        for _,n in ipairs(record.remove_ids or {}) do
                            if n==id(job.book_id) then record.removal,record.state,record.error="failed","remove_failed","Server item is now tracked by another importer. Review it in BookOrbit." end
                        end
                    end
                end
                if not env.save(data) then return end
                ids,set={},{}
                for _,record in pairs(data.records) do
                    if record.destination==destination and record.removal=="pending" then
                        for _,n in ipairs(record.remove_ids or {}) do add(ids,set,n) end
                    end
                end
            end
        end
        if #ids==0 then return end
        if d.queue.isActive() then later();return end
        if type(d.queue.stop)~="function" or type(d.queue.onResume)~="function" then
            for _,record in pairs(data.records) do
                if record.destination==destination and record.removal=="pending" then
                    record.removal,record.state,record.error="failed","remove_failed","Update Kindle Fetch's BookOrbit queue before retrying cleanup."
                end
            end
            env.save(data);return
        end
        table.sort(ids);while #ids>20 do table.remove(ids) end
        local config={};for k,v in pairs(store.config) do config[k]=v end
        running=true
        -- Pause the queue only after its worker is idle. Its own sleeping
        -- gate also covers kick callbacks already scheduled before this call.
        -- This keeps upload/session workers out of the deletion subprocess.
        local originalResume=d.queue.onResume
        local heldResume=function(...) if not running then return originalResume(...) end end
        d.queue.onResume=heldResume
        d.queue.stop()
        local function release()
            running=nil;currentWidget=nil
            if d.queue.onResume==heldResume then d.queue.onResume=originalResume end
            if not asleep then originalResume() end
        end
        local Trapper=require("ui/trapper")
        Trapper:wrap(function()
            currentWidget={text="Removing saved Substack articles from BookOrbit…"}
            local ran,encoded=Trapper:dismissableRunInSubprocess(function()
                local ok,result=pcall(Cleanup.perform,d.client.new(config),ids)
                return JSON.encode(ok and result or {deleted={},error="BookOrbit cleanup interrupted. Retry cleanup."})
            end,currentWidget,true)
            local ok,result=pcall(JSON.decode,encoded or "")
            if not ran or not ok or type(result)~="table" then result={deleted={},error="BookOrbit cleanup interrupted. Retry cleanup."} end
            local latest=env.load();if not latest then release();return end
            local deleted={};for _,n in ipairs(result.deleted or {}) do deleted[n]=true end
            local more=false
            for _,record in pairs(latest.records) do
                if record.destination==destination and record.removal=="pending" then
                    local remaining={};record.removed_ids=record.removed_ids or {}
                    local seen={};for _,n in ipairs(record.removed_ids) do seen[n]=true end
                    for _,n in ipairs(record.remove_ids or {}) do
                        if deleted[n] then add(record.removed_ids,seen,n);if record.book_id==n then record.book_id=nil end
                        else remaining[#remaining+1]=n end
                    end
                    record.remove_ids=remaining
                    if #remaining==0 then
                        record.removal=record.remove_unknown and "unknown" or "removed"
                        record.state=record.remove_unknown and "remove_unknown" or "removed"
                        record.error=record.remove_unknown and "An earlier upload was unconfirmed. Review the server for an untracked copy." or nil
                    elseif result.error then record.removal,record.state,record.error="failed","remove_failed",result.error
                    else more=true end
                end
            end
            local saved=env.save(latest)
            release()
            if saved and more then later() end
        end)
    end
end
return Cleanup
