require "ISUI/ISScrollingListBox"
require "ISUI/ISContextMenu"
require "PsychopatzCore/UI/PsychopatzUI"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.UI = PsychopatzCore.UI or {}
ISPsychopatzInventoryList = ISPsychopatzInventoryList or ISScrollingListBox:derive("ISPsychopatzInventoryList")
PsychopatzCore.UI.InventoryList = ISPsychopatzInventoryList

require "PsychopatzCore/UI/Inventory/List/_Appearance"
require "PsychopatzCore/UI/Inventory/List/_Input"
require "PsychopatzCore/UI/Inventory/List/_CatalogControls"
require "PsychopatzCore/UI/Inventory/List/_Lifecycle"

return ISPsychopatzInventoryList
