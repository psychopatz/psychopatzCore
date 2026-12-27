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
    apologize_unforgivable = {
        "Pinatay mo ang isa sa amin. Walang salitang makakaayos niyan.",
        "Huwag ka nang magsayang ng laway. Hindi mabubura ng sorry ang dugong iyan.",
    },
    apologize_no_grievance = {
        "Para saan? Ayos naman tayo.",
        "Wala ka namang ginawa - hindi mo kailangang humingi ng tawad.",
    },
    apologize_mismatch = {
        "Hindi sapat ang simpleng sorry pagkatapos ng ginawa mo.",
        "Akala mo ba sapat na ang basta sorry para doon? Pag-isipan mo ulit.",
    },
    apologize_needs_gift = {
        "Mura lang ang salita pagkatapos niyan. Patunayan mo - magdala ka ng pambawi o gumawa ng tama.",
        "Narinig kita, pero hindi sapat ang salita. Ipakita mo sa gawa o kapaki-pakinabang na gamit.",
    },
    apologize_assault = {
        "Sige... itago mo ang kamay at baril mo mula ngayon.",
        "Sinaktan mo ako minsan - huwag nang maulit. Magpatuloy na tayo.",
    },
    apologize_threat = {
        "Nakakamatay ang matapang na salita rito. Mabuting kumalma ka - ayos na tayo.",
        "Sige, kalimutan na ang banta. Maging maayos ka na mula ngayon.",
    },
    apologize_profanity = {
        "Sige - pagod lahat ng tao rito. Ayusin mo lang ang tono mo sa susunod at ayos na tayo.",
        "Kalimutan na ang masasamang salita. Magsimula tayo nang maayos.",
    },
    apologize_time_waster = {
        "Huwag mo na lang akong papuntahin nang walang saysay sa susunod. Quits na tayo.",
        "Sige - mahalaga ang oras dito, kaya siguraduhin mo sa susunod.",
    },
    apologize_ripoff = {
        "Patas na usapan ang nagpapanatiling buhay sa tao. Maging tapat ka sa susunod at ayos na tayo.",
        "Sige, kalimutan na ang maling bilihan na iyon. Magpakatotoo ka na sa susunod.",
    },
    apologize_betrayal = {
        "Mahirap ibalik ang tiwala kapag nasira - huwag mo na akong lokohin ulit.",
        "Sige. Manipis pa ang tiwala ko sa'yo, pero makikinig ako.",
    },
    apologize_radio = { "Sige, kalimutan na natin. Ano ang kailangan mo?" },
    apologize_default = { "Sige, ayos na. Magpatuloy na tayo." },
    complain_radio = { "Oo nga. Mahirap talaga sa lahat ng linya." },
    complain_default = { "Oo, mahirap talaga nitong mga nakaraang araw." },
    self_radio = { "Huwag mong sisihin masyado ang sarili mo." },
    self_default = { "Lahat tayo nagkakamali dito." },
    compliment_radio = { "Salamat. Nakakagaan marinig ng maayos sa linya." },
    compliment_default = { "Salamat, na-appreciate ko iyan." },
    gift_unforgivable = {
        "Itago mo iyan. Hindi mo mabibili ang buhay ng isa sa amin.",
        "Ilalis mo iyan sa harap ko. Walang gamit na makakapagpatawad sa ginawa mo.",
    },
    gift_spoiled_backfire = {
        "Nagbibiro ka ba? Bibigyan mo ako ng bulok na basura?",
        "Itago mo iyang sirang gamit mo - pambabastos iyan.",
    },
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
