# Unified Lua Dialogue Authoring Guide

Canonical standard for **PsychopatzCore**, **DynamicTrading**, and **ProjectHoomans**.
Unified self-registering Lua `Dialogue` authoring guide.

## 1. Directory Layout (Self-Registering)

Project Zomboid Build 42 executes every `.lua` file inside `media/lua/shared/` automatically on mod load:

```text
media/lua/shared/<Mod>/Dialogue/
|-- Social/           -- pure data pools & intra-turn chains
|-- Stories/          -- closed-end multi-turn DialogueStories blueprints
`-- Text/<LANG>/      -- language overlays (e.g. TL/social_tl.lua)
```

- **Zero manifest lists** and **zero lazy-loading calls**.
- **Domain isolation:** No DynamicTrading commercial terms inside `PsychopatzCore` or `ProjectHoomans`.
- Keep files small and domain-focused (`~80-220 LOC`).

## 2. Defining Pools & Chains (`Dialogue.lua`)

```lua
local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "PsychopatzCore",
    pools = {
        ["actor.opening.lead"] = {
            {
                id = "core_open_forthcoming_ip",
                when = { traits = { "Forthcoming" }, channel = "in_person", stance = { "neutral", "positive" } },
                lines = {
                    "Hey there - always glad to meet someone decent out here.",
                    "Come on over. Nice to talk to a living person for a change.",
                },
            },
            {
                id = "core_open_default",
                tier = "fallback",
                lines = { "Hey. Everything quiet your way?" },
            },
        },
    },
    chains = {
        ["actor.opening"] = {
            maxClauses = 2,
            steps = {
                { id = "lead", pool = "actor.opening.lead" },
                { id = "env",  pool = "actor.context.hook", after = "lead", when = { hasEnvHook = true }, chance = 30 },
            },
        },
    },
})
```

### Automated Priority (Zero Magic Numbers)
Never write numeric priorities. `Dialogue` scores variants once at load time and pre-sorts descending by `(tier, autoScore, id)`:

- **Tiers:** `"override"` (state gates: `refused`, `lie`, `repeat`, `fed_up`), `"normal"` (default), `"fallback"` (catch-all).
- **Axis weights:** `traits`/`notTraits`/`playerTraits` **+30**, `relationship`/`familiarity`/`trust`/`approval` **+20**, `feeling` **+18**, `role`/`voiceRegister` **+15**, `channel`/`signal` **+12**, `mood`/`annoyed`/`fed_up`/`injured`/`tired` **+10**, `feelingFamily`/`personality*` **+8**, `stance`/`socialStyle` **+6**, `env` **+5**, custom flags **+2**.
- **Boolean safety:** Omitted (`nil`) context fields do **not** match `false` predicates.

### Primitive Feelings & Compositional Speech (`PsychopatzCore.Feeling`)
Never invent mod-specific demeanor enums or parallel social-act counters. All emotional tone across **PsychopatzCore**, **DynamicTrading**, and **ProjectHoomans** standardizes on the **12 canonical Core feelings** (4 families x 3 intensities: `mild | moderate | strong`; 0 bytes persisted):
- `positive`: `happy`, `grateful`, `flirty`, `proud`
- `vulnerable`: `sad`, `afraid`, `guilty`
- `aversive`: `annoyed`, `angry`, `disgust`, `suspicious`
- `baseline`: `calm`

Compose natural speech without combinatorial explosion using the **3-slot pipeline + automatic fallback ladder**:
1. **Core Tone Opener (`feeling.opener` / `feeling.reaction`):** Owned by Core across all 12 feelings x `voiceRegister`.
2. **Domain Topic Body:** Owned by the adopter (`dt.trader.*`, `pnc.*`, etc.) using `feeling` / `feelingFamily` / `feelingIntensity` predicates only where that feeling genuinely changes the reply.
3. **Feeling-Driven Branching Tail:** Steers follow-up choices (`flirty` -> banter, `grateful` -> favor/tip, `sad`/`afraid` -> `COMFORT`, `guilty` -> `APOLOGIZE`, `angry` -> `deescalate`/`double_down`/cutoff).
4. **Fallback Ladder:** `feeling + voiceRegister` -> `feeling` -> `feelingFamily` -> `stance` -> `tier = "fallback"`.
5. **Social Acts:** Route all social acts (`INSULT`, `THREATEN`, `APOLOGIZE`, `COMPLIMENT`, `THANK`, `GIFT`, `FLIRT`, `COMFORT`, `JOKE`, `BRAG`, `MOCK`, `CONFESS`, etc.) through `PsychopatzSocialNLU` + `SocialActRegistry`; attach mod consequences via `SocialActRegistry.RegisterConsequenceHook` and add role lines additively to `social.act.*`. Audit gaps with `Feeling.AuditCoverage` (see `Docs/Jobs/UnifiedPrimitiveFeeling/ARCHITECTURE.md`).

### Predicates & Honesty
- Equality (`role = "trader"`), any-of (`role = { "trader", "guard" }`), numeric ranges (`askCount = { min = 2, max = 2 }`).
- Canonical trait tags: `"Forthcoming"` matches `PNC_Forthcoming`/`dt_trusting`; `"Guarded"`/`"Withdrawn"` match `PNC_Withdrawn`/`dt_suspicious`.
- `requiresTokens = { "target.name" }` skips variants when a name/fact is unknown (never leaks `"Stranger"` or blanks).
- `facts = { "identity.name" }` is emitted **only** when that clause actually rendered non-empty text.

## 3. Closed-End Stories (`DialogueStories.lua`)

One blueprint serves **Player-initiated**, **NPC-initiated**, and **NPC <-> NPC autonomous** scenes:
- Hard `maxDepth <= 4`; cycles rejected at load time.
- Every leaf reply **must** set `done = true` or a valid whitelisted `action`.
- Use typed `aiBias` weights (`{ compassion = 2, friend = 2, forthcoming = 2, aggression = -1 }`).
- All effects (`approval`, `respect`, `familiarity`, `morale`) are clamped and routed strictly through `PsychopatzActorSocialAuthority.MutateRelationship`.
- Pair cooldowns via `ConversationDirector` prevent approval farming.

## 4. Multi-Actor Emergent Circles (`DialogueCircle.lua`)

- Drives `Player <-> NPC`, `NPC <-> NPC`, and `3+` actor scenes (`maxParticipants = 6`, `maxTurns = 8`).
- Bystander urge scoring (`back_up`, `calm_down`, `chime_in`, `disagree`) uses real relationships, alliances, loyalty/compassion/aggression, and `Withdrawn` silence penalties.
- Uses `EpistemicReference` so NPCs never leak unknown names.

## 5. Voice, Punctuation & Localization Rules

- **1993 Knox Country tone:** No Fallout/fantasy slang (`"caps"`, `"coins"`, `"mercenary"`). Use contractions and 1-2 punchy spoken sentences.
- **Pure ASCII:** Always use `-`, never em-dash/en-dash (enforced by `tier0.ascii_ui_glyphs`).
- **Overlays:** Put translations in `Dialogue/Text/<LANG>/*.lua` calling `Dialogue.RegisterOverlay("TL", { [variantID] = { ... } })`. Only `EN` + the active language stay in memory.
- **Zero hardcoded prose in logic/UI:** Handlers call `Dialogue.Select`, `Dialogue.Compose`, or `DialogueStories` and never embed inline fallback strings.

## 6. Debugging & Performance Rules

- Inspect why a line won or lost with `Dialogue.Explain(poolID, ctx)`.
- Never persist anti-repeat history in ModData (bounded in-memory ring buffer: `MAX_HISTORY_KEYS = 256`).
- Zero `OnTick` polling; never compose prose for distant/abstract off-screen NPCs.
- Validate every changed Lua file with `pz_verify.py --kahlua --severity ERROR`.
