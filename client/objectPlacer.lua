--#region Variables

local RESOURCE <const> = cache.resource
local MAX_DISTANCE <const> = Config.Placement?.maxDistance or 5.0
local CANCEL_KEY <const> = Config.CancelKey or 73
local ROTATE_LEFT_KEY <const> = 44  -- Q
local ROTATE_RIGHT_KEY <const> = 38 -- E
local CONFIRM_KEY <const> = 191     -- ENTER

local RAYCAST_FLAGS <const> = 339
local RAYCAST_DISTANCE <const> = 10.0

local placingObject = false

--#endregion Variables

--#region Functions

---Non-blocking camera raycast. lib.raycast waits at least one frame for the result,
---which made the placement loop skip frames and miss key presses (IsControlJustPressed lasts one frame).
---Call once per frame: starts a probe, then returns its result when ready.
local pendingProbe = nil
local lastHit, lastCoords = false, nil
local function pollCameraRaycast()
    if pendingProbe then
        local status, hit, endCoords = GetShapeTestResultIncludingMaterial(pendingProbe)
        if status == 1 then return lastHit, lastCoords end -- still running
        pendingProbe = nil
        if status == 2 then
            lastHit, lastCoords = hit == true or hit == 1, endCoords
        end
        return lastHit, lastCoords
    end

    local camCoords = GetFinalRenderedCamCoord()
    local camRot = GetFinalRenderedCamRot(2)
    local rx, rz = math.rad(camRot.x), math.rad(camRot.z)
    local direction = vector3(-math.sin(rz) * math.abs(math.cos(rx)), math.cos(rz) * math.abs(math.cos(rx)), math.sin(rx))
    local destination = camCoords + direction * RAYCAST_DISTANCE

    pendingProbe = StartShapeTestLosProbe(camCoords.x, camCoords.y, camCoords.z,
        destination.x, destination.y, destination.z, RAYCAST_FLAGS, cache.ped, 4)
    return lastHit, lastCoords
end

---Shows a ghost of the model in front of the camera until the player confirms or cancels
---@param model integer
---@return boolean? success
---@return vector3? coords
---@return number? heading
local function startObjectPlacer(model)
    if placingObject or not Config.Beds[model] then return false end
    placingObject = true

    local playerCoords = GetEntityCoords(cache.ped)
    lib.requestModel(model)
    local tempPropObj = CreateObject(model, playerCoords.x, playerCoords.y, playerCoords.z, false, false, false)
    SetModelAsNoLongerNeeded(model)
    SetEntityCollision(tempPropObj, false, false)
    FreezeEntityPosition(tempPropObj, true)

    local heading = 0.0
    local inRange = false

    lib.showTextUI(
        ('**[Q/E]**   -   %s  \n'):format(locale('placer.rotate')) ..
        ('**[ENTER]**   -   %s  \n'):format(locale('placer.confirm')) ..
        ('**[%s]**   -   %s  \n'):format(Config.CancelKeyLabel or 'X', locale('placer.cancel'))
    )

    local function finish()
        placingObject = false
        SetEntityDrawOutline(tempPropObj, false)
        DeleteEntity(tempPropObj)
        lib.hideTextUI()
    end

    pendingProbe, lastHit, lastCoords = nil, false, nil

    -- One iteration per frame (only Wait(0) at the end), so no key press is missed
    while true do
        local hit, endCoords = pollCameraRaycast()
        DisableControlAction(0, ROTATE_LEFT_KEY, true)
        DisableControlAction(0, ROTATE_RIGHT_KEY, true)

        if hit and endCoords then
            ---@diagnostic disable-next-line: missing-parameter
            SetEntityCoords(tempPropObj, endCoords.x, endCoords.y, endCoords.z)
            PlaceObjectOnGroundProperly(tempPropObj)
            SetEntityDrawOutline(tempPropObj, true)
        end

        inRange = hit and #(GetEntityCoords(tempPropObj) - GetEntityCoords(cache.ped)) < MAX_DISTANCE
        if inRange then
            SetEntityDrawOutlineColor(2, 241, 181, 255)
        else
            SetEntityDrawOutlineColor(244, 68, 46, 255)
        end

        if IsControlPressed(0, CANCEL_KEY) or IsEntityDead(cache.ped) then
            finish()
            return false
        end

        if IsDisabledControlPressed(0, ROTATE_LEFT_KEY) then
            heading = (heading + 2.0) % 360.0
        end
        if IsDisabledControlPressed(0, ROTATE_RIGHT_KEY) then
            heading = (heading - 2.0) % 360.0
        end
        SetEntityHeading(tempPropObj, heading)

        -- The "Disabled" variant also works if another resource disables ENTER
        if IsDisabledControlJustPressed(0, CONFIRM_KEY) then
            if not IsPedOnFoot(cache.ped) then
                finish()
                return false
            end
            if not inRange then
                ShowNotification(locale('notification.too_far'), 'error')
            else
                local finalCoords = GetEntityCoords(tempPropObj)
                local finalHeading = GetEntityHeading(tempPropObj)
                finish()

                local placed = ShowProgressBar(locale('progress.placing'), 5000, { scenario = "PROP_HUMAN_BUM_BIN" })
                ClearPedTasks(cache.ped)
                if not placed then return false end
                return true, finalCoords, finalHeading
            end
        end

        Wait(0)
    end
end

--#endregion Functions

--#region Callbacks

lib.callback.register(RESOURCE .. ':client:startObjectPlacer', startObjectPlacer)

--#endregion Callbacks
