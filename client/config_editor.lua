-- kora_lib owns configuration data and persistence; this AppShell workspace is
-- kora_admin's permission-gated, in-game presentation layer.

local catalog = {}
local selected

local function copy(value, seen)
    if type(value) ~= 'table' then
        return value
    end
    seen = seen or {}
    if seen[value] then
        return seen[value]
    end
    local out = {}
    seen[value] = out
    for key, child in pairs(value) do
        out[copy(key, seen)] = copy(child, seen)
    end
    return out
end

local function pathId(path)
    return table.concat(path, '\31')
end

local function displayPath(path)
    return table.concat(path, '.')
end

local function schemaLeaves(schema, configured, running, out)
    if type(schema) ~= 'table' or schema.sensitive then
        return
    end
    if schema.kind == 'object' then
        for key, child in pairs(schema.fields or {}) do
            schemaLeaves(child, configured and configured[key], running and running[key], out)
        end
        return
    end
    out[#out + 1] = { schema = schema, configured = configured, running = running }
end

local function displayValue(value)
    if type(value) == 'table' then
        local ok, encoded = pcall(json.encode, value)
        return ok and encoded or '[complex value]'
    end
    if value == nil then
        return 'Default / nil'
    end
    return tostring(value)
end

local function valuesEqual(left, right)
    if type(left) ~= type(right) then
        return false
    end
    if type(left) ~= 'table' then
        return left == right
    end
    for key, value in pairs(left) do
        if not valuesEqual(value, right[key]) then
            return false
        end
    end
    for key in pairs(right) do
        if left[key] == nil then
            return false
        end
    end
    return true
end

local function fieldFor(setting)
    local schema, value = setting.schema, setting.configured
    if schema.kind == 'boolean' then
        return {
            {
                id = 'value',
                label = schema.label,
                description = schema.description,
                type = 'checkbox',
                default = value == true,
            },
        }
    end
    if schema.kind == 'number' or schema.kind == 'integer' then
        return {
            {
                id = 'value',
                label = schema.label,
                description = schema.description,
                type = 'number',
                default = value,
                min = schema.min,
                max = schema.max,
                step = schema.step or (schema.kind == 'integer' and 1 or 0.1),
                required = true,
            },
        }
    end
    if schema.kind == 'enum' then
        local options = {}
        for _, option in ipairs(schema.options or {}) do
            options[#options + 1] = type(option) == 'table'
                    and { value = option.value, label = option.label or tostring(option.value) }
                or { value = option, label = tostring(option) }
        end
        return {
            {
                id = 'value',
                label = schema.label,
                description = schema.description,
                type = 'select',
                default = value,
                options = options,
                required = true,
            },
        }
    end
    if schema.kind == 'vector2' or schema.kind == 'vector3' or schema.kind == 'vector4' then
        local fields, names = {}, { 'x', 'y', 'z', 'w' }
        local count = schema.kind == 'vector2' and 2 or schema.kind == 'vector3' and 3 or 4
        for index = 1, count do
            local key = names[index]
            fields[#fields + 1] = {
                id = key,
                label = key:upper(),
                type = 'number',
                default = value and value[key] or 0,
                required = true,
                step = 0.01,
            }
        end
        return fields
    end
    local text = type(value) == 'string' and value or json.encode(value)
    return {
        {
            id = 'value',
            label = schema.label,
            description = schema.description or Kora.lang('ui.structured_json'),
            type = (schema.kind == 'string' or schema.kind == 'color') and 'text' or 'textarea',
            default = text,
            minLength = schema.minLength,
            maxLength = schema.maxLength,
            pattern = schema.kind == 'color' and '^#%x%x%x%x%x%x$' or schema.pattern,
            required = schema.kind ~= 'optional',
        },
    }
end

local function inputValue(setting, values)
    local kind = setting.schema.kind
    if kind == 'vector2' or kind == 'vector3' or kind == 'vector4' then
        local out = { x = values.x, y = values.y }
        if kind ~= 'vector2' then
            out.z = values.z
        end
        if kind == 'vector4' then
            out.w = values.w
        end
        return out
    end
    if
        kind == 'string'
        or kind == 'color'
        or kind == 'boolean'
        or kind == 'number'
        or kind == 'integer'
        or kind == 'enum'
    then
        return values.value
    end
    if values.value == '' and kind == 'optional' then
        return nil
    end
    local ok, decoded = pcall(json.decode, values.value or '')
    assert(ok and decoded ~= nil, Kora.lang('error.invalid_json'))
    return decoded
end

local function resourceRows()
    local rows = {}
    for _, entry in ipairs(catalog) do
        rows[#rows + 1] = { id = entry.resource, resource = entry.resource, fields = Kora.lang('ui.open_editor') }
    end
    return rows
end

local function baseDefinition()
    return {
        id = 'kora_admin:config',
        title = Kora.lang('title.configuration'),
        description = Kora.lang('ui.config_description'),
        icon = 'settings',
        footer = Kora.lang('ui.config_footer'),
        defaultView = 'resources',
        navigation = {
            {
                id = 'resources',
                label = Kora.lang('ui.resources'),
                icon = 'boxes',
                content = {
                    title = Kora.lang('ui.registered_resources'),
                    description = Kora.lang('ui.registered_resources_description'),
                    blocks = {
                        {
                            id = 'config-resources',
                            type = 'table',
                            searchable = true,
                            pageSize = 18,
                            columns = {
                                { key = 'resource', label = Kora.lang('ui.resources'), sortable = true },
                                { key = 'fields', label = Kora.lang('ui.configuration') },
                            },
                            rows = resourceRows(),
                            empty = Kora.lang('ui.no_registered_config'),
                            action = 'config:resource',
                            idKey = 'id',
                        },
                    },
                },
            },
        },
    }
end

local function addSettingsView(definition, entry)
    local leaves = {}
    schemaLeaves(entry.schema, entry.configured, entry.values, leaves)
    table.sort(leaves, function(a, b)
        return displayPath(a.schema.path) < displayPath(b.schema.path)
    end)
    local rows = {}
    for _, setting in ipairs(leaves) do
        local pending = not setting.schema.live and not valuesEqual(setting.configured, setting.running)
        rows[#rows + 1] = {
            id = pathId(setting.schema.path),
            path = displayPath(setting.schema.path),
            value = displayValue(setting.configured),
            status = {
                label = setting.schema.live and Kora.lang('ui.applies_now') or pending and Kora.lang(
                    'ui.saved_restart_needed'
                ) or Kora.lang('ui.restart_required'),
                badge = true,
                tone = setting.schema.live and 'success' or 'warning',
            },
            scope = setting.schema.scope,
        }
    end
    definition.navigation[#definition.navigation + 1] = {
        id = 'settings',
        label = entry.resource,
        icon = 'sliders-horizontal',
        content = {
            title = entry.resource,
            description = Kora.lang('ui.settings_description'),
            blocks = {
                {
                    id = 'config-settings',
                    type = 'table',
                    searchable = true,
                    pageSize = 20,
                    columns = {
                        { key = 'path', label = Kora.lang('ui.setting'), sortable = true },
                        { key = 'value', label = Kora.lang('ui.saved_value') },
                        { key = 'scope', label = Kora.lang('ui.scope') },
                        { key = 'status', label = Kora.lang('ui.effect') },
                    },
                    rows = rows,
                    empty = Kora.lang('ui.no_editable_settings'),
                    action = 'config:setting',
                    idKey = 'id',
                },
            },
        },
    }
end

local function addSelectedView(definition, setting)
    local status = setting.schema.live and Kora.lang('ui.config_live_status') or Kora.lang('ui.config_restart_status')
    definition.navigation[#definition.navigation + 1] = {
        id = 'edit',
        label = Kora.lang('ui.edit'),
        icon = 'pencil',
        content = {
            title = setting.schema.label,
            description = Kora.lang(
                'ui.scope_description',
                setting.schema.description or displayPath(setting.schema.path),
                setting.schema.scope,
                status
            ),
            blocks = {
                {
                    id = 'config-edit-details',
                    type = 'details',
                    columns = 2,
                    items = {
                        { label = Kora.lang('ui.saved_value'), value = displayValue(setting.configured) },
                        { label = Kora.lang('ui.running_value'), value = displayValue(setting.running) },
                    },
                },
            },
            actions = {
                {
                    id = 'config:save',
                    label = Kora.lang('ui.save_setting'),
                    icon = 'save',
                    variant = 'primary',
                    fields = fieldFor(setting),
                    confirm = setting.schema.live and nil or Kora.lang('ui.save_confirmation'),
                },
                {
                    id = 'config:reset',
                    label = Kora.lang('ui.reset_default'),
                    icon = 'rotate-ccw',
                    variant = 'outline',
                    confirm = Kora.lang('ui.reset_confirmation'),
                },
                { id = 'config:back', label = Kora.lang('ui.back_settings'), icon = 'arrow-left', variant = 'ghost' },
            },
        },
    }
end

local function openEditor()
    local result, err = Kora.callback.trigger('kora_admin:configCatalog')
    if not result then
        return Kora.bridge.sendNotify({ type = 'error', message = err or Kora.lang('ui.config_load_failed') })
    end
    catalog = result
    selected = nil

    local definition = baseDefinition()
    definition.onAction = function(action, context)
        if action == 'config:resource' then
            local entry, readError = Kora.callback.trigger('kora_admin:configRead', context.itemId)
            if not entry then
                error(readError or Kora.lang('error.config_read_failed'))
            end
            selected = { entry = entry }
            local updated = baseDefinition()
            addSettingsView(updated, entry)
            return { update = { navigation = updated.navigation }, navigate = { viewId = 'settings' } }
        end
        if action == 'config:setting' and selected and selected.entry then
            local leaves = {}
            schemaLeaves(selected.entry.schema, selected.entry.configured, selected.entry.values, leaves)
            for _, setting in ipairs(leaves) do
                if pathId(setting.schema.path) == context.itemId then
                    selected.setting = setting
                    local updated = baseDefinition()
                    addSettingsView(updated, selected.entry)
                    addSelectedView(updated, setting)
                    return { update = { navigation = updated.navigation }, navigate = { viewId = 'edit' } }
                end
            end
            error(Kora.lang('error.setting_unavailable'))
        end
        if action == 'config:back' and selected and selected.entry then
            local updated = baseDefinition()
            addSettingsView(updated, selected.entry)
            return { update = { navigation = updated.navigation }, navigate = { viewId = 'settings' } }
        end
        if
            (action == 'config:save' or action == 'config:reset')
            and selected
            and selected.setting
            and selected.entry
        then
            local request = {
                resource = selected.entry.resource,
                path = selected.setting.schema.path,
                revision = selected.entry.revision,
            }
            local response, requestError
            if action == 'config:save' then
                request.value = inputValue(selected.setting, context.value or {})
                response, requestError = Kora.callback.trigger('kora_admin:configCommit', request)
            else
                response, requestError = Kora.callback.trigger('kora_admin:configReset', request)
            end
            if not response or not response.ok then
                error((response and response.error) or requestError or Kora.lang('error.config_change_failed'))
            end
            Kora.bridge.sendNotify({
                type = 'success',
                message = response.applied and Kora.lang('ui.config_updated') or Kora.lang('ui.config_saved_restart'),
            })
            local refreshed, refreshError = Kora.callback.trigger('kora_admin:configRead', selected.entry.resource)
            if not refreshed then
                error(refreshError or Kora.lang('error.config_refresh_failed'))
            end
            selected.entry = refreshed
            local leaves = {}
            schemaLeaves(refreshed.schema, refreshed.configured, refreshed.values, leaves)
            for _, setting in ipairs(leaves) do
                if pathId(setting.schema.path) == pathId(request.path) then
                    selected.setting = setting
                    break
                end
            end
            local updated = baseDefinition()
            addSettingsView(updated, refreshed)
            addSelectedView(updated, selected.setting)
            return { update = { navigation = updated.navigation }, navigate = { viewId = 'edit' } }
        end
        error(Kora.lang('error.config_action_unavailable'))
    end
    Kora.nui.registerApp(definition)
    Kora.nui.openApp('kora_admin:config')
end

RegisterNetEvent('kora_admin:client:configOpened', openEditor)
