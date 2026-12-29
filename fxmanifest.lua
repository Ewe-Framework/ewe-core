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
    'server/roles.lua',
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
