local configServer = require 'config.server'
local activeContracts = {}
local isActiveContractCacheLoaded = false
local isExpirationThreadRunning = false
local START_CONTRACT_TIMEOUT_S = 45 * 60  -- 45mins
local ADD_CONTRACT_TIMEOUT_S = 20 * 60  -- 20mins
local DELIVERY_REWARD_BONUS_RATE = 0.05

-- -- Use this function to get spawn coordinates for a truck based on trailer vec4
-- local function truckSpawnInFrontOfTrailer()
--     local distance = 12

--     local configShared = require 'config.shared'
--     for _, trailerSpawnCoords in ipairs(configShared.bossPeds[3].trailerSpawnCoords) do
--         local heading = math.rad(trailerSpawnCoords.w)
--         local forwardX = -math.sin(heading)
--         local forwardY = math.cos(heading)

--         print('TRUCK COORDS:', vec4(
--             trailerSpawnCoords.x + forwardX * distance,
--             trailerSpawnCoords.y + forwardY * distance,
--             trailerSpawnCoords.z,
--             trailerSpawnCoords.w
--         ))
--     end
-- end
-- truckSpawnInFrontOfTrailer()

function GetActiveContractForCitizenId(citizenId)
    local func_name = debug.getinfo(1, 'n').name
    lib.print.debug('[IN]', func_name, '-citizenId=', citizenId)

    if not activeContracts then
        error('No active contracts available!', 1)
    end
    if not activeContracts[citizenId] then
        error(string.format('Couldn\'t find active contract for citizen id %d.', citizenId), 1)
    end

    lib.print.debug('[OUT]', func_name, '-activeContract=', activeContracts[citizenId])
    return activeContracts[citizenId]
end


local function getDeliveryDestination(contract)
    local func_name = debug.getinfo(1, 'n').name
    lib.print.debug('[IN]', func_name, '-contractTitle=', contract.title)

    local deliveryOptions = contract.deliveries
    local deliveryDestination = deliveryOptions[math.random(#deliveryOptions)]

    if not deliveryDestination then
        error('Failed to set delivery destination!', 1)
    end

    lib.print.debug('[OUT]', func_name, '-deliveryDestination=', deliveryDestination)
    return deliveryDestination
end

local function payPlayerForJob(citizenId, contractId, paymentReason, rewardOverride)
    local func_name = debug.getinfo(1, 'n').name
    lib.print.debug('[IN]', func_name, '-citizenId=', citizenId, '-contractId=', contractId)

    local reward = rewardOverride
    if reward == nil then
        reward = activeContracts[citizenId].reward
    end
    if not reward or reward <= 0 then
        error(string.format('Invalid reward for contract %s', contractId), 1)
    end

    local paid = exports.qbx_core:AddMoney(
        citizenId,
        'bank',
        reward,
        paymentReason or 'trucking-job-completed'
    )
    if not paid then
        error(string.format('Failed to pay player %s for contract %s', citizenId, contractId), 1)
    end

    lib.print.debug('Payout', reward, 'paid to citizenId=', citizenId)
    lib.print.debug('[OUT]', func_name, '-reward=', reward)
    return reward
end

local function expireActiveContract(citizenId, contractId)
    local func_name = debug.getinfo(1, 'n').name
    lib.print.debug('[IN]', func_name, '-citizenId', citizenId, '-contractId=', contractId)

    if activeContracts[citizenId].id ~= contractId then
        error(string.format('%s - Invalid contract id for citizen id= %s.', contractId, citizenId), 1)
    end

    local secondsToExpire = math.max(0, activeContracts[citizenId].expiresAt - os.time())
    local expirationReward = 0
    if activeContracts[citizenId].deliveriesDone > 0 then
        expirationReward = math.floor(activeContracts[citizenId].reward * 0.5)
        if expirationReward > 0 then
            payPlayerForJob(citizenId, contractId, 'trucking-job-expired', expirationReward)

            -- In case changing the status below fails, this removes the contract so it is not kept in the expiration loop.
            activeContracts[citizenId] = nil
        end
    end

    SetExistingContractToCancelledInSQL(citizenId, contractId, secondsToExpire, expirationReward)
    activeContracts[citizenId] = nil

    -- Need to update source because player might have reconnected and not have the original server id.
    -- Or player can be offline.
    local player = exports.qbx_core:GetPlayerByCitizenId(citizenId)
    local playerSource = player and player.PlayerData.source

    if playerSource then
        TriggerClientEvent('mad_truckingjob:client:jobExpired', playerSource, contractId)
    end

    local activeVehicles = GetActiveJobVehiclesForCitizenId(citizenId)
    if activeVehicles then
        for _, vehicleEntity in pairs(activeVehicles) do
            DespawnVehicle(playerSource, citizenId, vehicleEntity, false, contractId)
        end
    end

    lib.print.debug('[OUT]', func_name, '-')
end

local function startExpirationThread()
    local func_name = debug.getinfo(1, 'n').name
    lib.print.debug('[IN]', func_name, '-')

    if isExpirationThreadRunning then
        lib.print.debug('[-]', func_name, 'Expiration thread already running.')
        return
    end

    isExpirationThreadRunning = true

    CreateThread(function()
        lib.print.debug('[-]', func_name, 'Expiration thread started.')
        while next(activeContracts) do
            local now = os.time()

            for citizenId, contract in pairs(activeContracts) do
                if now >= contract.expiresAt then
                    local succeeded, err = xpcall(function()
                        expireActiveContract(citizenId, contract.id)
                    end, debug.traceback)

                    if not succeeded then
                        warn(string.format(
                            'Failed to expire contract %s for citizen %s: %s',
                            tostring(contract.id),
                            citizenId,
                            tostring(err)
                        ))
                    end
                end
            end

            Wait(60 * 1000) -- 1 minute 
        end

        lib.print.debug('[-]', func_name, 'Expiration thread stopped.')
        isExpirationThreadRunning = false
    end)

    lib.print.debug('[OUT]', func_name, '-')
end

local function isVehicleBroken(vehicle, isTrailer)
    local func_name = debug.getinfo(1, 'n').name
    lib.print.debug('[IN]', func_name, '-vehicle=', vehicle, 'isTrailer=', isTrailer)

    local isBroken = false
    if isTrailer then
        -- This is the only thing that works for trailers and it doesn't work for trucks idk
        print("GetEntityHealth(vehicle)", GetEntityHealth(vehicle))
        isBroken = GetEntityHealth(vehicle) <= 300
    else
        print("GetVehicleEngineHealth(vehicle)", GetVehicleEngineHealth(vehicle))
        print("GetVehicleBodyHealth(vehicle)", GetVehicleBodyHealth(vehicle))
        isBroken = GetVehicleEngineHealth(vehicle) <= 300.0
            or GetVehicleBodyHealth(vehicle) <= 300.0
    end

    lib.print.debug('[OUT]', func_name, '-isBroken=', isBroken)
    return isBroken
end


-- Job update callbacks --

lib.callback.register('mad_truckingjob:server:startNewDelivery', function(source, contractId, contractTitle, startBossId, isFirstDelivery)
    local func_name = 'mad_truckingjob:server:startNewDelivery'
    lib.print.debug('[IN]', func_name, '-source=', source, '-contractId=', contractId, '-contractTitle=', contractTitle, '-isFirstDelivery=', isFirstDelivery)

    if not source or type(isFirstDelivery) ~= 'boolean' then
        error('Invalid input parameters!', 1)
    end

    local startBoss = GetBossDataById(startBossId)
    if not startBoss then
        error(string.format('Invalid start boss ID %s', tostring(startBossId)), 1)
    end

    local playerPed = GetPlayerPed(source)
    if not DoesEntityExist(playerPed) then
        warn(string.format('%s - Could not verify player proximity to start boss.', func_name))
        return false, nil, nil, nil, 'Could not verify your location. Please try again.'
    end

    local startBossCoords = vec3(startBoss.coords.x, startBoss.coords.y, startBoss.coords.z)
    -- The validation checks the distance by comparing the coords of the ped with the coords of the player.
    -- This is different than the entity interaction distance. That's why a small tolerance is required,
    -- otherwise validation may fail even when player is able to interact with the ped.
    local distanceTolerance = 2.0
    local maxDistance = startBoss.targetDistance + distanceTolerance
    local distanceToBoss = #(GetEntityCoords(playerPed) - startBossCoords)
    if distanceToBoss > maxDistance then
        local distanceFromBoss = distanceToBoss - maxDistance
        warn(string.format('%s - Player is too far (%s meters) from start boss %s.', func_name, distanceFromBoss, startBossId))
        return false, nil, nil, nil, 'You must be near the selected trucking boss to start a delivery.'
    end

    local contract, contractBoss = GetContractData(contractTitle)
    if not contract then
        error(string.format('Couldn\'t find correct contract with title %s', contractTitle), 1)
    end
    if contractBoss.id == startBossId then
        error(string.format('Start boss ID %s cannot be the same boss as contract "%s"', tostring(startBossId), contractTitle), 1)
    end

    local citizenId = GetCitizenIdFromSource(source)

    if isFirstDelivery then
        if activeContracts[citizenId] then
            error(string.format('Player with citizenId= %s already has an active trucking job!', citizenId), 1)
        end
    else
        if not contractId then
            error('Invalid contract ID!', 1)
        end
        if not activeContracts[citizenId] or activeContracts[citizenId].id ~= contractId then
            error(string.format('Player with citizenId= %s doesn\'t have an active delivery job!', citizenId), 1)
        end

        local activeVehicles = GetActiveJobVehiclesForCitizenId(citizenId)
        if activeContracts[citizenId].currentDeliveryReward ~= 0
            or (activeVehicles and activeVehicles.trailer) then
            return false, nil, nil, nil, 'Return your current trailer before starting another delivery.'
        end
        if not activeVehicles or not activeVehicles.truck or not DoesEntityExist(activeVehicles.truck) then
            return false, nil, nil, nil, 'Your job truck is unavailable.'
        end
    end

    local truck = nil
    local trailer = nil
    local truckSpawnCoords = nil
    local trailerSpawnCoords = nil
    local isSpawnAreaEmpty = false
    if isFirstDelivery then
        -- Spawning vehicles can fail because there another vehicle obstructing the spawn.
        -- This is not an error, but client needs to retry.
        isSpawnAreaEmpty, truck, trailer, truckSpawnCoords, trailerSpawnCoords = SpawnBothTruckAndTrailer(startBoss)
        if not isSpawnAreaEmpty then
            warn(string.format('%s - No matching unoccupied truck/trailer spawn pair.', func_name))
            return false, nil, nil, nil, nil
        end

    else
        local trailerModel = configServer.vehicles.trailers[math.random(#configServer.vehicles.trailers)]
        isSpawnAreaEmpty, trailer, trailerSpawnCoords = SpawnVehicle(
            trailerModel,
            configServer.vehicles.trailerType,
            startBoss.trailerSpawnCoords
        )
        if not isSpawnAreaEmpty then
            warn(string.format('%s - Trailer spawn area is occupied.', func_name))
            return false, nil, nil, nil, nil
        end
    end

    local destination = getDeliveryDestination(contract)
    local reward = CalculatePayReward(trailerSpawnCoords, destination)

    local newContractId = nil
    if isFirstDelivery then
        newContractId = AddContractToSQL(
            source,
            citizenId,
            contractTitle,
            trailerSpawnCoords,
            destination,
            truckSpawnCoords,
            trailerSpawnCoords,
            reward,
            START_CONTRACT_TIMEOUT_S
        )

        activeContracts[citizenId] = {id = newContractId,
                                      contractTitle = contractTitle,
                                      currDestination = destination,
                                      reward = reward,
                                      currentDeliveryReward = reward,
                                      deliveriesDone = 0,
                                      expiresAt = (os.time() + START_CONTRACT_TIMEOUT_S)}
        SetActiveJobVehiclesForCitizenId(citizenId, truck, trailer, newContractId)
        startExpirationThread()
    else
        activeContracts[citizenId].contractTitle = contractTitle
        activeContracts[citizenId].currDestination = destination
        activeContracts[citizenId].reward = activeContracts[citizenId].reward + reward
        activeContracts[citizenId].currentDeliveryReward = reward
        activeContracts[citizenId].expiresAt = activeContracts[citizenId].expiresAt + ADD_CONTRACT_TIMEOUT_S  -- add X minutes to expiration timer
        SetActiveJobVehiclesForCitizenId(citizenId, truck, trailer, activeContracts[citizenId].id)
        local currTruckCoords, currTrailerCoords = GetActiveVehiclesCoordsForCitizenId(citizenId)
        local secondsToExpire = math.max(0, activeContracts[citizenId].expiresAt - os.time())

        UpdateExistingContractInSQL(activeContracts[citizenId].id,
                                    activeContracts[citizenId].contractTitle,
                                    activeContracts[citizenId].currDestination,
                                    currTruckCoords,
                                    currTrailerCoords,
                                    activeContracts[citizenId].reward,
                                    secondsToExpire,
                                    activeContracts[citizenId].currentDeliveryReward,
                                    activeContracts[citizenId].deliveriesDone)
    end

    RegisterVehiclesForClient(source, citizenId, truck, trailer, activeContracts[citizenId].id)

    lib.print.debug('[OUT]', func_name, '-successRegisteringVehicle=', true, '-destination=', destination, '-newContractId=', newContractId, '-destinationBossId=', contractBoss.id)
    return true, destination, newContractId, contractBoss.id, nil
end)

lib.callback.register('mad_truckingjob:server:completeJobContract', function(source, contractId, vehicleNetId, isTrailer, completeFromBoss)
    local func_name = 'mad_truckingjob:server:completeJobContract'
    lib.print.debug('[IN]', func_name, '-source=', source, '-contractId=', contractId, '-vehicleNetId=', vehicleNetId, '-isTrailer=', isTrailer, '-completeFromBoss=', completeFromBoss)

    if not source or not contractId or not vehicleNetId or type(isTrailer) ~= 'boolean' or type(completeFromBoss) ~= 'boolean' then
        error('Invalid input parameters!', 1)
    end

    local citizenId = GetCitizenIdFromSource(source)

    if not activeContracts[citizenId] or activeContracts[citizenId].id ~= contractId then
        error(string.format('Tried to complete contract %d for citizenId=%d that was not active!', contractId, citizenId))
    end

    local vehicle, errorMsg = ValidateVehicleReturnForCitizen(
        source,
        citizenId,
        vehicleNetId,
        isTrailer,
        activeContracts[citizenId].currDestination,
        completeFromBoss)

    if errorMsg then
        return errorMsg
    end

    local secondsToExpire = math.max(0, activeContracts[citizenId].expiresAt - os.time())
    if isTrailer then
        local currentDeliveryReward = activeContracts[citizenId].currentDeliveryReward
        if currentDeliveryReward == nil then
            error(string.format('Current delivery reward is missing for contract %s', contractId), 1)
        end

        -- If trailer is broken the reward for the current delivery is halved
        if isVehicleBroken(vehicle, true) then
            activeContracts[citizenId].reward = math.floor(activeContracts[citizenId].reward - (currentDeliveryReward * 0.5))
        end
        activeContracts[citizenId].deliveriesDone = activeContracts[citizenId].deliveriesDone + 1
        activeContracts[citizenId].currentDeliveryReward = 0

        SetActiveJobVehiclesForCitizenId(citizenId, nil, nil, contractId)
        local currTruckCoords, currTrailerCoords = GetActiveVehiclesCoordsForCitizenId(citizenId)
        UpdateExistingContractInSQL(contractId,
                                    activeContracts[citizenId].contractTitle,
                                    activeContracts[citizenId].currDestination,
                                    currTruckCoords,
                                    currTrailerCoords,
                                    activeContracts[citizenId].reward,
                                    secondsToExpire,
                                    activeContracts[citizenId].currentDeliveryReward,
                                    activeContracts[citizenId].deliveriesDone)
    else
        -- If truck is broken the reward for the whole job is halved
        if isVehicleBroken(vehicle, false) then
            activeContracts[citizenId].reward = math.floor(activeContracts[citizenId].reward * 0.5)
        end
        local finalReward = math.floor(
            activeContracts[citizenId].reward * (1 + DELIVERY_REWARD_BONUS_RATE * activeContracts[citizenId].deliveriesDone)
        )
        payPlayerForJob(citizenId, contractId, nil, finalReward)
        SetExistingContractToCompletedInSQL(
            citizenId,
            contractId,
            secondsToExpire,
            finalReward
        )

        activeContracts[citizenId] = nil
    end

    if vehicle == 0 or not DoesEntityExist(vehicle) then
        warn(string.format('Couldn\'t get vehicle entity from net ID = %s', vehicleNetId))
    else
        DespawnVehicle(source, citizenId, vehicle, true, contractId)
    end

    lib.print.debug('[OUT]', func_name, '-')
end)


lib.callback.register('mad_truckingjob:server:cancelJobContract', function(source, contractId)
    local func_name = 'mad_truckingjob:server:cancelJobContract'
    lib.print.debug('[IN]', func_name, '-contractId=', contractId)

    if not source or not contractId then
        error('Invalid input parameters!', 1)
    end

    local citizenId = GetCitizenIdFromSource(source)

    if not activeContracts[citizenId] or activeContracts[citizenId].id ~= contractId then
        error(string.format('No active contract %s for citizen id %s', contractId, citizenId))
    end

    local isNearBoss, locationError = IsPlayerNearAnyBoss(source)
    if not isNearBoss then
        return false, locationError
    end

    local secondsToExpire = math.max(0, activeContracts[citizenId].expiresAt - os.time())
    local cancellationReward = 0
    if activeContracts[citizenId].deliveriesDone > 0 then
        cancellationReward = math.floor(activeContracts[citizenId].reward * 0.5)
        if cancellationReward > 0 then
            payPlayerForJob(citizenId, contractId, 'trucking-job-cancelled', cancellationReward)
        end
    end
    SetExistingContractToCancelledInSQL(citizenId, contractId, secondsToExpire, cancellationReward)

    local vehicles = GetActiveJobVehiclesForCitizenId(citizenId)
    if vehicles then
        for _, vehicle in pairs(vehicles) do
            if vehicle and vehicle ~= 0 and DoesEntityExist(vehicle) then
                -- When canceling the job the vehicles will be despawned only if they are close by the player.
                DespawnVehicle(source, citizenId, vehicle, true, contractId)
            end
        end
    end

    activeContracts[citizenId] = nil

    lib.print.debug('[OUT]', func_name, '-')
    return true
end)


-- Start, stop, restart handling --

lib.callback.register('mad_truckingjob:server:getActiveJob', function(source)
    local func_name = 'mad_truckingjob:server:getActiveJob'
    lib.print.debug('[IN]', func_name, '-source=', source)

    local attempts = 0
    while not isActiveContractCacheLoaded and attempts < 10 do
        Wait(1000)
        attempts = attempts + 1
    end
    if not isActiveContractCacheLoaded then
        warn('Cannot restore trucking job: active contracts have not loaded from SQL yet.')
        return nil
    end

    local citizenId = GetCitizenIdFromSource(source)
    local contract = activeContracts[citizenId]
    if not contract then
        return nil
    end

    local vehicles = GetActiveJobVehiclesForCitizenId(citizenId)
    if not vehicles or not vehicles.truck or not DoesEntityExist(vehicles.truck) then
        warn(string.format('Cannot restore contract %s: saved truck is unavailable.', contract.id))
        return nil
    end

    local _, destinationBoss = GetContractData(contract.contractTitle)
    if not destinationBoss then
        error(string.format('Could not find destination boss for contract %s', contract.contractTitle), 1)
    end

    local destination = contract.currDestination
    if vehicles.trailer and not DoesEntityExist(vehicles.trailer) then
        warn(string.format('Cannot restore contract %s: saved trailer is unavailable.', contract.id))
        return nil
    end

    local truckNetId = NetworkGetNetworkIdFromEntity(vehicles.truck)
    if not truckNetId or truckNetId <= 0 then
        warn(string.format('Cannot restore contract %s: truck network ID is invalid.', contract.id))
        return nil
    end

    local trailerNetId
    if vehicles.trailer then
        trailerNetId = NetworkGetNetworkIdFromEntity(vehicles.trailer)
        if not trailerNetId or trailerNetId <= 0 then
            warn(string.format('Cannot restore contract %s: trailer network ID is invalid.', contract.id))
            return nil
        end
    end

    local truckCoords, trailerCoords = GetActiveVehiclesCoordsForCitizenId(citizenId)
    exports.qbx_vehiclekeys:GiveKeys(source, vehicles.truck)

    local savedJob = {
        id = contract.id,
        contractTitle = contract.contractTitle,
        destination = destination,
        destinationBossId = destinationBoss.id,
        truckCoords = truckCoords,
        trailerCoords = trailerCoords,
        truckNetId = truckNetId,
        trailerNetId = trailerNetId
    }

    lib.print.debug('[OUT]', func_name, '-contractId=', contract.id, '-truckNetId=', truckNetId, '-trailerNetId=', trailerNetId)
    return savedJob
end)

local function restoreActiveContractsFromCache()
    local func_name = debug.getinfo(1, 'n').name
    lib.print.debug('[IN]', func_name, '-')

    local contracts = GetActiveContractsFromSQL()
    lib.print.debug('[IN]', func_name, '-activeContractCount=', #contracts)
    local restoredCount = 0

    for _, contract in ipairs(contracts) do
        lib.print.debug(
            '[ACTIVE CONTRACT FROM SQL]',
            '-id=', contract.id,
            '-citizenid=', contract.citizenid,
            '-created_at=', contract.created_at
        )

        local citizenId = contract.citizenid
        local contractTitle = contract.contract_title
        local secondsToExpire = tonumber(contract.seconds_to_expire)
        local reward = tonumber(contract.reward)
        local destination = DecodeSavedVec4(contract.dest_coords)
        local truckCoords = DecodeSavedVec4(contract.truck_vec4)
        local trailerCoords = DecodeSavedVec4(contract.trailer_vec4)

        if not citizenId or not contract.id or not contractTitle or not secondsToExpire or not reward
            or not destination or not truckCoords
            or (contract.trailer_vec4 ~= nil and contract.trailer_vec4 ~= 'null' and not trailerCoords) then
            warn(string.format('Skipping restore for active contract %s: saved contract or vehicle data is invalid.', tostring(contract.id)))
        elseif not GetContractData(contractTitle) then
            warn(string.format('Skipping restore for contract %s: configured contract "%s" was not found.', contract.id, contractTitle))
        else
            local truck, trailer, restoreError = RestoreActiveJobVehiclesForCitizenId(
                citizenId,
                contract.id,
                truckCoords,
                trailerCoords
            )

            if not truck then
                warn(string.format('Skipping restore for contract %s: %s', contract.id, restoreError or 'vehicle restore failed'))
            else
                activeContracts[citizenId] = {
                    id = contract.id,
                    contractTitle = contractTitle,
                    currDestination = vec3(destination.x, destination.y, destination.z),
                    reward = reward,
                    currentDeliveryReward = tonumber(contract.current_delivery_reward) or 0,
                    deliveriesDone = tonumber(contract.delivery_count) or 0,
                    expiresAt = os.time() + secondsToExpire
                }
                restoredCount = restoredCount + 1
            end
        end

    end

    isActiveContractCacheLoaded = true
    lib.print.debug('[OUT]', func_name, '-restoredCount=', restoredCount)
end

AddEventHandler('onResourceStart', function(resource)
    local func_name = 'onResourceStart'
    lib.print.debug('[IN]', func_name, '-resource=', resource)

    if resource ~= GetCurrentResourceName() then
        return
    end

    restoreActiveContractsFromCache()

    startExpirationThread()
    lib.print.debug('[OUT]', func_name, '-')
end)

AddEventHandler('onResourceStop', function(resource)
    local func_name = 'onResourceStop'
    lib.print.debug('[IN]', func_name, '-resource=', resource)

    if resource ~= GetCurrentResourceName() then
        return
    end

    local updatedContracts = 0
    for citizenId, contract in pairs(activeContracts) do
        local secondsToExpire = math.max(0, contract.expiresAt - os.time())
        local currTruckCoords, currTrailerCoords = GetActiveVehiclesCoordsForCitizenId(citizenId)
        UpdateExistingContractInSQL(
            contract.id,
            contract.contractTitle,
            contract.currDestination,
            currTruckCoords,
            currTrailerCoords,
            contract.reward,
            secondsToExpire,
            contract.currentDeliveryReward,
            contract.deliveriesDone
        )
        updatedContracts = updatedContracts + 1
    end

    lib.print.debug('[OUT]', func_name, '-updatedContracts=', updatedContracts)
end)
