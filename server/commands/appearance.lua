-- Staff-opened appearance sessions for another player. kora_clothing owns the
-- one-use authorization and fitting-room lifecycle; kora_admin only resolves the
-- target, applies its admin permission gate, and audits the request.

local OPTS_ADMIN = { permission = 'admin', checkPermission = Admin.checkLevel, resource = 'kora_admin' }

local function addAppearanceCommand(name, label, service, labelKey)
    Admin.addCommand(
        name,
        ('Open the %s for a player'):format(label:lower()),
        { { name = 'id' } },
        true,
        function(source, args)
            local targetSrc, data, err = Admin.resolveTarget(source, args[1])
            if not targetSrc then
                return Admin.respond(source, false, err)
            end
            if GetResourceState('kora_clothing') ~= 'started' then
                return Admin.respond(source, false, Kora.lang('error.kora_clothing_is_not_running'))
            end

            local callOk, opened, openErr = pcall(function()
                return Kora.bridge.openAdminSession(targetSrc, service)
            end)
            if not callOk or not opened then
                return Admin.respond(
                    source,
                    false,
                    openErr or (callOk and Kora.lang('error.appearance_open_failed') or tostring(opened))
                )
            end

            Admin.log(source, name, data, { service = service })
            Admin.respond(source, true, Kora.lang('success.success_opened_s_for_s', Kora.lang(labelKey), data.name))
        end,
        OPTS_ADMIN
    )
end

addAppearanceCommand('clothingmenu', 'Clothing Menu', 'clothing', 'ui.clothing_menu')
addAppearanceCommand('barbermenu', 'Barber / Hairdresser', 'barber', 'ui.barber_hairdresser')
addAppearanceCommand('tattoomenu', 'Tattoo Menu', 'tattoo', 'ui.tattoo_menu')
