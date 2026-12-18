local engine = dofile("lifeline/engine.lua")
engine.presets = dofile("lifeline/presets.lua")
local connect = dofile("lifeline/library.lua")
local count = 0
local function test(title,check)
    local ok,why = pcall(check)
    assert(ok,title.." / "..tostring(why))
    count = count + 1
    print("ok",title)
end

local function draft()
    local c = engine.defaults("Liora")
    c.order,c.target,c.backup = "Liora, Aldren, Mira, Caelis","Thorne","Brom"
    c.groups,c.other = "Nysera covers group 2","Mira handles cures"
    c.follow,c.compact,c.channel = true,true,"@Heal_Team"
    return c
end

local function fixture(initial)
    if initial == nil then initial = {} end
    local host = {me="Liora",saved=initial,writes=0}
    function host.loadLibrary() return host.saved end
    function host.saveLibrary(saved)
        if host.refuse then return false end
        host.saved,host.writes = saved,host.writes+1
        return true
    end
    return connect(engine,host).action,host
end

test("saved plans keep assignment notes and local preferences while draft edits stay private",function()
    local action,host = fixture()
    local initial = action("list")
    assert(initial.ok and initial.revision==0 and #initial.names==0)
    local c = draft()
    c.interval,c.extra = "3.7",{line="/cast 1"}
    local name = "6 PM - Mira's 2.0_A"
    local result = action("create"," "..name.." ",c)
    assert(result.ok and result.name==name and result.names[1]==name and result.revision==1)
    c.target,result.names[1] = "Wren","Changed"
    local copy = action("load",name:lower())
    assert(copy.ok and copy.name==name and copy.names[1]==name)
    local config=copy.config
    assert(config.target=="Thorne" and config.interval==3.7 and not config.extra)
    assert(config.groups==c.groups and config.other==c.other and config.follow and config.compact)
    config.target = "Wren"
    assert(action("create","Alt",config).ok)
    local reload = connect(engine,host).action
    assert(reload("load","alt").config.target=="Wren" and reload("load",name).config.target=="Thorne")
    assert(host.writes==2)
end)

test("updates, renames and deletes are explicit and reject stale names and collisions",function()
    local action,host = fixture()
    assert(action("create","Weekly",draft()).ok)
    local names = action("create","alt",draft()).names
    assert(names[1]=="alt" and names[2]=="Weekly")
    assert(not action("create"," WEEKLY  ",draft()).ok)
    assert(not action("update","Alt",draft(),"Weekly").ok)
    assert(not action("update","New",draft(),"Missing").ok)
    assert(not action("update","Missing",draft()).ok)
    assert(not action("delete","Missing").ok and host.writes==2)
    local c = draft()
    c.target = "Wren"
    assert(action("update","Weekly",c).ok)
    assert(action("update","Sunday",nil,"weekly").ok)
    assert(not action("load","Weekly").ok and action("load","Sunday").config.target=="Wren")
    assert(action("update","SUNDAY",draft(),"Sunday").ok)
    assert(action("load","sunday").name=="SUNDAY" and host.saved.SUNDAY.target=="Thorne")
    local result = action("delete"," sunday ")
    assert(result.ok and #result.names==1 and result.names[1]=="alt" and result.revision==6)
    assert(not action("load","Sunday").ok and not host.saved.SUNDAY and host.writes==6)
end)

test("split presets keep manual slots without changing legacy copies or selecting a UCS room",function()
    local previous=draft()
    previous.internal,previous.manual=nil,nil
    local save,host=fixture({Original=previous})
    local c=draft()
    c.internal,c.manual,c.ucsAudience=true,"Aldren, Mira","LocalRoom"
    assert(save("create","Split",c).ok)
    local reload=connect(engine,host).action
    local old=reload("load","Original").config
    local copy=reload("load","Split").config
    assert(not old.internal and old.channel==c.channel and not old.ucsAudience)
    assert(copy.internal and copy.manual==c.manual and copy.channel==c.channel and not copy.ucsAudience)
end)

test("saved socials survive roster changes and invalid updates cannot replace them",function()
    local c=draft()
    c.internal=true
    local keys=engine.formatKeys
    local old=draft()
    for _,key in ipairs(keys) do old[key]=nil end
    local save,host=fixture({Original=old})
    c.fmtHeal,c.fmtSkip="LL {slot} Heal on {tank} - {next} next","LL {slot} Pass on {tank} - {next} next"
    c.fmtReady,c.fmtDecline="{slot} {healer} Ready on {tank}","{slot} {healer} Not ready on {tank}"
    c.fmtIncoming,c.fmtNext="{marker} Casting on %T {marker}","{marker} {next} you're up!! {marker}"
    assert(save("create","Mixed",c).ok)
    local reload=connect(engine,host).action
    local legacy=reload("load","Original").config
    local copy=reload("load","Mixed").config
    assert(copy.manual=="")
    for _,key in ipairs(keys) do assert(legacy[key]=="" and copy[key]==c[key],key) end
    copy.manual="Aldren"
    assert(reload("update","Mixed",copy).ok)
    for _,invalid in ipairs({false,"/cast 1",("x"):rep(97)}) do
        copy.fmtReady=invalid
        assert(not reload("update","Mixed",copy).ok)
    end
    local saved=connect(engine,host).action("load","Mixed").config
    assert(saved.manual=="Aldren" and host.writes==2)
    for _,key in ipairs(keys) do assert(saved[key]==c[key],key) end
end)

test("name syntax, capacity and sorting are independent of active plans",function()
    local action,host = fixture()
    for _,name in ipairs({false,{},"","   ",".A","/say","A|B","A#2","A\n","A:2",("A"):rep(33)}) do
        assert(not action("create",name,draft()).ok)
    end
    assert(not action("create",nil,draft()).ok and host.writes==0)
    assert(action("create",("A"):rep(32),draft()).ok)
    for i=1,23 do assert(action("create","Setup "..i,draft()).ok) end
    assert(not action("create","Overflow",draft()).ok)
    assert(action("update","Renamed",draft(),"Setup 1").ok)
    assert(action("delete","Setup 2").ok and action("create","Spare",draft()).ok)
    assert(#connect(engine,host).action("list").names==24)
end)

test("invalid fields and rejected saves leave the old config and revision intact",function()
    local action,host = fixture()
    assert(action("create","Raid",draft()).ok)
    for key,value in pairs({spell="/cast 1",channel="/tell",target="",order="Mira, Mira",interval=0/0,
        backup="Aldren",groups={},follow="true",other=string.rep("x",241),preset="Unknown"}) do
        local c = draft()
        c[key]=value
        assert(not action("update","Raid",c).ok,key)
    end
    assert(not action("create","Empty").ok and not action("run","Raid").ok)
    host.refuse = true
    assert(not action("update","New",draft(),"Raid").ok)
    assert(not action("delete","Raid").ok and not action("create","Alt",draft()).ok)
    assert(action("load","Raid").config.target=="Thorne")
    assert(action("list").revision==1 and host.writes==1 and not host.saved.New)
end)

test("malformed files cannot be silently replaced",function()
    local large = {}
    for i=1,25 do large["Item "..i]=draft() end
    for _,bad in ipairs({false,"bad",{[1]=draft()},{["!"]=draft()},{Missing={}},large,
        {Raid=draft(),RAID=draft()}}) do
        local action,host=fixture(bad)
        assert(not action("list").ok and not action("create","Fresh",draft()).ok)
        assert(host.saved==bad and host.writes==0)
    end
end)

test("all chain templates and direct styles retain validated settings across reloads",function()
    local action,host = fixture()
    for _,name in ipairs(engine.presets.names) do
        local c=engine.presets.apply(draft(),name)
        c.second,c.lane,c.buffer="Wren",2,"0.175"
        assert(action("create",name,c).ok)
    end
    for _,style in ipairs({"Group heal","Fast tank","Spot heal","HoT","Cure"}) do
        local c=draft()
        c.style,c.order=style,""
        assert(action("create",style,c).ok)
    end
    local reload=connect(engine,host).action
    for name,c in pairs(host.saved) do
        local config=reload("load",name).config
        assert(engine.parse(config,host.me).tag==engine.parse(c,host.me).tag)
        assert(config.channel=="@Heal_Team" and config.style==c.style)
    end
    assert(reload("load","No downtime CCH").config.buffer==0.175)
    assert(reload("load","Paired CCH").config.lane==2)
    assert(reload("load","Alternating tanks").config.second=="Wren")
    assert(reload("load","Group heal").config.target=="")
end)

print(count.." library checks passed")
