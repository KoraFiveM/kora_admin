local passed, failed = 0, 0

local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then
        passed = passed + 1
        print(('  [PASS] %s'):format(name))
    else
        failed = failed + 1
        print(('  [FAIL] %s -- %s'):format(name, tostring(err)))
    end
end

local function equal(actual, expected, message)
    if actual ~= expected then error(('%s (expected %s, got %s)'):format(message, tostring(expected), tostring(actual)), 2) end
end

dofile('config.lua')

local commands = {}
local responses = {}
local events = {}
local existenceChecks = 0
local networkChecks = 0
local waits = 0
local grantedKeys = {}
local createdVehicles = {}
local registeredPlates = {}
local currentVehicle = 201

local locale = dofile('locales/en.lua')

Kora = {
    -- Resolves 'group.key' against the real English locale so the tests also
    -- prove that every key the commands use exists.
    lang = function(key, ...)
        local group, name = key:match('^(%w+)%.(.+)$')
        local text = group and locale[group] and locale[group][name]
        assert(text, ('missing locale key %s'):format(key))
        return select('#', ...) > 0 and text:format(...) or text
    end,
    lookup = {
        vehicle = function(hash) return hash == 123 and {} or nil end,
        model = function(hash)
            if hash == 123 then return { namespace = 'vehicle', name = 'adder' } end
            if hash == 456 then return { namespace = 'ped' } end
        end,
    },
    commands = {
        add = function(name, description, arguments, required, handler, options)
            commands[name] = {
                description = description, arguments = arguments, required = required,
                handler = handler, options = options,
            }
        end,
    },
    shared = {
        get = function(kind, model)
            return kind == 'vehicles' and model == 'adder' and { model = model } or nil
        end,
    },
}

exports = {
    kora_core = {
        createVehicle = function(_, citizenid, model, plate, job)
            createdVehicles[#createdVehicles + 1] = {
                citizenid = citizenid, model = model, plate = plate, job = job,
            }
            return true
        end,
        getByPlate = function(_, plate) return registeredPlates[plate] end,
    },
    kora_vehiclekeys = {
        giveKeys = function(_, target, plate, override)
            grantedKeys[#grantedKeys + 1] = { target = target, plate = plate, override = override }
            return true
        end,
    },
}

Admin = {
    checkLevel = function() return true end,
    respond = function(_, ok, message)
        responses[#responses + 1] = { ok = ok, message = message }
    end,
    log = function() end,
    resolveTarget = function(_, id)
        return tonumber(id), { name = 'Target', citizenid = 'CID123' }
    end,
}

function GetPlayerPed() return 101 end
function GetEntityCoords() return { x = 10, y = 20, z = 30 } end
function GetEntityHeading() return 90 end
function GetPlayerRoutingBucket() return 0 end
function GetHashKey() return 123 end
function joaat(model)
    if model == 'ped_model' then return 456 end
    if model == 'invalid_model' then return 789 end
    if model == 'streamed_car' then return 790 end
    return 123
end

-- Streamed addon models only the game client knows (kora_admin:isVehicleModel).
local clientModels = { [790] = true }
local modelChecks = {}
Kora.callback = {
    trigger = function(target, name, hash)
        modelChecks[#modelChecks + 1] = { target = target, name = name, hash = hash }
        return clientModels[hash] == true
    end,
}
-- Key grants go through kora_lib's bridge to kora_vehiclekeys.
Kora.bridge = {
    giveKeys = function(target, plate, override)
        return exports.kora_vehiclekeys.giveKeys(nil, target, plate, override)
    end,
    sendNotify = function() end,
}
function GetPlayerName(src) return type(src) == 'number' and src > 0 and ('Player' .. src) or nil end
function CreateThread(fn) fn() end
IsModelInCdimage, IsModelAVehicle = nil, nil
function CreateVehicle() return 201 end
function DoesEntityExist()
    existenceChecks = existenceChecks + 1
    return existenceChecks >= 3
end
function Wait()
    waits = waits + 1
end
function SetEntityRoutingBucket() end
function NetworkGetNetworkIdFromEntity()
    networkChecks = networkChecks + 1
    return networkChecks >= 3 and 301 or 0
end
function GetVehicleNumberPlateText() return 'ADMIN 1' end
function GetVehiclePedIsIn() return currentVehicle end
function GetEntityModel() return 123 end
function GetPedInVehicleSeat() return 101 end
function DeleteEntity() error('the eventually ready vehicle must not be deleted') end
function TriggerClientEvent(name, target, ...)
    events[#events + 1] = { name = name, target = target, args = { ... } }
end

dofile('server/command_registry.lua')
dofile('server/commands/vehicle.lua')
dofile('server/commands/entities.lua')

test('car waits for server entity and network registration before succeeding', function()
    equal(commands.car.required, true, '/car should require a model')
    equal(commands.car.arguments[1].name, 'model', '/car model argument')
    equal(commands.car.options.permission, 'admin', '/car permission')
    commands.car.handler(7, { 'adder' })

    equal(waits, 4, 'the command should wait for both readiness stages')
    equal(responses[#responses].ok, true, 'a spawned vehicle must report success')
    equal(responses[#responses].message, 'Spawned adder', 'success message')
    equal(events[#events].name, 'kora_admin:client:enterVehicle', 'warp event')
    equal(events[#events].target, 7, 'warp target')
    equal(events[#events].args[1], 301, 'registered network id')
    equal(grantedKeys[#grantedKeys].target, 7, 'spawn recipient receives the keys')
    equal(grantedKeys[#grantedKeys].plate, 'ADMIN 1', 'spawned vehicle plate is granted')
    equal(grantedKeys[#grantedKeys].override, true, 'admin grants work when ordinary temporary keys are disabled')
end)

test('givekeys is left to kora_vehiclekeys', function()
    equal(commands.givekeys, nil, 'kora_admin must not register /givekeys')
end)

test('givevehicle creates a persistent personal garage vehicle', function()
    commands.givevehicle.handler(7, { '12', 'adder', 'staff01' })

    equal(commands.givevehicle.options.permission, 'admin', '/givevehicle permission')
    equal(createdVehicles[#createdVehicles].citizenid, 'CID123', 'vehicle owner')
    equal(createdVehicles[#createdVehicles].model, 'adder', 'vehicle model')
    equal(createdVehicles[#createdVehicles].plate, 'STAFF01', 'normalised plate')
    equal(createdVehicles[#createdVehicles].job, nil, 'personal vehicles have no job owner')
    equal(responses[#responses].ok, true, 'persistent grant must report success')
end)

test('givevehicle rejects invalid plates before persistence', function()
    local createdBefore = #createdVehicles
    commands.givevehicle.handler(7, { '12', 'adder', 'BAD-PLATE' })

    equal(#createdVehicles, createdBefore, 'invalid plate must not reach persistence')
    equal(responses[#responses].ok, false, 'invalid plate must report failure')
end)

test('ownveh saves the vehicle you are in to your own garage', function()
    equal(commands.ownveh.options.permission, 'admin', '/ownveh permission')
    local createdBefore, keysBefore = #createdVehicles, #grantedKeys
    commands.ownveh.handler(7, {})

    equal(#createdVehicles, createdBefore + 1, 'the vehicle must be persisted once')
    equal(createdVehicles[#createdVehicles].citizenid, 'CID123', 'the caller owns the vehicle')
    equal(createdVehicles[#createdVehicles].model, 'adder', 'model comes from the live entity')
    equal(createdVehicles[#createdVehicles].plate, 'ADMIN 1', 'plate comes from the live entity')
    equal(#grantedKeys, keysBefore + 1, 'the owner receives keys')
    equal(responses[#responses].ok, true, 'ownership must report success')
end)

test('ownveh refuses when not in a vehicle or when the plate is registered', function()
    local createdBefore = #createdVehicles
    registeredPlates['ADMIN 1'] = { citizenid = 'CID123' }
    commands.ownveh.handler(7, {})
    equal(#createdVehicles, createdBefore, 'a registered plate must not be persisted again')
    equal(responses[#responses].ok, false, 'a registered plate must report failure')

    registeredPlates['ADMIN 1'] = nil
    currentVehicle = 0
    commands.ownveh.handler(7, {})
    currentVehicle = 201
    equal(#createdVehicles, createdBefore, 'no vehicle means nothing to persist')
    equal(responses[#responses].ok, false, 'on foot must report failure')
end)

test('model lookup supports addon vehicles and rejects unknown models', function()
    commands.givevehicle.handler(7, { '12', 'addon_car', 'ADDON1' })
    equal(responses[#responses].ok, true, 'addon model succeeds without client natives')
    equal(createdVehicles[#createdVehicles].model, 'addon_car', 'addon model is retained')
    local before = #createdVehicles
    commands.givevehicle.handler(7, { '12', 'invalid_model', 'BAD1' })
    equal(responses[#responses].ok, false, 'unknown models fail')
    equal(#createdVehicles, before, 'unknown models are not persisted')
    commands.entity.handler(7, { 'ped_model' })
    equal(responses[#responses].ok, true, 'ped models are supported')
    equal(events[#events].name, 'kora_admin:client:spawnEntity', 'entity creation stays on the recipient')
    commands.entity.handler(7, { 'addon_car' })
    equal(responses[#responses].ok, false, 'vehicle models use vehicle commands')
    commands.entity.handler(7, { 'invalid_model' })
    equal(responses[#responses].ok, false, 'unknown entity models fail')
end)

test('vehkeys grants keys to the vehicle the target, else the admin, is in', function()
    equal(commands.vehkeys.options.permission, 'admin', '/vehkeys permission')
    equal(commands.vehkeys.required, false, '/vehkeys id is optional')
    local before = #grantedKeys
    commands.vehkeys.handler(7, { '12' })
    equal(#grantedKeys, before + 1, 'keys are granted once')
    equal(grantedKeys[#grantedKeys].target, 12, 'the target receives the keys')
    equal(grantedKeys[#grantedKeys].override, true, 'admin grants use the privileged override')
    equal(responses[#responses].ok, true, 'grant reports success')
    equal(responses[#responses].message, 'Gave Target the keys to ADMIN 1', 'success message names player and plate')

    currentVehicle = 0
    commands.vehkeys.handler(7, {})
    currentVehicle = 201
    equal(#grantedKeys, before + 1, 'no vehicle means no grant')
    equal(responses[#responses].ok, false, 'no vehicle reports failure')
end)

test('a streamed addon model the server cannot see is accepted when the client has it', function()
    local before = #createdVehicles
    commands.givevehicle.handler(7, { '12', 'streamed_car', 'STRM1' })
    equal(responses[#responses].ok, true, 'a client-confirmed model succeeds')
    equal(#createdVehicles, before + 1, 'a client-confirmed model is persisted')
    equal(modelChecks[#modelChecks].target, 7, 'the admin client is asked')
    equal(modelChecks[#modelChecks].name, 'kora_admin:isVehicleModel', 'the model check callback')
    equal(modelChecks[#modelChecks].hash, 790, 'the client is asked about the model hash')

    commands.givevehicle.handler(0, { '12', 'streamed_car', 'STRM2' })
    equal(modelChecks[#modelChecks].target, 12, 'from the console the target client is asked')

    local checks = #modelChecks
    commands.car.handler(7, { 'adder' })
    equal(#modelChecks, checks, 'known models never ask the client')
end)

print(('-- %d passed, %d failed --'):format(passed, failed))
if failed > 0 then os.exit(1) end
