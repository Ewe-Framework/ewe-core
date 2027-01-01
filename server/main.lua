local sessions, online, available = {}, {}, false
local spawn = Config.Spawn
EWE = { Sessions = sessions, Characters = {} }

exports('RegisterInventoryProvider',function(fields)
    local owner=GetInvokingResource()
    if not owner or (EWE.Inventory and EWE.Inventory~=owner) then return false end
    EWE.Inventory,EWE.EquipmentFields=owner,fields or {}
    GlobalState.eweEquipmentFields=EWE.EquipmentFields
    return true
end)
exports('GetInventoryProvider',function() return EWE.Inventory end)
AddEventHandler('onResourceStop',function(owner)
    if owner==EWE.Inventory then
        EWE.Inventory,EWE.EquipmentFields=nil,nil
        GlobalState.eweEquipmentFields=nil
    end
end)

MySQL.ready(function()
    for statement in LoadResourceFile(GetCurrentResourceName(), 'sql/schema.sql'):gmatch('([^;]+);') do
        MySQL.query.await(statement)
    end
    EWE.CitizenIDs.start()
    EWE.Services.start()
    available = true
    EWE.StorageReady = true
    print('EWE storage ready')
end)

local function send(s, event, ...)
    if sessions[s.src] == s then TriggerClientEvent('ewe:session',s.src,event,...) end
end

EWE.Send = send

local function connect(s)
    local id = GetPlayerIdentifierByType(s.src, Config.Identifier)
    if not id then return DropPlayer(s.src,'Required account identifier missing.') end
    if online[id] and online[id] ~= s then return DropPlayer(s.src,'Account already connected.') end
    s.identifier, online[id] = id, s
    local ids = GetPlayerIdentifiers(s.src)
    s.bucket = s.bucket or GetPlayerRoutingBucket(s.src)
    s.selectionBucket=spawn.BucketBase+s.src
    SetPlayerRoutingBucket(s.src,s.selectionBucket)
    TriggerEvent('ewe:characters:selecting',s.src,s.selectionBucket)
    MySQL.query.await('INSERT INTO ewe_accounts (primary_identifier) VALUES (?) ON DUPLICATE KEY UPDATE last_connected=CURRENT_TIMESTAMP',{id})
    s.account = MySQL.scalar.await('SELECT id FROM ewe_accounts WHERE primary_identifier=?',{id})
    for _,v in ipairs(ids) do
        local kind = v:match('^([^:]+):')
        if kind == 'fivem' or kind == 'license' or kind == 'license2' or kind == 'steam' or kind == 'discord' then
            MySQL.query.await('INSERT IGNORE INTO ewe_identifiers (account_id,identifier) VALUES (?,?)',{s.account,v})
        end
    end
    if not IsPlayerAceAllowed(s.src,Config.OwnerAce) then
        local denial = EWE.BanMessage(id)
        if sessions[s.src] ~= s then return end
        if denial then return DropPlayer(s.src,denial) end
    end
    EWE.LoadAccess(s)
    EWE.Characters.List(s)
end

local function handle(s, action, data)
    if action == 'open' and not s.account then return connect(s) end
    return EWE.Characters.Handle(s, action, data)
end

RegisterNetEvent('ewe:request',function(action,data)
    local src = source
    if not available then return TriggerClientEvent('ewe:session',src,'waiting') end
    if type(data) ~= 'table' or type(action) ~= 'string' then return end
    local s = sessions[src]
    if not s then
        if action ~= 'open' then return end
        s = { src=src, state='loading' }
        sessions[src] = s
        EWE.RefreshCommands(src)
    end
    if s.busy or (s.next and GetGameTimer()<s.next) then return send(s,'busy') end
    s.busy, s.next = true, GetGameTimer()+150
    local ok,err = pcall(handle,s,action,data)
    s.busy = false
    if not ok then
        print(('EWE session %d failed: %s'):format(src,err))
        if s.state=='spawning' or s.state=='loading' then
            if sessions[src]==s then DropPlayer(src,'EWE could not load your session. Please reconnect.') end
        else
            send(s,'error','Unable to complete request. Try again.','REQUEST_FAILED')
        end
    end
end)

AddEventHandler('playerDropped',function()
    local s = sessions[source]
    if not s then return end
    TriggerEvent('ewe:player:leaving',s.src,s.current and s.current.id)
    sessions[source] = nil
    if s.identifier and online[s.identifier]==s then online[s.identifier]=nil end
    EWE.Characters.Save(s)
end)
AddEventHandler('onResourceStop',function(name)
    if name ~= GetCurrentResourceName() then return end
    for _,s in pairs(sessions) do
        EWE.Characters.Save(s)
        if s.bucket then SetPlayerRoutingBucket(s.src,s.bucket) end
    end
end)

exports('GetSelectionBuckets',function()
    local result={}
    for src,s in pairs(sessions) do
        if s.selectionBucket then result[src]=s.selectionBucket end
    end
    return result
end)

exports('GetAccountId',function(src) return sessions[src] and sessions[src].account end)
