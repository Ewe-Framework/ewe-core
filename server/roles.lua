local editable,keys = {},{}
for key in pairs(Config.Permissions) do
    keys[key] = true
    if key ~= 'ManageRoles' and key ~= 'ManagePermissions' then editable[key] = true end
end
local writing = {}
local roles = { player={Rank=1,Permissions={}}, owner={Rank=0,Permissions={}} }

exports('GetPermissionRegistry',function()
    local result = {}
    for key in pairs(editable) do result[key] = Config.Permissions[key] end
    return result
end)

for name,definition in pairs(Config.Roles or {}) do
    local rank = definition.Rank
    if roles[name] then
        rank = roles[name].Rank
    else
        assert(math.type(rank) == 'integer' and rank > 0 and rank < math.maxinteger, 'Invalid Rank for '..name)
        roles.player.Rank = math.max(roles.player.Rank, rank + 1)
    end
    roles[name] = {Title=definition.Title, Rank=rank, Permissions=definition.Permissions or {}}
    for key in pairs(roles[name].Permissions) do keys[key] = true end
end

function EWE.LoadAccess(s)
    local row = MySQL.single.await('SELECT role_name, overrides_json FROM ewe_account_roles WHERE account_id=?',{s.account})
    s.role = row and row.role_name or 'player'
    s.overrides = row and json.decode(row.overrides_json) or {}
    -- Retired permissions must not invalidate a later role-only edit.
    for key in pairs(s.overrides) do
        if not editable[key] then s.overrides[key]=nil end
    end
end

local function role(src)
    local s = EWE.Sessions[src]
    if not s or not s.overrides then return end
    if IsPlayerAceAllowed(src,Config.OwnerAce) then return 'owner' end
    if s.role ~= 'owner' and roles[s.role] then return s.role end
    return 'player'
end

local function allowed(src,key)
    local name = role(src)
    if not name or type(key) ~= 'string' or key == '' then return false end
    local value = roles[name].Permissions[key]
    if name == 'owner' then return value ~= false end
    local override = EWE.Sessions[src].overrides[key]
    if editable[key] and override ~= nil then return override == true end
    return value == true
end

exports('GetRole',role)
exports('GetRoleTitle',function(src)
    local definition = roles[role(src)]
    return definition and definition.Title
end)
exports('HasPermission',allowed)
EWE.HasPermission = allowed
exports('GetPermissions',function(src)
    local result = {}
    for key in pairs(keys) do result[key] = allowed(src,key) end
    return result
end)

local hierarchyKeys = {
    ViewIdentifiers='ViewIdentifiers',
    ManageRoles='Roles', ManagePermissions='Permissions', ManageInventory='ManageInventory',
    WarnPlayer='Warn', KickPlayer='Kick', BanPlayer='Ban', FreezePlayer='Freeze',
    KillPlayer='Kill', SpectatePlayer='Spectate', HealPlayer='Heal', TeleportPlayer='Teleport'
}

exports('GetRoleRank',function(src)
    local definition = roles[role(src)]
    return definition and definition.Rank
end)

local function inRange(actorRole,targetRole,key)
    return roles[actorRole].Rank < roles[targetRole].Rank
        or (key ~= nil and Config.HierarchyPermissions[hierarchyKeys[key]] == true)
end

local function canManage(actor,target,key)
    local a,b = role(actor),role(target)
    if not a or not b then return false end
    if key == nil then return inRange(a,b) end
    if not hierarchyKeys[key] or not allowed(actor,key) then return false end
    if key == 'ManageRoles' or key == 'ManagePermissions' then
        if b == 'owner' or EWE.Sessions[actor].account == EWE.Sessions[target].account
            or not allowed(actor,'ManageRoles') then return false end
    elseif key == 'BanPlayer' and b == 'owner' then
        return false
    elseif actor == target then
        return true
    end
    return inRange(a,b,key)
end
EWE.CanManagePlayer = canManage
exports('CanManagePlayer',canManage)
exports('GetTargetPermissions',function(actor,target)
    local result = {}
    for key in pairs(hierarchyKeys) do
        if canManage(actor,target,key) then result[key] = true end
    end
    return result
end)

local function canAssign(actor,name)
    if name == 'owner' or not roles[name] or not allowed(actor,'ManageRoles')
        or not inRange(role(actor),name,'ManageRoles') then return false end
    for key,value in pairs(roles[name].Permissions) do
        if value == true and not allowed(actor,key) then return false end
    end
    return true
end
exports('CanAssignRole',canAssign)

exports('GetRoleRoster',function(actor)
    if not allowed(actor,'ManageRoles') then return end
    local players,options = {},{}
    for key,definition in pairs(roles) do
        if canAssign(actor,key) then
            options[key] = { title=definition.Title, defaults=definition.Permissions }
        end
    end
    for src,s in pairs(EWE.Sessions) do
        local name = role(src)
        local canRole = canManage(actor,src,'ManageRoles')
        local canPerm = canManage(actor,src,'ManagePermissions')
        if s.state == 'ready' and (canRole or canPerm) then
            players[#players+1] = {
                id=src, account=s.account, name=GetPlayerName(src), role=name, overrides=s.overrides,
                canRole=canRole, canPerm=canPerm,
                current={title=roles[name].Title,defaults=roles[name].Permissions}
            }
        end
    end
    table.sort(players,function(a,b) return a.id < b.id end)
    return { players=players, roles=options, managePermissions=allowed(actor,'ManagePermissions') }
end)

exports('SetAccountRole',function(actor,target,account,name,changes)
    local s = EWE.Sessions[target]
    if not allowed(actor,'ManageRoles') or not s or s.state ~= 'ready'
        or s.account ~= account or writing[account] or writing[EWE.Sessions[actor].account]
        or not roles[name] or type(changes) ~= 'table' then return false end

    local changingRole = name ~= role(target)
    local canPerm = canManage(actor,target,'ManagePermissions')
    if changingRole and (not canManage(actor,target,'ManageRoles') or not canAssign(actor,name)) then
        return false
    end
    local overrides = {}
    if not canPerm then
        if not changingRole or next(changes) then return false end
        overrides = s.overrides
    else
        -- Preserve hidden overrides, including denials omitted from the editor.
        for key,value in pairs(s.overrides) do
            if not allowed(actor,key) then overrides[key] = value end
        end
        for key,value in pairs(changes) do
            if not editable[key] or type(value) ~= 'boolean' or not allowed(actor,key) then return false end
            overrides[key] = value
        end
        -- A promotion must not bypass the separate permission hierarchy.
        if not inRange(role(actor),name,'ManagePermissions') then
            for key in pairs(editable) do
                if overrides[key] ~= s.overrides[key] then return false end
            end
        end
    end

    local actorAccount = EWE.Sessions[actor].account
    local encoded = json.encode(overrides)
    writing[account] = true
    local ok,result = pcall(function()
        return MySQL.update.await([[
            INSERT INTO ewe_account_roles (account_id, role_name, overrides_json) VALUES (?, ?, ?)
            ON DUPLICATE KEY UPDATE role_name=VALUES(role_name), overrides_json=VALUES(overrides_json)
        ]],{account,name,encoded})
    end)
    writing[account] = nil
    if not ok or result == nil then
        print(('EWE role update failed for account %d: %s'):format(account,result))
        return false
    end
    for src,current in pairs(EWE.Sessions) do
        if current.account == account then
            current.role,current.overrides = name,overrides
            EWE.RefreshCommands(src)
            TriggerClientEvent('ewe:admin:changed',src)
        end
    end
    TriggerEvent('ewe:accessChanged',actor,target)
    print(('EWE account %d set account %d to %s %s'):format(actorAccount,account,name,encoded))
    return true
end)
