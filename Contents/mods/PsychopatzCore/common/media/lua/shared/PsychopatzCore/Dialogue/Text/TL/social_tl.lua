-- Tagalog (TL) overlay pack for PsychopatzCore social Dialogue packs.
-- Loaded only when active language is TL (keeps RAM bounded to EN + 1 lang).

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.RegisterOverlay("TL", {
    core_open_default = {
        "Uy. Tahimik ba diyan sa banda mo?",
        "Dumadaan ka lang ba, o may kailangan ka?",
    },
    core_open_warm_ip = {
        "Buti nagkita ulit tayo. Kumusta ang daan?",
        "Ayos, buhay ka pa rin.",
    },
    core_intro_default_named = {
        "Sige {player}, ayos lang. Ako si {npc}.",
        "Mabuti't nagpakilala ka, {player}. Tawagin mo na lang akong {npc}.",
    },
    core_fw_n_default = {
        "Mag-ingat ka.",
        "Ingat sa biyahe.",
    },
    fset_lead_neu = {
        "Kasama ako sa {spoken}.",
    },
    env_fog = {
        "Halos wala nang makita sa hamog na ito.",
    },
    env_rain = {
        "Malakas ang ulan - mahirap marinig ang yabag.",
    },
    apologize_radio = { "Sige, kalimutan na natin. Ano ang kailangan mo?" },
    apologize_default = { "Sige, ayos na. Magpatuloy na tayo." },
    complain_radio = { "Oo nga. Mahirap talaga sa lahat ng linya." },
    complain_default = { "Oo, mahirap talaga nitong mga nakaraang araw." },
    self_radio = { "Huwag mong sisihin masyado ang sarili mo." },
    self_default = { "Lahat tayo nagkakamali dito." },
    compliment_radio = { "Salamat. Nakakagaan marinig ng maayos sa linya." },
    compliment_default = { "Salamat, na-appreciate ko iyan." },
    gift_radio = { "Hindi maipapasa ang gamit sa radyo - itabi mo hanggang magkita tayo." },
    gift_default = { "Salamat - malaking tulong ito." },
    hostile_radio_fed_up = { "Sige. Humanap ka ng ibang channel. *click*" },
    hostile_radio = { "Maging magalang ka sa linya o patayin mo na." },
    hostile_live_fed_up = { "Tama na. Aalis na ako." },
    hostile_default = { "Kalma lang. Hindi natin kailangan niyan." },
    insult_radio_fed_up = { "Tama na. Tapos na tayo sa linyang ito. *click*" },
    insult_radio_annoyed = { "Isang bastos pa at puputulin ko na ang channel na ito." },
    insult_radio = { "Ayusin mo pananalita mo sa radyo, estranghero." },
    insult_live_fed_up = { "Sawa na akong makinig sa'yo. Tapos na tayo." },
    insult_default = { "Ayusin mo ang pananalita mo sa akin." },
    thank_radio = { "Walang anuman. Mag-ingat ka sa labas." },
    thank_default = { "Walang anuman." },
    threaten_radio_fed_up = { "Pagbabantaan mo pa ako? Sarado na ang channel. *click*" },
    threaten_radio = { "Matapang ka lang sa radyo. Mag-ingat ka diyan." },
    threaten_default = { "Mag-ingat ka sa susunod mong sasabihin." },
})
