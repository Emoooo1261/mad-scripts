local contract = {
    id = nil,
    destination = nil
}


function GetContract()
    local func_name = debug.getinfo(1, 'n').name
    lib.print.debug('[IN]', func_name, '-')

    lib.print.debug('[OUT]', func_name, '-contractId=', contract.id)
    return contract
end

function StartJob(contractTitle, startBossId)
    local func_name = debug.getinfo(1, 'n').name
    lib.print.debug('[IN]', func_name, '-contractTitle=', contractTitle)

    local isFirstDelivery = true
    local successSpawningVehicles, destination, contractId, destinationBossId, errorMessage = lib.callback.await('mad_truckingjob:server:startNewDelivery', false, nil, contractTitle, startBossId, isFirstDelivery)

    if successSpawningVehicles == nil then
        error("Server returned invalid parameters when trying to create a job contract!", 1)
    elseif successSpawningVehicles == false then
        lib.notify({
            title = 'Trucking job',
            description = errorMessage or 'Couldn\'t spawn job vehicle. Is spawn area occupied?',
            type = 'error'
        })
        warn(string.format('%s - Couldn\'t spawn job vehicle. Maybe spawn area is occupied.', func_name))
        lib.print.debug('[OUT]', func_name, '-successSpawningVehicles=', successSpawningVehicles)
        return nil
    end

    if not contractId or not destination or not destinationBossId then
        error("Server returned invalid parameters when trying to create a job contract!", 1)
    end

    contract.id = contractId
    contract.destination = destination

    CreateDropOffBlip(destination)

    lib.print.debug('[OUT]', func_name, '-contractId=', contractId, '-destinationBossId=', destinationBossId)
    return contractId, destinationBossId
end

function ClearJobContract()
    local func_name = debug.getinfo(1, 'n').name
    lib.print.debug('[IN]', func_name, '-')

    ClearJobVehicles()
    ClearBlips()

    contract.id = nil
    contract.destination = nil
    SetTrailerDelivered(true)
    ClearCurrentJob()

    lib.print.debug('[OUT]', func_name, '-')
end

function CancelJobContract()
    local func_name = debug.getinfo(1, 'n').name
    lib.print.debug('[IN]', func_name, '-')

    if not contract.id then
        error('Contract ID not found!', 1)
    end

    local cancelled, errorMessage = lib.callback.await('mad_truckingjob:server:cancelJobContract', false, contract.id)
    if not cancelled then
        lib.notify({
            title = 'Trucking job',
            description = errorMessage or 'Could not cancel the active job.',
            type = 'error'
        })
        return false
    end

    ClearJobContract()

    lib.notify({
        title = 'Trucking job',
        description = 'The active job was cancelled.',
        type = 'success'
    })

    lib.print.debug('[OUT]', func_name, '-')
    return true
end

function StartNewDelivery(contractTitle, startBossId)
    local func_name = debug.getinfo(1, 'n').name
    lib.print.debug('[IN]', func_name, '-')

    local isFirstDelivery = false
    local successSpawningVehicle, destination, _, destinationBossId, errorMessage = lib.callback.await(
        'mad_truckingjob:server:startNewDelivery',
        false,
        contract.id,
        contractTitle,
        startBossId,
        isFirstDelivery
    )

    if successSpawningVehicle == nil then
        error("Server returned invalid parameters when trying to create a job contract!", 1)
    elseif successSpawningVehicle == false then
        lib.notify({
            title = 'Trucking job',
            description = errorMessage or 'Couldn\'t spawn job vehicle. Is spawn area occupied?',
            type = 'error'
        })
        warn(string.format('%s - Couldn\'t spawn job vehicle. Maybe spawn area is occupied.', func_name))
        return false
    end

    contract.destination = destination
    CreateDropOffBlip(destination)

    lib.print.debug('[OUT]', func_name, '-')
    return true, destinationBossId
end

RegisterNetEvent('mad_truckingjob:client:jobExpired', function(contractId)
    local func_name = 'mad_truckingjob:client:jobExpired'
    lib.print.debug('[IN]', func_name, '-contractId=', contractId)

    if not contractId then
        error('Received invalid contractId', 1)
    end

    ClearJobContract()

    lib.notify({
            title = 'Trucking job',
            description = 'Contract expired! You failed to deliver the cargo on time.',
            type = 'error'
        })


    lib.print.debug('[OUT]', func_name, '-')
end)

--- Restore the active job on resource restart or player reload
local isRestoringActiveJob = false
local function restoreActiveJob()
    local func_name = debug.getinfo(1, 'n').name
    lib.print.debug('[IN]', func_name, '-contractId=', contract.id)

    if isRestoringActiveJob or contract.id then
        lib.print.debug('[OUT]', func_name, '-skipped=', 'restore already in progress or job already loaded')
        return
    end
    if not QBX or not QBX.PlayerData or not QBX.PlayerData.citizenid then
        lib.print.debug('[OUT]', func_name, '-skipped=', 'player data not loaded')
        return
    end

    isRestoringActiveJob = true
    local success, savedJob = pcall(function()
        return lib.callback.await('mad_truckingjob:server:getActiveJob', false)
    end)
    isRestoringActiveJob = false

    if not success then
        error(savedJob, 0)
    end
    if not savedJob then
        return
    end
    if not savedJob.id or not savedJob.contractTitle or not savedJob.destination
        or not savedJob.destinationBossId or not savedJob.truckNetId or not savedJob.truckCoords then
        error('Server returned invalid saved trucking job data', 1)
    end

    contract.id = savedJob.id
    contract.destination = vec3(
        savedJob.destination.x,
        savedJob.destination.y,
        savedJob.destination.z
    )
    RestoreCurrentJob(savedJob.contractTitle, savedJob.destinationBossId, not savedJob.trailerNetId)
    CreateDropOffBlip(contract.destination)
    CreateTruckBlip(nil, savedJob.truckCoords)
    if savedJob.trailerNetId then
        if not savedJob.trailerCoords then
            error('Server returned invalid saved trucking trailer coordinates', 1)
        end
        CreateTrailerBlip(nil, savedJob.trailerCoords)
    end
    TriggerEvent(
        'mad_truckingjob:client:registerVehicleTargets',
        savedJob.id,
        savedJob.truckNetId,
        savedJob.trailerNetId
    )

    lib.print.debug('[OUT]', func_name, '-contractId=', contract.id)
end

AddEventHandler('onClientResourceStart', function(resource)
    local func_name = 'onClientResourceStart'
    lib.print.debug('[IN]', func_name, '-resource=', resource)

    if resource ~= GetCurrentResourceName() then
        lib.print.debug('[OUT]', func_name, '-ignored=', resource)
        return
    end

    restoreActiveJob()

    lib.print.debug('[OUT]', func_name, '-')
end)

AddEventHandler('QBCore:Client:OnPlayerLoaded', restoreActiveJob)

AddEventHandler('onResourceStop', function(resource)
    local func_name = 'onResourceStop'
    lib.print.debug('[IN]', func_name, '-resource=', resource)

    if resource ~= GetCurrentResourceName() then
        return
    end

    ClearJobContract()
    lib.print.debug('[OUT]', func_name, '-')
end)

