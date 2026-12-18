-- All client access is here and in the UI's reviewed social editor.
return function(mq, client, engine)
    local identity = client.player()
    local server = client.server() or {}
    local host = {me=identity.name, now=mq.gettime}
    local world = server.world or server.name or ""
    local suffix = engine.tag(world .. "|" .. host.me) .. ".lua"
    local file = mq.configDir .. "/plan-" .. suffix
    local alertsFile = mq.configDir .. "/alerts-" .. suffix
    local libraryFile = mq.configDir .. "/presets-" .. suffix
    -- Saved worlds on distinct login servers can share a display name and character.
    local function profile(s)
        return engine.tag(table.concat({s.host or s.world_host or "",tostring(s.port or ""),s.world or s.name or ""},"|"))
    end
    local profileId=profile(server)
    local ucsFile = mq.configDir .. "/ucs-" .. profileId .. "-" .. suffix
    local windowFile = mq.configDir .. "/window-" .. profileId .. "-" .. suffix
    local function sameWorld()
        local current=client.server() or {}
        return world~="" and (current.world or current.name)==world and profile(current)==profileId
    end

    function host.present()
        local p = client.player()
        return p and p.in_zone and p.spawn_id > 0 and p.name == host.me and p or nil
    end

    -- Visibility belongs to this character even before a plan has been saved.
    function host.loadWindow()
        if world == "" then return true end
        local ok, data = pcall(dofile,windowFile)
        if ok and type(data) == "table" and data.character == host.me and data.world == world then
            return data.visible ~= false
        end
        return true
    end
    function host.saveWindow(visible)
        if not host.present() or not sameWorld() then return false end
        return pcall(mq.pickle,windowFile,{character=host.me, world=world, visible=visible})
    end

    function host.load()
        local ok, data = pcall(dofile,file)
        if ok and type(data) == "table" and data.character == host.me and data.world == world then
            return data.plan
        end
    end

    function host.save(plan)
        if not host.present() or world == "" then return false end
        return pcall(mq.pickle,file,{character=host.me, world=world, plan=plan})
    end
    function host.loadAlerts()
        local ok,data=pcall(dofile,alertsFile)
        if ok and type(data)=="table" and data.character==host.me and data.world==world then
            return data.alerts
        end
    end
    function host.saveAlerts(settings)
        if not host.present() or world=="" then return false end
        return pcall(mq.pickle,alertsFile,{character=host.me,world=world,alerts=settings})
    end
    function host.loadLibrary()
        local ok,data=pcall(dofile,libraryFile)
        -- Hailstone reports a missing settings file as "cannot open <path>".
        -- A syntax error or another character's file must never be replaced by an empty library.
        if not ok and type(data)=="string" and data:match("^cannot open ") then return {} end
        if ok and type(data)=="table" and data.character==host.me and data.world==world
            and type(data.presets)=="table" then return data.presets end
        return false
    end
    function host.saveLibrary(presets)
        if not host.present() or world=="" then return false end
        local current=client.server() or {}
        if (current.world or current.name)~=world then return false end
        return pcall(mq.pickle,libraryFile,{character=host.me,world=world,presets=presets})
    end

    local function matchingPC(id)
        return id and id > 0 and mq.TLO.Target.ID() == id and mq.TLO.Target.Type() == "PC"
    end
    local function targetName(p)
        return p and matchingPC(p.target_id) and mq.TLO.Target.CleanName() or ""
    end
    function host.currentTarget()
        return targetName(host.present())
    end

    function host.cast(spell, aim, tank, beforeCast)
        local p = host.present()
        if not p or p.cur_hp <= 0 or p.casting_spell_id ~= 0 then return false, "Not ready to cast." end
        local me = mq.TLO.Me
        local gem = me.Gem(spell)()
        if type(gem) ~= "number" or gem < 1 or gem > 12 or me.Gem(gem).Beneficial() ~= true
            or (me.Gem(gem).Name() or ""):lower() ~= spell:lower() then
            return false, "Memorize the selected beneficial spell first."
        end
        if me.SpellReady(gem)() ~= true then return false, "Spell is not ready." end
        local kind = me.Gem(gem).TargetType()
        local group = kind == "Group v1" or kind == "Group v2"
        if aim ~= "tank" and aim ~= "current" and aim ~= "group" then return false, "Unknown target mode." end
        if group ~= (aim == "group") then return false, "Check spell and group healing mode." end
        if aim == "tank" then
            local id = mq.TLO.Spawn("pc targetable =" .. tank).ID()
            if not id or id <= 0 then return false, "Tank is not targetable here." end
            if p.target_id ~= id then mq.cmd("/target id " .. id) end
            p = host.present()
            if not p or p.target_id ~= id or not matchingPC(id)
                or (mq.TLO.Target.CleanName() or ""):lower() ~= tank:lower() then
                return false, "Target was not confirmed. No cast requested."
            end
        elseif aim == "current" and not matchingPC(p.target_id) then
            return false, "Select a player before casting."
        end
        if beforeCast then
            local ok,why=beforeCast()
            if not ok then return false,why end
        end
        -- No waits, retries, target cycling, queued casts or timer-driven commands.
        mq.cmd("/cast " .. gem)
        return true
    end

    -- Membership follows this character's local choice. A received plan never selects a room.
    local topic,listener,currentListener="lifeline"
    local generation=0
    local function ucsSupported()
        return type(client.ucs_status)=="function" and type(client.ucs_subscribe)=="function"
            and type(client.ucs_send)=="function"
    end
    host.ucsCustom=type(client.ucs_channel)=="function"
    local function raidLeader(raid)
        if raid and raid.active and raid.name and raid.leader and raid.leader>0 then
            local who=raid.name[raid.leader]
            if type(who)=="string" and who:match("^[A-Za-z]+$") then return who:lower() end
        end
    end
    local function sameAudience(sender)
        if host.ucsMode~="Auto raid" then return true end
        local raid=client.raid()
        if not host.ucsLeader or host.ucsLeader~=raidLeader(raid) then return false end
        if not sender then return true end
        for _,who in ipairs(raid.name) do if who:lower()==sender:lower() then return true end end
        return false
    end
    local function selectChannel(mode,name)
        if not host.ucsCustom or not engine.validRoom(name) then return false end
        local ok,selected=pcall(client.ucs_channel,name,mode=="Joined only")
        return ok and selected==true
    end
    local function useChannel(mode,name,revision)
        generation=revision
        host.ucsMode=mode
        host.ucsAudience=mode=="Auto raid" and (host.ucsLeader and "LLRaid"..engine.tag(host.ucsLeader) or "") or name
        -- Only the local action token depends on this choice. Keep membership out of shared plans.
        host.ucsScope=engine.tag(table.concat({profileId,mode,host.ucsAudience:lower(),generation},"|"))
    end
    local function reserved(room)
        return room and room:lower()==(host.ucsAudience or ""):lower()
    end
    local function saveChannel(enabled,mode,name,revision)
        return pcall(mq.pickle,ucsFile,{character=host.me,world=world,enabled=enabled,mode=mode,
            name=mode=="Auto raid" and "" or name,generation=revision})
    end
    function host.ucsStatus()
        if not ucsSupported() then return "unsupported" end
        if host.ucsIssue then return host.ucsIssue end
        local ok,status=pcall(client.ucs_status)
        if not ok or type(status)~="string" then return "unavailable" end
        if status=="disabled" then return status end
        if not host.ucsEnabled then return "off" end
        if host.ucsMode=="Auto raid" and not host.ucsLeader then return "no raid" end
        return currentListener and status or "unavailable"
    end
    local function subscribe(enabled)
        if not ucsSupported() or not listener then return false end
        local function receive(...)
            if currentListener==receive then listener(...) end
        end
        if enabled and (host.ucsAudience=="" or host.ucsIssue) then return false end
        local ok,done=pcall(client.ucs_subscribe,topic,enabled and receive or nil)
        if ok and done then
            currentListener=enabled and receive or nil
            return true
        end
        return false
    end
    local function bindAudience()
        if currentListener then
            currentListener=nil
            subscribe(false)
        end
        if host.ucsIssue or host.ucsAudience=="" then return end
        if not selectChannel(host.ucsMode,host.ucsAudience) then
            host.ucsIssue="unavailable"
        elseif host.ucsEnabled then subscribe(true) end
    end
    function host.setAudience(mode,name,enabled)
        if not host.present() or not sameWorld() or not ucsSupported() or not host.ucsCustom then return false end
        if mode=="Auto raid" then name=""
        elseif (mode~="Named" and mode~="Joined only") or not engine.validRoom(name) then return false end
        if not saveChannel(enabled,mode,name,generation+1) then return false end
        useChannel(mode,name,generation+1)
        host.ucsIssue,host.ucsEnabled=nil,enabled
        bindAudience()
        return true
    end
    function host.setUcs(enabled)
        if not host.present() or not sameWorld() or (enabled and
            (host.ucsIssue or host.ucsStatus()=="disabled")) then return false end
        if enabled==(host.ucsEnabled==true) then return true end
        local waiting=host.ucsMode=="Auto raid" and not host.ucsLeader
        if not waiting and not subscribe(enabled) then return false end
        if saveChannel(enabled,host.ucsMode,host.ucsAudience,generation) then
            host.ucsEnabled=enabled
            return true
        end
        if not waiting then subscribe(not enabled) end
        return false
    end
    function host.sendUcs(payload)
        if not host.present() or not sameWorld() or not sameAudience() or host.ucsStatus()~="ready" then return false end
        local ok,sent=pcall(client.ucs_send,topic,payload)
        return ok and sent==true
    end

    -- Joined channels are named in plans. Their local /number comes from Modern's chat filter list.
    local observed,number,checked
    function host.room(channel,index)
        observed,checked=channel,host.now()
        local n=math.tointeger(index)
        number=n and n>=1 and n<=10 and "/"..n or nil
    end
    function host.lookup(channel)
        if engine.joined(channel) and (channel~=observed or host.now()-checked>=150) then return channel end
    end
    function host.resolve(channel)
        if channel==observed and host.now()-checked<=300 then return number end
    end
    function host.canSend(channel)
        local p = host.present()
        if not p then return false end
        local room=engine.joined(channel) or channel:match("^/%d+ (.+)$")
        if reserved(room) then return false end
        if channel == "Raid" then return p.in_raid end
        if channel == "Group" then return p.in_group end
        if channel == engine.hidden then return sameWorld() and sameAudience() and host.ucsStatus()=="ready" end
        if engine.joined(channel) then return host.resolve(channel)~=nil end
        return true
    end
    function host.send(line)
        mq.cmd(line)
        return true
    end
    function host.notify(text)
        print("Lifeline  "..text)
    end
    -- Read raw record values on request. Focus effects and latency remain player inputs.
    function host.timing(spell)
        if not host.present() then return end
        local slot=mq.TLO.Me.Gem(spell)()
        if type(slot)~="number" or slot<1 or slot>12 then return end
        local gem=mq.TLO.Me.Gem(slot)
        if not gem.Beneficial() or (gem.Name() or ""):lower()~=spell:lower() then return end
        local id=gem.ID()
        if not id or id<=0 then return end
        local record=client.spell(id)
        if record and record.cast_time>0 then
            return {cast=record.cast_time/1000, recovery=record.recovery_time/1000, recast=record.recast_time/1000}
        end
    end

    function host.refresh(e)
        local p = host.present()
        if not p then return end
        local roster, gems = {}, {}
        local raid = client.raid()
        local leader=raidLeader(raid)
        -- The roster may arrive after the player during zone-in. Never send while it is absent.
        if e.liveZoning and not leader then return end
        if leader~=host.ucsLeader then
            host.ucsLeader=leader
            if host.ucsMode=="Auto raid" then
                useChannel("Auto raid","",generation)
                bindAudience()
                host.ucsChanged()
            end
        end
        if raid and raid.active then
            for i, who in ipairs(raid.name) do
                roster[who:lower()] = {name=who, mana=raid.pct_mana[i], group=raid.group[i],
                    present=(raid.flags[i] & client.RAID_PRESENT) ~= 0}
            end
        end
        local self = roster[host.me:lower()] or {name=host.me, present=true}
        self.mana = p.max_mana > 0 and math.floor(100*p.cur_mana/p.max_mana) or -1
        roster[host.me:lower()] = self
        for slot=1,math.min(mq.TLO.Me.NumGems() or 0,12) do
            local gem = mq.TLO.Me.Gem(slot)
            if gem.Beneficial() then gems[#gems+1] = gem.Name() end
        end
        e.roster, e.gems = roster, gems
        e.current = targetName(p)
        e.zone = p.zone_id
    end

    -- Limit chat events to Lifeline's call formats. The localized wrapper supplies the speaker
    -- and channel. Protocol messages use the original [LL SY1] path exclusively.
    function host.listen(e,sync)
        host.ucsChanged=sync.ucsChanged
        listener=function(sender,payload,receivedTopic)
            if receivedTopic~=topic or type(payload)~="string" or #payload>180 or type(sender)~="string"
                or not host.present() or not sameWorld() or not sameAudience(sender) or host.ucsStatus()~="ready" then return end
            if payload:sub(1,3)=="C1 " then e.receive(sender,engine.hidden,payload)
            elseif payload:sub(1,4)=="SY1 " then sync.receive(sender,engine.hidden,payload)
            elseif payload:sub(1,3)=="L1 " then sync.liveReceive(sender,payload) end
        end
        if ucsSupported() then
            useChannel("Auto raid","",0)
            local ok,data=pcall(dofile,ucsFile)
            if ok and type(data)=="table" and data.character==host.me and data.world==world then
                -- 0.5.0 recorded only an opt-in. Preserve any more specific recorded audience.
                -- Always select an explicit name, even for compatibility with older scripts.
                local legacy=data.mode==nil and data.name==nil and data.generation==nil
                local mode,name=data.mode,data.name
                if legacy or mode=="Default" then
                    mode="Named"
                    if name==nil or name=="" then name="HSAddons" end
                end
                local rev=legacy and 0 or math.tointeger(data.generation)
                if not rev or rev<0 or rev>2147483647 then host.ucsIssue="invalid"
                elseif mode=="Auto raid" and name=="" then useChannel(mode,"",rev)
                elseif (mode=="Named" or mode=="Joined only") and engine.validRoom(name) then
                    useChannel(mode,name,rev)
                else host.ucsIssue="invalid" end
                host.ucsEnabled=data.enabled==true
            elseif not ok and type(data)=="string" and data:match("^cannot open ") then
                host.ucsEnabled=host.ucsCustom
            else
                host.ucsIssue="invalid"
            end
            if not host.ucsCustom then host.ucsIssue="update" end
            bindAudience()
        end
        local watching
        local function register(kind,prefix,separator)
            local function listen(id,pattern,part,callback)
                -- MQ scans up to the first closing quote. An apostrophe in
                -- "you're next" must stay in the body, so check the suffix here.
                local _,last=pattern:find(part,1,true)
                if kind=="custom" and last and last<#pattern then
                    local suffix=pattern:sub(last+1)
                    mq.event(id,pattern:sub(1,last),function(line,sender,second,third)
                        local body=third or second
                        if not body or body:sub(-#suffix)~=suffix then return end
                        body=body:sub(1,-#suffix-1)
                        if third then callback(line,sender,second,body)
                        else callback(line,sender,body) end
                    end)
                else mq.event(id,pattern,callback) end
            end
            local function deliver(sender,channel,route,body,tail)
                if not body then return end
                if kind=="custom" then
                    if watching and host.present() then e.receiveCustom(sender,channel,body) end
                    return
                end
                if watching and kind~="" and kind~="test" then return end
                if not host.present() then return end
                if separator then
                    if not tail then return end
                    body=body..separator..tail
                end
                if kind=="" and body:sub(1,5)=="SY1] " then
                    sync.receive(sender,route,prefix..body)
                else
                    e.receive(sender,channel,prefix..body)
                end
            end
            for channel,id in pairs({Raid=5112,Group=1414,["Tell next"]=1416}) do
                local part=prefix.."#2#"..(separator and separator.."#3#" or "")
                local pattern=client.eqstr(id,"#1#","",part)
                if (kind~="custom" or channel==watching) and pattern and pattern:find("#1#",1,true)
                    and pattern:find(part,1,true) then
                    listen("Lifeline"..id..kind,pattern,part,function(_,sender,body,tail)
                        deliver(sender,channel,channel=="Tell next" and "Tells" or channel,body,tail)
                    end)
                end
            end
            if kind=="custom" and not engine.joined(watching) then return end
            local function joined(_,sender,label,body,tail)
                if not label then return end
                local channel,index=label:match("^([a-zA-Z0-9_%-]+):(%d+)$")
                if channel and not reserved(channel) and tonumber(index)>=1 and tonumber(index)<=10 then
                    deliver(sender,"@"..channel,"/"..index.." "..channel,body,tail)
                end
            end
            local part=prefix.."#3#"..(separator and separator.."#4#" or "")
            local pattern=client.eqstr(6723,"#1#","#2#",part)
            local english="#1# tells #2#, '"..part.."'"
            if pattern and pattern:find("#1#",1,true) and pattern:find("#2#",1,true) and pattern:find(part,1,true) then
                listen("Lifeline6723"..kind,pattern,part,joined)
            end
            if pattern~=english then listen("LifelineJoined"..kind,english,part,joined) end
        end
        register("","[LL ")
        register("incoming",""," INC CH on ")
        register("successor",""," you're next!! ")
        for kind,prefix in pairs(engine.calls) do register(kind,prefix) end
        -- Only the opener subscribes to custom text, on the visible route
        -- while a manual healer is assigned. Never put user text in a pattern.
        function host.watchFormats(channel)
            if watching==channel then return end
            if watching then
                for _,id in ipairs({"5112","1414","6723","Joined"}) do mq.unevent("Lifeline"..id.."custom") end
            end
            watching=channel
            if watching then register("custom","") end
        end
    end
    return host
end
