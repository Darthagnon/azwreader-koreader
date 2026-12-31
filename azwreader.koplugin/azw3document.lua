local CreDocument = require("document/credocument")
local Document = require("document/document")
local Extractor = require("kf8extractor")
local RenderImage = require("ui/renderimage")
local logger = require("logger")

local AZW3Document = CreDocument:extend{
    provider = "azwreader",
    provider_name = "AZW/KF8 Reader",
}

function AZW3Document:init()
    local original = self.file
    local ok, info = pcall(Extractor.extract, original)
    if not ok then
        error("AZW3 extraction failed: " .. tostring(info))
    end
    self._azw_info = info
    self._azw_render_file = info.html_path
    logger.info("AZW/KF8 Reader: rendering", original, "from", self._azw_render_file)
    CreDocument.init(self)
end

function AZW3Document:loadDocument(full_document)
    if not self._loaded then
        local only_metadata = full_document == false
        if self._document:loadDocument(self._azw_render_file, only_metadata) then
            self._loaded = true
        end
    end
    return self._loaded
end

-- Build the per-image width CSS appended to KOReader's stylesheet. It goes
-- through the user stylesheet (not embedded CSS), so it works even when the
-- reader's global "Embedded CSS" setting is off.
function AZW3Document:getComicCSS(appended_extra, reserve_top, reserve_bottom)
    local imgs = self._azw_info and self._azw_info.comic_images
    if not self._azw_info or not self._azw_info.is_comic or not imgs or #imgs == 0 then
        return appended_extra
    end
    local Screen = require("device").screen
    local m = self._document:getPageMargins() or {}
    local ml, mt = m.left or m[1] or 0, m.top or m[2] or 0
    local mr, mb = m.right or m[3] or 0, m.bottom or m[4] or 0
    local pw = Screen:getWidth() - ml - mr
    local ph = Screen:getHeight() - mt - mb
    if pw <= 0 or ph <= 0 then return appended_extra end
    -- Page height already excludes page margins and sits above the status bar;
    -- only subtract an actual header height if ReaderView reports one.
    reserve_top = reserve_top or self._reserve_top or 0
    reserve_bottom = reserve_bottom or self._reserve_bottom or 0
    local max_h = math.max(200, ph - reserve_top - reserve_bottom + 5)
    local rules = {}
    for i, d in ipairs(imgs) do
        local w, h = d[1], d[2]
        if w > 0 and h > 0 then
            -- Scale strictly to fit the page box so a page is never split in two,
            -- and use display:block to kill the inline baseline gap under images.
            local target_w = math.min(pw, max_h * w / h)
            local pct = target_w / pw * 100
            rules[#rules + 1] = string.format(".azwi%d{width:%.2f%%;height:auto;display:block;margin:0 auto}", i, pct)
        end
    end
    local layout = table.concat({
        "@page{margin:0}",
        "body{margin:0;padding:0}",
        ".azw-part{display:block;margin:0;padding:0;line-height:0;font-size:0;text-align:center;page-break-after:always}",
        ".azw-part:last-child{page-break-after:auto}",
        ".azw-part div{margin:0;padding:0;border:0;line-height:0;font-size:0}",
        "#panels{display:none}",
        "img{margin:0;padding:0;border:0;display:inline-block}",
        table.concat(rules, "\n"),
    }, "\n")
    return (appended_extra or "") .. "\n" .. layout
end


function AZW3Document:getToc()
    local source_toc = self._azw_info and self._azw_info.toc
    if not source_toc or #source_toc == 0 then
        return CreDocument.getToc(self)
    end

    -- Resolve the inline KF8 fragment anchors only after CREngine has built its
    -- DOM.  Returning both page and xpointer gives ReaderToc accurate chapter
    -- divisions as well as precise navigation without modifying book content.
    self:loadDocument()
    local toc = {}
    local last_page = 1
    for _, item in ipairs(source_toc) do
        local xp = item.anchor
        local page
        if xp and self:isXPointerInDocument(xp) then
            local ok, resolved = pcall(self.getPageFromXPointer, self, xp)
            if ok and type(resolved) == "number" and resolved > 0 then
                page = resolved
            end
        end

        -- A malformed target should not make KOReader reject the whole ToC.
        -- Keep ordering stable and use the previous valid page as a fallback.
        page = page or last_page
        if page < last_page then page = last_page end
        last_page = page
        toc[#toc + 1] = {
            title = item.title,
            depth = item.depth or 1,
            page = page,
            xpointer = xp,
        }
    end
    return toc
end

function AZW3Document:getDocumentProps()
    local props = CreDocument.getDocumentProps(self) or {}
    local meta = self._azw_info and self._azw_info.metadata or {}
    if meta.title and meta.title ~= "" then props.title = meta.title end
    if meta.author and meta.author ~= "" then props.authors = meta.author; props.author = meta.author end
    if meta.language and meta.language ~= "" then props.language = meta.language end
    if meta.publisher and meta.publisher ~= "" then props.publisher = meta.publisher end
    if meta.description and meta.description ~= "" then props.description = meta.description end
    return props
end

-- ZenOS may hand KOReader a cached metadata table. Fill missing author/title
-- fields from the AZW3 EXTH data even in that path.
function AZW3Document:getProps(cached_doc_metadata)
    local props = Document.getProps(self, cached_doc_metadata) or {}
    local meta = self._azw_info and self._azw_info.metadata or {}
    if (not props.title or props.title == "") and meta.title and meta.title ~= "" then props.title = meta.title end
    if (not props.authors or props.authors == "") and meta.author and meta.author ~= "" then props.authors = meta.author end
    if (not props.author or props.author == "") and meta.author and meta.author ~= "" then props.author = meta.author end
    if (not props.language or props.language == "") and meta.language and meta.language ~= "" then props.language = meta.language end
    if (not props.description or props.description == "") and meta.description and meta.description ~= "" then props.description = meta.description end
    return props
end

function AZW3Document:getCoverPageImage()
    local cover = self._azw_info and self._azw_info.cover_path
    if cover then
        local ok, image = pcall(function()
            return RenderImage:renderImageFile(cover, false, nil, nil)
        end)
        if ok and image then return image end
        logger.warn("AZW/KF8 Reader: failed to render cover", cover)
    end
    return CreDocument.getCoverPageImage(self)
end

return AZW3Document
