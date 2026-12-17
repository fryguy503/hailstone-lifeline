-- The Modern window owns slot review and pickup. The script only handles plans and chat.
return function(u)
    local button,text,at,combo=u.button,u.text,u.at,u.combo
    local blue,pale,dim,green,gold,violet=u.blue,u.pale,u.dim,u.green,u.gold,u.violet
    local tab,review,saved,feedback,confirmation,trust,follow,seen,plan
    local route="Tells"

    local function routes(api)
        local options={"Tells","Raid","Group"}
        if api.chat then
            for _,item in ipairs(api.chat.Filters(1) or {}) do
                if item.id>=12 and item.id<=21 and item.name:match("^[a-zA-Z0-9_%-]+$") then
                    options[#options+1]=("/%d %s"):format(item.id-11,item.name)
                end
            end
        end
        return options
    end
    local function joined(options,label)
        for _,r in ipairs(options) do if r==label then return r end end
        return ""
    end
    local function shift(nextTab)
        tab,confirmation,review,feedback=nextTab,nil,nil,nil
    end
    local function summary(c,cycle)
        local style=c.preset~="" and c.preset or c.style
        text(blue,style)
        at(195) text(pale,c.style=="Call relay" and "Calls only" or c.spell)
        at(415) text(dim,"Calls   "..c.channel)
        if c.preset~="" and c.style~="Call relay" then at(600) text(blue,("%gs cycle"):format(cycle)) end
        if style=="No downtime CCH" then
            text(dim,("Cast %gs    /    Recovery %gs    /    Recast %gs    /    Buffer %gs    /    Verify local timing"):
                format(c.cast,c.recovery,c.recast,c.buffer))
        elseif style=="Staggered CCH" then
            ui.TextWrapped("Gaps    "..(c.gaps~="" and c.gaps or c.interval.."s"))
        elseif style=="Paired CCH" then
            text(dim,("Odd / even lanes    /    %gs per handoff    /    Backup follows lane %s"):
                format(c.interval,c.lane==1 and "A" or "B"))
        end
    end
    local function distribute(p,s,v,api,scale)
        if not s.configured then text(dim,"Save a plan in Setup to distribute hotkeys.") return end
        local options=routes(api)
        if joined(options,route)=="" then route="Tells" confirmation=nil end
        summary(s.config,v.cycle)
        if v.warning and s.config.preset~="No downtime CCH" then text(gold,v.warning) end
        ui.Separator()
        text(dim,"Slot")
        at(80) text(dim,"Healer")
        at(226) text(dim,"Target")
        at(362) text(dim,"Offset")
        at(460) text(dim,"Next")
        at(610) text(dim,"Response")
        if ui.BeginChild("Recipients",0,167*scale,false) then
            for _,r in ipairs(v.rows) do
                local tint=r.status=="Ready" and green or r.status=="Accepted" and blue or
                    (r.status=="Declined" or r.status=="Needs update") and gold or dim
                text(r.role=="Cover" and violet or blue,r.role)
                at(80) text(pale,r.name)
                at(226) text(dim,r.target)
                at(362) text(dim,r.offset and ("+%gs"):format(r.offset) or "--")
                at(460) text(pale,r.role=="Cover" and "By turn" or r.next)
                at(610) text(tint,r.status)
            end
        end
        ui.EndChild()
        ui.Separator()
        if v.queued>0 then
            if button("Stop sharing",140,"warn") then p.sync("cancel") end
            ui.SameLine() text(blue,("%d messages left   /   %s"):format(v.queued,v.route))
            if v.channel then text(dim,"Keep Sync open while the joined channel is verified.") end
        else
            text(dim,"Share via")
            at(93)
            local selection=combo("distribution",route,options,184)
            if route~=selection then route,confirmation=selection,nil end
            ui.SameLine()
            if confirmation==v.id then
                if button("Confirm send",142,"main",s.preview) then
                    p.sync("send",route,v.id)
                    confirmation=nil
                end
                ui.SameLine()
                if button("Cancel",90) then confirmation=nil end
            elseif button(v.version and "Redistribute hotkeys" or "Distribute hotkeys",190,"main",v.recipients==0 or s.preview) then
                confirmation=v.id
            end
            ui.SameLine() text(v.updated and gold or dim,("%d recipients   /   %s"):format(v.recipients,v.id))
            text(confirmation and gold or dim,route=="Tells" and
                "Send the full plan privately to each listed healer. Replies come back by tell." or
                "Everyone in this channel can read the plan. Only listed healers see an offer.")
        end
        if v.updated then text(gold,"Saved plan changed. Redistribute to collect new replies.") end
        text(dim,"Ready is confirmed by each healer. It does not verify placement or spell readiness.")
    end

    local function lines(list)
        for _,d in ipairs(list) do
            text(blue,d.label)
            at(190) text(green,d.line)
            if d.effect~="" then text(pale,d.effect) end
            if d.chat~="" then ui.TextWrapped(d.chat) end
        end
    end
    local function inbox(p,s,v,scale)
        local item=v.offer
        if not item then
            text(blue,"RECEIVE HOTKEYS")
            text(dim,"Accept offers from your raid or group chat. To receive from someone else, enter their name.")
            text(dim,"A name restricts all offers to that coordinator until you clear it.")
            trust=trust or v.trusted
            ui.SetNextItemWidth(203*scale)
            trust=ui.InputText("##coordinator",trust,33)
            ui.SameLine()
            if button("Set coordinator",159,"blue") then p.sync("trust",trust) end
            ui.SameLine()
            if button("Clear",84) then trust="" p.sync("trust","") end
            text(pale,v.trusted=="" and "Listening to raid members and group chat" or "Only listening to "..v.trusted)
            ui.Separator()
            text(dim,"Ask the coordinator to share. Tells and joined channels require a raid member or a set name.")
            text(dim,"Offers expire after three minutes. Use a common language for chat.")
            if v.accepted then text(green,"Current set from "..v.accepted.sender.."   /   "..v.accepted.id) end
            return
        end
        local c=item.config
        text(gold,"FROM   "..item.sender.."    /    "..item.route.."    /    "..item.id)
        at(421) text(dim,"Verify the sender before accepting.")
        summary(c,item.cycle)
        if c.style~="Call relay" then
            local gems,matched={item.spell},false
            for _,gem in ipairs(s.gems) do
                if gem~=item.spell then gems[#gems+1]=gem end
                if gem==c.spell then matched=true end
            end
            text(dim,"My spell")
            at(80)
            local choice=combo("localSpell",c.spell,gems,243)
            if choice~=c.spell then p.sync("spell",item.ticket,choice) return end
            ui.SameLine()
            text(matched and green or gold,matched and "Memorized" or "Check gem")
            ui.SameLine()
            text(dim,"Proposed   "..item.spell)
        end
        local r=item.slot
        text(violet,("%s    %s    /    %s    /    %s"):format(r.role,s.me,r.target,
            r.role=="Cover" and "Target and next call follow the covered turn" or
            (r.offset and ("+%gs    /    "):format(r.offset) or "")..(r.next~="" and "Next   "..r.next or "Direct")))
        ui.TextWrapped("Order    "..c.order..(c.backup~="" and "     /     Backup   "..c.backup or ""))
        if c.second~="" then text(pale,"Alternating    "..c.target.."   /   "..c.second) end
        if ui.BeginChild("OfferLines",0,177*scale,true) then lines(item.drafts) end
        ui.EndChild()
        if c.preset~="" and c.channel~="Silent" then
            follow=ui.Checkbox("Follow matching handoff calls",follow)
            ui.SameLine()
        end
        text(dim,"Accept replaces your plan and resets timing.")
        if button("Accept plan",143,"main",s.preview) and p.sync("accept",item.ticket,follow) then
            shift("My set")
        end
        ui.SameLine()
        if button("Decline",104,"warn",s.preview) then p.sync("decline",item.ticket) end
        ui.SameLine() text(dim,"Both reply by tell. Saving buttons is a separate step.")
    end
    local function localDrafts(p)
        local all={}
        for _,kind in ipairs({"heal","skip","sos"}) do
            local d=p.draft(kind)
            if d then all[#all+1]=d end
        end
        return all
    end
    local function mySet(p,s,v,api,scale)
        if not s.configured then text(dim,"Accept an offer or save a plan first.") return end
        local list=localDrafts(p)
        local a=v.accepted
        text(blue,(a and ("FROM   "..a.sender) or "LOCAL PLAN").."    /    "..(a and a.id or v.id))
        at(340) text(dim,"Use the display or place your own hotbuttons.")
        if a then
            if button(a.ready and "Resend ready" or "Mark ready",143,"blue",s.preview) then p.sync("ready",a.ticket) end
            ui.SameLine()
            text(a.ready and green or dim,a.ready and "Ready reply requested." or "Tell "..a.sender.." you are set to use the display or hotbar.")
        end
        if ui.BeginChild("LocalLines",0,178*scale,true) then lines(list) end
        ui.EndChild()
        if saved then
            text(dim,"Pick up each social and place it in an empty hotbar slot yourself.")
            for i,d in ipairs(saved) do
                if i>1 then ui.SameLine() end
                if button(("Pick up %d   /   %s"):format(d.slot+1,d.label),225,"blue",s.preview) then
                    feedback=u.social.pickup(api,d)
                end
            end
            if button("Review again",143) then saved,feedback=nil,nil end
        elseif review then
            for i,d in ipairs(review) do
                if i>1 then at(8+240*(i-1)) end
                text(d.reused and green or gold,("%s %d   /   %s"):format(d.reused and "Reuse" or "Empty",d.slot+1,d.label))
            end
            if button("Confirm set",147,"main",s.preview) then
                local ok
                ok,feedback=u.social.saveSet(api,review,localDrafts(p))
                if ok then saved=review end
                review=nil
            end
            ui.SameLine()
            if button("Cancel",90) then review=nil end
        else
            if button("Review hotkey set",182,"main",s.preview or #list==0) then
                review,feedback=u.social.reviewSet(api,list)
            end
            ui.SameLine() text(dim,"Reuse identical socials. Write new buttons only to empty slots.")
        end
        if feedback then text(gold,feedback) end
    end
    return function(p,s,api,scale,requested)
        local v=p.sync("view")
        if not v then return end
        if plan~=s.revision then
            plan,review,saved,feedback,confirmation=s.revision,nil,nil,nil,nil
        end
        if not tab then shift(s.configured and "Distribute" or "Inbox") end
        if requested then shift(requested) end
        if v.offer and seen~=v.offer.ticket then
            seen,follow=v.offer.ticket,s.config.follow
            shift("Inbox")
        elseif not v.offer then seen=nil end
        if v.channel then p.sync("channel",joined(routes(api),v.channel)) end
        for i,label in ipairs({"Distribute","Inbox","My set"}) do
            if i>1 then ui.SameLine() end
            if button(label,119,tab==label and "blue" or nil) then shift(label) end
        end
        at(412)
        text(dim,"HOTKEY SYNC    /    "..s.me)
        ui.Separator()
        if tab=="Distribute" then distribute(p,s,v,api,scale)
        elseif tab=="Inbox" then inbox(p,s,v,scale)
        else mySet(p,s,v,api,scale) end
        return v.message
    end
end
