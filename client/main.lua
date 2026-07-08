local QBX = exports.qbx_core
local activeZone = nil
local missionActive = false
local missionStartTime = 0
local assignedZone = nil
local timeInZone = 0
local requiredTimeInZone = 300000 -- 5 minutes required in zone
local lastMissionTime = 0
local missionCooldown = 60000 -- 1 minute cooldown between missions
local playerInZone = false
local zoneTimerStarted = false
local progressNotification = nil
local zoneBlip = nil
local currentMissionIndex = 1 -- Sequential mission index
local lastSelectionTime = 0 -- Anti-abuse: track last mission selection
local selectionCooldown = 300000 -- 5 minutes cooldown between selections

-- Wait for ox_lib to be available
local lib = exports.ox_lib

-- Declare functions at the top to avoid scope issues
local startMissionPrompt
local beginMission
local monitorMission
local completeMission
local DrawZoneMarker
local CreateZoneBlip
local RemoveZoneBlip

-- Initialize the police NPC and interaction
local function setupNPC()
    print('[Riell Police SideJob] Setting up NPC...')
    local npc = Config.PoliceNPC
    local model = npc.model
    
    if not npc or not npc.coords then
        print('[Riell Police SideJob] ERROR: NPC config missing or invalid!')
        return
    end

    print('[Riell Police SideJob] Loading model: ' .. model)
    local modelHash = GetHashKey(model)
    RequestModel(modelHash)
    
    local timeout = 0
    while not HasModelLoaded(modelHash) and timeout < 50 do
        Wait(100)
        timeout = timeout + 1
    end
    
    if not HasModelLoaded(modelHash) then
        print('[Riell Police SideJob] ERROR: Failed to load model: ' .. model)
        -- Try fallback model
        modelHash = GetHashKey('mp_m_freemode_01')
        RequestModel(modelHash)
        while not HasModelLoaded(modelHash) do
            Wait(100)
        end
        print('[Riell Police SideJob] Using fallback model')
    end

    local ped = CreatePed(4, modelHash, npc.coords.x, npc.coords.y, npc.coords.z, npc.coords.w, false, false)
    
    if DoesEntityExist(ped) then
        SetEntityAsMissionEntity(ped, true, true)
        FreezeEntityPosition(ped, true)
        SetEntityInvincible(ped, true)
        SetBlockingOfNonTemporaryEvents(ped, true)
        
        print('[Riell Police SideJob] NPC created at: ' .. tostring(npc.coords))

        exports.ox_target:addLocalEntity(ped, {
            {
                label = "Take Mission",
                icon = "fa-solid fa-briefcase",
                distance = 2.0,
                onSelect = function()
                    print('[Riell Police SideJob] NPC interaction triggered')
                    startMissionPrompt()
                end
            }
        })
        
        print('[Riell Police SideJob] NPC setup complete!')
    else
        print('[Riell Police SideJob] ERROR: Failed to create NPC ped!')
    end
    
    SetModelAsNoLongerNeeded(modelHash)
end

-- Start mission selection
startMissionPrompt = function()
    print('[Riell Police SideJob] Mission prompt started')
    
    -- NPC dialogue
    local dialogues = {
        "Officer: Need a patrol assignment? I've got one for you.",
        "Officer: Time for your patrol duty. Ready to serve?",
        "Officer: The city needs patrol officers. Are you up for it?",
        "Officer: Patrol duty calls. Let's keep the streets safe.",
        "Officer: Ready for your patrol assignment? Let's go!"
    }
    local randomDialogue = dialogues[math.random(#dialogues)]
    
    -- Show NPC dialogue
    exports.ox_lib:notify({
        description = randomDialogue,
        type = 'inform',
        position = 'bottom'
    })
    
    -- Anti-abuse: Check selection cooldown
    local currentTime = GetGameTimer()
    if currentTime - lastSelectionTime < selectionCooldown then
        local remainingCooldown = math.ceil((selectionCooldown - (currentTime - lastSelectionTime)) / 1000)
        exports.ox_lib:notify({
            description = 'Wait ' .. remainingCooldown .. ' seconds before selecting another mission!',
            type = 'warning',
            position = 'bottom'
        })
        return
    end
    
    -- Update last selection time
    lastSelectionTime = currentTime
    
    -- Check if QBX is available
    if not QBX then
        exports.ox_lib:notify({
            description = 'QBX core not available!',
            type = 'error',
            position = 'bottom'
        })
        return
    end
    
    local playerData = QBX:GetPlayerData()
    if not playerData then
        exports.ox_lib:notify({
            description = 'Player data not available!',
            type = 'error',
            position = 'bottom'
        })
        return
    end
    
    local playerJob = playerData.job
    local currentTime = GetGameTimer()
    
    print('[Riell Police SideJob] Player job: ' .. (playerJob and playerJob.name or 'unknown'))
    
    if not playerJob or playerJob.name ~= 'police' then
        exports.ox_lib:notify({
            description = 'You must be a police officer!',
            type = 'error',
            position = 'bottom'
        })
        return
    end
    
    -- Check cooldown
    if currentTime - lastMissionTime < missionCooldown then
        local remainingCooldown = math.ceil((missionCooldown - (currentTime - lastMissionTime)) / 1000)
        exports.ox_lib:notify({
            description = 'Wait ' .. remainingCooldown .. ' seconds before next mission!',
            type = 'inform',
            position = 'bottom'
        })
        return
    end

    -- Select next patrol zone sequentially
    local totalZones = #Config.PatrolZones
    assignedZone = Config.PatrolZones[currentMissionIndex]
    
    -- Update mission index for next interaction (cycle through zones)
    currentMissionIndex = currentMissionIndex + 1
    if currentMissionIndex > totalZones then
        currentMissionIndex = 1
    end
    
    print('[Riell Police SideJob] Selected zone: ' .. assignedZone.name .. ' (Index: ' .. (currentMissionIndex - 1) .. ')')
    beginMission(assignedZone)
end

-- Start the mission
beginMission = function(zone)
    print('[Riell Police SideJob] Starting mission: ' .. zone.name)
    missionActive = true
    missionStartTime = GetGameTimer()
    timeInZone = 0
    activeZone = zone
    playerInZone = false
    zoneTimerStarted = false

    exports.ox_lib:notify({
        description = 'Patrol zone: ' .. zone.name .. '. Go to the zone and stay for 5 minutes!',
        type = 'inform',
        position = 'bottom'
    })

    -- Set waypoint to zone
    if zone.coords then
        SetNewWaypoint(zone.coords.x, zone.coords.y)
        print('[Riell Police SideJob] Waypoint set to: ' .. zone.coords.x .. ', ' .. zone.coords.y)
        
        -- Create zone blip
        CreateZoneBlip(zone)
    else
        print('[Riell Police SideJob] ERROR: Zone coords missing!')
    end

    -- Start mission monitoring thread
    monitorMission()
end

-- Monitor mission progress
monitorMission = function()
    print('[Riell Police SideJob] Mission monitoring started')
    local lastTime = GetGameTimer()
    
    while missionActive do
        Wait(500)
        local currentTime = GetGameTimer()
        local deltaTime = currentTime - lastTime
        lastTime = currentTime

        local elapsed = currentTime - missionStartTime
        local timeRemaining = math.max(0, Config.MissionDuration - elapsed)

        -- Check if time expired
        if timeRemaining <= 0 then
            print('[Riell Police SideJob] Mission time expired')
            completeMission(false)
            return
        end

        -- Check if player is in patrol zone
        if not activeZone or not activeZone.coords then
            print('[Riell Police SideJob] ERROR: activeZone is nil, ending mission')
            completeMission(false)
            return
        end
        
        local playerCoords = GetEntityCoords(PlayerPedId())
        local zoneCoords = vector3(activeZone.coords.x, activeZone.coords.y, activeZone.coords.z)
        local distance = #(playerCoords - zoneCoords)

        if distance <= activeZone.radius then
            -- Player is in zone
            if not playerInZone then
                playerInZone = true
                zoneTimerStarted = true
                timeInZone = 0
                
                -- Clear any existing progress notification
                if progressNotification then
                    exports.ox_lib:notify({
                        id = progressNotification,
                        description = 'You entered the patrol zone! Stay for 5 minutes!',
                        type = 'success',
                        position = 'bottom'
                    })
                else
                    exports.ox_lib:notify({
                        description = 'You entered the patrol zone! Stay for 5 minutes!',
                        type = 'success',
                        position = 'bottom'
                    })
                end
                
                print('[Riell Police SideJob] Player entered zone, starting timer')
            end
            
            -- Accumulate time only if timer started
            if zoneTimerStarted then
                timeInZone = timeInZone + deltaTime
                
                -- Check if required time in zone is met
                if timeInZone >= requiredTimeInZone then
                    print('[Riell Police SideJob] Mission completed successfully!')
                    completeMission(true)
                    return
                end
                
                -- Update progress notification every second
                local progress = math.floor((timeInZone / requiredTimeInZone) * 100)
                local remainingTime = math.ceil((requiredTimeInZone - timeInZone) / 1000)
                
                progressNotification = exports.ox_lib:notify({
                    id = 'police_patrol_progress',
                    description = 'Patrol Progress: ' .. progress .. '% - ' .. remainingTime .. 's remaining',
                    type = 'inform',
                    position = 'bottom'
                })
            end
        else
            -- Player is outside zone
            if playerInZone then
                playerInZone = false
                zoneTimerStarted = false
                timeInZone = 0
                
                exports.ox_lib:notify({
                    description = 'You left the patrol zone! Timer reset. Return to continue!',
                    type = 'warning',
                    position = 'bottom'
                })
                
                print('[Riell Police SideJob] Player left zone, timer reset')
            end
        end

        -- Draw zone marker every second
        if elapsed % 1000 < 500 and activeZone then
            DrawZoneMarker(activeZone)
        end
    end
    
    print('[Riell Police SideJob] Mission monitoring ended')
end

-- Create zone blip
CreateZoneBlip = function(zone)
    if zoneBlip then
        RemoveBlip(zoneBlip)
        zoneBlip = nil
    end
    
    -- Only create radius blip (no center point to avoid cleanup issues)
    zoneBlip = AddBlipForRadius(zone.coords.x, zone.coords.y, zone.coords.z, zone.radius)
    SetBlipSprite(zoneBlip, 9)
    SetBlipColour(zoneBlip, 3) -- Blue color
    SetBlipAlpha(zoneBlip, 100)
    SetBlipHighDetail(zoneBlip, true)
    SetBlipAsShortRange(zoneBlip, true)
    
    print('[Riell Police SideJob] Zone blip created for: ' .. zone.name)
end

-- Remove zone blip
RemoveZoneBlip = function()
    if zoneBlip then
        RemoveBlip(zoneBlip)
        zoneBlip = nil
        print('[Riell Police SideJob] Zone blip removed')
    end
end

-- Draw zone marker
-- Draw zone marker
DrawZoneMarker = function(zone)
    -- Green cylinder marker removed to prevent flickering
    -- local x, y, z = zone.coords.x, zone.coords.y, zone.coords.z
    -- DrawMarker(21, x, y, z, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, zone.radius, zone.radius, 50.0, 0, 255, 0, 50, true, true, 2, nil, nil, false)
end

-- Complete mission (success or failure)
completeMission = function(success)
    print('[Riell Police SideJob] Completing mission: ' .. tostring(success))
    missionActive = false
    timeInZone = 0
    lastMissionTime = GetGameTimer()
    progressNotification = nil
    SetWaypointOff()
    RemoveZoneBlip()

    if success then
        exports.ox_lib:notify({
            description = 'Mission completed successfully! Rewards sent.',
            type = 'success',
            position = 'bottom'
        })
        print('[Riell Police SideJob] Triggering server event for zone: ' .. activeZone.name)
        TriggerServerEvent('police:sidejob:completeMission', activeZone.name)
    else
        exports.ox_lib:notify({
            description = 'Mission failed!',
            type = 'error',
            position = 'bottom'
        })
    end

    activeZone = nil
    assignedZone = nil
    print('[Riell Police SideJob] Mission cleanup complete')
end

-- Listen for mission completion from server
RegisterNetEvent('police:sidejob:missionRewardGiven', function()
    print('[Riell Police SideJob] Received reward confirmation from server')
    exports.ox_lib:notify({
        description = 'You earned $' .. Config.Rewards.money .. ' and ' .. Config.Rewards.tokens .. ' tokens!',
        type = 'success',
        position = 'bottom'
    })
end)

-- Initialize on resource start
CreateThread(function()
    print('[Riell Police SideJob] Resource starting...')
    
    -- Wait for ox_lib to be available
    local libLoaded = false
    local attempts = 0
    while attempts < 50 do
        if exports.ox_lib then
            lib = exports.ox_lib
            libLoaded = true
            break
        end
        Wait(200)
        attempts = attempts + 1
    end
    
    if not libLoaded then
        print('[Riell Police SideJob] ERROR: ox_lib not found! Make sure ox_lib is started before this resource.')
        return
    end
    
    print('[Riell Police SideJob] ox_lib loaded successfully')
    
    -- Wait for config to be available
    while not Config do
        Wait(100)
    end
    
    print('[Riell Police SideJob] Config loaded, setting up NPC...')
    
    -- Wait for player to be loaded
    while not NetworkIsPlayerActive(PlayerId()) do
        Wait(100)
    end
    
    -- Wait a bit more for game world to stabilize
    Wait(2000)
    
    setupNPC()
    
    print('[Riell Police SideJob] Resource started successfully!')
end)

-- Debug command to check NPC location
RegisterCommand('npcdebug', function()
    if Config and Config.PoliceNPC then
        local coords = Config.PoliceNPC.coords
        local playerCoords = GetEntityCoords(PlayerPedId())
        local distance = #(playerCoords - vector3(coords.x, coords.y, coords.z))
        
        exports.ox_lib:notify({
            description = 'NPC at: ' .. coords.x .. ', ' .. coords.y .. ', ' .. coords.z .. ' (Distance: ' .. math.floor(distance) .. ')',
            type = 'inform',
            position = 'bottom'
        })
        
        -- Draw marker at NPC location
        DrawMarker(28, coords.x, coords.y, coords.z + 1.0, 0, 0, 0, 0, 0, 0, 1.0, 1.0, 1.0, 255, 0, 0, 200, 0, 0, 2, 0, 0, 0, 0)
    else
        exports.ox_lib:notify({
            description = 'Config not loaded!',
            type = 'error',
            position = 'bottom'
        })
    end
end)
