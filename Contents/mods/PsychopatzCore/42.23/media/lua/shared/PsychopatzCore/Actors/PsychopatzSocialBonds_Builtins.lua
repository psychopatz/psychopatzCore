-- Built-in social bond kinds registered through SocialBonds.RegisterKind.
return function(SocialBonds, Internal)
    function Internal.registerBuiltins()
        if SocialBonds._builtinsLoaded == true then return end
        SocialBonds._builtinsLoaded = true

        local FAM_STANDING = { approval = 80, respect = 68, familiarity = 100, state = "friend" }
        local LOVER_STANDING = { approval = 88, respect = 74, familiarity = 100, state = "friend" }

        SocialBonds.RegisterKind("mother", {
            class = "family", relBond = "parent", aliases = { "mom" },
            vocative = "Mom", noun = "my mom", kinTitle = "Mom",
            reciprocal = { male = "son", female = "daughter" },
            ageGap = { min = 18, max = 45, reason = "parent_age_gap_invalid" },
            immutable = true, allowRomance = false, rippleScale = 0.60,
            estrangedThreshold = -25, defaultStanding = FAM_STANDING,
        })
        SocialBonds.RegisterKind("father", {
            class = "family", relBond = "parent", aliases = { "dad" },
            vocative = "Dad", noun = "my dad", kinTitle = "Dad",
            reciprocal = { male = "son", female = "daughter" },
            ageGap = { min = 18, max = 45, reason = "parent_age_gap_invalid" },
            immutable = true, allowRomance = false, rippleScale = 0.60,
            estrangedThreshold = -25, defaultStanding = FAM_STANDING,
        })
        SocialBonds.RegisterKind("son", {
            class = "family", relBond = "child",
            vocative = "son", noun = "my son",
            reciprocal = { male = "father", female = "mother" },
            ageGap = { min = -45, max = -18, reason = "child_age_gap_invalid" },
            immutable = true, allowRomance = false, rippleScale = 0.60,
            estrangedThreshold = -25, defaultStanding = FAM_STANDING,
        })
        SocialBonds.RegisterKind("daughter", {
            class = "family", relBond = "child",
            noun = "my daughter",
            reciprocal = { male = "father", female = "mother" },
            ageGap = { min = -45, max = -18, reason = "child_age_gap_invalid" },
            immutable = true, allowRomance = false, rippleScale = 0.60,
            estrangedThreshold = -25, defaultStanding = FAM_STANDING,
        })
        SocialBonds.RegisterKind("brother", {
            class = "family", relBond = "sibling", aliases = { "bro" },
            vocative = "bro", noun = "my brother",
            reciprocal = { male = "brother", female = "sister" },
            ageGap = { maxAbs = 14, reason = "sibling_age_gap_invalid" },
            immutable = true, allowRomance = false, rippleScale = 0.45,
            estrangedThreshold = -25, defaultStanding = FAM_STANDING,
        })
        SocialBonds.RegisterKind("sister", {
            class = "family", relBond = "sibling", aliases = { "sis" },
            vocative = "sis", noun = "my sister",
            reciprocal = { male = "brother", female = "sister" },
            ageGap = { maxAbs = 14, reason = "sibling_age_gap_invalid" },
            immutable = true, allowRomance = false, rippleScale = 0.45,
            estrangedThreshold = -25, defaultStanding = FAM_STANDING,
        })
        SocialBonds.RegisterKind("grandmother", {
            class = "family", relBond = "family", aliases = { "grandma" },
            vocative = "Grandma", noun = "my grandma", kinTitle = "Grandma",
            reciprocal = { male = "grandson", female = "granddaughter" },
            ageGap = { min = 38, max = 85, reason = "grandparent_age_gap_invalid" },
            immutable = true, allowRomance = false, rippleScale = 0.50,
            estrangedThreshold = -25, defaultStanding = FAM_STANDING,
        })
        SocialBonds.RegisterKind("grandfather", {
            class = "family", relBond = "family", aliases = { "grandpa" },
            vocative = "Grandpa", noun = "my grandpa", kinTitle = "Grandpa",
            reciprocal = { male = "grandson", female = "granddaughter" },
            ageGap = { min = 38, max = 85, reason = "grandparent_age_gap_invalid" },
            immutable = true, allowRomance = false, rippleScale = 0.50,
            estrangedThreshold = -25, defaultStanding = FAM_STANDING,
        })
        SocialBonds.RegisterKind("grandson", {
            class = "family", relBond = "family",
            noun = "my grandson",
            reciprocal = { male = "grandfather", female = "grandmother" },
            ageGap = { min = -85, max = -38, reason = "grandchild_age_gap_invalid" },
            immutable = true, allowRomance = false, rippleScale = 0.50,
            estrangedThreshold = -25, defaultStanding = FAM_STANDING,
        })
        SocialBonds.RegisterKind("granddaughter", {
            class = "family", relBond = "family",
            noun = "my granddaughter",
            reciprocal = { male = "grandfather", female = "grandmother" },
            ageGap = { min = -85, max = -38, reason = "grandchild_age_gap_invalid" },
            immutable = true, allowRomance = false, rippleScale = 0.50,
            estrangedThreshold = -25, defaultStanding = FAM_STANDING,
        })
        SocialBonds.RegisterKind("aunt", {
            class = "family", relBond = "family", noun = "my aunt",
            reciprocal = { male = "nephew", female = "niece" },
            immutable = true, allowRomance = false, rippleScale = 0.35,
            estrangedThreshold = -25, defaultStanding = FAM_STANDING,
        })
        SocialBonds.RegisterKind("uncle", {
            class = "family", relBond = "family", noun = "my uncle",
            reciprocal = { male = "nephew", female = "niece" },
            immutable = true, allowRomance = false, rippleScale = 0.35,
            estrangedThreshold = -25, defaultStanding = FAM_STANDING,
        })
        SocialBonds.RegisterKind("niece", {
            class = "family", relBond = "family", noun = "my niece",
            reciprocal = { male = "uncle", female = "aunt" },
            immutable = true, allowRomance = false, rippleScale = 0.35,
            estrangedThreshold = -25, defaultStanding = FAM_STANDING,
        })
        SocialBonds.RegisterKind("nephew", {
            class = "family", relBond = "family", noun = "my nephew",
            reciprocal = { male = "uncle", female = "aunt" },
            immutable = true, allowRomance = false, rippleScale = 0.35,
            estrangedThreshold = -25, defaultStanding = FAM_STANDING,
        })
        SocialBonds.RegisterKind("cousin", {
            class = "family", relBond = "family", vocative = "cuz", noun = "my cousin",
            reciprocal = "cousin",
            immutable = true, allowRomance = false, rippleScale = 0.35,
            estrangedThreshold = -25, defaultStanding = FAM_STANDING,
        })

        SocialBonds.RegisterKind("lover", {
            class = "lover", relBond = "lover", isClassDefault = true, aliases = { "partner" },
            noun = "my partner", badge = "PARTNER",
            reciprocal = "lover", rippleScale = 0.60,
            defaultStanding = LOVER_STANDING,
            transitionsTo = { "spouse", "ex_lover", "nemesis" },
        })
        SocialBonds.RegisterKind("spouse", {
            class = "lover", relBond = "spouse", aliases = { "wife", "husband" },
            noun = "my spouse", femaleNoun = "my wife", maleNoun = "my husband",
            reciprocal = "spouse", rippleScale = 0.65,
            defaultStanding = LOVER_STANDING,
            transitionsTo = { "ex_lover", "nemesis" },
        })
        SocialBonds.RegisterKind("ex_lover", {
            class = "lover", relBond = "ex_lover", aliases = { "ex" },
            noun = "my ex", badge = "EX",
            reciprocal = "ex_lover", rippleScale = 0,
            defaultStanding = { approval = -22, respect = 8, familiarity = 82, state = "rival" },
            transitionsTo = { "lover", "friend", "rival", "nemesis" },
        })

        SocialBonds.RegisterKind("friend", {
            class = "friend", relBond = "friend", isClassDefault = true,
            noun = "my friend",
            reciprocal = "friend", rippleScale = 0.25,
            defaultStanding = { approval = 62, respect = 52, familiarity = 75, state = "friend" },
            transitionsTo = { "close_friend", "lover", "spouse", "rival", "nemesis" },
        })
        SocialBonds.RegisterKind("close_friend", {
            class = "friend", relBond = "friend", aliases = { "best_friend" },
            noun = "my closest friend", badge = "CLOSE FRIEND",
            reciprocal = "close_friend", rippleScale = 0.35,
            defaultStanding = { approval = 78, respect = 66, familiarity = 90, state = "friend" },
            transitionsTo = { "lover", "spouse", "rival", "nemesis" },
        })

        SocialBonds.RegisterKind("rival", {
            class = "enmity", relBond = "rival", isClassDefault = true,
            noun = "my rival",
            reciprocal = "rival", rippleScale = 0,
            defaultStanding = { approval = -38, respect = 32, familiarity = 55, state = "rival" },
            transitionsTo = { "nemesis", "friend", "lover" },
        })
        SocialBonds.RegisterKind("nemesis", {
            class = "enmity", relBond = "nemesis", aliases = { "enemy" },
            noun = "my enemy",
            reciprocal = "nemesis", rippleScale = 0,
            defaultStanding = { approval = -85, respect = -25, familiarity = 65, state = "enemy" },
            transitionsTo = { "rival" },
        })
    end
end
