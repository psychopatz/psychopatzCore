local LexiconRegistry = require "PsychopatzCore/ConvoEngine/Social/LexiconRegistry"

LexiconRegistry.RegisterDomain("trade_and_economy", { owner = "PsychopatzCore", whenKeys = { "tradeConcept", "tradeKind" }, forms = { "noun", "adj", "phrase" }, kinds = { "price", "negotiation", "supply", "caravan" }, severities = { "mild", "moderate", "severe" } })

local ENTRIES = {
    { canonical = "bargain", form = "noun", kind = "negotiation", severity = "mild", aliases = { "bargain", "counteroffer", "deal", "dickering", "drive a bargain", "haggle", "negotiate" } },
    { canonical = "barter", form = "noun", kind = "negotiation", severity = "mild", aliases = { "barter", "dicker", "offload", "swap", "trade goods" } },
    { canonical = "caravan", form = "noun", kind = "caravan", severity = "mild", aliases = { "caravan", "cavalcade", "convoy", "next stop", "route", "supply run", "trade run" } },
    { canonical = "discount", form = "phrase", kind = "negotiation", severity = "mild", aliases = { "break on the price", "cut me a deal", "discount", "lower the price", "markdown" } },
    { canonical = "expensive", form = "adj", kind = "price", severity = "moderate", aliases = { "costly", "exorbitant", "expensive", "high-priced", "highway robbery", "overpriced", "pricey", "steep" } },
    { canonical = "fair_deal", form = "phrase", kind = "negotiation", severity = "mild", aliases = { "even swap", "fair deal", "fair trade", "fair_deal", "square deal" } },
    { canonical = "price", form = "noun", kind = "price", severity = "mild", aliases = { "asking price", "cost", "markup", "price", "prices", "rate" } },
    { canonical = "ripoff", form = "noun", kind = "price", severity = "severe", aliases = { "bamboozle", "gouge", "gouging", "rip off", "rip-off", "ripoff", "scam", "swindle" } },
    { canonical = "scarce", form = "adj", kind = "supply", severity = "moderate", aliases = { "hard to find", "meager", "rare", "running dry", "scarce", "short supply", "shortage", "sparse" } },
    { canonical = "stock", form = "noun", kind = "supply", severity = "mild", aliases = { "for sale", "goods", "inventory", "merchandise", "stock", "wares" } },
}

LexiconRegistry.RegisterPack("trade_and_economy", "EN", ENTRIES, { owner = "PsychopatzCore" })

return true
