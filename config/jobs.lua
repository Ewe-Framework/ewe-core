-- DO NOT REMOVE
Config = Config or {}

-- Rank 10 outranks rank 20. A character with no jobs is a civilian.
Config.Employment = {
    MaxJobs = 5,
    AllowMultipleDuty = false,
    ResetDutyOnDisconnect = true,
    UnemployedTitle = 'Civilian',

    -- true allows peers and superiors. Self promotion is always disabled.
    HierarchyPermissions = {
        Hire=false, 
        Fire=false, 
        Promote=false, 
        Demote=false,
        ManageRoles=false, 
        ManagePermissions=false, 
        ManageSalaries=false, 
        ManageDuty=false,
    },

    -- List the job types each server resource may register and use.
    Providers = {
        ['ewe-police'] = { law_enforcement=true, government=true },
        ['ewe-ambulance'] = { medical=true, government=true },
        ['ewe-mechanic'] = { mechanic=true, towing=true },
        ['ewe-businesses'] = { business=true, mechanic=true },
    },
}
