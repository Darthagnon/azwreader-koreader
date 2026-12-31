local DocumentRegistry = require("document/documentregistry")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local LegacyAZWDocument = require("legacyazwdocument")
local AZW3Document = require("azw3document")

local AZWReader = WidgetContainer:extend{
    name = "azwreader",
    fullname = "AZW/KF8/KFX Reader",
}

function AZWReader:init()
    -- .azw may be legacy MOBI6 rather than KF8. Handle the container ourselves
    -- so EXTH metadata/covers are available even when the payload is encrypted.
    DocumentRegistry:addProvider("azw", "application/vnd.amazon.ebook", LegacyAZWDocument, 120)
    DocumentRegistry:addProvider("azw", "application/x-mobipocket-ebook", LegacyAZWDocument, 120)
    DocumentRegistry:addProvider("azw", "application/vnd.amazon.mobi8-ebook", LegacyAZWDocument, 120)
    DocumentRegistry:addProvider("azw", "application/x-mobi8-ebook", LegacyAZWDocument, 120)

    -- Standalone AZW3/KF8 uses the Calibre-style reconstruction path.
    DocumentRegistry:addProvider("azw3", "application/vnd.amazon.mobi8-ebook", AZW3Document, 120)
    DocumentRegistry:addProvider("kfx", "application/vnd.amazon.kfx", LegacyAZWDocument, 120)
    DocumentRegistry:addProvider("kfx", "application/octet-stream", LegacyAZWDocument, 120)
    DocumentRegistry:addProvider("azw8", "application/vnd.amazon.kfx", LegacyAZWDocument, 120)
end

local function applyComicStyle(plugin)
    local doc = plugin.ui and plugin.ui.document
    if not doc or not doc.getComicCSS or not (doc._azw_info and doc._azw_info.is_comic) then return false end
    -- Zero top/bottom page margins so pure-comic images fill the full screen height.
    local m = doc._document:getPageMargins() or {}
    local ml, mr = m.left or m[1] or 0, m.right or m[3] or 0
    doc:setPageMargins(ml, 0, mr, 0)
    doc:setStatusLineProp(1) -- 1 = top status bar disabled in CREngine
    local typeset = plugin.ui.typeset
    local css_file = (typeset and typeset.css) or doc.default_css or "./data/epub.css"
    local tweaks = (plugin.ui.styletweak and plugin.ui.styletweak:getCssText()) or nil
    doc._reserve_top = 0
    doc._reserve_bottom = 0
    doc:setStyleSheet(css_file, doc:getComicCSS(tweaks))
    return true
end

-- Inject comic margins + CSS before the initial render so CREngine only lays
-- out once (avoids a full second doc:render() + visible flash after first paint).
function AZWReader:onPreRenderDocument()
    applyComicStyle(self)
    return false
end

function AZWReader:_applyComicCSS()
    if not applyComicStyle(self) then return end
    if not self.ui.rolling then return end
    self.ui.rolling:onUpdatePos()
    -- Image-only layout change does not affect text bookmarks (1 part = 1 page),
    -- so don't nag with ReaderRolling's "fully reload document" ConfirmBox.
    UIManager:unschedule(self.ui.rolling.onCheckDomStyleCoherence)
end

function AZWReader:onSetPageMargins()
    local doc = self.ui and self.ui.document
    -- Before first render, onPreRenderDocument already applies margins + CSS together.
    if doc and doc.been_rendered and doc._azw_info and doc._azw_info.is_comic then
        -- Apply margins/CSS synchronously; ReaderTypeset already queued an UpdatePos event.
        applyComicStyle(self)
        UIManager:unschedule(self.ui.rolling and self.ui.rolling.onCheckDomStyleCoherence)
    end
    return false
end

return AZWReader
