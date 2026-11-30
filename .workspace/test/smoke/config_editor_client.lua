local testLang = dofile('.workspace/test/support/lang.lua')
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
    if actual ~= expected then
        error(('%s (expected %s, got %s)'):format(message, tostring(expected), tostring(actual)), 2)
    end
end

local function truthy(value, message)
    if not value then error(message, 2) end
end

dofile('config.lua')

-- Kora.lang stand-in: the English text from locales/en.lua, formatted the way kora_lib does.
local enLocale = dofile('locales/en.lua')
local function lang(key, ...)
    local value = enLocale
    for part in key:gmatch('[^.]+') do value = type(value) == 'table' and value[part] or nil end
    if type(value) ~= 'string' then return key end
    if select('#', ...) == 0 then return value end
    local ok, text = pcall(string.format, value, ...)
    return ok and text or value
end

local definition, netEvents, notifications, committed = nil, {}, {}, nil
local entry = {
    resource = 'sample', revision = 2,
    schema = {
        kind = 'object', fields = {
            enabled = { kind = 'boolean', path = { 'enabled' }, label = 'Enabled', scope = 'client', live = true },
            interval = { kind = 'integer', path = { 'interval' }, label = 'Interval', scope = 'server', live = false },
        },
    },
    configured = { enabled = true, interval = 10 },
    values = { enabled = false, interval = 10 },
}

Kora = { lang = testLang,
    callback = {
        trigger = function(name, request)
            if name == 'kora_admin:configCatalog' then return { { resource = 'sample' } } end
            if name == 'kora_admin:configRead' then return entry end
            if name == 'kora_admin:configCommit' then
                committed = request
                return { ok = true, applied = true, revision = 3 }
            end
            error('unexpected callback ' .. name)
        end,
    },
    notify = { send = function(payload) notifications[#notifications + 1] = payload end },
    lang = lang,
    nui = {
        registerApp = function(value) definition = value end,
        openApp = function() end,
    },
}
json = {
    encode = function() return '{}' end,
    decode = function() return {} end,
}
function RegisterNetEvent(name, handler)
    if handler then netEvents[name] = handler end
end

dofile('client/config_editor.lua')
netEvents['kora_admin:client:configOpened']()

test('the workspace lists registered resources and status labels', function()
    equal(definition.id, 'kora_admin:config', 'workspace id')
    equal(definition.navigation[1].content.blocks[1].rows[1].resource, 'sample', 'registered resource')

    local result = definition.onAction('config:resource', { itemId = 'sample' })
    local rows = result.update.navigation[2].content.blocks[1].rows
    equal(rows[1].status.label, 'Applies now', 'live field label')
    equal(rows[2].status.label, 'Restart required', 'restart field label')
    equal(rows[1].scope, 'client', 'client-only field scope')
    equal(rows[2].scope, 'server', 'server-only field scope')
end)

test('the editor shows saved and running values, then commits through kora_admin', function()
    definition.onAction('config:resource', { itemId = 'sample' })
    local result = definition.onAction('config:setting', { itemId = 'enabled' })
    local details = result.update.navigation[3].content.blocks[1].items
    equal(details[1].value, 'true', 'saved value')
    equal(details[2].value, 'false', 'running value')

    definition.onAction('config:save', { value = { value = false } })
    truthy(committed, 'save request')
    equal(committed.resource, 'sample', 'commit resource')
    equal(committed.path[1], 'enabled', 'commit path')
    equal(committed.value, false, 'commit value')
    equal(notifications[#notifications].message, 'Configuration updated live.', 'live confirmation')
end)

test('restart-required rows distinguish an unapplied saved value', function()
    entry.configured.interval = 20
    entry.values.interval = 10
    definition.onAction('config:resource', { itemId = 'sample' })
    local rows = definition.onAction('config:resource', { itemId = 'sample' }).update.navigation[2].content.blocks[1].rows
    equal(rows[2].status.label, 'Saved; restart needed', 'pending restart label')
end)

print(('kora_admin config editor client: %d passed, %d failed'):format(passed, failed))
if failed > 0 then os.exit(1) end
