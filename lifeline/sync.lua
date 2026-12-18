-- Hotkey proposals and named presets carry typed fields, never commands, bindings or slots.
-- A short checksum detects chat damage. The receiving player decides whom to trust.
local prefix,hiddenPrefix = "[LL SY1] ","SY1 "
local partSize, maxParts, hiddenParts, lifetime = 144, 7, 14, 180000

-- Each social can contain delimiters, spaces and punctuation. Use unpadded
-- base64 with . and - so even literal underscores survive SY1's space mapping.
local alphabet="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789.-"
local function packText(text)
    local out={}
    for i=1,#text,3 do
        local a,b,c=text:byte(i,i+2)
        local block=(a<<16)|((b or 0)<<8)|(c or 0)
        for j=0,math.min(3,#text-i+1) do
            local n=((block>>(18-6*j))&63)+1
            out[#out+1]=alphabet:sub(n,n)
        end
    end
    return table.concat(out)
end
local function unpackText(text)
    if #text>128 or #text%4==1 then return end -- 96 bytes per template
    local out,bits,value={},0,0
    for i=1,#text do
        local n=alphabet:find(text:sub(i,i),1,true)
        if not n then return end
        value,bits=(value<<6)|(n-1),bits+6
        if bits>=8 then
            bits=bits-8
            out[#out+1]=string.char((value>>bits)&255)
        end
    end
    return table.concat(out)
end
local function name(s)
    return type(s)=="string" and #s<=32 and s:match("^[A-Za-z]+$")
end
local function eq(a,b) return a:lower()==b:lower() end
local function ms(n) return tostring(math.floor(n*1000+0.5)) end
local function encode(engine,p)
    local c=p.c
    local timed = c.preset=="No downtime CCH"
    local s=table.concat({
        c.style,c.preset,c.channel,p.aim=="tank" and c.target or "",
        c.preset=="Alternating tanks" and c.second or "", table.concat(p.members,","),
        p.chain and c.backup or "", p.relay and "" or c.spell, ms(c.interval),
        c.style=="Staggered CCH" and c.gaps or "", c.preset=="Paired CCH" and c.lane or 1,
        timed and ms(c.cast) or "0",timed and ms(c.recovery) or "0",
        timed and ms(c.recast) or "0",timed and ms(c.buffer) or "0"
    },"|")
    -- A 16th field makes older clients reject split plans instead of sending
    -- control traffic to the visible channel. Each player selects their own UCS room.
    if c.internal then
        local manual=(c.manual or ""):gsub(", ",",")
        -- UCS1 always uses all six positions in engine.formatKeys order, even
        -- with no manual players. Default socials keep existing plan IDs.
        if p.custom then
            local formats={}
            for i,key in ipairs(engine.formatKeys) do formats[i]=packText(c[key]) end
            s=s.."|UCS1|"..manual.."|"..table.concat(formats,"|")
        else s=s.."|UCS"..(manual~="" and "|"..manual or "") end
    end
    return (s:gsub(" ","_"))
end
local function safe(s,split)
    return #s>0 and #s<=(split and hiddenParts or maxParts)*partSize and s:match("^[A-Za-z0-9_.,'|:@%-]+$")
end
local function decode(engine,raw,me)
    if not safe(raw,true) then return end
    local f={}
    for v in (raw.."|"):gmatch("([^|]*)|") do
        f[#f+1]=(#f==2 and v:sub(1,1)=="@") and v or v:gsub("_"," ")
    end
    local custom=f[16]=="UCS1" and #f==17+#engine.formatKeys
    if not custom and #f~=15 and not ((#f==16 or #f==17) and f[16]=="UCS") then return end
    for i=9,15 do
        if i~=10 and not f[i]:match("^%d%d?%d?%d?%d?%d?%d?$") then return end
    end
    local c={style=f[1],preset=f[2],channel=f[3],target=f[4],second=f[5],order=f[6],backup=f[7],
        spell=f[8],interval=tonumber(f[9])/1000,gaps=f[10],lane=tonumber(f[11]),
        internal=#f>15,manual=f[17] or ""}
    if custom then
        for i,key in ipairs(engine.formatKeys) do
            c[key]=unpackText(f[17+i])
            if not c[key] then return end
        end
    end
    if c.preset=="No downtime CCH" then
        c.cast,c.recovery,c.recast,c.buffer=f[12]/1000,f[13]/1000,f[14]/1000,f[15]/1000
    end
    local p=engine.parse(c,me)
    if p and encode(engine,p)==raw then return p end
end

-- A preset name can include both underscores and spaces. Only the name field uses
-- @ as a space so existing channel names and hotkey plans keep their wire format.
local function presetName(s)
    return type(s)=="string" and #s<=32 and s:sub(-1)~=" " and s:match("^[A-Za-z0-9][A-Za-z0-9 ._'%-]*$")
end
local function decodePreset(engine,data,me)
    local title,fields=data:match("^([^|]+)|(.+)$")
    if not title then return end
    title=title:gsub("@"," ")
    if presetName(title) then return decode(engine,fields,me),title end
end

local function assignments(p)
    local names={table.unpack(p.members)}
    if p.chain and p.c.backup~="" then names[#names+1]=p.c.backup end
    return names
end
local function assigned(p,me)
    for _,who in ipairs(assignments(p)) do
        if eq(who,me) then return true,p.manual and p.manual[who] end
    end
end
local function row(p,who)
    local r={name=who,role="Direct",next="",target=p.aim=="tank" and p.c.target or p.aim}
    if not p.chain then return r end
    r.manual=p.manual and p.manual[who]
    r.role="Cover"
    for i,member in ipairs(p.order) do
        if eq(who,member) then
            r.role=(p.lane and (p.lane==1 and "A" or "B") or "#")..i
            r.next=p.order[i%#p.order+1]
            r.target=p.targets[i]
            if p.timed then r.offset=p.offsets[i] end
            break
        end
    end
    return r
end
local function drafts(engine,c,host)
    local test=engine.new({me=host.me,ucsScope=host.ucsScope,ucsAudience=host.ucsAudience},c)
    local list={}
    for _,kind in ipairs({"heal","skip","sos"}) do
        local d=test.draft(kind)
        if d then list[#list+1]=d end
    end
    return list
end
local function numbered(route)
    if type(route)~="string" then return end
    local n,label=route:match("^/(%d+) ([a-zA-Z0-9_%-]+)$")
    if n and #label<=64 and tonumber(n)>=1 and tonumber(n)<=10 and tostring(tonumber(n))==n then
        return "/"..n.." "
    end
end

return function(engine,host,state,library,createLive)
    local me=host.me
    local hidden=engine.hidden
    local function validRoute(route)
        return route==hidden or route=="Raid" or route=="Group" or route=="Tells" or numbered(route)
    end
    local function hiddenReady()
        return host.ucsStatus and host.ucsStatus()=="ready" and type(host.sendUcs)=="function" and host.canSend(hidden)
    end
    local sync={}
    local live=createLive and createLive(engine,host,state)
    function sync.liveReceive(sender,line)
        if live then live.receive(sender,line) end
    end
    local current,raw,digest,revision,board
    local sent,queue,offer,accepted,presetOffer
    local trusted,partial,latest="",{},{}
    local nextSend,lastVersion=0,0
    local generated=0
    local message="Review settings and recipients before sharing."
    local function report(text) message=text return false end
    local function checkRoute(route,c)
        if c.internal and route~=hidden then
            return report("This plan shares through Hidden UCS. Review the channel in Sync.")
        end
        if route==hidden and not hiddenReady() then return report("Hidden UCS unavailable. Check Sync and wait for ready.") end
        if not host.canSend(route) then return report("Join the selected group or raid first.") end
        return true
    end
    local function dismiss()
        offer,state.inbox=nil,nil
    end
    local function dismissPreset()
        presetOffer,state.presetInbox=nil,nil
    end
    function sync.cancel()
        if queue then report("Sharing stopped. Resend to reach missing healers.") end
        queue,partial=nil,{}
    end
    function sync.leave()
        if live then live.suspend() end
        sync.cancel()
        dismiss()
        dismissPreset()
    end
    -- A room switch invalidates an old review even if the same leader shares the same plan there.
    function sync.ucsChanged()
        if live then live.clear() end
        local hiddenPlan=state.config.internal or state.config.channel==hidden
        if queue and (queue.route==hidden or (hiddenPlan and queue.kind=="P")) then queue=nil end
        for k,v in pairs(partial) do if v.route==hidden then partial[k]=nil end end
        for k,v in pairs(latest) do if v.hidden then latest[k]=nil end end
        if offer and (offer.route==hidden or offer.config.channel==hidden) then dismiss() end
        if presetOffer and (presetOffer.route==hidden or presetOffer.config.channel==hidden) then dismissPreset() end
        if sent and (sent.route==hidden or hiddenPlan) then sent=nil end
        if accepted and (accepted.route==hidden or hiddenPlan) then accepted=nil end
        -- The host already switched audiences. Never send a previous room's reply here.
        if hiddenPlan then state.act("leaveZone") end
        message=hiddenPlan and "UCS changed. Rotation stopped. Review your buttons and restart." or
            "UCS changed. Share again to collect fresh replies."
    end
    local function refresh()
        if revision==state.revision then return end
        revision=state.revision
        current=engine.parse(state.config,me)
        raw=current and encode(engine,current)
        digest=raw and engine.tag(raw)
        if queue and queue.kind=="P" and queue.raw~=raw then sync.cancel() end
        if accepted and accepted.raw~=raw then accepted=nil end
        board={}
        if not current then return end
        for _,who in ipairs(assignments(current)) do
            local p=current.lane and engine.parse(current.c,who) or current
            board[#board+1]=row(p,who)
        end
    end
    local function activeSender(sender,route)
        if trusted~="" then return eq(sender,trusted) end
        return route=="Group" or state.roster and state.roster[sender:lower()]
    end
    local function prune()
        local now=host.now()
        for k,v in pairs(partial) do if v.expires<=now then partial[k]=nil end end
        if offer and offer.expires<=now then dismiss() report("Offer expired. Ask for a resend.") end
        if presetOffer and presetOffer.expires<=now then dismissPreset() report("Preset expired. Ask for a resend.") end
    end
    local function view()
        refresh()
        prune()
        local recipients=0
        for _,r in ipairs(board) do
            local entry=sent and sent.status[r.name:lower()]
            if r.manual then r.status="Manual"
            elseif eq(r.name,me) then r.status="Local"
            else
                recipients=recipients+1
                r.status=not sent and "Unsent" or sent.raw~=raw and "Needs update" or entry or "Unsent"
            end
        end
        return {rows=board,recipients=recipients,id=digest,offer=offer,accepted=accepted,presetOffer=presetOffer,
            trusted=trusted,message=message,route=queue and queue.route or sent and sent.route,
            updated=sent and sent.raw~=raw,version=sent and sent.version,
            warning=current and current.warning, cycle=current and current.cycle,
            queued=queue and #queue.lines or 0,channel=queue and numbered(queue.route) and queue.route}
    end

    local function nextVersion()
        lastVersion=math.max(lastVersion+1,host.epoch and host.epoch() or os.time())
        return lastVersion
    end
    -- Only a confirmed press creates a queue. A preset uses its own revision and
    -- recipient, independent of the active plan and the readiness board.
    local function enqueue(kind,data,version,id,route,destinations)
        if route==hidden then
            destinations[1]=""
        elseif route~="Tells" then
            destinations[1]=numbered(route) or (route=="Group" and "/gsay " or "/rsay ")
        end
        -- UCS supplies the sender. A ten-digit revision and two-digit part numbers fit in 176 bytes.
        local header=route==hidden and hiddenPrefix..kind or prefix..kind.." "..me
        local total=math.ceil(#data/partSize)
        local lines={}
        for _,to in ipairs(destinations) do
            for i=1,total do
                local chunk=data:sub((i-1)*partSize+1,i*partSize)
                lines[#lines+1]=to..header..(" %d %s %d/%d %s"):format(version,id,i,total,chunk)
            end
        end
        queue={route=route,lines=lines,raw=data,kind=kind,expires=host.now()+math.max(lifetime,#lines*1600+10000)}
    end
    local function distribute(route,id)
        refresh()
        if not current or id~=digest or queue or not validRoute(route) or not host.present() then
            return report("Plan or channel changed. Review again.")
        end
        if not safe(raw,current.c.internal) or not decode(engine,raw,me) then return report("Cannot share these fields. Check names and spell.") end
        if not checkRoute(route,current.c) then return false end
        local destinations,peers={},{}
        for _,r in ipairs(board) do
            if not r.manual and not eq(r.name,me) then
                peers[r.name:lower()]="Pending"
                if route=="Tells" then destinations[#destinations+1]="/tell "..r.name.." " end
            end
        end
        if not next(peers) then return report("Add other healers in Setup first.") end
        if not sent or sent.raw~=raw or (route==hidden)~=(sent.route==hidden)
            or (live and route==hidden and not live.owns(sent.version,digest) and live.eligible(me,current)) then
            sent={version=nextVersion(),status=peers,raw=raw}
        end
        sent.route=route
        enqueue("P",raw,sent.version,digest,route,destinations)
        message=route==hidden and "Sharing via Hidden UCS. Replies use the same channel." or
            "Sharing via "..route..". Replies arrive by tell."
        return true
    end
    local function previewPreset(title)
        if not library or not presetName(title) then return end
        local entry=library.action("load",title)
        if not entry.ok or not presetName(entry.name) then return end
        local p=engine.parse(entry.config,me)
        if not p then return end
        local data=entry.name:gsub(" ","@").."|"..encode(engine,p)
        local public=safe(data,p.c.internal) and decodePreset(engine,data,me)
        if not public then return end
        return {name=entry.name,id=engine.tag(data),config=public.c,cycle=public.cycle},data
    end
    local function sendPreset(route,review)
        if queue or not validRoute(route) or not host.present() or type(review)~="table" then
            return report("Review the preset and channel again.")
        end
        local item,data=previewPreset(review.name)
        if not item or item.id~=review.id then return report("Preset changed. Review the saved copy again.") end
        if not checkRoute(route,item.config) then return false end
        local destinations={}
        if route=="Tells" then
            if not name(review.recipient) or eq(review.recipient,me) then
                return report("Enter the character name of another player.")
            end
            destinations[1]="/tell "..review.recipient.." "
        end
        enqueue("T",data,nextVersion(),item.id,route,destinations)
        message="Sharing preset via "..route..". Keep Sync open until sent."
        return true
    end
    function sync.pulse(verified)
        if live and not verified and (state.liveActive or state.liveInvite) then live.pulse(queue~=nil) end
        if (offer and offer.expires<=host.now()) or (presetOffer and presetOffer.expires<=host.now()) then prune() end
        if not queue then return end
        refresh()
        if not queue then return end
        if not host.present() or not host.canSend(queue.route) or host.now()>=queue.expires then
            sync.cancel()
            return
        end
        -- Only the Modern window can verify a joined channel's current local number.
        if numbered(queue.route) then
            if not verified then return end
            if verified~=queue.route then sync.cancel() return end
        end
        if host.now()<nextSend then return end
        nextSend=host.now()+1250
        local line=table.remove(queue.lines,1)
        if queue.route==hidden then
            if not hiddenReady() or not host.sendUcs(line) then
                sync.cancel()
                report("UCS send refused. Wait, then resend. Nothing sent by chat.")
                return
            end
        elseif host.send(line)==false then sync.cancel() return end
        if #queue.lines==0 then
            if live and queue.kind=="P" and queue.route==hidden and sent then
                live.host(sent.version,digest,current)
            end
            message=queue.kind=="T" and "Preset share requested. Ask the recipient to check Sync > Inbox." or
                "Share requested. Check responses or resend if needed."
            queue=nil
        end
    end

    local function acknowledge(sender,route,body)
        if not sent or sent.raw~=raw or route~=(sent.route==hidden and hidden or "Tells") then return end
        local to,version,id,status=body:match("^A (%a+) (%d+) (%x+) (%a+)$")
        if not to or not eq(me,to) or version~=tostring(sent.version) or digest~=id then return end
        local previous=sent.status[sender:lower()]
        if not previous then return end
        if status=="Accepted" or status=="Ready" or status=="Declined" then
            if status=="Accepted" and previous=="Ready" then return end
            sent.status[sender:lower()]=status
            if live and route==hidden and status=="Accepted" then live.ack(sender) end
            if state.alert and status=="Ready" and previous~="Ready" then
                for _,value in pairs(sent.status) do if value~="Ready" then return end end
                state.alert("ready")
            end
        end
    end
    function sync.receive(sender,route,line)
        local isHidden=route==hidden
        local marker=isHidden and hiddenPrefix or prefix
        if not name(sender) or eq(sender,me) or not validRoute(route) or type(line)~="string"
            or #line>(isHidden and 180 or 232) or line:sub(1,#marker)~=marker or not host.present()
            or (isHidden and not hiddenReady()) then return end
        refresh()
        prune()
        local body=line:sub(#marker+1)
        if body:sub(1,2)=="A " then return acknowledge(sender,route,body) end
        if not activeSender(sender,route) then return end
        if isHidden then body=body:gsub("^([PT]) ","%1 "..sender.." ") end
        local kind,from,version,id,i,n,chunk=body:match("^([PT]) (%a+) (%d+) (%x+) ([1-9]%d?)/([1-9]%d?) (.+)$")
        if not from or not eq(sender,from) or #id~=8 or #version>10 or not safe(chunk) then return end
        version,i,n=tonumber(version),tonumber(i),tonumber(n)
        if version==0 or i>n or n>(isHidden and hiddenParts or maxParts)
            or #chunk>partSize or (i<n and #chunk~=partSize) then return end
        local key,pending=sender:lower(),offer
        if kind=="T" then
            if not library then return end
            key,pending="preset."..key,presetOffer
        end
        if pending and not eq(pending.sender,sender) then return end
        local last=latest[key]
        if last and (version<last.version or version==last.version and id~=last.id) then return end
        if pending and pending.version==version and pending.id==id then return end
        local parts=partial[key]
        if not parts or parts.version<version or (parts.version==version and parts.route~=route) then
            parts={version=version,id=id,n=n,route=route,expires=host.now()+30000}
            partial[key]=parts
        end
        if parts.version~=version or parts.id~=id or parts.n~=n then return end
        if parts[i] and parts[i]~=chunk then partial[key]=nil return end
        parts[i]=chunk
        for j=1,n do if not parts[j] then return end end
        partial[key]=nil
        local data=table.concat(parts,"",1,n)
        if engine.tag(data)~=id then return end
        local plan,title
        if kind=="T" then plan,title=decodePreset(engine,data,me)
        else plan=decode(engine,data,me) end
        if not plan or (plan.c.internal and not isHidden) then return end
        local raidPlan=kind=="P" and isHidden and live and live.eligible(sender,plan)
        local listed,manual=assigned(plan,me)
        local observe=kind=="P" and not listed
        if observe and not raidPlan then return end
        if raidPlan then live.supersede(sender,version) end
        local scoped=isHidden or plan.c.channel==hidden
        latest[key]={version=version,id=id,hidden=scoped}
        -- A manual healer still owns a slot. Do not invite them as a spectator
        -- or let an earlier proposal from this coordinator remain actionable.
        if kind=="P" and manual then
            dismiss()
            if accepted and eq(sender,accepted.sender) then accepted=nil end
            return
        end
        local ticket=key.."."..version.."."..id
        if scoped and host.ucsScope then ticket=ticket.."."..host.ucsScope end
        local item={sender=sender,version=version,id=id,route=route,ticket=ticket,
            config=plan.c,cycle=plan.cycle,warning=plan.warning,expires=host.now()+lifetime}
        if observe then live.invite(item,plan) return end
        item.live=raidPlan or false
        if kind=="T" then
            item.name=title
            presetOffer,state.presetInbox=item,sender
            message=sender.." shared a preset. Review it before saving a copy."
        else
            item.raw,item.spell,item.slot,item.drafts=data,plan.c.spell,row(plan,me),drafts(engine,plan.c,host)
            offer,state.inbox=item,sender
            message=sender.." shared hotkeys. Review before accepting."
            if state.alert then state.alert("offer",sender) end
        end
        if host.notify then host.notify(message.." Open /lifeline sync.") end
    end
    local function reply(item,status)
        local body=("A %s %d %s %s"):format(item.sender,item.version,item.id,status)
        if item.route==hidden then
            if not hiddenReady() or not host.sendUcs(hiddenPrefix..body) then
                return report("UCS reply failed. Check the channel and retry. No tell sent.")
            end
        elseif host.send("/tell "..item.sender.." "..prefix..body)==false then
            return report("Reply refused. Ask for a resend.")
        end
        message=status.." reply requested for "..item.sender.."."
        return true
    end
    function sync.action(action,value,extra)
        if live and (action=="live" or action=="permissions" or action=="adjust" or action=="previewLive" or action=="observe"
            or action=="leaveLive" or action=="refreshLive") then
            return live.action(action,value,extra)
        end
        if action=="view" then return view() end
        if action=="generate" then
            generated=generated+1
            return "LL"..engine.tag(table.concat({me,host.now(),host.epoch and host.epoch() or os.time(),generated},"|"))
        end
        if action=="ucsAudience" then
            if type(extra)~="table" or type(extra.enabled)~="boolean" or not host.setAudience
                or not host.setAudience(value,extra.name,extra.enabled) then
                return report("Channel not saved. Check the name, client and permissions.")
            end
            sync.ucsChanged()
            return true
        end
        if action=="ucs" then
            if type(value)~="boolean" or not host.setUcs or not host.setUcs(value) then
                return report("Could not change Hidden UCS. Check your client and permissions.")
            end
            if not value then sync.ucsChanged() end
            message=value and "Hidden UCS enabled. Anyone on this channel can read shared data." or
                "Hidden UCS off. Review the call channel in Setup before using your plan."
            return true
        end
        if action=="send" then return distribute(value,extra) end
        if action=="previewPreset" then return (previewPreset(value)) end
        if action=="sendPreset" then return sendPreset(value,extra) end
        if action=="cancel" then sync.cancel() return true end
        if action=="channel" then
            if queue and numbered(queue.route) then sync.pulse(value or "") end
            return
        end
        if action=="trust" then
            if value~="" and not name(value) then return report("Enter one coordinator name or clear the field.") end
            trusted,partial=value,{}
            if live then live.trust(value) end
            if offer and not activeSender(offer.sender,offer.route) then dismiss() end
            if presetOffer and not activeSender(presetOffer.sender,presetOffer.route) then dismissPreset() end
            message=trusted=="" and "Listening to raid members and group chat." or "Listening only to "..trusted.."."
            return true
        end
        refresh()
        prune()
        if not host.present() then return report("Return to the zone first.") end
        if action=="importPreset" or action=="dismissPreset" then
            local item=presetOffer
            if not item or item.ticket~=value then
                return report("Preset changed. Review the sender and settings again.")
            end
            if action=="importPreset" then
                if not activeSender(item.sender,item.route) then return report("Sender left your raid. Dismiss this offer.") end
                local result=library.action("create",extra,item.config)
                if not result.ok then return report(result.message) end
                message="Saved "..result.name..". Open Setup to edit or use your copy."
            else
                message="Preset dismissed."
            end
            dismissPreset()
            return true
        end
        if action=="ready" then
            if not accepted or accepted.ticket~=value or accepted.raw~=raw then return report("Review the current plan first.") end
            local last=latest[accepted.sender:lower()]
            if last and last.version>accepted.version then return report("A newer plan needs review.") end
            if reply(accepted,"Ready") then accepted.ready=true return true end
            return false
        end
        if not offer or value~=offer.ticket or not activeSender(offer.sender,offer.route) then
            return report("Offer changed. Review the sender and buttons again.")
        end
        if action=="spell" and offer.config.style~="Call relay" then
            local found=extra==offer.spell
            for _,gem in ipairs(state.gems or {}) do if gem==extra then found=true end end
            if not found then return report("Choose a memorized spell or the proposed spell.") end
            local c={}
            for k,v in pairs(offer.config) do c[k]=v end
            c.spell=extra
            local changed=engine.parse(c,me)
            if not changed then return report("Check your local spell.") end
            offer.config,offer.drafts=changed.c,drafts(engine,changed.c,host)
            message="Check your local spell and its timing before accepting."
            return true
        end
        if action=="decline" then
            local ok=reply(offer,"Declined")
            if ok then dismiss() end
            return ok
        end
        if action~="accept" then return false end
        if (offer.route==hidden or offer.config.channel==hidden) and not hiddenReady() then
            return report("Enable Hidden UCS and wait for ready before accepting.")
        end
        local follow,allowLive=extra==true,false
        if type(extra)=="table" then follow,allowLive=extra.follow==true,extra.live==true end
        if allowLive and (not offer.live or not live or not live.eligible(offer.sender,engine.parse(offer.config,me))) then
            return report("Raid changed. Review membership before following live adjustments.")
        end
        local c=offer.config
        c.groups,c.other=state.config.groups,state.config.other
        c.follow,c.compact=c.internal or follow,false
        if not state.act("save",c) then return report("Save failed. The previous plan is still active.") end
        if allowLive then live.accept(offer) end
        -- A locally chosen gem changes only this player's actions. ACK the coordinator's original proposal.
        accepted={sender=offer.sender,version=offer.version,id=offer.id,route=offer.route,
            raw=encode(engine,engine.parse(c,me)),ticket=offer.ticket}
        dismiss()
        refresh()
        reply(accepted,"Accepted")
        return true
    end
    return sync
end
