-- /car, /veh, /givevehicle, /ownveh, /dv, /fix
-- /givekeys belongs to kora_vehiclekeys (a player hands over keys they hold);
-- this resource must not register a command with that name.
-- Vehicle creation is server-owned so it remains compatible with strict entity
-- lockdown. The recipient client receives only the resulting network id for
-- the local warp after this permission-checked command succeeds.

local OPTS_ADMIN = { permission = 'admin', checkPermission = Admin.checkLevel, resource = 'kora_admin' }
local OPTS_MOD = { permission = 'mod', checkPermission = Admin.checkLevel, resource = 'kora_admin' }

-- How long to wait for a client to say whether it has a model streamed.
local CLIENT_MODEL_CHECK_TIMEOUT = 5000

---Does `src`'s game know `hash` as a vehicle model? The server cannot see
---streamed addon models; the client can (IsModelInCdimage / IsModelAVehicle).
---Only consulted after the shared catalogue and Kora.lookup did not know the
---model, and only for a real player (never the console).
---@param src integer
---@param hash integer
---@return boolean
local function clientKnowsVehicleModel(src, hash)
    if type(src) ~= 'number' or src <= 0 or not GetPlayerName(src) then
        return false
    end
    local done, known = false, false
    CreateThread(function()
        local ok, result = pcall(Kora.callback.trigger, src, 'kora_admin:isVehicleModel', hash)
        known = ok and result == true
        done = true
    end)
    local waited = 0
    while not done and waited < CLIENT_MODEL_CHECK_TIMEOUT do
        Wait(50)
        waited = waited + 50
    end
    return done and known
end

---@param model any
---@param askSrc integer|nil player whose client may confirm a streamed addon model
local function validModel(model, askSrc)
    if type(model) ~= 'string' or not model:match('^[%w_]+$') then
        return nil
    end
    model = model:lower()

    -- The shared lookup also includes streamed addon vehicles.
    if Kora.shared.get('vehicles', model) then
        return model
    end
    local hash = joaat(model)
    if hash == 0 or hash == -1 then
        return nil
    end
    if Kora.lookup.model(hash, 'vehicle') or clientKnowsVehicleModel(askSrc, hash) then
        return model
    end
    return nil
end

-- The admin's client answers for /car and /veh; the target's when run from
-- the console (source 0).
local function modelAsker(source, targetSrc)
    if type(source) == 'number' and source > 0 then
        return source
    end
    return targetSrc
end

local function validPlate(plate)
    if type(plate) ~= 'string' then
        return nil
    end
    plate = plate:upper()
    if #plate < 1 or #plate > 15 or not plate:match('^[A-Z0-9]+$') then
        return nil
    end
    return plate
end

---@param targetSrc integer
---@param vehicle integer
---@return boolean granted
local function giveVehicleKeys(targetSrc, vehicle)
    if not vehicle or vehicle == 0 or not DoesEntityExist(vehicle) then
        return false
    end
    local plate = GetVehicleNumberPlateText(vehicle)
    if type(plate) ~= 'string' or plate:match('^%s*$') then
        return false
    end

    -- Administrative grants must work on servers that have disabled ordinary
    -- temporary keys. kora_vehiclekeys still owns plate normalisation and access
    -- state; this flag marks the grant as an intentional privileged override.
    return Kora.bridge.giveKeys(targetSrc, plate, true) == true
end

local function spawnFor(targetSrc, model)
    local ped = GetPlayerPed(targetSrc)
    if not ped or ped == 0 then
        return nil, Kora.lang('error.target_player_is_unavailable')
    end

    local origin = GetEntityCoords(ped)
    local heading = GetEntityHeading(ped)
    local radians = math.rad(heading)
    local distance = tonumber(Config.vehicle.spawnOffset) or 3.0
    local x = origin.x - math.sin(radians) * distance
    local y = origin.y + math.cos(radians) * distance
    local vehicle = CreateVehicle(joaat(model), x, y, origin.z, heading, true, true)
    -- Server-created entities are registered asynchronously.  Checking in the
    -- same tick can report a failure even though the vehicle is about to
    -- appear, which made /car and /veh show a false error notification.
    local attempts = 0
    while vehicle and vehicle ~= 0 and not DoesEntityExist(vehicle) and attempts < 100 do
        Wait(0)
        attempts = attempts + 1
    end
    if not vehicle or vehicle == 0 or not DoesEntityExist(vehicle) then
        return nil, Kora.lang('error.vehicle_creation_failed')
    end

    SetEntityRoutingBucket(vehicle, GetPlayerRoutingBucket(targetSrc))

    local netId = NetworkGetNetworkIdFromEntity(vehicle)
    attempts = 0
    while (type(netId) ~= 'number' or netId <= 0) and attempts < 100 do
        Wait(0)
        attempts = attempts + 1
        netId = NetworkGetNetworkIdFromEntity(vehicle)
    end
    if type(netId) ~= 'number' or netId <= 0 then
        DeleteEntity(vehicle)
        return nil, Kora.lang('error.vehicle_network_registration_failed')
    end

    if not giveVehicleKeys(targetSrc, vehicle) then
        DeleteEntity(vehicle)
        return nil, Kora.lang('error.could_not_grant_vehicle_keys')
    end

    TriggerClientEvent('kora_admin:client:enterVehicle', targetSrc, netId, -1)
    return netId
end

Admin.addCommand('car', 'Spawn a vehicle and get in', { { name = 'model' } }, true, function(source, args)
    local model = validModel(args[1], modelAsker(source, source))
    if not model then
        return Admin.respond(source, false, Kora.lang('error.unknown_vehicle_model'))
    end

    local _, spawnErr = spawnFor(source, model)
    if spawnErr then
        return Admin.respond(source, false, spawnErr)
    end
    Admin.log(source, 'car', nil, { model = model })
    Admin.respond(source, true, Kora.lang('success.success_spawned_s', model))
end, OPTS_ADMIN)

Admin.addCommand(
    'veh',
    'Spawn a vehicle for a player',
    { { name = 'id' }, { name = 'model' } },
    true,
    function(source, args)
        local targetSrc, data, err = Admin.resolveTarget(source, args[1])
        if not targetSrc then
            return Admin.respond(source, false, err)
        end

        local model = validModel(args[2], modelAsker(source, targetSrc))
        if not model then
            return Admin.respond(source, false, Kora.lang('error.unknown_vehicle_model'))
        end

        local _, spawnErr = spawnFor(targetSrc, model)
        if spawnErr then
            return Admin.respond(source, false, spawnErr)
        end
        if Config.vehicle.notifyTarget and targetSrc ~= source then
            Kora.bridge.sendNotify(
                targetSrc,
                { message = Kora.lang('success.received_vehicle', model), type = 'success' }
            )
        end
        Admin.log(source, 'veh', data, { model = model })
        Admin.respond(source, true, Kora.lang('success.success_spawned_s_for_s', model, data.name))
    end,
    OPTS_ADMIN
)

Admin.addCommand(
    'givevehicle',
    'Add a personal vehicle to a player garage',
    {
        { name = 'id' },
        { name = 'model' },
        { name = 'plate' },
    },
    true,
    function(source, args)
        local targetSrc, data, err = Admin.resolveTarget(source, args[1])
        if not data then
            return Admin.respond(source, false, err)
        end

        local model = validModel(args[2], modelAsker(source, targetSrc))
        if not model then
            return Admin.respond(source, false, Kora.lang('error.unknown_vehicle_model'))
        end

        local plate = validPlate(args[3])
        if not plate then
            return Admin.respond(source, false, Kora.lang('error.plate_must_be_1_15_letters'))
        end

        local created, createErr = exports.kora_core:createVehicle(data.citizenid, model, plate)
        if not created then
            return Admin.respond(source, false, createErr or Kora.lang('error.vehicle_save_failed'))
        end

        Admin.log(source, 'givevehicle', data, { model = model, plate = plate })
        Admin.respond(source, true, Kora.lang('success.success_added_s_s_to_s_s', model, plate, data.name))
    end,
    OPTS_ADMIN
)

-- True when another player is sitting in the vehicle; /dv never deletes those
-- out from under their driver.
local function occupiedByOther(vehicle, source)
    local own = GetPlayerPed(source)
    for seat = -1, 6 do
        local ped = GetPedInVehicleSeat(vehicle, seat)
        if ped and ped ~= 0 and ped ~= own and IsPedAPlayer(ped) then
            return true
        end
    end
    return false
end

-- Vehicles within `radius` of the admin, nearest first. Enumerated server-side
-- so wrecks owned by other clients are found and can be deleted without
-- requesting network control.
local function vehiclesNear(source, radius)
    local origin = GetEntityCoords(GetPlayerPed(source))
    local bucket = GetPlayerRoutingBucket(source)
    local found = {}
    for _, vehicle in ipairs(GetAllVehicles()) do
        if DoesEntityExist(vehicle) and GetEntityRoutingBucket(vehicle) == bucket then
            local coords = GetEntityCoords(vehicle)
            local dx, dy, dz = coords.x - origin.x, coords.y - origin.y, coords.z - origin.z
            local distance = math.sqrt(dx * dx + dy * dy + dz * dz)
            if distance <= radius then
                found[#found + 1] = { entity = vehicle, distance = distance }
            end
        end
    end
    table.sort(found, function(a, b)
        return a.distance < b.distance
    end)
    return found
end

Admin.addCommand(
    'dv',
    'Delete the vehicle you are in, else the nearest one (or all within [radius])',
    { { name = 'radius' } },
    false,
    function(source, args)
        local nearest = tonumber(Config.dv.nearestRadius) or 0
        local maxRadius = tonumber(Config.dv.maxRadius) or 0
        local vehicle = GetVehiclePedIsIn(GetPlayerPed(source))
        local inVehicle = vehicle ~= 0 and DoesEntityExist(vehicle)

        -- nearestRadius = 0 keeps the original in-vehicle-only behaviour.
        if nearest <= 0 then
            if not inVehicle then
                return Admin.respond(source, false, Kora.lang('error.you_are_not_in_a_vehicle'))
            end
            DeleteEntity(vehicle)
            Admin.log(source, 'dv')
            return Admin.respond(source, true, Kora.lang('success.deleted_your_current_vehicle'))
        end

        local radius
        if args and args[1] ~= nil and args[1] ~= '' then
            radius = tonumber(args[1])
            if not radius or radius ~= radius or radius <= 0 or radius == math.huge then
                return Admin.respond(source, false, Kora.lang('error.radius_must_be_a_positive_number'))
            end
            radius = math.min(radius, maxRadius > 0 and maxRadius or nearest)
        elseif inVehicle then
            local plate = GetVehicleNumberPlateText(vehicle)
            DeleteEntity(vehicle)
            Admin.log(source, 'dv', nil, { mode = 'current', plate = plate })
            return Admin.respond(source, true, Kora.lang('success.deleted_your_current_vehicle'))
        end

        local candidates = {}
        for _, found in ipairs(vehiclesNear(source, radius or nearest)) do
            if not occupiedByOther(found.entity, source) then
                candidates[#candidates + 1] = found.entity
            end
        end
        if #candidates == 0 then
            return Admin.respond(source, false, Kora.lang('error.error_no_vehicle_within_1f_m', radius or nearest))
        end
        if not radius then
            candidates = { candidates[1] }
        end

        local plates = {}
        for _, entity in ipairs(candidates) do
            plates[#plates + 1] = tostring(GetVehicleNumberPlateText(entity))
            DeleteEntity(entity) -- server-side delete works whichever client owns the entity
        end
        Admin.log(source, 'dv', nil, {
            mode = radius and 'radius' or 'nearest',
            radius = radius or nearest,
            count = #candidates,
            plates = table.concat(plates, ','),
        })
        Admin.respond(
            source,
            true,
            #candidates == 1 and ('Deleted nearby vehicle %s'):format(plates[1])
                or ('Deleted %d vehicles within %.1f m'):format(#candidates, radius)
        )
    end,
    OPTS_ADMIN
)

Admin.addCommand('fix', 'Repair the vehicle you are in', nil, false, function(source)
    if GetVehiclePedIsIn(GetPlayerPed(source)) == 0 then
        return Admin.respond(source, false, Kora.lang('error.you_are_not_in_a_vehicle'))
    end
    TriggerClientEvent('kora_admin:client:fix', source)
    Admin.log(source, 'fix')
    Admin.respond(source, true, Kora.lang('success.repaired_your_current_vehicle'))
end, OPTS_MOD)

-- Adds the vehicle the admin is sitting in to their own personal garage. The
-- entity stays where it is; only the persistent kora_core record is created, the
-- same way /givevehicle does it, so the plate and model come from the live
-- vehicle instead of being typed in.
-- /vehkeys [id]: keys for a vehicle kora_admin did not spawn (txAdmin, another
-- script). The vehicle is the one the target sits in, else the one the admin
-- sits in. Same privileged override as /car, so it works where ordinary
-- temporary keys are disabled. (/givekeys stays kora_vehiclekeys'.)
Admin.addCommand(
    'vehkeys',
    'Give a player (default: you) the keys to the vehicle they or you are in',
    { { name = 'id' } },
    false,
    function(source, args)
        local targetSrc, data, err = Admin.resolveTarget(source, args[1])
        if not targetSrc then
            return Admin.respond(source, false, err)
        end

        local vehicle = GetVehiclePedIsIn(GetPlayerPed(targetSrc))
        if (not vehicle or vehicle == 0) and type(source) == 'number' and source > 0 then
            vehicle = GetVehiclePedIsIn(GetPlayerPed(source))
        end
        if not vehicle or vehicle == 0 or not DoesEntityExist(vehicle) then
            return Admin.respond(source, false, Kora.lang('error.no_vehicle_for_keys'))
        end

        if not giveVehicleKeys(targetSrc, vehicle) then
            return Admin.respond(source, false, Kora.lang('error.could_not_grant_vehicle_keys'))
        end

        local plate = (GetVehicleNumberPlateText(vehicle) or ''):match('^%s*(.-)%s*$')
        Admin.log(source, 'vehkeys', data, { plate = plate })
        Admin.respond(source, true, Kora.lang('success.keys_granted_s_s', data.name, plate))
    end,
    OPTS_ADMIN
)

Admin.addCommand('ownveh', 'Add the vehicle you are in to your personal garage', nil, false, function(source)
    local _, data, targetErr = Admin.resolveTarget(source)
    if not data then
        return Admin.respond(source, false, targetErr)
    end

    local vehicle = GetVehiclePedIsIn(GetPlayerPed(source))
    if vehicle == 0 or not DoesEntityExist(vehicle) then
        return Admin.respond(source, false, Kora.lang('error.you_are_not_in_a_vehicle'))
    end

    local record = Kora.lookup.model(GetEntityModel(vehicle), 'vehicle')
    local model = record and validModel(record.name)
    if not model then
        return Admin.respond(source, false, Kora.lang('error.unknown_vehicle_model'))
    end

    -- GTA pads plates with spaces, so trim before storing and comparing.
    local plate = GetVehicleNumberPlateText(vehicle)
    plate = type(plate) == 'string' and plate:upper():match('^%s*(.-)%s*$') or ''
    if plate == '' or #plate > 15 or not plate:match('^[A-Z0-9 ]+$') then
        return Admin.respond(source, false, Kora.lang('error.plate_must_be_1_15_letters'))
    end

    if exports.kora_core:getByPlate(plate) then
        return Admin.respond(source, false, Kora.lang('error.vehicle_plate_already_registered'))
    end

    local created, createErr = exports.kora_core:createVehicle(data.citizenid, model, plate)
    if not created then
        return Admin.respond(source, false, createErr or Kora.lang('error.vehicle_save_failed'))
    end

    -- Keys are a convenience here: the vehicle is already saved, so a failed
    -- grant must not turn a successful ownership change into an error.
    giveVehicleKeys(source, vehicle)

    Admin.log(source, 'ownveh', data, { model = model, plate = plate })
    Admin.respond(source, true, Kora.lang('success.success_added_s_s_to_s_s', model, plate, data.name))
end, OPTS_ADMIN)
