local QBX = exports.qbx_core

print('[Riell Police SideJob] Server script starting...')

-- Mission completion and reward handler
RegisterNetEvent('police:sidejob:completeMission', function(zoneName)
    local source = source
    print('[Riell Police SideJob] Mission completion event received from player ' .. GetPlayerName(source) .. ' for zone: ' .. zoneName)
    
    local player = QBX:GetPlayer(source)

    -- Validate player exists
    if not player then
        print('[Riell Police SideJob] ERROR: Player not found!')
        return
    end

    -- Validate player is police
    if not player.PlayerData.job or player.PlayerData.job.name ~= 'police' then
        print('[Riell Police SideJob] ERROR: Player is not police! Job: ' .. (player.PlayerData.job and player.PlayerData.job.name or 'unknown'))
        return
    end
    
    print('[Riell Police SideJob] Player validated, giving rewards...')

    -- Add money reward
    local moneySuccess = player.Functions.AddMoney('cash', Config.Rewards.money, 'police-sidejob')
    if moneySuccess then
        print('[Riell Police SideJob] Added $' .. Config.Rewards.money .. ' to player')
    else
        print('[Riell Police SideJob] ERROR: Could not add money!')
    end

    -- Add token reward (p_token)
    -- Adjust based on your token system - this uses common QBOX patterns
    local tokenSuccess = player.Functions.AddItem('p_token', Config.Rewards.tokens)
    if tokenSuccess then
        print('[Riell Police SideJob] Added ' .. Config.Rewards.tokens .. ' p_tokens to player')
    else
        print('[Riell Police SideJob] WARNING: Could not add p_tokens (item may not exist)')
    end

    -- Send notification to client
    TriggerClientEvent('ox_lib:notify', source, {
        title = 'Mission Reward',
        description = 'Earned $' .. Config.Rewards.money .. ' and ' .. Config.Rewards.tokens .. ' tokens!',
        type = 'success',
        position = 'bottom'
    })

    TriggerClientEvent('police:sidejob:missionRewardGiven', source)

    -- Log the mission completion
    print('^2[Riell Police SideJob] ^7' .. player.PlayerData.name .. ' completed mission in ' .. zoneName)
end)

-- Test command (optional - remove in production)
RegisterCommand('testmission', function(source, args, rawCommand)
    print('[Riell Police SideJob] Test command used by player ' .. GetPlayerName(source))
    local player = QBX:GetPlayer(source)
    if player and player.PlayerData.job.name == 'police' then
        TriggerClientEvent('ox_lib:notify', source, {
            description = 'Riell Police SideJob system is working!',
            type = 'success',
            position = 'bottom'
        })
        print('[Riell Police SideJob] Test successful for police player')
    else
        print('[Riell Police SideJob] Test failed - player not police')
    end
end)

print('[Riell Police SideJob] Server script loaded successfully!')
