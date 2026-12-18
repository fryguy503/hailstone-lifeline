-- Setup edits a private draft across tab changes. Saving a preset is separate from activating a plan.
return function(u)
    local button,text,at,combo,draw=u.button,u.text,u.at,u.combo,u.draw
    local blue,pale,dim,green,gold,violet=u.blue,u.pale,u.dim,u.green,u.gold,u.violet
    local step,scale,edit,base,revision,source,title,notice,confirm
    local shelf,picked,loaded,cache,preview,rename,selectedHealer,returnStep,formatStep
    local rotation={
        {"Even CCH","Even spacing","Leave the same gap after each healer."},
        {"No downtime CCH","No downtime","Fit all turns into one spell reuse cycle."},
        {"Staggered CCH","Custom gaps","Give each healer a different wait."},
        {"Paired CCH","Two lanes","Split odd and even turns into two teams."},
        {"Alternating tanks","Alternate tanks","Switch tanks after each turn."},
        {"Call relay","Calls only","Pass the turn without casting a spell."}
    }
    local direct={
        {"Fast tank","Tank heal","Target one named tank on each press."},
        {"Group heal","Group heal","Heal your group and keep your target."},
        {"Spot heal","Spot heal","Heal the player you have targeted."},
        {"HoT","Heal over time","Apply a lasting heal to the selected player."},
        {"Cure","Cure","Use a cure on the selected player."}
    }
    local function copy(c)
        local result={}
        for key,value in pairs(c) do result[key]=value end
        return result
    end
    local function same(a,b)
        if not a or not b then return false end
        for k,v in pairs(a) do if tostring(v)~=tostring(b[k]) then return false end end
        return true
    end
    local function go(index)
        if index==5 and step~=5 then returnStep=step end
        if index==6 and (step==2 or step==3) then formatStep=step end
        step,notice,confirm=index,nil,nil
    end
    local function reset(c,name)
        edit,base,source,title=copy(c),copy(c),name,name or ""
        cache,selectedHealer=nil,nil
        go(1)
    end
    local function inspect(p,c)
        if not same(c,cache) then
            cache,preview=copy(c),p.schedule(c)
        end
        return preview
    end
    local function refresh(p,chosen)
        shelf=p.library("list")
        picked,loaded,rename=nil,nil,nil
        if not shelf.ok then notice=shelf.message return end
        local name=shelf.names[1]
        for _,v in ipairs(shelf.names) do if v==chosen then name=v end end
        if name then
            local result=p.library("load",name)
            if result.ok then picked,loaded,rename=result.name,result.config,result.name
            else notice=result.message end
        end
    end
    local function heading(label)
        ui.PushFont(5,20)
        text(pale,label)
        ui.PopFont()
    end
    local function hint(label)
        u.color("Text",dim)
        ui.TextWrapped(label)
        ui.PopStyleColor()
    end
    local function input(key,value,width,length)
        ui.SetNextItemWidth(width*scale)
        return (ui.InputText("##"..key,tostring(value or ""),length or 241))
    end
    local function field(label,key,width,length)
        text(pale,label)
        at(120)
        edit[key]=input(key,edit[key],width,length)
    end
    local function isChain(c) return c.preset~="" end
    local function isTank(c) return isChain(c) or c.style=="Fast tank" end
    local function isRelay(c) return c.style=="Call relay" end
    local function choose(p,item,chain)
        if chain then
            edit=p.preset(edit,item[1])
        else
            edit.style,edit.preset,edit.gaps,edit.interval=item[1],"","",3
            edit.internal,edit.manual=false,""
            if edit.channel=="Tell next" or edit.channel=="Hidden UCS" then edit.channel="Silent" end
        end
        notice=nil
    end
    local function style(p)
        heading("How do you want to heal?")
        local chain=isChain(edit)
        if button("Take turns",158,chain and "blue" or nil) and not chain then
            choose(p,rotation[1],true)
        end
        ui.SameLine()
        if button("On demand",158,not chain and "blue" or nil) and chain then
            choose(p,direct[1],false)
        end
        chain=isChain(edit)
        if chain then hint("Complete Heal chains (CCH) give each healer a turn.")
        else hint("Press once when a player needs help. No turn order or timer.") end
        for _,item in ipairs(chain and rotation or direct) do
            local active=item[1]==(chain and edit.preset or edit.style)
            local x,y=ui.GetCursorScreenPos()
            local w=ui.GetContentRegionAvail()
            local hit=ui.InvisibleButton("##style_"..item[1],w,35*scale,ui.ButtonFlags.EnableNav)
            local hover=ui.IsItemHovered() or ui.IsItemFocused()
            local shade=active and {0.11,0.24,0.37} or hover and {0.14,0.20,0.28} or {0.081,0.112,0.163}
            ui.DrawRectFilled(x,y,x+w,y+35*scale,shade[1],shade[2],shade[3],1,5*scale)
            ui.DrawCircle(x+16*scale,y+17*scale,6*scale,0.48,0.78,1,1,1.4*scale)
            if active then ui.DrawCircleFilled(x+16*scale,y+17*scale,3*scale,0.48,0.78,1,1) end
            draw(x+31*scale,y+10*scale,active and blue or pale,item[2],15)
            draw(x+158*scale,y+10*scale,active and pale or dim,item[3],14)
            if hit and not active then choose(p,item,chain) end
        end
    end

    local function withoutSelected()
        local names,marked={},false
        for who in (edit.manual or ""):gmatch("[^,%s]+") do
            if who:lower()==selectedHealer:lower() then marked=true
            else names[#names+1]=who end
        end
        return names,marked
    end
    local function formatButton()
        if button("Macro formats",144,"blue") then go(6) end
        if ui.IsItemHovered() then ui.SetTooltip("Edit the calls Lifeline recognizes from manual healers on this plan.") end
    end
    local function manualHealers()
        if not edit.internal and (edit.manual or "")=="" then return end
        field("Manual names","manual",211)
        if selectedHealer then
            local names,marked=withoutSelected()
            ui.SameLine()
            local flag=ui.Checkbox("Flag selected",marked)
            if ui.IsItemHovered() then ui.SetTooltip("Uses a manual macro   /   "..selectedHealer) end
            if flag~=marked then
                if flag then names[#names+1]=selectedHealer end
                edit.manual=table.concat(names,", ")
            end
        end
        hint("Flag healers without Lifeline. Each lane needs a Lifeline player. The backup also needs Lifeline.")
        if edit.internal then
            formatButton()
            ui.SameLine()
            text(dim,"Edit handoffs and ready replies.")
        end
    end
    local function roster(s,chain)
        field(chain and "Turn order" or "Share with","order",269)
        local names,order,inOrder={},{},{}
        for who in edit.order:gmatch("[^,%s]+") do
            order[#order+1]=who
            inOrder[who:lower()]=true
        end
        for _,row in pairs(s.roster) do
            if row.name and not inOrder[row.name:lower()] then names[#names+1]=row.name end
        end
        table.sort(names)
        ui.SameLine()
        local add=combo("append","Add +",names,80)
        if add~="Add +" then
            edit.order=edit.order=="" and add or edit.order..", "..add
            selectedHealer=add
        end
        if not chain then
            hint("Optional. Add names for hotkey distribution, separated by commas.")
            return
        end
        hint(edit.preset=="Paired CCH" and "Enter at least four names. Odd slots join A and even slots join B." or
            edit.preset=="Alternating tanks" and "Use an even number of names. Odd slots heal the first tank." or
            "Separate names with commas. The first healer starts each round.")
        if #order>0 and add=="Add +" then
            if not selectedHealer or not inOrder[selectedHealer:lower()] then selectedHealer=order[1] end
            text(pale,"Move healer")
            at(120)
            selectedHealer=combo("move",selectedHealer,order,122)
            local index=1
            for i,who in ipairs(order) do if who:lower()==selectedHealer:lower() then index=i break end end
            ui.SameLine()
            local up=button("Up",54,nil,index==1)
            ui.SameLine()
            local down=button("Down",65,nil,index==#order)
            ui.SameLine()
            if button("Remove",91) then
                table.remove(order,index)
                local keep=withoutSelected()
                edit.manual=table.concat(keep,", ")
                selectedHealer=nil
                edit.order=table.concat(order,", ")
            elseif up or down then
                local other=index+(up and -1 or 1)
                order[index],order[other]=order[other],order[index]
                edit.order=table.concat(order,", ")
            end
        end
        field("Backup","backup",168,33)
        ui.SameLine() text(dim,"Optional, outside the order")
        manualHealers()
    end
    local function team(s)
        local chain=isChain(edit)
        heading(chain and "Who heals, and in what order?" or "Set up your manual heal")
        if not isRelay(edit) then
            field("Spell","spell",192,81)
            ui.SameLine()
            local choice=combo("gem","Memorized spells",s.gems,158)
            if choice~="Memorized spells" then edit.spell=choice end
            if edit.style=="Group heal" then hint("Pick a group spell. Your current target will stay selected.")
            elseif isTank(edit) then hint("Choose a memorized heal or type its exact name to plan ahead.")
            else hint("Use a single-target spell. Select a player before each press.") end
        end
        if isTank(edit) then
            field(edit.preset=="Alternating tanks" and "First tank" or "Tank name","target",192,33)
            ui.SameLine()
            if button("Use my target",158,nil,s.current=="") then edit.target=s.current end
            if ui.IsItemHovered() then ui.SetTooltip("Fills the tank name from your selected player.") end
            if edit.preset=="Alternating tanks" then field("Second tank","second",192,33) end
        end
        roster(s,chain)
        ui.Separator()
        text(violet,"Private assignment notes")
        field("Groups","groups",357)
        field("Other duties","other",357)
    end

    local hidden="Hidden UCS"
    local routes={hidden,"Use visible chat"}
    local function usesUcs(c) return c.channel==hidden or c.internal end
    local function visible(c) return c.channel==hidden and "Off" or c.channel end
    local function channels(s,api,chain)
        local choices={}
        for _,v in ipairs(s.channels) do
            if (chain or (v~="Tell next" and v~=hidden)) and (not isRelay(edit) or v~="Silent") then
                choices[#choices+1]=v==hidden and "Off" or v
            end
        end
        local joined={}
        for _,row in ipairs(u.rooms(api,s.ucsAudience)) do
            choices[#choices+1]=row.name
            joined[row.name:lower()]=row.number
        end
        text(pale,chain and "Visible calls" or "Call channel")
        at(120)
        local choice=combo("channel",visible(edit),choices,211)
        local wasHidden=edit.channel==hidden
        edit.channel=choice=="Off" and hidden or choice
        if edit.channel:sub(1,1)=="@" then
            local number=joined[edit.channel:lower()]
            if number then
                ui.SameLine()
                text(blue,"Here   /"..number)
                if ui.IsItemHovered() then ui.SetTooltip(edit.channel.." uses /"..number.." on this client. Each player has their own number.") end
            else text(gold,"Join "..edit.channel:sub(2).." and check /list before calling.") end
        elseif not chain then
            hint(choice=="Silent" and "Only you see the action. SOS is disabled." or "Your heal is announced on this channel.")
        end
        if not chain then return end
        local manual=choice=="Silent" or choice=="Tell next"
        if manual then
            edit.internal=false
            hint(choice=="Silent" and "No chat or SOS. Use Called to advance locally. Off keeps Hidden UCS active."
                or "Only the next healer receives a tell. Arrange backup manually.")
        else
            text(pale,"Internal")
            at(120)
            if edit.channel==hidden then
                edit.internal=false
                if not wasHidden then edit.follow=true end
                text(blue,hidden)
            else
                edit.internal=combo("internal",(wasHidden or edit.internal) and hidden or routes[2],routes,156)==hidden
                if edit.internal then edit.follow=true end
            end
            if usesUcs(edit) then
                ui.SameLine()
                text(s.ucs=="ready" and green or gold,s.ucs or "unsupported")
                if s.ucs~="ready" then
                    text(gold,"Open Sync > UCS channel to connect before starting.")
                else
                    text(dim,"Shared room   /   "..(s.ucsAudience or ""))
                end
                hint(edit.internal and "Hidden UCS handles checks and timing. Visible calls keep other players informed."
                    or "Checks and calls stay in the shared UCS room. No visible announcements.")
            else
                hint("Checks and handoffs use visible chat. Ready replies go by tell to the opener.")
            end
        end
        if edit.internal then
            text(green,"Follow matching calls   /   On for Hidden UCS")
            ui.SameLine()
            formatButton()
            if (edit.manual or "")~="" then hint("Manual healers also get a visible ready prompt. See Assignments for macros.") end
        elseif choice~="Silent" then
            edit.follow=ui.Checkbox("Follow matching calls",edit.follow)
            if not edit.follow then hint("Start locally. Incoming handoffs and cover requests are ignored.")
            elseif choice=="Tell next" then hint("The opener presses Start. Each healer waits for a tell.") end
        end
        if not manual and edit.follow then
            hint(usesUcs(edit) and "The opener can use Test comms on Chain before pressing Start."
                or "The opener presses Start. Everyone else answers within 60 seconds.")
        end
    end
    local function timing(p,s,api)
        local chain=isChain(edit)
        local timed=chain and not isRelay(edit)
        heading(timed and "When should the next healer go?" or "Who should hear your call?")
        if edit.preset=="No downtime CCH" then
            hint("Space turns evenly across one round. Add the cast time, the longer of recovery and recast, and a buffer for lag. All times are in seconds.")
            for i,item in ipairs({{"Cast","cast","Time spent casting."},{"Recovery","recovery","Wait before any spell."},
                {"Recast","recast","Wait to reuse this spell."},{"Buffer","buffer","Extra time for lag per round."}}) do
                local x=({0,106,226,331})[i]
                if i>1 then at(x) end
                ui.BeginGroup()
                text(dim,item[1])
                edit[item[2]]=input(item[2],edit[item[2]],90,9)
                if ui.IsItemHovered() then ui.SetTooltip(item[3]) end
                ui.EndGroup()
            end
            if button("Read gem",116,"blue",s.preview) then
                local t=p.timing(edit.spell)
                if t then
                    edit.cast,edit.recovery,edit.recast=t.cast,t.recovery,t.recast
                    notice="Base times loaded. Check your effective spell speed and recovery."
                else notice="Memorize the exact spell to read its base times." end
            end
            ui.SameLine() text(dim,"Loads base times from your memorized spell.")
            hint("Recovery delays all spells. Recast delays just this spell.")
        elseif timed then
            if edit.preset=="Staggered CCH" then
                field("Gaps (sec)","gaps",211)
                ui.SameLine()
                if button("Fill example",138) then edit.gaps=p.preset(edit,edit.preset).gaps end
                hint("One gap after each name, including the last. Clear for even spacing.")
            end
            if edit.preset~="Staggered CCH" or edit.gaps:match("^%s*$") then
                field("Gap (sec)","interval",88,8)
                ui.SameLine() text(dim,"Time between two turns.")
            end
            if edit.preset=="Paired CCH" then
                text(dim,"Backup lane")
                at(120)
                edit.lane=combo("lane",edit.lane==1 and "A" or "B",{"A","B"},72)=="A" and 1 or 2
                hint("Each lane starts separately. The backup joins checks and cover requests in the selected lane.")
            end
        elseif chain then hint("Press Call next to hand off. Use your usual spell button to heal.")
        else hint("You decide when to press. Choose Silent for a heal without a chat message.") end
        ui.Separator()
        channels(s,api,chain)
    end

    local function saveAs(p,update)
        local result=p.library(update and "update" or "create",title,edit,update and source or nil)
        confirm,notice=nil,result.message
        if result.ok then
            base,source,title=copy(edit),result.name,result.name
            refresh(p,source)
        end
    end
    local function review(p,s)
        local plan=inspect(p,edit)
        heading("Check what one press will do")
        if plan.error then
            text(gold,"This draft needs attention")
            ui.TextWrapped(plan.error)
        else
            local aim=edit.style=="Group heal" and "your group" or isTank(edit) and
                (edit.preset=="Alternating tanks" and "the tank assigned to your turn" or edit.target) or "the selected player"
            if isRelay(edit) then hint("Call the next healer manually. No spell or timer is attached.")
            else
                ui.TextWrapped("Request "..edit.spell.." on "..aim..".")
                local found=false
                for _,v in ipairs(s.gems) do if v:lower()==edit.spell:lower() then found=true end end
                if not found then text(gold,"Memorize this spell before using the heal button.") end
            end
            if isChain(edit) then
                local role="You coordinate this chain. Only the current healer can take a turn."
                local follow=edit.follow and edit.channel~="Silent"
                if s.me:lower()==edit.backup:lower() then
                    role=follow and edit.channel~="Tell next" and ("Answer the ready check. On Standby, reply to Cover within 10 seconds. "
                        ..(isRelay(edit) and "Accept cover takes the turn. Heal separately, then use Call next."
                            or "Cover & Heal casts now. Accept cover lets you cast separately."))
                        or "You are the backup. Arrange cover manually or follow calls on a shared channel."
                end
                local manual,opener={}
                for who in (edit.manual or ""):gmatch("[^,%s]+") do manual[who:lower()]=true end
                for i,name in ipairs(plan.order) do
                    if not opener and not manual[name:lower()] then opener=i end
                    if name:lower()==s.me:lower() then
                        role=("Your turn is %d. Pass to %s."):format(i,plan.order[i%plan.count+1])
                        if manual[name:lower()] then
                            role=role.." You are marked manual. Check Assignments for your macros."
                        elseif follow and edit.channel~="Tell next" then
                            if i==1 then
                                role=role.." Press Start to check readiness. "..(isRelay(edit) and "Use Start chain to open the relay."
                                    or "Start chain begins the countdown. Start & Cast requests the first heal now.")
                            elseif i==opener then
                                role=role.." You run the ready check. Start chain gives "..plan.order[1].." the first manual turn."
                            else role=role.." Answer the ready check and wait for a handoff." end
                        elseif i==1 then role=role.." Press Start to open."
                        elseif follow then role=role.." Wait for your tell." end
                    end
                end
                hint(role)
                if usesUcs(edit) and s.ucs~="ready" then hint("Presses need Hidden UCS. Enable it in Sync or change channels.")
                elseif edit.channel~="Silent" then hint("A press announces the handoff. Check that the spell lands.") end
            end
            if plan.warning then hint(plan.warning) end
        end
        edit.compact=ui.Checkbox("Open compact after saving",edit.compact)
        ui.Separator()
        text(blue,"SAVE FOR LATER")
        if source then
            text(dim,"Editing  /  "..source)
        else hint("Optional. Keep this setup to use again or share with other healers.") end
        local name=input("saveName",title,300,33)
        if title~=name then confirm,notice,title=nil,nil,name end
        ui.SameLine()
        if button(source and "Save a copy" or "Save preset",152,"blue",s.preview or plan.error or title=="") then saveAs(p,false) end
        if source then
            if confirm=="update" then
                if button("Confirm update",154,"main",s.preview or plan.error) then saveAs(p,true) end
                ui.SameLine()
                if button("Cancel",90) then confirm=nil end
            else
                if button("Update preset",157,nil,s.preview or plan.error or title=="") then confirm="update" end
                ui.SameLine()
                if button("Share preset",148,"blue",not same(edit,base) or title~=source or s.preview) then u.share(source) end
            end
        else text(dim,"Use up to 32 characters, such as Friday raid.") end
        hint("Save plan activates this draft and resets the timer. It leaves saved presets alone.")
    end

    local function library(p,s)
        heading("My presets")
        if not shelf.ok then ui.TextWrapped(shelf.message) return end
        text(dim,("%d of 24 saved for %s on this server"):format(#shelf.names,s.me))
        if not picked then
            hint("Save a setup you use often. You can change it for another fight, or send a copy to someone else.")
            if button("Name this draft",170,"blue") then go(4) end
            return
        end
        local name=combo("library",picked,shelf.names,440)
        if name~=picked then go(5) refresh(p,name) end
        text(dim,"Turn order or recipients")
        ui.TextWrapped(loaded.order~="" and loaded.order or "Just you")
        if confirm=="load" then
            text(gold,"Replace your unsaved draft with this preset?")
            if button("Replace draft",142,"main") then reset(loaded,picked) go(2) end
            ui.SameLine()
            if button("Cancel",90) then confirm=nil end
            return
        end
        if button("Edit preset",142,"main") then
            if not same(edit,base) or title~=(source or "") then confirm="load"
            else reset(loaded,picked) go(2) end
        end
        ui.SameLine()
        if button("Share preset",142,"blue",s.preview) then u.share(picked) end
        ui.SameLine()
        if button("Delete",104,"warn",s.preview) then confirm="delete" end
        if confirm=="delete" then
            text(gold,"Delete this preset? Your active plan stays in place.")
            if button("Confirm delete",158,"warn",s.preview) then
                local r=p.library("delete",picked)
                confirm,notice=nil,r.message
                if r.ok then
                    if source==picked then source=nil end
                    refresh(p)
                end
            end
            ui.SameLine()
            if button("Cancel",90) then confirm=nil end
        else
            ui.Separator()
            text(dim,"Preset name")
            rename=input("rename",rename,300,33)
            ui.SameLine()
            if button("Rename",120,nil,s.preview or rename==picked or rename=="") then
                local r=p.library("update",rename,loaded,picked)
                notice=r.message
                if r.ok then
                    if source==picked then source,title=r.name,r.name end
                    refresh(p,r.name)
                    notice="Preset renamed."
                end
            end
            hint("Edit opens a draft. Use Review to update the preset, save a copy or activate it. Sharing leaves personal notes on this character.")
        end
    end
    local function fit(label,width)
        if ui.CalcTextSize(label)<=width*scale then return label end
        local short=label
        while #short>2 and ui.CalcTextSize(short.."...")>width*scale do short=short:sub(1,-2) end
        return short.."..."
    end
    local function formats(p,s)
        if ui.BeginChild("##macroFormats",0,-48*scale,false) then
            heading("Manual macro formats")
            hint("Use Handoff or both guild lines. Enter the chat text only, without /commands. Each line allows 96 characters.")
            hint("Include {slot} or {marker} on every line. For slot 1 the marker is 11111. Add {healer} for the sender's name.")
            hint("Use {tank} or %T except on Guild line 2. Include {next} in Handoff, Skip and Guild line 2.")
            ui.Separator()
            text(blue,"CALL")
            at(108) text(blue,"FORMAT")
            at(462) text(blue,"PREVIEW")
            local plan=inspect(p,edit)
            for _,row in ipairs(u.macroRows) do
                local key=row[3]
                local standard=s.formatDefaults[key]
                local value=edit[key] or ""
                text(pale,row[2])
                at(108)
                local line=input(key,value=="" and standard or value,340,96)
                edit[key]=line==standard and "" or line
                if ui.IsItemHovered() then ui.SetTooltip("Default   /   "..standard) end
                local example=plan.formats and plan.formats[row[1]] or "--"
                at(462) text(dim,fit(example,280))
                if ui.IsItemHovered() then ui.SetTooltip(example) end
            end
            ui.Separator()
            if plan.error then
                u.color("Text",gold)
                ui.TextWrapped(plan.error)
                ui.PopStyleColor()
            else
                hint("Clear a field to use its default. Assignments shows each player's lines with the channel command.")
            end
        end
        ui.EndChild()
        ui.Separator()
        if button("Back to draft",154) then go(formatStep or 2) end
        ui.SameLine()
        if button("Restore defaults",160,"blue") then
            for _,row in ipairs(u.macroRows) do edit[row[3]]="" end
        end
        at(548)
        if button("Review plan",188,"main") then go(4) end
        return "Save plan in Review to apply your formats. Share the updated plan with other Lifeline players."
    end
    local function row(label,value)
        text(dim,label)
        at(84)
        text(pale,fit(value,142))
        if ui.IsItemHovered() then ui.SetTooltip(value) end
    end
    local function summary(p,c,selected)
        local plan=inspect(p,c)
        local chain=isChain(c)
        local aim=isTank(c) and (c.target~="" and c.target or "Enter a tank") or
            c.style=="Group heal" and "Your group" or "Current player"
        text(blue,selected and "SAVED PRESET" or "YOUR DRAFT")
        heading(chain and c.preset or c.style)
        if not isRelay(c) then row("Spell",c.spell~="" and c.spell or "Choose a spell") end
        row("Target",aim)
        if c.preset=="Alternating tanks" then row("Second",c.second~="" and c.second or "Enter a tank") end
        row(chain and "Visible" or "Calls",visible(c))
        if chain then row("Internal",usesUcs(c) and hidden or (c.channel=="Tell next" or c.channel=="Silent") and "Local" or "Visible chat") end
        if chain then row("Backup",c.backup~="" and c.backup or "None") end
        if chain and (c.manual or "")~="" then row("Manual",c.manual) end
        ui.Separator()
        if plan.error then
            text(gold,"Next step")
            ui.TextWrapped(plan.error)
        elseif chain then
            if not isRelay(c) then
                text(green,("%gs round   /   %gs first gap"):format(plan.cycle,plan.gap))
                local x,y=ui.GetCursorScreenPos()
                local width=ui.GetContentRegionAvail()-10*scale
                x,y=x+5*scale,y+6*scale
                ui.DrawLine(x,y,x+width,y,0.2,0.38,0.53,1,2*scale)
                for i,offset in ipairs(plan.offsets) do
                    local color=i==1 and green or blue
                    ui.DrawCircleFilled(x+width*offset/plan.cycle,y,4*scale,color[1],color[2],color[3],1)
                end
                ui.DrawCircle(x+width,y,4*scale,0.4,0.87,0.64,1,1*scale)
                ui.Dummy(width,11*scale)
            end
            local label=plan.lane and (plan.lane==1 and "Lane A" or "Lane B") or "Healer"
            text(dim,label)
            at(114) text(dim,isRelay(c) and "Turn" or "Starts")
            if c.preset=="Alternating tanks" then at(173) text(dim,"Tank") end
            if ui.BeginChild("##positions",0,117*scale,false) then
                for i,who in ipairs(plan.order) do
                    text(i==1 and blue or pale,fit(who,104))
                    at(114) text(dim,isRelay(c) and tostring(i) or ("+%gs"):format(plan.offsets[i]))
                    if c.preset=="Alternating tanks" then at(173) text(blue,fit(plan.targets[i],46)) end
                    if ui.IsItemHovered() then ui.SetTooltip(who.."  /  "..plan.targets[i]) end
                end
            end
            ui.EndChild()
            if not isRelay(c) and c.preset~="Alternating tanks" and (c.manual or "")=="" then
                hint("Times start at the first healer's turn.")
            end
        else
            text(green,"On demand")
            hint("Use the display or a reviewed hotbutton. One press requests one spell.")
        end
    end

    local widths={108,148,161,114,180}
    local labels={"1   Style","2   Team & spell","3   Timing & calls","4   Review"}
    local function navigate(p,s)
        if step==5 then
            if button("Back to draft",154) then go(returnStep or 1) end
            ui.SameLine()
            text(dim,"Manage saved copies here. The active plan keeps running.")
            return
        end
        if confirm=="discard" then
            if button("Discard draft",145,"warn") then reset(s.config) end
            ui.SameLine()
            if button("Keep editing",145) then confirm=nil end
            return
        end
        if button("Discard",88) then
            if same(edit,base) and title==(source or "") then reset(s.config)
            else confirm="discard" end
        end
        if step>1 then
            ui.SameLine()
            if button("Back",82) then go(step-1) end
        end
        at(200)
        text(dim,source and fit("Editing   /   "..source,300) or "Draft only   /   Nothing casts here")
        at(548)
        if step==4 then
            if button("Save plan",188,"main",inspect(p,edit).error or s.preview) then
                if p.act("save",edit) then u.activate()
                else notice="Save failed. Your current plan is unchanged." end
            end
        elseif button("Next   /   "..labels[step+1]:sub(5),188,"main") then go(step+1) end
    end

    return function(p,s,api,size,requested)
        scale=size
        if revision~=s.revision then
            reset(s.config)
            revision=s.revision
            if s.preview and s.initialStep then go(s.initialStep) end
        end
        if requested then go(requested) end
        if not shelf or shelf.revision~=s.libraryRevision then refresh(p,picked) end
        for i=1,5 do
            if i>1 then ui.SameLine() end
            local label=labels[i] or ("My presets  ("..#shelf.names..")")
            if button(label,widths[i],step==i and "main" or i==5 and "blue" or nil) then go(i) end
        end
        if step==6 then return formats(p,s) end
        if ui.BeginChild("##setup"..step,496*scale,-48*scale,false) then
            if step==1 then style(p)
            elseif step==2 then team(s)
            elseif step==3 then timing(p,s,api)
            elseif step==4 then review(p,s)
            else library(p,s) end
        end
        ui.EndChild()
        ui.SameLine()
        u.color("ChildBg",{0.078,0.109,0.163})
        if ui.BeginChild("##setupPreview",0,-48*scale,true) then
            summary(p,step==5 and loaded or edit,step==5 and loaded~=nil)
        end
        ui.EndChild()
        ui.PopStyleColor()
        ui.Separator()
        if step~=6 then navigate(p,s) end
        return notice or (s.mode=="Missed" and s.message) or
            (s.presetInbox and "Preset from "..s.presetInbox.."   /   Review in Sync") or
            (s.inbox and "Hotkeys from "..s.inbox.."   /   Review in Sync") or
            "Every cast needs a press. Only Save plan changes the active rotation."
    end
end
