-- Keep one native dispatcher per name, even if the registering resource restarts.
local commands,registered = {},{}

local function canRun(src,command)
    local session = EWE.Sessions[src]
    return command and session and session.state == 'ready'
        and (not command.job or EWE.Jobs.command(src,command.job))
        and (command.permission == nil or EWE.HasPermission(src,command.permission))
end

function EWE.RefreshCommands(src)
    local suggestions = {}
    for name in pairs(registered) do
        local command = commands[name]
        suggestions['/'..name] = canRun(src,command) and command.suggestion or false
    end
    TriggerClientEvent('ewe:commands:sync',src,suggestions)
end

local queued = false
local function refreshAll()
    if queued then return end
    queued = true
    SetTimeout(0,function()
        queued = false
        for _,player in ipairs(GetPlayers()) do EWE.RefreshCommands(tonumber(player)) end
    end)
end

exports('RegisterCommand',function(name,options,handler)
    local owner = GetInvokingResource()
    assert(owner and type(name)=='string' and name:match('^[a-z0-9_%-]+$'),'Invalid command name')
    -- Cross-resource callbacks arrive as callable tables in CfxLua.
    assert(type(options)=='table' and (type(handler)=='function' or type(handler)=='table'),
        'Expected command options and a callback')
    assert(options.permission==nil or Config.Permissions[options.permission],'Unknown EWE permission')
    if options.Job then
        assert(type(options.Job)=='table' and EWE.Services.name(options.Job.Name),'Invalid job')
    end
    if commands[name] then return false end
    if not registered[name] then
        for _,entry in ipairs(GetRegisteredCommands()) do
            if entry.name:lower()==name then return false end
        end
        RegisterCommand(name,function(src,args,raw)
            local command = commands[name]
            if not canRun(src,command) then return end
            command.handler(src,args,raw)
        end,false)
        registered[name] = true
    end
    commands[name] = {owner=owner,handler=handler,permission=options.permission,job=options.Job,
        suggestion={help=options.help or '',params=options.params}}
    refreshAll()
    return true
end)

AddEventHandler('onResourceStop',function(resource)
    for name,command in pairs(commands) do
        if command.owner==resource then
            commands[name]=nil
            refreshAll()
        end
    end
end)
AddEventHandler('ewe:player:ready',function(src)
    EWE.Sessions[src].commandOwner=IsPlayerAceAllowed(src,Config.OwnerAce)
    EWE.RefreshCommands(src)
end)
RegisterNetEvent('chat:init',function() EWE.RefreshCommands(source) end)

-- Owner ACE changes bypass SetAccountRole. Only send updates when the ACE changes.
CreateThread(function()
    while true do
        Wait(1000)
        for src,session in pairs(EWE.Sessions) do
            if session.state=='ready' then
                local owner=IsPlayerAceAllowed(src,Config.OwnerAce)
                if owner~=session.commandOwner then
                    session.commandOwner=owner
                    EWE.RefreshCommands(src)
                end
            end
        end
    end
end)
