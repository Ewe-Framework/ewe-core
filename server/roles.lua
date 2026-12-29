local editable,keys = {},{}
for key in pairs(Config.Permissions) do
    keys[key] = true
    if key ~= 'ManageRoles' and key ~= 'ManagePermissions' then editable[key] = true end
end
local writing = {}
local roles = { player={Permissions={}}, owner={Permissions={}} }

exports('GetPermissionRegistry',function()
    local result = {}
    for key in pairs(editable) do result[key] = Config.Permissions[key] end
    return result
end)

for name,definition in pairs(Config.Roles or {}) do
    roles[name] = {Title=definition.Title, Permissions=definition.Permissions or {}}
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

-- Staff may restore the public default. Custom roles require their privileges.
local function canAssign(actor,name)
    if name == 'owner' or not roles[name] then return false end
    if name == 'player' or role(actor) == 'owner' then return true end
    for key,value in pairs(roles[name].Permissions) do
        if value == true and not allowed(actor,key) then return false end
    end
    return true
end

local function canEdit(actor,target)
    if not canAssign(actor,role(target)) then return false end
    if role(actor) == 'owner' then return true end
    for key in pairs(editable) do
        if EWE.Sessions[target].overrides[key] == true and not allowed(actor,key) then return false end
    end
    return true
end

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
        if s.state == 'ready' and canEdit(actor,src) then
            players[#players+1] = {
                id=src, account=s.account, name=GetPlayerName(src), role=name, overrides=s.overrides
            }
        end
    end
    table.sort(players,function(a,b) return a.id < b.id end)
    return { players=players, roles=options, managePermissions=allowed(actor,'ManagePermissions') }
end)

exports('SetAccountRole',function(actor,target,account,name,changes)
    local s = EWE.Sessions[target]
    if not allowed(actor,'ManageRoles') or not s or s.state ~= 'ready'
        or s.account ~= account or not canEdit(actor,target) or writing[account]
        or not canAssign(actor,name) or type(changes) ~= 'table' then return false end

    if not allowed(actor,'ManagePermissions') then
        -- A role-only edit must preserve existing account restrictions.
        changes = s.overrides
    end
    local overrides = {}
    for key,value in pairs(changes) do
        if not editable[key] or type(value) ~= 'boolean' then return false end
        if value and role(actor) ~= 'owner' and not allowed(actor,key) then return false end
        overrides[key] = value
    end
    -- Self-edits must not regain denied permissions by switching roles or clearing overrides.
    if actor==target then
        for key,value in pairs(roles[name].Permissions) do
            if value==true and overrides[key]~=false and not allowed(actor,key) then return false end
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
    print(('EWE account %d set account %d to %s %s'):format(actorAccount,account,name,encoded))
    return true
end)
