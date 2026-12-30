local LexiconRegistry = require "PsychopatzCore/ConvoEngine/Social/LexiconRegistry"

LexiconRegistry.RegisterDomain("trade_and_economy", { owner = "PsychopatzCore", whenKeys = { "tradeConcept", "tradeKind" }, forms = { "noun", "adj", "phrase" }, kinds = { "price", "negotiation", "supply", "caravan", "credit" }, severities = { "mild", "moderate", "severe" } })

local ENTRIES = {
    { canonical = "ammo_trade", form = "phrase", kind = "supply", severity = "moderate", aliases = { "ammo box", "ammo_trade", "box of shells", "gunpowder", "spare mags" } },
    { canonical = "bargain", form = "noun", kind = "negotiation", severity = "mild", aliases = { "bargain", "counteroffer", "deal", "dickering", "drive a bargain", "haggle", "negotiate" } },
    { canonical = "barter", form = "noun", kind = "negotiation", severity = "mild", aliases = { "barter", "dicker", "offload", "swap", "trade goods" } },
    { canonical = "bulk", form = "noun", kind = "negotiation", severity = "mild", aliases = { "bulk", "buy in bulk", "full box", "whole crate", "wholesale" } },
    { canonical = "caravan", form = "noun", kind = "caravan", severity = "mild", aliases = { "caravan", "cavalcade", "convoy", "next stop", "route", "supply run", "trade run" } },
    { canonical = "cheap", form = "adj", kind = "price", severity = "mild", aliases = { "affordable", "bargain bin", "cheap", "good value", "reasonable price" } },
    { canonical = "discount", form = "phrase", kind = "negotiation", severity = "mild", aliases = { "break on the price", "cut me a deal", "discount", "lower the price", "markdown" } },
    { canonical = "expensive", form = "adj", kind = "price", severity = "moderate", aliases = { "costly", "exorbitant", "expensive", "high-priced", "highway robbery", "overpriced", "pricey", "steep" } },
    { canonical = "fair_deal", form = "phrase", kind = "negotiation", severity = "mild", aliases = { "even swap", "fair deal", "fair trade", "fair_deal", "square deal" } },
    { canonical = "fuel_trade", form = "phrase", kind = "price", severity = "moderate", aliases = { "diesel", "fuel price", "fuel_trade", "gas prices", "gasoline", "propane tank" } },
    { canonical = "ledger", form = "noun", kind = "credit", severity = "mild", aliases = { "iou", "ledger", "on credit", "run a tab", "store credit", "tally" } },
    { canonical = "livestock_trade", form = "noun", kind = "supply", severity = "mild", aliases = { "cured leather", "livestock", "livestock_trade", "poultry", "raw hide", "wool" } },
    { canonical = "out_of_stock", form = "phrase", kind = "supply", severity = "moderate", aliases = { "nothing left", "out of stock", "out_of_stock", "picked clean", "sold out" } },
    { canonical = "perishable", form = "adj", kind = "supply", severity = "mild", aliases = { "canned goods", "fresh produce", "perishable", "shelf-stable", "spoiled goods" } },
    { canonical = "price", form = "noun", kind = "price", severity = "mild", aliases = { "asking price", "cost", "markup", "price", "prices", "rate" } },
    { canonical = "restock", form = "noun", kind = "caravan", severity = "mild", aliases = { "fresh haul", "new shipment", "next delivery", "restock", "resupply" } },
    { canonical = "ripoff", form = "noun", kind = "price", severity = "severe", aliases = { "bamboozle", "gouge", "gouging", "rip off", "rip-off", "ripoff", "scam", "swindle" } },
    { canonical = "salvage", form = "noun", kind = "supply", severity = "mild", aliases = { "barter value", "salvage", "scrap metal", "spare parts", "trade-in" } },
    { canonical = "scarce", form = "adj", kind = "supply", severity = "moderate", aliases = { "hard to find", "meager", "rare", "running dry", "scarce", "short supply", "shortage", "sparse" } },
    { canonical = "stock", form = "noun", kind = "supply", severity = "mild", aliases = { "for sale", "goods", "inventory", "merchandise", "stock", "wares" } },
    { canonical = "surplus", form = "noun", kind = "supply", severity = "mild", aliases = { "extra stock", "overstock", "spare crates", "surplus" } },
}

LexiconRegistry.RegisterPack("trade_and_economy", "EN", ENTRIES, { owner = "PsychopatzCore" })

return true
