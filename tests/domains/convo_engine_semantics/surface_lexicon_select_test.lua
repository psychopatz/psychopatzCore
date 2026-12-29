-- Non-mocked S5 tests for SurfaceLexicon real Dialogue.Select rendering,
-- AuditSurfaceTemplates() defect detection, and 10-domain input LexiconRegistry parity.
local T = require("tools.test_kernel.lua.kernel").forMod("PsychopatzCore")

T.suite("convo_engine_semantics.surface_lexicon_select", function()
    T.test("dialogue_select_expands_lex_tokens_without_stripping", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
        })
        local Dialogue = require("PsychopatzCore/ConvoEngine/Dialogue")
        local SL = require("PsychopatzCore/ConvoEngine/SurfaceLexicon")
        require("PsychopatzCore/Definitions/SurfaceLexicons/LoadBuiltins")
        Dialogue.RegisterPool("test.s5.surface_ack", {
            {
                id = "t_s5_fol_w",
                when = { combatReactionRole = "ack_follow", socialStyle = "warm" },
                lines = { "{lex.ack.follow}." },
            },
            {
                id = "t_s5_fol_g",
                when = { combatReactionRole = "ack_follow", socialStyle = "hostile" },
                lines = { "{lex.ack.short} Just keep moving." },
            },
            {
                id = "t_s5_fol_n",
                when = { combatReactionRole = "ack_follow", socialStyle = "neutral" },
                lines = { "{lex.ack.follow}." },
            },
        })
        for _, style in ipairs({ "warm", "hostile", "neutral" }) do
            local line = Dialogue.Select("test.s5.surface_ack", {
                actorID = "s5_" .. style,
                combatReactionRole = "ack_follow",
                socialStyle = style,
                feelingFamily = (style == "hostile") and "aversive" or "baseline",
            }, {}, "salt_" .. style)
            T.truthy(type(line) == "string" and #line > 3, "expected expanded text for " .. style .. ", got: " .. tostring(line))
            T.falsy(string.find(line, "{lex.", 1, true), "unexpanded {lex.*} token in: " .. tostring(line))
            T.falsy(line == ".", "stripped to bare period for " .. style)
        end
        -- Verify article polish
        T.equal(SL.PolishArticles("That is a ambush and a hour away, not a uniform."), "That is an ambush and an hour away, not a uniform.")
    end)

    T.test("audit_surface_templates_detects_broken_lex_key_and_passes_clean", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
        })
        local Dialogue = require("PsychopatzCore/ConvoEngine/Dialogue")
        local Audit = require("PsychopatzCore/ConvoEngine/DialogueQualityAudit")
        require("PsychopatzCore/Definitions/SurfaceLexicons/LoadBuiltins")
        Dialogue.RegisterPool("test.s5.broken_surface", {
            { id = "t_s5_bad", lines = { "{lex.definitely_missing_key}." } },
        })
        local bad = Audit.AuditSurfaceTemplates()
        T.falsy(bad.ok, "AuditSurfaceTemplates must flag unexpanded missing {lex.*} key")
        T.truthy(#bad.issues >= 1, "expected >= 1 issue for broken {lex.*} key")
        Dialogue._pools["test.s5.broken_surface"] = nil
        local clean = Audit.AuditSurfaceTemplates()
        T.truthy(clean.ok, "AuditSurfaceTemplates must pass after removing broken pool")
    end)

    T.test("all_ten_input_lexicons_register_with_zero_collisions", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
        })
        local LexReg = require("PsychopatzCore/ConvoEngine/Social/LexiconRegistry")
        require("PsychopatzCore/Definitions/Lexicons/LoadBuiltins")
        local aud = LexReg.Audit("all")
        T.truthy(aud.ok, "LexiconRegistry.Audit('all') must be ok")
        T.equal(aud.errorCount or 0, 0, "expected 0 errors across all 10 input lexicons")
        local domains = LexReg.ListDomains()
        T.truthy(#domains >= 10, "expected >= 10 registered input lexicon domains, got " .. tostring(#domains))
    end)
end)

T.finish("convo_engine_semantics.surface_lexicon_select")
