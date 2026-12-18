local social = dofile("lib/social.lua")
local view = {}
local page, kind, review, saved, feedback
local requested,openSync,presetName,setupStep,liveStep
local openAlerts,alertEdit
local scale = 1
local blue, pale, dim = {0.48,0.78,1}, {0.92,0.95,1}, {0.65,0.72,0.82}
local green, gold, violet = {0.4,0.87,0.64}, {1,0.73,0.43}, {0.8,0.7,1}
local colors = {
    WindowBg={0.052,0.069,0.101,0.985}, TitleBg={0.09,0.13,0.19}, TitleBgActive={0.10,0.15,0.22},
    Border={0.29,0.38,0.51,0.7}, Text=pale, TextDisabled=dim, FrameBg={0.105,0.145,0.21},
    FrameBgHovered={0.18,0.26,0.36}, Button={0.13,0.18,0.255}, ButtonHovered={0.21,0.32,0.47},
    ButtonActive={0.18,0.39,0.58}, Header={0.18,0.31,0.48}, CheckMark=blue, Separator={0.22,0.29,0.38}
}
local function color(key,c)
    ui.PushStyleColor(ui.Col[key],c[1],c[2],c[3],c[4] or 1)
end
local function text(c,label)
    ui.TextColored(c[1],c[2],c[3],1,label)
end
local function draw(x,y,c,label,px)
    ui.DrawText(x,y,c[1],c[2],c[3],1,label,px*scale)
end
local function at(x) ui.SameLine(x*scale) end
local function button(label,w,theme,disabled)
    if theme == "main" then
        color("Button",blue)
        color("Text",{0.025,0.07,0.13})
        color("ButtonHovered",{0.65,0.85,1})
    elseif theme then
        color("Button",theme == "warn" and {0.26,0.14,0.18} or {0.13,0.26,0.4})
        color("Text",theme == "warn" and {1,0.67,0.64} or blue)
    end
    if disabled then ui.BeginDisabled(true) end
    local pressed = ui.Button(label,w*scale,28*scale)
    if disabled then ui.EndDisabled() end
    if theme then ui.PopStyleColor(theme == "main" and 3 or 2) end
    return pressed and not disabled
end
local function combo(key,value,values,width)
    ui.SetNextItemWidth(width*scale)
    if ui.BeginCombo("##"..key,value) then
        for _,v in ipairs(values) do
            if ui.Selectable(v,v == value) then value = v end
        end
        ui.EndCombo()
    end
    return value
end
local function fit(label,width)
    local copy=label
    if ui.CalcTextSize(copy)>width*scale then
        while #copy>1 and ui.CalcTextSize(copy.."...")>width*scale do copy=copy:sub(1,-2) end
        return copy.."..."
    end
    return label
end
local function target(s)
    if s.aim == "tank" then return s.tank end
    if s.aim == "group" then return "Your group" end
    return s.current ~= "" and s.current or "Select a player"
end
local statuses={"Ready","OOM","Break","Offline"}
local function status(p,s,who,width)
    local check=s.check
    if check and check.owner then
        local response=check.replies[who] or "--"
        if response=="Waiting" and check.canManual and check.canManual[who] then
            if button("Use manual##useManual"..who,100,"blue") then p.act("useManual",check.id,who) end
            if ui.IsItemHovered() then
                ui.SetTooltip(who.." has not replied. Switch to macros for this pull only, then confirm readiness separately.")
            end
            return
        end
        if s.manual and s.manual[who] and response~="Not ready" then
            local confirmed=response=="Ready"
            if button((confirmed and "Undo ready" or "Confirm").."##manual"..who,100,confirmed and "blue" or "main") then
                p.act("manualReady",check.id,who)
            end
            if ui.IsItemHovered() then
                ui.SetTooltip(confirmed and "Withdraw this manual confirmation."
                    or "Confirm only after "..who.." tells you they are ready.")
            end
            return
        end
        text(response=="Ready" and green or response=="Not ready" and gold or dim,response)
        if response=="Not ready" and s.manual and s.manual[who] and ui.IsItemHovered() then
            ui.SetTooltip("Wait for "..who.." to send Ready, or start a new check.")
        end
        return
    end
    if s.manual and s.manual[who] then
        text(violet,"By macro")
        return
    end
    local current = s.status[who] or "Ready"
    if s.manualSelf or s.sharedStatus and who~=(s.statusName or s.me) then
        text(current=="Ready" and green or gold,current)
        return
    end
    color("Text",current == "Ready" and green or gold)
    local result = combo("status"..who,current,statuses,width or 96)
    ui.PopStyleColor()
    if s.sharedStatus and ui.IsItemHovered() then ui.SetTooltip("Changing your status tells your rotation.") end
    if result ~= current then p.act("status",who,result) end
end
local live,resetLive,compactState,compactControls
local compactSize
local function change(tab)
    resetLive()
    liveStep=nil
    page,feedback,review = tab,nil,nil
    alertEdit=nil
end
local function openLive(step)
    change("Live")
    liveStep=step
end
live,resetLive,compactState,compactControls=dofile("lib/live.lua")({
    button=button,text=text,at=at,combo=combo,fit=fit,color=color,draw=draw,
    sync=function(step) change("Sync") requested=step end,
    blue=blue,pale=pale,dim=dim,green=green,gold=gold,violet=violet
})
local macroRows={{"heal","Handoff","fmtHeal"},{"incoming","Guild line 1","fmtIncoming"},{"next","Guild line 2","fmtNext"},
    {"skip","Skip","fmtSkip"},{"ready","Ready","fmtReady"},{"decline","Not ready","fmtDecline"}}
local sharing=dofile("lib/sharing.lua")({
    macroRows=macroRows,
    button=button,text=text,at=at,combo=combo,fit=fit,social=social,openLive=openLive,
    blue=blue,pale=pale,dim=dim,green=green,gold=gold,violet=violet
})
local function liveLabel(s)
    return s.liveInvite and "Live!" or "Live"
end
local function liveHint(s)
    if ui.IsItemHovered() then
        ui.SetTooltip(s.liveInvite and ("Observer invitation from "..s.liveInvite)
            or "Review live tanks, delays and raid permissions. Opening this never casts.")
    end
end
local function waiting(s) return s.mode=="Ready" or s.mode=="Standby" end
local function usesUcs(s) return s.config.internal or s.config.channel=="Hidden UCS" end
local function testEffect(s)
    return s.config.internal and "Sends one test line to "..s.config.channel.." per player." or "Tests Hidden UCS only. No visible chat."
end
local function testButton(p,s)
    if button("Test comms",104,"blue",s.ucs~="ready" or s.preview) then p.act("testComms",s.token) end
    if ui.IsItemHovered() then ui.SetTooltip(testEffect(s).." The ready check is separate.") end
end
local function testActions(p,s)
    local c=s.comms
    if c.owner then
        if button("Start",83,"main",s.blocked or s.ucs~="ready" or s.preview) then p.act("run") end
        if ui.IsItemHovered() then ui.SetTooltip("End the test and start a separate ready check.") end
        ui.SameLine()
        if c.done and s.canTest then testButton(p,s) ui.SameLine() end
    elseif not c.sent and not c.done then
        if button("Send test",109,"main",s.ucs~="ready" or s.preview) then p.act("sendTest",c.id) end
        if ui.IsItemHovered() then ui.SetTooltip(testEffect(s).." Your report goes over Hidden UCS.") end
        ui.SameLine()
    end
    if button("Close test",100) then p.act("closeTest",c.id) end
end
local function testHeading(c)
    if c.done then return c.passed and "Test passed" or "Test finished" end
    return c.owner and "Testing comms" or c.sent and "Test sent" or "Test requested"
end
local function testReport(p,s)
    local c=s.comms
    text(c.passed and green or gold,testHeading(c))
    at(160) text(pale,fit(c.summary,500))
    if ui.IsItemHovered() then ui.SetTooltip(c.summary) end
    if not c.done then at(688) text(gold,math.ceil(c.left).."s") end
    text(dim,c.owner and (c.done and testEffect(s) or "Other Lifeline players press Send test once. Manual healers confirm separately.")
        or "Requested by "..c.opener..". "..testEffect(s))
    ui.Separator()
    local dual=s.config.internal
    local detail=dual and 394 or 274
    text(blue,c.owner and "Listener" or "Sender")
    at(146) text(blue,"Hidden UCS")
    if dual then at(270) text(blue,"Visible") end
    at(detail) text(blue,"Delivery details")
    if ui.BeginChild("TestRows",0,179*scale,false) then
        for _,row in ipairs(c.rows) do
            local color=row.manual and violet or row.ok and green or c.done and gold or dim
            text(row.manual and violet or pale,fit(row.name,132))
            if ui.IsItemHovered() then ui.SetTooltip(row.name) end
            at(146) text(color,row.manual and "Manual" or fit(row.internal or "--",112))
            if dual then at(270) text(color,fit(row.visible or "--",112)) end
            local reason=row.manual and "Check macro by hand" or row.detail or ""
            at(detail) text(color,fit(reason,733-detail))
            if ui.IsItemHovered() then ui.SetTooltip(reason) end
        end
    end
    ui.EndChild()
    ui.Separator()
    testActions(p,s)
    ui.SameLine()
    text(dim,c.owner and "Start opens a separate ready check." or "This test never marks you ready.")
end
local function modeLabel(s)
    if s.manualSelf then return "Manual" end
    if s.mode=="Ready" then return s.needsCheck and "Listening" or "Waiting for call" end
    return s.mode
end
local function ownsCheck(s)
    if s.opener then return s.opener:lower()==s.me:lower() end
    return s.turn
end
local function checkHint(s)
    if usesUcs(s) and s.ucs~="ready" then return "Check Hidden UCS in Sync before starting." end
    if ownsCheck(s) then return s.blocked and "Set your availability to Ready." or "Press Start to send a ready check." end
    if s.mode=="Paused" then return "Press Resume to receive ready checks." end
    if s.mode=="Stopped" then return "Press Ready to receive ready checks." end
    return "Wait for the opener's ready check."
end
local function checkSummary(c)
    if c.owner then return ("%d / %d ready"):format(c.count,c.total) end
    if c.manualSelf and c.response~="Not ready" then return "Use your macros" end
    return c.response and c.response.." sent" or "Please reply"
end
local function checkCard(s,small)
    local c=s.check
    local accent = (c.complete or c.response=="Ready") and green or gold
    local x,y = ui.GetCursorScreenPos()
    local w = ui.GetContentRegionAvail()
    local h = (small and 67 or 176)*scale
    ui.DrawRectFilled(x,y,x+w,y+h,0.088,0.132,0.199,1,5*scale)
    draw(x+12*scale,y+9*scale,accent,c.manualSelf and "MANUAL THIS PULL" or "READY CHECK",18)
    draw(x+w-60*scale,y+9*scale,pale,math.ceil(c.left).."s",18)
    local summary=checkSummary(c)
    if small then
        local detail=c.owner and (c.complete and "All ready" or "Full shows replies") or c.opener
        local quick=c.owner and s.timed and s.canStartCast~=false
        draw(x+12*scale,y+(quick and 27 or 35)*scale,pale,fit(summary.."    /    "..detail,324),15)
        if quick then draw(x+12*scale,y+44*scale,dim,"Start chain waits. Start & Cast heals now.",14) end
    else
        draw(x+12*scale,y+45*scale,pale,summary,23)
        draw(x+12*scale,y+88*scale,dim,"Opener   "..c.opener,16)
        local hint=c.owner and (s.timed and "Start chain begins the countdown only." or "Start chain opens the call relay.")
            or "Check your assignment before replying."
        local detail=c.owner and (s.timed and "Start & Cast requests your first heal now." or "Use Call next to hand off. Heal separately.")
            or "To withdraw, choose Not ready or Reset."
        if c.owner and s.manual and s.manual[s.order[1]] then
            hint="You run the check. Use Start chain when ready."
            detail=s.order[1].." takes the first turn manually."
        elseif c.manualSelf then
            hint="Reply with your Ready macro in visible chat."
            detail="Choose Not ready to hold the chain."
        end
        draw(x+12*scale,y+119*scale,pale,hint,15)
        draw(x+12*scale,y+141*scale,dim,fit(detail,326),15)
    end
    local part=c.owner and c.count/c.total or c.response and c.response~="Manual" and 1 or 0
    if part>0 then ui.DrawRectFilled(x,y+h-5*scale,x+w*part,y+h,accent[1],accent[2],accent[3],1,2) end
    ui.Dummy(w,h)
end
local function replyButtons(p,c)
    if not c.manualSelf then
        if button("Ready",89,"main") then p.act("reply",c.id,"Ready") end
        ui.SameLine()
    end
    if button("Not ready",99,"warn") then p.act("reply",c.id,"Not ready") end
end
local function transport(p,s)
    local c=s.check
    if c and c.owner then
        local locked=not c.complete or s.blocked or usesUcs(s) and s.ucs~="ready"
        local quick=s.timed and s.canStartCast~=false
        if button("Start chain",quick and 90 or 110,quick and "blue" or "main",locked) then p.act("begin",c.id) end
        if quick then
            ui.SameLine()
            if button("Start & Cast",104,"main",locked) then p.act("beginHeal",c.id,s.token) end
        end
        ui.SameLine()
        if button("Recheck",s.timed and 72 or 89,"blue") then p.act("check",c.id) end
    elseif c then replyButtons(p,c)
    elseif s.manualSelf then return
    else
        local started = s.mode == "Running" or s.mode == "Listening" or waiting(s)
        local label = s.needsCheck and ownsCheck(s) and "Start" or started and "Pause" or s.mode=="Paused" and "Resume" or s.canWait and "Ready" or "Start"
        local noLink=s.needsCheck and label=="Start" and usesUcs(s) and s.ucs~="ready"
        if button(label,76,s.needsCheck and label=="Start" and "main" or "blue",noLink or (s.blocked and not started) or s.mode=="Missed") then p.act("run") end
        if s.needsCheck and label=="Start" and ui.IsItemHovered() then ui.SetTooltip("Ask everyone to confirm readiness within 60 seconds.") end
    end
    ui.SameLine()
    if button("Reset",c and c.owner and s.timed and 57 or 68) then p.act("reset") end
    if ui.IsItemHovered() then
        ui.SetTooltip(c and (c.owner and "Cancel this check." or "Withdraw your reply and leave this check.")
            or "Return to the first healer on this display.")
    end
end
local function coverReply(p,s)
    local request=s.pendingCover
    if button("Accept cover",s.timed and 102 or 121,s.timed and "blue" or "main") then p.act("acceptCover",request.id) end
    if ui.IsItemHovered() then
        ui.SetTooltip(s.timed and "Take the turn without casting. Press Cast heal separately."
            or "Take the turn and use Call next after your heal.")
    end
    if s.timed then
        ui.SameLine()
        if button("Cover & Heal",104,"main") then p.act("coverHeal",request.id,s.token) end
        if ui.IsItemHovered() then ui.SetTooltip("Accept and cast "..s.config.spell.." on "..s.tank.." now.") end
    end
    ui.SameLine()
    if button("Decline",s.timed and 66 or 91,"warn") then p.act("declineCover",request.id) end
end
local function resend(p,s)
    if button("Resend call",96,"blue") then p.act("resend",s.resendId) end
    if ui.IsItemHovered() then ui.SetTooltip("Repeat your last handoff without casting or advancing the turn.") end
end
local function actions(p,s)
    if s.manualSelf or s.check and s.check.manualSelf then
        if button("View macros",120,"blue") then
            change("Assignments")
            if s.compact then p.act("full") end
        end
        ui.SameLine()
        local lines=s.macros and s.macros[s.statusName or s.me]
        local hint=s.check and (lines and lines.ready or "Send your Ready macro.") or "Cast and call manually."
        text(violet,fit(hint,217))
        if ui.IsItemHovered() then ui.SetTooltip(hint) end
        return
    end
    local request=s.pendingCover
    local label = s.relay and "Call next" or s.mode == "Missed" and "Cast late" or "Cast heal"
    local assigned=s.config.backup~="" and (not s.lane or s.lane==s.config.lane)
    local manual = s.chain and assigned and not s.sharedCover
    if request and request.mine then
        coverReply(p,s)
    elseif button(label,manual and 102 or 110,"main",s.needsCheck or s.blocked or not s.turn) then p.act("heal",s.token) end
    if s.chain and not (request and request.mine) then
        ui.SameLine()
        if s.turn then
            if button("Skip",72,nil,s.needsCheck) then p.act("skip",s.token) end
        elseif button("Called",72,nil,s.needsCheck) then p.act("mark") end
        if ui.IsItemHovered() then ui.SetTooltip(s.turn and "Pass your turn" or "Mark this healer called locally. No chat or cast.") end
        ui.SameLine()
        if request then
            if button(request.canCancel and "Cancel" or "Pending",72,nil,not request.canCancel) then
                p.act("cancelCover",request.id)
            end
            if ui.IsItemHovered() then ui.SetTooltip("Cancel the cover request. The scheduled healer keeps this turn.") end
        else
            local backup=s.sharedCover and s.me:lower()==s.config.backup:lower()
            local locked=s.needsCheck or s.covering or backup or not assigned
            if button(manual and "Local cover" or "Cover",manual and 88 or 72,nil,locked) then
                p.act("cover",s.scheduled,s.tank)
            end
            if ui.IsItemHovered() then
                ui.SetTooltip(not assigned and "This lane has no assigned backup."
                    or manual and "Only this display changes. Coordinate the backup turn manually."
                    or "Ask the backup to cover for one turn. The scheduled healer keeps the turn until the backup accepts.")
            end
        end
    end
    ui.SameLine()
    if button("SOS",request and request.mine and s.timed and 50 or 64,"warn",s.config.channel=="Silent") then p.act("sos",s.token) end
    if ui.IsItemHovered() then ui.SetTooltip("Ask for extra heals without changing the turn.") end
end
local function timer(s)
    if s.check then return checkCard(s,true) end
    local request=s.pendingCover
    local cover = s.covering and s.turn and not s.blocked
    local idle = s.manualSelf or waiting(s) or s.needsCheck
    local accent = (cover or request or s.blocked or s.mode=="Missed") and gold or idle and green or blue
    local x,y = ui.GetCursorScreenPos()
    local w = ui.GetContentRegionAvail()
    local h = 67*scale
    ui.DrawRectFilled(x,y,x+w,y+h,0.088,0.132,0.199,1,5*scale)
    if request and request.mine then
        draw(x+12*scale,y+7*scale,gold,"COVER REQUEST",21)
        draw(x+12*scale,y+35*scale,pale,fit("For   "..s.scheduled.."    /    Tank   "..s.tank,324),15)
        draw(x+w-68*scale,y+7*scale,gold,math.ceil(request.left).."s",21)
    elseif cover then
        draw(x+12*scale,y+7*scale,gold,"COVER NOW",21)
        draw(x+12*scale,y+33*scale,pale,s.tank,19)
    elseif request then
        draw(x+12*scale,y+7*scale,pale,s.scheduled..(s.turn and "  (You)" or ""),21)
        draw(x+12*scale,y+35*scale,gold,fit("Awaiting "..s.config.backup.."    /    "..math.ceil(request.left).."s",235),14)
    elseif idle then
        draw(x+12*scale,y+7*scale,accent,modeLabel(s),21)
        local detail=s.manualSelf and "Follow the visible calls in "..s.config.channel
            or s.canTest and s.ucs=="ready" and testEffect(s) or s.needsCheck and checkHint(s)
            or "Current   "..s.active.."     /     Next   "..s.next
        draw(x+12*scale,y+35*scale,dim,fit(detail,324),14)
    else
        local label = s.blocked and "Unavailable" or s.chain and s.mode or s.config.style
        local title = s.chain and s.active..(s.turn and "  (You)" or "") or target(s)
        draw(x+12*scale,y+7*scale,pale,title,21)
        local sub = s.chain and ("Next   "..s.next.."     /     "..label) or "Manual   /   "..label
        draw(x+12*scale,y+35*scale,dim,sub,14)
    end
    if not idle and not (request and request.mine) then
        local clock = s.timed and ("%.1fs"):format(math.ceil(s.left/100)/10) or s.relay and "Call" or "Press"
        draw(x+w-94*scale,y+11*scale,accent,clock,28)
    end
    local fraction = request and request.mine and math.min(1,request.left/10) or not idle and s.timed and math.min(1,s.left / s.duration) or 1
    ui.DrawRectFilled(x,y+h-5*scale,x+w*fraction,y+h,accent[1],accent[2],accent[3],1,2)
    ui.Dummy(w,h)
end
local function dial(s)
    if s.check then return checkCard(s,false) end
    local request=s.pendingCover
    local asked=request and request.mine
    local x,y = ui.GetCursorScreenPos()
    local w = ui.GetContentRegionAvail()
    local cover = s.covering and s.turn and not s.blocked
    local idle = s.manualSelf or waiting(s) or s.needsCheck
    local accent = (cover or request or s.blocked or s.mode=="Missed") and gold or idle and green or blue
    local cx,cy = x+84*scale,y+86*scale
    local part = asked and math.min(1,request.left/10) or not idle and s.timed and math.min(1,s.left/s.duration) or 1
    ui.DrawCircleFilled(cx,cy,68*scale,0.07,0.12,0.19,1)
    ui.DrawCircle(cx,cy,69*scale,0.16,0.24,0.34,1,4*scale)
    for i=1,96 do
        local angle = (i/96-0.25)*math.pi*2
        local dx,dy = math.cos(angle)*scale,math.sin(angle)*scale
        if i <= part*96 then
            local a = angle - math.pi/48
            ui.DrawLine(cx+math.cos(a)*69*scale,cy+math.sin(a)*69*scale,cx+69*dx,cy+69*dy,
                accent[1],accent[2],accent[3],1,4*scale)
        end
        if i%2==0 then
            ui.DrawLine(cx+75*dx,cy+75*dy,cx+79*dx,cy+79*dy,0.42,0.69,0.94,0.75,scale)
        end
    end
    local function centered(value,size,offset,tint)
        ui.PushFont(5,size)
        local width = ui.CalcTextSize(value)
        draw(cx-width/2,cy+offset*scale,tint,value,size)
        ui.PopFont()
    end
    if asked then
        centered("Reply within",14,-27,accent)
        centered(math.ceil(request.left).."s",32,-8,pale)
    elseif idle then
        local size=s.mode=="Ready" and not s.needsCheck and 16 or 23
        centered(modeLabel(s),size,-size/2,accent)
    else
        centered(s.blocked and "Unavailable" or s.mode,14,-27,accent)
        centered(s.timed and ("%.1fs"):format(math.ceil(s.left/100)/10) or "Call",32,-8,pale)
    end
    local manualFirst=s.needsCheck and s.manual and s.manual[s.order[1]]
    local label=asked and "COVER REQUEST" or cover and "COVER NOW" or manualFirst and "CHECK LEAD" or s.needsCheck and "OPENER" or s.turn and "YOUR TURN" or "CURRENT"
    draw(x+185*scale,y+22*scale,(asked or cover) and gold or dim,label,(asked or cover) and 18 or 13)
    draw(x+185*scale,y+43*scale,pale,(asked or cover) and s.tank or manualFirst and s.opener or s.active,22)
    draw(x+185*scale,y+84*scale,dim,asked and "COVER FOR" or manualFirst and "FIRST HEAL" or "UP NEXT",13)
    draw(x+185*scale,y+103*scale,blue,asked and s.scheduled or manualFirst and s.order[1] or s.next,20)
    ui.Dummy(w,176*scale)
end
local function compact(p,s,controls)
    local urgent=s.check or s.comms or s.pendingCover or (s.covering and s.turn)
    local pending=not urgent and (s.inbox or s.presetInbox)
    if button(pending and "Sync!" or "Full",55,"blue") then
        if urgent then change("Chain") end
        p.act(pending and "sync" or "full")
    end
    ui.SameLine()
    if button(liveLabel(s),55,(s.liveInvite or s.liveActive) and "blue" or nil) then
        openLive()
        p.act("full")
    end
    liveHint(s)
    ui.SameLine()
    local spell=s.relay and "Call relay" or s.config.spell
    text(pale,fit(spell,s.chain and 107 or 210))
    if ui.IsItemHovered() then ui.SetTooltip(spell) end
    if s.chain then
        ui.SameLine()
        text(s.liveActive and not s.liveObserver and gold or blue,fit("/ "..target(s),101))
        if ui.IsItemHovered() then ui.SetTooltip(target(s)) end
    end
    if s.comms then
        local c=s.comms
        ui.Separator()
        text(c.passed and green or gold,testHeading(c))
        if not c.done then at(298) text(dim,math.ceil(c.left).."s") end
        text(pale,fit(c.summary,340))
        if ui.IsItemHovered() then ui.SetTooltip(c.summary) end
        text(dim,fit(c.owner and "Open Full for each listener's report." or testEffect(s),340))
        testActions(p,s)
        text(dim,c.owner and "Start opens the ready check." or "This test never marks you ready.")
        if controls then compactControls(p,s,controls,scale) end
        return
    end
    timer(s)
    actions(p,s)
    if s.chain then
        transport(p,s)
        if not s.check and not s.manualSelf then
            ui.SameLine()
            if s.canTest then testButton(p,s)
            elseif s.canResend then resend(p,s)
            elseif s.sharedStatus then text(dim,s.covering and fit("For "..s.scheduled,82) or "My status")
            else text(dim,s.covering and "For "..s.scheduled or "Backup  "..(s.config.backup ~= "" and s.config.backup or "None")) end
            if s.sharedStatus then
                ui.SameLine()
                status(p,s,s.statusName or s.me,86)
            end
        end
    end
    text(s.mode == "Missed" and gold or dim,fit(s.message,350))
    if ui.IsItemHovered() then ui.SetTooltip(s.message) end
    if controls then compactControls(p,s,controls,scale) end
end

local function roster(p,s)
    local c = s.config
    text(blue,"HEALER ROTATION"..(s.lane and (s.lane==1 and "   /   A" or "   /   B") or ""))
    at(300)
    text(dim,s.timed and ("%gs cycle"):format(s.cycle) or "Manual handoff")
    if ui.BeginChild("Rotation",395*scale,233*scale,false) then
        text(dim,"#     Healer")
        at(135) text(dim,"Mana")
        at(207) text(dim,s.timed and "Offset" or "Cue")
        at(272) text(dim,s.check and s.check.owner and "Reply" or s.sharedStatus and "Team status" or "Availability")
        ui.Separator()
        for i,who in ipairs(s.order) do
            local x,y = ui.GetCursorScreenPos()
            local entry = s.roster[who:lower()]
            local mana = entry and entry.mana or -1
            if who == s.active then
                ui.DrawRectFilled(x,y,x+383*scale,y+27*scale,0.11,0.23,0.36,1,4)
                ui.DrawRectFilled(x,y,x+3*scale,y+27*scale,0.48,0.78,1,1,2)
            end
            if button(tostring(i).."##jump"..i,27,who==s.active and "blue" or nil,s.needsCheck or s.manualSelf) then p.act("jump",i) end
            if ui.IsItemHovered() then ui.SetTooltip("Reset the chain to "..who.." without casting") end
            at(37)
            local manual=s.manual and s.manual[who]
            text(manual and violet or who == s.active and blue or pale,fit(who,93))
            if ui.IsItemHovered() then ui.SetTooltip(who..(manual and "   /   Manual macro" or "")) end
            at(135)
            if manual then text(violet,"Manual")
            elseif mana >= 0 and entry.present then
                local bx,by = ui.GetCursorScreenPos()
                ui.DrawRectFilled(bx,by+19*scale,bx+52*scale,by+22*scale,0.04,0.07,0.1,1,2)
                ui.DrawRectFilled(bx,by+19*scale,bx+52*scale*mana/100,by+22*scale,0.32,0.59,1,1,2)
                text(dim,tostring(mana).."%")
            else text(dim,entry and not entry.present and "Away" or "--") end
            at(207)
            text(dim,s.timed and ("+%gs"):format(s.offsets[i]) or "Call")
            if ui.IsItemHovered() then ui.SetTooltip(s.targets[i].."   /   "..s.gaps[i].."s to next") end
            at(272)
            status(p,s,who)
        end
    end
    ui.EndChild()
    local otherLane = s.lane and s.lane~=c.lane
    text(violet,"Backup")
    ui.SameLine()
    text(pale,c.backup=="" and "Unassigned" or c.backup)
    if c.backup ~= "" then
        at(272)
        if otherLane and s.check and s.check.owner then text(dim,"Other lane") else status(p,s,c.backup) end
    end
end
local function overview(p,s)
    local c = s.config
    text(pale,s.relay and "Call relay" or c.spell)
    local following=s.liveActive and not s.liveObserver
    at(210) text(following and gold or blue,fit((following and "Live   " or "Target   ")..target(s),199))
    if ui.IsItemHovered() then ui.SetTooltip(target(s)) end
    local channels=usesUcs(s) and ("Hidden UCS   "..s.ucs.."   /   Visible   "..(c.internal and c.channel or "Off"))
        or c.channel.."   /   "..(s.chain and c.preset or c.style)
    at(420) text(usesUcs(s) and s.ucs~="ready" and gold or dim,fit(channels,333))
    if ui.IsItemHovered() then ui.SetTooltip(channels..(usesUcs(s) and "   /   "..(s.ucsAudience or "") or "")) end
    ui.Separator()
    if s.comms then return testReport(p,s) end
    if s.chain then
        ui.BeginGroup()
        roster(p,s)
        ui.EndGroup()
        ui.SameLine()
    end
    ui.BeginGroup()
    text(blue,s.needsCheck and "BEFORE THE CHAIN" or s.chain and "HANDOFF" or "ON DEMAND")
    if s.chain then dial(s) else timer(s) end
    actions(p,s)
    if s.chain then
        transport(p,s)
        if not s.check and not s.manualSelf then
            ui.SameLine()
            if s.canTest then testButton(p,s)
            elseif s.canResend then resend(p,s)
            else text(dim,c.follow and c.channel~="Silent" and "Follow calls on" or "Local timing") end
        end
        local request=s.pendingCover
        if s.check and s.check.manualSelf then
            text(dim,s.check.response=="Not ready" and "Send Ready by macro or wait for a new check." or "Your opener can also confirm a verbal reply.")
        elseif s.manualSelf then text(violet,"Follow visible calls on "..fit(s.config.channel,175)..".")
        elseif request then
            text(gold,request.mine and fit("Requested by "..request.by..". Accept cover takes the turn only.",351)
                or fit(("Awaiting %s    /    %ds    /    %s keeps the turn"):format(s.config.backup,math.ceil(request.left),s.scheduled),351))
        elseif s.check then text(dim,s.check.owner and "Recheck clears replies and asks again." or "You can change your reply during this check.")
        elseif s.canTest and s.ucs=="ready" then text(dim,fit("Test comms   /   "..testEffect(s),353))
        elseif s.needsCheck then text(gold,checkHint(s))
        elseif s.covering then text(violet,s.active.." covers "..s.scheduled)
        elseif s.mode=="Ready" then text(green,s.sharedStatus and "Ready confirmed. Waiting for the first call."
            or "Waiting for a matching handoff.")
        elseif s.mode=="Standby" then text(green,s.sharedCover and "You have 10 seconds to answer a cover request."
            or "Coordinate cover manually on this plan.")
        elseif not s.turn then text(dim,"Called advances locally without casting.")
        else text(dim,"Press to act. The timer never casts.") end
    else
        status(p,s,s.me)
        text(dim,"One press requests one cast. No timers or retries.")
    end
    ui.EndGroup()
    if s.warning then text(gold,s.warning) end
    if c.groups ~= "" then ui.Separator() text(dim,"Groups     "..c.groups) end
end

local function joinedChannels(api,audience)
    local rooms={}
    if api.chat then
        for _,item in ipairs(api.chat.Filters(1) or {}) do
            if item.id>=12 and item.id<=21 and #item.name<=64 and item.name:lower()~=(audience or ""):lower()
                and item.name:match("^[a-zA-Z0-9_%-]+$") then
                rooms[#rooms+1]={name="@"..item.name,number=item.id-11}
            end
        end
    end
    return rooms
end
local setup=dofile("lib/setup.lua")({
    macroRows=macroRows,
    button=button,text=text,at=at,combo=combo,draw=draw,color=color,rooms=joinedChannels,
    blue=blue,pale=pale,dim=dim,green=green,gold=gold,violet=violet,
    activate=function() change("Chain") end,
    share=function(name)
        change("Sync")
        requested,presetName="Presets",name
    end
})
local function assignments(p,s)
    local c = s.config
    text(blue,"TANK TEAM")
    ui.TextWrapped(s.chain and (c.target..(c.second~="" and " + "..c.second or "").."   /   "..c.order) or target(s).."   /   "..s.me)
    if s.chain then text(violet,"Backup    "..(c.backup ~= "" and c.backup or "Unassigned")) end
    local manual=s.manualNames or c.manual or ""
    if s.macros and manual~="" then
        ui.Separator()
        text(violet,"MANUAL MACROS")
        text(dim,"Use Handoff or both guild lines in order. The healer casts separately. Use the other calls individually.")
        if c.channel:sub(1,1)=="@" then text(gold,"Each player must use their own /number for "..c.channel..". Check /list.") end
        for who in manual:gmatch("[^,%s]+") do
            local lines=s.macros[who]
            if lines then
                text(pale,who)
                for _,row in ipairs(macroRows) do
                    local line=lines[row[1]]
                    if line then
                        text(dim,row[2])
                        at(110) text(blue,fit(line,631))
                        if ui.IsItemHovered() then ui.SetTooltip(line) end
                    end
                end
            end
        end
    end
    ui.Separator()
    text(blue,"GROUP HEALERS")
    ui.TextWrapped(c.groups ~= "" and c.groups or "No groups assigned")
    text(blue,"OTHER DUTIES")
    ui.TextWrapped(c.other ~= "" and c.other or "No other duties assigned")
    if button("Edit assignments",164) then change("Setup") setupStep=2 end
    ui.Separator()
    text(blue,"RECENT ACTIVITY")
    for i=1,math.min(5,#s.events) do text(dim,s.events[i]) end
end

local function hotbuttons(p,s,api)
    kind = kind or "heal"
    for i,entry in ipairs({{"heal",s.relay and "Call next" or "Heal + call"},{"skip","Skip turn"},{"sos","Emergency"}}) do
        if i>1 then ui.SameLine() end
        if button(entry[2],134,kind==entry[1] and "blue" or nil) then
            kind,review,saved,feedback=entry[1],nil,nil,nil
        end
    end
    ui.SameLine()
    if button("Full set",125,"blue") then change("Sync") requested="My set" end
    local d = p.draft(kind)
    if not d then
        text(dim,"Choose an action supported by your channel and assignment.")
        return
    end
    if saved and saved.line ~= d.line then saved,feedback=nil,nil end
    if review and review.line ~= d.line then review,feedback=nil,nil end
    ui.Separator()
    text(blue,"PLAYER HOTBUTTON   /   "..s.me)
    text(pale,d.label)
    text(green,d.line)
    text(dim,"This social checks the active plan and your turn on each press.")
    ui.Separator()
    text(blue,"ON PRESS")
    if d.effect ~= "" then ui.TextWrapped(d.effect) end
    if d.chat ~= "" then ui.TextWrapped(d.chat) end
    if s.config.backup == s.me then text(violet,"The next call follows the slot you cover.") end
    ui.Separator()
    if s.preview then
        text(gold,"Offline example   /   Social 4 is empty")
        button("Save social 4",155,"main",true)
    elseif review then
        text(gold,("Save %s in empty social %d?"):format(review.label,review.slot+1))
        if button("Confirm save",152,"main") then
            local ok,why = social.save(api,review,p.draft(kind))
            if ok then saved=review end
            review,feedback=nil,why
        end
        ui.SameLine()
        if button("Cancel",86) then review=nil end
    elseif saved then
        if button("Pick up social "..(saved.slot+1),180,"main") then feedback=social.pickup(api,saved) end
        ui.SameLine()
        if button("New review",133) then saved,feedback=nil,nil end
    elseif button("Review empty slot",180,"main") then
        review,feedback=social.review(api,d)
    end
    if feedback then text(gold,feedback) end
    text(dim,"Pick up the saved social, place it in a free hotbar slot and use that slot's key.")
end

local serviceNames={
    ready="Connected", paused="Master Pause", absent="Not loaded or Plugin blocked",
    waiting="Waiting for a live character", unsupported="Service missing or blocked",
    unavailable="Service unavailable"
}
local alertModes={banner="Banner",chime="Banner + chime",voice="Banner + voice"}
local alertRows={
    {"turn","Your turn","When a running chain hands you the turn."},
    {"timing","Due and missed turns","Your last second and any missed handoff."},
    {"support","Backup and SOS","Your cover turn and matching calls for extra heals."},
    {"coordination","Ready checks & cover replies","Checks, cover requests and replies. Requires Sentinel 1.0.4+."},
    {"sync","Hotkey sync","A new offer or all other healers marked ready."}
}
local function alerts(p,s)
    local v=p.alerts("view")
    if not alertEdit then
        alertEdit={}
        for k,value in pairs(v.prefs) do alertEdit[k]=value end
    end
    local c=alertEdit
    text(blue,"SENTINEL NOTIFICATIONS")
    at(272) text(v.status=="ready" and green or gold,serviceNames[v.status] or "Unavailable")
    at(588) text(dim,"Local   /   "..s.me)
    ui.Separator()
    c.enabled=ui.Checkbox("Use Sentinel when available",c.enabled)
    at(285) text(dim,"Output")
    at(360)
    local choice=combo("alertMode",alertModes[c.style],{"Banner","Banner + chime","Banner + voice"},235)
    for key,label in pairs(alertModes) do if label==choice then c.style=key end end
    if v.status=="ready" then
        text(dim,"Quiet mode mutes audio. Master Pause stops all Lifeline notifications.")
    elseif v.status=="paused" then text(gold,"Resume alerts in Sentinel to receive new cues.")
    elseif v.status=="unsupported" then text(gold,"Use a service-enabled build and allow the SentinelNotify lookup.")
    else text(dim,"Lifeline keeps working on its own. New cues resume when Sentinel is available.") end
    ui.Separator()
    text(blue,"NOTIFY ME ABOUT")
    for _,row in ipairs(alertRows) do
        c[row[1]]=ui.Checkbox(row[2],c[row[1]])
        at(260) text(dim,row[3])
    end
    ui.Separator()
    local dirty=false
    for k,value in pairs(c) do if value~=v.prefs[k] then dirty=true end end
    if button("Save alerts",143,"main",s.preview or not dirty) then
        if p.alerts("save",c) then feedback="Saved for this character." alertEdit=nil
        else feedback="Save failed. Your previous choices are unchanged." end
    end
    ui.SameLine()
    if button("Preview alert",144,"blue",s.preview or dirty or not v.prefs.enabled or v.status~="ready") then
        feedback=p.alerts("test") and "Preview requested." or "Preview unavailable. Check Sentinel or try again shortly."
    end
    ui.SameLine()
    if button("Discard",96,nil,not dirty) then alertEdit,feedback=nil,nil end
    text(dim,"Only this character receives alerts. Shared plans never change these settings.")
    return dirty and "Save changes before previewing." or feedback or
        (v.prefs.enabled and "Sentinel alerts enabled when available." or "Sentinel alerts are off.")
end
local navWidths={74,76,112,105,89,75}
local function full(p,s,api)
    local message
    for i,label in ipairs({"Chain","Setup","Assignments","Hotbuttons","Sync","Alerts"}) do
        if i>1 then ui.SameLine() end
        local pending=label=="Sync" and (s.inbox or s.presetInbox)
        local badge=s.inbox and s.presetInbox and "Sync   (2)" or "Sync   (1)"
        if button(pending and badge or label,navWidths[i],(page==label or pending) and "blue" or nil,
            not s.configured and label~="Setup" and label~="Sync" and label~="Alerts") then
            change(label)
            if pending then requested="Inbox" end
        end
    end
    ui.SameLine()
    if button(liveLabel(s),66,(page=="Live" or s.liveActive or s.liveInvite) and "blue" or nil) then openLive() end
    liveHint(s)
    at(666)
    if button("Compact",94,nil,not s.configured) then
        if page=="Live" then change("Chain") end
        p.act("compact")
    end
    ui.Separator()
    if ui.BeginChild("content",0,-47*scale,false) then
        if page=="Chain" then overview(p,s)
        elseif page=="Setup" then
            message=setup(p,s,api,scale,setupStep)
            setupStep=nil
        elseif page=="Assignments" then assignments(p,s)
        elseif page=="Alerts" then message=alerts(p,s)
        elseif page=="Live" then
            message=live(p,s,scale,liveStep)
            liveStep=nil
        elseif page=="Sync" then
            message=sharing(p,s,api,scale,requested,presetName)
            requested,presetName=nil,nil
        else hotbuttons(p,s,api) end
    end
    ui.EndChild()
    ui.Separator()
    local offer=s.presetInbox and ("Preset from "..s.presetInbox) or s.inbox and ("Hotkeys from "..s.inbox)
    if s.comms and page~="Chain" then
        text(s.comms.passed and green or gold,fit(testHeading(s.comms).."   /   "..s.comms.summary,530))
        at(555)
        if button("Review on Chain",174,"blue") then change("Chain") end
    elseif s.check and page~="Chain" then
        local c=s.check
        text(gold,("READY CHECK    /    %s    /    %ds    /    %s"):format(c.opener,math.ceil(c.left),checkSummary(c)))
        at(535)
        if c.owner then
            if button("Review on Chain",165,"blue") then change("Chain") end
        else replyButtons(p,c) end
    elseif s.pendingCover and page~="Chain" then
        local request=s.pendingCover
        local title=request.mine and "COVER REQUEST" or "AWAITING "..s.config.backup
        local detail=("%s   /   %ds   /   For %s on %s"):format(title,math.ceil(request.left),s.scheduled,s.tank)
        if request.mine and s.timed then detail=detail.."   /   "..s.config.spell end
        text(gold,fit(detail,request.mine and s.timed and 433 or 495))
        if ui.IsItemHovered() then ui.SetTooltip(detail) end
        if request.mine then
            at(s.timed and 453 or 520)
            coverReply(p,s)
        elseif request.canCancel then
            at(620)
            if button("Cancel cover",126,"blue") then p.act("cancelCover",request.id) end
        end
    elseif s.covering and s.turn and not s.blocked and page~="Chain" then
        text(gold,"COVER NOW   /   "..s.tank.."     Open Chain to take this turn.")
    else
        local note=message or (offer and (offer.."   /   Review in Sync")) or s.message
        if page~="Chain" and not s.manualSelf and (s.canResend or s.sharedStatus) then
            text(s.mode=="Missed" and gold or blue,fit(note,505))
            if ui.IsItemHovered() then ui.SetTooltip(note) end
            if s.canResend then at(524) resend(p,s) end
            if s.sharedStatus then at(642) status(p,s,s.statusName or s.me) end
        else text(s.mode=="Missed" and gold or blue,note) end
    end
end

function view.draw(p,api)
    local s = p.snapshot()
    if s and s.lookup then
        local index=0
        for _,room in ipairs(joinedChannels(api,s.ucsAudience)) do
            if room.name:lower()==s.lookup:lower() then index=room.number break end
        end
        p.room(s.lookup,index)
    end
    if not s or not s.visible then resetLive() return end
    if not page or (not s.configured and page ~= "Setup" and page~="Sync" and page~="Alerts" and page~="Live") then
        change(s.initialTab or (not s.configured and "Setup" or "Chain"))
        liveStep=s.initialLive
    end
    if s.openSync~=openSync then
        openSync=s.openSync
        change("Sync")
        if s.inbox or s.presetInbox then requested="Inbox" end
    end
    if s.openAlerts~=openAlerts then openAlerts=s.openAlerts change("Alerts") end
    local io = ui.GetIO()
    scale = io.uiScale or 1
    local small = s.compact
    if small and page=="Live" then change("Chain") end
    local tall=page=="Setup" or page=="Sync" or page=="Live"
    local controls,extra=compactState(p,s)
    local width,height = (small and 378 or 792)*scale,(small and ((s.chain and 244 or 213)+extra) or tall and 610 or 540)*scale
    -- Grow only the footer, keeping the player's chosen size when the review closes.
    local resize=small and compactSize and compactSize.extra~=extra
    if resize then
        local h=math.max(height,compactSize.height+(extra-compactSize.extra)*scale)
        ui.SetNextWindowSize(compactSize.width,h,ui.Cond.Always)
        local y=math.floor(math.max(0,math.min(compactSize.anchor,io.height-h)))
        ui.SetNextWindowPos(compactSize.x,y,ui.Cond.Always)
        compactSize.y=y
    else
        ui.SetNextWindowSize(width,height,ui.Cond.FirstUseEver)
        ui.SetNextWindowPos((io.width-width)/2,(io.height-height)/2,ui.Cond.FirstUseEver)
    end
    ui.SetNextWindowSizeConstraints(width,math.min(height,io.height),math.max(width,io.width),math.max(height,io.height))
    local n = 0
    for key,c in pairs(colors) do color(key,c) n=n+1 end
    ui.PushStyleVar(ui.StyleVar.WindowRounding,8*scale)
    ui.PushStyleVar(ui.StyleVar.FrameRounding,5*scale)
    ui.PushStyleVar(ui.StyleVar.WindowPadding,12*scale,10*scale)
    ui.PushStyleVar(ui.StyleVar.FramePadding,7*scale,5*scale)
    ui.PushStyleVar(ui.StyleVar.ItemSpacing,8*scale,7*scale)
    ui.PushFont(5,15)
    local title = "Lifeline   /   "..s.me..(s.preview and "   /   Offline example" or "")
    local visible,open = ui.Begin(title..(small and "###LifelineCompact" or "###LifelineFull"),true,ui.WindowFlags.NoCollapse)
    if visible then
        if small then
            compactSize=compactSize or {}
            local x,y=ui.GetWindowPos()
            if y~=compactSize.y then compactSize.anchor=y end
            compactSize.x,compactSize.y,compactSize.extra=x,y,extra
            compactSize.width,compactSize.height=ui.GetWindowSize()
            compact(p,s,controls)
        else full(p,s,api) end
    end
    ui.End()
    ui.PopFont()
    ui.PopStyleVar(5)
    ui.PopStyleColor(n)
    if not open then resetLive() p.act("close") end
end

return view
