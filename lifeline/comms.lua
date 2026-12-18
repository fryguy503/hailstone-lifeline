-- A test checks each listener against each sender. A player's explicit test press
-- authorizes one beacon and, for followers, one private receipt after listening.
return function(host,p,reserve,scope,note,internal,visible,duplicate)
    local names,clients,index={table.unpack(p.order)},{},{}
    if reserve then names[#names+1]=reserve end
    for _,who in ipairs(names) do
        if not p.manual[who] then
            clients[#clients+1]=who
            index[who:lower()]=#clients
        end
    end
    local me,lead=index[host.me:lower()],index[p.opener:lower()]
    local dual=p.c.internal
    local required=dual and 3 or 1
    local function beacon(id) return "Comms test on "..p.targets[1].." ["..id.."]" end
    local function notice(id)
        return "Lifeline test for "..p.targets[1]..", round "..tonumber(id:sub(-8),16)
    end
    local api={}
    local current,ending,replyAfter,heard,reports
    -- Visible chat can arrive before the opener's UCS beacon. Keep only the last
    -- numbered notice per assigned speaker for five seconds, never a command.
    local early={}
    local function received(mask,bit) return mask and (mask & bit)~=0 end
    local function complete(values)
        for i=1,#clients do if values[i]~=required then return false end end
        return true
    end
    local function tally(row,values,listener)
        local missing,hidden,public={},0,0
        for i,who in ipairs(clients) do
            local a,b=received(values[i],1),received(values[i],2)
            if i~=listener then
                if a then hidden=hidden+1 end
                if b then public=public+1 end
            end
            if not a or dual and not b then
                local path=not dual and "UCS" or a and "Chat" or b and "UCS" or "Both"
                missing[#missing+1]=path..(i==listener and " send failed" or " missing from "..who)
            end
        end
        row.ok=#missing==0
        row.internal=hidden.."/"..(#clients-1)
        row.visible=dual and public.."/"..(#clients-1) or nil
        row.detail=row.ok and "All received" or table.concat(missing,", ")
    end
    local function update()
        local c=current
        if not c or c.done then return end
        c.count=0
        for i,who in ipairs(names) do
            local n=index[who:lower()]
            local row=c.rows[i]
            if n then
                local report=reports[n]
                if report then
                    tally(row,report,n)
                elseif c.owner then
                    row.internal,row.visible="--",dual and "--" or nil
                    row.detail=heard[n] and "No report" or "No signal or report"
                else
                    row.ok=heard[n]==required
                    row.internal=received(heard[n],1) and "Seen" or "--"
                    row.visible=dual and (received(heard[n],2) and "Seen" or "--") or nil
                    row.detail=row.ok and "Received here" or "Waiting for signal"
                end
                if row.ok then c.count=c.count+1 end
            end
        end
        if c.owner then
            c.passed=c.count==c.total
            c.done=c.passed or host.now()>=ending+5000
            c.summary=c.count.."/"..c.total.." clients verified"..(c.passed and ". Start when ready."
                or c.done and ". Review missing calls." or ". Waiting for reports.")
        else
            c.summary=c.sent and "Listening for all players before reporting." or "Press Send test to reply to "..p.opener.."."
        end
    end
    local function open(id,owner)
        local now=host.now()
        current={id=id,owner=owner,opener=p.opener,sent=false,done=false,passed=false,
            total=#clients,route=p.c.channel,rows={},left=owner and 35 or 30}
        ending,replyAfter,heard,reports=now+30000,nil,{},{}
        reports[me]=heard
        for i,who in ipairs(names) do current.rows[i]={name=who,manual=p.manual[who]==true,ok=false} end
        if dual then
            for i,item in pairs(early) do
                if item.body==notice(id) and now-item.time<5000 then heard[i]=2 end
            end
        end
        early={}
        update()
    end
    local function sent()
        current.sent=true
        heard[me]=dual and visible(notice(current.id)) and 3 or 1
        replyAfter=host.now()+1000
        update()
        if dual and heard[me]~=3 then note("UCS test sent. Visible test failed. Check "..p.c.channel..".") end
    end
    function api.start(nonce)
        if me~=lead or current and not current.done then return end
        local id=scope.."-"..nonce
        if not internal(beacon(id)) then return note("Test failed. Check Hidden UCS in Sync.") end
        open(id,true)
        sent()
    end
    function api.join(id)
        local c=current
        if not c or c.owner or c.done or c.sent or c.id~=id or host.now()>=ending then return end
        if not internal(beacon(id)) then return note("Test failed. Check Hidden UCS in Sync.") end
        sent()
    end
    function api.close(id)
        if current and current.id==id then current=nil end
    end
    function api.receive(sender,body,public)
        local n=index[sender:lower()]
        if not me or not n or me==n then return end
        local now=host.now()
        if public then
            if not dual then return end
            if not current or current.done or body~=notice(current.id) then
                if body:match("^Lifeline test for [A-Za-z]+, round %d+$") then early[n]={time=now,body=body} end
                return
            end
            if now>=ending then return end
            heard[n]=(heard[n] or 0) | 2
        else
            local code,nonce=body:match(" %[(%x+)%-(%x+)%]$")
            if code~=scope or #nonce~=8 then return end
            local id=code.."-"..nonce
            if body==beacon(id) then
                if n==lead then
                    -- A new round supersedes a pending receipt. Joining it needs a new click.
                    if duplicate(sender,"test"..id) then return end
                    open(id,false)
                    local message=note(sender.." requests a communication test. Press Send test in Lifeline.")
                    if host.notify then host.notify(message) end
                end
                if not current or current.done or id~=current.id or now>=ending then return end
                heard[n]=(heard[n] or 0) | 1
            else
                if not current or not current.owner or current.done or current.id~=id or
                    reports[n] or now>=ending+5000 then return end
                local mask=body:match("^Comms report ([0-3]+) %[")
                if not mask or #mask~=#clients or body~="Comms report "..mask.." ["..id.."]" then return end
                local values={}
                for i=1,#clients do
                    values[i]=tonumber(mask:sub(i,i))
                    if values[i]>required then return end
                end
                if not received(values[n],1) or not received(values[lead],1) then return end
                reports[n]=values
            end
        end
        update()
    end
    function api.pulse()
        local c=current
        if not c or c.done then return end
        local now=host.now()
        if c.owner then
            if now>=ending+5000 then update() end
            return
        end
        if now>=ending+5000 or not c.sent and now>=ending then
            c.done,c.summary=true,"Test expired. Ask for a new test."
        elseif c.sent and now>=replyAfter and (complete(heard) or now>=ending) then
            local mask={}
            for i=1,#clients do mask[i]=heard[i] or 0 end
            c.done=true
            local ok=internal("Comms report "..table.concat(mask).." ["..c.id.."]")
            c.summary=ok and "Report sent. Check results with "..p.opener.."." or "Report failed. Check Hidden UCS."
        end
    end
    function api.view()
        if current then
            current.left=math.max(0,math.ceil((ending+(current.owner and 5000 or 0)-host.now())/1000))
        end
        return current
    end
    return api
end
