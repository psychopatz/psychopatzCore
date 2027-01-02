-- Tagalog (TL) overlay pack for Core ambient banter stories & interrupted-activity pool.
-- Loaded only when active language is TL. Pure ASCII '-', Kahlua2-safe Lua 5.1.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.RegisterOverlay("TL", {
    -- social_ambient_banter.lua
    banter_world_witnessed = {
        "Nakita ko mismo ang {slot.subject} malapit sa {slot.location} {slot.time}.",
        "Hindi ito tsismis - nakita kong gumagalaw ang {slot.subject} sa banda ng {slot.location} {slot.time}.",
    },
    banter_world_radio = {
        "Narinig ko sa {slot.channel} - pinag-uusapan nila ang {slot.claim}.",
        "Kakasabi lang sa {slot.channel} tungkol sa {slot.claim}.",
    },
    banter_world_radio_short = {
        "Narinig ko sa radyo ang tungkol sa {slot.subject} malapit sa {slot.location} {slot.time}.",
        "May usapan sa radyo tungkol sa {slot.subject} sa {slot.location}.",
    },
    banter_world_rumor = {
        "Usap-usapan sa daan na lumitaw ang {slot.subject} malapit sa {slot.location} {slot.time}.",
        "May nagkuwento sa daan tungkol sa {slot.subject} sa {slot.location}.",
    },
    banter_world_fallback = {
        "May narinig akong balita ng gulo sa kabilang kalsada kanina.",
        "Sabi ng mga tao mas delikado na raw sa kabilang kanto.",
    },
    banter_reply_believe_mercantile = {
        "Ibig sabihin tataas ang presyo ng bala at gamot bago mag-Biyernes.",
        "Kung totoo iyan, uubusin ng mga tao ang de-lata bago dumilim.",
    },
    banter_reply_believe_rough = {
        "Hayaan silang lumapit. Handa naman ako.",
        "Edi maghanda na tayo ng mabigat at maunang pumutok.",
    },
    banter_reply_believe_warm = {
        "Sana nakaligtas ang mga taong nandoon.",
        "Sana nakalayo sila bago lumala.",
    },
    banter_reply_believe_default = {
        "Mabuting malaman. Iiwas muna tayo sa {slot.location}.",
        "Salamat sa babala - lalayo muna ako sa {slot.location}.",
    },
    banter_reply_skeptical = {
        "Kalahati ng balita sa radyo takot at hula lang. Tingnan muna natin.",
        "Baka totoo, baka natataranta lang sila. Maging alerto pa rin.",
    },
    banter_reply_dismiss = {
        "Parang tsismis lang sa daan iyan. Hindi ako basta naniniwala.",
        "Maniniwala lang ako kapag nakita ko na mismo.",
    },
    banter_reply_fallback = {
        "Mabuting malaman. Mag-ingat tayo sa labas.",
        "Sige - huwag tayong magpabaya.",
    },

    -- social_core_stories_ambient.lua: quirk_reveal
    amb_quirk_smoker = {
        "Ipapalit ko kalahati ng de-lata ko para sa isang malinis na kaha ng sigarilyo ngayon.",
        "Tinitipid ko pa ang huling dalawang sigarilyo ko mula Muldraugh.",
    },
    amb_quirk_teetotaler = {
        "Nakakita ako ng dalawang bote ng alak kanina pero iniwan ko. Hindi ko talaga gusto iyon.",
        "Pinag-aagawan ng iba ang alak, pero kahit malamig hindi ako umiinom niyan.",
    },
    amb_quirk_bookworm = {
        "Tumingin ka kapag dumaan tayo sa aklatan. Mauubusan na ako ng babasahin.",
        "Natapos ko na ang huling libro ko dalawang gabi na ang nakalipas.",
    },
    amb_quirk_coffee = {
        "Ano kaya ang pakiramdam ng isang mainit na tasa ng tunay na kape bago sumikat ang araw.",
        "Hindi nakakagising ang malamig na pagkain. Maglalakad ako ng malayo para sa kape.",
    },
    amb_quirk_fallback = {
        "Nakakatawa kung ano-anong maliliit na bagay ang hahanapin mo kapag walang-wala na.",
        "Hindi ko inakalang hahanap-hanapin ko ang simpleng nakasanayan noon.",
    },
    amb_quirk_r_tease = {
        "Sige na nga. Bantay muna sa daan bago luho.",
        "Oo na, nakakasabay naman ako. Nangangarap lang.",
    },
    amb_quirk_r_symp_bond = {
        "Alam kong maaasahan kita. Tingnan kaya natin kung may sobra sa mga bag natin?",
        "Masarap may kasamang nakakaintindi. Silipin natin ang ekstrang gamit?",
    },
    amb_quirk_r_symp = {
        "Salamat. Masarap kasama ang nakakaintindi.",
        "Kapag nakakita ka, sagot ko ang unang rasyon.",
    },
    amb_quirk_r_prag = {
        "Tama ka diyan. Bigat lang sa bag ang naglilimita sa atin.",
        "Oo nga - kung magaan lang, binitbit ko na lahat.",
    },

    -- world_rumor
    amb_rumor_witnessed = {
        "Nakita ko mismo ang {slot.subject} malapit sa {slot.location} {slot.time}.",
        "Hindi ito tsismis - nakita kong dumaan ang {slot.subject} sa {slot.location} {slot.time}.",
    },
    amb_rumor_radio = {
        "Narinig ko sa {slot.channel} ang tungkol sa {slot.claim}.",
        "Pinag-uusapan sa {slot.channel} ang {slot.claim}.",
    },
    amb_rumor_road = {
        "Sabi ng mga nakasalubong natin may {slot.subject} malapit sa {slot.location} {slot.time}.",
        "Narinig ko sa daan na may {slot.subject} sa bandang {slot.location}.",
    },
    amb_rumor_fallback = {
        "May balita ng gulo sa kabilang kalsada kanina.",
        "Sabi nila mas matindi na ang peligro sa labas ng bayan.",
    },
    amb_rumor_r_bel_bond = {
        "Buti pinagkakatiwalaan mo ang sabi ko. Ano ang susunod nating galaw?",
        "Hindi kita ililigaw - ano ang desisyon natin ngayon?",
    },
    amb_rumor_r_bel = {
        "Tama. Mas mabuting umikot kaysa ma-ambush.",
        "Sige, babantayan ko ang mga gilid ng daan.",
    },
    amb_rumor_r_skep = {
        "Siguro. Pero walang mawawala kung handa pa rin tayo.",
        "May punto ka - pinapasa ko lang ang narinig ko.",
    },
    amb_rumor_r_dis = {
        "Ikaw bahala. Huwag mong sabihing hindi kita binalaan.",
        "Sana tama ka para hindi na tayo umikot.",
    },

    -- personality_tell
    amb_pers_compassion = {
        "Ang hirap pa ring tanggihan ng mga ligaw na mukhang gutom na gutom.",
        "Masakit sa loob dumaan lang sa mga taong halatang ilang araw nang walang kain.",
    },
    amb_pers_guarded = {
        "Ang daming bagong mukha sa kalsada nitong mga araw. Hindi ako komportable.",
        "Bawat estranghero sa daan nakakakaba na.",
    },
    amb_pers_fallback = {
        "Mahirap malaman kung sino ang mapagkakatiwalaan hanggang sa gipitan.",
        "Dati mabait lahat dito. Ngayon bawat isa nag-iingat na.",
    },
    amb_pers_r_soft = {
        "Buti may nakakaintindi pa rin ng ganyan.",
        "Oo nga... pipiliin lang natin nang maingat ang pagkakataon.",
    },
    amb_pers_r_caut = {
        "Tama naman. Kaligtasan muna bago ang lahat.",
        "Nakuha ko. Hindi naman ako nagpapabaya.",
    },
    amb_pers_r_blunt_rival = {
        "Madaling magsalita nang malamig kapag hindi ikaw ang nagbubuhat. Ingat ka sa pananalita mo.",
        "Inasahan ko nang sasabihin mo iyan. Lagi mong sinusukuan ang iba.",
    },
    amb_pers_r_blunt = {
        "Oo, narinig kita. Unahin muna ang grupo natin.",
        "Mahigpit pakinggan, pero naiintindihan ko kung bakit.",
    },

    -- downtime_weather
    amb_wx_rain = {
        "Tagos na sa damit ko ang ulan. Ang hirap makarinig ng paligid.",
        "Maputik na naman ang daan kapag nagtuloy-tuloy ito.",
    },
    amb_wx_cold = {
        "Tagos sa jacket ang lamig ng hangin ngayon.",
        "Naninigas na ang daliri ko - sana makahanap tayo ng tuyong silungan.",
    },
    amb_wx_winter = {
        "Ang tindi pala ng taglamig dito kapag walang kuryente at init.",
        "Umuusok na ang hininga natin. Galaw-galaw muna para hindi manigas.",
    },
    amb_wx_fallback = {
        "Tahimik ngayon. Halos nakakakaba pa nga.",
        "Pahinga muna saglit habang kalmado - hindi ito nagtatagal.",
    },
    amb_wx_r_steady = {
        "Huwag mong batiin. Sulitin natin ang katahimikan.",
        "Sige, hihinga muna ako habang may pagkakataon.",
    },
    amb_wx_r_alert_bond = {
        "Lagi mo akong pinapaalalahanan - sige, ano ang plano natin dito?",
        "Bantay ko ang likod mo rito. Magtatago ba tayo o susuyurin ang paligid?",
    },
    amb_wx_r_alert = {
        "Gising ang mata ko. Walang makakalapit nang basta-basta.",
        "Bantay ko ang puno sa gilid. Magpahinga ka muna saglit.",
    },
    amb_wx_r_grum = {
        "Totoo iyan. Isa-isang hakbang lang muna.",
        "Sinabi mo pa. At least buhay pa tayo.",
    },

    -- core.social.interrupted_activity
    int_act_eating = {
        "Sandali lang - lunukin ko lang ito. Ano kailangan mo?",
        "Kumakain lang saglit bago tayo umalis. Bilisan lang natin, ayos ba?",
        "Naabutan mo akong kumakain. Sige, nakikinig ako.",
    },
    int_act_drinking = {
        "Umiinom lang saglit. Ano ang kailangan mo?",
        "Sandali lang, isara ko lang itong bote - sige, sabihin mo.",
        "Nakakauhaw sa daan. Ano ang maitutulong ko?",
    },
    int_act_smoking = {
        "Nagpapahinga lang saglit at nagyoyosi. Ano iyon?",
        "Nagyoyosi lang habang tahimik pa - ano kailangan mo?",
    },
    int_act_reading = {
        "Sandali, lagyan ko lang ng tanda itong pahina. Ano iyon?",
        "Ngayon lang nakasingit magbasa - sige, ano kailangan mo?",
    },
    int_act_watch = {
        "Naka-bantay ako ngayon - bilisan mo lang para nakatingin pa rin ako sa paligid.",
        "Naka-duty pa ako rito. Sabihin mo na ang kailangan mo.",
    },
    int_act_packing = {
        "Nag-eempake na kami para umalis - bilisan lang natin.",
        "Inaayos na namin ang gamit. Ano kailangan mo bago kami tumulak?",
    },
    int_act_fallback = {
        "Sige - may isang minuto ako.",
        "Ano ang nasa isip mo?",
    },
})

return true
