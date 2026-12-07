--#region Variables

local FRAMEWORK_NAME = Config.Framework?.name and Config.Framework.name:upper() or ""
local FRAMEWORK_CORE = Config.Framework?.core or ""

local DEFAULT_CORES <const> = {
    ESX = "es_extended",
    QBX = "qbx_core",
    QB = "qb-core",
    OX = "ox_core",
}

local function isStarted(resourceName)
    return resourceName ~= "" and GetResourceState(resourceName):find('start') ~= nil
end

local hasOxInventory = isStarted("ox_inventory")

---@class SVFramework
---@field name string
---@field supportsItems boolean
---@field RegisterUsableItem fun(itemName: string, callback: fun(playerId: integer))
---@field RemoveInventoryItem fun(playerId: integer, itemName: string, itemAmount: number): boolean
---@field AddInventoryItem fun(playerId: integer, itemName: string, itemAmount: number): boolean
SVFramework = {
    name = "STANDALONE",
    supportsItems = false,
    RegisterUsableItem = function() end,
    RemoveInventoryItem = function() return false end,
    AddInventoryItem = function() return false end,
}

--#endregion Variables

--#region Detection

if FRAMEWORK_NAME == "" then
    for _, name in ipairs({ "ESX", "QBX", "QB", "OX" }) do
        if isStarted(DEFAULT_CORES[name]) then
            FRAMEWORK_NAME = name
            break
        end
    end
    if FRAMEWORK_NAME == "" then
        FRAMEWORK_NAME = "STANDALONE"
    end
end

if FRAMEWORK_NAME ~= "STANDALONE" then
    if not DEFAULT_CORES[FRAMEWORK_NAME] then
        print(("^1[%s] Unknown framework '%s' in Config.Framework.name. Running standalone (no items).^0"):format(
            cache.resource, FRAMEWORK_NAME))
        FRAMEWORK_NAME = "STANDALONE"
    else
        if not isStarted(FRAMEWORK_CORE) then
            FRAMEWORK_CORE = DEFAULT_CORES[FRAMEWORK_NAME]
        end
        if not isStarted(FRAMEWORK_CORE) then
            print(("^1[%s] Framework core '%s' is not started. Running standalone (no items).^0"):format(
                cache.resource, FRAMEWORK_CORE))
            FRAMEWORK_NAME = "STANDALONE"
        end
    end
end

--#endregion Detection

--#region Inventory helpers

-- ox_inventory, when present, is the source of truth for items on every framework
local function oxRemove(playerId, itemName, itemAmount)
    if exports.ox_inventory:Search(playerId, 'count', itemName) < itemAmount then return false end
    return exports.ox_inventory:RemoveItem(playerId, itemName, itemAmount) == true
end

local function oxAdd(playerId, itemName, itemAmount)
    if not exports.ox_inventory:CanCarryItem(playerId, itemName, itemAmount) then return false end
    return exports.ox_inventory:AddItem(playerId, itemName, itemAmount) == true
end

--#endregion Inventory helpers

--#region Loaders

local loaders = {}

function loaders.ESX()
    local ESX = exports[FRAMEWORK_CORE]:getSharedObject()
    SVFramework.RegisterUsableItem = function(itemName, cb)
        ESX.RegisterUsableItem(itemName, function(playerId) cb(playerId) end)
    end
    SVFramework.RemoveInventoryItem = function(playerId, itemName, itemAmount)
        if hasOxInventory then return oxRemove(playerId, itemName, itemAmount) end
        local xPlayer = ESX.GetPlayerFromId(playerId)
        local item = xPlayer and xPlayer.getInventoryItem(itemName)
        if not item or (item.count or 0) < itemAmount then return false end
        xPlayer.removeInventoryItem(itemName, itemAmount)
        return true
    end
    SVFramework.AddInventoryItem = function(playerId, itemName, itemAmount)
        if hasOxInventory then return oxAdd(playerId, itemName, itemAmount) end
        local xPlayer = ESX.GetPlayerFromId(playerId)
        if not xPlayer or not xPlayer.canCarryItem(itemName, itemAmount) then return false end
        xPlayer.addInventoryItem(itemName, itemAmount)
        return true
    end
end

function loaders.QB()
    local QBCore = exports[FRAMEWORK_CORE]:GetCoreObject()
    SVFramework.RegisterUsableItem = function(itemName, cb)
        QBCore.Functions.CreateUseableItem(itemName, function(playerId) cb(playerId) end)
    end
    SVFramework.RemoveInventoryItem = function(playerId, itemName, itemAmount)
        if hasOxInventory then return oxRemove(playerId, itemName, itemAmount) end
        local Player = QBCore.Functions.GetPlayer(playerId)
        return Player ~= nil and Player.Functions.RemoveItem(itemName, itemAmount) == true
    end
    SVFramework.AddInventoryItem = function(playerId, itemName, itemAmount)
        if hasOxInventory then return oxAdd(playerId, itemName, itemAmount) end
        local Player = QBCore.Functions.GetPlayer(playerId)
        return Player ~= nil and Player.Functions.AddItem(itemName, itemAmount) == true
    end
end

function loaders.QBX()
    if not hasOxInventory then
        print(("^1[%s] QBX needs ox_inventory, which is not started. Running standalone (no items).^0"):format(
            cache.resource))
        return false
    end
    SVFramework.RegisterUsableItem = function(itemName, cb)
        exports[FRAMEWORK_CORE]:CreateUseableItem(itemName, function(playerId) cb(playerId) end)
    end
    SVFramework.RemoveInventoryItem = oxRemove
    SVFramework.AddInventoryItem = oxAdd
end

function loaders.OX()
    if not hasOxInventory then
        print(("^1[%s] ox_core needs ox_inventory, which is not started. Running standalone (no items).^0"):format(
            cache.resource))
        return false
    end
    -- ox_inventory has no runtime "register usable item" API: items point to the `useBed` export (see README)
    SVFramework.RegisterUsableItem = function() end
    SVFramework.RemoveInventoryItem = oxRemove
    SVFramework.AddInventoryItem = oxAdd
end

if FRAMEWORK_NAME ~= "STANDALONE" and loaders[FRAMEWORK_NAME]() ~= false then
    SVFramework.name = FRAMEWORK_NAME
    SVFramework.supportsItems = true
end

print(("^2[%s] Framework: %s^0"):format(cache.resource, SVFramework.name))

--#endregion Loaders
