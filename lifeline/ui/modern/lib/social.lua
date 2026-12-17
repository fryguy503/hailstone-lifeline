-- A review names specific slots. Changes invalidate it instead of silently picking others.
local S = {}
local function action(draft)
    if type(draft) ~= "table" or type(draft.line) ~= "string" or type(draft.label) ~= "string"
        or #draft.label == 0 or #draft.label > 15 or draft.label:find("%c") then return end
    local kind, token = draft.line:match("^/lifeline (%a+) ([0-9a-f]+)$")
    if (kind == "heal" or kind == "skip" or kind == "sos") and #token == 8 then
        return kind, token
    end
end

local function matches(item, draft)
    if not item or item.lua or (item.press or "") ~= "" or (item.face or "") ~= ""
        or item.name ~= draft.label or not item.lines or item.lines[1] ~= draft.line then return false end
    for n=2,5 do
        if (item.lines[n] or "") ~= "" then return false end
    end
    return true
end

function S.review(api, draft)
    if not action(draft) then return nil, "Review a Lifeline action first." end
    local slot = api.socials.Free()
    if slot == nil or api.luasocials.Get(slot) then return nil, "No empty social is available." end
    return {slot=slot, line=draft.line, label=draft.label}
end

function S.save(api, review, draft)
    if not review or not action(draft) or draft.line ~= review.line or draft.label ~= review.label then
        return false, "The plan changed. Review again."
    end
    local n = review.slot
    if api.socials.Free() ~= n or api.luasocials.Get(n) then return false, "Slot changed. Review again." end
    if not api.luasocials.Set(n,{name=review.label, color=0, press="", face="", lines={review.line}}) then
        return false, "Save refused. Check permissions."
    end
    return true, "Saved. Pick it up and click an empty hotbar slot."
end

-- Only scan on an explicit review or confirmation. A character can have 120 socials.
function S.reviewSet(api, drafts)
    if type(drafts) ~= "table" or #drafts < 1 or #drafts > 3 then return nil, "No valid hotkey set." end
    local review, byLine, plan = {}, {}
    for i=1,#drafts do
        local d = drafts[i]
        local kind, token = action(d)
        if not kind or (plan and plan ~= token) or byLine[d.line] then
            return nil, "Use distinct actions from one plan."
        end
        plan = token
        review[i] = {label=d.label, line=d.line, reused=false}
        byLine[d.line] = review[i]
    end
    local free, empty = api.socials.Free(), {}
    for slot=0,119 do
        local item = api.luasocials.Get(slot)
        if item then
            local entry = item.lines and byLine[item.lines[1]]
            if entry and not entry.reused and matches(item,entry) then
                entry.slot, entry.reused = slot, true
            end
        elseif free and slot >= free then
            empty[#empty+1] = slot
        end
    end
    local nextSlot = 1
    for _,entry in ipairs(review) do
        if not entry.reused then
            entry.slot = empty[nextSlot]
            if not entry.slot then return nil, "Too few empty socials for this set." end
            nextSlot = nextSlot + 1
        end
    end
    return review
end

function S.saveSet(api, review, drafts)
    local checked, why = S.reviewSet(api,drafts)
    if not checked then return false, why end
    if type(review) ~= "table" or #review ~= #checked then return false, "Review the set again." end
    for i,d in ipairs(checked) do
        local r = review[i]
        if not r or r.slot ~= d.slot or r.reused ~= d.reused or r.line ~= d.line or r.label ~= d.label then
            return false, "Plan or slots changed. Review again."
        end
    end
    -- Hailstone writes one social at a time. Never clear a slot to roll back a partial save.
    local written = 0
    for i,d in ipairs(checked) do
        if not d.reused then
            local ok, message = S.save(api,d,drafts[i])
            if not ok then return false, ("%d saved. %s Review to resume."):format(written,message) end
            written = written + 1
        end
    end
    return true, ("%d saved, %d reused. Pick up and place each hotbutton."):format(written,#checked-written)
end

function S.pickup(api, saved)
    if api.cursor.HoldingButton() or api.cursor.Attachment() then return "Clear your cursor first." end
    if not action(saved) or not matches(api.luasocials.Get(saved.slot),saved) then
        return "Social changed. Review again."
    end
    if not api.socials.ToCursor(saved.slot) then return "Hailstone could not pick up this social." end
    return "Place it in an empty hotbar slot. Press the slot key to use it."
end
return S
