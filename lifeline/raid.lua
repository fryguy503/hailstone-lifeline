-- Read a fresh roster at each decision. Never infer a death from missing or rounded HP.
return function(mq, client, host)
    local function key(name)
        if type(name) == "string" and #name <= 32 and name:match("^[A-Za-z]+$") then
            return name:lower()
        end
    end
    local me = key(host.me)
    local watched, zone, observer, leader
    function host.resetRaid()
        watched, zone, observer, leader = {}, nil, nil, nil
    end
    host.resetRaid()

    local function roster()
        local p = host.present()
        local r = p and p.in_raid and client.raid()
        if not r or not r.active or type(r.name) ~= "table" or not me or key(p.name) ~= me
            or not p.zone_id or p.zone_id <= 0 or (r.count and r.count ~= #r.name) then
            host.resetRaid()
            return
        end
        local index = {}
        for i, name in ipairs(r.name) do
            local k = key(name)
            if k then index[k] = index[k] == nil and i or false end -- reject ambiguous names
        end
        if not index[me] then
            host.resetRaid()
            return
        end
        local who = key(r.name[r.leader])
        if not who or index[who] ~= r.leader then who = nil end
        if zone ~= p.zone_id or observer ~= p.spawn_id or leader ~= who then
            host.resetRaid()
            zone, observer, leader = p.zone_id, p.spawn_id, who
        end
        -- Bound history to the current roster. A new live ID supersedes any older corpse.
        for k, previous in pairs(watched) do
            local id = index[k] and r.spawn_id and r.spawn_id[index[k]]
            if not id or (id ~= 0 and id ~= previous.id) then watched[k] = nil end
        end
        return r, index
    end

    function host.raidMember(name)
        local r, index = roster()
        local i = r and index[key(name)]
        return i and r.name[i] or nil
    end

    function host.raidLeader()
        roster()
        return leader
    end

    local function selfDead()
        local ok, dead = pcall(function() return mq.TLO.Me.Dead() end)
        if ok and type(dead) == "boolean" then return dead end
    end

    local function playerSpawn(id)
        if not client.spawn then return end
        local s = client.spawn(id)
        if s and s.id == id and type(s.incarnation) == "number" and s.incarnation > 0
            and s.npc == false and s.mercenary == false and s.owner == 0 then return s end
    end

    local function inspect(name, mode)
        local r, index = roster()
        local k = key(name)
        local i = r and index[k]
        if not i then return end
        if k == me and mode == "dead" then return selfDead() end

        local before = watched[k]
        if mode == "dead" then watched[k] = nil end
        local id, flags = r.spawn_id and r.spawn_id[i], r.flags and r.flags[i]
        if type(id) ~= "number" or type(flags) ~= "number" or not client.RAID_PRESENT then return end
        local present = (flags & client.RAID_PRESENT) ~= 0
        if id > 0 and present then
            if (k == me) ~= (id == observer) then return end
            local s = playerSpawn(id)
            if not s or s.corpse ~= false or key(s.name) ~= k then return end
            if mode == "linkdead" then
                local incarnation = s.incarnation
                local flag = mq.TLO.Spawn(id).Linkdead()
                if type(flag) ~= "boolean" then return end
                -- The TLO resolves by numeric ID. Confirm a positive still belongs to this actor.
                if flag then
                    local current = playerSpawn(id)
                    if not current or current.incarnation ~= incarnation or current.corpse ~= false
                        or key(current.name) ~= k then return end
                end
                return flag
            end
            if mode == "tank" then
                if k ~= me or selfDead() == false then return r.name[i] end
                return
            end
            watched[k] = {id=id, incarnation=s.incarnation}
            return false
        end
        if mode ~= "dead" or not before or present or id ~= 0 then return end

        -- Hailstone's OP_Death converts the *same* actor into a corpse, which disappears
        -- from the raid spawn index. Only report this transition once. A corpse can outlive a rez.
        local s = playerSpawn(before.id)
        if s and s.incarnation == before.incarnation and s.corpse == true
            and type(s.name) == "string" and s.name:lower():match("^" .. k .. "'s corpse%d+$") then
            return true
        end
    end

    function host.raidTank(name) return (inspect(name, "tank")) end
    function host.raidDead(name) return (inspect(name, "dead")) end
    function host.raidLinkdead(name)
        local ok, flag = pcall(inspect, name, "linkdead")
        if ok then return flag end
        return nil
    end
end
