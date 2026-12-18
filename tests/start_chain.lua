-- Complete a visible-channel check in tests focused on subsequent turns.
-- Simulate missing members of the lane. Consume only check traffic.
return function(engine,...)
    local players={...}
    local s=players[1][1].snapshot()
    local function member(name)
        for _,pair in ipairs(players) do
            if pair[1].me==name then return pair end
        end
        local lines={}
        local host={me=name,now=function() return 100 end,present=function() return true end,
            resolve=function() return "/2" end,send=function(line) lines[#lines+1]=line return true end}
        return {engine.new(host,s.config),lines}
    end
    local lead=member(s.order[1])
    local peers={}
    for i=2,#s.order do table.insert(peers,member(s.order[i])) end
    if s.config.backup~="" and (not s.lane or s.lane==s.config.lane) then
        table.insert(peers,member(s.config.backup))
    end
    local function message(pair,action,...)
        local before=#pair[2]
        pair[1].act(action,...)
        assert(#pair[2]==before+1,action)
        local line=table.remove(pair[2])
        if action=="reply" then return assert(line:match("^/tell "..s.order[1].." (.+)$")) end
        return assert(line:match("^/%w+ (.+)$"))
    end
    local request=message(lead,"run")
    local id=lead[1].snapshot().check.id
    for _,peer in ipairs(peers) do
        peer[1].receive(s.order[1],s.config.channel,request)
        local answer=message(peer,"reply",id,"Ready")
        lead[1].receive(peer[1].me,"Tell next",answer)
    end
    local start=message(lead,"begin",id)
    for _,peer in ipairs(peers) do
        peer[1].receive(s.order[1],s.config.channel,start)
        assert(not peer[1].snapshot().needsCheck)
    end
end
