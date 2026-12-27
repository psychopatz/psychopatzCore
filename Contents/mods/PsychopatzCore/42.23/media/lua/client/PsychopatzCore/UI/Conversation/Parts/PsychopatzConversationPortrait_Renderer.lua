local Portrait = PsychopatzConversationPortrait
local Internal = Portrait.Internal
local Conversation = Internal.Conversation
local BannerRenderer = require "PsychopatzCore/UI/Components/PsychopatzFactionBannerRenderer"

function Internal.renderScreenEffects(part, contentAlpha, screenVariant)
    if screenVariant == "none" or contentAlpha <= 0.001 then return end
    local scanAlpha = screenVariant == "crt"
        and contentAlpha * 0.055 or contentAlpha * 0.025
    local scanY
    for scanY = 3, part.height - 4, 5 do
        part:drawRect(
            3,
            scanY,
            part.width - 7,
            1,
            scanAlpha,
            0.03,
            0.08,
            0.065
        )
    end
end

local function resolveCachedBanner(part, spec, context)
    local aid = (spec and spec.npcID) or (context and (context.actorID or context.npcID)) or nil
    local actorIDs = (aid and tostring(aid) ~= "") and { tostring(aid) } or nil
    if type(BannerRenderer.ResolveBannerCached) == "function" then
        return BannerRenderer.ResolveBannerCached(part, spec, context, actorIDs)
    end
    return BannerRenderer.ResolveBanner({
        factionKnown = (part.factionKnown == true)
            or (spec and spec.factionKnown == true)
            or (context and context.factionKnown == true),
        factionName = part.factionName
            or (spec and spec.factionName)
            or (context and context.factionName),
        factionPresentation = part.factionPresentation
            or (spec and spec.factionPresentation)
            or (context and context.factionPresentation),
        factionBanner = part.factionBanner
            or (spec and spec.factionBanner)
            or (context and context.factionBanner),
        factionColor = part.factionColor
            or (spec and spec.factionColor)
            or (context and context.factionColor),
        actorIDs = actorIDs,
    })
end

local function computeBannerLayout(part, contentAlpha, accent, info, plateY, plateHeight)
    if not info or contentAlpha <= 0.001 or (part.height or 0) < 120 then
        return nil
    end
    local compact = (part.height < 220) or (part.width < 220)
    local flagW = compact and 32 or 40
    local flagH = math.max(compact and 54 or 64, (plateHeight or 52) + 14)
    local reveal = tonumber(part.reveal) or 1
    local dropP = math.max(0, math.min(1, (reveal - 0.18) / 0.72))
    local env = part.backdropState and part.backdropState.env or nil
    local wind = math.max(0.15, math.min(1.0, tonumber(env and env.windIntensity) or 0.22))
    return {
        banner = info.banner,
        localX = 12,
        localY = plateY + 4,
        w = flagW,
        h = flagH,
        alpha = contentAlpha,
        dropProgress = dropP,
        wind = wind,
        accentColor = info.accentColor or accent,
        fallbackGlyph = info.glyph,
        useBannerBackground = true,
    }
end

function Internal.renderNameplate(part, contentAlpha, accent, bright, context, bannerInfo)
    if contentAlpha <= 0.001 or part.showNameplate == false then
        part._bannerOverlay = nil
        return
    end
    local plateHeight = math.max(48, math.min(62, part.height * 0.18))
    local plateY = part.height - plateHeight - 3
    -- The nameplate is part of the portrait feed content. Keeping
    -- its fill and accent with CONTENT lets the entire plate vanish
    -- without hiding the panel frame or affecting its layout.
    part:drawRect(
        3,
        plateY - 18,
        part.width - 7,
        18,
        contentAlpha * 0.35,
        0,
        0,
        0
    )
    part:drawRect(
        3,
        plateY,
        part.width - 7,
        plateHeight,
        contentAlpha * 0.91,
        0.012,
        0.030,
        0.025
    )
    part:drawRect(
        3,
        plateY,
        part.width - 7,
        2,
        contentAlpha * 0.92,
        accent.r,
        accent.g,
        accent.b
    )

    local layout = computeBannerLayout(part, contentAlpha, accent, bannerInfo, plateY, plateHeight)
    local hasBanner = layout ~= nil
    local factionName = tostring(
        (bannerInfo and bannerInfo.name ~= "" and bannerInfo.name)
        or (context and context.factionName)
        or ""
    )
    local factionRole = tostring(context and context.factionRole or "")
    local hasFaction = factionName ~= ""
    local textX = hasBanner and (layout.localX + layout.w + 12) or (hasFaction and 13 or 27)
    if not hasBanner and not hasFaction then
        part:drawRect(13, plateY + 13, 7, 7,
            contentAlpha, accent.r, accent.g, accent.b)
    end
    local nameFont = UIFont.MediumBold or UIFont.SmallBold or UIFont.Medium or UIFont.Small
    local maxTextW = math.max(36, (part.width or 120) - textX - 8)
    local layoutUtil = PsychopatzCore and PsychopatzCore.UI and PsychopatzCore.UI.Layout or nil
    local function fitText(str, font)
        if layoutUtil and type(layoutUtil.Ellipsize) == "function" then
            return layoutUtil.Ellipsize(str, font, maxTextW)
        end
        return str
    end
    local displayNpc = fitText(string.upper(tostring((context and context.npcName) or "NPC")),
        hasFaction and nameFont or UIFont.Small)
    part:drawText(
        displayNpc,
        textX,
        hasFaction and (plateY + 5) or (plateY + 8),
        bright.r,
        bright.g,
        bright.b,
        contentAlpha,
        hasFaction and nameFont or UIFont.Small
    )
    if hasFaction then
        local affiliation = string.upper(factionName)
        if factionRole ~= "" then
            affiliation = affiliation .. "  /  " .. string.upper(factionRole)
        end
        part:drawText(
            fitText(affiliation, UIFont.Small),
            textX,
            plateY + 28,
            bright.r * 0.88,
            bright.g * 0.88,
            bright.b * 0.88,
            contentAlpha * 0.85,
            UIFont.Small
        )
    end

    -- Hand off the banner to PsychopatzConversationView:render() so the
    -- swallowtail pennant hangs cleanly OUTSIDE the portrait box without
    -- clipping. Fall back to direct draw when rendered standalone (tests).
    if layout and part.owner and type(part.owner.renderBannerOverlay) == "function" then
        part._bannerOverlay = layout
    else
        part._bannerOverlay = nil
        if layout then
            BannerRenderer.DrawBanner(part, layout.banner, layout.localX, layout.localY,
                layout.w, layout.h, layout)
        end
    end
end

function Internal.renderFrame(part, panelAlpha, accent)
    if panelAlpha <= 0.001 then return end
    part:drawRectBorder(2, 2, part.width - 5, part.height - 5,
        panelAlpha * 0.75, accent.r, accent.g, accent.b)
end

function Internal.renderEditOverlay(part)
    if not part.editMode then return end
    part:drawRectBorder(
        0,
        0,
        part.width,
        part.height,
        0.98,
        0.30,
        0.82,
        1.0
    )
    part:drawRect(
        part.width - 14,
        part.height - 14,
        14,
        14,
        0.92,
        0.30,
        0.82,
        1.0
    )
end

function Internal.renderFactionBanner(part, contentAlpha, accent, spec, context)
    -- Kept as a thin helper so direct callers/tests reuse the cached resolver.
    local info = resolveCachedBanner(part, spec, context)
    if not info or contentAlpha <= 0.001 or (part.height or 0) < 120 then return nil end
    local plateHeight = math.max(48, math.min(62, part.height * 0.18))
    local plateY = part.height - plateHeight - 3
    local layout = computeBannerLayout(part, contentAlpha, accent, info, plateY, plateHeight)
    if layout then
        BannerRenderer.DrawBanner(part, layout.banner, layout.localX, layout.localY,
            layout.w, layout.h, layout)
    end
    return info
end

function Internal.render(part)
    if (part.reveal or 0) <= 0.18 then
        part._bannerOverlay = nil
        return
    end

    part:clearStencilRect()
    if part.parent and part.parent.psychopatzStencilActive == true
        and type(part.parent.setStencilRect) == "function"
    then
        part.parent:setStencilRect(0, 0, part.parent.width, part.parent.height)
    end
    local contentAlpha = part:getContentOpacity()
    local panelAlpha = part:getBackgroundOpacity()
    local accent = part:getAccentColor()
    local bright = Conversation.Theme.Brighten(accent, 0.34)
    local spec = part.owner and part.owner.spec or nil
    local context = spec and spec.context or {}
    local bannerInfo = contentAlpha > 0.001 and resolveCachedBanner(part, spec, context) or nil
    Internal.renderScreenEffects(
        part,
        contentAlpha,
        part:getScreenVariant()
    )
    Internal.renderFrame(part, panelAlpha, accent)
    Internal.renderNameplate(part, contentAlpha, accent, bright, context, bannerInfo)
    Internal.renderEditOverlay(part)
end

return Internal
