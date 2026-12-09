local VEHICLE_STREAM_TIMEOUT_MS = 10 * 60 * 1000
local spawnAreaDebugZones = {}
local jobVehicles = {
    truck = nil,
    trailer = nil,
    truckNetId = nil,
    trailerNetId = nil
}

function GetJobVehicles()
    local func_name = debug.getinfo(1, 'n').name
    -- lib.print.debug('[IN]', func_name, '-')

    -- lib.print.debug('[OUT]', func_name, '-jobVehicles=', jobVehicles)
    return jobVehicles
end

function ClearJobVehicles()
    local func_name = debug.getinfo(1, 'n').name
    lib.print.debug('[IN]', func_name, '-jobVehicles=', jobVehicles)

    if jobVehicles.truckNetId then
        exports.ox_target:removeEntity(jobVehicles.truckNetId)
    end
    if jobVehicles.trailerNetId then
        exports.ox_target:removeEntity(jobVehicles.trailerNetId)
    end

    jobVehicles.truck = nil
    jobVehicles.trailer = nil
    jobVehicles.truckNetId = nil
    jobVehicles.trailerNetId = nil

    lib.print.debug('[OUT]', func_name, '-jobVehicles=', jobVehicles)
end

local function isInReturnDistance()
    local contract = GetContract()
    if not contract.destination then
        return false
    end

    local coords = GetEntityCoords(PlayerPedId())
    return #(coords - contract.destination) < 15.0 -- TODO add this to config file
end

function ReturnDeliveryVehicle(vehicle, completeFromBoss)
    local func_name = debug.getinfo(1, 'n').name
    lib.print.debug('[IN]', func_name, '-vehicle=', vehicle, '-completeFromBoss=', completeFromBoss)

    if not vehicle or type(completeFromBoss) ~= 'boolean' then
        return error('Invalid input parameters!')
    end

    local contractId = GetContract().id
    if not contractId then
        error('Active contract ID is unavailable!', 1)
    end

    local vehicleNetId = NetworkGetNetworkIdFromEntity(vehicle)
    local isTrailer = vehicleNetId == jobVehicles.trailerNetId
    if not isTrailer and vehicleNetId ~= jobVehicles.truckNetId then
        error('Invalid truck and trailer!', 1)
    end

    local errorMsg = lib.callback.await('mad_truckingjob:server:completeJobContract', false, contractId, vehicleNetId, isTrailer, completeFromBoss)

    if errorMsg then
        lib.notify({
            title = errorMsg,
            type = 'warning'
        })

        lib.print.debug('[OUT]', func_name, '-')
        return
    end

    exports.ox_target:removeEntity(vehicleNetId)

    lib.notify({
        title = 'Vehicle returned!',
        type = 'info'
    })

    if isTrailer then
        RemoveTrailerBlip()
        jobVehicles.trailer = nil
        jobVehicles.trailerNetId = nil
        local destBossCords = GetBossCoords()
        -- CreateDropOffBlip(destBossCords) -- TODO do we want an extra blip telling the player to go talk with the boss?
        SetTrailerDelivered(true)
    else
        ClearJobContract()
    end

    lib.print.debug('[OUT]', func_name, '-')
end

local function registerTruckTarget(truck, truckNetId)
    local func_name = debug.getinfo(1, 'n').name
    lib.print.debug('[IN]', func_name, '-truck=', truck, '-truckNetId=', truckNetId)

    exports.ox_target:addEntity(truckNetId, {
        {
            name = 'mad_truckingjob:return_truck',
            icon = 'fa-solid fa-truck',
            label = 'Return Truck',
            distance = 3.0, -- TODO add this to config file

            canInteract = function(entity)
                local contract = GetContract()
                return not jobVehicles.trailerNetId
                    and NetworkGetNetworkIdFromEntity(entity) == jobVehicles.truckNetId
                    and contract.destination ~= nil
                    and isInReturnDistance()
            end,
            onSelect = function(data)
                if jobVehicles.trailerNetId ~= nil then
                    lib.notify({title = 'Can\'t return truck!',
                                description = 'You have to return the trailer first.',
                                type = 'error'})
                else
                    jobVehicles.truck = data.entity
                    ReturnDeliveryVehicle(data.entity, false)
                end
            end
        }
    })

    if Entity(truck).state.fuel == nil then
        Entity(truck).state.fuel = 100
    end

    lib.print.debug('[OUT]', func_name, '-truck=', truck)
    return truck
end

local function registerTrailerTarget(trailer, trailerNetId)
    local func_name = debug.getinfo(1, 'n').name
    lib.print.debug('[IN]', func_name, '-trailer=', trailer, '-trailerNetId=', trailerNetId)

    exports.ox_target:addEntity(trailerNetId, {
        {
            name = 'mad_truckingjob:return_trailer',
            icon = 'fa-solid fa-trailer',
            label = 'Return Trailer',
            distance = 3.0,  -- TODO add this to config file

            canInteract = function(entity)
                local contract = GetContract()
                return NetworkGetNetworkIdFromEntity(entity) == jobVehicles.trailerNetId
                    and contract.destination ~= nil
                    and isInReturnDistance()
            end,
            onSelect = function(data)
                jobVehicles.trailer = data.entity
                ReturnDeliveryVehicle(data.entity, false)
            end
        }
    })

    lib.print.debug('[OUT]', func_name, '-trailer=', trailer)
    return trailer
end

local function registerVehicleTargetsWhenStreamed(contractId, truckNetId, trailerNetId)
    local func_name = debug.getinfo(1, 'n').name
    lib.print.debug('[IN]', func_name, '-contractId=', contractId, '-truckNetId=', truckNetId, '-trailerNetId=', trailerNetId)

    local pendingTruckNetId = truckNetId and not jobVehicles.truck and truckNetId or nil
    local pendingTrailerNetId = trailerNetId and not jobVehicles.trailer and trailerNetId or nil
    if not pendingTruckNetId and not pendingTrailerNetId then
        lib.print.debug('[OUT]', func_name, '-started=', false)
        return
    end

    CreateThread(function()
        local startedAt = GetGameTimer()
        -- initial delay
        Wait(3000)

        while pendingTruckNetId or pendingTrailerNetId do
            local activeContractId = GetContract().id
            if activeContractId and activeContractId ~= contractId then
                lib.print.debug('[OUT]', func_name, '-stopped=', 'contract changed')
                return
            end

            if pendingTruckNetId then
                if jobVehicles.truckNetId ~= pendingTruckNetId or jobVehicles.truck then
                    pendingTruckNetId = nil
                -- there is a racing condition, so only register when the contractIDs match
                elseif activeContractId == contractId then
                    local truckEntity = NetworkGetEntityFromNetworkId(pendingTruckNetId)
                    if truckEntity ~= 0 and DoesEntityExist(truckEntity) then
                        jobVehicles.truck = registerTruckTarget(truckEntity, pendingTruckNetId)
                        CreateTruckBlip(jobVehicles.truck)
                        pendingTruckNetId = nil
                    end
                end
            end

            if pendingTrailerNetId then
                if jobVehicles.trailerNetId ~= pendingTrailerNetId or jobVehicles.trailer then
                    pendingTrailerNetId = nil
                -- there is a racing condition, so only register when the contractIDs match
                elseif activeContractId == contractId then
                    local trailerEntity = NetworkGetEntityFromNetworkId(pendingTrailerNetId)
                    if trailerEntity ~= 0 and DoesEntityExist(trailerEntity) then
                        jobVehicles.trailer = registerTrailerTarget(trailerEntity, pendingTrailerNetId)
                        CreateTrailerBlip(jobVehicles.trailer)
                        pendingTrailerNetId = nil
                    end
                end
            end

            if not pendingTruckNetId and not pendingTrailerNetId then
                lib.print.debug('[OUT]', func_name, '-jobVehicles=', jobVehicles)
                return
            end

            if GetGameTimer() - startedAt >= VEHICLE_STREAM_TIMEOUT_MS then
                if pendingTruckNetId then
                    warn(string.format('Truck network ID %s did not stream in within 10 minutes.', pendingTruckNetId))
                end
                if pendingTrailerNetId then
                    warn(string.format('Trailer network ID %s did not stream in within 10 minutes.', pendingTrailerNetId))
                end
                lib.print.debug('[OUT]', func_name, '-timedOutTruckNetId=', pendingTruckNetId, '-timedOutTrailerNetId=', pendingTrailerNetId)
                return
            end

            Wait(10000)
        end
    end)

    lib.print.debug('[OUT]', func_name, '-started=', true)
end

function FinishJobFromBoss()
    local func_name = debug.getinfo(1, 'n').name
    lib.print.debug('[IN]', func_name, '-')

    local truck = jobVehicles.truckNetId and NetworkGetEntityFromNetworkId(jobVehicles.truckNetId)
    if not truck or truck == 0 or not DoesEntityExist(truck) then
        lib.notify({
            title = 'Trucking job',
            description = 'Your job truck is not in range. Move closer and try again.',
            type = 'error'
        })
        lib.print.debug('[OUT]', func_name, '-truckAvailable=', false)
        return
    end

    jobVehicles.truck = truck
    ReturnDeliveryVehicle(truck, true)

    lib.print.debug('[OUT]', func_name, '-')
end

RegisterNetEvent('mad_truckingjob:client:registerVehicleTargets', function(contractId, truckNetId, trailerNetId)
    local func_name = 'mad_truckingjob:client:registerVehicleTargets'
    lib.print.debug('[IN]', func_name, '-contractId=', contractId, '-truckNetId=', truckNetId, '-trailerNetId=', trailerNetId)

    if not contractId then
        error('Received invalid contract ID', 1)
    end
    if not truckNetId and not jobVehicles.truckNetId then
        error('Received invalid truck net ID', 1)
    end

    local activeContractId = GetContract().id
    if activeContractId and activeContractId ~= contractId then
        warn(string.format('Ignoring vehicle registration for inactive contract %s.', contractId))
        return
    end

    if truckNetId then
        jobVehicles.truckNetId = truckNetId
    end

    if trailerNetId then
        jobVehicles.trailerNetId = trailerNetId
    else
        jobVehicles.trailer = nil
        jobVehicles.trailerNetId = nil
    end

    registerVehicleTargetsWhenStreamed(contractId, truckNetId, trailerNetId)

    lib.print.debug('[OUT]', func_name, '-')
end)

RegisterNetEvent('mad_truckingjob:client:toggleSpawnAreaDebug', function(coords, size)
    local func_name = 'mad_truckingjob:client:toggleSpawnAreaDebug'
    lib.print.debug('[IN]', func_name, '-coords=', coords, '-size=', size)

    local spawnArea = lib.zones.box({
                coords = vec3(coords.x, coords.y, coords.z),
                size = size,
                rotation = coords.w})
    spawnArea:setDebug(true)
    spawnAreaDebugZones[#spawnAreaDebugZones + 1] = spawnArea

    lib.print.debug('[OUT]', func_name, '-spawnArea=', spawnArea)
end)


AddEventHandler('onResourceStop', function(resource)
    local func_name = 'onResourceStop'
    lib.print.debug('[IN]', func_name, '-resource=', resource)

    if resource ~= GetCurrentResourceName() then
        return
    end

    for _, zone in ipairs(spawnAreaDebugZones) do
        if zone then
            zone:setDebug(false)
            zone:remove()
        end
    end
    spawnAreaDebugZones = {}

    lib.print.debug('[OUT]', func_name, '-')
end)