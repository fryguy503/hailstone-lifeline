local social = dofile("lifeline/ui/modern/lib/social.lua")
local count = 0
local function test(name, check)
    check()
    print("ok - " .. name)
    count = count + 1
end

local function plain(draft)
    return {name=draft.label, lines={draft.line,"","","",""}, lua=false, press="", face=""}
end

local function fixture()
    local a = {slots={}, writes=0, socials={}, luasocials={}, cursor={}}
    function a.socials.Free()
        for n=0,119 do if not a.slots[n] then return n end end
    end
    function a.luasocials.Get(n)
        assert(n >= 0 and n <= 119)
        return a.slots[n]
    end
    function a.luasocials.Set(n,item)
        assert(n == a.socials.Free() and not a.slots[n])
        assert(item.press == "" and item.face == "" and #item.lines == 1)
        if a.failAt == n then return end
        a.slots[n], a.writes = item, a.writes + 1
        return true
    end
    function a.cursor.HoldingButton() return a.held end
    function a.cursor.Attachment() return a.attachment end
    function a.socials.ToCursor(n) a.picked = n return true end
    return a, {
        {label="LL Heal Thorne", line="/lifeline heal 0123abcd"},
        {label="LL Skip Thorne", line="/lifeline skip 0123abcd"},
        {label="LL SOS Thorne", line="/lifeline sos 0123abcd"}
    }
end

test("reuses matching slots and fills gaps without pickup", function()
    local a,d = fixture()
    a.slots[1], a.slots[119] = {name="Keep"}, plain(d[2])
    local r = assert(social.reviewSet(a,d))
    assert(a.writes == 0 and not a.picked and r[1].slot == 0 and not r[1].reused)
    assert(r[2].slot == 119 and r[2].reused and r[3].slot == 2 and not r[3].reused)
    assert(social.saveSet(a,r,d))
    assert(a.writes == 2 and not a.picked and a.slots[1].name == "Keep")
    local again = assert(social.reviewSet(a,d))
    assert(again[1].reused and again[2].reused and again[3].reused)
    assert(social.saveSet(a,again,d) and a.writes == 2 and not a.picked)
    social.pickup(a,again[2])
    assert(a.picked == 119)
end)

test("refuses partial capacity but accepts an already installed full set", function()
    local a,d = fixture()
    for n=0,117 do a.slots[n] = {name="Keep"} end
    assert(not social.reviewSet(a,d) and a.writes == 0)
    a.slots[0] = plain(d[1])
    local r = assert(social.reviewSet(a,d))
    assert(r[1].reused and r[1].slot == 0 and r[3].slot == 119)
    assert(social.saveSet(a,r,d) and not a.socials.Free())
    local again = assert(social.reviewSet(a,d))
    assert(social.saveSet(a,again,d) and a.writes == 2)
end)

test("preflights every slot and current draft before the first write", function()
    local a,d = fixture()
    local r = assert(social.reviewSet(a,d))
    a.slots[2] = {name="Keep"}
    assert(not social.saveSet(a,r,d) and a.writes == 0)
    a.slots[2] = nil
    d[3].label = "LL SOS Vera"
    assert(not social.saveSet(a,r,d) and a.writes == 0)
    d[3].label = r[3].label
    for _,item in ipairs(d) do item.line = item.line:gsub("0123abcd","11223344") end
    assert(not social.saveSet(a,r,d) and a.writes == 0)
    local current = assert(social.reviewSet(a,d))
    current[3].slot = 1
    assert(not social.saveSet(a,current,d) and a.writes == 0)
end)

test("rejects modified commands, Lua, and extra social lines for reuse and pickup", function()
    for _,edit in ipairs({
        function(item) item.lines[1] = "/lifeline sos ffffffff" end,
        function(item) item.lines[5] = "/say Edited" end,
        function(item) item.name = "Edited" end,
        function(item) item.press = "return 1" end,
        function(item) item.face = "return 1" end,
        function(item) item.lua = true end,
    }) do
        local a,d = fixture()
        a.slots[10] = plain(d[3])
        local r = assert(social.reviewSet(a,d))
        edit(a.slots[10])
        assert(not social.saveSet(a,r,d) and a.writes == 0)
        social.pickup(a,r[3])
        assert(not a.picked)
        local fresh = assert(social.reviewSet(a,d))
        assert(not fresh[3].reused and fresh[3].slot == 2)
    end
end)

test("refuses injected, duplicate or mixed plan actions", function()
    local a,d = fixture()
    assert(not social.reviewSet(a,{}) and not social.reviewSet(a,{d[1],d[1]}))
    for _,line in ipairs({"/cast 3","/lifeline heal 0123abcd\n/say test","/lifeline run 0123abcd",
            "/lifeline heal abc","/lifeline skip 0123abcd extra","/lifeline skip 11223344"}) do
        d[2].line = line
        assert(not social.reviewSet(a,d) and a.writes == 0)
    end
end)

test("host refusal leaves earlier saves intact for a new reviewed attempt", function()
    local a,d = fixture()
    local r = assert(social.reviewSet(a,d))
    a.failAt = 1
    local ok,message = social.saveSet(a,r,d)
    assert(not ok and message:match("^1 saved") and a.writes == 1)
    assert(a.slots[0] and not a.slots[1] and not a.slots[2] and not a.picked)
    a.failAt = nil
    assert(not social.saveSet(a,r,d))
    local resumed = assert(social.reviewSet(a,d))
    assert(resumed[1].reused and social.saveSet(a,resumed,d) and a.writes == 3)
end)

print(count .. " social set checks passed")
