--#region Variables

local RESOURCE <const> = cache.resource

local ox_target = GetResourceState('ox_target'):find('start') and exports.ox_target
local qb_target = GetResourceState('qb-target'):find('start') and exports['qb-target']

local SCENARIO_NAME <const> = Config.ScenarioName
local REGEN_RATE <const> = Config.RegenRate or 1
local TARGET_HEALTH <const> = Config.RegenTargetHealth or 180
local CANCEL_KEY <const> = Config.CancelKey or 73
local INTERACT_DISTANCE <const> = Config.InteractDistance or 3.0
local RENDER_DISTANCE <const> = 150.0
local DERENDER_DISTANCE <const> = 175.0

---@class ClientBed
---@field id integer
---@field model integer
---@field coords vector3
---@field heading number
---@field mine boolean
---@field entity integer?

---@type table<integer, ClientBed>
local beds = {}
---@type table<integer, integer> entity handle -> bed id (only beds placed by players)
local entityToBedId = {}
---@type table<string, integer> bed key -> server id of the player using it
local occupants = {}
local canPickUpAny = false

local lyingKey = nil ---@type string?
local currentCamera = nil
local previousViewMode = nil ---@type integer? Camera view mode before lying down, restored when getting out

--#endregion Variables

--#region Functions

local function showEmbeddedNotification(message, nType, duration)
    SendNUIMessage({
        action = 'showNotification',
        message = message,
        type = nType,
        duration = duration
    })
end

---Key shared with the server: the bed id for placed beds, "w:x,y,z" for map beds
---@param entity integer
---@return string?
local function getBedKey(entity)
    local bedId = entityToBedId[entity]
    if bedId then return tostring(bedId) end
    if not Config.AllowWorldBeds then return nil end
    local coords = GetEntityCoords(entity)
    return ('w:%.1f,%.1f,%.1f'):format(coords.x, coords.y, coords.z)
end

---@param entity integer
---@return boolean
local function isBedInUse(entity)
    local key = getBedKey(entity)
    return key ~= nil and occupants[key] ~= nil
end

local function restoreViewMode()
    if previousViewMode == nil then return end
    SetFollowPedCamViewMode(previousViewMode)
    previousViewMode = nil
end

local function destroyCamera()
    if not currentCamera then return end
    ---@diagnostic disable-next-line: missing-parameter
    RenderScriptCams(false, true, 500)
    DestroyCam(currentCamera, true)
    currentCamera = nil
end

local function getOutOfBed()
    if not lyingKey then return end
    lyingKey = nil

    ClearPedTasks(cache.ped)
    FreezeEntityPosition(cache.ped, false)
    TriggerServerEvent(RESOURCE .. ':server:getOut')

    if lib.progressActive() then
        lib.cancelProgress()
    end
    destroyCamera()
end

---@param key string
local function startLyingInBedThreads(key)
    CreateThread(function()
        if GetEntityHealth(cache.ped) >= TARGET_HEALTH then
            showEmbeddedNotification(locale('notification.just_resting'), 'info')
        else
            showEmbeddedNotification(locale('notification.recovering'), 'success')
        end
        SendNUIMessage({ action = 'show' })

        local progressShown = false
        while lyingKey == key do
            Wait(1000)
            local ped = cache.ped
            local health = GetEntityHealth(ped)

            if lyingKey == key and health < TARGET_HEALTH and not IsEntityDead(ped) then
                if not progressShown then
                    progressShown = true
                    local timeRemainingMs = math.ceil((TARGET_HEALTH - health) / REGEN_RATE) * 1000
                    CreateThread(function()
                        ShowProgressBar(locale('progress.recovering'), timeRemainingMs)
                    end)
                end

                local newHealth = math.min(health + REGEN_RATE, TARGET_HEALTH)
                SetEntityHealth(ped, newHealth)
                if newHealth >= TARGET_HEALTH then
                    progressShown = false
                    showEmbeddedNotification(locale('notification.recovered'), 'success')
                end
            end
        end
        SendNUIMessage({ action = 'hide' })
    end)

    CreateThread(function()
        LocalPlayer.state.invBusy = true
        while lyingKey == key do
            SetFollowPedCamViewMode(4)
            DisableAllControlActions(0)
            if IsDisabledControlJustReleased(0, CANCEL_KEY) or IsEntityDead(cache.ped) then
                getOutOfBed()
            end
            Wait(0)
        end
        LocalPlayer.state.invBusy = false
        -- Restored here, after the loop that forces first person has stopped
        restoreViewMode()
    end)
end

local function createSleepingCamera(bedHeading)
    local gCamPos = GetGameplayCamCoord()
    currentCamera = CreateCam("DEFAULT_SCRIPTED_CAMERA", true)

    ---@diagnostic disable-next-line: missing-parameter
    RenderScriptCams(true, true, 500)

    SetCamCoord(currentCamera, gCamPos.x, gCamPos.y, gCamPos.z - 0.3)
    SetCamRot(currentCamera, 30.0, 0.0, bedHeading + 180.0, 2)
end

local function lieDownInBed(bedEntity)
    if lyingKey then return end

    local bedSettings = Config.Beds[GetEntityModel(bedEntity)]
    local key = getBedKey(bedEntity)
    if not bedSettings or not key then return end

    -- The server decides who gets the bed, so two players can't take it at the same time
    if not lib.callback.await(RESOURCE .. ':server:lieDown', false, key) then
        return ShowNotification(locale('notification.bed_in_use'), 'error')
    end

    local offset = bedSettings.offset
    local bedCoords = GetEntityCoords(bedEntity)
    local playerPed = cache.ped
    FreezeEntityPosition(bedEntity, true)
    FreezeEntityPosition(playerPed, true)

    local inBedCoords = bedCoords + (offset and offset.xyz or vector3(0.0, 0.0, 1.0))
    local inBedHeading = GetEntityHeading(bedEntity) + (offset and offset.w or -180.0)

    ---@diagnostic disable-next-line: missing-parameter
    SetEntityCoords(playerPed, inBedCoords.x, inBedCoords.y, inBedCoords.z)
    SetEntityHeading(playerPed, inBedHeading)

    previousViewMode = GetFollowPedCamViewMode()
    lyingKey = key
    TaskStartScenarioInPlace(playerPed, SCENARIO_NAME, 0, true)
    startLyingInBedThreads(key)

    Wait(3000)
    -- The player may have got out during the wait
    if lyingKey == key then
        createSleepingCamera(inBedHeading)
    end
end

---@param bed ClientBed
local function renderBed(bed)
    if bed.entity and DoesEntityExist(bed.entity) then return end

    lib.requestModel(bed.model)
    local bedEntity = CreateObjectNoOffset(bed.model, bed.coords.x, bed.coords.y, bed.coords.z, false, true, false)
    SetModelAsNoLongerNeeded(bed.model)
    FreezeEntityPosition(bedEntity, true)
    SetEntityHeading(bedEntity, bed.heading + 0.0)

    bed.entity = bedEntity
    entityToBedId[bedEntity] = bed.id
end

---@param bed ClientBed
local function deRenderBed(bed)
    if not bed.entity then return end
    entityToBedId[bed.entity] = nil
    if DoesEntityExist(bed.entity) then
        DeleteEntity(bed.entity)
    end
    bed.entity = nil
end

local function updateRenderedBeds()
    local playerCoords = GetEntityCoords(cache.ped)
    for _, bed in pairs(beds) do
        local dist = #(playerCoords - bed.coords)
        if dist < RENDER_DISTANCE then
            renderBed(bed)
        elseif dist > DERENDER_DISTANCE then
            deRenderBed(bed)
        end
    end
end

--#endregion Functions

--#region NUI Callbacks

RegisterNUICallback('nuiLoaded', function(_, cb)
    SendNUIMessage({
        action = 'setHelperText',
        text = locale('nui.help_text', Config.CancelKeyLabel or 'X')
    })
    cb(true)
end)

--#endregion NUI Callbacks

--#region Target

local function canInteractLieDown(entity)
    return not lyingKey and getBedKey(entity) ~= nil and not isBedInUse(entity)
end
local function canInteractGetOut(entity)
    return lyingKey ~= nil and getBedKey(entity) == lyingKey
end
local function canInteractPickUp(entity)
    local bed = beds[entityToBedId[entity]]
    if not bed or lyingKey or isBedInUse(entity) then return false end
    return bed.mine or canPickUpAny
end
local function pickUpBed(entity)
    local bedId = entityToBedId[entity]
    if not bedId then return end
    local success, reason = lib.callback.await(RESOURCE .. ':server:pickUp', false, bedId)
    if not success and reason then
        ShowNotification(locale(reason), 'error')
    end
end

CreateThread(function()
    for model in pairs(Config.Beds) do
        if ox_target then
            ox_target:addModel(model, {
                {
                    name = RESOURCE .. ':lie_down',
                    icon = 'fas fa-bed-pulse',
                    label = locale('target.lie_down'),
                    canInteract = canInteractLieDown,
                    onSelect = function(data) return lieDownInBed(data.entity) end,
                    distance = INTERACT_DISTANCE
                },
                {
                    name = RESOURCE .. ':get_out',
                    icon = 'fas fa-bed-pulse',
                    label = locale('target.get_out'),
                    canInteract = canInteractGetOut,
                    onSelect = getOutOfBed,
                    distance = INTERACT_DISTANCE
                },
                {
                    name = RESOURCE .. ':pick_up',
                    icon = 'fa-solid fa-hand-holding',
                    label = locale('target.pick_up'),
                    canInteract = canInteractPickUp,
                    onSelect = function(data) return pickUpBed(data.entity) end,
                    distance = INTERACT_DISTANCE
                }
            })
        elseif qb_target then
            qb_target:AddTargetModel(model, {
                options = {
                    {
                        name = 'lie_down',
                        icon = 'fas fa-bed-pulse',
                        label = locale('target.lie_down'),
                        canInteract = canInteractLieDown,
                        action = function(entity) return lieDownInBed(entity) end
                    },
                    {
                        name = 'get_out',
                        icon = 'fas fa-bed-pulse',
                        label = locale('target.get_out'),
                        canInteract = canInteractGetOut,
                        action = getOutOfBed
                    },
                    {
                        name = 'pick_up',
                        icon = 'fa-solid fa-hand-holding',
                        label = locale('target.pick_up'),
                        canInteract = canInteractPickUp,
                        action = pickUpBed
                    }
                },
                distance = INTERACT_DISTANCE
            })
        end
    end
    if not ox_target and not qb_target then
        print(("^1[%s] Neither ox_target nor qb-target is started: beds can't be used.^0"):format(RESOURCE))
    end
end)

--#endregion Target

--#region Threads

CreateThread(function()
    while not NetworkIsPlayerActive(PlayerId()) do
        Wait(100)
    end
    TriggerServerEvent(RESOURCE .. ':server:onPlayerJoined')
end)

CreateThread(function()
    while true do
        updateRenderedBeds()
        Wait(2500)
    end
end)

--#endregion Threads

--#region Events

RegisterNetEvent(RESOURCE .. ':client:loadBeds', function(serverBeds, serverCanPickUpAny)
    for _, bed in pairs(beds) do
        deRenderBed(bed)
    end
    beds = serverBeds or {}
    canPickUpAny = serverCanPickUpAny == true
    updateRenderedBeds()
end)

RegisterNetEvent(RESOURCE .. ':client:addBed', function(bed)
    local existing = beds[bed.id]
    if existing then deRenderBed(existing) end
    beds[bed.id] = bed
    if #(GetEntityCoords(cache.ped) - bed.coords) < RENDER_DISTANCE then
        renderBed(bed)
    end
end)

RegisterNetEvent(RESOURCE .. ':client:removeBed', function(bedId)
    local bed = beds[bedId]
    if not bed then return end
    deRenderBed(bed)
    beds[bedId] = nil
end)

RegisterNetEvent(RESOURCE .. ':client:syncOccupants', function(serverOccupants)
    occupants = serverOccupants or {}
end)

RegisterNetEvent(RESOURCE .. ':client:notify', function(message, notifyType)
    ShowNotification(message, notifyType)
end)

AddEventHandler('onResourceStop', function(resourceName)
    if RESOURCE ~= resourceName then return end
    if lyingKey then
        lyingKey = nil
        ClearPedTasks(cache.ped)
        FreezeEntityPosition(cache.ped, false)
        LocalPlayer.state.invBusy = false
        destroyCamera()
        restoreViewMode()
    end
    for _, bed in pairs(beds) do
        deRenderBed(bed)
    end
    for model in pairs(Config.Beds) do
        if ox_target then
            ox_target:removeModel(model, {
                RESOURCE .. ':lie_down', RESOURCE .. ':get_out', RESOURCE .. ':pick_up'
            })
        elseif qb_target then
            -- qb-target removes options by label
            qb_target:RemoveTargetModel(model, {
                locale('target.lie_down'), locale('target.get_out'), locale('target.pick_up')
            })
        end
    end
end)

--#endregion Events

--#region Exports

exports('isBedInUse', isBedInUse)
exports('isLyingInBed', function() return lyingKey ~= nil end)

--#endregion Exports
