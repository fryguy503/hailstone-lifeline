-- Saved presets are drafts. Only the separate active-plan action changes a rotation.
local capacity = 24
local function title(value)
    if type(value) ~= "string" then return end
    local name = value:match("^ *(.-) *$")
    if #name <= 32 and name:match("^[A-Za-z0-9][A-Za-z0-9 ._'%-]*$") then return name end
end

local function lookup(entries,name)
    if not name then return end
    local key = name:lower()
    for saved in pairs(entries) do
        if saved:lower() == key then return saved end
    end
end

return function(engine,host)
    local library = {revision=0}
    local entries, names = {}, {}
    local defaults = engine.defaults(host.me)
    local function validate(input)
        if type(input) ~= "table" then return nil,"Choose a plan to save." end
        for field,default in pairs(defaults) do
            local value = input[field]
            -- The editor also supplies numeric fields as text. The engine checks their ranges.
            if value ~= nil and type(value) ~= type(default)
                and not (type(default) == "number" and type(value) == "string") then
                return nil,"Check the "..field.." setting."
            end
        end
        local plan, why = engine.parse(input,host.me)
        if not plan then return nil,why end
        return plan.c
    end
    local function sortNames()
        names = {}
        for name in pairs(entries) do names[#names+1] = name end
        table.sort(names,function(a,b) return a:lower() < b:lower() end)
    end
    local function restore()
        local saved = host.loadLibrary()
        if type(saved) ~= "table" then return false end
        local count = 0
        for name,config in pairs(saved) do
            count = count + 1
            if count > capacity or title(name) ~= name or lookup(entries,name) then return false end
            entries[name] = validate(config)
            if not entries[name] then return false end
        end
        sortNames()
        return true
    end
    local readable = restore()
    local function result(ok,message,name,config)
        return {ok=ok,message=message,names={table.unpack(names)},name=name,config=config,revision=library.revision}
    end
    function library.action(action,name,config,oldName)
        if not readable then return result(false,"Cannot read saved presets. Check the preset file and reload Lifeline.") end
        if action == "list" then return result(true,"") end
        name = title(name)
        if not name then return result(false,"Use 1-32 characters. Start with a letter or number.") end
        local existing = lookup(entries,name)
        if action == "load" then
            if not existing then return result(false,"Choose a saved preset.") end
            local draft = {}
            for k,v in pairs(entries[existing]) do draft[k] = v end
            return result(true,"Loaded into Setup. Your active plan is unchanged.",existing,draft)
        end

        local previous
        if action == "create" then
            if #names >= capacity then return result(false,"All 24 preset slots are full. Delete a preset first.") end
        elseif action == "update" or action == "delete" then
            previous = existing
            if action == "update" and oldName ~= nil then previous = lookup(entries,title(oldName)) end
            if not previous then return result(false,"Choose a saved preset.") end
        else
            return result(false,"Unknown preset action.")
        end
        if existing and existing ~= previous then return result(false,"Name already used. Choose another name.") end

        -- Build the replacement separately so a refused write also preserves the in-memory copy.
        local updated = {}
        for key,value in pairs(entries) do
            if key ~= previous then updated[key] = value end
        end
        if action ~= "delete" then
            if config == nil and previous then config = entries[previous] end
            local checked,why = validate(config)
            if not checked then return result(false,why) end
            updated[name] = checked
        end
        if not host.saveLibrary(updated) then return result(false,"Save failed. Your presets are unchanged.") end
        entries,library.revision = updated,library.revision+1
        sortNames()
        if action == "delete" then return result(true,"Preset deleted.",previous) end
        return result(true,"Preset saved. Your active plan is unchanged.",name)
    end
    return library
end
