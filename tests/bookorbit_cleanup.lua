local Bridge=require('substack_bookorbit')
local Home=require('substack_bookorbit_home')
local Native=require('substack_native')
local DB=require('substack_db')
local Utils=require('substack_utils')
local UI=require('ui/uimanager')
local db=DB:new(root..'/substack_cache.sqlite3')
local paths={}
for i=1,4 do
 local record={id=tostring(91000+i),title='Cleanup article '..i,publication='Fixture',metadata={},html_content='<p>Saved locally with notes.</p>'}
 db:savePost(record,{});paths[i]=Native.create({id=record.id},record,{})
end
local function read(path) local f=assert(io.open(path,'rb'));local bytes=f:read('*a');f:close();return bytes end
local annotation=paths[1]..'.annotations-test';local f=assert(io.open(annotation,'wb'));f:write('highlight and reading position');f:close()
local original_epub,original_notes=read(paths[1]),read(annotation)
local destination='https://library.example.org/api/v1\nowner\n1'
local other='https://library.example.org/api/v1\nother\n2'
local store={config={server_url='https://library.example.org/api/v1',username='owner',library_id=1,access_token='fictional-cleanup-token'},jobs={}}
local busy,fail_save,upload_calls=false,false,0
local queue_paused=false
local watchers={}
local q={stop=function() queue_paused=true end,onResume=function() queue_paused=false end,destination=function() return destination end,isActive=function() return busy end,kick=function() end,
 enqueue=function(path,book,manual,opts)
  upload_calls=upload_calls+1
  local job={path=path,target=destination,origin=opts.origin,state='pending',title=book.title}
  store.jobs[#store.jobs+1]=job;return true,nil,job
 end,
 watch=function(job,fn) watchers[job]=fn end,
}
package.loaded['api.bookorbitqueue']=q
package.loaded['api.bookorbitstore']={load=function() return store end,save=function() return not fail_save,'simulated storage failure' end}
local present={[101]=true,[102]=true,[103]=true,[104]=true}
local requests,mode={},'ok'
package.loaded['api.bookorbitclient']={new=function(config)
 assert(config.access_token=='fictional-cleanup-token')
 return {request=function(_,method,url,body)
  requests[#requests+1]={method=method,url=url,body=body}
  if method=='GET' then local n=assert(tonumber(url:match('/books/(%d+)$')));return nil,'missing',present[n] and 200 or 404 end
  assert(queue_paused,'Upload and session workers are paused during server deletion')
  assert(method=='DELETE' and url=='/books' and #body.bookIds==1 and not body.query)
  local n=body.bookIds[1];assert(n~=999 and n~=555,'Regular books and other destinations must be protected')
  if mode=='fail' then return nil,'offline',503 end
  if mode=='forbidden' then return nil,'no permission',403 end
  if not present[n] then return nil,'missing',404 end
  present[n]=nil;return nil,'JSON client does not decode empty body',204
 end}
end}
local interrupted=false
package.loaded['ui/trapper']={wrap=function(_,fn) fn() end,dismissableRunInSubprocess=function(_,fn)
 local result=fn();if interrupted then return false,nil end;return true,result
end}
local function rec(path,n,state)
 return {destination=destination,path=path,category='Technology',title='Fixture article',book_id=n,state=state or 'saved',collection_root=Bridge.ROOT_COLLECTION}
end
local state={records={}}
state.records[destination..'\n'..paths[1]]=rec(paths[1],101)
state.records[destination..'\n'..paths[2]]=rec(paths[2],102)
state.records[destination..'\n'..paths[3]]=rec(paths[3],nil,'uncertain')
state.records[other..'\n'..paths[1]]={destination=other,path=paths[1],category='Science',book_id=555,state='saved',collection_root=Bridge.ROOT_COLLECTION}
assert(Utils.saveJSON(root..'/substack_bookorbit.json',state))
store.jobs={{path=paths[1],origin='substack',target=destination,state='uploaded',book_id=101},
 {path=paths[2],origin='substack',target=destination,state='uploaded',book_id=102},
 {path=paths[3],origin='substack',target=destination,state='uncertain'},
 {path='/regular.epub',origin='kindlefetch',target=destination,state='uploaded',book_id=999},
 {path=paths[1],origin='substack',target=other,state='uploaded',book_id=555}}
online=false
local plan=assert(Bridge.removalPlan(paths[1]))
assert(#plan.ids==1 and plan.ids[1]==101 and #plan.paths==1)
Home.confirmRemoval(paths[1]);assert(shown.ok_callback and #requests==0,'Review does not execute deletion')
UI:close(shown)
-- Failed cancellation never starts deletion and leaves the queue recoverable.
fail_save=true;assert(not Bridge.removeFromBookOrbit(plan) and #requests==0 and #store.jobs==5);fail_save=false
busy=true;local ok,err=Bridge.removeFromBookOrbit(plan)
assert(not ok and err:find('active') and #store.jobs==5);busy=false
local result=assert(Bridge.removeFromBookOrbit(plan))
assert(result.server==1 and result.cancelled==1 and #requests==0 and #store.jobs==4,'Offline confirmation cancels only the matching queue/history')
assert(Bridge.status(paths[1]).removal=='pending')
assert(Bridge.enqueue(paths[1],nil,false).block_auto and upload_calls==0,'Removed article never automatically queues again')
assert(not Bridge.enqueue(paths[1],nil,true),'Explicit resave waits for pending removal')
online=true;Bridge.resume()
assert(not present[101] and Bridge.status(paths[1]).removal=='removed' and not Bridge.status(paths[1]).book_id)
assert(read(paths[1])==original_epub and read(annotation)==original_notes,'Server cleanup preserves EPUB and sidecar bytes')
local ids=Bridge.exportedIds({server_url=store.config.server_url});assert(ids[101] and ids[102],'Old cached cards remain recognizable as Substack')
assert(Bridge.enqueue(paths[1],nil,true) and upload_calls==1,'Explicit manual resave creates a fresh import after deletion')
assert(Bridge.status(paths[1]).removed_ids[1]==101)
-- A regular importer sharing an ID blocks a destructive selection.
store.jobs[#store.jobs+1]={path='/shared.epub',origin='kindlefetch',target=destination,state='uploaded',book_id=102}
assert(not Bridge.removalPlan(),'Shared regular-book associations must be reviewed rather than deleted')
table.remove(store.jobs)
mode='fail';local all=assert(Bridge.removalPlan())
assert(#all.ids==1 and all.ids[1]==102 and all.unknown==1)
assert(Bridge.removeFromBookOrbit(all))
assert(Bridge.status(paths[2]).removal=='failed' and Bridge.status(paths[3]).removal=='unknown')
local before=#requests;Bridge.resume();assert(#requests==before,'Failed deletion is not retried in a loop')
mode='ok';assert(Bridge.retryRemoval())
assert(not present[102] and Bridge.status(paths[2]).removal=='removed')
local stats=assert(Bridge.cleanupStatus());assert(stats.unknown==1 and stats.failed==0)
assert(#store.jobs==2 and store.jobs[1].book_id==999 and store.jobs[2].book_id==555,'Other imports and account/library histories stay intact')
-- Interrupted receipt: retry verifies a DELETE-404 using GET, not a blind success.
state=Utils.readJSON(root..'/substack_bookorbit.json');state.records[destination..'\n'..paths[4]]=rec(paths[4],103)
assert(Utils.saveJSON(root..'/substack_bookorbit.json',state))
interrupted=true;assert(Bridge.removeFromBookOrbit(assert(Bridge.removalPlan(paths[4]))))
assert(not present[103] and Bridge.status(paths[4]).removal=='failed')
interrupted=false;assert(Bridge.retryRemoval())
assert(Bridge.status(paths[4]).removal=='removed' and requests[#requests].method=='GET' and requests[#requests].url=='/books/103')
-- A server permission failure stays visible and leaves the remote item intact.
state=Utils.readJSON(root..'/substack_bookorbit.json');state.records[destination..'\n'..paths[4]]=rec(paths[4],104)
assert(Utils.saveJSON(root..'/substack_bookorbit.json',state));mode='forbidden'
assert(Bridge.removeFromBookOrbit(assert(Bridge.removalPlan(paths[4]))))
assert(present[104] and Bridge.status(paths[4]).error:find('permission'))
mode='ok';assert(Bridge.retryRemoval());assert(not present[104])
-- Local-only clear cancels pending uploads, retains server association and notes.
state=Utils.readJSON(root..'/substack_bookorbit.json');state.records[destination..'\n'..paths[1]]=rec(paths[1],201)
assert(Utils.saveJSON(root..'/substack_bookorbit.json',state))
store.jobs[#store.jobs+1]={path=paths[1],origin='substack',target=destination,state='pending'}
local localPlan=assert(Home.localRemovalPlan(paths[1]));assert(#localPlan.paths==1)
local before_http=#requests
assert(Home.executeLocalRemoval(localPlan)==1)
assert(not attributes(paths[1]) and read(annotation)==original_notes and Bridge.status(paths[1]).book_id==201)
assert(#requests==before_http and not db:getPost('91001'),'Local clear makes no server deletion requests')
assert(Bridge.enqueue(paths[1],nil,false)==nil,'Missing article cannot queue a removed local file')
-- Closing a currently open article must flush metadata BEFORE its EPUB is
-- removed, including when a hidden FileManager also receives the event.
local Main=require('main')
local timeline={}
local saved_remove=Native.remove
Native.remove=function(path)
 if path==paths[2] then timeline[#timeline+1]='remove';assert(timeline[1]=='flush','Annotations must flush before unlink') end
 return saved_remove(path)
end
local ui={document={file=paths[2]},back={},menu={registerToMainMenu=function() end},
 setLastDirForFileBrowser=function() end,
 onClose=function(self) timeline[#timeline+1]='flush' end,
 showFileManager=function()
  active_plugin=Main:new({ui={menu={registerToMainMenu=function() end}}})
 end,
}
local reader=Main:new({ui=ui});reader:onReaderReady()
local plan2=assert(Home.localRemovalPlan(paths[2]))
local hidden=Main:new({ui={menu={registerToMainMenu=function() end}}})
local top=UI.getTopmostVisibleWidget
UI.getTopmostVisibleWidget=function() return ui end
hidden:onSubstackClearLocal(plan2)
assert(attributes(paths[2]),'Hidden FileManager cannot unlink an active document')
UI.getTopmostVisibleWidget=top
reader:onSubstackClearLocal(plan2)
assert(not attributes(paths[2]) and timeline[1]=='flush' and timeline[2]=='remove')
Native.remove=saved_remove
active_plugin=nil
while shown do UI:close(shown) end
-- Combined removal uses the same reviewed article selection for both sides.
state=Utils.readJSON(root..'/substack_bookorbit.json');state.records[destination..'\n'..paths[3]]=rec(paths[3],202)
assert(Utils.saveJSON(root..'/substack_bookorbit.json',state));present[202]=true
Home.removalOptions(paths[3]);assert(#shown.buttons==4 and shown.buttons[3][1].text:find('both'))
UI:close(shown)
local combinedLocal=assert(Home.localRemovalPlan(paths[3]))
local combinedServer=assert(Bridge.removalPlan(paths[3]))
assert(Home.executeLocalRemoval(combinedLocal,combinedServer)==1)
assert(not present[202] and not attributes(paths[3]) and not db:getPost('91003'))
local forged={path=paths[4],paths={paths[4]},ids={'wrong-id'}}
assert(not Home.executeLocalRemoval(forged) and attributes(paths[4]),'A changed or forged local selection is rejected')
-- Multiple batches retain scope and recheck non-Substack references between
-- requests, while the queue pause prevents upload/session concurrency inside a batch.
state={records={}}
for n=600,630 do
 local p=Native.path({id=93000+n});state.records[destination..'\n'..p]=rec(p,n);present[n]=true
end
assert(Utils.saveJSON(root..'/substack_bookorbit.json',state))
local timers={};local schedule=UI.scheduleIn
UI.scheduleIn=function(_,_,fn) timers[#timers+1]=fn end
local batchPlan=assert(Bridge.removalPlan());assert(#batchPlan.ids==31)
assert(Bridge.removeFromBookOrbit(batchPlan));assert(not present[619] and present[620] and #timers==1 and not queue_paused)
local requestCount=#requests;destination=other;table.remove(timers,1)()
assert(#requests==requestCount,'A destination switch cannot resume another account’s cleanup')
destination=batchPlan.destination
store.jobs[#store.jobs+1]={path='/new-shared.epub',origin='kindlefetch',target=destination,state='uploaded',book_id=630}
Bridge.resumeRemoval();assert(present[630] and not present[629])
local status=Bridge.cleanupStatus();assert(status.failed==1 and status.pending==0)
table.remove(store.jobs);assert(Bridge.retryRemoval());assert(not present[630])
UI.scheduleIn=schedule
-- Clear all local articles without server configuration works and preserves unrelated books.
package.loaded['api.bookorbitqueue']=nil
local remaining=assert(Home.localRemovalPlan());assert(#remaining.paths==1)
assert(Home.executeLocalRemoval(remaining)==1 and #db:list()==0)
assert(read(annotation)==original_notes)
-- Upgrade switches an old automatic preference off once, then respects opt-in.
local Main=require('main')
assert(Utils.saveJSON(root..'/substack_settings.json',{bookorbit_auto=true}))
local plugin=Main:new({ui={menu={registerToMainMenu=function() end}}})
local settings=Utils.readJSON(root..'/substack_settings.json')
assert(settings.bookorbit_auto==false and settings.bookorbit_saving_v2)
settings.bookorbit_auto=true;assert(Utils.saveJSON(root..'/substack_settings.json',settings))
Main:new({ui={menu={registerToMainMenu=function() end}}})
assert(Utils.readJSON(root..'/substack_settings.json').bookorbit_auto==true,'A later explicit opt-in is preserved')
assert(not read(root..'/substack_bookorbit.json'):find('fictional%-cleanup%-token'),'Cleanup journal never persists credentials')
package.loaded['api.bookorbitstore'],package.loaded['api.bookorbitclient'],package.loaded['ui/trapper']=nil,nil,nil
print('PASS  Confirmed single/bulk server cleanup, 204/404, queue cancellation, retries, scope isolation, local clear and manual-saving migration')
