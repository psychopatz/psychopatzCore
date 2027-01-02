-- Core agnostic actor departure cadence, schedule Q&A, hold extension,
-- polite release, force-leave, weather hold, and 3-strike storm-out pools.
-- Pure ASCII, 1993 Knox Country voice, self-registering Lua Dialogue pack.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

if Dialogue and type(Dialogue.RegisterKnownWhenKeys) == "function" then
    Dialogue.RegisterKnownWhenKeys({
        "scheduleKind",
        "scheduleStage",
        "scheduleStatus",
        "hasDestination",
        "hazardKind",
    })
end

Dialogue.Define({
    owner = "PsychopatzCore",
    pools = {
        ["actor.departure.winding_down"] = {
            {
                id = "dep_wind_friend",
                tier = "normal",
                when = { bondClass = "friend" },
                lines = {
                    "Starting to gather my gear - still got a little while if you need anything.",
                    "Won't be camping here forever, friend, though we've still got some daylight left.",
                },
            },
            {
                id = "dep_wind_positive",
                tier = "normal",
                when = { stance = "positive" },
                lines = {
                    "Checking my pack straps soon - still plenty of time to talk if you want.",
                    "Going to be tightening up my kit before too long, just a heads-up.",
                },
            },
            {
                id = "dep_wind_negative",
                tier = "normal",
                when = { stance = "negative" },
                lines = {
                    "Not planning to hang around here much longer.",
                    "Getting ready to move on - don't expect me to sit here all day.",
                },
            },
            {
                id = "dep_wind_default",
                tier = "fallback",
                lines = {
                    "Starting to wind things down here before we hit the road.",
                    "Need to start getting our gear back in order soon.",
                },
            },
        },
        ["actor.departure.packing_up"] = {
            {
                id = "dep_pack_friend",
                tier = "normal",
                when = { bondClass = "friend" },
                lines = {
                    "Almost packed up, friend - speak up now if you still need a word.",
                    "Strapping the last of my gear down - rolling out pretty soon.",
                },
            },
            {
                id = "dep_pack_positive",
                tier = "normal",
                when = { stance = "positive" },
                lines = {
                    "Just about loaded up - got a few minutes left before I head out.",
                    "Tying off my pack now - catch me quick if you need anything else.",
                },
            },
            {
                id = "dep_pack_negative",
                tier = "normal",
                when = { stance = "negative" },
                lines = {
                    "Last call - packs are going on my back and I'm walking.",
                    "Almost done loading up. Say whatever you've got to say quick.",
                },
            },
            {
                id = "dep_pack_default",
                tier = "fallback",
                lines = {
                    "Finishing up packing - heading out in just a little bit.",
                    "Boots laced, gear strapped - about time to move on.",
                },
            },
        },
        ["actor.departure.rolling_out"] = {
            {
                id = "dep_roll_friend",
                tier = "normal",
                when = { bondClass = "friend" },
                lines = {
                    "Time to hit the road - keep your head down out here, alright?",
                    "Heading out now, friend. Watch those intersections.",
                },
            },
            {
                id = "dep_roll_positive",
                tier = "normal",
                when = { stance = "positive" },
                lines = {
                    "That's our cue - moving out now. Stay safe out there.",
                    "Rolling out before the light gets worse. Take care of yourself.",
                },
            },
            {
                id = "dep_roll_negative",
                tier = "normal",
                when = { stance = "negative" },
                lines = {
                    "We're done here. Moving out.",
                    "Time's up - clearing out of this spot.",
                },
            },
            {
                id = "dep_roll_default",
                tier = "fallback",
                lines = {
                    "Alright, time to get moving. Catch you down the road.",
                    "Hitting the road now - can't stay rooted in one place too long.",
                },
            },
        },
        ["actor.departure.weather_hold"] = {
            {
                id = "dep_whold_chopper",
                tier = "override",
                when = { hazardKind = "chopper" },
                lines = {
                    "Hear those rotors? Nobody's stepping out onto open blacktop till that bird clears off.",
                    "Chopper's circling overhead - holding tight under cover another hour.",
                },
            },
            {
                id = "dep_whold_blizzard",
                tier = "override",
                when = { hazardKind = "blizzard" },
                lines = {
                    "Whiteout like this will freeze us solid - giving it another hour under cover.",
                    "Not marching into a blizzard unless I have to - sitting tight a bit longer.",
                },
            },
            {
                id = "dep_whold_friend",
                tier = "normal",
                when = { bondClass = "friend" },
                lines = {
                    "Too nasty out there to leave right now - mind if we ride this squall out another hour?",
                    "Storm's coming down sideways - holding up here a little longer till it breaks.",
                },
            },
            {
                id = "dep_whold_default",
                tier = "fallback",
                lines = {
                    "Weather's too rough to walk into - waiting it out another hour.",
                    "Holding off departure till this storm lets up a bit.",
                },
            },
        },
        ["actor.departure.ask_reply"] = {
            {
                id = "dep_ask_dest_warm",
                tier = "normal",
                when = { stance = "positive", hasDestination = true },
                requiresTokens = { "slot.time_phrase", "slot.destination" },
                lines = {
                    "Probably sticking around {slot.time_phrase}, then heading over toward {slot.destination}.",
                    "Planning to move on in {slot.time_phrase} - next stop's {slot.destination} if the road holds.",
                },
            },
            {
                id = "dep_ask_dest_friend",
                tier = "normal",
                when = { bondClass = "friend", hasDestination = true },
                requiresTokens = { "slot.time_phrase", "slot.destination" },
                lines = {
                    "Got {slot.time_phrase} left here, friend - after that I'm making tracks for {slot.destination}.",
                    "Figuring on {slot.time_phrase} more here before pushing out toward {slot.destination}.",
                },
            },
            {
                id = "dep_ask_dest_neutral",
                tier = "normal",
                when = { hasDestination = true },
                requiresTokens = { "slot.time_phrase", "slot.destination" },
                lines = {
                    "Heading out in {slot.time_phrase}, bound for {slot.destination}.",
                    "Should be here {slot.time_phrase} before moving on to {slot.destination}.",
                },
            },
            {
                id = "dep_ask_secret_neg",
                tier = "normal",
                when = { stance = "negative" },
                requiresTokens = { "slot.time_phrase" },
                lines = {
                    "Leaving in {slot.time_phrase}. Where I go after that is my own business.",
                    "About {slot.time_phrase} - and I don't hand out my route to folks I don't trust.",
                },
            },
            {
                id = "dep_ask_resident",
                tier = "override",
                when = { scheduleStatus = "resident" },
                lines = {
                    "I'm stationed right here - not planning on packing up anytime soon.",
                    "This is home base for me right now, so I'm staying put.",
                },
            },
            {
                id = "dep_ask_time_only",
                tier = "normal",
                requiresTokens = { "slot.time_phrase" },
                lines = {
                    "Figuring on staying put {slot.time_phrase} before I head back out.",
                    "Got {slot.time_phrase} left here before I need to get moving.",
                },
            },
            {
                id = "dep_ask_default",
                tier = "fallback",
                lines = {
                    "Not chained to a watch right now - moving on once I'm rested and ready.",
                    "Playing it by ear with the daylight and the road ahead.",
                },
            },
        },
        ["actor.departure.extend_accept"] = {
            {
                id = "dep_ext_ok_friend",
                tier = "normal",
                when = { bondClass = "friend" },
                lines = {
                    "For you? Sure - I can hold off another hour, just don't take all day.",
                    "Alright, friend, I'll stall a bit longer before we move out.",
                },
            },
            {
                id = "dep_ext_ok_positive",
                tier = "normal",
                when = { stance = "positive" },
                lines = {
                    "Fair enough - I can spare an extra hour before hitting the road.",
                    "No sweat, I'll hold off leaving a little longer.",
                },
            },
            {
                id = "dep_ext_ok_negative",
                tier = "normal",
                when = { stance = "negative" },
                lines = {
                    "Fine - one extra hour, and that's all you're getting.",
                    "I'll wait a little longer, once. Don't push it.",
                },
            },
            {
                id = "dep_ext_ok_default",
                tier = "fallback",
                lines = {
                    "Alright, I can give you a little extra time before we pack out.",
                    "Copy that - holding here a bit longer, then we're really rolling.",
                },
            },
        },
        ["actor.departure.extend_refuse"] = {
            {
                id = "dep_ext_no_friend",
                tier = "normal",
                when = { bondClass = "friend" },
                lines = {
                    "Sorry, friend - already pushed my clock as far as it'll stretch.",
                    "Wish I could stay longer, really, but I've got to beat the dark.",
                },
            },
            {
                id = "dep_ext_no_positive",
                tier = "normal",
                when = { stance = "positive" },
                lines = {
                    "Can't stretch it any further - need to keep moving while the road's clear.",
                    "Already lingered longer than planned, sorry - have to stick to schedule.",
                },
            },
            {
                id = "dep_ext_no_negative",
                tier = "normal",
                when = { stance = "negative" },
                lines = {
                    "Not waiting around for you - my schedule's set.",
                    "No chance. Already waited long enough.",
                },
            },
            {
                id = "dep_ext_no_default",
                tier = "fallback",
                lines = {
                    "Can't wait any longer - need to keep my schedule moving.",
                    "No more delays - I have to get back on the road.",
                },
            },
        },
        ["actor.departure.released_polite"] = {
            {
                id = "dep_rel_friend",
                tier = "normal",
                when = { bondClass = "friend" },
                lines = {
                    "Appreciate the heads-up, friend. Stay safe out here - catch you next time.",
                    "Good seeing you. I'll clear out and let you get back to it.",
                },
            },
            {
                id = "dep_rel_positive",
                tier = "normal",
                when = { stance = "positive" },
                lines = {
                    "Sounds good - thanks for the hospitality. Safe travels.",
                    "Appreciate it - I'll gather my gear and head on out.",
                },
            },
            {
                id = "dep_rel_negative",
                tier = "normal",
                when = { stance = "negative" },
                lines = {
                    "Fair enough - I was about ready to move anyway.",
                    "Understood. Packing up and clearing out.",
                },
            },
            {
                id = "dep_rel_default",
                tier = "fallback",
                lines = {
                    "Alright, we're all squared away - I'll head out now. Stay sharp.",
                    "Copy that - moving on down the road. Watch yourself out there.",
                },
            },
        },
        ["actor.departure.forced_out"] = {
            {
                id = "dep_force_friend",
                tier = "normal",
                when = { bondClass = "friend" },
                lines = {
                    "Seriously? After everything, you're throwing me out? Fine - I'm gone.",
                    "Didn't figure you'd shove me out the door like that. Message received.",
                },
            },
            {
                id = "dep_force_positive",
                tier = "normal",
                when = { stance = "positive" },
                lines = {
                    "Alright, alright - no need to bark like that. I'm grabbing my pack and leaving.",
                    "Easy - if I'm not welcome, I'll walk. Won't forget the tone.",
                },
            },
            {
                id = "dep_force_negative",
                tier = "normal",
                when = { stance = "negative" },
                lines = {
                    "Gladly. Keep your little patch of dirt - I'm done with you.",
                    "Fine by me. Don't expect any favors next time we cross paths.",
                },
            },
            {
                id = "dep_force_default",
                tier = "fallback",
                lines = {
                    "Loud and clear - I'm out of here. Remember how you treated folks.",
                    "Suit yourself - grabbing my gear and walking off your turf.",
                },
            },
        },
        ["actor.departure.forced_out_weather"] = {
            {
                id = "dep_forcew_chopper",
                tier = "override",
                when = { hazardKind = "chopper" },
                lines = {
                    "You're kicking us out with a chopper overhead?! Cold-blooded - I won't forget this!",
                    "Throwing folks into open street while a bird's drawing the dead? Go to hell!",
                },
            },
            {
                id = "dep_forcew_friend",
                tier = "normal",
                when = { bondClass = "friend" },
                lines = {
                    "In weather like this? Thought we were better than that. I'm walking, and we're done.",
                    "Shoving me out into a storm like a stray dog - real nice. I won't forget this.",
                },
            },
            {
                id = "dep_forcew_negative",
                tier = "normal",
                when = { stance = "negative" },
                lines = {
                    "Kicking people out into this storm? Rotten to the core. Remember my face.",
                    "Cold bastard - throwing us out in weather like this. Word's going to spread.",
                },
            },
            {
                id = "dep_forcew_default",
                tier = "fallback",
                lines = {
                    "Throwing us out in a storm like this? Unbelievable - I'm gone, and don't ask me for help later.",
                    "Out into this weather? Fine - I'll remember what kind of host you are.",
                },
            },
        },
        ["actor.departure.public_ground_refuse"] = {
            {
                id = "dep_pub_friend",
                tier = "normal",
                when = { bondClass = "friend" },
                lines = {
                    "Easy - this is public ground, not your living room. Cool off before you start barking orders.",
                    "You don't own this street, friend. Take a breath.",
                },
            },
            {
                id = "dep_pub_positive",
                tier = "normal",
                when = { stance = "positive" },
                lines = {
                    "Whoa, slow down - this is an open street, I've got as much right here as you.",
                    "Public road, pal - I'm not moving just because you got loud.",
                },
            },
            {
                id = "dep_pub_negative",
                tier = "normal",
                when = { stance = "negative" },
                lines = {
                    "You don't own this town. Keep pushing and see where it gets you.",
                    "Public street - try making me move and we'll have a real problem.",
                },
            },
            {
                id = "dep_pub_default",
                tier = "fallback",
                lines = {
                    "Public road, pal - I'm not moving just because you said so.",
                    "This isn't your private yard. I'll leave when I'm ready.",
                },
            },
        },
        ["actor.departure.bad_mood"] = {
            {
                id = "dep_bad_friend",
                tier = "normal",
                when = { bondClass = "friend" },
                lines = {
                    "I've heard enough out of you. Grabbing my gear and walking - don't follow me.",
                    "Didn't think you'd push me this far. I'm done talking - we're leaving.",
                },
            },
            {
                id = "dep_bad_positive",
                tier = "normal",
                when = { stance = "positive" },
                lines = {
                    "That's my limit - packing up and getting out of your hair.",
                    "Done putting up with that mouth. I'm walking.",
                },
            },
            {
                id = "dep_bad_negative",
                tier = "normal",
                when = { stance = "negative" },
                lines = {
                    "We're done here - pack it up, people, we're walking!",
                    "Had enough of your garbage. Clearing out before this turns ugly.",
                },
            },
            {
                id = "dep_bad_default",
                tier = "fallback",
                lines = {
                    "That's it - I'm not sticking around to listen to this. Moving out!",
                    "Enough. Grabbing my gear and hitting the road.",
                },
            },
        },
        ["actor.departure.crew_chime"] = {
            {
                id = "dep_crew_friend",
                tier = "normal",
                when = { bondClass = "friend" },
                lines = {
                    "Right behind you - gear's strapped.",
                    "Copy that, I've got the rear covered.",
                },
            },
            {
                id = "dep_crew_positive",
                tier = "normal",
                when = { stance = "positive" },
                lines = {
                    "Pack's on my shoulders - ready to roll.",
                    "All set here, lead the way.",
                },
            },
            {
                id = "dep_crew_negative",
                tier = "normal",
                when = { stance = "negative" },
                lines = {
                    "About time we got away from this place.",
                    "Glad we're moving - let's clear out.",
                },
            },
            {
                id = "dep_crew_default",
                tier = "fallback",
                lines = {
                    "Got my gear - right behind you.",
                    "Moving out, watch the corners.",
                },
            },
        },
        ["actor.departure.opening_urgent"] = {
            {
                id = "dep_open_friend",
                tier = "normal",
                when = { bondClass = "friend" },
                lines = {
                    "Caught me right as I'm strapping my pack down, friend - what do you need?",
                    "Just about to head out, though I've got a quick minute for you.",
                },
            },
            {
                id = "dep_open_positive",
                tier = "normal",
                when = { stance = "positive" },
                lines = {
                    "Make it quick - I'm just about packed up to hit the road.",
                    "Good timing, I'm almost out the door. What's on your mind?",
                },
            },
            {
                id = "dep_open_negative",
                tier = "normal",
                when = { stance = "negative" },
                lines = {
                    "Talk fast - I'm packing up and leaving.",
                    "Literally on my way out. What do you want?",
                },
            },
            {
                id = "dep_open_default",
                tier = "fallback",
                lines = {
                    "Just about to pack up and roll out - what do you need?",
                    "Caught me right before departure - make it brief.",
                },
            },
        },
    },
})

return Dialogue
