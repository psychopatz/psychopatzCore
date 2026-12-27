PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.UI = PsychopatzCore.UI or {}

local UI = PsychopatzCore.UI
local Resolver = UI.ImageResolver or {}
UI.ImageResolver = Resolver
local PATH_CACHE = {}
local ITEM_TEXTURE_CACHE = {}
local ITEM_INSTANCE_CACHE = {}

local function safeCall(target, methodName, ...)
    if not target then return nil end

    local okMethod, method = pcall(function()
        return target[methodName]
    end)
    if not okMethod or not method then return nil end

    local ok, value = pcall(method, target, ...)
    return ok and value or nil
end

local function isUsableTexture(texture)
    if not texture or type(texture) == "string" then return false end

    -- getItemTex() can return PZ's question-mark texture for an item whose
    -- normal texture is not registered.  Treat that as a miss so the script
    -- icon and InventoryItemFactory fallbacks still get a chance to resolve
    -- the actual item art.
    local name = safeCall(texture, "getName")
    if name then
        name = string.lower(tostring(name))
        name = string.gsub(name, "\\", "/")
        name = string.gsub(name, "^.*/", "")
        name = string.gsub(name, "%.png$", "")
        if name == "question_on" or name == "question_highlight"
            or name == "questionmark" or name == "question_mark"
        then
            return false
        end
    end
    return true
end

local function textureFromPath(path)
    path = tostring(path or "")
    if path == "" then return nil end
    local cached = PATH_CACHE[path]
    if cached ~= nil then return cached ~= false and cached or nil end
    if tryGetTexture then
        local texture = tryGetTexture(path)
        texture = isUsableTexture(texture) and texture or nil
        if texture then
            PATH_CACHE[path] = texture
            return texture
        end
    end
    if getTexture then
        local texture = getTexture(path)
        texture = isUsableTexture(texture) and texture or nil
        if texture then
            PATH_CACHE[path] = texture
            return texture
        end
    end
    PATH_CACHE[path] = false
    return nil
end

local function coerceTexture(value)
    if type(value) == "string" then
        return textureFromPath(value)
    end
    return isUsableTexture(value) and value or nil
end

local function appendUnique(list, value)
    value = tostring(value or "")
    if value == "" then return end

    for _, existing in ipairs(list) do
        if existing == value then return end
    end
    list[#list + 1] = value
end

local function appendIconVariants(list, rawIcon)
    rawIcon = tostring(rawIcon or "")
    if rawIcon == "" then return end

    rawIcon = string.gsub(rawIcon, "^%s+", "")
    rawIcon = string.gsub(rawIcon, "%s+$", "")
    if rawIcon == "" then return end

    appendUnique(list, rawIcon)

    local iconName = string.gsub(rawIcon, "^media/textures/", "")
    iconName = string.gsub(iconName, "%.png$", "")
    appendUnique(list, iconName)

    local itemIcon = iconName
    if string.sub(itemIcon, 1, 5) ~= "Item_" then
        itemIcon = "Item_" .. itemIcon
    end
    appendUnique(list, itemIcon)
    appendUnique(list, "media/textures/" .. itemIcon .. ".png")
end

local function appendIconCollection(list, rawIcons)
    if not rawIcons then return end

    if type(rawIcons) == "string" then
        for rawIcon in string.gmatch(rawIcons, "([^;]+)") do
            appendIconVariants(list, rawIcon)
        end
        return
    end

    if type(rawIcons) == "table" then
        for _, rawIcon in ipairs(rawIcons) do
            appendIconVariants(list, rawIcon)
        end
        return
    end

    local size = tonumber(safeCall(rawIcons, "size")) or 0
    for index = 0, size - 1 do
        appendIconVariants(list, safeCall(rawIcons, "get", index))
    end
end

local function getScriptItem(fullType)
    local manager
    if type(getScriptManager) == "function" then
        manager = getScriptManager()
    end
    if not manager and ScriptManager and ScriptManager.instance then
        manager = ScriptManager.instance
    end
    if manager and type(manager.getItem) == "function" then
        return manager:getItem(fullType)
    end
    return nil
end

local function resolveWorldSpriteTexture(scriptItem)
    if not scriptItem then return nil end
    local worldSprite = safeCall(scriptItem, "getWorldObjectSprite")
    if type(worldSprite) ~= "string" or worldSprite == "" then return nil end

    -- Mirror vanilla Moveable.ReadFromWorldSprite: multi-tile furniture uses
    -- Item_Flatpack; single-tile furniture uses the world sprite's splitIcon().
    local spriteMgr = IsoSpriteManager and IsoSpriteManager.instance or nil
    local spr = spriteMgr and safeCall(spriteMgr, "getSprite", worldSprite) or nil
    if not spr and spriteMgr and spriteMgr.namedMap then
        spr = safeCall(spriteMgr.namedMap, "get", worldSprite)
    end
    if spr and safeCall(spr, "getSpriteGrid") ~= nil then
        local flatpack = textureFromPath("Item_Flatpack")
        if flatpack then return flatpack end
    end

    local sprTex = textureFromPath(worldSprite)
    if sprTex then
        local split = safeCall(sprTex, "splitIcon")
        if isUsableTexture(split) then return split end
        return sprTex
    end
    return nil
end

local function resolveScriptItemTexture(fullType)
    local scriptItem = getScriptItem(fullType)
    if not scriptItem then return nil end

    local texture = coerceTexture(safeCall(scriptItem, "getNormalTexture"))
        or coerceTexture(safeCall(scriptItem, "getIconTexture"))
    if texture then return texture end

    texture = resolveWorldSpriteTexture(scriptItem)
    if texture then return texture end

    local icons = {}
    appendIconCollection(icons, safeCall(scriptItem, "getIcon"))
    appendIconCollection(icons, safeCall(scriptItem, "getIconsForTexture"))
    appendIconCollection(icons, safeCall(scriptItem, "getIconsForTextures"))
    appendIconCollection(icons, safeCall(scriptItem, "getClothingItem"))

    for _, icon in ipairs(icons) do
        texture = textureFromPath(icon)
        if texture then return texture end
    end
    return nil
end

local function createInventoryItem(fullType)
    local cached = ITEM_INSTANCE_CACHE[fullType]
    if cached ~= nil then return cached ~= false and cached or nil end

    local item
    local ok
    if InventoryItemFactory then
        if type(InventoryItemFactory.CreateItem) == "function" then
            -- The engine's Kahlua Java bridge can raise a raw Java exception
            -- instead of returning nil, so this probe stays guarded.
            local created
            ok, created = pcall(InventoryItemFactory.CreateItem, fullType)
            if ok then item = created end
        end
        if not item and InventoryItemFactory.instance then
            item = safeCall(InventoryItemFactory.instance, "CreateItem", fullType)
                or safeCall(InventoryItemFactory.instance, "instanceItem", fullType)
        end
    end
    if not item and type(instanceItem) == "function" then
        ok, item = pcall(instanceItem, fullType)
    end
    ITEM_INSTANCE_CACHE[fullType] = item or false
    return item
end

local function resolveInventoryItemTexture(fullType)
    local item = createInventoryItem(fullType)
    if not item then return nil end

    local icon = safeCall(item, "getIcon")
    local texture = coerceTexture(safeCall(item, "getTex"))
        or coerceTexture(safeCall(item, "getTexture"))
        or coerceTexture(icon)
    if texture then return texture end

    local icons = {}
    appendIconCollection(icons, icon)
    appendIconCollection(icons, safeCall(item, "getIconsForTexture"))
    for _, icon in ipairs(icons) do
        texture = textureFromPath(icon)
        if texture then return texture end
    end
    return nil
end

local function itemTextureFromType(fullType)
    fullType = tostring(fullType or "")
    if fullType == "" then return nil end
    local cached = ITEM_TEXTURE_CACHE[fullType]
    if cached ~= nil then return cached ~= false and cached or nil end

    local texture
    if type(getItemTex) == "function" then
        local ok, result = pcall(getItemTex, fullType)
        if ok then texture = coerceTexture(result) end
    end
    if texture then
        ITEM_TEXTURE_CACHE[fullType] = texture
        return texture
    end

    texture = resolveScriptItemTexture(fullType)
    if not texture then
        texture = resolveInventoryItemTexture(fullType)
    end
    if texture then
        ITEM_TEXTURE_CACHE[fullType] = texture
        return texture
    end

    ITEM_TEXTURE_CACHE[fullType] = false
    return nil
end

local function drawNativeItemIcon(element, fullType, x, y, width, height, alpha)
    if not element then return false end

    local okMethod, method = pcall(function()
        return element.drawItemIcon or element.DrawItemIcon
    end)
    if not okMethod or type(method) ~= "function" then return false end

    -- The item is cached only when texture resolution had to materialize it.
    -- Direct getItemTex() results can use the light-weight scaled draw path;
    -- this keeps normal catalog rows from allocating an inventory item just
    -- to render an already-resolved texture.
    local item = ITEM_INSTANCE_CACHE[fullType]
    if not item or item == false then return false end

    local texture = coerceTexture(safeCall(item, "getTex"))
        or coerceTexture(safeCall(item, "getTexture"))
    if not texture then
        return false
    end

    local ok = pcall(method, element, item, x, y, tonumber(alpha) or 1,
        width, height)
    return ok
end

local function nativeTexture(source)
    if not source or type(source) == "string" then return nil end
    if type(source.getIconTexture) == "function" then
        local ok, texture = pcall(source.getIconTexture, source)
        if ok and texture then return texture end
    end
    return nil
end

local function resolve(source)
    local sourceType = type(source)
    if not source then return nil end
    if sourceType == "string" then return textureFromPath(source) end
    if sourceType ~= "table" then
        if sourceType == "userdata" then
            return nativeTexture(source) or source
        end
        return nil
    end

    local directNative = nativeTexture(source)
    if directNative then return directNative end

    local direct = source.texture or source.iconTexture
        or source.imageTexture
    if direct then
        local texture = resolve(direct)
        if texture then return texture end
    end

    local nativeInfo = source.nativeObjectInfo or source.objectInfo
    local texture = nativeTexture(nativeInfo)
    if texture then return texture end

    local paths = { source.iconPath, source.imagePath, source.path,
        source.iconName, source.image }
    for _, path in ipairs(paths) do
        texture = resolve(path)
        if texture then return texture end
    end
    return nil
end

function Resolver.Resolve(source)
    return resolve(source)
end

function Resolver.ResolveItemTexture(fullType)
    return itemTextureFromType(fullType)
end

function Resolver.Draw(element, source, x, y, width, height, alpha)
    local texture = resolve(source)
    if not texture or not element
        or type(element.drawTextureScaledAspect) ~= "function"
    then return texture end
    element:drawTextureScaledAspect(texture, x, y, width, height,
        tonumber(alpha) or 1, 1, 1, 1)
    return texture
end

function Resolver.DrawItemIcon(element, fullType, x, y, width, height, alpha)
    local texture = itemTextureFromType(fullType)
    if not texture or not element then return texture end
    if drawNativeItemIcon(element, fullType, x, y, width, height, alpha) then
        return texture
    end
    if type(element.drawTextureScaledAspect) ~= "function" then
        return texture
    end
    element:drawTextureScaledAspect(texture, x, y, width, height,
        tonumber(alpha) or 1, 1, 1, 1)
    return texture
end

function Resolver.ClearCache()
    for key in pairs(PATH_CACHE) do PATH_CACHE[key] = nil end
    for key in pairs(ITEM_TEXTURE_CACHE) do ITEM_TEXTURE_CACHE[key] = nil end
    for key in pairs(ITEM_INSTANCE_CACHE) do ITEM_INSTANCE_CACHE[key] = nil end
end

return Resolver
