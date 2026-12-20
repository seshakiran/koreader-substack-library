-- Local, self-contained articles for KOReader's normal EPUB provider.
local lfs = require("libs/libkoreader-lfs")
local util = require("util")
local DataStorage = require("datastorage")
local ffiutil = require("ffi/util")
local Utils = require("substack_utils")
local Topics = require("substack_topics")
local Native = {}

local function xml(s)
    s = tostring(s or ""):gsub("[%z\1-\8\11\12\14-\31]", "")
    return (s:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;"):gsub("'", "&apos;"))
end
local function decode(s)
    return util.htmlEntitiesToUtf8(
        (
            tostring(s or "")
                :gsub("&hellip;", "…")
                :gsub("&ndash;", "–")
                :gsub("&bull;", "•")
                :gsub("&copy;", "©")
                :gsub("&thinsp;", " ")
        )
    )
end
local function attr(tag, key)
    return tag:match("%s" .. key .. '%s*=%s*"([^"]*)"')
        or tag:match("%s" .. key .. "%s*=%s*'([^']*)'")
        or tag:match("%s" .. key .. "%s*=%s*([^%s>]+)")
end

local function folder()
    local root = assert(ffiutil.realpath(DataStorage:getSettingsDir()))
    return root .. "/substack_native"
end

function Native.owns(path)
    if type(path) ~= "string" then
        return false
    end
    local base, name = path:match("^(.+)/([^/]+)$")
    return name and name:match("^post%-[%w_%-]+%.epub$") and base == folder()
end

function Native.path(post)
    local p = post.post or post
    return folder() .. "/post-" .. assert(Native.key(p)) .. ".epub"
end

-- Explicit removal touches only our EPUB, never KOReader .sdr metadata.
function Native.remove(path)
    if Native.owns(path) and lfs.attributes(path, "mode") == "file" then
        assert(os.remove(path))
    end
end

-- Interrupted archive writes are disposable. Completed EPUBs are a library,
-- including older files at the same paths, so highlights keep their targets.
function Native.sweep()
    local dir = folder()
    if not lfs.attributes(dir) then return end
    for name in lfs.dir(dir) do
        if name:match("^post%-[%w_%-]+%.epub%.part$") then
            os.remove(dir .. "/" .. name)
        end
    end
end

function Native.key(p)
    local id = tostring(p.id or "")
    if id:match("^%d+$") or (p.download_key == id and id:match("^[%w_%-]+$")) then
        return id
    end
    if p.slug and p.slug ~= "" then
        return (tostring(p.publication_id or "") .. "_" .. tostring(p.slug)):gsub("[^%w_%-]", ""):sub(1, 60)
    end
end

-- Only ship image bytes stored with this post. No external resources in the EPUB.
local function imageType(s)
    if s:sub(1, 3) == "\255\216\255" then
        return "jpg", "image/jpeg"
    end
    if s:sub(1, 8) == "\137PNG\r\n\26\n" then
        return "png", "image/png"
    end
    if s:sub(1, 3) == "GIF" then
        return "gif", "image/gif"
    end
    if s:sub(1, 4) == "RIFF" and s:sub(9, 12) == "WEBP" then
        return "webp", "image/webp"
    end
end
Native.imageType = imageType

local allowed = {}
for tag in
    ("p div em i b strong code pre blockquote ol ul li h1 h2 h3 h4 h5 h6 a u sup sub s small table thead tbody tfoot tr td th span"):gmatch(
        "%S+"
    )
do
    allowed[tag] = true
end
local aliases =
    { figure = "div", figcaption = "em", section = "div", article = "div", del = "s", mark = "strong" }
-- Substack supplies HTML fragments, not XML. Whitelist tags and rebuild balanced XHTML.
local function body(html, images, url)
    html = html:gsub("<!%-%-.-%-%->", "")
        :gsub("<script[^>]*>.-</script%s*>", "")
        :gsub("<style[^>]*>.-</style%s*>", "")
        :gsub("<svg[^>]*>.-</svg%s*>", "")
        :gsub("<iframe[^>]*>.-</iframe%s*>", "")
    local out, stack, ids, headings = {}, {}, {}, {}
    local function push(s)
        out[#out + 1] = s
    end
    local function close(idx)
        while #stack >= idx do
            push("</" .. table.remove(stack) .. ">")
        end
    end
    local i = 1
    while i <= #html do
        local start, stop, slash, tag = html:find("<(/?)([%a][%w:%-]*)[^<>]*>", i)
        push(xml(decode(html:sub(i, start and start - 1 or -1))))
        if not start then
            break
        end
        local raw = html:sub(start, stop)
        i = stop + 1
        tag = tag:lower()
        tag = aliases[tag] or tag
        if slash == "/" then
            for j = #stack, 1, -1 do
                if stack[j] == tag then
                    close(j)
                    break
                end
            end
        elseif tag == "br" or tag == "hr" then
            push("<" .. tag .. " />")
        elseif tag == "img" then
            local img = images[attr(raw, "src") or ""]
            if img then
                img.used = true
                push('<img src="' .. img.path .. '" alt="' .. xml(decode(attr(raw, "alt"))) .. '" />')
            end
        elseif allowed[tag] then
            local at = ""
            local id = attr(raw, "id")
            if id and (not id:match("^[%a_][%w_:%.%-]*$") or ids[id]) then
                id = nil
            end
            if tag:match("^h[1-3]$") then
                local name = html:match("^(.-)</[hH]%d", i)
                if name and #name < 800 then
                    name = decode(name:gsub("<[^>]*>", ""):gsub("%s+", " "))
                    id = id or ("ssheading" .. start)
                    headings[#headings + 1] = { id = id, name = name }
                end
            end
            if id then
                ids[id] = true
                at = ' id="' .. xml(id) .. '"'
            end
            if tag == "a" then
                local link = decode(attr(raw, "href"))
                if link:sub(1, 1) == "/" and url then
                    link = (url:match("^https?://[^/]+") or "") .. link
                end
                if link:match("^https?://") or link:match("^#") or link:match("^mailto:") then
                    at = at .. ' href="' .. xml(link) .. '"'
                end
            end
            if tag == "p" and stack[#stack] == "p" then
                close(#stack)
            end
            push("<" .. tag .. at .. ">")
            stack[#stack + 1] = tag
            if raw:match("/%s*>$") then
                close(#stack)
            end
        end
    end
    close(1)
    return table.concat(out), headings
end

function Native.create(post, record, pictures)
    local p = post.post or post
    local id = assert(Native.key(p))
    local dir = folder()
    if not lfs.attributes(dir) then
        assert(lfs.mkdir(dir))
    end
    local m = type(record.metadata) == "table" and record.metadata or {}
    local title = decode(record.title or p.title or "Substack"):gsub("%s+", " ")
    local publication = decode(record.publication or "Substack")
    local author = publication
    if type(m.publishedBylines) == "table" and type(m.publishedBylines[1]) == "table" then
        author = decode(m.publishedBylines[1].name or publication)
    end
    local date = Utils.format_date(m.post_date or p.post_date) or ""
    local url = m.canonical_url or p.canonical_url or p.url
    if type(url) ~= "string" or not url:match("^https?://") then
        url = nil
    end
    local path = dir .. "/post-" .. id .. ".epub"
    if lfs.attributes(path, "mode") == "file" then
        return path
    end
    local images, ordered = {}, {}
    table.sort(pictures, function(a, b)
        return a.url_hash < b.url_hash
    end)
    for num, img in ipairs(pictures) do
        local ext, mime = imageType(img.data or "")
        if ext then
            local entry =
                { path = "images/i" .. num .. "." .. ext, id = "image" .. num, mime = mime, data = img.data }
            images["images/" .. img.url_hash .. "." .. img.extension] = entry
            ordered[#ordered + 1] = entry
        end
    end
    local source = record.html_content or ""
    -- Older versions stored a complete viewer document. Discard its title and hardcoded styles.
    if source:find("<body") then
        source = source:match("<body[^>]*>(.-)</body>") or source
        if source:find("header%-title") then
            source = source:gsub("^.-<hr%s*/?>", "", 1)
        end
    end
    local content, heads = body(source, images, url)
    if not content:find("<img ") and not content:gsub("<[^>]*>", ""):find("%S") then
        error("No readable content")
    end
    local uid = "urn:substack:" .. id
    local meta = publication .. (date ~= "" and "   ·   " .. date or "")
    local subtitle = decode(m.subtitle or p.subtitle)
    local article = [=[<?xml version="1.0" encoding="utf-8"?>
<html xmlns="http://www.w3.org/1999/xhtml"><head><title>]=] .. xml(title) .. [=[</title>
<style type="text/css">
h1.title {font-size:1.55em; margin:.35em 0; text-align:left;}
p.byline,p.deck,p.source {text-indent:0; text-align:left; margin:.55em 0;}
p.byline,p.source {font-size:.84em;} p.deck {font-style:italic;}
img {max-width:100%;height:auto;} blockquote {margin:1em; font-style:italic;}
pre {white-space:pre-wrap;} h2,h3 {page-break-after:avoid;}
</style></head><body><p class="byline">]=] .. xml(meta) .. '</p><h1 class="title">' .. xml(title) .. "</h1>" .. (subtitle ~= "" and '<p class="deck">' .. xml(
        subtitle
    ) .. "</p>" or "") .. (author ~= publication and '<p class="byline">' .. xml(author) .. "</p>" or "") .. "<hr />" .. content .. (url and '<p class="source"><a href="' .. xml(
        url
    ) .. '">View original on Substack</a></p>' or "") .. "</body></html>"
    local toc, manifest = {}, {}
    local function point(n, name, anchor)
        toc[#toc + 1] = string.format(
            '<navPoint id="n%d" playOrder="%d"><navLabel><text>%s</text></navLabel><content src="article.xhtml%s"/></navPoint>',
            n,
            n,
            xml(name),
            anchor
        )
    end
    point(1, title, "")
    for j, h in ipairs(heads) do
        point(j + 1, h.name, "#" .. xml(h.id))
    end
    for _, img in ipairs(ordered) do
        if img.used then
            manifest[#manifest + 1] = '<item id="'
                .. img.id
                .. '" href="'
                .. img.path
                .. '" media-type="'
                .. img.mime
                .. '"/>'
        end
    end
    local tmp = path .. ".part"
    local archive = require("ffi/archiver")
    local writer = archive.Writer:new({})
    local function add(n, s)
        assert(writer:addFileFromMemory(n, s, 946684800))
    end
    local ok, err = pcall(function()
        assert(writer:open(tmp, "epub"))
        assert(writer:setZipCompression("store"))
        add("mimetype", "application/epub+zip")
        assert(writer:setZipCompression("deflate"))
        add(
            "META-INF/container.xml",
            [[<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>]]
        )
        add(
            "OEBPS/content.opf",
            [[<package xmlns="http://www.idpf.org/2007/opf" xmlns:dc="http://purl.org/dc/elements/1.1/" unique-identifier="bookid" version="2.0"><metadata><dc:identifier id="bookid">]]
                .. uid
                .. "</dc:identifier><dc:title>"
                .. xml(title)
                .. "</dc:title><dc:creator>"
                .. xml(author)
                .. "</dc:creator><dc:publisher>"
                .. xml(publication)
                .. [[</dc:publisher><dc:language>]]
                .. xml(m.language or p.language or "en")
                .. [[</dc:language><dc:subject>Substack</dc:subject><dc:subject>]]
                .. xml(Topics.infer(record))
                .. [[</dc:subject></metadata><manifest><item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/><item id="post" href="article.xhtml" media-type="application/xhtml+xml"/>]]
                .. table.concat(manifest)
                .. [[</manifest><spine toc="ncx"><itemref idref="post"/></spine></package>]]
        )
        add(
            "OEBPS/toc.ncx",
            [[<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1"><head><meta name="dtb:uid" content="]]
                .. uid
                .. [["/><meta name="dtb:depth" content="1"/><meta name="dtb:totalPageCount" content="0"/><meta name="dtb:maxPageNumber" content="0"/></head><docTitle><text>]]
                .. xml(title)
                .. "</text></docTitle><navMap>"
                .. table.concat(toc)
                .. "</navMap></ncx>"
        )
        add("OEBPS/article.xhtml", article)
        for _, img in ipairs(ordered) do
            if img.used then
                add("OEBPS/" .. img.path, img.data)
            end
        end
    end)
    writer:close()
    if not ok then
        os.remove(tmp)
        error(err or "Could not write EPUB")
    end
    local verify = archive.Reader:new({})
    local valid = verify:open(tmp)
    if valid then
        local names = {}
        for e in verify:iterate() do
            names[e.path] = true
        end
        valid = not verify.err
            and names["OEBPS/article.xhtml"]
            and names["OEBPS/content.opf"]
            and names["mimetype"]
        verify:close()
    end
    if not valid then
        os.remove(tmp)
        error("EPUB verification failed")
    end
    assert(os.rename(tmp, path))
    return path
end
return Native
