-- Synthetic read-only client snapshots. A live call, target command or cast would fail the test.
local attach = dofile("lifeline/raid.lua")
local count = 0
local function test(title, check)
    local ok, err = pcall(check)
    assert(ok, title .. " / " .. tostring(err))
    count = count + 1
    print("ok", title)
end

local function fixture()
    local p = {name="Liora", in_raid=true, in_zone=true, zone_id=3, spawn_id=17}
    local r = {active=true, count=3, name={"Aldren","Liora","Mira"}, leader=1,
        spawn_id={42,17,0}, flags={65,192,0}, pct_hp={90,90,-1}}
    local f = {player=p, raid=r, actors={}, dead=false}
    local host = {me=p.name}
    function host.present() if p.in_zone then return p end end
    local client = {RAID_PRESENT=64}
    function client.raid() return r end
    function client.spawn(id) return f.actors[id] end
    local mq = {TLO={Me={}}}
    f.mq = mq
    function mq.TLO.Spawn(id)
        return {Linkdead=function()
            if f.blocked then error("No read") end
            if f.onLink then f.onLink(id) end
            return f.actors[id].linkdead
        end}
    end
    function mq.TLO.Me.Dead()
        if f.blocked then error("No read") end
        return f.dead
    end
    function f.live(i, id, incarnation)
        r.spawn_id[i], r.flags[i] = id, 64
        local actor = {name=r.name[i], id=id, incarnation=incarnation, npc=false,
            corpse=false, owner=0, mercenary=false, hp_percent=90}
        f.actors[id] = actor
        return actor
    end
    function f.die(i)
        local actor = f.actors[r.spawn_id[i]]
        actor.name, actor.corpse, actor.hp_percent = r.name[i] .. "'s corpse246", true, 0
        r.spawn_id[i], r.flags[i], r.pct_hp[i] = 0, 0, -1
        return actor
    end
    f.live(1, 42, 130)
    f.live(2, 17, 190)
    attach(mq, client, host)
    return host, f
end

test("the current roster gives canonical names across zones and the leader's current index", function()
    local host, f = fixture()
    assert(host.raidLeader() == "aldren")
    assert(host.raidMember("mIrA") == "Mira")
    assert(host.raidTank("Mira") == nil and host.raidDead("Mira") == nil)
    f.raid.leader, f.raid.name[3] = 3, "Kara"
    assert(host.raidLeader() == "kara")
    assert(host.raidMember("Mira") == nil and host.raidMember("kara") == "Kara")
    f.raid.leader = 0
    assert(host.raidLeader() == nil and host.raidMember("Aldren") == "Aldren")
end)

test("ambiguous or incomplete membership cannot authorize a raid action", function()
    local host, f = fixture()
    assert(host.raidMember(nil) == nil and host.raidMember("Aldr") == nil)
    f.raid.name[3] = "ALDREN"
    assert(host.raidLeader() == nil and host.raidMember("Aldren") == nil)
    f.raid.name[3] = "/cast 1"
    assert(host.raidMember("/cast 1") == nil and host.raidMember(1) == nil)
    f.raid.count = 4
    assert(host.raidMember("Aldren") == nil)
    f.raid.count, f.raid.name[2] = 3, "Kara"
    assert(host.raidMember("Aldren") == nil and host.raidLeader() == nil)
end)

test("a tank is a present PC with the roster identity and a live actor record", function()
    local host, f = fixture()
    assert(host.raidTank("ALDREN") == "Aldren")
    for field, bad in pairs({npc=true, corpse=true, mercenary=true, owner=7, name="Other", id=17, incarnation=0}) do
        f.live(1, 42, 130)[field] = bad
        assert(host.raidTank("Aldren") == nil, field)
    end
    f.live(1, 42, 130)
    f.raid.flags[1] = 0
    assert(host.raidTank("Aldren") == nil)
    f.raid.flags[1], f.actors[42] = 64, nil
    assert(host.raidTank("Aldren") == nil)
    f.live(1, 17, 200)
    assert(host.raidTank("Aldren") == nil)
end)

test("local death uses the client's own death state and handles an unavailable read", function()
    local host, f = fixture()
    assert(host.raidDead("Liora") == false and host.raidTank("liora") == "Liora")
    f.dead = true
    assert(host.raidDead("liora") == true and host.raidTank("liora") == nil)
    f.die(2)
    assert(host.raidDead("liora") == true)
    f.dead = nil
    assert(host.raidDead("liora") == nil)
    f.blocked = true
    assert(host.raidDead("liora") == nil)
    f.blocked, f.dead = false, false
    assert(host.raidDead("liora") == false)
end)

test("link-dead requires a boolean from the present member's own numeric spawn", function()
    local host, f = fixture()
    assert(host.raidLinkdead("Aldren") == nil)
    f.actors[42].linkdead = true
    assert(host.raidLinkdead("alDren") == true)
    assert(host.raidLinkdead("Mira") == nil and host.raidLinkdead(nil) == nil)
    f.actors[42].linkdead = false
    assert(host.raidLinkdead("Aldren") == false)
    f.actors[42].linkdead = 1
    assert(host.raidLinkdead("Aldren") == nil)
    f.actors[42].linkdead, f.blocked = true, true
    assert(host.raidLinkdead("Aldren") == nil)
    f.blocked, f.mq.TLO.Spawn = false, nil
    assert(host.raidLinkdead("Aldren") == nil)
end)

test("link-dead ignores stale identities and does not consume a remote death", function()
    local host, f = fixture()
    for field, bad in pairs({npc=true, corpse=true, name="Other", id=17, incarnation=0}) do
        local s = f.live(1, 42, 130)
        s.linkdead, s[field] = true, bad
        assert(host.raidLinkdead("Aldren") == nil, field)
    end
    f.live(1, 42, 130).linkdead = true
    f.raid.flags[1] = 0
    assert(host.raidLinkdead("Aldren") == nil)
    f.raid.flags[1] = 64
    f.onLink = function(id) f.live(1, id, 222).linkdead = true end
    assert(host.raidLinkdead("Aldren") == nil)
    f.onLink = nil
    assert(host.raidDead("Aldren") == false)
    f.die(1)
    assert(host.raidLinkdead("Aldren") == nil)
    assert(host.raidDead("Aldren") == true)
end)

test("only a witnessed death of the same actor produces one remote death event", function()
    local host, f = fixture()
    f.actors[42].hp_percent, f.raid.pct_hp[1] = 0, 0
    assert(host.raidDead("aldren") == false)
    f.die(1)
    assert(host.raidDead("Aldren") == true)
    assert(host.raidDead("Aldren") == nil and host.raidTank("aldren") == nil)
    f.live(1, 52, 220)
    assert(host.raidDead("aldren") == false and host.raidTank("aldren") == "Aldren")
    f.die(1)
    assert(host.raidDead("aldren") == true)
end)

test("existing corpses, depops, reused IDs and renamed actors cannot trigger failover", function()
    local host, f = fixture()
    f.die(1)
    assert(host.raidDead("Aldren") == nil)
    for _, change in ipairs({
        function(s) s.incarnation = s.incarnation + 1 end,
        function(s) s.name = "Other's corpse42" end,
        function(s) s.npc = true end,
        function(s) s.corpse = false end,
        function() f.actors[42] = nil end,
    }) do
        f.live(1, 42, 111)
        assert(host.raidDead("Aldren") == false)
        change(f.die(1))
        assert(host.raidDead("Aldren") == nil)
    end
end)

test("a live replacement supersedes the old corpse even before the next poll", function()
    for _, observe in ipairs({"raidDead", "raidTank", "raidMember"}) do
        local host, f = fixture()
        assert(host.raidDead("Aldren") == false)
        f.die(1)
        f.live(1, 85, 111)
        assert(host[observe]("Aldren") ~= nil)
        f.actors[85] = nil
        f.raid.flags[1], f.raid.spawn_id[1] = 0, 0
        assert(host.raidDead("Aldren") == nil)
    end
end)

test("a reset, observer change, new raid leader or zone change expires old identities", function()
    for _, change in ipairs({
        function(host) host.resetRaid() end,
        function(_, f) f.player.zone_id = 4 end,
        function(_, f) f.player.spawn_id = 25 end,
        function(_, f) f.raid.leader = 2 end,
        function(_, f) f.player.in_zone = false end,
        function(_, f) f.player.in_raid = false end,
        function(_, f) f.raid.active = false end,
        function(_, f) f.raid.name[1] = "Someone" end,
    }) do
        local host, f = fixture()
        assert(host.raidDead("Aldren") == false)
        f.die(1)
        change(host, f)
        assert(host.raidDead("Aldren") == nil)
        f.player.in_zone, f.player.in_raid, f.raid.active, f.raid.name[1] = true, true, true, "Aldren"
        assert(host.raidDead("Aldren") == nil)
    end
end)

print(count .. " raid checks passed")
