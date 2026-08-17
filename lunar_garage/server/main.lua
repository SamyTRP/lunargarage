local QBCore = exports['qb-core']:GetCoreObject()
-- Used to store vehicles that have been taken out
---@type table<string, number>
local activeVehicles = {}



QBCore.Functions.CreateCallback('qb-garages:server:getStatus', function(source, cb, plate)
    local result = MySQL.single.await('SELECT status FROM player_vehicles WHERE plate = ?', { plate })
    if result and result.status then
        cb(json.decode(result.status))
    else
        cb(nil)
    end
end)

lib.callback.register('lunar_garage:getOwnedVehicles', function(source, index, society)
    local player = Framework.getPlayerFromId(source)
    if not player then return end
    
    local garage = Config.Garages[index]

    if society then
        local vehicles = MySQL.query.await(Queries.getGarageSociety, {
            player:getJob(), garage.Type
        })

        for _, vehicle in ipairs(vehicles) do
            if vehicle.stored == 1 or vehicle.stored == true then
                vehicle.state = 'in_garage'
            elseif activeVehicles[vehicle.plate] then
                local entity = activeVehicles[vehicle.plate]
                if not DoesEntityExist(entity) then
                    activeVehicles[vehicle.plate] = nil
                    vehicle.state = 'in_impound'
                elseif GetVehiclePetrolTankHealth(entity) <= 0 or GetVehicleBodyHealth(entity) <= 0 then
                    DeleteEntity(entity)
                    activeVehicles[vehicle.plate] = nil
                    vehicle.state = 'in_impound'
                else
                    vehicle.state = 'out_garage'
                end
            else
                vehicle.state = 'in_impound'
            end
        end

        return vehicles
    else
        local vehicles = MySQL.query.await(Queries.getGarage, {
            player:getIdentifier(), garage.Type
        })

        for _, vehicle in ipairs(vehicles) do
            if vehicle.stored == 1 or vehicle.stored == true then
                vehicle.state = 'in_garage'
            elseif activeVehicles[vehicle.plate] then
                local entity = activeVehicles[vehicle.plate]
                if not DoesEntityExist(entity) then
                    activeVehicles[vehicle.plate] = nil
                    vehicle.state = 'in_impound'
                elseif not DoesEntityExist(entity) or GetVehiclePetrolTankHealth(entity) <= 0 or GetVehicleBodyHealth(entity) <= 0 then
                    DeleteEntity(entity)
                    activeVehicles[vehicle.plate] = nil
                    vehicle.state = 'in_impound'
                else
                    vehicle.state = 'out_garage'
                end
            else
                vehicle.state = 'in_impound'
            end
        end

        return vehicles
    end
end)

lib.callback.register('lunar_garage:getImpoundedVehicles', function(source, index, society)
    local player = Framework.getPlayerFromId(source)
    if not player then return end
    
    local impound = Config.Impounds[index]

    if society then
        local vehicles = MySQL.query.await(Queries.getImpoundSociety, {
            player:getJob(), impound.Type
        })

        local filtered = {}

        for _, vehicle in ipairs(vehicles) do
            local entity = activeVehicles[vehicle.plate]

            if not entity then
                table.insert(filtered, vehicle)
            elseif not DoesEntityExist(entity) then
                activeVehicles[vehicle.plate] = nil
                table.insert(filtered, vehicle)
            elseif GetVehiclePetrolTankHealth(entity) <= 0 or GetVehicleBodyHealth(entity) <= 0 then
                DeleteEntity(entity)
                activeVehicles[vehicle.plate] = nil
                table.insert(filtered, vehicle)
            end
        end

        return filtered
    else
        local vehicles = MySQL.query.await(Queries.getImpound, {
            player:getIdentifier(), impound.Type
        })

        local filtered = {}

        for _, vehicle in ipairs(vehicles) do
            local entity = activeVehicles[vehicle.plate]

            if not entity then
                table.insert(filtered, vehicle)
            elseif not DoesEntityExist(entity) then
                activeVehicles[vehicle.plate] = nil
                table.insert(filtered, vehicle)
            elseif GetVehiclePetrolTankHealth(entity) <= 0 or GetVehicleBodyHealth(entity) <= 0 then
                DeleteEntity(entity)
                activeVehicles[vehicle.plate] = nil
                table.insert(filtered, vehicle)
            end
        end

        return filtered
    end
end)

lib.callback.register('lunar_garage:takeOutVehicle', function(source, index, plate, type)
    local player = Framework.getPlayerFromId(source)
    if not player then return end

    local vehicle = MySQL.single.await(Queries.getStoredVehicle, {
        player:getIdentifier(), player:getJob(), plate, 1
    })

    if vehicle then
        MySQL.update.await(Queries.setStoredVehicle, { 0, plate })
        local garage = Config.Garages[index]
        local coords = garage.SpawnPosition
        local props = json.decode(vehicle.mods or vehicle.vehicle)
        local entity = Utils.createVehicle(props.model, coords, type)

        if entity == 0 then return end

        while NetworkGetEntityOwner(entity) == -1 do Wait(0) end

        local netId, owner = NetworkGetNetworkIdFromEntity(entity), NetworkGetEntityOwner(entity)
        
        TriggerClientEvent('lunar_garage:setVehicleProperties', owner, netId, props)
        
        activeVehicles[plate] = entity

        return netId
    end
end)

lib.callback.register('lunar_garage:saveVehicle', function(source, props, netId)
    local player = Framework.getPlayerFromId(source)
    if not player then return end

    local vehicle = MySQL.single.await(Queries.getOwnedVehicle, {
        player:getIdentifier(), player:getJob(), props.plate
    })
    
    if vehicle then
        MySQL.update.await(Queries.setStoredVehicle, { 1, props.plate })
        MySQL.update.await(Queries.setVehicleProps, { json.encode(props), props.plate })

        SetTimeout(500, function()
            local vehicle = NetworkGetEntityFromNetworkId(netId)
            
            if DoesEntityExist(vehicle) then
                DeleteEntity(vehicle)
            end
        end)

        activeVehicles[props.plate] = nil;

        return true
    end
    
    return false
end)

lib.callback.register('lunar_garage:retrieveVehicle', function(source, index, plate, type)

    -- activeVehicles tamamen devre dışı (sadece son araç referansı tutulsun istiyorsan)
    activeVehicles[plate] = nil  

    local Player = QBCore.Functions.GetPlayer(source)
    if not Player then 
        return false, nil 
    end

    local citizenid = Player.PlayerData.citizenid

    local vehicle = MySQL.single.await(
        'SELECT * FROM player_vehicles WHERE citizenid = ? AND plate = ?', 
        { citizenid, plate }
    )

    if not vehicle then
        return false, nil
    end

    -- Banka kontrolü
    local bankMoney = Player.Functions.GetMoney('bank') or 0
    if bankMoney < Config.ImpoundPrice then
        TriggerClientEvent('QBCore:Notify', source, "Bankada yeterli bakiye yok!", "error")
        return false, nil
    end

    -- Para çek
    Player.Functions.RemoveMoney('bank', Config.ImpoundPrice, "impound-vehicle-retrieval")

    -- Props decode
    local props = nil
    if vehicle.mods and vehicle.mods ~= "" then
        props = json.decode(vehicle.mods)
    else
        props = json.decode(vehicle.vehicle)
    end

    if not props then
        TriggerClientEvent('QBCore:Notify', source, "Araç verisi bozuk!", "error")
        return false, nil
    end

    -- Spawn coord
    local impound = Config.Impounds[index]
    local coords = impound.SpawnPosition

    -- Create vehicle (her durumda yeni spawn)
    local entity = CreateVehicle(props.model, coords.x, coords.y, coords.z, coords.w, true, true)

    if not entity or entity == 0 then
        return false, nil
    end

    Wait(250)
    local netId = NetworkGetNetworkIdFromEntity(entity)

    -- Araç props uygula
    TriggerClientEvent('lunar_garage:setVehicleProperties', source, netId, props)

    -- sonsuz spawn istiyorsan burada bile activeVehicles kaydetmene gerek yok
    activeVehicles[plate] = entity

    return true, netId
end)



RegisterNetEvent("lunar_garage:clearActive", function(plate)
    --print("^5[LUNAR GARAGE] ActiveVehicles temizleniyor → Plate:", plate)
    activeVehicles[plate] = nil
end)




lib.callback.register('lunar_garage:getVehicleCoords', function(source, plate)
    local entity = activeVehicles[plate]

    if not entity then return end
    return GetEntityCoords(entity)
end)
