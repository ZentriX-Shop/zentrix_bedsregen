--#region Variables

local RESOURCE <const> = cache.resource
local ADMIN_ACE <const> = RESOURCE .. '.admin'
local INTERACT_DISTANCE <const> = (Config.InteractDistance or 3.0) + 1.0  -- +1 m tolerance for desync
local PLACE_DISTANCE <const> = (Config.Placement?.maxDistance or 5.0) + 2.0
local MAX_BEDS_PER_PLAYER <const> = Config.Placement?.maxBedsPerPlayer or 0

---@class ServerBed
---@field id integer
---@field model integer
---@field coords vector3
---@field heading number
---@field owner string?
---@field refundItem string?

---@type table<integer, ServerBed>
local beds = {}
local nextMemoryId = 1 -- Only used when Config.SaveBedsInDb = false

---Bed key -> player source. Placed beds use their id as key ("12"), map beds use "w:x,y,z"
---@type table<string, integer>
local occupants = {}

---@type table<integer, true>
local placingPlayers = {}

---@type table<integer, integer>
local modelByName = {}
for model, data in pairs(Config.Beds) do
    modelByName[data.name] = model
end

--#endregion Variables

--#region Helpers

local function notify(playerSrc, message, notifyType)
    TriggerClientEvent(RESOURCE .. ':client:notify', playerSrc, message, notifyType)
end

---@param playerSrc integer
---@return string?
local function getOwnerIdentifier(playerSrc)
    return GetPlayerIdentifierByType(tostring(playerSrc), 'license')
        or GetPlayerIdentifierByType(tostring(playerSrc), 'license2')
end

---@param playerSrc integer
---@return vector3?
local function getPlayerCoords(playerSrc)
    local ped = GetPlayerPed(playerSrc)
    if not ped or ped == 0 then return nil end
    return GetEntityCoords(ped)
end

---@param playerSrc integer
---@param coords vector3
---@param maxDistance number
local function isPlayerNear(playerSrc, coords, maxDistance)
    local playerCoords = getPlayerCoords(playerSrc)
    return playerCoords ~= nil and #(playerCoords - coords) <= maxDistance
end

---Data sent to a client. The owner identifier never leaves the server, only whether the bed is theirs.
---@param bed ServerBed
---@param ownerIdentifier string?
local function toClientBed(bed, ownerIdentifier)
    return {
        id = bed.id,
        model = bed.model,
        coords = bed.coords,
        heading = bed.heading,
        mine = ownerIdentifier ~= nil and bed.owner == ownerIdentifier
    }
end

local function sendAllBeds(playerSrc)
    local ownerIdentifier = getOwnerIdentifier(playerSrc)
    local payload = {}
    for id, bed in pairs(beds) do
        payload[id] = toClientBed(bed, ownerIdentifier)
    end
    local canPickUpAny = Config.PickUp?.ownerOnly == false or IsPlayerAceAllowed(tostring(playerSrc), ADMIN_ACE)
    TriggerClientEvent(RESOURCE .. ':client:loadBeds', playerSrc, payload, canPickUpAny)
end

local function broadcastOccupants()
    TriggerClientEvent(RESOURCE .. ':client:syncOccupants', -1, occupants)
end

local function countBedsOf(ownerIdentifier)
    local count = 0
    for _, bed in pairs(beds) do
        if bed.owner == ownerIdentifier then count += 1 end
    end
    return count
end

---Parses a map bed key "w:x,y,z" into coordinates
---@param key string
---@return vector3?
local function parseWorldKey(key)
    local x, y, z = key:match('^w:(%-?[%d%.]+),(%-?[%d%.]+),(%-?[%d%.]+)$')
    x, y, z = tonumber(x), tonumber(y), tonumber(z)
    if not x or not y or not z then return nil end
    return vector3(x, y, z)
end

---Where the bed identified by key is, or nil if the key is invalid
---@param key any
---@return vector3?
local function getBedCoordsFromKey(key)
    if type(key) ~= 'string' or #key > 64 then return nil end
    if key:sub(1, 2) == 'w:' then
        if not Config.AllowWorldBeds then return nil end
        return parseWorldKey(key)
    end
    local bed = beds[tonumber(key)]
    return bed and bed.coords
end

local function releaseOccupiedBy(playerSrc)
    local changed = false
    for key, occupant in pairs(occupants) do
        if occupant == playerSrc then
            occupants[key] = nil
            changed = true
        end
    end
    return changed
end

--#endregion Helpers

--#region Placement

---Asks the client to place a bed, validates the result and saves it
---@param playerSrc integer
---@param bedModel integer
---@param consumeItem string? Item removed from the inventory after a valid placement
---@param refundItem string? Item returned when the bed is picked up
local function placeBed(playerSrc, bedModel, consumeItem, refundItem)
    if placingPlayers[playerSrc] then return end

    local ownerIdentifier = getOwnerIdentifier(playerSrc)
    if not ownerIdentifier then return end

    if MAX_BEDS_PER_PLAYER > 0 and countBedsOf(ownerIdentifier) >= MAX_BEDS_PER_PLAYER then
        return notify(playerSrc, locale('notification.bed_limit', MAX_BEDS_PER_PLAYER), 'error')
    end

    placingPlayers[playerSrc] = true
    local ok, success, coords, heading = pcall(lib.callback.await, RESOURCE .. ':client:startObjectPlacer',
        playerSrc, bedModel)
    placingPlayers[playerSrc] = nil

    if not ok or not success then return end
    if type(coords) ~= 'vector3' or type(heading) ~= 'number' then return end
    if not isPlayerNear(playerSrc, coords, PLACE_DISTANCE) then
        return notify(playerSrc, locale('notification.too_far'), 'error')
    end

    -- Re-check after the (possibly long) placement: the player may have placed another bed meanwhile
    if MAX_BEDS_PER_PLAYER > 0 and countBedsOf(ownerIdentifier) >= MAX_BEDS_PER_PLAYER then
        return notify(playerSrc, locale('notification.bed_limit', MAX_BEDS_PER_PLAYER), 'error')
    end

    -- The item is only taken after a valid placement, so dropping it during placement creates nothing
    if consumeItem and not SVFramework.RemoveInventoryItem(playerSrc, consumeItem, 1) then
        return notify(playerSrc, locale('notification.missing_item'), 'error')
    end

    heading = heading % 360.0

    local bed = {
        model = bedModel,
        coords = coords,
        heading = heading,
        owner = ownerIdentifier,
        refundItem = refundItem
    }

    if Config.SaveBedsInDb then
        local id = MySQL.insert.await(
            'INSERT INTO `zentrix_beds` (model, posX, posY, posZ, heading, owner, refund_item) VALUES (?, ?, ?, ?, ?, ?, ?)',
            { bedModel, coords.x, coords.y, coords.z, heading, ownerIdentifier, refundItem }
        )
        if not id then
            if consumeItem then SVFramework.AddInventoryItem(playerSrc, consumeItem, 1) end
            return notify(playerSrc, locale('notification.place_failed'), 'error')
        end
        bed.id = id
    else
        bed.id = nextMemoryId
        nextMemoryId += 1
    end

    beds[bed.id] = bed

    for _, playerId in ipairs(GetPlayers()) do
        local target = tonumber(playerId) --[[@as integer]]
        TriggerClientEvent(RESOURCE .. ':client:addBed', target, toClientBed(bed, getOwnerIdentifier(target)))
    end
end

--#endregion Placement

--#region Callbacks

---@return boolean accepted
lib.callback.register(RESOURCE .. ':server:lieDown', function(playerSrc, key)
    local bedCoords = getBedCoordsFromKey(key)
    if not bedCoords then return false end
    if not isPlayerNear(playerSrc, bedCoords, INTERACT_DISTANCE) then return false end

    local occupant = occupants[key]
    if occupant and occupant ~= playerSrc then return false end

    releaseOccupiedBy(playerSrc)
    occupants[key] = playerSrc
    broadcastOccupants()
    return true
end)

---@return boolean success
---@return string? reason locale key
lib.callback.register(RESOURCE .. ':server:pickUp', function(playerSrc, id)
    local bed = beds[tonumber(id)]
    if not bed then return false end

    if occupants[tostring(bed.id)] then return false, 'notification.bed_in_use' end
    if not isPlayerNear(playerSrc, bed.coords, INTERACT_DISTANCE) then return false, 'notification.too_far' end

    if Config.PickUp?.ownerOnly ~= false
        and bed.owner ~= getOwnerIdentifier(playerSrc)
        and not IsPlayerAceAllowed(tostring(playerSrc), ADMIN_ACE)
    then
        return false, 'notification.not_owner'
    end

    -- Remove first, then refund: a crash in between loses one bed instead of duplicating it
    beds[bed.id] = nil
    if Config.SaveBedsInDb then
        MySQL.update.await('DELETE FROM `zentrix_beds` WHERE id = ?', { bed.id })
    end

    if bed.refundItem and SVFramework.supportsItems then
        if not SVFramework.AddInventoryItem(playerSrc, bed.refundItem, 1) then
            -- No space: put the bed back
            beds[bed.id] = bed
            if Config.SaveBedsInDb then
                MySQL.insert.await(
                    'INSERT INTO `zentrix_beds` (id, model, posX, posY, posZ, heading, owner, refund_item) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
                    { bed.id, bed.model, bed.coords.x, bed.coords.y, bed.coords.z, bed.heading, bed.owner, bed.refundItem }
                )
            end
            return false, 'notification.no_space'
        end
    end

    TriggerClientEvent(RESOURCE .. ':client:removeBed', -1, bed.id)
    return true
end)

--#endregion Callbacks

--#region Events

RegisterNetEvent(RESOURCE .. ':server:getOut', function()
    if releaseOccupiedBy(source) then
        broadcastOccupants()
    end
end)

RegisterNetEvent(RESOURCE .. ':server:onPlayerJoined', function()
    local playerSrc = source
    sendAllBeds(playerSrc)
    TriggerClientEvent(RESOURCE .. ':client:syncOccupants', playerSrc, occupants)
end)

AddEventHandler('playerDropped', function()
    local playerSrc = source
    placingPlayers[playerSrc] = nil
    if releaseOccupiedBy(playerSrc) then
        broadcastOccupants()
    end
end)

--#endregion Events

--#region Items

local function getItemRules()
    local itemConfig = Config.BedUsage?.item
    if not itemConfig?.enabled then return nil end
    if not SVFramework.supportsItems then
        print(("^3[%s] Config.BedUsage.item is enabled but no framework with items was found. Item mode is off.^0")
            :format(RESOURCE))
        return nil
    end
    return { refund = itemConfig.giveItemBackWhenPickUp == true }
end

local itemRules = getItemRules()

if itemRules then
    SetTimeout(2000, function()
        for model, data in pairs(Config.Beds) do
            SVFramework.RegisterUsableItem(data.name, function(playerSrc)
                placeBed(playerSrc, model, data.name, itemRules.refund and data.name or nil)
            end)
        end
    end)
end

---ox_inventory item export (used with ox_core, optional elsewhere). Item definition:
---server = { export = 'zentrix_bedsregen.useBed' }
exports('useBed', function(event, item, inventory)
    if event ~= 'usingItem' or not itemRules then return end
    local model = modelByName[item?.name]
    local playerSrc = inventory?.id
    if not model or type(playerSrc) ~= 'number' then return false end

    CreateThread(function()
        placeBed(playerSrc, model, item.name, itemRules.refund and item.name or nil)
    end)
    return false -- Do not let ox_inventory consume the item: placeBed takes it after a valid placement
end)

--#endregion Items

--#region Commands

if Config.BedUsage?.command?.enabled then
    local commandConfig = Config.BedUsage.command
    local requiresItem = commandConfig.requiresItem == true

    if requiresItem and not SVFramework.supportsItems then
        print(("^1[%s] Config.BedUsage.command.requiresItem needs a framework with items. The command is disabled.^0")
            :format(RESOURCE))
    else
        RegisterCommand(commandConfig.command, function(playerSrc, args)
            if playerSrc <= 0 then return end
            if commandConfig.acePermission and not IsPlayerAceAllowed(tostring(playerSrc), commandConfig.acePermission) then
                return
            end

            local bedName = args[1]
            local bedModel = bedName and modelByName[bedName]
            if not bedModel then
                return notify(playerSrc, locale('notification.unknown_bed'), 'error')
            end

            -- A bed placed for free never gives an item back, otherwise the command would create items
            local refund = requiresItem and commandConfig.giveItemBackWhenPickUp and bedName or nil
            placeBed(playerSrc, bedModel, requiresItem and bedName or nil, refund)
        end, false)
    end
end

--#endregion Commands

--#region MySQL

if Config.SaveBedsInDb then
    MySQL.ready(function()
        local sql = LoadResourceFile(RESOURCE, 'zentrix_beds.sql')
        if sql then MySQL.query.await(sql) end

        local dbBeds = MySQL.query.await('SELECT * FROM `zentrix_beds`') or {}
        for i = 1, #dbBeds do
            local dbBed = dbBeds[i]
            if Config.Beds[dbBed.model] then
                beds[dbBed.id] = {
                    id = dbBed.id,
                    model = dbBed.model,
                    coords = vector3(dbBed.posX, dbBed.posY, dbBed.posZ),
                    heading = dbBed.heading,
                    owner = dbBed.owner,
                    refundItem = dbBed.refund_item
                }
            end
        end

        for _, playerId in ipairs(GetPlayers()) do
            sendAllBeds(tonumber(playerId) --[[@as integer]])
        end
    end)
end

--#endregion MySQL
