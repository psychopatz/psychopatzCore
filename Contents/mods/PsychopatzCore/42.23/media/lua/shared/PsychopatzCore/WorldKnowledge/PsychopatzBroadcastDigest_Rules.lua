-- Pure-data Build 42 TV/Radio channel tables, Knox Country place extractors,
-- claim snippets, and the 3 vanilla hidden radio story arcs (M1A1 numbers station,
-- Civilian Radio cannibals, NNR pastor) for PsychopatzBroadcastDigest (E7A).
-- Kahlua2-safe Lua 5.1; pure ASCII ('-'), <= 260 LOC.

local Rules = {}

Rules.NEWS_CHANNELS = {
    [200] = "Triple-N",
    [201] = "WBLN News",
    [206] = "KPATV",
    [210] = "GBC",
    [93200] = "LBMW - Kentucky Radio",
    [94200] = "USR",
    [98000] = "NNR Radio",
    [101200] = "KnoxTalk Radio",
}

Rules.SKILL_CHANNELS = {
    [203] = "Life and Living TV",
}

Rules.MILITARY_CHANNELS = {
    [95000] = "Classified M1A1",
}

Rules.SURVIVOR_CHANNELS = {
    [91200] = "Civilian Radio",
    [107600] = "Unknown Frequency",
}

Rules.MUSIC_CHANNELS = {
    [207] = "Music Video Channel",
    [89400] = "Hitz FM",
}

Rules.ENTERTAINMENT_CHANNELS = {
    [204] = "TURBO",
    [205] = "PawsTV",
    [208] = "National Sports TV",
    [209] = "Brennan Movie Channel",
}

Rules.SKILL_CODE_LABELS = {
    { code = "CRP+", label = "carpentry" },
    { code = "COO+", label = "cooking" },
    { code = "FRM+", label = "farming" },
    { code = "MEC+", label = "mechanics" },
    { code = "ELC+", label = "electrical work" },
    { code = "FOR+", label = "foraging" },
    { code = "FIS+", label = "fishing" },
    { code = "TRP+", label = "trapping" },
    { code = "TAI+", label = "tailoring" },
    { code = "MTL+", label = "metalworking" },
}

Rules.SHOW_EPISODE_PATTERNS = {
    { pat = "woodcraft", label = "Woodcraft" },
    { pat = "cook show", label = "The Cook Show" },
    { pat = "exposure survival", label = "Exposure Survival" },
    { pat = "carzone", label = "Carzone" },
    { pat = "dog goblin", label = "Dog Goblin" },
    { pat = "paws", label = "PawsTV" },
}

Rules.KNOX_PLACES = {
    { pat = "louisville",      label = "Louisville" },
    { pat = "west point",      label = "West Point" },
    { pat = "muldraugh",       label = "Muldraugh" },
    { pat = "rosewood",        label = "Rosewood" },
    { pat = "riverside",       label = "Riverside" },
    { pat = "march ridge",     label = "March Ridge" },
    { pat = "valley station",  label = "Valley Station" },
    { pat = "fort knox",       label = "Fort Knox" },
    { pat = "crossroads mall", label = "Crossroads Mall" },
    { pat = "ohio river",      label = "the Ohio River" },
    { pat = "brandenburg",     label = "Brandenburg" },
    { pat = "ekron",           label = "Ekron" },
    { pat = "irvington",       label = "Irvington" },
    { pat = "dixie",           label = "Dixie" },
    { pat = "knox county",     label = "Knox County" },
    { pat = "knox",            label = "Knox Country" },
}

Rules.OUTBREAK_KEYWORDS = {
    "knox", "quarantine", "evacuat", "infection", "infected", "exclusion zone",
    "louisville", "containment", "military", "army", "military base", "national guard",
    "cordon", "outbreak", "dead", "bite", "airborne", "virus", "mcgrew",
    "checkpoint", "martial law", "riot", "looting", "curfew", "emergency",
    "shelter in place", "muldraugh", "west point", "fever",
    "disease", "epidemic", "president", "government", "roadblock", "troops",
    "perimeter", "collapsed", "overrun", "breach",
}

Rules.NEWS_TOPIC_SNIPPETS = {
    { pat = "perimeter",      label = "the military perimeter collapsing" },
    { pat = "overrun",        label = "the military lines being overrun" },
    { pat = "army",           label = "the Army and military bases" },
    { pat = "national guard", label = "the National Guard deployment" },
    { pat = "military",       label = "the military quarantine" },
    { pat = "louisville",     label = "what's happening in Louisville" },
    { pat = "muldraugh",      label = "the situation around Muldraugh" },
    { pat = "west point",     label = "the situation around West Point" },
    { pat = "evacuat",        label = "the evacuation orders" },
    { pat = "quarantine",     label = "the quarantine zone" },
    { pat = "exclusion zone", label = "the Knox exclusion zone" },
    { pat = "airborne",       label = "the airborne infection reports" },
    { pat = "president",      label = "the President's address" },
    { pat = "mcgrew",         label = "General McGrew's statement" },
    { pat = "riot",           label = "the riots and looting" },
    { pat = "curfew",         label = "the curfew warnings" },
    { pat = "fever",          label = "the fever and sickness reports" },
    { pat = "knox",           label = "the Knox outbreak news" },
}

Rules.MILITARY_KEYWORDS = {
    "perimeter", "breach", "extraction", "overrun", "alpha", "bravo",
    "command", "sector", "fallback", "artillery", "airstrike", "hostiles",
}

Rules.SURVIVOR_KEYWORDS = {
    "anyone out there", "anyone copy", "mayday", "survivor", "safe house",
    "help us", "need supplies", "come in", "over", "horde", "trapped",
}

Rules.WEATHER_KEYWORDS = {
    "storm", "blizzard", "tropical", "heavy rain", "thunder", "fog",
    "freezing", "frost", "snow", "high wind", "extreme",
}

Rules.NUMBERS_PATTERNS = {
    "zero", "niner", "alpha", "bravo", "charlie", "delta", "echo",
    "foxtrot", "golf", "hotel", "kilo", "lima", "oscar", "papa",
    "quebec", "romeo", "sierra", "tango", "uniform", "victor", "whiskey", "zulu",
}

Rules.CANNIBAL_PATTERNS = {
    "fresh meat", "hungry", "dinner", "feast", "taste", "butcher", "cannibal", "eat them",
}

Rules.PASTOR_PATTERNS = {
    "the lord", "pray", "repent", "judgment", "shepherd", "flock", "amen", "sinners", "salvation",
}

function Rules.HasAny(lowerText, list)
    if type(lowerText) ~= "string" or lowerText == "" then return false end
    for i = 1, #list do
        if string.find(lowerText, list[i], 1, true) then return true end
    end
    return false
end

function Rules.DetectPlace(lowerText)
    if type(lowerText) ~= "string" or lowerText == "" then return nil end
    for i = 1, #Rules.KNOX_PLACES do
        if string.find(lowerText, Rules.KNOX_PLACES[i].pat, 1, true) then
            return Rules.KNOX_PLACES[i].label
        end
    end
    return nil
end

function Rules.DetectNewsTopic(lowerText)
    if type(lowerText) ~= "string" or lowerText == "" then return nil end
    for i = 1, #Rules.NEWS_TOPIC_SNIPPETS do
        if string.find(lowerText, Rules.NEWS_TOPIC_SNIPPETS[i].pat, 1, true) then
            return Rules.NEWS_TOPIC_SNIPPETS[i].label
        end
    end
    return nil
end

function Rules.DetectSkillCode(codes)
    if type(codes) ~= "string" or codes == "" then return nil end
    for i = 1, #Rules.SKILL_CODE_LABELS do
        if string.find(codes, Rules.SKILL_CODE_LABELS[i].code, 1, true) then
            return Rules.SKILL_CODE_LABELS[i].label
        end
    end
    return nil
end

function Rules.DetectEpisode(lowerText, mediaTitle, mediaSubtitle)
    if type(mediaSubtitle) == "string" and mediaSubtitle ~= "" then return mediaSubtitle end
    if type(mediaTitle) == "string" and mediaTitle ~= "" then return mediaTitle end
    for i = 1, #Rules.SHOW_EPISODE_PATTERNS do
        if string.find(lowerText, Rules.SHOW_EPISODE_PATTERNS[i].pat, 1, true) then
            return Rules.SHOW_EPISODE_PATTERNS[i].label
        end
    end
    return nil
end

function Rules.ClassifyVanillaHiddenArcs(ctx)
    local freq = tonumber(ctx.frequency)
    local lower = string.lower(tostring(ctx.line or ""))
    local lowerCh = string.lower(tostring(ctx.channelName or ""))

    if (freq == 95000 or string.find(lowerCh, "m1a1", 1, true))
        and (string.find(lower, "%d+%s+%d+%s+%d+") or Rules.HasAny(lower, Rules.NUMBERS_PATTERNS))
    then
        return {
            theme = "numbers_station", mediaKind = "radio",
            channelName = ctx.channelName or "Classified M1A1", showName = "Classified M1A1",
            episode = "that numbers station broadcast", topicLabel = "that eerie numbers station",
            storyTopic = "post_numbers_station", directorPolicy = "broadcast_news",
            urgency = 50, tier = 2, frequency = freq, isTV = false,
        }
    end
    if (freq == 91200 or string.find(lowerCh, "civilian radio", 1, true))
        and Rules.HasAny(lower, Rules.CANNIBAL_PATTERNS)
    then
        return {
            theme = "cannibal_radio", mediaKind = "radio",
            channelName = ctx.channelName or "Civilian Radio", showName = "Civilian Radio",
            episode = "those cannibals on Civilian Radio",
            topicLabel = "those sickos talking about hunting people",
            storyTopic = "post_cannibal_radio", directorPolicy = "broadcast_news",
            urgency = 58, tier = 2, frequency = freq, isTV = false,
        }
    end
    if (freq == 98000 or string.find(lowerCh, "nnr", 1, true))
        and Rules.HasAny(lower, Rules.PASTOR_PATTERNS)
    then
        return {
            theme = "pastor_radio", mediaKind = "radio",
            channelName = ctx.channelName or "NNR Radio", showName = "NNR Radio",
            episode = "that preacher on NNR Radio",
            topicLabel = "that pastor preaching on the radio",
            storyTopic = "post_pastor_radio", directorPolicy = "broadcast_news",
            urgency = 42, tier = 1, frequency = freq, isTV = false,
        }
    end
    return nil
end

function Rules.ClassifyBuiltinTheme(meta, lowerLine, lowerCh, lowerAll, skillLabel, episode, place, resolveProfileFn, cleanText)
    local freq, isTV, isEmergency, chName, mediaKind = meta.freq, meta.isTV, meta.isEmergency, meta.chName, meta.mediaKind
    local theme, storyTopic, directorPolicy, urgency, tier, topicLabel

    local isKnownNews = (Rules.NEWS_CHANNELS[freq] ~= nil)
        or string.find(lowerCh, "triple-n", 1, true) ~= nil or string.find(lowerCh, "wbln", 1, true) ~= nil
        or string.find(lowerCh, "kpatv", 1, true) ~= nil or string.find(lowerCh, "knoxtalk", 1, true) ~= nil
        or string.find(lowerCh, "lbmw", 1, true) ~= nil or string.find(lowerCh, "nnr", 1, true) ~= nil
        or string.find(lowerCh, "news", 1, true) ~= nil

    if isEmergency or string.find(lowerCh, "emergency broadcast", 1, true) or string.find(lowerLine, "air activity detected", 1, true) then
        if string.find(lowerLine, "air activity", 1, true) then
            theme, storyTopic, directorPolicy, urgency, tier, topicLabel = "aebs_air_activity", "post_aebs_alert", "broadcast_aebs_urgent", 86, 3, "the air activity alert"
            episode = episode or "Air Activity Alert"
        elseif string.find(lowerLine, "power grid", 1, true) or string.find(lowerLine, "fluctuat", 1, true) or string.find(lowerLine, "blackout", 1, true) or string.find(lowerLine, "grid failure", 1, true) then
            theme, storyTopic, directorPolicy, urgency, tier, topicLabel = "aebs_power_warning", "post_aebs_alert", "broadcast_aebs_urgent", 84, 3, "the power grid warning"
            episode = episode or "Power Grid Warning"
        else
            theme, storyTopic, directorPolicy, urgency, tier, topicLabel = "aebs_weather_warning", "post_aebs_alert", "broadcast_news", 54, 2, "the emergency weather forecast"
            episode = episode or (Rules.HasAny(lowerLine, Rules.WEATHER_KEYWORDS) and "Severe Weather Advisory" or "Emergency Broadcast")
        end
    elseif Rules.MILITARY_CHANNELS[freq] or string.find(lowerCh, "m1a1", 1, true) or (not isTV and not isKnownNews and Rules.HasAny(lowerLine, Rules.MILITARY_KEYWORDS)) then
        theme, storyTopic, directorPolicy, urgency, tier, topicLabel = "military_comms", "post_military_radio", "broadcast_news", 52, 2, "that military frequency"
        episode = episode or "Military Comms"
    elseif Rules.SURVIVOR_CHANNELS[freq] or string.find(lowerCh, "civilian radio", 1, true) or string.find(lowerCh, "unknown frequency", 1, true) or (not isTV and Rules.HasAny(lowerLine, Rules.SURVIVOR_KEYWORDS)) then
        theme, storyTopic, directorPolicy, urgency, tier, topicLabel = "survivor_radio", "post_survivor_radio", "broadcast_news", 48, 2, "that survivor broadcast"
        episode = episode or "Survivor Transmission"
    elseif mediaKind == "home_vhs" then
        theme, storyTopic, directorPolicy, urgency, tier, topicLabel = "home_vhs", "post_home_vhs", "broadcast_ambient", 32, 1, "that home video"
        episode = episode or "a home tape"
    elseif Rules.SKILL_CHANNELS[freq] or skillLabel ~= nil or string.find(lowerAll, "life and living", 1, true) or string.find(lowerAll, "woodcraft", 1, true) or string.find(lowerAll, "cook show", 1, true) or string.find(lowerAll, "exposure survival", 1, true) then
        theme, storyTopic, directorPolicy, urgency, tier = "skill_show", "post_skill_show", "broadcast_ambient", 34, 1
        episode = episode or (skillLabel and (skillLabel .. " lesson") or "Life and Living")
        topicLabel = skillLabel and ("that " .. skillLabel .. " episode") or ("that " .. tostring(episode) .. " episode")
    elseif mediaKind == "cd" or Rules.MUSIC_CHANNELS[freq] or string.find(lowerCh, "hitz", 1, true) or string.find(lowerCh, "music video", 1, true) then
        theme, storyTopic, directorPolicy, urgency, tier, topicLabel = "music_radio", "post_entertainment", "broadcast_ambient", 26, 1, "that music"
        episode = episode or (chName or "some music")
    elseif Rules.NEWS_CHANNELS[freq] or string.find(lowerCh, "news", 1, true) or string.find(lowerCh, "triple-n", 1, true) or string.find(lowerCh, "knoxtalk", 1, true) or string.find(lowerCh, "lbmw", 1, true) or string.find(lowerCh, "nnr", 1, true) or Rules.HasAny(lowerLine, Rules.OUTBREAK_KEYWORDS) then
        local specific = Rules.DetectNewsTopic(lowerLine)
        local isOutbreak = specific ~= nil or Rules.HasAny(lowerLine, Rules.OUTBREAK_KEYWORDS)
        theme, storyTopic, directorPolicy = isOutbreak and "news_outbreak" or "news_general", "post_news", "broadcast_news"
        urgency, tier = isOutbreak and 46 or 34, isOutbreak and 2 or 1
        episode = episode or (specific or (isOutbreak and "the Knox outbreak coverage" or (chName or "the news")))
        topicLabel = specific or (isOutbreak and "the Knox outbreak news" or "the news report")
    elseif Rules.ENTERTAINMENT_CHANNELS[freq] or mediaKind == "vhs" then
        theme, storyTopic, directorPolicy, urgency, tier = "entertainment_tv", "post_entertainment", "broadcast_ambient", 26, 1
        episode = episode or (chName or "the show")
        topicLabel = episode and ("watching " .. tostring(episode)) or "that show"
    else
        local fbProf = resolveProfileFn("broadcast_unknown", cleanText)
        theme = (fbProf.valence <= -0.35) and "broadcast_alert" or ((fbProf.valence >= 0.30) and "broadcast_positive" or "broadcast_unknown")
        storyTopic, directorPolicy, urgency, tier = fbProf.storyTopic or "post_news", fbProf.directorPolicy or "broadcast_ambient", fbProf.urgency or 32, fbProf.tier or 1
        episode = episode or (chName or "an unknown broadcast")
        topicLabel = place and ("reports coming out of " .. place) or (chName or "that broadcast")
    end
    return theme, storyTopic, directorPolicy, urgency, tier, topicLabel, episode
end

return Rules
