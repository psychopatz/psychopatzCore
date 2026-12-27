-- Tagalog (TL) overlay for Core 12-feeling openers, reactions, and emotional social acts.
-- Pure ASCII (-), grounded spoken Tagalog matching EN emotional intent.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.RegisterOverlay("TL", {
    -- feeling.opener
    fo_happy_warm = {
        "Uy, buti naman at pamilyar na mukha.",
        "Buti dumaan ka - kailangan ko rin ng maayos na kausap.",
    },
    fo_happy = {
        "Sakto dating mo, maganda mood ko ngayon.",
        "Uy, buti ikaw yan.",
    },
    fo_grateful_warm = {
        "May utang na loob pa ako sa'yo, kaibigan.",
        "Hindi ko pa nakakalimutan yung tulong mo.",
    },
    fo_grateful = {
        "Salamat talaga sa pagtulong mo noon.",
        "Malaking tulong yung ginawa mo para sa akin.",
    },
    fo_flirty_warm = {
        "Uy, nandito ka na naman para pasiglahin yung araw ko.",
        "Tingnan mo nga naman kung sino ang biglang dumaan.",
    },
    fo_flirty = {
        "Aba, maganda pala ang makakasama ko ngayon.",
        "Hindi ko inakalang may ganitong kasama ngayong araw.",
    },
    fo_proud_mercantile = {
        "Ayos ang takbo ng lakad ko nitong mga nakaraang araw.",
        "Maayos ang kalakal sa panig ko, walang reklamo.",
    },
    fo_proud = {
        "Kaya ko pa namang tumayo sa sarili kong paa.",
        "Maganda ang naging takbo ng linggo ko.",
    },
    fo_sad = {
        "Mabigat ang araw... pasensya na, nakikinig ako.",
        "Medyo mabigat ang loob ko ngayon, pagpasensyahan mo na.",
    },
    fo_afraid = {
        "Hinaan mo boses mo - kinakabahan pa rin ako.",
        "Bilisan lang natin, nanginginig pa ang loob ko.",
    },
    fo_guilty = {
        "Alam kong nagkamali ako kanina - pakinggan mo muna ako.",
        "Pasensya na talaga bago pa tayo magsimula.",
    },
    fo_annoyed_rough = {
        "Bilisan mo, maikli na pasensya ko ngayon.",
        "Ano na naman? Diretsuhin mo na.",
    },
    fo_annoyed = {
        "Pakibilisan lang sana, pwede?",
        "Diretsuhin na natin.",
    },
    fo_angry_rough = {
        "May lakas ka pa ng loob kausapin ako ngayon.",
        "Mag-ingat ka sa sasabihin mo.",
    },
    fo_angry = {
        "Huwag mo nang sagarin pasensya ko.",
        "Sabihin mo na kailangan mo tapos dumistansya ka.",
    },
    fo_disgust = {
        "Hay naku - ilayo mo sa akin yan.",
        "Nakakasuya na talaga.",
    },
    fo_suspicious_guarded = {
        "Ipakita mo lang kamay mo habang nag-uusap tayo.",
        "Dahan-dahan lang - ano ba talagang pakay mo?",
    },
    fo_suspicious = {
        "Hindi pa ako kumbinsido, kaya magsabi ka ng totoo.",
        "Sige, nakikinig ako - dahan-dahan lang.",
    },
    fo_calm_kin = {
        "Tahimik naman sa amin. Ano ang nasa isip mo?",
        "Maayos naman dito - sabihin mo lang.",
    },
    fo_calm = {
        "Sige, ano ang kailangan mo?",
        "Tuloy lang, nakikinig ako.",
    },
    fo_fallback = {
        "Oo, sige lang.",
        "Sige, sabihin mo.",
    },

    -- feeling.reaction
    fr_happy = { "Haha - yan ang masarap pakinggan.", "Gumaan kahit papaano ang araw ko." },
    fr_grateful = { "Malaking bagay yan sa panahong ito.", "Hindi ko makakalimutan yang kabaitan mo." },
    fr_flirty = { "Magaling ka mambola ha - mag-ingat ka, baka tumalab.", "Hehe, may dating ka rin pala." },
    fr_proud = { "Tama yan. May halaga pa rin ang sipag.", "Buti may nakakapansin pa ng maayos na gawa." },
    fr_sad = { "Oo nga... walang nagtatagal na madali ngayon.", "Nakakabigat talaga ng dibdib." },
    fr_afraid = { "Teka lang - pakiusap, huwag tayong mag-away.", "Kinakabahan ako... dahan-dahan lang." },
    fr_guilty = { "Oo, kasalanan ko yun. Babawi ako.", "Hindi ko sinasadyang magkaganoon." },
    fr_annoyed = { "Seryoso ba? Huwag ngayon.", "Tama na muna yan." },
    fr_angry = { "Sobra na yan. Umatras ka.", "Ituloy mo pa yan at tapos na tayong mag-usap." },
    fr_disgust = { "Kadiri yan. Ilayo mo sa mukha ko.", "Ayoko niyan. Nakakasuka." },
    fr_suspicious = { "Parang may mali diyan sa sinasabi mo.", "Binabantayan kita sa usapang ito." },
    fr_calm_kin = { "Sige, isa-isa lang natin harapin.", "Ayos lang - mas malala pa ang nalampasan natin." },
    fr_calm = { "Ayos lang. Mabuting malaman.", "Sige, naiintindihan ko." },
    fr_fallback = { "Sige.", "Nakuha ko." },

    -- emotional social acts
    flirt_radio_warm = { "Hehe, itabi mo yang lambing para pag wala tayo sa radyo.", "Baka may nakikinig sa linya natin." },
    flirt_reciprocated_strong = { "Kapag ganyan ka tumingin, makakalimutan kong may delubyo sa labas.", "Alam mo talaga paano pasayahin ang mabigat na linggo." },
    flirt_reciprocated = { "Aba, mambobola ka rin pala. Masarap pakinggan.", "Hehe - hindi ka rin naman pahuhuli." },
    flirt_happy = { "Haha, napangiti mo ako roon ha.", "Buhay pa pala ang pambobola sa gitna ng lahat." },
    flirt_suspicious = { "Teka, dahan-dahan. Ano bang pakay mo?", "Magandang banat - pero ano ba talagang kailangan mo?" },
    flirt_annoyed = { "Itabi mo na yan. Wala ako sa mood sa ganyan.", "Huwag na. Dumistansya ka at maging praktikal tayo." },
    flirt_default = { "Hinay-hinay lang - unahin muna nating mabuhay.", "Hehe, saka na kapag tahimik na ang paligid." },

    comfort_radio = { "Salamat sa mahinahong boses sa radyo. Malaking bagay.", "Salamat sa pangungumusta sa ere." },
    comfort_grateful = { "Salamat... kailangan ko talagang marinig yan ngayon.", "Malaking bagay na may nagmamalasakit pa." },
    comfort_sad = { "Oo... isang araw lang sa bawat pagkakataon. Salamat.", "Mahirap kalimutan pero nakakagaan kahit konti." },
    comfort_aversive = { "Hindi ko kailangan ng awa, ayos lang ako.", "Itabi mo na yan - kaya ko ang sarili ko." },
    comfort_default = { "Salamat. Malalampasan din natin ito.", "Buti may pakialam pa rin sa panahong ito." },

    joke_radio = { "Haha - pinakamasayang narinig ko sa radyo ngayong linggo.", "Kailangan ko ng tawa habang nakabantay." },
    joke_happy = { "Haha! Natawa talaga ako roon.", "Buti may nagpapatawa pa sa panahong ito." },
    joke_annoyed = { "Wala talaga ako sa mood tumawa ngayon.", "Saka na yang biro, hindi ngayon." },
    joke_vulnerable = { "Hehe... pilit na ngiti lang kaya ko ngayon, pero salamat.", "Salamat sa pagsubok kahit kabado pa ako." },
    joke_default = { "Hehe, ayos din. Pampagaan ng tahimik na araw.", "Sige na nga, nakakatawa rin kahit konti." },

    brag_proud = { "Ayos ah - karapat-dapat ka namang magmalaki.", "Magaling. Masarap kasama ang may kakayahan." },
    brag_annoyed = { "Laking yabang. Tingnan natin pag may dumating na kawan.", "Oo na - lahat matapang hanggang maubusan ng bala." },
    brag_suspicious = { "Sige lang. Maniniwala ako kapag nakita ko na.", "Malaking kwento yan - sana mapatunayan mo." },
    brag_default = { "Mabuti naman - huwag ka lang maging pabaya.", "Ayos yan, mukhang kaya mo ang sarili mo." },

    mock_fed_up = { "Sa iba ka na mang-asar. Tapos na tayo.", "Tama na yan. Umalis ka na." },
    mock_angry = { "Nakakatawa ba yan? Subukan mo pang ituloy.", "Tigilan mo yang pang-aasar mo ngayon din." },
    mock_sad = { "Grabe, nang-aasar pa habang mabigat ang araw ko.", "Hindi ko inakalang ganyan ka." },
    mock_annoyed = { "Ang babaw naman niyan. Tapos ka na?", "Itabi mo yang patama mo." },
    mock_default = { "Tama na yan. Walang natatawa.", "Ibaba mo yang tono mo." },

    confess_sad = { "Matapang ka para aminin yan. Nakikinig ako.", "Salamat at nagsabi ka ng totoo kaysa itago." },
    confess_angry = { "Ngayon mo lang sinasabi? Bigyan mo muna ako ng hangin.", "Hindi agad maaayos ng pag-amin yung nasira mo." },
    confess_suspicious = { "Sige... pero buong katotohanan na ba yan?", "Salamat sa pag-amin, pero matatagalan pa bago ako magtiwala ulit." },
    confess_default = { "Ayos lang. Mas mabuting malinaw kaysa tinatago.", "Sige - mabuting sinabi mo nang diretso." },

    insult_feeling_afraid = { "Teka, umatras ka - ayoko ng gulo.", "Sige na, pabayaan mo na lang ako!" },
    insult_feeling_sad = { "Hindi ko kailangang marinig yan ngayon...", "Ang sakit naman magsalita, kahit ganito na ang mundo." },
    threaten_feeling_afraid = { "Teka lang! Ibaba mo yan - ayoko ng away!", "Hinay-hinay - huwag kang gumawa ng masama!" },
    threaten_feeling_angry = { "Subukan mo. Tingnan natin kung sino ang magsisi.", "Maling tao ang binabantaan mo." },
    compliment_feeling_flirty = { "Hehe, ituloy mo pa yan at baka kiligin ako.", "Salamat - iba pala ang dating kapag galing sa'yo." },
    compliment_feeling_proud = { "Salamat - pinaghirapan ko talaga yan.", "Maganda mata mo. Masarap kapag napapansin ang gawa." },
    compliment_feeling_suspicious = { "Oo na. May kapalit ba yang puri mo?", "Magandang pambobola, pero maingat pa rin ako." },
    gift_feeling_grateful_strong = { "Teka - ibinibigay mo talaga ito? Malaking utang na loob ito.", "Salamat talaga. Bihira na ang tulad mo ngayon." },
    gift_feeling_disgust = { "Hindi na, salamat - itabi mo na lang yan.", "Biro ba ito? Hindi ko hahawakan yan." },
    gift_feeling_suspicious = { "Sige... pero ano bang kapalit nito?", "Bigla kang naging galante. Tatanggapin ko, pero maingat ako." },

    -- feeling-aware farewells
    core_fw_p_grateful = { "Salamat ulit sa lahat. Mag-ingat ka sa daan.", "Malaking bagay ka - magkita tayo ulit." },
    core_fw_p_angry = { "Tama na. Aalis na ako.", "Itabi mo na yan - tapos na tayong mag-usap." },
    core_fw_n_feeling_flirty = { "Huwag ka magtagal ha - hihintayin kita sa daan.", "Mag-ingat ka roon, huwag mambobola ng iba." },
    core_fw_n_feeling_grateful = { "Salamat talaga ulit. Mag-ingat ka palagi.", "Hindi ko makakalimutan tulong mo - balik ka lang kapag may kailangan ka." },
    core_fw_n_feeling_sad = { "Sige... mag-ingat ka. Ang dami nang hindi nakakabalik.", "Ayos... ingat ka sa labas, ha?" },
    core_fw_n_feeling_afraid = { "Yuko ka lang at bilisan - tahimik masyado sa paligid.", "Magtago ka sa lilim ha? Bantayan mo paligid." },
    core_fw_n_feeling_angry = { "Sige, umalis ka na - mas mabuting huwag muna tayo mag-usap.", "Mabuti pa nga. Lakad na." },
    core_fw_n_feeling_suspicious = { "Sige. Ipakita mo kamay mo habang papaalis ka.", "Nakaantabay ako - lakad na." },

    -- feeling-aware core openings, events & gossip
    core_open_feeling_grateful = { "Uy - hindi ko pa nakakalimutan tulong mo. Ano kailangan mo?", "Buti ikaw yan - laging maaasahan." },
    core_open_feeling_flirty = { "Uy, lagi mo talagang pinapasaya ang nakakapagod na bantay.", "Tingnan mo nga naman kung sino ang biglang dumaan." },
    core_open_feeling_proud = { "Maayos ang takbo sa panig namin - matatag pa rin. Anong balita?", "Ayos ang lahat dito, nakakaya naman." },
    core_open_feeling_sad = { "Mabigat ang mga nakaraang araw... pasensya na, nakikinig ako.", "Medyo mabigat ang loob ko ngayon, ayos ka lang ba?" },
    core_open_feeling_afraid = { "Hinaan mo boses mo - kinakabahan ako sa paligid. Bilisan natin.", "Bantayan mo ang likod mo - ano kailangan mo?" },
    core_open_feeling_guilty = { "Alam kong nagkamali ako kanina - pakinggan mo muna ako.", "May utang akong paumanhin bago tayo mag-usap." },
    core_open_feeling_angry = { "Huwag mo akong subukan ngayon. Sabihin mo kailangan mo.", "Maikli pasensya ko ngayon - diretsuhin mo na." },
    core_open_feeling_disgust = { "Hay - bilisan mo at dumistansya ka.", "Hindi ako natutuwang makita ka ngayon. Ano kailangan mo?" },
    core_open_feeling_suspicious = { "Teka lang diyan - ipakita mo kamay mo habang nag-uusap tayo.", "Hindi pa ako kumbinsido sa'yo, magsabi ka ng totoo." },
    dep_confirmed_sad = { "Masakit umalis nang ganito... mag-ingat ka pa rin." },
    dep_confirmed_angry = { "Mas mabuti pa ngang mag-isa kaysa makasama ka." },
    rec_admire_grateful = { "Pagkatapos ng tulong mo sa akin? Sasama ako sa'yo." },
    rec_fear_afraid = { "Sige na, ibaba mo yan - sasama ako, huwag mo lang akong saktan." },
    rec_adm_acc_grat = { "Salamat sa Diyos... iniligtas mo kami. Sisipagan namin dito." },
    corpse_comrade_sad = { "Hindi pa rin ako makapaniwala na wala ka na, {target.name}... pahinga ka na." },
    corpse_friend_guilty = { "Dapat nasa tabi mo ako, {target.name}... kasalanan ko ito." },
    death_report_sad = { "Ang sakit pa ring sabihin... hindi na nakabalik si {target.name}." },
    death_sacrifice_grateful = { "Utang ko ang buhay ko kay {target.name} - siya ang humarang para makaligtas kami." },
})
