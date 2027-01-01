-- DO NOT REMOVE
Config = Config or {}

-- Account Settings
Config.Identifier = 'license' -- Changing this can prevent players from finding existing accounts.

-- Public character identifier. A and # draw from the two alphabets.
-- Other characters are fixed. Format changes only affect future allocations.
Config.CitizenID = {
    Format = 'AAA#####',
    Letters = 'ABCDEFGHJKLMNPQRSTUVWXYZ', -- omit I and O
    Numbers = '0123456789',
}

-- Spawn Settings
-- 'select' lets players choose a location. 'default' uses the location number below.
-- 'last' uses the last saved position. Without a valid position, the New setting applies.
Config.Spawn = {
    Default = 1,          -- Location number in ewe-characters/config.lua (Config.SpawnLocations)
    New = 'select',       -- 'select' or 'default'
    Returning = 'select', -- 'select', 'default' or 'last'

    SnapshotSeconds = 2,  -- Refresh position, health and armour in memory
    SaveSeconds = 60,     -- Seconds between database autosaves
    RespawnSeconds = 8,   -- Seconds after death, or false if another resource handles respawning

    -- Reserve this range for character selection. Each player uses BucketBase + their server ID.
    BucketBase = 60000,

    -- Used when no spawn locations are registered. Format is vector4(x, y, z, heading).
    Fallback = vector4(-1037.71, -2737.87, 20.17, 329.0),
}

