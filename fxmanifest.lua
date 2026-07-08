fx_version 'cerulean'
game 'gta5'

author 'Riell'
description 'Riell Police Sidejob Mission System'
version '1.0.0'

shared_scripts {
    'config.lua'
}

client_scripts {
    'client/main.lua'
}

server_scripts {
server_script 'job_validator.lua'
    'server/main.lua'
}

dependencies {
    'ox_lib',
    'qbx_core',
    'ox_target'
}

lua54 'yes'
