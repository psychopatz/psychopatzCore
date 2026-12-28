-- Tagalog (TL) overlay for Core social love, miss-you, and affection pools.
-- Pure ASCII (-), grounded spoken Tagalog matching EN emotional intent.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.RegisterOverlay("TL", {
    -- social.act.express_love
    love_estranged = {
        "Huwag mo nang gamitin ang salitang yan pagkatapos ng nangyari sa atin.",
        "Huli na para sabihin mo yan ngayon, hindi ba?",
    },
    love_hostile_aversive = {
        "Itabi mo yan. Malayo tayo sa ganyang turingan.",
        "Huwag ka nang magsayang ng laway sa pambobola.",
    },
    love_radio_lover = {
        "Mahal din kita. Mag-ingat ka diyan at bumalik ka sa akin.",
        "Mahal din kita. Bantayan ang paligid at umuwi ka nang ligtas, ha?",
    },
    love_radio_family = {
        "Mahal din kita. Huwag kang magpabaya diyan, narinig mo?",
        "Mahal din kita. Panatilihing bukas ang radyo at umuwi nang maayos.",
    },
    love_radio_default = {
        "Buti narinig ko boses mo sa radyo. Mag-ingat ka diyan.",
        "Salamat. Ingatan mo sarili mo sa labas.",
    },
    love_spouse_strong = {
        "Mahal din kita. Ikaw lang ang nagpapakatino sa akin sa gulong ito.",
        "Mahal na mahal din kita. Huwag na huwag kang mawawala sa akin.",
    },
    love_lover_warm = {
        "Mahal din kita. Kahit anong mangyari, magkasama tayo.",
        "Mahal din kita, palagi.",
    },
    love_family_parent = {
        "Mahal din kita, anak. Lumapit ka lang at mag-ingat palagi.",
        "Mahal din kita. Alam mong lagi kitang babantayan.",
    },
    love_family_sibling = {
        "Hehe - mahal din kita. Huwag kang masyadong madrama ngayon.",
        "Mahal din kita. Lagi akong nasa likod mo kahit anong mangyari.",
    },
    love_family_default = {
        "Mahal din kita. Pamilya na lang ang meron tayo rito.",
        "Mahal din kita. Buti magkasama pa rin tayo.",
    },
    love_friend_warm = {
        "Hehe - ganun din ako sa'yo. Wala akong ibang gustong kasama sa laban.",
        "Malaking bagay yan, kaibigan. Parang pamilya na kita rito.",
    },
    love_stranger_suspicious = {
        "Teka - hinay-hinay lang. Halos hindi pa tayo magkakilala.",
        "Ha... ayos ka lang ba? Nauntog ka ba kanina?",
    },
    love_default = {
        "Salamat sa sinabi mo. Masarap makarinig ng ganyan sa panahong ito.",
        "Hehe - buti magkakampi tayo.",
    },

    -- social.act.miss_you
    miss_aversive = {
        "Hindi ko masasabing ganun din ako. Ano ang kailangan mo?",
        "Itabi mo yang drama - diretso na lang tayo sa usapan.",
    },
    miss_radio_close = {
        "Na-miss din kita. Bilisan mo at umuwi ka nang maayos.",
        "Parang ang tagal na nating hindi nag-usap. Mag-ingat ka hanggang makabalik.",
    },
    miss_lover = {
        "Sobrang na-miss kita. Bawat oras na wala ka parang isang linggo.",
        "Salamat sa Diyos at nakabalik ka. Halos mabaliw na ako sa kakahintay.",
    },
    miss_family = {
        "Na-miss din kita. Huwag mo na akong takutin nang ganyan, ha?",
        "Buti nakabalik ka nang buo. Na-miss kong nandito ka.",
    },
    miss_friend = {
        "Buti nakabalik ka na. Masyadong tahimik ang kampo pag wala ka.",
        "Na-miss din kita, kaibigan. Buti humihinga ka pa.",
    },
    miss_suspicious = {
        "Ganun na ba tayo kakilala? Pero sige, buhay pa naman ako.",
        "Sige... buti nakatayo pa tayo pareho.",
    },
    miss_default = {
        "Masarap makakita ng pamilyar na mukhang buhay pa.",
        "Buti nalampasan nating dalawa ang isa pang araw.",
    },

    -- social.affection.hug.accept
    aff_hug_acc_lover = { "Halika nga rito.", "Oo - halika. Kailangan ko rin yan." },
    aff_hug_acc_family = { "Halika rito. Laging may yakap para sa'yo.", "Halika, pahinga muna tayo kahit saglit." },
    aff_hug_acc_friend = { "Halika, kaibigan. Mahaba ang araw natin.", "Oo, halika - deserve natin ng saglit na pahinga." },
    aff_hug_acc_distressed = { "Oo... pakiusap. Kahit saglit lang.", "Halika... kailangan ko talaga yan ngayon." },
    aff_hug_acc_default = { "Sige, halika rito.", "Sige - lumapit ka." },

    -- social.affection.kiss.accept
    aff_kiss_acc_lover_strong = { "Akala ko hindi ka na magtatanong. Halika rito.", "Halika, mahal - saglit lang bago umingay ulit ang mundo." },
    aff_kiss_acc_lover = { "Halika nga rito.", "Oo... dito ka." },
    aff_kiss_acc_default = { "Halika saglit.", "Sige - lumapit ka." },

    -- social.affection.kiss_forehead.accept
    aff_fkiss_acc_family = { "Halika rito.", "Tigil ka muna saglit - halika." },
    aff_fkiss_acc_lover = { "Halika... nandito ako.", "Lumapit ka saglit, mahal." },
    aff_fkiss_acc_default = { "Halika saglit.", "Sige, tigil ka muna." },

    -- social.affection.refuse
    aff_ref_radio = { "Mahirap gawin yan sa radyo - itabi mo hanggang magkita tayo.", "Saka na kapag magkaharap na tayo, ha?" },
    aff_ref_estranged = { "Huwag mo akong hawakan. Hindi pa tayo ayos.", "Itabi mo kamay mo. Wala pa tayo diyan ngayon." },
    aff_ref_despised = { "Umatras ka. Huwag kang lumapit nang ganyan.", "Huwag. Dumistansya ka sa akin." },
    aff_ref_family_boundary = { "Teka - pamilya tayo. Yakap lang, ayos?", "Oy - yakap lang, panatilihin nating pampamilya." },
    aff_ref_low_approval = { "Teka, dahan-dahan. Hindi pa tayo ganun kalapit.", "Hinay-hinay - bigyan mo muna ako ng distansya." },
    aff_ref_default = { "Hindi muna ngayon, pwede? Bigyan mo ako ng espasyo.", "Ipagpaliban muna natin yan." },

    -- social.affection.afterglow
    aff_after_lover = { "Ang sarap humawak sa totoong tao kahit saglit lang.", "Sige... balik tayo sa laban. Mahal kita." },
    aff_after_family = { "Ayan. Medyo gumaan na ang loob ko.", "Buti nagtutulungan pa rin tayo." },
    aff_after_friend = { "Sige, lakad ulit. Salamat doon.", "Kailangan ko yun. Tara na." },
    aff_after_comfort = { "Salamat... hindi na gaanong nanginginig ang kamay ko.", "Salamat talaga. Kumalma kahit papaano ang dibdib ko." },
    aff_after_default = { "Sige - medyo gumaan na.", "Ayos. Balik tayo sa pagbabantay." },

    -- social.affection.cancelled
    aff_cancel_voluntary = { "Sige - sa susunod na lang.", "Mukhang nagmamadali ka. Mamaya na lang." },
    aff_cancel_weapon = { "Teka - ibaba mo muna yang armas mo bago ka lumapit.", "Hinay-hinay sa hawak mo! Saka na yan." },
    aff_cancel_danger = { "Hindi ngayon - may kalaban! Alerto!", "Teka muna - may paparating sa atin!" },
    aff_cancel_cramped = { "Masyadong masikip dito - usog tayo nang konti.", "Walang maayos na puwesto rito - labas tayo nang isang hakbang." },
    aff_cancel_busy = { "Teka lang - abala pa kamay ko ngayon.", "Sandali lang, tatapusin ko muna ito." },
    aff_cancel_default = { "Sige - mamaya na lang siguro.", "Hindi maganda ang tiyempo - bawi na lang tayo." },

    -- social.affection.hug.offer
    aff_hug_offer_reunion = { "Uy - nakabalik ka na rin! Halika, payakap nga.", "Salamat at nakauwi ka nang buo. Halika saglit." },
    aff_hug_offer_combat = { "Muntik na tayo roon. Halika saglit bago tayo umalis.", "Buhay pa tayo... halika, kailangan ko ng yakap." },
    aff_hug_offer_injured = { "Uy, mukhang bugbog ka ah. Halika saglit at huminga muna.", "Grabe yung tama kanina... halika, alalayan kita saglit." },
    aff_hug_offer_grief = { "Uy... huwag mong solohin yan. Halika rito.", "Mabigat ang araw. Halika saglit kung kailangan mo." },
    aff_hug_offer_lover = { "Mahal - tahimik sandali ang paligid. Halika saglit?", "May sandali ka ba bago tayo kumilos ulit? Halika." },
    aff_hug_offer_family = { "Uy - may sandali ka ba para sa yakap bago tayo lumakad?", "Tahimik muna ngayon. Halika saglit." },
    aff_hug_offer_default = { "Uy - nakakapagod na araw. May sandali ka?", "Tahimik sandali - halika muna rito." },

    -- social.affection.kiss.offer
    aff_kiss_offer_reunion = { "Sobrang na-miss kita. Halika saglit, mahal.", "Nakabalik ka nang ligtas - huwag kang dumaan nang walang halik." },
    aff_kiss_offer_combat = { "Akala ko katapusan na natin kanina. Halika, mahal.", "Humihinga pa tayo. Halika, pahalik saglit habang nanginginig pa ako." },
    aff_kiss_offer_default = { "Mahal - tahimik sandali ang paligid. Halika?", "May sandali ka ba para sa akin bago tayo bumalik sa gawain?" },

    -- social.affection.witness
    aff_wit_family_parents = { "Tama na yang lambingan niyo habang nakatayo pa ako rito.", "Hehe - buti hindi pa nawawala ang lambing niyo kahit ganito na ang mundo." },
    aff_wit_friend = { "Hehe - ako na muna magbabantay habang nagpapahinga kayo.", "Masarap makita na may nagmamahalan pa rin sa panahong ito." },
    aff_wit_default = { "Hehe - sige, titingin na lang ako sa kabila.", "Nakakatuwang makakita ng normal kahit saglit." },

    -- social.affection.spam_amused
    aff_spam_amused_lover = { "Hehe - medyo makulit ka sa lambing ngayon ah.", "Ulit? Sige na nga, pasalamat ka at mahal kita." },
    aff_spam_amused_family = { "Hehe - oo na, oo na, narinig ko na kanina.", "Parang sobrang malambing mo naman ngayong araw." },
    aff_spam_amused_default = { "Hehe - hindi ba kakagawa lang natin niyan?", "Hinay-hinay lang - nakuha ko na." },

    -- social.affection.spam_weirded
    aff_spam_weird_lover = { "Teka - tumigil ka saglit. Paulit-ulit ka... nakalmot ka ba?", "Sandali - kakaiba kilos mo ngayon. Ayos ka lang ba talaga?" },
    aff_spam_weird_family = { "Teka - bakit mo inuulit-ulit yan? May tinatago ka bang kagat?", "Kinakabahan na ako sa'yo - sabihin mo kung anong problema." },
    aff_spam_weird_rough = { "Tama na - kakaiba na kilos mo, nakakakaba ka.", "Anong nangyayari sa'yo? Itigil mo yan at magsalita ka nang maayos." },
    aff_spam_weird_default = { "Kakaiba kilos mo ngayon - ayos ka lang ba?", "Teka, dahan-dahan. Bakit mo paulit-ulit na sinasabi yan?" },

    -- social.affection.spam_annoyed
    aff_spam_annoyed_lover = { "Tama na muna - bigyan mo ako ng hangin saglit, pwede?", "Mahal, seryoso, pahinga muna ako kahit limang minuto." },
    aff_spam_annoyed_family = { "Tama na muna - bigyan mo ako ng konting espasyo.", "Seryoso, tigilan mo muna yan. Kailangan ko ng hangin." },
    aff_spam_annoyed_rough = { "Tama na! Umatras ka at bigyan mo ako ng espasyo.", "Tapos na ako rito - lumayo ka muna." },
    aff_spam_annoyed_default = { "Tama na muna - bigyan mo ako ng espasyo.", "Sobra na yan. Tigilan muna natin." },
})

return true
