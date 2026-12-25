-- Shared physical-radio drawing and frame lifecycle for the Radio OS window.
-- Page-specific presentation lives in PsychopatzRadioOSWindow_Pages.

PsychopatzCore = PsychopatzCore or {}
local OS = PsychopatzCore.RadioOS
local Manifest = require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioRuntimeManifest"
local Text = require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSTranslation"
local Window = OS.Window
require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSWindow_Layout"

local function text(value, fallback)
    value = tostring(value or "")
    return value ~= "" and value or fallback
end

local function snap(value)
    return math.floor((tonumber(value) or 0) + 0.5)
end

local function scaledRect(source, scale)
    source = source or {}
    scale = tonumber(scale) or 1
    return {
        x = snap((tonumber(source.x) or 0) * scale),
        y = snap((tonumber(source.y) or 0) * scale),
        w = math.max(1, snap((tonumber(source.w) or 1) * scale)),
        h = math.max(1, snap((tonumber(source.h) or 1) * scale)),
    }
end

Window.RenderInternal = {
    text = text,
    snap = snap,
    scaledRect = scaledRect,
}

function Window:screenRect()
    local lcd = self.skin and self.skin.lcd or {}
    return scaledRect(lcd.content or lcd.backing or lcd.aperture, self.scale)
end

function Window:lcdBackdropRect()
    local lcd = self.skin and self.skin.lcd or {}
    return scaledRect(lcd.aperture or lcd.backing or lcd.content, self.scale)
end

function Window:visibleBodyRect()
    local wx = tonumber(self.getX and self:getX() or self.x) or 0
    local wy = tonumber(self.getY and self:getY() or self.y) or 0
    local ww = tonumber(self.getWidth and self:getWidth() or self.width) or 300
    local wh = tonumber(self.getHeight and self:getHeight() or self.height) or 420
    local cb = self.skin and self.skin.contentBounds or nil
    if type(cb) == "table" and tonumber(cb.w) and tonumber(cb.h) then
        local r = scaledRect(cb, self.scale)
        return { x = wx + r.x, y = wy + r.y, w = r.w, h = r.h }
    end
    return { x = wx, y = wy, w = ww, h = wh }
end

function Window:controlRect(name)
    for _, control in ipairs(self.skin and self.skin.interactiveComponents or {}) do
        if control.id == name then return scaledRect(control.hitbox, self.scale) end
    end
    return nil
end

function Window:isInside(rect, x, y)
    return rect and x >= rect.x and y >= rect.y
        and x <= rect.x + rect.w and y <= rect.y + rect.h
end

function Window:hitControl(x, y)
    for _, control in ipairs(self.skin and self.skin.interactiveComponents or {}) do
        if self:isInside(scaledRect(control.hitbox, self.scale), x, y) then
            return control.id
        end
    end
    return nil
end

function Window:atlasTexture(path)
    if not path or not getTexture then return nil end
    if self._textures[path] == nil then
        self._textures[path] = getTexture(path)
    end
    return self._textures[path]
end

function Window:preloadComponentTextures()
    local skin = self.skin
    if not skin or self._preloadedSkinID == skin.id then return end
    self._preloadedSkinID = skin.id
    for _, component in ipairs(skin.components or {}) do
        for _, state in pairs(component.states or {}) do
            if type(state) == "table" and type(state.image) == "string" then
                self:atlasTexture(state.image)
            end
        end
    end
end

function Window:spriteDefinition(id)
    local path, rect = Manifest.GetIcon(id)
    return path, rect, nil
end

function Window:drawSprite(id, x, y, width, height, alpha)
    local path, rect = self:spriteDefinition(id)
    local texture = path and self:atlasTexture(path) or nil
    if not texture or not rect or not self.drawSubTexture then return false end
    self:drawSubTexture(texture, rect.x, rect.y, rect.w, rect.h,
        snap(x), snap(y), math.max(1, snap(width)), math.max(1, snap(height)),
        tonumber(alpha) or 1, 1, 1, 1)
    return true
end

function Window:drawAsset(entry, alpha)
    if type(entry) ~= "table" or type(entry.image) ~= "string"
        or (not self.drawTextureScaled and not self.drawSubTexture)
    then
        return false
    end
    local texture = self:atlasTexture(entry.image)
    if not texture then return false end
    local scale = tonumber(self.scale) or 1
    local canvas = self.skin and self.skin.canvas or {}
    local sourceWidth = tonumber(canvas.width) or 1
    local sourceHeight = tonumber(canvas.height) or 1
    local textureWidth = texture.getWidth and texture:getWidth() or sourceWidth
    local textureHeight = texture.getHeight and texture:getHeight() or sourceHeight
    local x = snap((tonumber(entry.x) or 0) * scale)
    local y = snap((tonumber(entry.y) or 0) * scale)
    local width = snap(textureWidth * scale)
    local height = snap(textureHeight * scale)
    if textureWidth == sourceWidth and textureHeight == sourceHeight and x == 0 and y == 0 then
        width = self.getWidth and self:getWidth() or snap(sourceWidth * scale)
        height = self.getHeight and self:getHeight() or snap(sourceHeight * scale)
    end
    if self.drawTextureScaled then
        self:drawTextureScaled(texture, x, y, math.max(1, width),
            math.max(1, height), tonumber(alpha) or 1, 1, 1, 1)
    else
        self:drawSubTexture(texture, 0, 0, textureWidth, textureHeight,
            x, y, math.max(1, width), math.max(1, height),
            tonumber(alpha) or 1, 1, 1, 1)
    end
    return true
end

function Window:statusLine()
    if self.statusText then return self.statusText end
    if self.context.active then
        return Text.Get("UI_PsychopatzCore_Radio_Ready", "RADIO READY")
    end
    return Text.Format("UI_PsychopatzCore_Radio_Status", "RADIO %s",
        string.upper(text(self.context.reason, "UNKNOWN")))
end

function Window:prerender()
    local diagnostics = OS.Diagnostics
    local performanceToken = diagnostics and diagnostics.BeginFrame
        and diagnostics.BeginFrame(self, "prerender") or nil
    if self.stepPresentation then self:stepPresentation() end
    if self.stepAutoScan then self:stepAutoScan() end
    if self.updateAmbientRadioFlavor then self:updateAmbientRadioFlavor() end
    if self.refreshPowerState then self:refreshPowerState(false) end
    if self.reconcileScreenGeometry then self:reconcileScreenGeometry() end
    if self.applyPresentationClip then self:applyPresentationClip() end
    ISPanel.prerender(self)
    if self._closed then
        if diagnostics and diagnostics.EndFrame then
            diagnostics.EndFrame(self, performanceToken)
        end
        return
    end
    self:drawShell()
    if self.updateKnobHold then self:updateKnobHold() end
    self:drawLCDOverlays()
    self:drawScreen()
    self:layoutPortrait()
    local convo = PsychopatzCore and PsychopatzCore.Conversation or nil
    local inline = convo and convo.Inline or nil
    if inline and type(inline.SyncToRadio) == "function" then
        inline.SyncToRadio(self)
    end
    if diagnostics and diagnostics.EndFrame then
        diagnostics.EndFrame(self, performanceToken)
    end
end

function Window:render()
    local diagnostics = OS.Diagnostics
    local performanceToken = diagnostics and diagnostics.BeginFrame
        and diagnostics.BeginFrame(self, "render") or nil
    if self._closed then
        if diagnostics and diagnostics.EndFrame then
            diagnostics.EndFrame(self, performanceToken)
        end
        return
    end
    local screen = self:screenRect()
    local clipped = false
    if self.setStencilRect then
        self:setStencilRect(screen.x, screen.y, screen.w, screen.h)
        clipped = true
    end
    local ok, result = pcall(ISPanel.render, self)
    if clipped and self.clearStencilRect then self:clearStencilRect() end
    if not ok then
        print("[PsychopatzCore][RadioOS] portrait render failed: " .. tostring(result))
    end
    self:drawControls()
    self:drawCompositorDebug()
    if diagnostics and diagnostics.EndFrame then
        diagnostics.EndFrame(self, performanceToken)
    end
end

require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSWindow_Renderer_Components"
require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSWindow_Renderer_Screen"
require "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSWindow_Pages"

return Window
