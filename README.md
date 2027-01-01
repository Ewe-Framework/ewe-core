# ewe-core
Framework Core

See [Employment and finance](EMPLOYMENT-AND-FINANCE.md) for database setup, job providers, banking, payroll and server exports.

## Role hierarchy

Set a positive integer `Rank` on each custom role in `config/roles.lua`. Lower numbers
have more authority. ACE Owner is 0, Administrator is 10, Moderator is 20 and
Player is automatically one above the largest number. Adding a rank of 30
puts that role below Moderator and above Player.

Each `Config.HierarchyPermissions` switch controls one action. With `false`, staff
can target only lower ranks. With `true`, they can also target peers and higher
ranks if they already have the action permission. Only Heal and Teleport default
to true. Permitted self actions still work. Nobody can edit their own access,
assign Owner, change an owner's access or ban an owner.

`Roles` applies to both the current and proposed role. `Permissions` controls
individual overrides. Staff need ManageRoles for the editor and ManagePermissions
to change overrides. They can only assign roles whose grants they hold or edit
permissions they hold. Hidden overrides survive saves.

Use the server exports with player server IDs. Recheck immediately before acting.

```lua
local core = exports['ewe-core']
if core:CanManagePlayer(source, target, 'KickPlayer') then
    core:KickPlayer(source, target, reason)
end
```

- `GetRoleRank(src)` returns the current rank or nil without a loaded account.
- `CanManagePlayer(src, target)` compares ranks only. Pass an action permission
  as the third argument to check both access and hierarchy. Unknown actions fail.
- `GetTargetPermissions(src, target)` returns the permitted target actions.
- `CanAssignRole(src, roleName)` checks the proposed role. `SetAccountRole`
  also validates the target account and submitted overrides.

## Networked vehicle doors

Call these exports from a server resource after checking the player's permissions,
keys, distance, routing bucket and lock rules as appropriate. Use a server vehicle
entity handle. If the client supplies a network ID, resolve it on the server with
`NetworkGetEntityFromNetworkId(netId)` and validate the resulting vehicle.

```lua
local core = exports['ewe-core']

-- Open the boot, then close it when the interaction ends.
core:OpenVehicleDoor(vehicle, 5)
-- Later, when finished
core:CloseVehicleDoor(vehicle, 5)

-- Examples for other interactions
core:SetVehicleDoor(vehicle, 4, true) -- bonnet
core:SetVehicleDoors(vehicle, { [2] = true, [3] = true }) -- paired rear doors
local accepted, open = core:ToggleVehicleDoor(vehicle, 0)
local requested = core:IsVehicleDoorOpen(vehicle, 0)
```

Door indices are integers from 0 to 7. Most cars use 0 and 1 for the front
doors, 2 and 3 for the rear, 4 for the bonnet and 5 for the boot. Check the
specific model for cargo doors and extra panels.

Setters return true when the server accepts the request. A batch with any
invalid index or value is rejected in full. Omitted doors keep their state.
Toggle also returns the new requested state on success. The query returns nil
for invalid input. Before the first request it uses the server's door position
for indices 0â€“6 and assumes index 7 is closed.

The replicated `eweVehicleDoors` entity state bag lasts for the life of the
vehicle. Clients apply changes when the vehicle streams in and when taking
network control. Missing or damaged doors are skipped. The query reflects the
last request even if physics subsequently moves a door. Use the exports for
both opening and closing. Keep access decisions separate from door state.

## Player commands

Declare `dependency 'ewe-core'` in your manifest. Register commands in a server
script when your resource starts. Use a lowercase name without the slash.

```lua
local registered = exports['ewe-core']:RegisterCommand('staffcheck', {
    permission = 'ManageRoles',
    help = 'Check a playerâ€™s role',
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

See [Banking and lending](BANKING.md) for configuration, credit events and merchant finance.
