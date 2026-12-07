fx_version 'cerulean'
game 'gta5'

name 'zentrix_bedsregen'
author 'ZentriX Shop'
description 'Placeable beds that regenerate health - Free'
version '1.0.0'
repository 'https://github.com/ZentriX-Shop/zentrix_bedsregen'

lua54 'yes'

shared_scripts {
    '@ox_lib/init.lua',
    'config.lua'
}
client_scripts {
    'client/main_editable.lua',
    'client/objectPlacer.lua',
    'client/main.lua',
}
server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/framework.lua',
    'server/main.lua'
}

ui_page 'nui/index.html'
files {
    'nui/index.html',
    'nui/css/*.css',
    'nui/js/*.js',
    'locales/*.json'
}

ox_libs {
    'locale'
}

dependencies {
    'ox_lib',
    'oxmysql',
}
