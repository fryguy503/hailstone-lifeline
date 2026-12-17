-- The host validates authority and the session token again on every confirmed change.
return function(u)
    local button,text,at,combo,fit=u.button,u.text,u.at,u.combo,u.fit
    local blue,pale,dim,green,gold,violet=u.blue,u.pale,u.dim,u.green,u.gold,u.violet
    local tab,scope,token,pending,field,candidate,seconds,policy,notice
    local accessNames={Coordinator="Coordinator only", Delegates="Named delegates", Everyone="Any raid member"}
    local choices={accessNames.Coordinator,accessNames.Delegates,accessNames.Everyone}
    local function reset()
        tab,scope,token,pending,policy,notice=nil,nil,nil,nil,nil,nil
        field,candidate,seconds="target","",""
    end
    local function hint(label)
        u.color("Text",dim)
        ui.TextWrapped(label)
        ui.PopStyleColor()
    end
    local function gap(value)
        return value and ("%gs"):format(value) or "No timer"
    end
    local function allowed(v)
        return v.allowTank and (v.allowDelay and "Tanks and delay" or "Tanks only")
            or (v.allowDelay and "Delay only" or "No changes")
    end
    local function rule(v)
        local name=accessNames[v.access] or accessNames.Coordinator
        if v.access=="Delegates" then name="Coordinator + "..(v.delegates or "") end
        return name..(v.failover and "   /   Any member during downtime" or "")
    end
    local function leader(v)
        text(blue,"COORDINATOR")
        at(136) text(pale,fit(v.coordinator,164))
        at(318) text(v.canManage and green or violet,"You   /   "..(v.role or "Member"))
        local down=v.failoverReason or (v.dead==true and "Dead")
        if v.failover and down then
            at(502) text(gold,"Raid fallback   /   "..down)
        elseif down then
            at(502) text(gold,"Coordinator   /   "..down)
        elseif v.failover and v.grace then
            at(502) text(gold,("No contact   /   Fallback in %ds"):format(math.ceil(v.grace)))
        end
    end
    local function detail(label,value,tint)
        text(blue,label)
        at(158) text(tint,fit(value,566))
        if ui.IsItemHovered() then ui.SetTooltip(value) end
    end
    local function recent(v)
        ui.Separator()
        detail("EDIT ACCESS",rule(v).."   /   "..allowed(v),pale)
        ui.Separator()
        local rows=v.history
        local latest=(rows and rows[1]) or v.last
        detail("RECENT CHANGES",latest or "No changes in this session.",latest and green or dim)
        if rows then
            for i=2,math.min(4,#rows) do detail(" ",rows[i],dim) end
        end
    end
    local function info(s,v)
        leader(v)
        text(dim,"Tank   "..fit(v.target or "--",166))
        if v.second and v.second~="" then at(220) text(dim,"Second   "..fit(v.second,165)) end
        at(450) text(dim,v.timed and "First gap   "..gap(v.delay) or "Call relay")
        at(618) text(s.ucs=="ready" and green or gold,"UCS   "..(s.ucs or "off"))
        if v.observer then
            text(violet,"Observer   /   Live controls leave your own plan and buttons alone.")
        else
            text(dim,"Live changes last for this session. Your saved plan stays in Setup.")
        end
    end
    local function reason(v)
        return v.reason and v.reason~="" and v.reason or "Check your role and permissions."
    end
    local function inactive(p,s,v)
        text(blue,"LIVE RAID CONTROLS")
        ui.TextWrapped("Coordinate tank and timing changes during a rotation. Every cast still needs a press.")
        ui.Separator()
        local invite=v.invitation
        if invite then
            text(gold,"OBSERVER INVITATION")
            ui.TextWrapped("From "..invite.sender.."   /   Tank   "..invite.target)
            hint("Join to monitor the rotation and help if authorized. Your plan and buttons stay unchanged.")
            if button("Join as observer",182,"main",s.preview or s.ucs~="ready") then
                p.sync("observe",invite.ticket)
            end
            ui.Separator()
        end
        text(pale,"Coordinators")
        hint("Choose a rotation in Setup. Distribute hotkeys to your raid through Hidden UCS. Return here to set permissions.")
        text(pale,"Healers")
        hint("Review the sender in Sync and choose Follow live changes when accepting the plan. Regular calls can still use raid or group chat.")
        if button("Open distribution",180,"blue",not s.configured) then u.sync("Distribute") end
        ui.SameLine()
        if button("Review offers",146) then u.sync("Inbox") end
        ui.SameLine()
        if button("UCS channel",138) then u.sync("UCS channel") end
    end
    local function validTank(s,v,key,name)
        local who=s.roster and s.roster[name:lower()]
        return who and who.present and not who.dead and who.name==name
            and name:lower()~=(v.target or ""):lower() and name:lower()~=(v.second or ""):lower()
            and (key=="target" or (v.second and v.second~=""))
    end
    local function planReview(v,action,delta,old,new)
        pending={action=action,token=v.token,value=delta,old=old,new=new}
        notice=nil
    end
    local function tank(s,v,scale)
        local pair=v.second and v.second~=""
        if pair then
            if button("First tank",130,field=="target" and "blue" or nil) then field,candidate="target","" end
            ui.SameLine()
            if button("Second tank",130,field=="second" and "blue" or nil) then field,candidate="second","" end
        else field="target" end
        local title=field=="second" and "Second tank" or pair and "First tank" or "Tank"
        text(dim,"Current")
        at(110) text(pale,title.."   /   "..v[field])
        if not v.canTank then hint("Tank changes unavailable. "..reason(v)) return end
        text(dim,"New tank")
        at(110)
        ui.SetNextItemWidth(238*scale)
        if ui.BeginCombo("##liveTank",candidate~="" and candidate or "Choose raid member") then
            local names={}
            for _,who in pairs(s.roster or {}) do
                if validTank(s,v,field,who.name) then names[#names+1]=who.name end
            end
            table.sort(names)
            for _,name in ipairs(names) do
                if ui.Selectable(name,name==candidate) then candidate=name end
            end
            if #names==0 then text(dim,"No eligible raid members") end
            ui.EndCombo()
        end
        ui.SameLine()
        local current=s.current or ""
        if button("Use my target",154,nil,not validTank(s,v,field,current)) then candidate=current end
        hint("Select a raid member in your zone. This changes the planned tank for future presses without targeting or casting.")
        if button("Review change",164,"blue",s.preview or not validTank(s,v,field,candidate)) then
            planReview(v,"adjust",{field=field,value=candidate},title.."   /   "..v[field],title.."   /   "..candidate)
        end
    end
    -- Use whole milliseconds here, as the controller does. Fractional gaps in
    -- a continuous chain may otherwise appear just outside the accepted range.
    local function ms(value) return math.floor(value*1000+0.5) end
    local function timingPreview(v,value)
        local delta=ms(value)-ms(v.delay)
        local low=ms(v.minGap or v.delay)+delta
        local high=ms(v.maxGap or v.delay)+delta
        local valid=low>=500 and high<=60000
        local span=gap(low/1000)..(low==high and "" or " to "..gap(high/1000))
        local cycle=v.cycle and v.count and ("      Cycle   "..gap(v.cycle).." to "..gap((ms(v.cycle)+v.count*delta)/1000)) or ""
        text(valid and blue or gold,("Each gap   %+gs      New gaps   %s"):format(delta/1000,span)..cycle)
        if not valid then
            text(gold,"Every gap must stay between 0.5 and 60 seconds. Adjust the first gap.")
        elseif v.preset=="No downtime CCH" and ms(value)~=ms(v.baseDelay) then
            text(gold,"This overrides the no-downtime cycle. Check cast and reuse times for each healer.")
        elseif delta<0 then
            text(gold,"A shorter cycle may leave spells unavailable. Verify spell timing before sending.")
        end
        return valid
    end
    local function delay(s,v,scale)
        if not v.timed then hint("A call relay has no timed handoff to change.") return end
        text(pale,(v.preset or "Timed rotation").."       /       Original gap   "..gap(v.baseDelay).."       /       Cycle   "..gap(v.cycle))
        if v.warning and v.warning~="" then text(gold,v.warning) end
        if not v.canDelay then hint("Delay changes unavailable. "..reason(v)) return end
        text(dim,"New gap (s)")
        at(118)
        ui.SetNextItemWidth(112*scale)
        seconds=ui.InputText("##liveSeconds",seconds,10)
        for _,delta in ipairs({-0.1,0.1}) do
            ui.SameLine()
            if button(delta<0 and "-0.1 s" or "+0.1 s",84) then
                seconds=("%.1f"):format(math.max(0.5,math.min(60,(tonumber(seconds) or v.delay)+delta)))
            end
        end
        hint("Enter 0.5 to 60 seconds in tenths. Each gap shifts by the same amount, starting at the next handoff. Your current turn continues.")
        local value=(seconds:match("^%d+$") or seconds:match("^%d*%.%d$")) and tonumber(seconds)
        local valid=value and value>=0.5 and value<=60 and value~=v.delay
        if valid then
            valid=timingPreview(v,value)
        elseif seconds~="" then text(gold,"Choose a different first gap within the range.") end
        if button("Review change",164,"blue",s.preview or not valid) then
            planReview(v,"adjust",{field="delay",value=value},"First gap   /   "..gap(v.delay),"First gap   /   "..gap(value))
        end
    end
    local function validNames(s,v,names)
        if #names>110 or not names:match("^%s*[A-Za-z]") or not names:match("[A-Za-z]%s*$")
            or names:find(",%s*,") or names:find("[A-Za-z] +[A-Za-z]") or names:find("[^A-Za-z, ]") then return false end
        local count,seen=0,{}
        for name in names:lower():gmatch("[a-z]+") do
            if #name>32 or not s.roster[name] or seen[name] or name==v.coordinator:lower() then return false end
            count=count+1
            seen[name]=true
        end
        return count>0 and count<=3
    end
    local downtimeHelp="Death, linkdead or 15s without contact while zoning or disconnected. Normal access returns on reconnect."
    local function permissions(s,v,scale)
        text(blue,"CURRENT   /   "..allowed(v))
        ui.TextWrapped(rule(v))
        if not v.canManage then
            hint("Only the connected coordinator can change permissions.")
            if v.failover then hint(downtimeHelp) end
            return
        end
        if not policy then
            policy={access=v.access,delegates=v.delegates or "",failover=v.failover,allowTank=v.allowTank,allowDelay=v.allowDelay}
        end
        local c=policy
        text(dim,"Who can adjust")
        at(148)
        local choice=combo("liveAccess",accessNames[c.access],choices,241)
        for key,label in pairs(accessNames) do if label==choice then c.access=key end end
        local valid=true
        if c.access=="Delegates" then
            text(dim,"Delegates")
            at(148)
            ui.SetNextItemWidth(446*scale)
            c.delegates=ui.InputText("##liveDelegates",c.delegates,112)
            valid=validNames(s,v,c.delegates)
            text(valid and dim or gold,"List up to three other raid members, separated by commas.")
        end
        if c.access~="Everyone" then
            c.failover=ui.Checkbox("Allow any raid member during coordinator downtime",c.failover)
            hint(downtimeHelp)
        end
        c.allowTank=ui.Checkbox("Allow tank changes",c.allowTank)
        ui.SameLine()
        c.allowDelay=ui.Checkbox("Allow delay changes",c.allowDelay)
        local changed=c.access~=v.access or (c.access=="Delegates" and c.delegates~=v.delegates)
            or (c.access~="Everyone" and c.failover~=v.failover) or c.allowTank~=v.allowTank or c.allowDelay~=v.allowDelay
        if button("Review permissions",192,"blue",s.preview or not valid or not changed) then
            local values={access=c.access,delegates=c.access=="Delegates" and c.delegates or "",
                failover=c.access~="Everyone" and c.failover,allowTank=c.allowTank,allowDelay=c.allowDelay}
            planReview(v,"permissions",values,rule(v).."   /   "..allowed(v),rule(values).."   /   "..allowed(values))
        end
    end
    local function canConfirm(s,v)
        if not pending or s.preview or pending.token~=v.token then return false end
        if pending.action=="leaveLive" then return true end
        if s.ucs~="ready" then return false end
        if pending.action=="permissions" then
            return v.canManage and (pending.value.access~="Delegates" or validNames(s,v,pending.value.delegates))
        end
        if pending.value.field=="delay" then return v.canDelay end
        return v.canTank and validTank(s,v,pending.value.field,pending.value.value)
    end
    local function confirm(p,s,v)
        local leave=pending.action=="leaveLive"
        local permission=pending.action=="permissions"
        text(gold,leave and "LEAVE LIVE SESSION" or permission and "REVIEW PERMISSIONS" or "REVIEW LIVE CHANGE")
        if leave then
            if v.canManage then hint("If UCS is available, your team will receive a session end notice.") end
            hint(v.observer and "Your own plan stays unchanged." or
                "Return to your saved tanks and timing. A changed rotation may stop. Check your turn before restarting.")
        else
            ui.TextWrapped("Now     "..pending.old)
            ui.TextWrapped("After    "..pending.new)
            if permission and pending.value.failover then hint(downtimeHelp) end
        end
        local allowedNow=canConfirm(s,v)
        if not leave then
            if pending.value.field=="delay" then allowedNow=timingPreview(v,pending.value.value) and allowedNow end
            hint("Send to "..(s.ucsAudience or "Hidden UCS")..". Only participants following this session apply changes. No spell is cast.")
            if not permission and v.noticeRoute then
                local delta=pending.value
                if delta.reviewed==nil then
                    delta.reviewed=p.sync("previewLive",pending.token,delta) or false
                    delta.announce=type(delta.reviewed)=="string"
                end
                if type(delta.reviewed)=="string" then
                    delta.announce=ui.Checkbox("Announce to "..v.noticeRoute,delta.announce)
                    if delta.announce then ui.TextWrapped(delta.reviewed) end
                else
                    hint("Visible channel unavailable. This change will only go to Lifeline.")
                end
            end
        end
        if not allowedNow then text(gold,"Conditions changed. Cancel and review again.") end
        if button("Cancel",116) then pending=nil return end
        -- Offset confirmation from the review button so a double click cannot submit a change.
        at(425)
        if button(leave and "Confirm leave" or permission and "Confirm permissions" or "Confirm change",213,
            leave and "warn" or "main",not allowedNow) then
            local request=pending
            pending,policy,candidate,seconds=nil,nil,"",""
            p.sync(request.action,request.token,request.value)
        end
    end
    local function render(p,s,scale,requested)
        local v=p.sync and p.sync("live")
        if not v then text(dim,"Live controls need a compatible Lifeline script.") return end
        if not v.active then
            reset()
            inactive(p,s,v)
            return v.message and v.message~="" and v.message or v.reason
        end
        if v.token~=token or s.ucsScope~=scope then
            local stale=pending~=nil
            local currentTab=s.ucsScope==scope and tab
            reset()
            token,scope=v.token,s.ucsScope
            tab=currentTab
            if stale then notice="Session changed. Review again before sending." end
        end
        tab=requested or tab or "Tank"
        info(s,v)
        ui.Separator()
        if pending then confirm(p,s,v)
        else
            for i,label in ipairs({"Tank","Delay","Permissions"}) do
                if i>1 then ui.SameLine() end
                if button(label,i==3 and 131 or 92,tab==label and "blue" or nil) then tab,notice=label,nil end
            end
            at(473)
            if button("Refresh",107,nil,s.preview or s.ucs~="ready") then notice=nil p.sync("refreshLive",v.token) end
            if ui.IsItemHovered() then ui.SetTooltip(v.canManage and "Resend current settings" or "Ask the coordinator for the latest settings") end
            ui.SameLine()
            if button("Leave live",119,"warn",s.preview) then planReview(v,"leaveLive") end
            ui.Separator()
            if tab=="Permissions" then
                permissions(s,v,scale)
                if v.last and v.last~="" then
                    ui.Separator()
                    detail("LAST CHANGE",v.last,blue)
                end
            else
                if tab=="Delay" then delay(s,v,scale) else tank(s,v,scale) end
                recent(v)
            end
        end
        local message=notice or (v.message~="" and v.message) or "Every cast needs a player press."
        return fit(message,742)
    end
    return render,reset
end
