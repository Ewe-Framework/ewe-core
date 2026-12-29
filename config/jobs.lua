-- DO NOT REMOVE
Config = Config or {}

-- Job Settings
Config.DefaultJob = {Name = 'unemployed', Grade = 1}
Config.Jobs = {
    ['unemployed'] = {
        Title = 'Civilian',
        Grades = {
            [1] = {Label = 'Homeless'},
            [2] = {Label = 'Beneficary'},
        },
    },

    ['tow'] = {
        Title = 'Towing Is Us',
        Grades = {
            [1] = {
                Label = 'Newbie',
                Permissions = {
                    Hire = false,
                    Fire = false,
                    Promote = false,
                    Demote = false,
                    ManageFunds = false,
                },
            },
            [2] = {
                Label = 'The Boss',
                Permissions = {
                    Hire = true,
                    Fire = true,
                    Promote = true,
                    Demote = true,
                    ManageFunds = true,
                },
            },
        },
    },
}