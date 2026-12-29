# ewe-core
Framework Core

## Player commands

Declare `dependency 'ewe-core'` in your manifest. Register commands in a server
script when your resource starts. Use a lowercase name without the slash.

```lua
local registered = exports['ewe-core']:RegisterCommand('staffcheck', {
    permission = 'ManageRoles',
    help = 'Check a player’s role',
    params = {{name = 'id', help = 'Player server ID'}}
}, function(src, args, raw)
    local id = tonumber(args[1])
    local role = id and exports['ewe-core']:GetRole(id)
    TriggerClientEvent('chat:addMessage', src, {args = {'Role', role or 'Player unavailable'}})
end)
```

Use a permission key from `config/permissions.lua`. Omitting `permission` makes
the command available to every ready player. Console calls are ignored.
Registration returns false for a name already in use. Stopping the registering
resource disables its callbacks and removes its suggestions.

The server checks current access on every call. Validate arguments and target
access in your handler. Recheck access after any client round trip. Stock chat
suggestions follow role and override saves immediately. Owner ACE changes are
checked once per second.

### ewe-adminmenu commands

| Command | Permission | Action |
| --- | --- | --- |
| `/tp x y z` | Teleport | Go to space-separated coordinates |
| `/tpm` | Teleport | Go to the map waypoint |
| `/car model` | SpawnVehicle | Spawn a model such as `sultan` |
| `/fix` | RepairVehicle | Repair the vehicle you are driving |
| `/revive [id]` | HealPlayer | Heal or revive yourself or the specified server ID |
