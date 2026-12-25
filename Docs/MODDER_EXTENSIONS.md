# Plug-and-Play Modder Extension Guide

This ecosystem uses a single self-registering registry foundation (`PsychopatzCore/Collections/PC_Registry.lua`) across **PsychopatzCore**, **MarketSense**, **DynamicTrading**, and **ProjectHoomans**.

## Design Guarantees
- **Zero per-tick overhead:** Registrations mark a dirty flag and compile once on first read into sorted arrays + O(1) hash indexes.
- **Load-order independent `:Extend(id, patch)`:** If an expansion loads before the base mod registers `id`, the patch queues and applies automatically as soon as `id` registers.
- **Fault containment:** Invalid registrations are rejected with clear diagnostics in `PsychopatzCore.Registry.AuditAll()`, and third-party runtime callbacks execute inside `PC_Util.safeBoundary` so a buggy addon never crashes a player's save.
- **Save-removal safety:** Lookups support `GetOrFallback(id, defaultId)` for persisted IDs from uninstalled expansions.

Drop one file in your expansion's `media/lua/shared/` (never edit base mod files):

---

## 1. ConvoEngine — Dialogue Pools, Meta Tags & Follow-Up Offers
Custom `when` keys are discovered automatically (no manual allowlist edits needed).

```lua
local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "MyExpansion",
    pools = {
        ["semantic.greeting"] = {
            {
                id = "myexp_greet_rain_medic",
                when = { role = "medic", myCustomFlag = true },
                meta = { customTag = true },
                lines = { "Stay dry out there, doc's orders." },
            },
        },
    },
    poolMeta = {
        ["myexp.alert.storm"] = {
            presentationClass = "BARK",
        },
    },
})
```

## 2. ConvoEngine — NLU Parser Patterns
```lua
local Foundation = require "PsychopatzCore/ConvoEngine/FoundationRegistry"

Foundation.DefinePatterns({
    owner = "MyExpansion",
    domain = "greeting",
    idPrefix = "myexp.greeting.",
    priority = 120,
    emit = { intent = "GREET", speechAct = "GREET" },
    phrases = {
        { "howdy_partner", "howdy partner" },
        { "evening_friend", "evening friend", confidence = 0.97 },
    },
})
```

## 3. ConvoEngine — Director Beats & Behaviors
Secondary indexes (`byDomain`, `byActivity`, `byEventType`, `byKind`, `byStimulus`, `byTopic`) update automatically.

```lua
local DirectorIndex = require "PsychopatzCore/ConvoEngine/DirectorIndex"

DirectorIndex.Define({
    owner = "MyExpansion",
    entries = {
        ["behavior.myexp_campfire_story"] = {
            act = "CAMPFIRE_STORY",
            domain = "scene",
            stimuli = { "AMBIENT_SOCIAL_OPPORTUNITY" },
            topics = { "camp" },
        },
    },
})
```

## 4. MarketSense — Custom Category Pricing & Tag Signatures
```lua
if MarketSense then
    local Pricing = require "MarketSense/Pricing/MS_PricingRegistry"
    Pricing.RegisterCategory("MyCategory", {
        calculate = function(ctx, details, base)
            return base * 1.5
        end,
    }, { owner = "MyExpansion" })

    local Signatures = require "MarketSense/signatures/tags/MS_SignatureRegistry"
    Signatures.Register("MyExpansion:Relic", {
        roots = { "Misc" },
        order = 25,
        match = function(ctx)
            if ctx.idLower and string.find(ctx.idLower, "ancientrelic", 1, true) then
                return MarketSense.TagMapper.makeResult("Misc", 0.9, { source = "MyExpansion" })
            end
            return nil
        end,
    }, { owner = "MyExpansion" })
end
```

## 5. DynamicTrading — Custom Fluids & Market Profiles
```lua
if DTCommon then
    local Fluids = require "DTCommon/Registries/FluidCommerceRegistry"
    Fluids.Register("MyBiofuel", {
        baseRatePerLiter = 45,
        selector = "cat:Liquid",
        category = "Liquid",
    }, { owner = "MyExpansion" })
end
```

## 6. ProjectHoomans — Social Events & NPC Behaviors
```lua
if PNC then
    local SocialEvents = require "PNC/Core/Relationships/PNC_SocialEventRegistry"
    SocialEvents.Define({
        owner = "MyExpansion",
        events = {
            myexp_shared_campfire = {
                allowedSourceSystems = { myexp = true },
                targetMemory = {
                    type = "myexp_shared_campfire",
                    approvalEffect = 3,
                    respectEffect = 1,
                    moraleEffect = 2,
                    familiarityGain = 2,
                    strength = 1,
                    decayPerDay = 0.05,
                    tags = { camp = true },
                },
                cooldownHours = 6,
                contributionCaps = { approval = 20, respect = 10 },
            },
        },
    })

    local Behaviors = require "PNC/Core/Behaviors/PNC_BehaviorRegistry"
    Behaviors.Register("MyCustomJob", function(record, zombie, job, now)
        return true
    end, { owner = "MyExpansion" })
end
```

## 7. Diagnostics, Debug Hub & CLI Validation
- **In-game:** Open **Psychopatz Debug Hub → Registries & Addons Audit** to inspect every registered subsystem, active expansion `owner`, pending `:Extend()` queue, rejected registration, and degraded callback live.
- **In Lua:**
```lua
local report = PsychopatzCore.Registry.AuditAll()
```
- **From CLI (before publishing):**
```bash
python3 psychopatzCore/tools/validate_expansion.py /path/to/MyExpansion --with-all
```
Checks Lua 5.1 syntax, Kahlua2 safety, pure ASCII, server role guards, and headless `PC_Registry` / `Dialogue` / `DialogueStories` audits in one command.
