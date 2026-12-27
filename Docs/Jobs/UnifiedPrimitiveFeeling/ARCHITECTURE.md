# Architecture — Unified Primitive Feeling & Compositional Social Dialogue

## 1. Core Goal & Anti-Split Contract

**Problem solved:** Previously, emotional tone and social reactions risked fragmenting across mods — `PsychopatzCore` owned `ActorPersonality`, `SocialProjections`, `ConvoAtmosphere`, and `SocialActRegistry`, `ProjectHoomans` maintained `record.runtime.temporaryDemeanor` and moodle checks, and `DynamicTrading` briefly prototyped a trader-only demeanor helper (`DTCommon_TraderDemeanor.lua`). Split demeanor systems make dialogue hard to scale, hard to debug, and impossible to audit for missing emotional branches.

**Single Source of Truth:** `PsychopatzCore.Feeling` (`42.23/media/lua/shared/PsychopatzCore/Actors/PsychopatzFeeling.lua`) is the **sole canonical emotional primitive** across `PsychopatzCore`, `ProjectHoomans`, `DynamicTrading` (`DT_STANDALONE` + `DT_EXPANDED`), and any future expansion mod.

### Hard Invariants (Never Drift)
1. **Zero split demeanor enums:** Adopter mods MUST NOT invent separate demeanor/mood enums (no trader-only demeanor lists, no parallel `insultCount` counters, no separate social-act routers).
2. **Zero ModData bloat:** Feelings are **0 bytes persisted**. They are derived deterministically on demand from existing Core social state, 7-axis personality, survival/world context, and bounded RAM-only ephemeral stimuli with lazy `WorldAgeHours` decay (zero `OnTick` polling).
3. **Single social-act authority:** All player/NPC social acts (`INSULT`, `THREATEN`, `APOLOGIZE`, `COMPLIMENT`, `THANK`, `GIFT`, `COMPLAIN`, `SELF_REFLECTION`, plus expanded emotional acts `FLIRT`, `COMFORT`, `JOKE`, `BRAG`, `MOCK`, `CONFESS`) route through `PsychopatzCore.ConvoEngine.SocialNLU` -> `SocialActRegistry` -> `PsychopatzActorSocialAuthority` / `PsychopatzActorSocialServer`. Adopter mods attach domain consequences strictly via `SocialActRegistry.RegisterConsequenceHook(...)` and add role-flavored lines additively into `social.act.*` or domain pools.
4. **Spoken-first live parity:** Every meaningful social or economic outcome (buying, selling, haggling, gifting, refusing, cutting off a hostile customer) is spoken naturally in 1993 Knox Country voice — zero raw error codes, zero `"Tier/XP"` meta-labels, and identical behavior between live in-game conversations and sandboxes (`convo_sandbox` / `trading_sandbox`).

---

## 2. The 12 Canonical Primitive Feelings

Every actor's live emotional state resolves to one of **12 canonical feelings** grouped into **4 families**, each with **3 intensities** (`mild` | `moderate` | `strong`), an optional `secondaryFeeling` for human nuance (e.g. `angry` + `afraid` = cornered/panicked; `happy` + `flirty` = playful warmth), a `source` tag, and human-readable `reasons[]`:

| Family (`feelingFamily`) | Canonical Feeling (`feeling`) | Typical Triggers | Conversational Branch Tendency |
| --- | --- | --- | --- |
| `positive` | `happy` | Good news, friendly chat, fair deal, `JOKE`, comfortable shelter | Warm banter, open rumors, easier offers |
| `positive` | `grateful` | `GIFT`, `THANK`, rescue/aid, urgent supply help, `COMFORT` | Discounts/favors, loyalty cues, personal tips |
| `positive` | `flirty` | `FLIRT` / `COMPLIMENT` with high sociability + positive standing | Playful teasing, charm branches, warm follow-ups |
| `positive` | `proud` | Successful trade/defense, craft mastery, high respect, `BRAG` | Boastful stories, confidence, mentoring/offers |
| `vulnerable` | `sad` | Loss, grief, prolonged hardship, low morale, somber world era | Quiet reflection, seeks `COMFORT`, somber world talk |
| `vulnerable` | `afraid` | `THREATEN`, injury, horde/alarm/chopper danger, low bravery | Cautious/shaky tone, warnings, de-escalation or flee |
| `vulnerable` | `guilty` | Caught lying/scamming, failed promise, `CONFESS`, regret | Defensive or apologetic, seeks to make amends |
| `aversive` | `annoyed` | Repeat pestering, low session patience, minor `COMPLAIN` / `MOCK` | Short answers, impatience cues, firmer prices |
| `aversive` | `angry` | Repeated `INSULT`, hostile escalation, betrayal, high aggression | Confrontation, `deescalate` vs `double_down`, trade cutoff |
| `aversive` | `disgust` | Spoiled/repulsive offers, grotesque behavior, contempt/loathing | Sharp dismissal, refusal, repulsed recoil |
| `aversive` | `suspicious` | Stranger with guarded/wary personality, low trust, sketchy query | Probing questions, tight-lipped answers, verification |
| `baseline` | `calm` | Default neutral equilibrium when no stronger signal dominates | Steady practical Knox Country baseline |

### Output Contract (`Feeling.Resolve(actor, targetOrCtx, opts)`)

```lua
{
    feeling          = "angry",          -- one of the 12 canonical IDs
    feelingFamily    = "aversive",       -- positive | vulnerable | aversive | baseline
    feelingIntensity = "strong",         -- mild | moderate | strong
    secondaryFeeling = "suspicious",     -- optional second canonical feeling or nil
    source           = "stimulus",       -- stimulus | relationship | world | baseline
    reasons          = { "stimulus:insult_x2", "axis:aggression_high" },
    valence          = "negative",       -- positive | neutral | negative (bridges legacy stance)
}
```

`Feeling.ApplyToDialogueContext(ctx, resolved)` populates `ctx.feeling`, `ctx.feelingFamily`, `ctx.feelingIntensity`, and `ctx.secondaryFeeling` alongside existing `PsychopatzActorPersonality.ApplyToDialogueContext` (`voiceRegister`, `socialStyle`, `verbosity`, `personality*`) and `PsychopatzSocialProjections` (`stance`, `attitude`, `bondClass`, `approval`, `respect`, `familiarity`).

---

## 3. Deterministic 4-Layer Resolution Model (Zero Persisted Bytes)

`PsychopatzCore.Feeling.Resolve` evaluates four ordered layers — pure integer/deterministic Lua with lazy `WorldAgeHours` decay and zero `OnTick` polling:

```text
1. Active RAM Stimulus (highest priority, lazy WorldAgeHours decay)
   - Recent player/NPC social acts (INSULT, GIFT, FLIRT, THREATEN, COMFORT, ...)
   - Domain/world event stimuli (trade outcome, world event reaction, formerly PH temporaryDemeanor)
   - Bounded per-actor RAM table (LRU capped, freed on GC/unmount, never written to ModData)
        |
        v (if no active stimulus overrides)
2. Directed Relationship Baseline (PsychopatzSocialProjections + ConvoAtmosphere)
   - approval / respect / familiarity / state (friend|rival|enemy) / attitude / bondClass
   - Session patience (high | low | exhausted from PsychopatzConvoAtmosphere)
   - Recent consolidated Core social memories (e.g. grievance, gift, rescue)
        |
        v (modulates intensity & secondaryFeeling)
3. Physical & World Context
   - Survival state (injured, hungry, thirsty, exhausted, panicked/threatened)
   - World era & weather (storm, deep_winter, chopper/raid/alarm)
        |
        v (shapes final feeling through character identity)
4. 7-Axis Personality Filter (PsychopatzActorPersonality)
   - Same stimulus yields different human reactions per NPC:
       * INSULT   + high aggression  -> angry (strong)
       * INSULT   + low bravery      -> sad / afraid
       * INSULT   + high forgiveness -> annoyed (mild)
       * THREATEN + high bravery     -> angry (moderate)
       * THREATEN + low bravery      -> afraid (strong)
       * FLIRT    + friend + warm    -> flirty / happy
       * FLIRT    + stranger + rough -> annoyed / suspicious
       * GIFT     + high compassion  -> grateful (strong)
```

---

## 4. Compositional NLP-Like Dialogue Architecture

Writing `12 feelings x 5 voiceRegisters x N topics` by hand causes combinatorial explosion. Instead, `PsychopatzCore` standardizes a **3-slot compositional speech pipeline** with an **automatic fallback ladder**:

### The 3 Slots
1. **Slot 1 — Core Tone Opener / Micro-Reaction (`feeling.opener.*`, `feeling.reaction.*`):**
   Owned by `PsychopatzCore`. Covers all 12 feelings crossed with `voiceRegister` (`warm | mercantile | rough | guarded | tactical`). Short natural beats (3-10 words) that immediately color the speaker's state (*"Hey, always good seeing you."*, *"Watch your tone with me."*, *"Look, my hands are still shaking -"*). Every adopting mod gets 12-feeling emotional delivery automatically without duplicating openers.
2. **Slot 2 — Domain Topic Body (`dt.trader.*`, `pnc.*`, `actor.*`):**
   Owned by the domain mod. Focuses on grounded facts, offers, trade stock, or answers. Authors write 1 baseline + optional targeted variants for the feelings that genuinely change that topic's meaning (`when = { feeling = "grateful" }` or `when = { feelingFamily = "aversive" }`).
3. **Slot 3 — Feeling-Driven Branching Tail / Follow-Up Affordance:**
   Feeling actively steers conversational branches and choices — not just adjectives:
   - `happy` / `grateful` -> volunteers a rumor, referral, favor, or warmer terms
   - `flirty` -> opens playful banter / charm response choices
   - `proud` -> offers a story, boast, or proud recommendation
   - `sad` / `afraid` -> opens `COMFORT` / reassure / check-in branches
   - `guilty` -> opens `APOLOGIZE` / make-amends branches
   - `suspicious` -> demands clarification or holds back sensitive details
   - `annoyed` / `angry` -> opens `deescalate` vs `double_down` vs walking away / trade lockout
   - `disgust` -> sharp rejection of the item/topic/behavior

### Automatic Fallback Ladder (Zero Silent Lines, Incremental Authoring)

When `Dialogue.Select` resolves any pool with `feeling` in context, `Dialogue.RegisterConditionField` registers `feeling`, `feelingFamily`, and `feelingIntensity` with automated specificity weights (zero manual priority numbers):

```text
1. feeling + voiceRegister (+ role/topic)    -- most specific authored line
2. feeling (+ role/topic)                    -- exact feeling match
3. feelingFamily (+ role/topic)              -- positive | vulnerable | aversive | baseline
4. stance / socialStyle (+ role/topic)       -- legacy/coarse valence fallback
5. tier = "fallback"                         -- guaranteed non-empty catch-all
```

This guarantees:
- Adding a new topic works on day 1 with just `positive` / `aversive` / `fallback` lines plus Core's 12-feeling openers.
- Authoring bespoke `flirty`, `disgust`, or `guilty` lines on high-value pools automatically outranks coarser family lines with zero manual priority tuning.

---

## 5. Bidirectional Social NLU & Transition Matrix

`PsychopatzCore/ConvoEngine/NLU/Social/PsychopatzSocialNLU.lua` and `SocialActRegistry.lua` own the shared player-to-NPC emotional loop:

1. **Existing Acts:** `INSULT`, `THREATEN`, `APOLOGIZE`, `COMPLIMENT`, `THANK`, `GIFT`, `COMPLAIN`, `SELF_REFLECTION`.
2. **Expanded Emotional Acts:** `FLIRT`, `COMFORT`, `JOKE`, `BRAG`, `MOCK`, `CONFESS`.
3. **Transition Pipeline:**
   ```text
   Player Utterance / UI Action
     -> PsychopatzSocialNLU (extracts actID + intensity + target)
     -> SocialActRegistry.ResolveFromIR
     -> PsychopatzActorSocialServer / Authority (applies bounded approval/respect/familiarity/hostility deltas)
     -> PsychopatzCore.Feeling.RecordStimulus(actor, target, actID, personality, standing)
     -> SocialActRegistry.EmitApplied(event)  -- adopter hooks (e.g. DT trade cutoff/patience, PH conduct/morale)
     -> Dialogue.Compose(opener + social.act.<id> + follow-up branch) using resolved Feeling
   ```

---

## 6. Observability, Coverage Audit & Sandbox Parity

To make missing emotional branches impossible to hide:

1. **Explainability (`Feeling.Explain`):** Every turn exposes a single structured trace line identical across live debug logs, `convo_sandbox`, and `trading_sandbox`:
   ```text
   [FEELING] feeling=angry(strong) secondary=suspicious src=stimulus reasons=[insult_x2, agg=78]
   ```
2. **12-Feeling Coverage Audit (`Feeling.AuditCoverage`):** Static + Tier-0 test & sandbox auditor scanning registered pools to emit a matrix:
   - Exact hits per feeling (`12/12` in Core openers & social acts)
   - Family fallback coverage (`positive | vulnerable | aversive | baseline`)
   - Explicit gap list (e.g., `"social.act.flirt missing vulnerable/afraid branch"`) so authors and LLMs immediately see what is lacking.
3. **Cross-Harness Parity:** Both `convo_sandbox` and `trading_sandbox` run real `PsychopatzCore.Feeling` + `PsychopatzSocialNLU` + `SocialActRegistry` Lua (never Python re-implementations) and allow testing all 12 feelings and relationship standings live.

---

## 7. Cross-Repository Ownership & Migration Map

| Repository | Owns | Must Migrate / Retire |
| --- | --- | --- |
| **PsychopatzCore** | `PsychopatzFeeling.lua`, `Dialogue` condition fields (`feeling`, `feelingFamily`, `feelingIntensity`), Core `feeling.opener.*` / `feeling.reaction.*` & `social.act.*` pools, `PsychopatzSocialNLU` emotional acts, `SocialActRegistry`, `Feeling.AuditCoverage` | Never absorb DT commerce pricing or PH faction/body rules |
| **DynamicTrading** (`DTCommon` / `DTAbstract` / `DTLive`) | Trader-flavored additive lines in `social.act.*` (`when = { role = "trader", feeling = ... }`), `dt.trader.*` pools, `SocialActRegistry.RegisterConsequenceHook` for trade cutoff/haggle/price patience, `DTCommon_CoreActorPolicy` pricing parity | Retire DT-only 5-demeanor split (`folksy|hustler|gruff|wary|proud`) and duplicate `insultCount` in `DTCommon_TraderDemeanor.lua`; delegate to `PsychopatzCore.Feeling` + `SocialActRegistry` |
| **ProjectHoomans** (`PNC`) | Survival/moodle/world-event stimulus adapters feeding `PsychopatzCore.Feeling`, PH-specific `DialogueStories` & `DialogueCircle` branches using `feeling` / `feelingFamily` predicates, conduct/faction hooks via `SocialActRegistry.RegisterConsequenceHook` | Route `record.runtime.temporaryDemeanor` (`PNC_ScopedWorldEventDirector_Effects.lua`) through `PsychopatzCore.Feeling.RecordStimulus` so PH and DT share identical emotional state |
