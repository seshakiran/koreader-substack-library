-- Minimal stand-ins for the device. File, SQLite and ZIP calls go to Python.
package.path = "substack.koplugin/?.lua"
local m = package.loaded
m.gettext = function(x)
    return x
end
m.json = { encode = encode_json, decode = decode_json }
m.logger = {
    warn = function(_, why)
        error(why or "unexpected warning")
    end,
}
m["ffi/util"] = {
    realpath = function(p)
        return p
    end,
}
m.datastorage = {
    getSettingsDir = function()
        return root
    end,
}
m["libs/libkoreader-lfs"] = {
    attributes = attributes,
    mkdir = mkdir,
    dir = function(p)
        local files = ls(p)
        local i = 0
        return function()
            i = i + 1
            return files[i]
        end
    end,
}
m.util = { htmlEntitiesToUtf8 = decode_entities }
m["ffi/archiver"] = {
    Writer = {
        new = function()
            local method
            return {
                open = function(_, path, k)
                    assert(k == "epub")
                    begin_zip(path)
                    return true
                end,
                setZipCompression = function(_, s)
                    method = s
                    return true
                end,
                addFileFromMemory = function(_, n, data)
                    add_entry(n, data, method)
                    return true
                end,
                close = function()
                    end_zip()
                end,
            }
        end,
    },
    Reader = {
        new = function()
            return {
                open = function()
                    return true
                end,
                iterate = function()
                    local list = entries()
                    local i = 0
                    return function()
                        i = i + 1
                        local k = list[i]
                        if k then
                            return { path = k }
                        end
                    end
                end,
                close = function() end,
            }
        end,
    },
}
m["lua-ljsqlite3/init"] = {
    open = function()
        return {
            close = function() end,
            exec = function(_, query)
                sql(query)
            end,
            prepare = function(_, query)
                local args = {}
                return {
                    bind = function(self, ...)
                        args = { ... }
                        return self
                    end,
                    close = function() end,
                    step = function()
                        return sql(query, unpack(args))[1]
                    end,
                    rows = function()
                        local rows = sql(query, unpack(args))
                        local i = 0
                        return function()
                            i = i + 1
                            return rows[i]
                        end
                    end,
                }
            end,
        }
    end,
}
m.readhistory = {
    removeItemByPath = function(_, path)
        removed = path
    end,
}
local Widget = {}
function Widget:extend(proto)
    return setmetatable(proto or {}, { __index = self })
end
function Widget:new(opts)
    local object = self:extend(opts)
    if object.init then
        object:init()
    end
    return object
end
m["ui/widget/container/widgetcontainer"] = Widget
m["ui/widget/container/inputcontainer"] = Widget
m["ui/event"] = {
    new = function(_, name, ...) return { handler = "on" .. name, args = { ... } } end,
}
m["ui/geometry"] = Widget
m["ui/gesturerange"] = Widget
-- KOReader places modal windows above every ordinary dialog, regardless of
-- show order. A dialog behind a full-screen feed cannot receive the next tap.
local layers = { normal = {}, modal = {} }
local function current()
    shown = layers.modal[#layers.modal] or layers.normal[#layers.normal]
end
m["ui/uimanager"] = {
    show = function(_, o)
        local layer = o.modal and layers.modal or layers.normal
        layer[#layer + 1] = o
        current()
    end,
    close = function(_, o)
        if o.onCloseWidget then
            o:onCloseWidget()
        end
        local layer = o.modal and layers.modal or layers.normal
        for i = #layer, 1, -1 do
            if layer[i] == o then
                table.remove(layer, i)
            end
        end
        current()
    end,
    scheduleIn = function() end,
    broadcastEvent = function(_, event)
        if active_plugin and active_plugin[event.handler] then
            active_plugin[event.handler](active_plugin, unpack(event.args))
        end
    end,
    setDirty = function() end,
    forceRePaint = function() end,
    nextTick = function(_, cb)
        cb()
    end,
}
m["ui/widget/infomessage"] = Widget:extend({ modal = true })
m["ui/widget/confirmbox"] = Widget:extend({ modal = true })
m["ui/widget/buttondialog"] = Widget
m["ui/widget/menu"] = Widget
m["ui/widget/inputdialog"] = Widget:extend({
    onShowKeyboard = function(self)
        self.keyboard_open = true
    end,
    getInputValue = function(self)
        return self.input
    end,
})
m["ui/network/manager"] = {
    isConnected = function()
        return online
    end,
}
m["apps/filemanager/filemanagerutil"] = {
    getHomeFolder = function()
        return "/books"
    end,
    openFile = function(_, path, _, flag)
        opened = path
        assert(flag)
    end,
}
m["device/input"] = { group = { Back = { "Back" } } }
W, H, S = 1236, 1648, 2.75
m.device = {
    screen = {
        getWidth = function()
            return W
        end,
        getHeight = function()
            return H
        end,
        scaleBySize = function(_, n)
            return math.floor(n * S + 0.5)
        end,
    },
}
m["ui/font"] = {
    getFace = function(_, f, s)
        return { size = s * S }
    end,
}
bb = { COLOR_BLACK = 0, COLOR_WHITE = 255, COLOR_DARK_GRAY = 60, COLOR_LIGHT_GRAY = 180 }
bb.paintRect = function(_, x, y, w, h)
    assert(x >= -1 and y >= -1 and x + w <= W + 1 and y + h <= H + 1 and h > 0 and w > 0)
end
bb.paintBorder = bb.paintRect
m["ffi/blitbuffer"] = bb
local Text = Widget:extend({})
function Text:getSize()
    return {
        w = self.width or math.min(self.max_width or W, #self.text * self.face.size * 0.51),
        h = self.height or self.face.size * 1.25,
    }
end
function Text:paintTo(b, x, y)
    local sz = self:getSize()
    b:paintRect(x, y, sz.w, sz.h)
end
function Text:free() end
m["ui/widget/textwidget"] = Text
m["ui/widget/textboxwidget"] = Text
m["ui/widget/iconwidget"] = Text
m.dispatcher = {
    registerAction = function(_, id, spec)
        assert((id == "substack_open" or id == "substack_save_bookorbit") and spec.general)
    end,
}
-- Exercise the plugin's actual transport logic against a simulated TLS peer.
m["ssl.https"] = {
    TIMEOUT = 60,
    tcp = function(params)
        assert(params.verify == "peer" and params.cafile == "data/ca-bundle.crt")
        return function()
            local cert = {
                extensions = function()
                    return {
                        ["2.5.29.17"] = {
                            dNSName = names or { "substack.com", "*.substack.com", "*.substackcdn.com" },
                        },
                    }
                end,
            }
            return {
                connect = function()
                    return 1
                end,
                sock = {
                    getpeercertificate = function()
                        return cert
                    end,
                },
            }
        end
    end,
}
calls = 0
m["socket.http"] = {
    request = function(opts)
        assert(not opts.redirect and opts.method == "GET")
        local host = opts.url:match("^https://([^/]+)/")
        local accepted = opts.create():connect(host, 443)
        if not accepted then
            return nil, "certificate"
        end
        calls = calls + 1
        local status, data, location = respond(opts.url, opts.headers.Cookie)
        if not opts.sink(data) then
            return nil, "size"
        end
        return 1, status, { location = location }
    end,
}
