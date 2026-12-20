local Covers=require("substack_bookorbit_covers")
local saved={}
local function put(name,value) saved[name]={package.loaded[name]};package.loaded[name]=value end
local manifest={version=1,scope="https://books.example/api/v1\nreader",records={
    ["12"]={title="Exact book title",filename="book-12.jpg"},
}}
local reads=0
put("datastorage",{getSettingsDir=function() return "/settings" end,getDataDir=function() return "/data" end})
put("substack_utils",{readJSON=function(path) assert(path=="/settings/bookorbit_matched_covers.json");reads=reads+1;return manifest end})
put("libs/libkoreader-lfs",{attributes=function(path,field)
    assert(field=="mode");if path=="/data/cache/bookorbit/matched-covers/book-12.jpg" then return "file" end
end})
put("bookorbit_catalog_widgets",{})
local Catalog={thumbnailDisplay=function(self) return self.native_path,"missing" end}
local B={cover=function() return "native" end}
Covers.install(Catalog,B,{isArticle=function(book) return book and book.article end})
local cat=setmetatable({client={server_url="https://books.example/api/v1",username="reader"}},{__index=Catalog})
local book={id=12,title="Exact book title"}
local path,state=cat:thumbnailDisplay(book)
assert(path=="/data/cache/bookorbit/matched-covers/book-12.jpg" and state=="ready")
assert(cat:thumbnailDisplay(book)==path and reads==1,"Repaints must not repeatedly read the manifest")
cat.native_path="native-cover.jpg";assert(cat:thumbnailDisplay(book)=="native-cover.jpg","Server artwork wins")
cat.native_path=nil
assert(cat:thumbnailDisplay({id=12,title="Reassigned ID"})==nil,"A reused book ID must not inherit another title's art")
assert(cat:thumbnailDisplay({id=12,title=book.title,article=true})==nil,"Article logos bypass the regular-book artwork cache")
cat.client.username="other";assert(cat:thumbnailDisplay(book)==nil,"Artwork must never cross accounts")
cat.client.username="reader";assert(cat:thumbnailDisplay(book)==path)
manifest.records["12"].filename="../elsewhere.jpg";assert(cat:thumbnailDisplay(book)==nil,"Reject paths outside the private cover folder")
manifest.records["12"].filename="book-99.jpg";assert(cat:thumbnailDisplay(book)==nil,"Missing files keep the normal cover state")
for name,previous in pairs(saved) do package.loaded[name]=previous[1] end
print("PASS  Verified artwork works offline; native covers win; account, title, traversal and missing-file safeguards hold")
