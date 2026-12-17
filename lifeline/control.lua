-- Live raid changes are scoped to one reviewed distribution, character and UCS audience.
-- A session can update a display. It cannot run commands, edit socials or write a plan.
return function(engine,host,state)
    local live={}
    local active,invitation
    local me=host.me
    local message,serial="",0
    local heartbeat,timeout=5000,15000
    local nextPoll=0
    local function same(a,b) return a and b and a:lower()==b:lower() end
    local function name(n) return type(n)=="string" and #n<=32 and n:match("^[A-Za-z]+$") end
    local function ms(n) return math.floor(n*1000+0.5) end
    local function fail(why) message=why return false end
    local function connected()
        return host.present() and host.ucsStatus()=="ready" and host.canSend(engine.hidden)
    end
    local function current(s)
        return s and s.scope==host.ucsScope and s.leader==host.raidLeader()
            and (s.failover or host.raidMember(s.coordinator)~=nil)
    end
    local function send(s,body)
        local frame="L1 "..s.id.." "..body
        return #frame<=180 and current(s) and connected() and host.sendUcs(frame)
    end
    local function clearSession()
        if active and not active.observer then state.clearLive() end
        active,state.liveActive,state.liveObserver,state.mirror=nil,false,false,nil
        state.liveZoning=nil
        serial=serial+1
    end
    function live.clear()
        clearSession()
        invitation,state.liveInvite=nil,nil
        if host.resetRaid then host.resetRaid() end
        message=""
    end
    function state.planChanged()
        if active and same(me,active.coordinator) then send(active,"X") end
        live.clear()
    end
    function live.suspend()
        invitation,state.liveInvite=nil,nil
        if active and not state.liveZoning then
            state.liveZoning=true
            active.ready,active.disconnected,active.zoneDeadline=false,true,nil
            serial=serial+1
            if host.resetRaid then host.resetRaid() end
        end
    end
    function live.supersede(sender,version)
        if active and same(sender,active.coordinator) and version>active.version then
            clearSession()
            message="New rotation from "..sender..". Review the new offer."
        end
    end
    function live.eligible(sender,plan)
        return plan and plan.chain and host.raidLeader()~=nil and host.raidMember(sender)~=nil
    end
    local function make(sender,version,id,plan,observer)
        local leader=host.raidLeader()
        if not leader or not live.eligible(sender,plan) then return end
        local sid=engine.tag(table.concat({leader,sender:lower(),version,id},"|"))
        return {id=sid,version=version,coordinator=sender,scope=host.ucsScope,leader=leader,base=plan,observer=observer,
            target=plan.c.target,second=plan.c.second,delay=ms(plan.gaps[1]),clock=0,
            policy=0,access="Coordinator",delegates="",named={},failover=false,allowTank=true,allowDelay=true,
            beat=0,deadUntil=0,nextBeat=0,refreshAt=0,readyAt=0,contact=host.now(),history={}}
    end
    local function record(s,change)
        s.last=change
        table.insert(s.history,1,change)
        if #s.history>4 then table.remove(s.history) end
    end
    local function apply(s,change)
        if not s.observer and not state.applyLive(s.target,s.second,s.delay) then return false end
        if change then
            record(s,change)
            if not s.observer then state.note(change) end
        end
        return true
    end
    local function begin(s)
        if not current(s) or not connected() then return fail("Raid or channel changed. Share again.") end
        if active and active.id==s.id and active.observer==s.observer then return true end
        clearSession()
        active=s
        s.ready=true
        invitation,state.liveInvite=nil,nil
        state.liveActive,state.liveObserver=true,s.observer
        message=s.observer and "Observing only. Your plan is unchanged." or "Live changes last for this session."
        if not s.observer then
            state.mirror=function(body)
                if current(s) then return send(s,body) end
            end
        end
        nextPoll=0
        return true
    end
    function live.host(version,id,plan)
        local s=make(me,version,id,plan,false)
        if s then
            if active and active.id==s.id then
                if active.clock>0 or active.policy>0 then active.refresh="policy" end
            else begin(s) end
        end
    end
    function live.owns(version,id)
        return active and same(me,active.coordinator) and
            active.id==engine.tag(table.concat({active.leader,me:lower(),version,id},"|"))
    end
    function live.accept(item)
        local s=make(item.sender,item.version,item.id,engine.parse(state.config,me),false)
        if not s or not begin(s) then return fail("Live controls unavailable. Review raid membership.") end
        return true
    end
    -- Non-healers may explicitly observe a raid plan without receiving or installing hotkeys.
    function live.invite(item,plan)
        if active or not live.eligible(item.sender,plan) then return end
        local s=make(item.sender,item.version,item.id,plan,true)
        if not s then return end
        invitation={session=s,ticket=item.ticket,expires=item.expires}
        state.liveInvite=item.sender
    end
    function live.trust(who)
        if who~="" and invitation and not same(invitation.session.coordinator,who) then
            invitation,state.liveInvite=nil,nil
        end
    end

    -- Remote zoning has no distinct Lua event. A missed heartbeat alone is inconclusive.
    -- Require three missed intervals while our own raid channel is connected.
    local function unavailable(s)
        if not s.failover or not s.ready or s.disconnected then return end
        local known=host.raidDead(s.coordinator)
        if known==true then s.deadUntil=host.now()+5000
        elseif known==false then s.deadUntil=0 end
        if host.now()<s.deadUntil then return "Dead" end
        if same(s.coordinator,me) then return end
        if host.raidLinkdead and host.raidLinkdead(s.coordinator) then return "Linkdead" end
        if host.now()-s.contact>=timeout then return "No contact" end
    end
    local function role(s,who,dead)
        if same(who,s.coordinator) then return "Coordinator",true end
        if s.access=="Everyone" then return "Raid member",true end
        if s.access=="Delegates" and s.named[who:lower()] then return "Delegate",true end
        if s.failover and dead then return "Failover",true end
        return s.observer and "Observer" or "Member",false
    end
    local function signature(s)
        return engine.tag(table.concat({s.target,s.second,s.delay,s.clock},"|"))
    end
    local function token(s,reason)
        return table.concat({s.id,serial,s.policy,signature(s),reason or "-"},":")
    end
    local function view()
        local s=active
        local v={active=s~=nil,message=message,capable=host.ucsCustom==true}
        if not s then
            if invitation and invitation.expires>host.now() then
                local i=invitation.session
                v.invitation={sender=i.coordinator,target=i.target,ticket=invitation.ticket}
            end
            v.reason="Distribute or accept a raid rotation via Hidden UCS."
            return v
        end
        -- Draw from the half-second pulse. Re-read the roster at confirmation and reception.
        local title,allowed=role(s,me,s.reason)
        local ready=s.ready and not s.disconnected
        v.role,v.dead,v.token=title,s.reason=="Dead",token(s,s.reason)
        v.failoverReason,v.history=s.reason,s.history
        local channel=s.base.c.channel
        if channel=="Raid" or engine.joined(channel) then v.noticeRoute=channel end
        local elapsed=host.now()-s.contact
        if ready and s.failover and not s.reason and not same(me,s.coordinator) and elapsed>6000 then
            v.grace=math.max(0,math.ceil((timeout-elapsed)/1000))
        end
        v.canManage=ready and same(me,s.coordinator)
        v.canTank=ready and allowed and s.allowTank
        v.canDelay=ready and allowed and s.allowDelay and s.base.timed
        v.reason=not ready and "Check raid membership and Hidden UCS." or not allowed and
            ("Only "..s.coordinator.." or authorized raid members can make changes.") or
            "The coordinator controls which changes are allowed."
        for _,k in ipairs({"coordinator","target","second","access","delegates","failover","allowTank","allowDelay","last","observer"}) do
            v[k]=s[k]
        end
        v.delay,v.baseDelay,v.timed=s.delay/1000,s.base.gaps[1],s.base.timed
        v.preset,v.count=s.base.c.preset,#s.base.order
        local shift=v.delay-v.baseDelay
        v.minGap,v.maxGap=math.min(table.unpack(s.base.gaps))+shift,math.max(table.unpack(s.base.gaps))+shift
        v.cycle=s.cycle or s.base.cycle
        v.warning=s.warning or s.base.warning
        return v
    end
    local function rights(s,t,fromOwner)
        if type(t)~="table" or type(t.allowTank)~="boolean" or type(t.allowDelay)~="boolean"
            or type(t.failover)~="boolean" then return end
        local mode=t.access
        if mode~="Coordinator" and mode~="Delegates" and mode~="Everyone" then return end
        local list,seen={},{}
        if mode=="Delegates" then
            if type(t.delegates)~="string" or #t.delegates>110 then return end
            for who in t.delegates:gmatch("[^,%s]+") do
                if not name(who) or #list>=3 or same(who,s.coordinator) or seen[who:lower()] then return end
                -- A refresh can list someone who has since left. Check the roster
                -- when granting access locally and again on each incoming change.
                local member=fromOwner and who or host.raidMember(who)
                if not member then return end
                list[#list+1]=member
                seen[who:lower()]=true
            end
            if #list==0 then return end
        end
        return {access=mode,delegates=table.concat(list,", "),named=seen,failover=t.failover,
            allowTank=t.allowTank,allowDelay=t.allowDelay}
    end
    local function policyBody(seq,r)
        local delegates=r.delegates~="" and r.delegates:gsub(" ","") or "-"
        return ("P %d %s %d%d%d %s"):format(seq,r.access,r.allowTank and 1 or 0,
            r.allowDelay and 1 or 0,r.failover and 1 or 0,delegates)
    end
    local function setPolicy(s,seq,r)
        for k,v in pairs(r) do s[k]=v end
        s.policy,s.deadUntil,s.nextBeat,s.contact=seq,0,host.now()+heartbeat,host.now()
        s.reason,s.reported,s.recoverUntil=nil,nil,nil
        s.previous=nil
        record(s,s.coordinator.." changed permissions.  /  "..s.access)
        message="Permissions updated."
    end
    local function change(s,base,field,value,localAction)
        local t={target=base.target,second=base.second,delay=base.delay}
        if field=="delay" then
            if not s.allowDelay or not s.base.timed then return nil,"Delay adjustments are off." end
            if not value or value<500 or value>60000 or value%100~=0 then
                return nil,"Use 0.5 to 60 seconds in tenths."
            end
        elseif field=="target" or field=="second" and base.second~="" then
            if not s.allowTank or not name(value) then return nil,"Choose an eligible raid tank." end
            local who
            if localAction then who=host.raidTank(value) else who=host.raidMember(value) end
            if not who then return nil,"Choose a living raid player in your zone." end
            value=who
        else return nil,"Unknown change." end
        if t[field]==value then return nil,"Choose a different value." end
        t[field]=value
        local plan,why=engine.adjusted(s.base,t.target,t.second,t.delay)
        if not plan then return nil,why end
        t.cycle,t.warning=plan.cycle,plan.warning
        return t
    end
    local function describe(field,value)
        if field=="delay" then return ("%gs"):format(value/1000) end
        return value
    end
    local function notice(s,field,result)
        local channel=s.base.c.channel
        local prefix
        if channel=="Raid" then prefix="/rsay"
        elseif engine.joined(channel) and host.resolve then prefix=host.resolve(channel) end
        if not prefix or not host.canSend(channel) then return end
        local label=field=="delay" and ("First gap on "..s.target)
            or field=="second" and "Second tank swap" or "Tank swap"
        return prefix.." "..label.."  "..describe(field,s[field]).." to "..describe(field,result[field])
    end
    local function applyChange(s,sender,base,field,t)
        local label=field=="target" and "tank" or field=="second" and "second tank" or "next gap"
        local line=sender.." changed "..label.."  /  "..describe(field,base[field]).." → "..describe(field,t[field])
        s.previous,s.writer,s.clock=base,sender:lower(),base.clock+1
        s.target,s.second,s.delay,s.cycle,s.warning=t.target,t.second,t.delay,t.cycle,t.warning
        message=""
        apply(s,line)
    end
    local function copy(s)
        return {clock=s.clock,target=s.target,second=s.second,delay=s.delay}
    end
    local function queueRefresh(s)
        if s.refresh or host.now()<s.refreshAt then return false end
        s.refresh,s.refreshAt="policy",host.now()+4000
        return true
    end
    function live.ack(sender)
        local s=active
        if s and same(s.coordinator,me) and (s.clock>0 or s.policy>0) and host.raidMember(sender) then
            queueRefresh(s)
        end
    end

    function live.action(action,key,t)
        if action=="live" then return view() end
        if action=="observe" then
            if active or not invitation or key~=invitation.ticket or invitation.expires<=host.now() then
                return fail("Invitation expired. Ask for another share.")
            end
            if not begin(invitation.session) then return false end
            if not send(active,"Q") then message="Observing. Request a refresh when UCS is ready." end
            return true
        end
        local s=active
        if not s then return fail("No active raid session.") end
        local reason=unavailable(s)
        s.reason=reason
        if key~=token(s,reason) then return fail("Live settings changed. Review again.") end
        local owner=same(me,s.coordinator)
        if action=="leaveLive" then
            local closed=not owner or send(s,"X")
            clearSession()
            message=closed and "Left live controls." or "Left locally. UCS could not notify the team."
            return true
        end
        if not s.ready or s.disconnected or not connected() or not current(s) then
            return fail("Raid or channel changed. Check Sync.")
        end
        if action=="refreshLive" then
            if owner then
                if not queueRefresh(s) then return fail("Refresh already requested. Wait a few seconds.") end
            elseif not send(s,"Q") then return fail("UCS refused the request. Try again later.") end
            message="Refresh requested."
            return true
        end
        if action=="permissions" then
            if not owner then return fail("Only the coordinator can edit permissions.") end
            local r=rights(s,t)
            if not r then return fail("Choose up to three distinct raid members other than yourself.") end
            if not send(s,policyBody(s.policy+1,r)) then return fail("UCS refused the update. Permissions unchanged.") end
            setPolicy(s,s.policy+1,r)
            return true
        end
        if (action~="adjust" and action~="previewLive") or type(t)~="table" then return false end
        local _,allowed=role(s,me,reason)
        if not allowed then return fail("You do not have permission for this change.") end
        local value=t.value
        -- The compact view shows a periodically refreshed target. Check it again
        -- at the press, before sending either the quiet update or its announcement.
        if t.fromTarget and ((t.field~="target" and t.field~="second") or not name(value)
            or not host.currentTarget or not same(host.currentTarget(),value)) then
            return fail("Target changed. Review the swap again.")
        end
        if t.field=="delay" then
            value=tonumber(value)
            if not value or not (value>=0.5 and value<=60) or math.abs(ms(value)/1000-value)>0.000001 then
                return fail("Use 0.5 to 60 seconds in tenths.")
            end
            value=ms(value)
        end
        local result,why=change(s,s,t.field,value,true)
        if not result then return fail(why) end
        if action=="previewLive" then return notice(s,t.field,result) end
        -- Only a local confirmation may announce a change. Regenerate the whole line
        -- and verify the reviewed channel number again before submitting either message.
        local line
        if t.announce then
            line=notice(s,t.field,result)
            if not line or t.reviewed~=line then return fail("Call channel changed. Review again.") end
        end
        local body=("U %d %d %s %s %s"):format(s.policy,s.clock+1,signature(s),t.field,result[t.field])
        if not send(s,body) then return fail("UCS refused the update. Nothing changed.") end
        applyChange(s,me,copy(s),t.field,result)
        if line and host.send(line)==false then message="Live change sent. Announce the change manually." end
        return true
    end

    -- Only the sender supplied by UCS is authoritative. Control frames never pass
    -- through the ordinary event parser, command interpreter or the social editor.
    local function receivePolicy(s,body)
        local rev,mode,a,b,c,members=body:match("^P (%d+) (%a+) ([01])([01])([01]) ([A-Za-z,%-]+)$")
        if not rev or #rev>8 or tonumber(rev)<=s.policy then return end
        local r=rights(s,{access=mode,allowTank=a=="1",allowDelay=b=="1",failover=c=="1",delegates=members},true)
        if r and policyBody(tonumber(rev),r)==body then setPolicy(s,tonumber(rev),r) end
    end
    local function snapshotBody(s)
        return ("%d %d %s %s %d"):format(s.policy,s.clock,s.target,s.second~="" and s.second or "-",s.delay)
    end
    local function receiveSnapshot(s,body,recovery)
        local rev,clock,tank,second,delay=body:match("^(%d+) (%d+) (%a+) ([%a%-]+) (%d+)$")
        if not rev or #rev>8 or #clock>8 or #delay>5 or tonumber(rev)~=s.policy
            or tonumber(clock)<s.clock then return end
        if second=="-" then second="" end
        if recovery and (tonumber(clock)<=s.clock or not s.failover or
            not s.allowTank and (s.target~=tank or s.second~=second) or
            not s.allowDelay and tonumber(delay)~=s.delay) then return end
        if (tank~=s.base.c.target and not host.raidMember(tank))
            or (second~=s.base.c.second and not host.raidMember(second)) then return end
        delay=tonumber(delay)
        if delay~=ms(s.base.gaps[1]) and delay%100~=0 then return end
        local plan=engine.adjusted(s.base,tank,second,delay)
        if not plan then return end
        s.target,s.second,s.delay,s.clock=tank,second,delay,tonumber(clock)
        s.cycle,s.warning,s.previous=plan.cycle,plan.warning,nil
        message=recovery and "Recovered raid changes from "..recovery.."." or "Refreshed from "..s.coordinator.."."
        apply(s,message)
        if recovery then s.refresh="state" end
    end
    local function receiveChange(s,sender,body)
        local rev,clock,prior,field,value=body:match("^U (%d+) (%d+) (%x+) (%a+) ([%w]+)$")
        if not rev or #rev>8 or #clock>8 or #prior~=8 then return end
        rev,clock=tonumber(rev),tonumber(clock)
        if rev~=s.policy or clock<s.clock then return end
        local _,allowed=role(s,sender,unavailable(s))
        if not allowed then return end
        -- Simultaneous edits to the same reviewed state resolve by canonical sender
        -- name, so each peer chooses the same result regardless of arrival order.
        local base
        if clock==s.clock+1 then base=copy(s)
        elseif clock==s.clock and s.previous and sender:lower()>s.writer then base=s.previous
        else
            if clock>s.clock then message="Missed a change. Request a refresh." end
            return
        end
        if signature(base)~=prior then return end
        if field=="delay" then
            if not value:match("^%d+$") or #value>5 then return end
            value=tonumber(value)
        end
        local result=change(s,base,field,value,false)
        if result then applyChange(s,sender,base,field,result) end
    end
    -- A coordinator who missed edits while away asks the last writer for the newer
    -- settings. Only that brief, explicitly enabled recovery can update the coordinator.
    local function receiveBeat(s,body)
        local rev,n,down,clock,ask=body:match("^H (%d+) (%d+) ([01]) (%d+) ([01])$")
        if not s.failover or not rev or #rev>8 or #n>8 or #clock>8 or tonumber(rev)~=s.policy
            or tonumber(n)<=s.beat then return end
        s.beat,s.contact=tonumber(n),host.now()
        s.deadUntil=down=="1" and host.now()+7000 or 0
        local previous=s.reason
        s.reason=down=="1" and "Dead" or nil
        if previous~=s.reason then serial=serial+1 end
        if ask=="1" and s.writer==me:lower() and s.clock>tonumber(clock) then
            send(s,"R "..n.." "..snapshotBody(s))
        elseif s.clock<tonumber(clock) then
            message="Missed a change. Request a refresh."
        end
    end
    function live.receive(sender,line)
        local s=active
        if not s or not name(sender) or same(sender,me) or type(line)~="string" or #line>180
            or line:find("[^ -~]") then return end
        local id,body=line:match("^L1 (%x+) (.+)$")
        if id~=s.id or s.disconnected or not connected() or not current(s) or not host.raidMember(sender) then return end
        local owner=same(sender,s.coordinator)
        if body:sub(1,3)=="C1 " then
            if not s.observer then state.receive(sender,engine.hidden,body,true) end
        elseif body=="Q" and same(me,s.coordinator) then
            queueRefresh(s)
        elseif body:sub(1,2)=="R " and same(me,s.coordinator) and s.recoverUntil and host.now()<s.recoverUntil then
            local n,data=body:match("^R (%d+) (.+)$")
            if n==tostring(s.beat) then receiveSnapshot(s,data,sender) end
        elseif body:sub(1,2)=="U " then receiveChange(s,sender,body)
        elseif owner then
            if body=="X" then
                clearSession()
                message=sender.." ended live controls."
            elseif body:sub(1,2)=="P " then receivePolicy(s,body)
            elseif body:sub(1,2)=="S " then receiveSnapshot(s,body:sub(3))
            elseif body:sub(1,2)=="H " then receiveBeat(s,body) end
        end
    end
    function live.pulse(busy)
        local now=host.now()
        if now<nextPoll then return end
        nextPoll=now+500
        if invitation and (now>=invitation.expires or not current(invitation.session)) then
            state.liveInvite,invitation=nil,nil
        end
        local s=active
        if not s then return end
        if state.liveZoning then
            s.zoneDeadline=s.zoneDeadline or now+timeout
            if not host.raidLeader() and now<s.zoneDeadline then return end
            state.liveZoning=nil
        end
        if not current(s) then
            live.clear()
            message="Raid changed. Review a fresh share."
            return
        end
        local owner=same(me,s.coordinator)
        s.ready=not not connected()
        if not s.ready then
            if not s.disconnected then serial=serial+1 end
            s.disconnected,s.reason,s.deadUntil=true,nil,0
            return
        end
        if s.disconnected then
            s.disconnected,s.nextBeat=false,0
            if not owner then
                s.contact=now
                send(s,"Q")
            end
        end
        local reason=unavailable(s)
        if reason~=s.reason then
            serial=serial+1
            s.reason=reason
            message=reason and ("Raid failover active. "..reason..".") or "Coordinator access restored."
        end
        if not owner then return end
        local down=reason=="Dead"
        if s.failover and (now>=s.nextBeat or down~=(s.reported==true)) then
            local recover=now-s.contact>=timeout
            if send(s,("H %d %d %d %d %d"):format(s.policy,s.beat+1,down and 1 or 0,s.clock,recover and 1 or 0)) then
                s.beat,s.reported,s.nextBeat,s.contact=s.beat+1,down,now+heartbeat,now
                s.recoverUntil=recover and now+3500 or nil
            else s.nextBeat=now+1000 end
            return
        end
        if not busy and s.refresh and now>=s.readyAt then
            local body=s.refresh=="policy" and policyBody(s.policy,s) or "S "..snapshotBody(s)
            if send(s,body) then
                s.refresh=s.refresh=="policy" and "state" or nil
                s.readyAt=now+1250
            else
                s.refresh=nil
                message="Refresh interrupted. Retry when UCS is ready."
            end
        end
    end
    return live
end
