-- Manual clocks and independent copies of each player's plan.
local E=dofile("lifeline/engine.lua")
E.presets=dofile("lifeline/presets.lua")
E.comms=dofile("lifeline/comms.lua")
local count=0
local function test(label,run)
    run()
    print("ok",label)
    count=count+1
end
local function plan()
    local c=E.defaults("Ada")
    c.order,c.target,c.backup,c.internal="Ada, Bea","Thorne","Dru",true
    return c
end
local function player(who,c)
    local h={me=who,time=0,ucs={},chat={},alerts={}}
    function h.now() return h.time end
    function h.present() return true end
    function h.save() return true end
    function h.ucsStatus() return "ready" end
    function h.canSend(channel) return h.failed~=channel end
    function h.sendUcs(body)
        assert(#body<=180)
        h.ucs[#h.ucs+1]=body
        return true
    end
    function h.send(body) h.chat[#h.chat+1]=body return true end
    function h.cast() error("A diagnostic or incoming macro must never cast") end
    function h.notify(body) h.alerts[#h.alerts+1]=body end
    local e=E.new(h,c)
    h.act,h.state,h.receive=e.act,e.snapshot,e.receive
    function h.elapsed(ms)
        h.time=h.time+ms
        e.tick()
        e.pulseComms()
    end
    function h.hidden(other,index)
        h.receive(other.me,E.hidden,assert(other.ucs[index or #other.ucs]))
    end
    function h.public(other,index)
        h.receive(other.me,"Raid",assert(other.chat[index or #other.chat]):sub(7))
    end
    return h
end
local function begin()
    local c=plan()
    local a,b,d=player("Ada",c),player("Bea",c),player("Dru",c)
    a.act("testComms","stale")
    assert(#a.ucs+#a.chat==0)
    a.act("testComms",a.state().token)
    return a,b,d,a.state().comms.id
end
test("visible notices can arrive first, only explicit clicks send bounded test traffic",function()
    local a,b,d,id=begin()
    for _,peer in ipairs({b,d}) do
        peer.public(a)
        assert(not peer.state().comms)
        peer.hidden(a)
        peer.hidden(a)
        peer.act("sendTest","wrong")
        assert(#peer.ucs+#peer.chat==0)
        peer.act("sendTest",id)
        peer.act("sendTest",id)
        assert(#peer.ucs==1 and #peer.chat==1)
    end
    for _,pair in ipairs({{b,d},{d,b},{a,b},{a,d}}) do
        pair[1].public(pair[2])
        pair[1].hidden(pair[2])
    end
    b.elapsed(999)
    assert(#b.ucs==1)
    b.elapsed(1)
    d.elapsed(1000)
    a.hidden(b)
    a.hidden(b)
    assert(not a.state().comms.passed)
    a.hidden(d)
    assert(a.state().comms.passed)
    a.elapsed(40000)
    b.elapsed(40000)
    assert(#a.ucs==1 and #b.ucs==2 and #b.chat==1 and a.state().needsCheck)
    a.act("testComms",a.state().token)
    assert(a.state().comms.id~=id)
    a.hidden(b)
    a.hidden(d)
    a.elapsed(35000)
    assert(a.state().comms.done and not a.state().comms.passed)
end)
test("a missing hidden direction is named even when every visible notification arrived",function()
    local a,b,d,id=begin()
    for _,peer in ipairs({b,d}) do
        peer.hidden(a) peer.public(a)
        peer.act("sendTest",id)
        a.hidden(peer) a.public(peer)
    end
    b.public(d) d.public(b) d.hidden(b)
    b.elapsed(30000) d.elapsed(30000)
    a.hidden(b) a.hidden(d)
    a.elapsed(35000)
    local result=a.state().comms
    assert(result.done and not result.passed and result.count==2)
    assert(result.rows[2].internal=="1/2" and result.rows[2].visible=="2/2")
    assert(result.rows[2].detail=="UCS missing from Dru")
end)
test("a command, unrelated client or closed test cannot create a passing receipt",function()
    local a,b,d,id=begin()
    b.receive("Dru",E.hidden,a.ucs[1])
    b.receive("Ada","Raid",a.ucs[1])
    assert(not b.state().comms)
    b.hidden(a)
    b.act("closeTest",id)
    b.hidden(a)
    b.act("sendTest",id)
    assert(not b.state().comms and #b.ucs==0 and #b.chat==0)
    d.hidden(a)
    d.act("sendTest",id)
    d.act("reset")
    d.elapsed(31999)
    assert(#d.ucs==1 and not d.state().comms)
    local function report(sender,bits)
        a.receive(sender,E.hidden,"C1 "..a.state().tag.." Comms report "..bits.." ["..id.."]")
    end
    report("Other","333") report("Bea","303") report("Dru","3333")
    a.elapsed(35000)
    assert(a.state().comms.count==0 and not a.state().comms.passed)
end)
test("a ready check cancels diagnostics with no stale receipt",function()
    local a,b,d,id=begin()
    b.hidden(a) b.act("sendTest",id)
    a.act("run")
    b.hidden(a)
    assert(b.state().check and not b.state().comms and not a.state().comms)
    b.elapsed(32000)
    assert(#b.ucs==1 and #b.chat==1 and b.state().check and not b.state().check.response)
end)
test("a restarted test cancels the old receipt without copying participant consent",function()
    local a,b,d,id=begin()
    b.hidden(a)
    b.act("sendTest",id)
    a.act("closeTest",id)
    a.act("testComms",a.state().token)
    b.hidden(a)
    b.hidden(a,1)
    local fresh=b.state().comms
    assert(fresh.id~=id and fresh.id==a.state().comms.id and not fresh.sent)
    b.act("sendTest",id)
    b.elapsed(31000)
    assert(#b.ucs==1 and #b.chat==1 and not d.state().comms)
end)
test("manual roster is canonical, requires a visible route and keeps a Lifeline lead per lane",function()
    local c=plan()
    c.manual="bEA"
    local p=assert(E.parse(c,"Ada"))
    assert(p.c.manual=="Bea" and p.manual.Bea and p.opener=="Ada")
    c.channel=E.hidden
    assert(not E.parse(c))
    c.channel="Raid"
    for _,bad in ipairs({"Ghost","Bea, Bea","Dru","Ada, Bea","A!da"}) do
        c.manual=bad
        assert(not E.parse(c))
    end
    c.preset,c.order,c.manual="Paired CCH","Ada, Bea, Cara, Dora","Ada, Cara"
    assert(not E.parse(c,"Bea"))
    c.manual="Ada, Bea"
    assert(E.parse(c,"Cara").opener=="Cara" and E.parse(c,"Dora").opener=="Dora")
    local a=player("Cara",c).state().macros
    assert(a.Ada.heal=="/rsay LL 1 CH on Thorne - Cara next")
    assert(a.Bea.heal=="/rsay LL 1 CH on Thorne - Dora next")
end)
test("manual two-line social validates sender, lane position, target, successor and timeout",function()
    local c=plan()
    c.manual,c.backup="Ada",""
    local h=player("Bea",c)
    assert(not h.state().canTest)
    h.act("run")
    local id=h.state().check.id
    h.receive("Ada","Raid","LL 1 Ready on Thorne")
    h.act("beginHeal",id,h.state().token)
    assert(h.state().check.complete)
    h.act("begin",id)
    local function call(line) h.receive("Ada","Raid",line) end
    local first="11111 INC CH on Thorne 11111"
    local last="11111 Bea you're next!! 11111"
    h.receive("Other","Raid",first)
    h.receive("Ada","Group",first)
    call("11111 INC CH on Mist 11111")
    call("11111 INC CH on %T 11111")
    call(last)
    call(first)
    call("11111 INC CH on Another 11111")
    call(last)
    call("LL 2 CH on Thorne - Bea next")
    call("LL 1 CH on Thorne - Other next")
    call("LL 1 Skip on Other - Bea next")
    call(first)
    call("11111 Wrong you're next!! 11111")
    call("22222 Bea you're next!! 22222")
    h.elapsed(15000)
    call(last)
    assert(#h.ucs==2 and h.state().active=="Ada")
    call("11111  INC CH on Thorne 11111")
    h.elapsed(2000)
    call(last) call(last)
    assert(#h.ucs==3 and h.state().turn and #h.chat==2)
    h.act("resend",h.state().resendId)
    assert(h.ucs[4]==h.ucs[3] and #h.chat==2 and h.state().turn)
end)
test("format tokens, collisions and expansion limits are checked before saving and after a tank swap",function()
    local c=plan()
    local base=assert(E.parse(c,"Ada"))
    c.fmtHeal="LL {slot} CH on {tank} - {next} next"
    assert(E.parse(c,"Ada").tag==base.tag)
    for _,bad in ipairs({false,1,{},string.rep("x",97),"{slot} {next}","{tank} {next}",
        "{slot} {tank}", "{slot} {tank} {next} {other}","{slot} {tank} {next}\n",
        "/cast {slot} {tank} {next}","{slot} {tank} {next} #1#","{slot} {tank} {next} %S",
        "{sl%Tot} {tank} {next}","{slot} {tank} {next} $","{slot} {tank} {next} |"}) do
        c.fmtHeal=bad
        assert(not E.parse(c,"Ada"),tostring(bad))
    end
    c.fmtHeal="ll {slot} Skip on %T - {next} next"
    assert(not E.parse(c,"Ada"))
    c.fmtHeal="[{slot}] {healer} CH on {tank} >>> {next}!"
    c.fmtDecline="LL {slot}  READY on %T"
    assert(not E.parse(c,"Ada"))
    c.fmtDecline=""
    local p=assert(E.parse(c,"Ada"))
    assert(p.custom and p.tag~=base.tag)
    local e=E.new({me="Ada",now=function() return 0 end},c)
    assert(e.schedule(c).formats.heal=="[2] Bea CH on Thorne >>> Ada!")
    c.fmtHeal="{slot} "..("{tank} "):rep(6).."{next}"
    p=assert(E.parse(c,"Ada"))
    assert(not E.adjusted(p,("T"):rep(32),"",3000))
    c.target=("T"):rep(32)
    assert(not E.parse(c,"Ada"))
end)

test("custom paired calls have lane-local slots, senders, wraparound and a literal guild cue",function()
    local c=plan()
    c.preset,c.order,c.manual,c.backup="Paired CCH","Ada, Bea, Cara, Dora, Ella","Bea, Ella",""
    c.fmtIncoming="*** [{marker}] {healer} CH %T ***"
    c.fmtNext="{slot} >>> {next} you're up! (+)"
    local h=player("Ada",c)
    local m=h.state().macros
    assert(m.Ella.incoming=="/rsay *** [33333] Ella CH %T ***" and m.Bea.next=="/rsay 1 >>> Dora you're up! (+)")
    assert(m.Ella.next=="/rsay 3 >>> Ada you're up! (+)")
    local ella=player("Ella",c)
    h.act("run")
    ella.hidden(h)
    assert(ella.state().manualSelf and not ella.state().check)
    local d=player("Dora",c)
    assert(d.state().macros.Ella.incoming==m.Ella.incoming)
    d.act("run")
    local id=d.state().check.id
    d.act("manualReady",id,"Bea")
    d.act("begin",id)
    local function call(body) d.receive("Bea","Raid",body) end
    local inc="*** [11111] Bea CH Thorne ***"
    local cue="1 >>> Dora you're up! (+)"
    call(cue)
    call(inc)
    call("*** [11111] Bea CH Other ***")
    call(cue)
    call(inc)
    call("1 >>> Dora you're up! +")
    assert(not d.state().turn)
    call(inc)
    d.elapsed(14999)
    call(cue)
    assert(d.state().turn and #d.ucs==3)
end)

test("manual assignment preserves other replies, ignores late Ready, respects a veto and clears on Recheck",function()
    local c=plan()
    c.order,c.backup="Ada, Bea, Cara",""
    local a,b,d=player("Ada",c),player("Bea",c),player("Cara",c)
    a.act("run")
    local id=a.state().check.id
    b.hidden(a)
    d.hidden(a)
    d.act("reply",id,"Ready")
    a.hidden(d)
    b.act("reply",id,"Ready")
    a.failed="Raid"
    a.act("useManual",id,"Bea")
    assert(#a.ucs==1 and a.state().check.canManual.Bea)
    a.failed=nil
    a.act("useManual",id,"Bea")
    b.hidden(a)
    a.hidden(b)
    assert(a.state().check.count==2 and a.state().check.replies.Bea=="Manual")
    assert(b.state().check.manualSelf and b.state().manualSelf and not b.state().turn)
    a.act("manualReady",id,"Bea")
    assert(a.state().check.complete)
    b.act("reply",id,"Not ready")
    a.hidden(b)
    a.act("manualReady",id,"Bea")
    assert(not a.state().check.complete and a.state().check.replies.Bea=="Not ready")
    a.act("check",id)
    b.hidden(a)
    assert(not a.state().manual.Bea and not b.state().manualSelf and not a.state().macros)
    local fresh=a.state().check
    assert(fresh.id~=id and fresh.count==1 and fresh.canManual.Bea)
    a.act("useManual",fresh.id,"Bea")
    a.elapsed(60000)
    assert(not a.state().check and a.state().manualNames=="")
end)

test("a matching lane and turn are required to recover a lost manual assignment",function()
    local c=plan()
    c.order,c.backup="Ada, Bea, Cara",""
    local a,b,d=player("Ada",c),player("Bea",c),player("Cara",c)
    a.act("run")
    b.hidden(a)
    d.hidden(a)
    local id=a.state().check.id
    d.act("reply",id,"Ready")
    a.hidden(d)
    a.act("useManual",id,"Bea")
    b.hidden(a)
    a.receive("Bea","Raid","LL 2 Ready on Thorne")
    a.act("begin",id)
    b.hidden(a)
    d.hidden(a)
    a.act("skip",a.state().token)
    b.hidden(a)
    d.hidden(a)
    b.act("heal",b.state().token)
    b.elapsed(10000)
    assert(b.state().mode=="Manual" and not b.state().turn and #b.ucs==0)
    a.receive("Bea","Raid","LL 2 CH on Thorne - Cara next")
    local call=a.ucs[#a.ucs]
    d.receive("Bea",E.hidden,call)
    d.receive("Ada",E.hidden,(call:gsub("Thorne","Impostor")))
    assert(not d.state().manual.Bea and not d.state().turn)
    d.hidden(a)
    assert(d.state().manual.Bea and d.state().turn)
    d.act("stop")
    assert(not d.state().manual.Bea)
end)

test("cover and heal checks the live request before accepting and cannot cast twice",function()
    local c=plan()
    c.preset,c.second,c.manual="Alternating tanks","Mist","Bea"
    local a,d=player("Ada",c),player("Dru",c)
    a.act("run")
    d.hidden(a)
    local id=a.state().check.id
    d.act("reply",id,"Ready")
    a.hidden(d)
    a.act("manualReady",id,"Bea")
    a.act("begin",id)
    d.hidden(a)
    a.act("skip",a.state().token)
    d.hidden(a)
    a.act("cover","Bea","Mist")
    d.hidden(a)
    local offer=d.state().pendingCover.id
    local token=d.state().token
    local casts=0
    function d.cast(_,aim,tank,confirm)
        assert(aim=="tank" and tank=="Mist")
        local ok,why=confirm()
        if not ok then return false,why end
        casts=casts+1
        return true
    end
    d.act("coverHeal",offer,"stale")
    d.act("coverHeal","old",token)
    local send=d.sendUcs
    d.sendUcs=function() return false end
    d.act("coverHeal",offer,token)
    assert(casts==0 and d.state().pendingCover.id==offer and #d.ucs==1)
    d.sendUcs=send
    d.act("coverHeal",offer,token)
    d.act("coverHeal",offer,token)
    assert(casts==1 and #d.ucs==3 and d.state().mode=="Standby")
    a.hidden(d,2)
    a.receive("Bea","Raid","LL 2 Skip on Mist - Ada next")
    assert(a.state().active=="Dru")
    a.hidden(d,3)
    assert(a.state().turn)
    a.act("cover","Ada","Thorne")
    d.hidden(a)
    offer=d.state().pendingCover.id
    d.elapsed(10000)
    d.act("coverHeal",offer,token)
    assert(casts==1 and not d.state().pendingCover)
end)
print(count.." communications checks passed")
