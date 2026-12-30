local LexiconRegistry = require "PsychopatzCore/ConvoEngine/Social/LexiconRegistry"

LexiconRegistry.RegisterDomain("trade_and_economy", { owner = "PsychopatzCore", whenKeys = { "tradeConcept", "tradeKind" }, forms = { "noun", "adj", "phrase" }, kinds = { "price", "negotiation", "supply", "caravan", "credit", "comparison", "quantity", "fluid", "condition", "commitment" }, severities = { "mild", "moderate", "severe" } })

local ENTRIES = {
    { canonical = "ammo_trade", form = "phrase", kind = "supply", severity = "moderate", aliases = { "ammo box", "ammo_trade", "box of shells", "gunpowder", "spare mags" } },
    { canonical = "arbitrage_check", form = "phrase", kind = "price", severity = "mild", aliases = { "arbitrage_check", "best price in town", "highest payout", "pays best", "selling high", "worth hauling to" } },
    { canonical = "bargain", form = "noun", kind = "negotiation", severity = "mild", aliases = { "bargain", "counteroffer", "deal", "dickering", "drive a bargain", "haggle", "meet in the middle", "negotiate", "split the difference" } },
    { canonical = "barter", form = "noun", kind = "negotiation", severity = "mild", aliases = { "barter", "dicker", "offload", "swap", "swap for", "trade for", "trade goods" } },
    { canonical = "best_cmp", form = "phrase", kind = "comparison", severity = "mild", aliases = { "best", "best_cmp", "better one", "heavy duty", "highest grade", "strongest", "top tier", "upgrade" } },
    { canonical = "bulk", form = "noun", kind = "negotiation", severity = "mild", aliases = { "bulk", "bundle deal", "buy in bulk", "full box", "package deal", "whole crate", "whole lot", "wholesale" } },
    { canonical = "caravan", form = "noun", kind = "caravan", severity = "mild", aliases = { "caravan", "cavalcade", "convoy", "next stop", "route", "supply run", "trade run" } },
    { canonical = "cheap", form = "adj", kind = "price", severity = "mild", aliases = { "affordable", "bargain bin", "cheap", "good value", "reasonable price" } },
    { canonical = "cheapest_cmp", form = "phrase", kind = "comparison", severity = "mild", aliases = { "anything cheaper", "budget option", "cheapest", "cheapest_cmp", "least expensive", "lowest price", "something cheaper" } },
    { canonical = "condition_pushback", form = "phrase", kind = "condition", severity = "moderate", aliases = { "barely holding together", "beat up", "busted up", "condition_pushback", "half used", "rough shape", "scratched up", "second hand", "worn out" } },
    { canonical = "discount", form = "phrase", kind = "negotiation", severity = "mild", aliases = { "break on the price", "cut me a deal", "discount", "knock off", "lower the price", "markdown", "take off" } },
    { canonical = "exclusion_filter", form = "phrase", kind = "comparison", severity = "mild", aliases = { "anything besides", "except for", "exclusion_filter", "no junk", "not canned", "skip the" } },
    { canonical = "expensive", form = "adj", kind = "price", severity = "moderate", aliases = { "costly", "exorbitant", "expensive", "high-priced", "highway robbery", "overpriced", "pricey", "steep" } },
    { canonical = "fair_deal", form = "phrase", kind = "negotiation", severity = "mild", aliases = { "even it out", "even swap", "fair deal", "fair trade", "fair_deal", "square deal", "square up" } },
    { canonical = "fluid_refill", form = "phrase", kind = "fluid", severity = "mild", aliases = { "a liter of", "by the liter", "fill my can", "fill my canteen", "fill up", "fluid_refill", "per liter", "refill", "top off" } },
    { canonical = "fuel_trade", form = "phrase", kind = "price", severity = "moderate", aliases = { "diesel", "fuel price", "fuel_trade", "gas prices", "gasoline", "propane tank" } },
    { canonical = "item_hold", form = "phrase", kind = "commitment", severity = "mild", aliases = { "hold that", "item_hold", "keep it on hold", "put aside", "reserve that", "save it for me", "set aside" } },
    { canonical = "ledger", form = "noun", kind = "credit", severity = "mild", aliases = { "iou", "ledger", "on credit", "run a tab", "store credit", "tally" } },
    { canonical = "list_continue", form = "phrase", kind = "comparison", severity = "mild", aliases = { "any more", "any other ones", "go on", "keep going", "list the rest", "list_continue", "other options", "show me the rest", "what else", "what else do you have", "what else you got", "what more", "whats left" } },
    { canonical = "livestock_trade", form = "noun", kind = "supply", severity = "mild", aliases = { "cured leather", "livestock", "livestock_trade", "poultry", "raw hide", "wool" } },
    { canonical = "mint_condition", form = "phrase", kind = "condition", severity = "mild", aliases = { "barely touched", "brand new", "factory sealed", "fresh off the shelf", "good shape", "mint shape", "mint_condition" } },
    { canonical = "multi_split", form = "phrase", kind = "negotiation", severity = "mild", aliases = { "divvy up", "half cash", "half now", "multi_split", "part cash part trade", "split the lot", "take two of those" } },
    { canonical = "offer_decline", form = "phrase", kind = "negotiation", severity = "mild", aliases = { "just looking for", "no thanks", "none of those", "not interested", "offer_decline", "only looking for", "only need", "skip those" } },
    { canonical = "ordinal_pick", form = "phrase", kind = "comparison", severity = "mild", aliases = { "first one", "fourth one", "last one", "number one", "number two", "ordinal_pick", "second one", "third one" } },
    { canonical = "out_of_stock", form = "phrase", kind = "supply", severity = "moderate", aliases = { "nothing left", "out of stock", "out_of_stock", "picked clean", "sold out" } },
    { canonical = "perishable", form = "adj", kind = "supply", severity = "mild", aliases = { "canned goods", "fresh produce", "perishable", "shelf-stable", "spoiled goods" } },
    { canonical = "price", form = "noun", kind = "price", severity = "mild", aliases = { "asking price", "cost", "markup", "price", "prices", "rate" } },
    { canonical = "price_anchor", form = "phrase", kind = "negotiation", severity = "mild", aliases = { "ballpark", "best i can do", "bottom line", "firm price", "highest i can go", "price_anchor", "top dollar" } },
    { canonical = "priority_appeal", form = "phrase", kind = "negotiation", severity = "mild", aliases = { "desperate for", "high priority", "life saver", "my camp needs", "priority_appeal", "really need this", "running low back home" } },
    { canonical = "qty_all", form = "phrase", kind = "quantity", severity = "mild", aliases = { "all of them", "every last one", "how many left", "how many you got", "qty_all", "the whole stack" } },
    { canonical = "qty_spoken", form = "phrase", kind = "quantity", severity = "mild", aliases = { "a couple", "a dozen", "a few", "a handful", "a pair", "half a dozen", "qty_spoken" } },
    { canonical = "refinement_pivot", form = "phrase", kind = "comparison", severity = "mild", aliases = { "anything else", "besides that", "how about", "other than", "refinement_pivot", "something else", "what about" } },
    { canonical = "restock", form = "noun", kind = "caravan", severity = "mild", aliases = { "fresh haul", "new shipment", "next delivery", "restock", "resupply" } },
    { canonical = "ripoff", form = "noun", kind = "price", severity = "severe", aliases = { "bamboozle", "gouge", "gouging", "rip off", "rip-off", "ripoff", "scam", "swindle" } },
    { canonical = "salvage", form = "noun", kind = "supply", severity = "mild", aliases = { "barter value", "salvage", "scrap metal", "spare parts", "trade-in" } },
    { canonical = "scarce", form = "adj", kind = "supply", severity = "moderate", aliases = { "hard to find", "meager", "rare", "running dry", "scarce", "short supply", "shortage", "sparse" } },
    { canonical = "sourcing_request", form = "phrase", kind = "commitment", severity = "mild", aliases = { "call me if you spot", "keep an eye out", "let me know if you find", "source one", "sourcing_request", "track down", "watch out for" } },
    { canonical = "stock", form = "noun", kind = "supply", severity = "mild", aliases = { "for sale", "goods", "inventory", "merchandise", "stock", "wares" } },
    { canonical = "surplus", form = "noun", kind = "supply", severity = "mild", aliases = { "extra stock", "overstock", "spare crates", "surplus" } },
    { canonical = "sweetener", form = "phrase", kind = "negotiation", severity = "mild", aliases = { "bonus", "extra on top", "plus a little extra", "sweeten the pot", "sweetener", "throw in", "toss in" } },
    { canonical = "walkaway_bluff", form = "phrase", kind = "negotiation", severity = "moderate", aliases = { "forget it then", "i can get it cheaper", "no deal", "take my business elsewhere", "too rich for my blood", "walk away", "walkaway_bluff" } },
}

LexiconRegistry.RegisterPack("trade_and_economy", "EN", ENTRIES, { owner = "PsychopatzCore" })

return true
