-- Tagalog (TL) overlay for PsychopatzCore actor_departure Dialogue pools.
-- Loaded only when active language is TL. Pure ASCII.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.RegisterOverlay("TL", {
    dep_wind_friend = {
        "Nagsisimula na akong mag-ayos ng gamit - may konting oras pa kung may kailangan ka.",
        "Hindi na kami magtatagal dito, kaibigan, pero may liwanag pa naman.",
    },
    dep_wind_positive = {
        "Inaayos ko na ang bag ko maya-maya - may oras pa tayong mag-usap kung gusto mo.",
        "Maghahanda na akong umalis maya-maya, paalala lang.",
    },
    dep_wind_negative = {
        "Wala akong balak magtagal pa rito.",
        "Naghahanda na akong lumakad - huwag mong asahang uupo lang ako rito buong araw.",
    },
    dep_wind_default = {
        "Nagsisimula na kaming mag-ligpit bago bumiyahe ulit.",
        "Kailangan na naming ayusin ang mga gamit namin maya-maya.",
    },
    dep_pack_friend = {
        "Halos tapos na akong mag-impake, kaibigan - magsabi ka na kung may kailangan ka pa.",
        "Tinatalian ko na ang huling gamit ko - aalis na rin kami maya-maya.",
    },
    dep_pack_positive = {
        "Halos nakahanda na - may ilang minuto pa bago ako lumakad.",
        "Sinasara ko na ang bag ko - habol ka na kung may kailangan ka pa.",
    },
    dep_pack_negative = {
        "Huling sabi na - nakasabit na ang bag ko at aalis na ako.",
        "Patapos na akong mag-impake. Sabihin mo agad kung ano ang kailangan mo.",
    },
    dep_pack_default = {
        "Tinapos ko lang ang pag-impake - aalis na kami sa ilang sandali.",
        "Nakasintas na ang bota, ayos na ang gamit - oras na para lumakad.",
    },
    dep_roll_friend = {
        "Oras na para bumiyahe - mag-ingat ka rito, ha?",
        "Aalis na ako, kaibigan. Bantayan mo ang mga kanto.",
    },
    dep_roll_positive = {
        "Hudyat na iyon - lalakad na kami. Mag-ingat ka riyan.",
        "Bibiyahe na kami bago dumilim. Ingatan mo ang sarili mo.",
    },
    dep_roll_negative = {
        "Tapos na tayo rito. Aalis na kami.",
        "Tapos na ang oras - aalis na kami sa puwestong ito.",
    },
    dep_roll_default = {
        "Sige, oras na para kumilos. Kita na lang sa daan.",
        "Bibiyahe na kami - hindi puwedeng magtagal sa isang lugar.",
    },
    dep_whold_chopper = {
        "Naririnig mo ang helikopter? Walang lalabas sa kalsada hangga't hindi umaalis iyan.",
        "Umiikot ang chopper sa itaas - magtatago muna kami ng isang oras pa.",
    },
    dep_whold_blizzard = {
        "Magyeyelo kami sa ganitong bagyo ng niyebe - hihintayin muna namin ng isang oras pa.",
        "Hindi kami maglalakad sa gitna ng blizzard - magpapalipas muna rito.",
    },
    dep_whold_friend = {
        "Masyadong masama ang panahon para umalis ngayon - ayos lang ba kung magpalipas pa kami ng isang oras?",
        "Malakas ang unos sa labas - maghihintay muna kami hanggang humupa.",
    },
    dep_whold_default = {
        "Masyadong masungit ang panahon para lumakad - maghihintay muna ng isang oras.",
        "Ipagpapaliban muna ang alis hanggang humina ang bagyo.",
    },
    dep_ask_dest_warm = {
        "Mananatili pa siguro kami ng {slot.time_phrase}, tapos tutuloy papuntang {slot.destination}.",
        "Balak naming umalis sa loob ng {slot.time_phrase} - susunod na hinto ay {slot.destination}.",
    },
    dep_ask_dest_friend = {
        "May {slot.time_phrase} pa kami rito, kaibigan - pagkatapos tutulak na papuntang {slot.destination}.",
        "Tinatayang {slot.time_phrase} pa bago kami pumunta sa {slot.destination}.",
    },
    dep_ask_dest_neutral = {
        "Aalis kami sa loob ng {slot.time_phrase}, papuntang {slot.destination}.",
        "Mananatili pa kami rito ng {slot.time_phrase} bago lumipat sa {slot.destination}.",
    },
    dep_ask_secret_neg = {
        "Aalis ako sa loob ng {slot.time_phrase}. Kung saan ako pupunta, akin na lang iyon.",
        "Mga {slot.time_phrase} pa - at hindi ko sinasabi ang ruta ko sa hindi ko pinagkakatiwalaan.",
    },
    dep_ask_resident = {
        "Nakadestino ako rito - wala akong balak umalis anumang oras.",
        "Dito ang base ko ngayon, kaya dito lang ako.",
    },
    dep_ask_time_only = {
        "Tinatayang magtatagal pa ako ng {slot.time_phrase} bago lumakad ulit.",
        "May {slot.time_phrase} pa ako rito bago kailanganing umalis.",
    },
    dep_ask_default = {
        "Hindi nakatali sa orasan ngayon - aalis kapag handa na.",
        "Tinitingnan pa namin ang liwanag at ang daan sa unahan.",
    },
    dep_ext_ok_friend = {
        "Para sa iyo? Sige - maghihintay pa ako ng isang oras, huwag lang magtagal nang sobra.",
        "Sige, kaibigan, ipagpapaliban ko muna nang kaunti ang alis namin.",
    },
    dep_ext_ok_positive = {
        "Ayos lang - makakapagbigay pa ako ng dagdag na isang oras bago bumiyahe.",
        "Walang problema, maghihintay muna ako nang kaunti bago umalis.",
    },
    dep_ext_ok_negative = {
        "Sige - dagdag na isang oras lang, at iyon lang.",
        "Maghihintay ako nang kaunti, isang beses lang. Huwag nang humirit.",
    },
    dep_ext_ok_default = {
        "Sige, mabibigyan kita ng konting dagdag na oras bago kami umalis.",
        "Kopya - mananatili pa kami nang kaunti, pagkatapos tutuloy na talaga.",
    },
    dep_ext_no_friend = {
        "Pasensya na, kaibigan - sagad na talaga ang oras ko.",
        "Gusto ko sanang magtagal pa, pero kailangan naming maunahan ang dilim.",
    },
    dep_ext_no_positive = {
        "Hindi ko na maiuurong pa - kailangan nang umusad habang maluwag ang daan.",
        "Mas nagtagal na kami kaysa sa plano, pasensya - kailangan sumunod sa iskedyul.",
    },
    dep_ext_no_negative = {
        "Hindi ako maghihintay para sa iyo - nakatakda na ang lakad ko.",
        "Malabo. Sobra na ang ipinaghintay ko.",
    },
    dep_ext_no_default = {
        "Hindi na puwedeng maghintay pa - kailangan nang ituloy ang biyahe.",
        "Wala nang antala - kailangan ko nang bumalik sa kalsada.",
    },
    dep_rel_friend = {
        "Salamat sa abiso, kaibigan. Mag-ingat ka rito - kita ulit sa susunod.",
        "Masayang nagkita tayo. Lalakad na ako para makapagpatuloy ka.",
    },
    dep_rel_positive = {
        "Sige - salamat sa pagtanggap. Ingat sa daan.",
        "Salamat - aayusin ko na ang gamit ko at aalis na.",
    },
    dep_rel_negative = {
        "Sige - handa na rin naman akong umalis.",
        "Naintindihan. Mag-iimpake na at aalis.",
    },
    dep_rel_default = {
        "Sige, ayos na ang lahat - lalakad na ako. Maging alerto ka.",
        "Kopya - tutuloy na sa daan. Mag-ingat ka riyan.",
    },
    dep_force_friend = {
        "Seryoso ka? Pagkatapos ng lahat, itataboy mo ako? Sige - aalis na ako.",
        "Hindi ko inakalang ipagtatabuyan mo ako nang ganyan. Malinaw na.",
    },
    dep_force_positive = {
        "Sige, sige - hindi na kailangang sumigaw. Kukunin ko ang bag ko at aalis.",
        "Kalma lang - kung ayaw mo sa akin dito, aalis ako. Hindi ko makakalimutan ang tono mo.",
    },
    dep_force_negative = {
        "Mas mabuti pa nga. Sa iyo na ang lupang ito - tapos na ako sa iyo.",
        "Ayos lang. Huwag kang umasa ng tulong sa susunod nating pagkikita.",
    },
    dep_force_default = {
        "Malinaw - aalis na ako rito. Tandaan mo kung paano ka makitungo sa tao.",
        "Bahala ka - kukunin ko ang gamit ko at aalis sa teritoryo mo.",
    },
    dep_forcew_chopper = {
        "Pinapaalis mo kami habang may chopper sa itaas?! Walang puso - hindi ko ito makakalimutan!",
        "Itataboy mo kami sa kalsada habang hinahatak ng chopper ang mga patay? Grabe ka!",
    },
    dep_forcew_friend = {
        "Sa ganitong panahon? Akala ko mas maayos ka riyan. Aalis na ako, at tapos na tayo.",
        "Pinapaalis mo ako sa gitna ng bagyo na parang ligaw na aso. Hindi ko ito malilimutan.",
    },
    dep_forcew_negative = {
        "Nagpapalayas sa gitna ng bagyo? Napakasama mo. Tandaan mo ang mukha ko.",
        "Walang awa - ipagtatabuyan kami sa ganitong unos. Kakalat ang balita tungkol sa iyo.",
    },
    dep_forcew_default = {
        "Pinapaalis mo kami sa gitna ng bagyo? Hindi kapani-paniwala - aalis na ako, huwag kang hihingi ng tulong.",
        "Sa ganitong panahon? Sige - tatandaan ko kung anong klaseng tao ka.",
    },
    dep_pub_friend = {
        "Kalma lang - pampublikong lugar ito, hindi sala mo. Huminahon ka muna.",
        "Hindi mo pag-aari ang kalsadang ito, kaibigan. Huminga ka muna.",
    },
    dep_pub_positive = {
        "Teka lang - bukas na kalsada ito, pareho lang tayong may karapatan dito.",
        "Pampublikong daan ito - hindi ako aalis dahil lang sa sigaw mo.",
    },
    dep_pub_negative = {
        "Hindi mo pag-aari ang bayang ito. Subukan mo pa at magkakaproblema tayo.",
        "Pampublikong kalye ito - subukan mong paalisin ako at makikita mo.",
    },
    dep_pub_default = {
        "Pampublikong daan ito - hindi ako aalis dahil lang sinabi mo.",
        "Hindi mo pribadong bakuran ito. Aalis ako kapag handa na ako.",
    },
    dep_bad_friend = {
        "Sobra na ang narinig ko sa iyo. Kukunin ko ang gamit ko at aalis - huwag mo akong sundan.",
        "Hindi ko inakalang aabot ka rito. Tapos na ang usapan - aalis na kami.",
    },
    dep_bad_positive = {
        "Hanggang dito na lang ako - mag-iimpake na at aalis.",
        "Sawa na ako sa tabas ng dila mo. Aalis na ako.",
    },
    dep_bad_negative = {
        "Tapos na tayo rito - mag-impake na kayo, aalis na tayo!",
        "Sawa na ako sa basura mo. Aalis na bago pa ito lumala.",
    },
    dep_bad_default = {
        "Tama na - hindi na ako magtatagal para makinig dito. Aalis na kami!",
        "Sobra na. Kukunin ko ang gamit ko at babalik sa kalsada.",
    },
    dep_crew_friend = {
        "Nasa likod mo lang ako - ayos na ang gamit.",
        "Kopya, bantay ko ang likuran.",
    },
    dep_crew_positive = {
        "Nakasabit na ang bag - handa nang lumakad.",
        "Ayos na rito, mauna ka na.",
    },
    dep_crew_negative = {
        "Mabuti naman at aalis na tayo sa lugar na ito.",
        "Buti pa nga - umalis na tayo rito.",
    },
    dep_crew_default = {
        "Hawak ko na ang gamit ko - susunod na ako.",
        "Lalakad na, bantayan ang paligid.",
    },
    dep_open_friend = {
        "Naabutan mo akong nagtatali na ng bag, kaibigan - ano ang kailangan mo?",
        "Paalis na sana ako, pero may mabilis na minuto pa ako para sa iyo.",
    },
    dep_open_positive = {
        "Bilisan natin nang kaunti - halos nakaimpake na ako para umalis.",
        "Sakto ang dating mo, paalis na ako. Ano ang sasabihin mo?",
    },
    dep_open_negative = {
        "Bilisan mo - nag-iimpake na ako at aalis na.",
        "Paalis na talaga ako. Ano ang kailangan mo?",
    },
    dep_open_default = {
        "Malapit na akong mag-impake at umalis - ano ang kailangan mo?",
        "Naabutan mo ako bago lumakad - iklian lang natin.",
    },
})

return Dialogue
