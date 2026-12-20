PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.UI = PsychopatzCore.UI or {}
PsychopatzCore.UI.InventoryModel = PsychopatzCore.UI.InventoryModel or {}

local Model = PsychopatzCore.UI.InventoryModel

function Model.SetItemCreator(fn)
    Model._itemCreator = type(fn) == "function" and fn or nil
end

function Model.SetGiftValidator(fn)
    Model._giftValidator = type(fn) == "function" and fn or nil
end

function Model.SetTooltipOptionsBuilder(fn)
    Model._tooltipOptionsBuilder = type(fn) == "function" and fn or nil
end

require "PsychopatzCore/UI/Inventory/Model/_Native"
require "PsychopatzCore/UI/Inventory/Model/_Grouping"
require "PsychopatzCore/UI/Inventory/Model/_PlayerContainers"
require "PsychopatzCore/UI/Inventory/Model/_PlayerRows"
require "PsychopatzCore/UI/Inventory/Model/_Weights"
require "PsychopatzCore/UI/Inventory/Model/_TradeRows"

return Model
