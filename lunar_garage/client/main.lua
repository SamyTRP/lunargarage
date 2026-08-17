QBCore = exports['qb-core']:GetCoreObject()
local function getVehicleType(model)
    if IsThisModelABike(model) then
        return 'bike'
    end

    -- Not really sure if quadbike is considered an automobile or a bike
    if IsThisModelACar(model) or IsThisModelAQuadbike(model) then
        return 'automobile'
    end

    if IsThisModelABoat(model) or IsThisModelAJetski(model) then
        return 'boat'
    end

    if IsThisModelAPlane(model) then
        return 'plane'
    end

    if IsThisModelAHeli(model) then
        return 'heli'
    end
end

-- Taken from ox_lib, but higher timeout value and modified
RegisterNetEvent('lunar_garage:setVehicleProperties', function(netId, data)
    local timeout = 10000

    while not NetworkDoesEntityExistWithNetworkId(netId) and timeout > 0 do
        Wait(0)
        timeout -= 1
    end

    if timeout > 0 then
        local vehicle = NetToVeh(netId)

        if NetworkGetEntityOwner(vehicle) ~= cache.playerId then return end

        lib.setVehicleProperties(vehicle, data)
    end
end)

function SpawnVehicle(args)
    local index, props = args.index, args.props
    local garage = Config.Garages[index]
    
    if Config.SpawnpointCheck and lib.getClosestVehicle(garage.SpawnPosition.xyz, 3.0, false) then
        ShowNotification(locale('spawn_occupied'), 'error')
        return
    end

    lib.requestModel(props.model)
    local type = getVehicleType(props.model)
    local netId = lib.callback.await('lunar_garage:takeOutVehicle', false, index, props.plate, type)
    
    while not NetworkDoesEntityExistWithNetworkId(netId) do Wait(0) end

    local vehicle = NetworkGetEntityFromNetworkId(netId)

    CreateThread(function()
        while true do
            if NetworkGetEntityOwner(vehicle) == cache.playerId then
                lib.setVehicleProperties(vehicle, props)
                return
            end

            local plate = GetVehicleNumberPlateText(vehicle)
            if plate == props.plate then
                return
            end

            Wait(0)
        end
    end)

    SetVehicleFuel(vehicle, props.fuelLevel or 100.0)
    SetVehicleOwner(props.plate)
    SetVehicleDoorsLocked(vehicle, 1)
    local veh = vehicle
    if veh ~= 0 then
        local netId = VehToNet(veh)
        TriggerServerEvent('vehiclewax:EnsureVehicleWax', netId)
    end

    -- Oyuncuyu araç içine oturt (güvenli tekrar)
    for _ = 1, 2000 do
        TaskWarpPedIntoVehicle(cache.ped, vehicle, -1)
        if GetVehiclePedIsIn(cache.ped, false) == vehicle then
            break
        end
        Wait(0)
    end

    --- ✅ En önemli kısım
    return vehicle
end


function GetVehicleLabel(model)
    local label = GetLabelText(GetDisplayNameFromVehicleModel(model))
    
    if label == 'NULL' then 
        label = GetDisplayNameFromVehicleModel(model)
    end

    return label
end

local function getClassIcon(class)
    if class == 8 then
        return 'motorcycle'
    elseif class == 13 then
        return 'bicycle'
    elseif class == 15 then
        return 'helicopter'
    else
        return 'car'
    end
end

local function getFuelBarColor(fuel)
    -- fuelLevel not defined in vehicleProps??
    if not fuel then return 'lime' end

    if fuel > 75.0 then
        return 'lime'
    elseif fuel > 50.0 then
        return 'yellow'
    elseif fuel > 25.0 then
        return 'orange'
    else
        return 'red'
    end
end
-- araç resmi çekme fonksiyonu
local function getVehicleImage(model)
    local key
    if type(model) == "number" then
        key = string.lower(GetDisplayNameFromVehicleModel(model)) -- hash'ten isim
    elseif type(model) == "string" then
        key = string.lower(model)
    end

    if not key or key == "" then
        return "nui://lunar_garage/images/placeholder.png" -- fallback
    end

    return ("nui://lunar_garage/images/%s.png"):format(key)
end

local function ApplyStatusToVehicle(veh, status)
    if not status or not DoesEntityExist(veh) then return end

    -- Engine health
    if status.engine then
        SetVehicleEngineHealth(veh, status.engine)
    end

    -- Body health
    if status.body then
        SetVehicleBodyHealth(veh, status.body)
    end

    -- Oil (radiator)
    if status.radiator then
        SetVehicleOilLevel(veh, status.radiator / 100.0)
    end

    -- Fuel
    if status.fuel then
        if Config.FuelResource and exports[Config.FuelResource] then
            exports[Config.FuelResource]:SetFuel(veh, status.fuel)
        end
    end

    -- Suspension (axle)
    if status.axle then
        SetVehicleSuspensionHeight(veh, (100 - status.axle) / 100.0)
    end
end



RegisterNetEvent('qb-garages:client:takeOutGarage', function(data)
    -- print("^3[INFO] Araç çıkarılıyor: ^7", data.plate)

    if not data or not data.vehicleProps then
        print("^1[ERROR] vehicleProps bulunamadı!^0")
        return
    end

    local props = data.vehicleProps
    if not props.model then return end

    local QBCore = exports['qb-core']:GetCoreObject()

    -- MODEL FIX
    local model = props.model
    if type(model) == "string" then
        model = tonumber(model) or GetHashKey(model)
    end

    -- MODEL LOAD
    if not HasModelLoaded(model) then
        RequestModel(model)
        while not HasModelLoaded(model) do Wait(10) end
    end

    -- PLAYER POS
    local ped = PlayerPedId()
    local pcoords = GetEntityCoords(ped)
    local heading = GetEntityHeading(ped)

    local sx = pcoords.x + math.cos(math.rad(heading)) * 3.0
    local sy = pcoords.y + math.sin(math.rad(heading)) * 3.0
    local sz = pcoords.z + 0.2

    -- SPAWN VEHICLE
    local veh = CreateVehicle(model, sx, sy, sz, heading, true, false)
    if not DoesEntityExist(veh) then return end

    SetEntityAsMissionEntity(veh, true, true)
    SetVehicleOnGroundProperly(veh)

    -- PROPS UYGULA
    QBCore.Functions.SetVehicleProperties(veh, props)

    -- PLAKA
    local plate = props.plate or data.plate
    SetVehicleNumberPlateText(veh, plate)

    -- ANAHTAR
    TriggerEvent('vehiclekeys:client:SetOwner', plate)

    -- ARACA OTURT
    TaskWarpPedIntoVehicle(ped, veh, -1)

    -- MOTOR AÇ
    SetVehicleEngineOn(veh, true, true, false)

    -- 🚀 🚀 **STATUS DATABASE'DEN ÇEK VE ARAÇA UYGULA**
    QBCore.Functions.TriggerCallback('qb-garages:server:getStatus', function(status)
        ApplyStatusToVehicle(veh, status)
    end, plate)

    -- DB UPDATE
    TriggerServerEvent('lunar_garage:setVehicleOut', plate)

    print("^2[OK] Araç tüm props + status ile spawnlandı!^7")
    -- ShowNotification("Araç tamamen doğru statülerle spawn oldu.")
end)



-- garaj menüsü
local function openGarageVehicles(args)
    local index = args.index
    local society = args.society

    local vehicles = lib.callback.await('lunar_garage:getOwnedVehicles', false, index, society)

    if not vehicles or #vehicles == 0 then
        ShowNotification(society and locale('no_society_vehicles') or locale('no_owned_vehicles'), 'error')
        return
    end

    local options = {}

    for _, vehicle in ipairs(vehicles) do
        local props = json.decode(vehicle.mods or vehicle.vehicle)
        local class = GetVehicleClassFromName(GetDisplayNameFromVehicleModel(props.model))
        local fuelLevel = props.fuelLevel or 100.0

        local option = {
            title = locale('vehicle_info', GetVehicleLabel(props.model), props.plate),
            icon = getClassIcon(class),
            progress = class ~= 13 and fuelLevel,
            colorScheme = class ~= 13 and getFuelBarColor(fuelLevel),
            metadata = {
                { label = locale('status'), value = locale(vehicle.state) },
                { label = locale('fuel'), value = class ~= 13 and fuelLevel .. '%' or locale('no_fueltank') }
            },
            image = getVehicleImage(props.model), -- 🚀 resim ekleme
            args = { index = index, props = props },
            onSelect = vehicle.state == 'in_garage' and SpawnVehicle or function()
                if vehicle.state == 'out_garage' then
                    local coords = lib.callback.await('lunar_garage:getVehicleCoords', false, vehicle.plate)
                    if coords then
                        SetNewWaypoint(coords.x, coords.y)
                    end
                    ShowNotification(locale('out_garage_message'))
                elseif vehicle.state == 'in_impound' then
                    ShowNotification(locale('in_impound_message'), 'error')
                end
            end
        }

        table.insert(options, option)
    end

    lib.registerContext({
        id = 'garage_vehicles',
        title = society and locale('society_vehicles') or locale('player_vehicles'),
        menu = 'garage_menu',
        options = options
    })

    lib.showContext('garage_vehicles')
end


local function openGarage(index)
    QBCore.Functions.TriggerCallback("samy-veh-taxes:checktax", function(count)
        if count <= 1 then
            lib.registerContext({
                id = 'garage_menu',
                title = locale('garage_menu'),
                options = {
                    {
                        title = locale('player_vehicles'),
                        description = locale('player_vehicles_desc'),
                        icon = 'user',
                        arrow = true,
                        args = { index = index, society = false },
                        onSelect = openGarageVehicles
                    },
                    {
                        title = locale('society_vehicles'),
                        description = locale('society_vehicles_desc'),
                        icon = 'users',
                        arrow = true,
                        args = { index = index, society = true },
                        onSelect = openGarageVehicles
                    },
                }
            })

            lib.showContext('garage_menu')
        else
            -- Buraya kullanıcıya bilgilendirme mesajı ekleyebilirsiniz
            -- Örneğin:
            QBCore.Functions.Notify("Ödenmemiş " .. count ..  " adet faturan bulunmakta!", 'error')
        end
    end)
end

---@param vehicle number?
local function saveVehicle(vehicle)
    if not vehicle and cache.seat ~= -1 then
        ShowNotification(locale('not_driver'), 'error')
        return
    end

    local vehicle = cache.vehicle or vehicle
    local props = lib.getVehicleProperties(vehicle)

    if not props then return end

    props.plate = props.plate:strtrim(' ') -- Trim whitespace
    props.fuelLevel = GetVehicleFuel(vehicle)
    local netId = NetworkGetNetworkIdFromEntity(vehicle)
    local result = lib.callback.await('lunar_garage:saveVehicle', false, props, netId)
    TriggerServerEvent("vehiclemod:server:saveStatus", GetVehicleNumberPlateText(vehicle))

    if result then
        if cache.vehicle then
            TaskLeaveAnyVehicle(cache.ped, 0, 0)
            Wait(1000)
        end

        ShowNotification(locale('vehicle_saved'), 'success')
    else
        ShowNotification(locale('not_your_vehicle'), 'error')
    end
end
local function retrieveVehicle(args)
    ---@type integer, VehicleProperties
    local index, props in args
    
    lib.requestModel(props.model)
    local type = getVehicleType(props.model)
    local success, netId = lib.callback.await('lunar_garage:retrieveVehicle', false, index, props.plate, type)
    print ("^3[INFO] Araç geri alınıyor: ^7", success, netId)
    if not success then
        ShowNotification(locale('not_enough_money'), 'error')
        return
    end

    while not NetworkDoesEntityExistWithNetworkId(netId) do Wait(0) end

    local vehicle = NetworkGetEntityFromNetworkId(netId)

    CreateThread(function()
        while true do
            if NetworkGetEntityOwner(vehicle) == cache.playerId then
                lib.setVehicleProperties(vehicle, props)
                return
            end

            local plate = GetVehicleNumberPlateText(vehicle)

            if plate == props.plate then
                return
            end

            Wait(0)
        end
    end)

    -- The player doesn't get warped in the vehicle sometimes, repeat it and timeout after 2000 attempts
    for _ = 1, 2000 do
        TaskWarpPedIntoVehicle(cache.ped, vehicle, -1)
        
        if GetVehiclePedIsIn(cache.ped, false) == vehicle then
            break
        end

        Wait(0)
    end
    -- Araç başarıyla spawn oldu ve içine oturdun

    TriggerServerEvent("lunar_garage:clearActive", props.plate)

    SetVehicleFuel(vehicle, props.fuelLevel)
    SetVehicleOwner(props.plate)
end

AddEventHandler('entityRemoved', function(entity)
    if DoesEntityExist(entity) then return end

    local plate = GetVehicleNumberPlateText(entity)
    if plate and plate ~= "" then
        TriggerServerEvent("lunar_garage:clearActive", plate)
    end
end)


local function openImpoundVehicles(args)
    local index, society in args
    local vehicles = lib.callback.await('lunar_garage:getImpoundedVehicles', false, index, society)
    
    if #vehicles == 0 then
        ShowNotification(locale('no_impounded_vehicles'), 'error')
        return
    end

    ---@type ContextMenuArrayItem[]
    local options = {}

    for _, vehicle in ipairs(vehicles) do
        ---@type VehicleProperties
        local props = json.decode(vehicle.mods or vehicle.vehicle)

        local class = GetVehicleClassFromName(GetDisplayNameFromVehicleModel(props.model))
        local fuelLevel = props.fuelLevel or 100.0

        ---@type ContextMenuArrayItem
        local option = {
            title = locale('vehicle_info', GetVehicleLabel(props.model), props.plate),
            icon = getClassIcon(class),
            progress = class ~= 13 and fuelLevel,
            colorScheme = class ~= 13 and getFuelBarColor(fuelLevel),
            metadata = {
                ---@diagnostic disable-next-line: assign-type-mismatch
                { label = locale('fuel'), value = class ~= 13 and fuelLevel .. '%' or locale('no_fueltank') }
            },
            args = { index = index, props = props },
            onSelect = retrieveVehicle
        }

        table.insert(options, option)
    end

    lib.registerContext({
        id = 'impound_vehicles',
        title = society and locale('society_vehicles') or locale('player_vehicles'),
        menu = 'impound_menu',
        options = options
    })

    lib.showContext('impound_vehicles')
end

local function openImpound(index)
    lib.registerContext({
        id = 'impound_menu',
        title = locale('impound_menu'),
        options = {
            {
                title = locale('player_vehicles'),
                description = locale('player_vehicles_desc'),
                icon = 'user',
                arrow = true,
                args = { index = index, society = false },
                onSelect = openImpoundVehicles
            },
            {
                title = locale('society_vehicles'),
                description = locale('society_vehicles_desc'),
                icon = 'users',
                arrow = true,
                args = { index = index, society = true },
                onSelect = openImpoundVehicles
            },
        }
    })

    lib.showContext('impound_menu')
end 

local function garagePrompt(index, data)
    if cache.vehicle then
        ShowUI(('[%s] - %s'):format(Binds.second.currentKey, locale('save_vehicle')), 'floppy-disk')
        Binds.second.addListener('garage', function()
            saveVehicle()
        end)
    else
        local prompt

        if data.Interior then
            prompt = ('[%s] - %s  \n  [%s] - %s'):format(Binds.first.currentKey, locale('open_garage'), Binds.second.currentKey, locale('enter_interior'))
        else
            prompt = (('[%s] - %s'):format(Binds.first.currentKey, locale('open_garage')))
        end

        ShowUI(prompt, 'warehouse')
        Binds.first.addListener('garage', function()
            openGarage(index)
        end)
        Binds.second.addListener('garage', function()
            EnterInterior(index)
        end)
    end
end

local currentGarageIndex

lib.onCache('vehicle', function(vehicle)
    if not currentGarageIndex then return end

    local garage = Config.Garages[currentGarageIndex]

    if not garage then return end
    
    -- Update value manually, because it gets updated after the call of onCache
    cache.vehicle = vehicle
    garagePrompt(currentGarageIndex, garage)
end)

for index, data in ipairs(Config.Garages) do
    if (not Config.Target or not data.PedPosition) and data.Position then
        lib.zones.sphere({
            coords = data.Position,
            radius = Config.MaxDistance,
            onEnter = function()
                if data.Jobs and not Utils.hasJobs(data.Jobs) then return end

                garagePrompt(index, data)
                currentGarageIndex = index
            end,
            onExit = function()
                HideUI()
                Binds.first.removeListener('garage')
                Binds.second.removeListener('garage')
                currentGarageIndex = nil
            end
        })
    elseif (Config.Target or not data.Position) and data.PedPosition then
        if not data.Model then
            warn(('Skipping garage - missing Model, index: %s'):format(index))
            goto continue
        end

        Utils.createPed(data.PedPosition, data.Model, {
            {
                label = locale('open_garage'),
                icon = 'warehouse',
                job = data.Jobs,
                args = index,
                onSelect = openGarage
            },
            {
                label = locale('save_vehicle'),
                icon = 'floppy-disk',
                job = data.Jobs,
                onSelect = function()
                    local vehicle = GetVehiclePedIsIn(cache.ped, true)

                    if Utils.distanceCheck(cache.ped, vehicle, 20.0) then
                        saveVehicle(vehicle)
                    end
                end
            }
        })
    else
        warn(('Skipping garage - missing Position or PedPosition, index: %s'):format(index))
    end

    ::continue::
end

for index, data in ipairs(Config.Impounds) do
    if (not Config.Target or not data.PedPosition) and data.Position then
        lib.zones.sphere({
            coords = data.Position,
            radius = Config.MaxDistance,
            onEnter = function()
                if data.Jobs and not Utils.hasJobs(data.Jobs) then return end

                ShowUI(('[%s] - %s'):format(Binds.first.currentKey, locale('open_impound')), 'warehouse')
                Binds.first.addListener('impound', function()
                    openImpound(index)
                end)
            end,
            onExit = function()
                HideUI()
                Binds.first.removeListener('impound')
            end
        })
    elseif (Config.Target or not data.Position) and data.PedPosition then
        if not data.Model then
            warn(('Skipping impound - missing Model, index: %s'):format(index))
            goto continue
        end

        Utils.createPed(data.PedPosition, data.Model, {
            {
                label = locale('open_impound'),
                icon = 'warehouse',
                job = data.Jobs,
                args = index,
                onSelect = openImpound
            }
        })
    else
        warn(('Skipping impound - missing Position or PedPosition, index: %s'):format(index))
    end

    ::continue::
end