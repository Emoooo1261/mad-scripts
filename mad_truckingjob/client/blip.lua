local bossBlips = {}
local destBlip = nil
local truckBlip = nil
local trailerBlip = nil
local truckBlipEntity = nil
local trailerBlipEntity = nil
local truckBlipCoords = nil
local trailerBlipCoords = nil
local isVehicleBlipThreadRunning = false

local function getStreamedVehicle(entity, netId)
    if netId then
        local networkEntity = NetworkGetEntityFromNetworkId(netId)
        if networkEntity ~= 0 and DoesEntityExist(networkEntity) then
            return networkEntity
        end
    end

    if entity and DoesEntityExist(entity)
        and (not netId or NetworkGetNetworkIdFromEntity(entity) == netId) then
        return entity
    end
end

local function createVehicleBlip(entity, coords, sprite, name)
    local blip
    if entity then
        blip = AddBlipForEntity(entity)
    else
        blip = AddBlipForCoord(coords.x, coords.y, coords.z)
    end

    SetBlipSprite(blip, sprite)
    SetBlipColour(blip, 30)
    SetBlipScale(blip, 0.6)

    BeginTextCommandSetBlipName('STRING')
    AddTextComponentString(name)
    EndTextCommandSetBlipName(blip)

    return blip
end

local function refreshVehicleBlip(blip, entity, lastKnownCoords, netId, sprite, name)
    local streamedEntity = getStreamedVehicle(entity, netId)
    if streamedEntity then
        lastKnownCoords = GetEntityCoords(streamedEntity)
        if streamedEntity ~= entity or not DoesBlipExist(blip) then
            if DoesBlipExist(blip) then
                RemoveBlip(blip)
            end
            blip = createVehicleBlip(streamedEntity, lastKnownCoords, sprite, name)
        end
        return blip, streamedEntity, lastKnownCoords, streamedEntity
    end

    if entity or not DoesBlipExist(blip) then
        if DoesBlipExist(blip) then
            RemoveBlip(blip)
        end
        blip = createVehicleBlip(nil, lastKnownCoords, sprite, name)
    end

    return blip, nil, lastKnownCoords, nil
end

local function startVehicleBlipThread()
    if isVehicleBlipThreadRunning then
        return
    end

    isVehicleBlipThreadRunning = true

    CreateThread(function()
        while truckBlip or trailerBlip do
            local jobVehicles = GetJobVehicles()

            if truckBlip then
                local truck
                truckBlip, truckBlipEntity, truckBlipCoords, truck =
                    refreshVehicleBlip(
                        truckBlip,
                        truckBlipEntity,
                        truckBlipCoords,
                        jobVehicles.truckNetId,
                        477,
                        'Job Truck'
                    )

                local shouldHide = truck and GetPedInVehicleSeat(truck, -1) == PlayerPedId()
                SetBlipDisplay(truckBlip, shouldHide and 0 or 2)
            end

            if trailerBlip then
                trailerBlip, trailerBlipEntity, trailerBlipCoords =
                    refreshVehicleBlip(
                        trailerBlip,
                        trailerBlipEntity,
                        trailerBlipCoords,
                        jobVehicles.trailerNetId,
                        479,
                        'Job Trailer'
                    )
            end

            Wait(2000)
        end

        isVehicleBlipThreadRunning = false
    end)
end

function CreateDropOffBlip(destination)
    local func_name = debug.getinfo(1, 'n').name
    lib.print.debug('[IN]', func_name, '-destination=', destination)

    if destBlip then
        RemoveBlip(destBlip)
    end

    destBlip = AddBlipForCoord(
        destination.x,
        destination.y,
        destination.z
    )

    SetBlipSprite(destBlip, 478)
    SetBlipColour(destBlip, 5)
    SetBlipScale(destBlip, 0.8)
    SetBlipRoute(destBlip, true)
    SetBlipRouteColour(destBlip, 5)

    BeginTextCommandSetBlipName('STRING')
    AddTextComponentString("Cargo drop off")
    EndTextCommandSetBlipName(destBlip)

    lib.print.debug('[OUT]', func_name, '-')
end

function CreateBossBlip(coords)
    local func_name = debug.getinfo(1, 'n').name
    lib.print.debug('[IN]', func_name, '-')

    local newBossBlip = AddBlipForCoord(
        coords.x,
        coords.y,
        coords.z
    )

    SetBlipSprite(newBossBlip, 477)
    SetBlipColour(newBossBlip, 5)
    SetBlipScale(newBossBlip, 0.8)
    SetBlipAsShortRange(newBossBlip, true)

    BeginTextCommandSetBlipName('STRING')
    AddTextComponentString("Trucking job")
    EndTextCommandSetBlipName(newBossBlip)

    bossBlips[#bossBlips + 1] = newBossBlip

    lib.print.debug('[OUT]', func_name, '-')
end

function CreateTruckBlip(truck, coords)
    local func_name = debug.getinfo(1, 'n').name
    lib.print.debug('[IN]', func_name, '-truck=', truck, '-coords=', coords)

    if truckBlip then
        RemoveBlip(truckBlip)
    end

    truckBlipCoords = coords or GetEntityCoords(truck)
    truckBlipEntity = truck
    truckBlip = createVehicleBlip(truck, truckBlipCoords, 477, 'Job Truck')

    startVehicleBlipThread()

    lib.print.debug('[OUT]', func_name, '-blip=', truckBlip)
end

function CreateTrailerBlip(trailer, coords)
    local func_name = debug.getinfo(1, 'n').name
    lib.print.debug('[IN]', func_name, '-trailer=', trailer, '-coords=', coords)

    if trailerBlip then
        RemoveBlip(trailerBlip)
    end

    trailerBlipCoords = coords or GetEntityCoords(trailer)
    trailerBlipEntity = trailer
    trailerBlip = createVehicleBlip(trailer, trailerBlipCoords, 479, 'Job Trailer')

    startVehicleBlipThread()

    lib.print.debug('[OUT]', func_name, '-blip=', trailerBlip)
end

function RemoveTrailerBlip()
    local func_name = debug.getinfo(1, 'n').name
    lib.print.debug('[IN]', func_name, '-')

    if trailerBlip then
        RemoveBlip(trailerBlip)
    end
    trailerBlip = nil
    trailerBlipEntity = nil
    trailerBlipCoords = nil

    lib.print.debug('[OUT]', func_name, '-')
end

function ClearBlips()
    local func_name = debug.getinfo(1, 'n').name
    lib.print.debug('[IN]', func_name, '-')

    RemoveTrailerBlip()

    if destBlip then
        RemoveBlip(destBlip)
    end
    if truckBlip then
        RemoveBlip(truckBlip)
    end

    destBlip = nil
    truckBlip = nil
    truckBlipEntity = nil
    truckBlipCoords = nil

    lib.print.debug('[OUT]', func_name, '-')
end


AddEventHandler('onResourceStop', function(resource)
    local func_name = 'onResourceStop'
    lib.print.debug('[IN]', func_name, '-resource=', resource)

    if resource ~= GetCurrentResourceName() then
        return
    end

    for _, bossBlip in ipairs(bossBlips) do
        if bossBlip then
            RemoveBlip(bossBlip)
        end
    end
    bossBlips = {}

    ClearBlips()

    isVehicleBlipThreadRunning = false

    lib.print.debug('[OUT]', func_name, '-')
end)