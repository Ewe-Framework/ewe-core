-- DO NOT REMOVE
Config = Config or {}

-- Roles and Permission Settings
Config.OwnerAce = 'ewe.owner'
Config.Roles = {
    ['admin'] = {
        Title = 'Administrator',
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
        Permissions = {
            Teleport          = true,
        },
    },
}
