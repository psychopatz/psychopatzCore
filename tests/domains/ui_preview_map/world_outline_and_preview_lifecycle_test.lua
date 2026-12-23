-- @allow-fault-injection: isolated unit test for PsychopatzCore.WorldOutline priority lease stack and PC_PreviewOverlay onObjectsSynced/onSessionCleared lifecycle hooks
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("ui_preview_map.world_outline_and_preview_lifecycle", function()
    T.test("D0 PC_WorldOutline enforces priority leases, restores lower owners on clear, and cleans up per-owner without leaks", function()
        PsychopatzCore = {}
        local Outline = T.load("PsychopatzCore", "client", "PsychopatzCore/Preview/PC_WorldOutline.lua")

        local function makeTarget()
            local t = { highlighted = false, col = nil }
            function t:setOutlineHighlight(_, enabled)
                self.highlighted = enabled == true
            end
            function t:setOutlineHighlightCol(_, r, g, b, a)
                self.col = { r = r, g = g, b = b, a = a }
            end
            return t
        end

        local objA = makeTarget()
        local objB = makeTarget()
        local previewCol = { r = 1, g = 0.16, b = 0.45, a = 1 }
        local hoverCol = { r = 0.2, g = 0.9, b = 1, a = 1 }

        -- Preview hub outlines objA and objB at priority 50.
        T.equal(Outline.Set("preview_hub", 0, objA, previewCol, 50), true, "preview_hub acquires objA")
        T.equal(Outline.Set("preview_hub", 0, objB, previewCol, 50), true, "preview_hub acquires objB")
        T.equal(objA.highlighted, true, "objA highlighted")
        T.equal(objA.col.r, 1, "objA uses preview_hub color")
        T.equal(Outline.ActiveOwner(0, objA), "preview_hub", "preview_hub is active owner")

        -- Right-click context_hover (priority 90) preempts objA without disturbing objB.
        Outline.Set("context_hover", 0, objA, hoverCol, 90)
        T.equal(Outline.ActiveOwner(0, objA), "context_hover", "higher-priority context_hover preempts preview_hub")
        T.equal(objA.col.r, 0.2, "objA switches to hover color")
        T.equal(Outline.ActiveOwner(0, objB), "preview_hub", "objB remains preview_hub")

        -- Releasing context_hover cleanly restores preview_hub color on objA (never drops highlight).
        Outline.Clear("context_hover", 0, objA)
        T.equal(objA.highlighted, true, "objA stays highlighted by remaining lower owner")
        T.equal(Outline.ActiveOwner(0, objA), "preview_hub", "preview_hub restored as active owner")
        T.equal(objA.col.r, 1, "objA restored to preview_hub color")

        -- ClearOwner("preview_hub") turns off both objects cleanly.
        local cleared = Outline.ClearOwner("preview_hub", 0)
        T.equal(cleared, 2, "ClearOwner clears both preview_hub objects")
        T.equal(objA.highlighted, false, "objA outline disabled")
        T.equal(objB.highlighted, false, "objB outline disabled")
        T.equal(Outline.ActiveOwner(0, objA), nil, "no lingering owner on objA")
    end)

    T.test("D4 PC_PreviewOverlay invokes provider onObjectsSynced and onSessionCleared lifecycle hooks", function()
        PsychopatzCore = {}
        local Preview = T.load("PsychopatzCore", "client", "PsychopatzCore/Preview/PC_Preview.lua")
        local syncedCount = 0
        local clearedCount = 0

        local okReg = Preview.RegisterProvider({
            id = "test.outline.provider",
            title = "Outline Provider",
            getSettings = function() return { showTest = true } end,
            getSettingsRevision = function() return "1" end,
            objectVisible = function() return true end,
            onObjectsSynced = function(objs, _, enabled)
                if enabled then syncedCount = #objs end
            end,
            onSessionCleared = function()
                clearedCount = clearedCount + 1
            end,
            layers = {
                { id = "test", title = "Test", kind = "object", settingKey = "showTest", priority = 50 },
            },
        })
        T.equal(okReg, true, "provider registers with outline lifecycle callbacks")

        _G.getSpecificPlayer = function() return { getPlayerNum = function() return 0 end } end
        Preview.SetSnapshot("test.outline.provider", {
            status = "READY",
            objects = {
                { id = "obj1", x = 10, y = 10, z = 0, facts = {} },
                { id = "obj2", x = 12, y = 10, z = 0, facts = {} },
            },
            zones = {},
        })
        Preview.SetEnabled("test.outline.provider", true)
        Preview.Render()
        T.equal(syncedCount, 2, "onObjectsSynced receives rendered objects when overlay builds render plan")

        Preview.SetEnabled("test.outline.provider", false)
        T.truthy(clearedCount >= 1, "disabling overlay triggers onSessionCleared to release outlines")
    end)
end)

T.finish("ui_preview_map.world_outline_and_preview_lifecycle")
