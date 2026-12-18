-- The Modern window owns slot review and pickup. The script only handles plans and chat.
return function(u)
    local button,text,at,combo=u.button,u.text,u.at,u.combo
    local blue,pale,dim,green,gold,violet=u.blue,u.pale,u.dim,u.green,u.gold,u.violet
    local tab,review,saved,feedback,confirmation,trust,follow,seen,plan
    local route,presetRoute,routeChosen,presetChosen,followLive
    local recipient=""
    local selected,names,revision,preview,seenPreset,copyName,showPreset
    local draftMode,draftName,automatic,scope
    local hidden="Hidden UCS"
    local unavailable="Choose route"
    local visibleCalls={Raid="Raid /rsay",Group="Group /gsay"}
    local reason={
        unsupported="Update Hailstone for Hidden UCS, or use Tells.",
        disabled="Check chat and channel command permissions, or choose another route.",
        ["no raid"]="Waiting for a raid leader. Use Named for a separate team.",
        ["not joined"]="Joined only. Join this channel yourself in UCS first.",
        update="Update Hailstone for per-add-on UCS channels.",
        invalid="Check your local settings. Review the channel and save again.",
        off="Check Hidden UCS above on each player's client. The channel is shared.",
        offline="Waiting for the UCS connection. Use Tells if it stays offline.",
        joining="Joining the selected channel. Wait for ready.",
        full="No free UCS slot. Leave one ordinary channel or use Tells.",
        ready="Shared channel. Other subscribers can read data and replies.",
        idle="Waiting for the channel. Try toggling Hidden UCS.",
        unavailable="Hidden UCS unavailable. Try again later or choose another route."
    }
    local function ucsHelp(s)
        return reason[s.ucs or "unsupported"] or reason.unavailable
    end
    local function ucsSwitch(p,s)
        at(523)
        if not s.ucs or s.ucs=="unsupported" or s.ucs=="update" then text(dim,"UCS  /  Update client")
        elseif s.ucs=="disabled" and not s.ucsEnabled then text(dim,"UCS  /  Check permissions")
        else
            local enabled=ui.Checkbox("Hidden UCS",s.ucsEnabled)
            if enabled~=s.ucsEnabled then
                confirmation=nil
                if not s.preview then p.sync("ucs",enabled) end
            end
            if ui.IsItemHovered() then ui.SetTooltip("Enable the selected channel for this character. All listeners can read data.") end
            ui.SameLine()
            text(s.ucs=="ready" and green or dim,s.ucs)
        end
        if ui.IsItemHovered() then ui.SetTooltip(ucsHelp(s)) end
    end
    local function audience(s)
        if s.ucsAudience and s.ucsAudience~="" then return s.ucsAudience end
        return s.ucsMode=="Auto raid" and "Waiting for a raid leader" or "No channel"
    end
    local function resetChannel(s)
        draftMode=s.ucsMode=="Joined only" and "Named" or s.ucsMode or "Auto raid"
        draftName=draftMode=="Named" and s.ucsAudience or ""
        automatic=s.ucsMode~="Joined only"
    end
    local function channelSettings(p,s,scale)
        if not draftMode then resetChannel(s) end
        text(blue,"CHOOSE WHO RECEIVES LIFELINE DATA")
        ui.TextWrapped("All channel members can read shared data. These settings apply only to your character on this server.")
        ui.Separator()
        if not s.ucsCustom or not s.ucs or s.ucs=="unsupported" then text(gold,ucsHelp(s)) return end
        text(dim,"Mode")
        at(120)
        draftMode=combo("ucsMode",draftMode,{"Auto raid","Named"},192)
        ui.SameLine()
        if button("Generate raid channel",215,"blue",s.preview) then
            draftName,draftMode,automatic=p.sync("generate"),"Named",true
        end
        local invalid=false
        if draftMode=="Auto raid" then
            ui.TextWrapped("Quietly join your raid's channel and leave when the raid ends. The name follows the raid leader. A leader change resets hidden turns and offers.")
            text(pale,s.ucsLeader and "Raid leader   "..s.ucsLeader or "Join a raid to connect. No shared channel fallback.")
        else
            ui.TextWrapped("All healers choose Named and enter the same channel. Tell them the name yourself. Never enter a password here.")
            text(dim,"Channel")
            at(120)
            ui.SetNextItemWidth(292*scale)
            draftName=ui.InputText("##ucsName",draftName,65)
            automatic=ui.Checkbox("Auto join & leave quietly",automatic)
            if not automatic then
                ui.TextWrapped("Joined only. Join the channel in UCS yourself first. Membership stays under your control.")
            end
            invalid=#draftName>24 or not draftName:match("^[A-Za-z][A-Za-z0-9]*$")
            if invalid then text(gold,"Use 1-24 letters or digits starting with a letter.") end
        end
        ui.Separator()
        local mode=draftMode=="Named" and not automatic and "Joined only" or draftMode
        local blocked=invalid or s.preview
        local function save(enabled)
            if p.sync("ucsAudience",mode,{name=draftName,enabled=enabled}) then draftMode=nil end
        end
        if button(mode=="Joined only" and "Save & listen" or "Save & join",152,"main",blocked or s.ucs=="disabled") then save(true) end
        ui.SameLine()
        if button("Save only",118,"blue",blocked) then save(false) end
        ui.SameLine()
        if button("Discard",98) then resetChannel(s) end
        text(dim,"Save only turns Hidden UCS off. Saving clears previous UCS offers and stops hidden rotations.")
        text(dim,"Review your hidden hotbuttons after a change. Named channels have no automatic access control.")
    end

    local function routes(api,s)
        local options={"Tells","Raid","Group",hidden}
        if api.chat then
            for _,item in ipairs(api.chat.Filters(1) or {}) do
                if item.id>=12 and item.id<=21
                    and item.name:lower()~=(s.ucsAudience or ""):lower() and item.name:match("^[a-zA-Z0-9_%-]+$") then
                    options[#options+1]=("/%d %s"):format(item.id-11,item.name)
                end
            end
        end
        return options
    end
    local function listed(options,label)
        for _,r in ipairs(options) do if r==label then return r end end
        return ""
    end
    local function shift(nextTab)
        tab,confirmation,review,feedback=nextTab,nil,nil,nil
    end
    local function progress(p,v)
        if button("Stop sharing",140,"warn") then p.sync("cancel") end
        ui.SameLine() text(blue,("%d messages left   /   %s"):format(v.queued,v.route))
        if v.channel then text(dim,"Keep Sync open while the joined channel is verified.") end
    end
    local function showFormats(c)
        if not c.internal then return end
        local lines={}
        for _,row in ipairs(u.macroRows or {}) do
            local line=c[row[3]]
            if line and line~="" then lines[#lines+1]=row[2].."   /   "..line end
        end
        if #lines>0 then
            text(violet,"Custom macro formats   /   Hover to review")
            if ui.IsItemHovered() then ui.SetTooltip(table.concat(lines,"\n")) end
        end
    end
    local function summary(c,cycle)
        local style=c.preset~="" and c.preset or c.style
        text(blue,style)
        at(195) text(pale,c.style=="Call relay" and "Calls only" or c.spell)
        local calls=(c.internal and "Visible   " or "Calls   ")..(visibleCalls[c.channel] or c.channel)
        at(415) text(dim,u.fit(calls,178))
        if ui.IsItemHovered() then ui.SetTooltip(calls) end
        if c.preset~="" and c.style~="Call relay" then at(600) text(blue,("%gs cycle"):format(cycle)) end
        if c.internal then text(blue,"Internal   /   Hidden UCS   /   Lifeline users connect to the same room.") end
        if (c.manual or "")~="" then ui.TextWrapped("Manual macros   /   "..c.manual) end
        showFormats(c)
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
        local options=s.config.internal and {hidden} or routes(api,s)
        if s.config.internal and route~=hidden then route,confirmation=hidden,nil end
        if listed(options,route)=="" then route=unavailable confirmation=nil end
        summary(s.config,v.cycle)
        if v.warning and s.config.preset~="No downtime CCH" then text(gold,v.warning) end
        ui.Separator()
        text(dim,"Slot")
        at(80) text(dim,"Healer")
        at(226) text(dim,"Target")
        at(362) text(dim,"Offset")
        at(460) text(dim,"Next")
        at(610) text(dim,"Response")
        if ui.BeginChild("Recipients",0,148*scale,false) then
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
            progress(p,v)
        else
            text(dim,"Share via")
            at(93)
            local selection=combo("distribution",route,options,184)
            if route~=selection then route,confirmation,routeChosen=selection,nil,true end
            local blocked=route==unavailable or (route==hidden and s.ucs~="ready")
            if blocked then confirmation=nil end
            ui.SameLine()
            if confirmation==v.id then
                if button("Confirm send",142,"main",s.preview) then
                    p.sync("send",route,v.id)
                    confirmation=nil
                end
                ui.SameLine()
                if button("Cancel",90) then confirmation=nil end
            elseif button(v.version and "Redistribute hotkeys" or "Distribute hotkeys",190,"main",v.recipients==0 or s.preview or blocked) then
                confirmation=v.id
            end
            ui.SameLine() text(v.updated and gold or dim,(s.config.internal and "%d Lifeline users   /   %s" or "%d recipients   /   %s"):format(v.recipients,v.id))
            text((blocked or confirmation) and gold or dim,route==unavailable and "Channel changed. Choose a new route before sharing." or
                route==hidden and ucsHelp(s) or route=="Tells" and
                "Send the full plan privately to each listed healer. Replies come back by tell." or
                "Everyone in this channel can read the plan. Only listed healers see an offer.")
        end
        if v.updated then text(gold,"Saved plan changed. Redistribute to collect new replies.") end
        if s.chain and route==hidden and u.openLive then
            if button("Live controls",144,"blue") then u.openLive(s.liveActive and "Permissions" or nil) end
            ui.SameLine()
            text(dim,s.liveActive and "Distributing again shares the saved plan. Review live changes first." or
                "Distribute in a raid to coordinate live tanks and timing.")
        else
            text(dim,"Share via sends the plan. Setup controls checks and visible announcements.")
        end
        text(dim,"Mark ready confirms hotkeys. The opener checks the chain separately with Start.")
    end

    -- Match the public fields actually carried by chat. Never show a local note
    -- in the preview or imply the recipient is accepting an active assignment.
    local function details(item,scale)
        local c=item.config
        if ui.BeginChild("PresetSummary##"..item.id,0,176*scale,true) then
            local chain=c.preset~=""
            local relay=c.style=="Call relay"
            local mode=chain and c.preset or c.style
            text(blue,mode..(chain and not relay and ("    /    %gs cycle"):format(item.cycle) or ""))
            if not relay then ui.TextWrapped("Spell     "..c.spell) end
            local target=c.target~="" and c.target or c.style=="Group heal" and "Your group" or "Selected player"
            ui.TextWrapped("Target     "..target..(c.second~="" and "   /   "..c.second or ""))
            if c.order~="" then ui.TextWrapped((chain and "Order     " or "Healers     ")..c.order) end
            if c.backup~="" then text(violet,"Backup     "..c.backup) end
            if (c.manual or "")~="" then ui.TextWrapped("Manual macros     "..c.manual) end
            showFormats(c)
            if chain and not relay then
                if mode=="No downtime CCH" then
                    ui.TextWrapped(("Cast %gs    /    Recovery %gs    /    Recast %gs    /    Buffer %gs"):
                        format(c.cast,c.recovery,c.recast,c.buffer))
                elseif mode=="Staggered CCH" and c.gaps~="" then
                    ui.TextWrapped("Seconds after each turn     "..c.gaps)
                else
                    local lane=mode=="Paired CCH" and ("    /    Backup lane "..(c.lane==1 and "A" or "B")) or ""
                    text(dim,("%gs between turns"):format(c.interval)..lane)
                end
            end
            ui.TextWrapped(c.internal and "Internal   Hidden UCS     /     Visible calls   "..c.channel or "Call channel     "..c.channel)
        end
        ui.EndChild()
    end
    local function presets(p,s,v,api,scale)
        text(blue,"SHARE A SAVED PRESET")
        text(dim,"Send a reusable copy. Recipients can edit it in Setup before using it.")
        if v.queued>0 then progress(p,v) return end
        if not names or revision~=s.libraryRevision then
            local library=p.library and p.library("list")
            if library and not library.ok then text(gold,library.message) return end
            names,revision,preview,confirmation=library and library.names or {},s.libraryRevision,nil,nil
            if listed(names,selected)=="" then selected=names[1] end
        end
        if not selected then
            text(gold,"Save a named preset in Setup first.")
            return
        end
        text(dim,"Preset")
        at(98)
        local nextName=combo("sharedPreset",selected,names,349)
        if selected~=nextName then selected,preview,confirmation=nextName,nil,nil end
        if not preview then preview=p.sync("previewPreset",selected) end
        if not preview then text(gold,"Open this preset in Setup and check the saved settings.") return end
        details(preview,scale)
        text(dim,"Includes the names above. Private notes, display settings and hotbuttons stay local.")
        local options=preview.config.internal and {hidden} or routes(api,s)
        if preview.config.internal and presetRoute~=hidden then presetRoute,confirmation=hidden,nil end
        if listed(options,presetRoute)=="" then presetRoute,confirmation=unavailable,nil end
        text(dim,"Send via")
        at(98)
        local selection=combo("presetRoute",presetRoute,options,180)
        if presetRoute~=selection then presetRoute,confirmation,presetChosen=selection,nil,true end
        local private=presetRoute=="Tells"
        if private then
            ui.SameLine() text(dim,"Character")
            ui.SameLine()
            ui.SetNextItemWidth(235*scale)
            local nextRecipient=ui.InputText("##presetRecipient",recipient,33)
            if nextRecipient~=recipient then recipient,confirmation=nextRecipient,nil end
        end
        local invalid=presetRoute==unavailable or (private and (not recipient:match("^[A-Za-z]+$") or recipient:lower()==s.me:lower()))
            or (presetRoute==hidden and s.ucs~="ready")
        if invalid then confirmation=nil end
        if confirmation then
            ui.TextWrapped("Send "..preview.name.." to "..(private and recipient or "everyone in "..presetRoute).."?")
            if button("Confirm send",148,"main",s.preview or invalid) then
                p.sync("sendPreset",presetRoute,{name=preview.name,id=preview.id,recipient=recipient})
                confirmation=nil
            end
            ui.SameLine()
            if button("Cancel",90) then confirmation=nil end
        else
            if button("Review share",148,"main",s.preview or invalid) then confirmation=preview.id end
            ui.SameLine()
            text(invalid and gold or dim,presetRoute==unavailable and "Choose another route before sharing." or
                presetRoute==hidden and ucsHelp(s) or private and "Enter another player's name for a private tell." or
                "Everyone in this channel can read the preset.")
        end
        text(dim,"Outside a raid, have recipients set your name in Sync > Inbox.")
    end
    local function receivePreset(p,s,item,scale)
        text(blue,"PRESET FROM   "..item.sender)
        ui.TextWrapped(item.name.."    /    "..item.route.."    /    Verify the sender before saving.")
        details(item,scale)
        text(dim,"Save a new copy in Setup. Your active plan and hotbuttons stay as they are.")
        text(dim,"Save as")
        at(98)
        ui.SetNextItemWidth(349*scale)
        copyName=ui.InputText("##presetCopy",copyName,33)
        if button("Save copy",134,"main",s.preview or copyName=="") then
            p.sync("importPreset",item.ticket,copyName)
        end
        ui.SameLine()
        if button("Dismiss",102,nil,s.preview) then p.sync("dismissPreset",item.ticket) end
        ui.SameLine() text(dim,"Neither action sends a reply.")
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
        if item and v.presetOffer then
            if button("Hotkey offer",148,not showPreset and "blue" or nil) then showPreset=false end
            ui.SameLine()
            if button("Preset offer",148,showPreset and "blue" or nil) then showPreset=true end
        end
        if v.presetOffer and (not item or showPreset) then return receivePreset(p,s,v.presetOffer,scale) end
        if not item then
            text(blue,"RECEIVE HOTKEYS AND PRESETS")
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
            text(dim,"Outside a raid, enter a coordinator for tells, joined channels or Hidden UCS.")
            text(blue,ucsHelp(s))
            text(dim,"Offers expire after three minutes. Use a common language for chat.")
            if s.liveInvite and u.openLive then
                if button("Review live invite",180,"blue") then u.openLive() end
                ui.SameLine() text(violet,"Observer invitation from "..s.liveInvite)
            end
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
            r.role=="Cover" and "Cover one turn on the assigned tank" or
            (r.offset and ("+%gs    /    "):format(r.offset) or "")..(r.next~="" and "Next   "..r.next or "Direct")))
        ui.TextWrapped("Order    "..c.order..(c.backup~="" and "     /     Backup   "..c.backup or ""))
        if c.second~="" then text(pale,"Alternating    "..c.target.."   /   "..c.second) end
        if ui.BeginChild("OfferLines",0,(item.live and 118 or 167)*scale,true) then lines(item.drafts) end
        ui.EndChild()
        if c.internal then
            text(green,"Follow matching calls   /   On for Hidden UCS")
            if item.live then ui.SameLine() end
        elseif c.preset~="" and c.channel~="Silent" then
            follow=ui.Checkbox("Follow matching calls",follow)
            if ui.IsItemHovered() then
                ui.SetTooltip(c.channel=="Tell next" and "Wait for your own tell. Cover stays local."
                    or "Answer the opener's ready check within 60 seconds. Each heal still needs a press.")
            end
            if item.live then ui.SameLine() end
        end
        if item.live then
            followLive=ui.Checkbox("Follow live changes",followLive==true)
            text(gold,"Authorized raid members can change the planned tank and timing. Every heal still needs a press.")
        end
        if follow and c.preset~="" and c.channel~="Silent" then
            text(dim,c.channel=="Tell next" and "Accept replaces your plan. Only the next healer gets a tell. Cover stays local."
                or "Accept replaces your plan. The opener checks everyone, including the backup, before starting.")
        else text(dim,"Accept replaces your plan and resets timing. Save buttons separately.") end
        local blocked=(item.route==hidden or c.channel==hidden or c.internal) and s.ucs~="ready"
        if button("Accept plan",143,"main",s.preview or blocked) and
            p.sync("accept",item.ticket,item.live and {follow=follow,live=followLive==true} or follow) then
            shift("My set")
        end
        ui.SameLine()
        if button("Decline",104,"warn",s.preview) then p.sync("decline",item.ticket) end
        ui.SameLine() text(blocked and gold or dim,blocked and ucsHelp(s) or item.route==hidden and
            "Replies use the shared UCS channel." or "Both reply by tell.")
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
        at(340) text(dim,s.needsCheck and "Mark ready confirms hotkeys. Answer the check separately."
            or s.mode=="Standby" and s.sharedCover and "Standby. Answer cover requests within 10 seconds."
            or s.mode=="Ready" and "Waiting for call. Open Chain to follow the handoff."
            or "Use the display or place your own hotbuttons.")
        if a then
            local blocked=a.route==hidden and s.ucs~="ready"
            if button(a.ready and "Resend ready" or "Mark ready",143,"blue",s.preview or blocked) then p.sync("ready",a.ticket) end
            ui.SameLine()
            text(blocked and gold or a.ready and green or dim,blocked and ucsHelp(s) or
                a.ready and "Hotkey confirmation sent. The chain has its own ready check." or a.route==hidden and "Send readiness via shared UCS to "..a.sender.."." or
                "Tell "..a.sender.." you are set to use the display or hotbar.")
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
    return function(p,s,api,scale,requested,presetName)
        local v=p.sync("view")
        if not v then return end
        -- A lost UCS connection must not turn a reviewed send into visible chat.
        if not route then route,presetRoute="Tells","Tells" end
        if s.ucsEnabled and (s.ucsCustom or s.ucsIssue or s.ucs=="ready") then
            if not routeChosen and route~=hidden then route,confirmation=hidden,nil end
            if not presetChosen and presetRoute~=hidden then presetRoute,confirmation=hidden,nil end
        end
        if scope~=s.ucsScope then
            scope=s.ucsScope
            draftMode,confirmation,review,saved,feedback=nil,nil,nil,nil,nil
        end
        if plan~=s.revision then
            plan,review,saved,feedback,confirmation=s.revision,nil,nil,nil,nil
        end
        if not tab then shift(s.configured and "Distribute" or "Inbox") end
        if v.offer and seen~=v.offer.ticket then
            seen,follow,showPreset,followLive=v.offer.ticket,v.offer.config.internal or s.config.follow,false,v.offer.live==true
            shift("Inbox")
        elseif not v.offer then seen=nil end
        if v.presetOffer and seenPreset~=v.presetOffer.ticket then
            seenPreset,copyName,showPreset=v.presetOffer.ticket,v.presetOffer.name,true
            shift("Inbox")
        elseif not v.presetOffer then seenPreset=nil end
        if requested then
            shift(requested)
            if requested=="Presets" then selected,names=presetName,nil end
        end
        if v.channel then p.sync("channel",listed(routes(api,s),v.channel)) end
        for i,label in ipairs({"Distribute","Inbox","My set","Presets","UCS channel"}) do
            if i>1 then ui.SameLine() end
            if button(label,i==5 and 110 or 93,tab==label and "blue" or nil) then shift(label) end
        end
        ucsSwitch(p,s)
        ui.Separator()
        if s.ucsMode then
            text(s.ucs=="ready" and green or dim,s.ucsMode.."   /   "..audience(s))
            if s.ucsIssue or tab=="UCS channel" then ui.TextWrapped(ucsHelp(s)) end
        end
        if tab=="UCS channel" then channelSettings(p,s,scale)
        elseif tab=="Distribute" then distribute(p,s,v,api,scale)
        elseif tab=="Inbox" then inbox(p,s,v,scale)
        elseif tab=="Presets" then presets(p,s,v,api,scale)
        else mySet(p,s,v,api,scale) end
        return v.message
    end
end
