-- DO NOT REMOVE
Config = Config or {}

-- Roles and Permission Settings
Config.OwnerAce = 'ewe.owner'
-- These switches never grant a permission. They control who staff can target.
-- false = lower roles only. true = also allow equal and higher roles.
-- Staff can use permitted actions on themselves, except editing their own access.
-- ACE owners cannot be banned, assigned or edited through the menu.
Config.HierarchyPermissions = {
    Roles           = false, -- Change a player's role or assign an equal/higher role
    Permissions     = false, -- Change individual permission overrides
    ManageInventory = false,
    ViewIdentifiers = false,
    Warn            = false,
    Kick            = false,
    Ban             = false,
    Freeze          = false,
    Kill            = false,
    Spectate        = false,
    Heal            = true,  -- Includes revive
    Teleport        = true,  -- Go to or bring a player
}

-- Smaller numbers mean higher authority. Owner is 0 and Player is always last.
-- Use positive whole numbers. Roles with the same rank are peers.
Config.Roles = {
    ['admin'] = {
        Title = 'Administrator',
        Rank = 10,
        Permissions = {
            Announcements     = true,
            BanPlayer         = true,
            FreezePlayer      = true,
            HealPlayer        = true,
            WarnPlayer        = true,
            KickPlayer        = true,
            KillPlayer        = true,
            SpectatePlayer    = true,
            TeleportPlayer    = true,
            Godmode           = true,
            DisplayCoords     = true,
            NoClip            = true,
            Teleport          = true,
            ManageRoles       = true,
            ManagePermissions = true,
            ManageInventory   = true,
            ViewIdentifiers   = true,
            ChangeTime        = true,
            ChangeDate        = true,
            ChangeWeather     = true,
            DeleteVehicle     = true,
            ModifyVehicle     = true,
            RepairVehicle     = true,
            SpawnVehicle      = true,
        },
    },

    ['moderator'] = {
        Title = 'Moderator',
        Rank = 20,
        Permissions = {
            Teleport          = true,
        },
    },
}
