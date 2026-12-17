-- Templates supply editable examples. The schedule describes cues, never spell readiness.
local P = {}
P.names = {"Even CCH","No downtime CCH","Staggered CCH","Paired CCH","Alternating tanks","Call relay"}
local styles = {
    ["Even CCH"]="Timed CCH", ["No downtime CCH"]="Timed CCH", ["Staggered CCH"]="Staggered CCH",
    ["Paired CCH"]="Timed CCH", ["Alternating tanks"]="Timed CCH", ["Call relay"]="Call relay"
}
local timing = {cast=10, recovery=2.5, recast=0, buffer=0}

function P.apply(config, name)
    if not styles[name] then return nil, "Choose a chain preset." end
    local c = {}
    for k,v in pairs(config) do c[k]=v end
    c.style, c.preset, c.gaps = styles[name], name, ""
    c.interval = name == "Paired CCH" and 5 or 3
    c.second, c.lane = c.second or "", c.lane or 1
    for key,value in pairs(timing) do c[key]=c[key] or value end
    if name == "Call relay" then
        if c.channel == "Silent" then c.channel = "Raid" end
    else
        c.spell = "Complete Heal"
    end
    if name == "Staggered CCH" then
        local gaps = {}
        for _ in (c.order or ""):gmatch("[^,%s]+") do gaps[#gaps+1] = #gaps % 2 == 0 and "2.5" or "3.5" end
        if #gaps % 2 == 1 then gaps[#gaps] = "3" end
        c.gaps = table.concat(gaps,",")
    end
    return c
end

local function milliseconds(value, minimum)
    local n = tonumber(value)
    if not n or not (n >= minimum and n <= 60) then return end
    -- Ceil sub-ms input, while keeping values such as 2.007 stable on a second parse.
    local ms = math.floor(n * 1000 + 0.5)
    return ms / 1000 < n and ms + 1 or ms
end

local function cycleTime(c)
    local ms = {}
    for key,default in pairs(timing) do
        local value = c[key]
        if value == nil then value = default end
        ms[key] = milliseconds(value, key == "cast" and 0.001 or 0)
        if not ms[key] then return nil, "Check "..key.." seconds (0 to 60, cast must be positive)." end
        c[key] = ms[key] / 1000
    end
    return ms.cast + math.max(ms.recovery,ms.recast) + ms.buffer
end

local function pairedLane(c, order, me)
    if #order < 4 then return nil, "Paired chains need at least four healers." end
    local lane = c.lane
    for i,who in ipairs(order) do
        if me and who:lower() == me:lower() then lane = 2 - i%2 break end
    end
    local filtered = {}
    for i=lane,#order,2 do filtered[#filtered+1] = order[i] end
    return filtered, lane
end

-- The engine supplies validated names and base interval. Keep c.order and c.lane shared
-- across clients. Only the returned schedule is specific to the viewing character.
function P.schedule(c, order, me)
    local preset = c.preset or ""
    if preset ~= "" and not styles[preset] then return nil, "Unknown chain preset." end
    if styles[preset] ~= c.style then
        preset = c.style == "Timed CCH" and "Even CCH" or styles[c.style] and c.style or ""
    end
    c.preset = preset
    if preset ~= "Alternating tanks" then c.second = "" end
    if preset ~= "Staggered CCH" or not c.gaps then c.gaps = "" end
    if preset ~= "Paired CCH" or c.lane == nil then c.lane = 1 end
    c.lane = tonumber(c.lane)
    if c.lane ~= 1 and c.lane ~= 2 then return nil, "Select lane 1 or 2." end
    c.lane = math.floor(c.lane)
    if preset ~= "No downtime CCH" then
        -- Don't let hidden settings from a discarded timing draft affect other styles.
        for key,value in pairs(timing) do c[key] = value end
    end
    local reuse, why = cycleTime(c)
    if not reuse then return nil, why end
    if preset ~= "" and #order < 2 then return nil, "Enter at least two healers in order." end
    local lane, warning
    if preset == "Paired CCH" then
        order, lane = pairedLane(c, order, me)
        if not order then return nil, lane end
    elseif preset == "Alternating tanks" then
        if #order % 2 ~= 0 then return nil, "Use an even healer count to alternate tanks through wraparound." end
        if type(c.second) ~= "string" or #c.second > 32 or not c.second:match("^[A-Za-z]+$")
            or c.second:lower() == c.target:lower() then
            return nil, "Enter a different character name for the second tank."
        end
    end

    local gaps, offsets, targets, elapsed = {}, {}, {}, 0
    if preset == "Staggered CCH" and c.gaps ~= "" then
        for value in c.gaps:gmatch("[^,%s]+") do
            local ms = milliseconds(value,0.5)
            if not ms then return nil, "Each gap must be 0.5 to 60 seconds." end
            gaps[#gaps+1] = ms / 1000
        end
        if #gaps ~= #order then return nil, "Set one gap after each healer, including the last." end
        c.gaps = table.concat(gaps,",")
        if #c.gaps > 240 then return nil, "Shorten the gap list to 240 characters." end
    elseif preset == "No downtime CCH" then
        if reuse < #order*500 or reuse > #order*60000 then
            return nil, "Adjust timing or healer count for 0.5 to 60 seconds between turns."
        end
        warning = "Verify cast and reuse times for every healer. Timing is advisory."
    end
    for i in ipairs(order) do
        offsets[i] = elapsed / 1000
        targets[i] = preset == "Alternating tanks" and i%2 == 0 and c.second or c.target
        local boundary
        if preset == "No downtime CCH" then
            -- Round absolute boundaries up. Multiplying a rounded gap would drift each lap.
            boundary = math.ceil(reuse * i / #order)
        else
            local gap = milliseconds(gaps[i] or c.interval,0.5)
            if not gap then return nil, "Use an interval from 0.5 to 60 seconds." end
            boundary = elapsed + gap
        end
        gaps[i] = (boundary - elapsed) / 1000
        elapsed = boundary
    end
    if preset == "No downtime CCH" then
        c.interval = gaps[1]
    elseif preset ~= "" and preset ~= "Call relay" and (c.spell or ""):lower() == "complete heal" and elapsed < reuse then
        warning = ("This cycle is shorter than the %.1fs example. Check your spell timing."):format(reuse / 1000)
    end
    return {order=order,gaps=gaps,offsets=offsets,cycle=elapsed/1000,targets=targets,lane=lane,warning=warning}
end

return P
