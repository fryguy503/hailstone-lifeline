local social = dofile("lib/social.lua")
local view = {}
local page, edit, revision, kind, review, saved, feedback
local requested,openSync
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
local sharing=dofile("lib/sharing.lua")({
    button=button,text=text,at=at,combo=combo,social=social,
    blue=blue,pale=pale,dim=dim,green=green,gold=gold,violet=violet
})
local function field(label,key,width)
    text(dim,label)
    at(148)
    ui.SetNextItemWidth(width*scale)
    edit[key] = ui.InputText("##"..key,tostring(edit[key] or ""),241)
end
local function target(s)
    if s.aim == "tank" then return s.tank end
    if s.aim == "group" then return "Your group" end
    return s.current ~= "" and s.current or "Select a player"
end
local function status(p,s,who)
    local current = s.status[who] or "Ready"
    color("Text",current == "Ready" and green or gold)
    local result = combo("status"..who,current,{"Ready","OOM","Break","Offline"},96)
    ui.PopStyleColor()
    if result ~= current then p.act("status",who,result) end
end
local function change(tab)
    page,edit,feedback,review = tab,nil,nil,nil
    alertEdit=nil
end
local function transport(p,s)
    local started = s.mode == "Running" or s.mode == "Listening"
    if button(started and "Pause" or s.mode == "Paused" and "Resume" or "Start",76,"blue",s.blocked or s.mode=="Missed") then p.act("run") end
    ui.SameLine()
    if button("Reset",68) then p.act("stop") end
end
local function actions(p,s)
    local label = s.relay and "Call next" or s.mode == "Missed" and "Cast late" or "Cast heal"
    if button(label,110,"main",s.blocked or not s.turn) then p.act("heal",s.token) end
    if s.chain then
        ui.SameLine()
        if s.turn then
            if button("Skip",72) then p.act("skip",s.token) end
        elseif button("Called",72) then p.act("mark") end
        if ui.IsItemHovered() then ui.SetTooltip(s.turn and "Pass your turn" or "Mark this healer called locally. No chat or cast.") end
        ui.SameLine()
        if button("Cover",72,nil,s.covering or s.config.backup == "") then p.act("cover") end
    end
    ui.SameLine()
    if button("SOS",64,"warn",s.config.channel=="Silent") then p.act("sos",s.token) end
end
local function timer(s)
    local accent = (s.blocked or s.mode == "Missed") and gold or blue
    local x,y = ui.GetCursorScreenPos()
    local w = ui.GetContentRegionAvail()
    local h = 67*scale
    ui.DrawRectFilled(x,y,x+w,y+h,0.088,0.132,0.199,1,5*scale)
    local label = s.blocked and "Unavailable" or s.timed and s.mode or s.relay and "Call relay" or s.config.style
    local title = s.chain and s.active..(s.turn and "  (You)" or "") or target(s)
    draw(x+12*scale,y+7*scale,pale,title,21)
    local sub = s.chain and ("Next   "..s.next.."     /     "..label) or "Manual   /   "..label
    draw(x+12*scale,y+35*scale,dim,sub,14)
    local clock = s.timed and ("%.1fs"):format(math.ceil(s.left/100)/10) or s.relay and "Call" or "Press"
    draw(x+w-94*scale,y+11*scale,accent,clock,28)
    local fraction = s.timed and math.min(1,s.left / s.duration) or 1
    ui.DrawRectFilled(x,y+h-5*scale,x+w*fraction,y+h,accent[1],accent[2],accent[3],1,2)
    ui.Dummy(w,h)
end
local function dial(s)
    local x,y = ui.GetCursorScreenPos()
    local w = ui.GetContentRegionAvail()
    local accent = (s.blocked or s.mode=="Missed") and gold or blue
    local cx,cy = x+84*scale,y+86*scale
    local part = s.timed and math.min(1,s.left/s.duration) or 1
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
    local label = s.blocked and "Unavailable" or s.relay and "Relay" or s.mode
    local amount = s.timed and ("%.1fs"):format(math.ceil(s.left/100)/10) or "Call"
    local function centered(value,size,offset,tint)
        ui.PushFont(5,size)
        local width = ui.CalcTextSize(value)
        draw(cx-width/2,cy+offset*scale,tint,value,size)
        ui.PopFont()
    end
    centered(label,14,-27,accent)
    centered(amount,32,-8,pale)
    draw(x+185*scale,y+25*scale,dim,s.turn and "YOUR TURN" or "CURRENT",13)
    draw(x+185*scale,y+43*scale,pale,s.active,22)
    draw(x+185*scale,y+84*scale,dim,"UP NEXT",13)
    draw(x+185*scale,y+103*scale,blue,s.next,20)
    ui.Dummy(w,176*scale)
end
local function compact(p,s)
    if button(s.inbox and "Sync!" or "Full",55,"blue") then p.act(s.inbox and "sync" or "full") end
    ui.SameLine()
    text(pale,s.relay and "Call relay" or s.config.spell)
    if s.chain then ui.SameLine() text(blue," / "..target(s)) end
    timer(s)
    actions(p,s)
    if s.chain then
        transport(p,s)
        ui.SameLine()
        text(dim,s.covering and "For "..s.scheduled or "Backup  "..(s.config.backup ~= "" and s.config.backup or "None"))
    end
    text(s.mode == "Missed" and gold or dim,s.message)
    if ui.IsItemHovered() then ui.SetTooltip(s.message) end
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
        at(272) text(dim,"Status")
        ui.Separator()
        for i,who in ipairs(s.order) do
            local x,y = ui.GetCursorScreenPos()
            local entry = s.roster[who:lower()]
            local mana = entry and entry.mana or -1
            if who == s.active then
                ui.DrawRectFilled(x,y,x+383*scale,y+27*scale,0.11,0.23,0.36,1,4)
                ui.DrawRectFilled(x,y,x+3*scale,y+27*scale,0.48,0.78,1,1,2)
            end
            if button(tostring(i).."##jump"..i,27,who==s.active and "blue" or nil) then p.act("jump",i) end
            if ui.IsItemHovered() then ui.SetTooltip("Reset the chain to "..who.." without casting") end
            at(37)
            text(who == s.active and blue or pale,who)
            at(135)
            if mana >= 0 and entry.present then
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
    text(violet,"Backup")
    ui.SameLine()
    text(pale,c.backup ~= "" and c.backup or "Unassigned")
    if c.backup ~= "" then at(272) status(p,s,c.backup) end
end
local function overview(p,s)
    local c = s.config
    text(pale,s.relay and "Call relay" or c.spell)
    at(210) text(blue,"Target   "..target(s))
    at(420) text(dim,c.channel.."   /   "..(s.chain and c.preset or c.style))
    ui.Separator()
    if s.chain then
        ui.BeginGroup()
        roster(p,s)
        ui.EndGroup()
        ui.SameLine()
    end
    ui.BeginGroup()
    text(blue,s.chain and "HANDOFF" or "ON DEMAND")
    if s.chain then dial(s) else timer(s) end
    actions(p,s)
    if s.chain then
        transport(p,s)
        ui.SameLine()
        text(dim,c.follow and "Follow calls on" or "Local timing")
        if s.covering then text(violet,s.active.." covers "..s.scheduled)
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

local function joinedChannels(api)
    local rooms={}
    if api.chat then
        for _,item in ipairs(api.chat.Filters(1) or {}) do
            if item.id>=12 and item.id<=21 and #item.name<=64 and item.name:match("^[a-zA-Z0-9_%-]+$") then
                rooms[#rooms+1]={name="@"..item.name,number=item.id-11}
            end
        end
    end
    return rooms
end
local function setup(p,s,api)
    if not edit or revision ~= s.revision then
        edit,revision = {},s.revision
        for k,v in pairs(s.config) do edit[k]=v end
    end
    text(blue,"Chain preset")
    at(148)
    local label=edit.preset~="" and edit.preset or "Choose a chain"
    local selected=combo("preset",label,s.presets,214)
    if selected~=label then edit=p.preset(edit,selected) feedback=nil end
    ui.SameLine() text(dim,"Editable defaults. Save before sharing.")
    text(dim,"Healing style")
    at(148)
    local style=combo("style",edit.style,s.styles,214)
    if style~=edit.style then
        edit.style=style
        edit.preset=style=="Timed CCH" and "Even CCH" or
            (style=="Staggered CCH" or style=="Call relay") and style or ""
        if style=="Call relay" and edit.channel=="Silent" then edit.channel="Raid" end
    end
    local relay = edit.style == "Call relay"
    local chain = relay or edit.style == "Timed CCH" or edit.style == "Staggered CCH"
    ui.SameLine()
    text(dim,"Calls")
    ui.SameLine()
    local choices={table.unpack(s.channels)}
    for _,room in ipairs(joinedChannels(api)) do choices[#choices+1]=room.name end
    edit.channel = combo("channel",edit.channel,choices,215)
    if ui.IsItemHovered() then ui.SetTooltip("Join a channel with /join first. @ names follow your local /list order.") end
    if not relay then
        field("Spell","spell",295)
        if #s.gems > 0 then
            ui.SameLine()
            local choice = combo("gem","Memorized spells",s.gems,249)
            if choice ~= "Memorized spells" then edit.spell = choice end
        end
    end
    if chain or edit.style == "Fast tank" then
        field("Tank","target",210)
        ui.SameLine()
        if button("Use current PC",148,nil,s.current=="") then edit.target=s.current end
    elseif edit.style == "Group heal" then text(dim,"Choose a group spell. Lifeline leaves your target alone.")
    else text(dim,"Choose a single-target spell. Select a player before pressing the heal button.") end
    if chain then
        if edit.preset=="No downtime CCH" then
            for i,entry in ipairs({{"Cast","cast"},{"Recovery","recovery"},{"Recast","recast"},{"Buffer","buffer"}}) do
                if i>1 then ui.SameLine() end
                text(dim,entry[1])
                ui.SameLine()
                ui.SetNextItemWidth(65*scale)
                edit[entry[2]]=ui.InputText("##"..entry[2],tostring(edit[entry[2]]),8)
            end
            ui.SameLine()
            if button("Read gem",113,"blue",s.preview) then
                local timing=p.timing(edit.spell)
                if timing then
                    edit.cast,edit.recovery,edit.recast=timing.cast,timing.recovery,timing.recast
                    feedback="Base spell times loaded. Check modifiers."
                else feedback="Memorize the exact spell to read times." end
            end
            text(gold,feedback or "Seconds   /   Cast + longer of recovery and recast + buffer. Verify example times.")
        elseif not relay then field("Interval (sec)","interval",85) end
        if edit.preset=="Alternating tanks" then field("Second tank","second",210) end
        if edit.preset=="Paired CCH" then
            text(dim,"Backup lane")
            at(148)
            local lane=combo("lane",edit.lane==1 and "A" or "B",{"A","B"},76)
            edit.lane=lane=="A" and 1 or 2
            ui.SameLine() text(dim,"A takes odd slots. B takes even slots. Start each separately.")
        end
        if edit.style == "Staggered CCH" then
            field("Gaps after turns","gaps",360)
            ui.SameLine() text(dim,"e.g. 2, 3, 2, 3")
        end
        field("Healers in order","order",555)
        local preview=p.schedule(edit)
        if preview.error then text(gold,preview.error)
        elseif relay then text(dim,"Separate names with commas. Calls are manual.")
        else text(blue,("%d healers   /   %gs first gap   /   %gs cycle"):format(preview.count,preview.gap,preview.cycle)) end
        field("Backup","backup",210)
        ui.SameLine()
        edit.follow = ui.Checkbox("Follow matching calls",edit.follow)
    else
        field("Share with","order",555)
        text(dim,"Optional healer names for Sync. Direct heals have no turn order.")
    end
    field("Groups","groups",555)
    field("Other duties","other",555)
    edit.compact = ui.Checkbox("Open compact after saving",edit.compact)
    ui.Separator()
    if button("Save plan",124,"main") and p.act("save",edit) then change("Chain") end
    ui.SameLine()
    if button("Discard",98) then edit=nil end
end
local function assignments(p,s)
    local c = s.config
    text(blue,"TANK TEAM")
    ui.TextWrapped(s.chain and (c.target..(c.second~="" and " + "..c.second or "").."   /   "..c.order) or target(s).."   /   "..s.me)
    if s.chain then text(violet,"Backup    "..(c.backup ~= "" and c.backup or "Unassigned")) end
    ui.Separator()
    text(blue,"GROUP HEALERS")
    ui.TextWrapped(c.groups ~= "" and c.groups or "No groups assigned")
    text(blue,"OTHER DUTIES")
    ui.TextWrapped(c.other ~= "" and c.other or "No other duties assigned")
    if button("Edit assignments",164) then change("Setup") end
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
local function full(p,s,api)
    local message
    for i,label in ipairs({"Chain","Setup","Assignments","Hotbuttons","Sync","Alerts"}) do
        if i>1 then ui.SameLine() end
        local pending=label=="Sync" and s.inbox
        if button(pending and "Sync   (1)" or label,98,(page==label or pending) and "blue" or nil,
            not s.configured and label~="Setup" and label~="Sync" and label~="Alerts") then
            change(label)
            if pending then requested="Inbox" end
        end
    end
    at(657)
    if button("Compact",103,nil,not s.configured) then p.act("compact") end
    ui.Separator()
    if ui.BeginChild("content",0,-47*scale,false) then
        if page=="Chain" then overview(p,s)
        elseif page=="Setup" then setup(p,s,api)
        elseif page=="Assignments" then assignments(p,s)
        elseif page=="Alerts" then message=alerts(p,s)
        elseif page=="Sync" then
            message=sharing(p,s,api,scale,requested)
            requested=nil
        else hotbuttons(p,s,api) end
    end
    ui.EndChild()
    ui.Separator()
    text(s.mode=="Missed" and gold or blue,message or (s.inbox and ("Hotkeys from "..s.inbox.."   /   Review in Sync")) or s.message)
end

function view.draw(p,api)
    local s = p.snapshot()
    if s and s.lookup then
        local index=0
        for _,room in ipairs(joinedChannels(api)) do
            if room.name:lower()==s.lookup:lower() then index=room.number break end
        end
        p.room(s.lookup,index)
    end
    if not s or not s.visible then return end
    if not page or (not s.configured and page ~= "Setup" and page~="Sync" and page~="Alerts") then
        change(s.initialTab or (not s.configured and "Setup" or "Chain"))
    end
    if s.openSync~=openSync then
        openSync=s.openSync
        change("Sync")
        if s.inbox then requested="Inbox" end
    end
    if s.openAlerts~=openAlerts then openAlerts=s.openAlerts change("Alerts") end
    local io = ui.GetIO()
    scale = io.uiScale or 1
    local small = s.compact
    local tall=page=="Setup" or page=="Sync"
    local width,height = (small and 378 or 792)*scale,(small and (s.chain and 244 or 213) or tall and 610 or 540)*scale
    ui.SetNextWindowSize(width,height,ui.Cond.FirstUseEver)
    ui.SetNextWindowSizeConstraints(width,math.min(height,io.height),math.max(width,io.width),math.max(height,io.height))
    ui.SetNextWindowPos((io.width-width)/2,(io.height-height)/2,ui.Cond.FirstUseEver)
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
        if small then compact(p,s) else full(p,s,api) end
    end
    ui.End()
    ui.PopFont()
    ui.PopStyleVar(5)
    ui.PopStyleColor(n)
    if not open then p.act("close") end
end

return view
