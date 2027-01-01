local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("social_conversation.conversation_text_reveal_and_lipsync", function()
    T.test("word_slicing_and_zero_reflow_markdown_draw_with_cursor", function()
        T.addPackagePaths()
        local Markdown = require("PsychopatzCore/Text/PsychopatzMarkdown")
        local TextReveal = require("PsychopatzCore/UI/Conversation/PsychopatzConversationTextReveal")

        local s1, u1, cap1 = TextReveal.SliceTextWords("Hello world from Knox", 2)
        T.equal(s1, "Hello world", "slices strictly to 2 words")
        T.equal(u1, 2, "counts 2 words")
        T.equal(cap1, true, "reports limit reached")

        local sAll, uAll, capAll = TextReveal.SliceTextWords("Hello world", 5)
        T.equal(sAll, "Hello world", "returns full string under budget")
        T.equal(uAll, 2, "counts actual words")
        T.equal(capAll, false, "reports not capped")

        local lines = Markdown.Wrap("*glances back* Keep **quiet** right now!", 260, function(v) return #v * 7 end)
        local drawnTexts = {}
        local drawnRects = {}
        local fakePanel = {
            drawText = function(_, txt, x, y)
                drawnTexts[#drawnTexts + 1] = { text = txt, x = x, y = y }
            end,
            drawRect = function(_, x, y, w, h)
                drawnRects[#drawnRects + 1] = { x = x, y = y, w = w, h = h }
            end,
        }
        TextReveal.DrawFormattedLines(
            fakePanel,
            lines,
            10, 20, 16, 0, 200,
            { r = 1, g = 1, b = 1 },
            { r = 0.3, g = 0.9, b = 0.7 },
            1.0,
            3,
            true,
            0,
            function(v) return #v * 7 end
        )
        local joined = ""
        for i = 1, #drawnTexts do
            joined = joined .. drawnTexts[i].text
        end
        T.truthy(string.find(joined, "glances back", 1, true) ~= nil, "stage text rendered cleanly without raw asterisks")
        T.truthy(string.find(joined, "Keep", 1, true) ~= nil, "3rd word drawn")
        T.truthy(string.find(joined, "quiet", 1, true) == nil, "4th word hidden while budget is 3")
        T.equal(#drawnRects, 1, "blinking accent bar cursor drawn at streaming tip")
    end)

    T.test("text_reveal_drives_1to1_emotive_lipsync_on_portrait_and_world_body", function()
        T.addPackagePaths()
        local TextReveal = require("PsychopatzCore/UI/Conversation/PsychopatzConversationTextReveal")
        local Facial = require("PsychopatzCore/Performance/PsychopatzPerformanceFacial")
        Facial.Reset()

        local portraitEvents = {}
        local fakePortrait = {
            setFacialMouthOverride = function(_, mouth, isStage)
                portraitEvents[#portraitEvents + 1] = { kind = "mouth", mouth = mouth, stage = isStage }
            end,
            stopFacialSpeech = function()
                portraitEvents[#portraitEvents + 1] = { kind = "stop" }
            end,
        }

        local fakeBody = {
            isFemale = function() return false end,
            isDead = function() return false end,
            hasActiveModel = function() return true end,
            getHumanVisual = function() return nil end,
        }

        local state = TextReveal.Start({
            text = "*grins warmly* Hey! We made it!",
            feeling = "happy",
            feelingIntensity = "moderate",
        }, {
            now = 1000,
            wordsPerSec = 15,
            portrait = fakePortrait,
            body = fakeBody,
        })

        -- Before any UI render ticks it, headless Session must NOT stall!
        T.equal(TextReveal.IsHoldingSession(state, 1010), false, "unrendered reveal never deadlocks headless Session")

        -- First rendered frame anchors at t=2000 (inside *grins warmly* stage direction)
        local w0, m0, speaking0, isStage0, done0 = TextReveal.Sample(state, 2000)
        T.equal(w0, 1, "first word revealed")
        T.equal(m0, "smile", "stage direction holds happy resting smile")
        T.equal(speaking0, true, "reveal active")
        T.equal(isStage0, true, "stage flag true")
        T.equal(done0, false, "not done yet")
        T.equal(TextReveal.IsHoldingSession(state, 2020), true, "active rendered reveal holds Session cleanly")

        -- Advance into spoken words ("Hey! We made it!")
        local sawSmileOpen = false
        for t = 2100, 3200, 40 do
            local _, m, _, stg, done = TextReveal.Sample(state, t)
            if not stg and (m == "smile_open" or m == "talk_half") then
                sawSmileOpen = true
            end
            if done then break end
        end
        T.truthy(sawSmileOpen, "spoken words drove emotive happy mouth shapes")

        -- Complete / click-to-skip closes mouth and releases Session hold
        local state2 = TextReveal.Start({ text = "Watch out right now!", feeling = "angry", feelingIntensity = "strong" }, {
            now = 5000,
            wordsPerSec = 15,
            portrait = fakePortrait,
        })
        TextReveal.Sample(state2, 5000)
        T.equal(TextReveal.IsHoldingSession(state2, 5020), true, "second reveal holds while streaming")
        T.equal(TextReveal.Complete(state2), true, "click-to-skip completes active reveal")
        T.equal(state2.visibleWords, state2.totalWords, "all words revealed on skip")
        T.equal(TextReveal.IsHoldingSession(state2, 5030), false, "Session hold released immediately after skip")
        T.equal(portraitEvents[#portraitEvents].kind, "stop", "portrait mouth cleanly stopped on skip")
    end)

    T.test("settings_toggle_instant_mode_and_snappy_pre_delay", function()
        T.addPackagePaths()
        local TextReveal = require("PsychopatzCore/UI/Conversation/PsychopatzConversationTextReveal")
        local conv = PsychopatzCore.Conversation
        local prevSettings = conv.Settings
        local vals = { textRevealWordsPerSec = 0, textRevealCursor = false }
        conv.Settings = {
            Get = function(key, fallback)
                if vals[key] ~= nil then return vals[key] end
                return fallback
            end,
        }
        T.equal(TextReveal.IsEnabled(), false, "0 words/sec disables streaming (instant mode)")
        T.equal(TextReveal.IsCursorEnabled(), false, "cursor toggle respected")
        local instantState = TextReveal.Start({ text = "Instant message check." }, { now = 100 })
        T.equal(instantState.complete, true, "instant mode starts already complete")
        T.equal(instantState.visibleWords, 3, "instant mode shows all words immediately")

        vals.textRevealWordsPerSec = 18
        vals.textRevealCursor = true
        T.equal(TextReveal.IsEnabled(), true, "restored default streaming speed")
        T.equal(TextReveal.IsCursorEnabled(), true, "cursor toggle restored")
        conv.Settings = prevSettings
    end)
end)

T.finish("conversation_text_reveal_and_lipsync_test")
