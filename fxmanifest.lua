-- CFX Settings
fx_version 'cerulean'
game 'gta5'

-- Resource Information
author 'Ewe Framework'
description 'Core'
url 'https://www.eweframework.dev'
version '0.0.1'

-- Manifest
shared_scripts {
    'config/*.lua',
    'shared/appearance.lua'
}

client_scripts {
    'client/appearance.lua',
    'client/characters.lua',
    'client/interactions.lua',
    'client/main.lua',
    'client/commands.lua',
    'client/players.lua',
    'client/spectate.lua',
    'client/teleport.lua',
    'client/vehicles.lua',
    'client/properties.lua',
    'client/world.lua'
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/main.lua',
    'server/citizen_ids.lua',
    'server/roles.lua',
    'server/services.lua',
    'server/jobs.lua',
    'server/bank_numbers.lua',
    'server/finances.lua',
    'server/bank_services.lua',
    'server/bank_credit.lua',
    'server/bank_loan_accounts.lua',
    'server/bank_loans.lua',
    'server/bank_reports.lua',
    'server/bank_interest.lua',
    'server/commands.lua',
    'server/characters.lua',
    'server/players.lua',
    'server/vehicles.lua',
    'server/moderation.lua',
    'server/world.lua'
}

dependencies {
    'oxmysql',
    '/onesync'
}
