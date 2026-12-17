"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");
const Lifeline = require("../model.js");

function rehearsal() {
  let ms = 10000;
  const chain = new Lifeline(() => ms);
  return { chain, advance: delta => { ms += delta; } };
}

test("live swaps keep the saved plan, reviewed slots, turn and current timer intact", () => {
  const { chain, advance } = rehearsal();
  const plan = chain.signature;
  const item = chain.draft("Liora", "heal");
  assert.ok(chain.save(item, 3));
  assert.ok(chain.place("Liora", 3, 0));
  assert.ok(chain.distribute("Hidden UCS"));
  assert.ok(chain.respond("Aldren", 1, "Accepted"));
  assert.ok(chain.respond("Nysera", 1, "Accepted", undefined, "Nysera", undefined, false));
  chain.run();
  advance(750);
  const change = chain.reviewLive("Liora", "tank", {slot: "target", name: "Kael"});
  const delay = chain.reviewLive("Liora", "delay", 2.4);
  assert.equal(chain.target, "Thorne");
  assert.equal(chain.applyLive(change), "");
  assert.match(chain.applyLive(delay), /Stale/);
  assert.equal(chain.applyLive(chain.reviewLive("Liora", "delay", 2.4)), "");
  assert.equal(chain.targetFor("Aldren"), "Kael");
  assert.equal(chain.targetFor("Nysera"), "Thorne");
  assert.equal(chain.gap("Aldren"), 2.4);
  assert.equal(chain.gap("Nysera"), 3);
  assert.equal(chain.signature, plan);
  assert.equal(chain.revision, 1);
  assert.equal(chain.active, "Liora");
  assert.equal(chain.remaining, 2250);
  assert.ok(chain.events.every(e => !e.text.includes("/cast")));
  assert.ok(chain.valid(item));
  assert.equal(chain.member("Liora").bar[0], 3);
  assert.equal(chain.press(item), "");
  assert.match(chain.events[0].text, /\/rsay Healing Kael - Aldren next in 2.4s/);
  assert.match(chain.events[2].text, /target pc =Kael/);
  assert.match(item.lines[0], /Thorne/);
  assert.equal(chain.active, "Aldren");
  assert.equal(chain.remaining, 2400);
  assert.ok(chain.followLive("Aldren", false));
  assert.equal(chain.target, "Thorne");
  assert.ok(chain.followLive("Aldren", true));
  assert.equal(chain.target, "Kael");
  assert.equal(chain.applyLive(chain.reviewLive("Liora", "end")), "");
  assert.equal(chain.target, "Thorne");
  assert.equal(chain.remaining, 2400);
  assert.ok(chain.valid(item));
});

test("only successful explicit live confirmations can announce a visible tank or delay change", () => {
  const { chain, advance } = rehearsal();
  chain.distribute("Hidden UCS");
  const notices = () => chain.events.map(e => e.text).filter(text => text.startsWith("/rsay") || text.startsWith("@"));
  const swap = chain.reviewLive("Liora", "tank", {slot: "target", name: "Kael"});
  assert.equal(swap.notice, "/rsay Tank swap  Thorne to Kael");
  assert.deepEqual(notices(), []);
  chain.setHealth("Kael", "Confirmed dead");
  assert.match(chain.applyLive(swap, true), /living/);
  assert.deepEqual(notices(), []);
  chain.setHealth("Kael", "Alive");
  assert.equal(chain.applyLive(swap, true), "");
  assert.match(chain.applyLive(swap, true), /Stale/);
  assert.equal(chain.applyLive(chain.reviewLive("Liora", "delay", 2.5), false), "");
  assert.deepEqual(notices(), [swap.notice]);
  const delay = chain.reviewLive("Liora", "delay", 2.8);
  assert.equal(delay.notice, "/rsay First gap on Kael  2.5s to 2.8s");
  assert.ok(chain.applyLive({...delay, notice: "/rsay edited"}, true));
  assert.equal(chain.applyLive(delay, true), "");
  assert.equal(chain.applyLive(chain.reviewLive("Liora", "permissions", {...chain.live.rules, fallback: true}), true), "");
  chain.setHealth("Liora", "Disconnected");
  chain.run();
  advance(16000);
  chain.tick();
  chain.setHealth("Liora", "Alive");
  assert.equal(chain.applyLive(chain.reviewLive("Liora", "end"), true), "");
  assert.deepEqual(notices(), [delay.notice, swap.notice]);
});

test("visible change notices follow only raid or the existing joined call channel", () => {
  for (const channel of ["Joined channel", "Group", "Tell next", "Silent", "Hidden UCS"]) {
    const { chain } = rehearsal();
    assert.ok(chain.configure({...chain.plan, channel, channelName: "RaidHeals", channelNumber: 7}, chain.order));
    chain.distribute("Hidden UCS");
    const change = chain.reviewLive("Liora", "delay", 2.8);
    const expected = channel === "Joined channel" ? "@RaidHeals First gap on Thorne  3s to 2.8s" : undefined;
    assert.equal(change.notice, expected);
    assert.equal(chain.applyLive(change, true), "");
    assert.deepEqual(chain.events.filter(e => e.text.includes("First gap on")).map(e => e.text), expected ? [expected] : []);
    if (expected) {
      chain.setUcsChannel("Named", "RaidHeals");
      chain.distribute("Hidden UCS");
      assert.equal(chain.reviewLive("Liora", "delay", 2.8).notice, undefined);
    }
  }
});

test("compact controls follow the current operator’s rights and reject stale targets", () => {
  const { chain, advance } = rehearsal();
  const hidden = {tank: false, delay: false, target: ""};
  assert.deepEqual(chain.quickActions, hidden);
  chain.distribute("Hidden UCS");
  assert.deepEqual(chain.quickActions, {tank: true, delay: true, target: ""});
  chain.live.selectedTarget = "Kael";
  const swap = () => chain.reviewLive("Liora", "tank", {slot: "target", name: "Kael"}, true);
  const pending = swap();
  chain.live.selectedTarget = "Velora";
  assert.match(chain.applyLive(pending, true), /Target changed/);
  chain.live.selectedTarget = "Kael";
  chain.setHealth("Kael", "Confirmed dead");
  assert.equal(chain.quickActions.target, "");
  assert.match(chain.applyLive(pending, true), /Target changed/);
  chain.setHealth("Kael", "Alive");
  assert.ok(chain.respond("Aldren", chain.revision, "Accepted"));
  chain.selectOperator("Aldren");
  assert.deepEqual(chain.quickActions, hidden);
  assert.match(chain.applyLive(pending, true), /Operator changed/);
  chain.selectOperator("Liora");
  assert.equal(chain.quickActions.target, "");
  chain.live.selectedTarget = "Kael";
  const policy = changes => chain.applyLive(chain.reviewLive("Liora", "permissions", {...chain.live.rules, ...changes}));
  assert.equal(policy({tank: false, fallback: true}), "");
  assert.match(chain.applyLive(pending, true), /Stale/);
  assert.ok(swap().error);
  assert.deepEqual(chain.quickActions, {tank: false, delay: true, target: ""});
  assert.equal(policy({tank: true, delay: false}), "");
  chain.selectOperator("Aldren");
  chain.setHealth("Liora", "Zoning");
  advance(14999);
  assert.deepEqual(chain.quickActions, hidden);
  advance(1);
  assert.deepEqual(chain.quickActions, {tank: true, delay: false, target: ""});
  chain.live.selectedTarget = "Kael";
  const rescue = chain.reviewLive("Aldren", "tank", {slot: "target", name: "Kael"}, true);
  chain.setHealth("Liora", "Alive");
  assert.match(chain.applyLive(rescue, true), /Fallback/);
  assert.deepEqual(chain.quickActions, hidden);
  assert.equal(chain.target, "Thorne");
  assert.ok(chain.events.every(e => !e.text.startsWith("/rsay") && !e.text.includes("/cast")));
  assert.ok(chain.configure({...chain.plan, style: "relay"}, chain.order));
  chain.distribute("Hidden UCS");
  assert.deepEqual(chain.quickActions, {tank: true, delay: false, target: ""});
});

test("live rights require a session, reviewed delegates or confirmed coordinator death", () => {
  const { chain } = rehearsal();
  chain.distribute("Raid");
  assert.match(chain.reviewLive("Liora", "delay", 2).error, /Hidden UCS/);
  chain.distribute("Hidden UCS");
  assert.equal(chain.followLive("Aldren", true), false);
  assert.ok(chain.respond("Aldren", 1, "Accepted"));
  assert.ok(chain.followLive("Elowen", true)); // Observer, still on group duty.
  assert.equal(chain.member("Elowen").role, "Group");
  assert.match(chain.reviewLive("Aldren", "delay", 2).error, /Only the coordinator/);
  const manage = changes => chain.reviewLive("Liora", "permissions", {...chain.live.rules, ...changes});
  for (const delegates of [[], ["Aldren", "Aldren"], ["Liora"], ["Nobody"], chain.order.slice(1)])
    assert.ok(manage({role: "Named delegates", delegates}).error);
  assert.equal(chain.applyLive(manage({role: "Named delegates", delegates: ["Aldren"], fallback: true})), "");
  assert.match(chain.reviewLive("Aldren", "permissions", chain.live.rules).error, /Only the coordinator/);
  assert.equal(chain.applyLive(chain.reviewLive("Aldren", "delay", 2)), "");
  for (const state of ["Alive", "Unknown"]) {
    chain.health.set("Liora", state);
    assert.match(chain.reviewLive("Elowen", "delay", 4).error, /confirmed/);
  }
  chain.health.set("Liora", "Confirmed dead");
  const pending = chain.reviewLive("Elowen", "delay", 4);
  chain.health.set("Liora", "Alive");
  assert.match(chain.applyLive(pending), /confirmed/);
  chain.health.set("Liora", "Confirmed dead");
  assert.equal(chain.applyLive(chain.reviewLive("Elowen", "delay", 4)), "");
  assert.equal(chain.gap("Aldren"), 4);
  chain.health.set("Liora", "Alive");
  assert.equal(chain.applyLive(manage({role: "Any raid member", tank: false, delay: false})), "");
  assert.match(chain.reviewLive("Elowen", "delay", 3).error, /disabled/);
  assert.match(chain.reviewLive("Liora", "tank", {slot: "target", name: "Kael"}).error, /disabled/);
  assert.equal(chain.applyLive(manage({delay: true})), "");
  assert.equal(chain.applyLive(chain.reviewLive("Elowen", "delay", 3)), "");
  const review = chain.reviewLive("Liora", "delay", 4);
  chain.setRaidLeader("Aldren");
  assert.equal(chain.live, null);
  assert.match(chain.applyLive(review), /Stale/);
  chain.setUcsChannel("Auto raid", "", false);
  assert.equal(chain.distribute("Hidden UCS"), false);
  assert.equal(chain.syncStatus("Aldren"), "Not sent");
});

test("downtime fallback waits for 15 seconds without contact and closes on reconnect", () => {
  const { chain, advance } = rehearsal();
  chain.distribute("Hidden UCS");
  chain.followLive("Elowen", true);
  const review = () => chain.reviewLive("Elowen", "delay", 2);
  chain.setHealth("Liora", "Disconnected");
  advance(16000);
  assert.ok(review().error);
  chain.setHealth("Liora", "Alive");
  assert.equal(chain.applyLive(chain.reviewLive("Liora", "permissions", {...chain.live.rules, fallback: true})), "");
  for (const state of ["Unknown", "Other zone"]) {
    chain.setHealth("Liora", state);
    advance(20000);
    assert.ok(review().error);
  }
  for (const state of ["Zoning", "Disconnected"]) {
    chain.setHealth("Liora", state);
    advance(14999);
    assert.ok(review().error);
    advance(1);
    const pending = review();
    assert.equal(pending.error, undefined);
    chain.setHealth("Liora", "Alive");
    assert.match(chain.applyLive(pending), /confirmed/);
    assert.ok(review().error);
  }
  chain.setHealth("Liora", "Linkdead");
  assert.equal(chain.applyLive(review()), "");
  chain.setHealth("Liora", "Alive");
  assert.equal(chain.gap("Liora"), 2);
  assert.equal(chain.fallbackReason, "");
  assert.equal(chain.liveDenied("Liora", "delay"), "");
});

test("alternating tank slots validate a living replacement again on confirm", () => {
  const { chain } = rehearsal();
  const plan = {...chain.plan, style: "alternate", second: "Kael"};
  assert.ok(chain.configure(plan, chain.order.slice(0, 4), "Mira"));
  chain.distribute("Hidden UCS");
  assert.ok(chain.respond("Aldren", chain.revision, "Accepted"));
  const swap = name => chain.reviewLive("Liora", "tank", {slot: "second", name});
  for (const name of ["Thorne", "Kael", "Outsider"]) assert.ok(swap(name).error);
  const review = swap("Velora");
  chain.health.set("Velora", "Confirmed dead");
  assert.match(chain.applyLive(review), /living/);
  chain.health.set("Velora", "Unknown");
  assert.match(swap("Velora").error, /living/);
  chain.health.set("Velora", "Alive");
  assert.equal(chain.applyLive(swap("Velora")), "");
  assert.equal(chain.targetFor("Aldren"), "Velora");
  assert.equal(chain.target, "Thorne");
  assert.equal(chain.plan.second, "Kael");
});

test("live delays shift every uneven gap and reject a shift outside the full range", () => {
  const { chain } = rehearsal();
  const plan = {...chain.plan, style: "continuous", cast: 10, recovery: 2.5, recast: 0, buffer: 0};
  assert.ok(chain.configure(plan, chain.order.slice(0, 3)));
  const startSession = () => {
    chain.distribute("Hidden UCS");
    for (const name of chain.order) assert.ok(chain.respond(name, chain.revision, "Accepted"));
    chain.run();
    chain.pause();
  };
  startSession();
  const delay = seconds => chain.reviewLive("Liora", "delay", seconds);
  for (const value of [0, .5, 60.1, 2.11, NaN, "4"]) assert.ok(delay(value).error);
  assert.equal(chain.applyLive(delay(4.3)), "");
  assert.deepEqual(chain.order.map(name => chain.gap(name)), [4.3, 4.3, 4.299]);
  assert.deepEqual(chain.plan.gaps, [4.167, 4.167, 4.166]);
  assert.equal(chain.mode, "paused");
  assert.equal(chain.remaining, 4166);
  assert.ok(chain.configure({...chain.plan, style: "stagger", gaps: [2.5, 3.5, 3]}, chain.order));
  assert.equal(chain.live, null);
  startSession();
  assert.ok(delay(60).error);
  assert.equal(chain.applyLive(delay(2)), "");
  assert.deepEqual(chain.order.map(name => chain.gap(name)), [2, 3, 2.5]);
});

test("pause preserves the remainder and a missed call waits for a manual action", () => {
  const { chain, advance } = rehearsal();
  chain.run();
  advance(1100);
  chain.pause();
  advance(9000);
  assert.equal(chain.mode, "paused");
  assert.equal(chain.remaining, 1900);
  chain.run();
  advance(1899);
  assert.equal(chain.tick(), false);
  advance(1);
  assert.equal(chain.tick(), true);
  const count = chain.events.length;
  advance(30000);
  chain.run();
  assert.equal(chain.tick(), false);
  assert.equal(chain.events.length, count);
  assert.equal(chain.mode, "missed");
  assert.equal(chain.remaining, 0);
  assert.equal(chain.active, "Liora");
  assert.equal(chain.press(chain.draft("Liora", "heal")), "");
  assert.equal(chain.active, "Aldren");
  assert.equal(chain.mode, "running");
  assert.equal(chain.remaining, 3000);
});

test("emergency only calls for help, skip advances one slot, and rotation wraps", () => {
  const { chain, advance } = rehearsal();
  chain.run();
  advance(750);
  const emergency = chain.draft("Liora", "emergency");
  assert.equal(emergency.lines.length, 1);
  assert.match(emergency.lines[0], /^\/rsay Extra heals needed on Thorne/);
  assert.equal(chain.press(emergency), "");
  assert.equal(chain.events[0].text, emergency.lines[0]);
  assert.equal(chain.remaining, 2250);
  for (const name of chain.order) {
    assert.equal(chain.active, name);
    const skip = chain.draft(name, "skip");
    assert.equal(skip.lines.length, 1);
    assert.ok(skip.lines[0].includes(chain.next + " next in 3.0s"));
    assert.equal(chain.press(skip), "");
    assert.equal(chain.remaining, 3000);
  }
  assert.equal(chain.active, "Liora");
});

test("an unavailable healer holds the chain and a ready backup covers only one slot", () => {
  const { chain } = rehearsal();
  chain.run();
  chain.setStatus("Brom", "Out of mana");
  assert.equal(chain.mode, "running");
  chain.setStatus("Liora", "Out of mana");
  chain.cover();
  chain.run();
  assert.equal(chain.mode, "paused");
  assert.equal(chain.active, "Liora");
  assert.ok(chain.press(chain.draft("Liora", "heal")));
  chain.setStatus("Brom", "Ready");
  chain.cover();
  assert.equal(chain.active, "Brom");
  assert.equal(chain.scheduled, "Liora");
  assert.equal(chain.next, "Aldren");
  chain.run();
  const cover = chain.draft("Brom", "heal", "Liora");
  assert.notEqual(cover.label, chain.draft("Brom", "heal", "Mira").label);
  assert.ok(cover.label.length <= 15);
  assert.match(cover.lines[2], /Healing .*Aldren next/);
  assert.equal(chain.press(cover), "");
  assert.equal(chain.active, "Aldren");
  assert.equal(chain.covering, false);
  chain.setStatus("Nysera", "Offline");
  assert.equal(chain.press(chain.draft("Aldren", "heal")), "");
  assert.equal(chain.mode, "paused");
  assert.equal(chain.press(chain.draft("Nysera", "skip")), "");
  assert.equal(chain.active, "Caelis");
});

test("reassigning healers updates the rotation and preserves a minimum pair", () => {
  const { chain } = rehearsal();
  assert.equal(chain.assign("Liora", "Backup", ""), false);
  assert.equal(chain.assign("Elowen", "Tank", ""), false);
  assert.equal(chain.assign("Brom", "Group", "Group 2"), true);
  assert.equal(chain.member("Brom").note, "Group 2");
  assert.equal(chain.backup, undefined);
  assert.equal(chain.assign("Liora", "Backup", ""), true);
  assert.equal(chain.backup.name, "Liora");
  assert.equal(chain.assign("Aldren", "Other", "Cures"), true);
  assert.equal(chain.assign("Mira", "Group", "Group 4"), true);
  assert.equal(chain.assign("Caelis", "Group", "Group 5"), false);
  assert.deepEqual(chain.order, ["Nysera", "Caelis"]);
  assert.equal(chain.assign("Brom", "Tank", ""), true);
  assert.deepEqual(chain.order, ["Nysera", "Caelis", "Brom"]);
});

test("settings and order control exact targeting, spell, channel, and next call", () => {
  const { chain } = rehearsal();
  chain.run();
  const plan = { spell: "Light of Dawn", target: "Venn", channel: "Group", interval: 2.5 };
  chain.configure(plan, [...chain.order].reverse());
  assert.equal(chain.mode, "idle");
  assert.equal(chain.remaining, 2500);
  assert.equal(chain.active, "Mira");
  assert.deepEqual(chain.draft("Mira", "heal").lines, [
    "/target pc =Venn",
    '/cast "=Light of Dawn"',
    "/gsay Healing Venn - Caelis next in 2.5s"
  ]);
  chain.configure({ ...plan, channel: "Tell next" }, chain.order);
  assert.match(chain.draft("Liora", "skip").lines[0], /^\/tell Mira .*Mira next/);
});

test("save, place and press are separate per-healer actions with no overwrites", () => {
  const { chain } = rehearsal();
  const liora = chain.member("Liora");
  const first = chain.draft("Liora", "heal");
  const second = chain.draft("Aldren", "heal");
  assert.equal(chain.free("Liora"), 3);
  assert.equal(chain.save(first, 2), false);
  assert.equal(chain.save(first, 3), true);
  assert.equal(chain.save(chain.draft("Liora", "skip"), 3), false);
  assert.equal(chain.free("Aldren"), 3);
  assert.equal(chain.place("Aldren", 3, 0), false);
  assert.equal(chain.save(second, 3), true);
  assert.ok(liora.bar.every(value => value === null));
  assert.equal(chain.place("Liora", 3, 0), true);
  assert.equal(chain.place("Liora", 3, 0), false);
  assert.equal(chain.member("Aldren").bar[0], null);
  assert.ok(chain.press(second));
  assert.equal(chain.active, "Liora");
  assert.equal(chain.press(liora.socials[liora.bar[0]]), "");
  assert.equal(chain.active, "Aldren");
  assert.equal(chain.mode, "idle");
});

test("full social lists and stale reviews fail closed", () => {
  const { chain } = rehearsal();
  const draft = chain.draft("Liora", "heal");
  chain.member("Aldren").socials.fill(chain.draft("Aldren", "heal"));
  assert.equal(chain.free("Aldren"), -1);
  assert.equal(chain.save(chain.draft("Aldren", "skip"), -1), false);
  assert.equal(chain.save(draft, 3), true);
  chain.configure({ ...chain.plan, target: "Venn" }, chain.order);
  assert.equal(chain.valid(draft), false);
  assert.equal(chain.save(draft, 4), false);
  assert.equal(chain.place("Liora", 3, 0), false);
  assert.ok(chain.press(draft));
  assert.equal(chain.active, "Liora");
  const revised = chain.draft("Liora", "heal");
  chain.configure(chain.plan, [...chain.order].reverse());
  assert.equal(chain.valid(revised), false);
});

test("staggered timing waits on missed turns and relay advances only after a manual call", () => {
  const { chain, advance } = rehearsal();
  chain.configure({ ...chain.plan, style: "stagger", spell: "Greater Healing", interval: 2 }, chain.order);
  chain.run();
  advance(4000);
  assert.equal(chain.tick(), true);
  assert.equal(chain.active, "Liora");
  assert.ok(chain.events.every(e => !e.text.includes("/cast")));
  const heal = chain.draft("Liora", "heal");
  assert.match(heal.lines[2], /Healing Thorne - Aldren next in 2.0s/);
  chain.configure({ ...chain.plan, style: "relay" }, chain.order);
  assert.equal(chain.valid(heal), false);
  chain.run();
  advance(10000);
  assert.equal(chain.mode, "idle");
  assert.equal(chain.tick(), false);
  const call = chain.draft("Liora", "heal");
  assert.deepEqual(call.lines, ["/rsay Handoff for Thorne - Aldren next"]);
  assert.equal(chain.press(call), "");
  assert.equal(chain.active, "Aldren");
  assert.ok(chain.events.every(e => !e.text.includes("/cast")));
});

test("on-demand heals stay local to one player and cannot start a chain or retarget a group", () => {
  const { chain, advance } = rehearsal();
  for (const style of ["tank", "group", "spot", "hot", "cure"]) {
    const { spell } = Lifeline.styles[style];
    chain.configure({ ...chain.plan, style, spell }, [...chain.order].reverse());
    chain.run();
    chain.cover();
    advance(10000);
    assert.equal(chain.tick(), false);
    assert.equal(chain.mode, "idle");
    assert.equal(chain.active, "Liora");
    assert.equal(chain.valid(chain.draft("Liora", "skip")), false);
    const item = chain.draft("Liora", "heal");
    const expected = [`/cast "=${spell}"`];
    if (style === "tank") expected.unshift("/target pc =Thorne");
    assert.deepEqual(item.lines, expected);
    const before = chain.events.filter(e => e.text.includes("/cast")).length;
    assert.equal(chain.press(item), "");
    assert.equal(chain.active, "Liora");
    assert.equal(chain.press(chain.draft("Liora", "emergency")), "");
    assert.equal(chain.events.filter(e => e.text.includes("/cast")).length, before + 1);
  }
});

test("distribution carries a plan revision, requires manual replies and never invokes a button", () => {
  const { chain } = rehearsal();
  const { revision } = chain;
  chain.setStatus("Mira", "Offline");
  assert.equal(chain.distribute("/cast"), false);
  assert.equal(chain.distribute("Channel 11"), false);
  assert.equal(chain.distribute("Tells"), true);
  assert.equal(chain.recipients.length, 6);
  assert.equal(chain.syncStatus("Mira"), "Not sent");
  assert.equal(chain.syncStatus("Brom"), "Pending");
  assert.equal(chain.syncStatus("Elowen"), "Not sent");
  assert.deepEqual(chain.member("Aldren").offer, { revision, route: "Tells", status: "Pending" });
  assert.equal(chain.respond("Aldren", revision, "Ready"), false);
  assert.equal(chain.respond("Aldren", revision, "Accepted", "/cast"), false);
  assert.equal(chain.respond("Aldren", revision, "Accepted", "Remedy", "Liora"), false);
  assert.equal(chain.respond("Aldren", revision, "Accepted", "Remedy"), true);
  assert.equal(chain.respond("Aldren", revision, "Ready"), true);
  assert.equal(chain.respond("Aldren", revision, "Accepted"), false);
  assert.equal(chain.respond("Nysera", revision, "Declined"), true);
  assert.equal(chain.respond("Brom", revision, "Accepted", "Complete Heal", "Aldren"), true);
  assert.match(chain.draft("Brom", "heal", "Aldren").lines[2], /Healing .*Nysera next/);
  assert.match(chain.draft("Aldren", "heal").lines[1], /Remedy/);
  assert.match(chain.draft("Liora", "heal").lines[1], /Complete Heal/);
  assert.equal(chain.syncStatus("Nysera"), "Declined");
  chain.setStatus("Mira", "Ready");
  for (const route of ["Raid", "Group", "Channel 10"]) {
    assert.equal(chain.distribute(route), true);
    assert.equal(chain.member("Mira").offer.route, route);
    assert.equal(chain.syncStatus("Aldren"), "Ready");
    assert.equal(chain.syncStatus("Nysera"), "Pending");
  }
  assert.ok(chain.people.every(p => p.socials.every(s => !s) && p.bar.every(s => s === null)));
  assert.ok(chain.events.every(e => !e.text.includes("/cast")));
  assert.equal(chain.active, "Liora");
});

test("an order edit invalidates every old approval and social even for unchanged neighbors", () => {
  const { chain } = rehearsal();
  chain.distribute("Group");
  const prior = chain.revision;
  chain.respond("Liora", prior, "Accepted");
  chain.respond("Liora", prior, "Ready");
  const item = chain.draft("Liora", "heal");
  assert.ok(chain.save(item, 3));
  assert.ok(chain.place("Liora", 3, 2));
  chain.configure({ ...chain.plan }, chain.order);
  assert.equal(chain.syncStatus("Liora"), "Ready");
  chain.configure(chain.plan, ["Liora", "Aldren", "Caelis", "Nysera", "Mira"]);
  assert.equal(chain.revision, prior + 1);
  assert.deepEqual(chain.draft("Liora", "heal").lines, item.lines);
  assert.ok(chain.recipients.every(name => chain.syncStatus(name) === "Needs update"));
  assert.ok(chain.press(item));
  assert.equal(chain.valid(item), false);
  assert.equal(chain.active, "Liora");
  chain.distribute("Raid");
  assert.equal(chain.respond("Liora", prior, "Accepted"), false);
  assert.equal(chain.syncStatus("Liora"), "Pending");
  chain.assign("Brom", "Group", "Group 3");
  assert.equal(chain.syncStatus("Liora"), "Needs update");
  assert.equal(chain.recipients.includes("Brom"), false);
});

test("a shared personal heal stays on the accepting character without a rotation", () => {
  const { chain } = rehearsal();
  chain.configure({ ...chain.plan, style: "group", spell: "Word of Healing", channel: "Silent" }, chain.order);
  assert.ok(chain.distribute("Raid"));
  assert.ok(!chain.recipients.includes("Brom"));
  assert.equal(chain.valid(chain.draft("Mira", "heal")), false);
  assert.equal(chain.respond("Mira", chain.revision, "Accepted", "Remedy"), false);
  assert.ok(chain.respond("Mira", chain.revision, "Accepted"));
  assert.equal(chain.active, "Liora");
  chain.player = "Mira";
  assert.equal(chain.active, "Mira");
  assert.equal(chain.valid(chain.draft("Mira", "emergency")), false);
  assert.equal(chain.press(chain.draft("Mira", "heal")), "");
  assert.equal(chain.events[0].text, 'Mira · /cast "=Word of Healing"');
  assert.equal(chain.active, "Mira");
  chain.configure({ ...chain.plan, style: "cch", spell: "Complete Heal" }, chain.order);
  assert.equal(chain.draft("Liora", "heal").lines.length, 2);
  assert.equal(chain.press(chain.draft("Liora", "skip")), "");
  assert.equal(chain.events[0].text, "Liora skipped locally.");
  assert.equal(chain.configure({ ...chain.plan, style: "relay" }, chain.order), false);
});

test("no downtime rounds cumulative boundaries, keeps the full cycle and never casts on expiry", () => {
  const { chain, advance } = rehearsal();
  const plan = { ...chain.plan, style: "continuous", cast: 10, recovery: 2.5, recast: 0, buffer: 0 };
  assert.ok(chain.configure(plan, chain.order));
  assert.equal(chain.plan.interval, 2.5);
  assert.equal(chain.cycle, 12.5);
  chain.setStatus("Nysera", "Out of mana");
  assert.equal(chain.cycle, 12.5);
  chain.assign("Mira", "Group", "Group 6");
  chain.assign("Caelis", "Other", "Cures");
  assert.deepEqual(chain.plan.gaps, [4.167, 4.167, 4.166]);
  assert.equal(chain.offset("Nysera"), 8.334);
  assert.equal(chain.remaining, 4166);
  assert.ok(chain.configure({ ...plan, recast: 3, buffer: .5 }, chain.order));
  assert.equal(chain.cycle, 13.5);
  assert.equal(chain.configure({ ...plan, cast: .1, recovery: .1 }, chain.order), false);
  chain.run();
  advance(5000);
  assert.ok(chain.tick());
  assert.equal(chain.active, "Liora");
  assert.ok(chain.events.every(e => !e.text.includes("/cast")));
});

test("paired lanes advance and expire independently and cannot share the backup at once", () => {
  const { chain, advance } = rehearsal();
  const plan = { ...chain.plan, style: "paired", interval: 5 };
  assert.equal(chain.configure(plan, chain.order.slice(0, 3)), false);
  assert.ok(chain.configure(plan, chain.order));
  assert.equal(chain.next, "Nysera");
  assert.equal(chain.cycle, 15);
  assert.equal(chain.after("Caelis"), "Aldren");
  chain.run();
  advance(2000);
  chain.lane = 1;
  chain.run();
  assert.equal(chain.active, "Aldren");
  assert.equal(chain.cycle, 10);
  advance(3100);
  assert.ok(chain.tick());
  assert.equal(chain.mode, "running");
  assert.equal(chain.remaining, 1900);
  chain.cover();
  chain.lane = 0;
  assert.equal(chain.mode, "missed");
  chain.cover();
  assert.equal(chain.active, "Liora");
  assert.equal(chain.press(chain.draft("Brom", "skip", "Aldren")), "");
  assert.equal(chain.active, "Caelis");
  assert.equal(chain.press(chain.draft("Liora", "heal")), "");
  assert.equal(chain.active, "Nysera");
  assert.equal(chain.remaining, 5000);
});

test("alternating targets wrap and staggered delays follow each outgoing healer", () => {
  const { chain } = rehearsal();
  const plan = { ...chain.plan, style: "alternate", second: "Kael", channel: "Raid" };
  assert.equal(chain.configure(plan, chain.order), false);
  assert.ok(chain.configure(plan, chain.order.slice(0, 4), "Mira"));
  assert.equal(chain.member("Mira").role, "Group");
  for (const target of ["Thorne", "Kael", "Thorne", "Kael", "Thorne"]) {
    const item = chain.draft(chain.active, "heal");
    assert.equal(chain.target, target);
    assert.equal(item.lines[0], "/target pc =" + target);
    assert.ok(item.lines[2].startsWith("/rsay "));
    assert.equal(chain.press(item), "");
  }
  const stagger = { ...chain.plan, style: "stagger", gaps: [2.5, 3, 3.5, 3] };
  assert.ok(chain.configure(stagger, chain.order));
  assert.equal(chain.offset("Caelis"), 9);
  assert.equal(chain.cycle, 12);
  assert.match(chain.draft("Liora", "heal").lines[2], /2\.5s$/);
  assert.equal(chain.press(chain.draft("Liora", "skip")), "");
  assert.equal(chain.remaining, 2500);
  assert.equal(chain.configure({ ...stagger, gaps: [3] }, chain.order), false);
});

test("joined call channels use each healer's number independently of the distribution route", () => {
  const { chain } = rehearsal();
  const plan = { ...chain.plan, channel: "Joined channel", channelNumber: 6, channelName: "RaidHeals" };
  assert.equal(chain.configure({ ...plan, channelName: "Heals:password" }, chain.order), false);
  assert.equal(chain.configure({ ...plan, channelNumber: 11 }, chain.order), false);
  assert.ok(chain.configure(plan, chain.order));
  chain.distribute("Channel 9");
  assert.equal(chain.respond("Aldren", chain.revision, "Accepted", "Remedy", "Aldren", 0), false);
  assert.ok(chain.respond("Aldren", chain.revision, "Accepted", "Remedy", "Aldren", 10));
  assert.equal(chain.member("Aldren").offer.route, "Channel 9");
  assert.equal(chain.callLabel("Aldren"), "/10 RaidHeals");
  assert.match(chain.draft("Aldren", "heal").lines.at(-1), /^\/10 Healing .*Nysera next/);
  assert.match(chain.draft("Liora", "skip").lines[0], /^\/6 Skipping/);
  assert.match(chain.draft("Aldren", "emergency").lines[0], /^\/10 Extra heals needed on/);
});

test("manual social export has at most one player-initiated gem request, no targeting and no active actions", () => {
  const { chain } = rehearsal();
  const profile = { gem: 12, target: "Velora", next: "Ari", number: 2 };
  const plain = (type, values = profile) => chain.plainSocial("Liora", type, "Liora", values);
  assert.deepEqual(plain("heal"), ["/cast 12", "/rsay Healing Velora - Ari next in 3.0s"]);
  for (const gem of [0, 13, 1.2, "1\n/cast 2", undefined]) assert.deepEqual(plain("heal", { ...profile, gem }), []);
  for (const key of ["target", "next"]) assert.deepEqual(plain("heal", { ...profile, [key]: "/cast 4" }), []);
  chain.configure({ ...chain.plan, channel: "Tell next" }, chain.order);
  assert.deepEqual(plain("skip"), ["/tell Ari Skipping Velora - Ari next in 3.0s"]);
  assert.deepEqual(plain("emergency"), ["/tell Ari Extra heals needed on Velora"]);
  assert.deepEqual(chain.plainSocial("Brom", "heal", "Liora", { ...profile, gem: 4 }),
    ["/cast 4", "/tell Ari Healing Velora - Ari next in 3.0s"]);
  chain.configure({ ...chain.plan, channel: "Joined channel", channelName: "Healing", channelNumber: 6 }, chain.order);
  assert.ok(plain("heal")[1].startsWith("/2 "));
  assert.deepEqual(plain("heal", { ...profile, number: -1 }), []);
  for (const [style, preset] of Object.entries(Lifeline.styles)) {
    const plan = { ...chain.plan, style, channel: "Group", second: "Kael", cast: 10, recovery: 2.5, recast: 0, buffer: 0 };
    assert.ok(chain.configure(plan, chain.order.slice(0, 4)));
    for (const kind of ["heal", "skip", "emergency"]) {
      const lines = plain(kind);
      assert.ok(lines.length <= 2);
      assert.equal(lines.filter(line => line === "/cast 12").length, kind === "heal" && !preset.callsOnly ? 1 : 0);
      assert.ok(lines.every(line => /^\/(cast 12$|gsay )/.test(line)));
    }
  }
  assert.ok(chain.people.every(p => !p.offer && p.socials.every(s => s === null)));
  assert.ok(chain.events.every(e => !e.text.includes("/cast")));
});

test("Sentinel is opt-in and drops alerts while absent or paused without delaying the rehearsal", () => {
  const { chain, advance } = rehearsal();
  assert.equal(chain.alerts.enabled, false);
  for (const state of ["Off", "Absent", "Paused"]) {
    chain.reset();
    if (state !== "Off") chain.setAlerts({ ...chain.alerts, enabled: true, service: state });
    chain.run();
    advance(2300);
    chain.tick();
    assert.equal(chain.notice, null);
    advance(700);
    assert.ok(chain.tick());
    assert.equal(chain.mode, "missed");
    assert.equal(chain.notice, null);
  }
  assert.ok(chain.setAlerts({ ...chain.alerts, service: "Available" }));
  chain.tick();
  assert.equal(chain.notice, null);
  assert.equal(chain.active, "Liora");
  assert.ok(chain.events.every(e => !e.text.includes("/cast")));
});

test("Sentinel cues the local turn and once in its last second, and reports missed turns in that lane", () => {
  const { chain, advance } = rehearsal();
  chain.setAlerts({ ...chain.alerts, enabled: true, style: "Banner + voice" });
  chain.run();
  assert.equal(chain.notice.kind, "turn");
  assert.equal(chain.notice.style, "Banner + voice");
  advance(1999);
  chain.tick();
  assert.equal(chain.notice.kind, "turn");
  advance(1);
  chain.tick();
  assert.equal(chain.notice.kind, "due");
  const due = chain.notice;
  advance(900);
  chain.tick();
  assert.equal(chain.notice, due);
  advance(100);
  chain.tick();
  assert.equal(chain.notice.kind, "missed");
  assert.equal(chain.active, "Liora");
  assert.ok(chain.events.every(e => !e.text.includes("/cast")));
  chain.press(chain.draft("Liora", "skip"));
  advance(2000);
  chain.tick();
  assert.equal(chain.notice, null);
  advance(1000);
  chain.tick();
  assert.match(chain.notice.text, /Aldren/);
  chain.configure({ ...chain.plan, interval: 1 }, chain.order);
  chain.run();
  advance(900);
  chain.tick();
  assert.equal(chain.notice.kind, "turn");
  chain.reset();
  chain.setAlerts({ ...chain.alerts, turn: false, due: false });
  chain.run();
  advance(1200);
  chain.tick();
  assert.equal(chain.notice, null);
});

test("Sentinel backup and SOS cues follow the simulated listener, lane and chat destination", () => {
  const { chain } = rehearsal();
  chain.configure({ ...chain.plan, style: "paired", interval: 5, channel: "Tell next" }, chain.order);
  chain.setAlerts({ ...chain.alerts, enabled: true, listener: "Nysera" });
  chain.run();
  chain.press(chain.draft("Aldren", "emergency"));
  chain.press(chain.draft("Nysera", "emergency"));
  chain.press(chain.draft("Mira", "emergency"));
  assert.equal(chain.notice, null);
  chain.press(chain.draft("Liora", "emergency"));
  assert.equal(chain.notice.kind, "sos");
  assert.equal(chain.active, "Liora");
  chain.setAlerts({ ...chain.alerts, listener: "Brom" });
  chain.cover();
  assert.equal(chain.notice.kind, "cover");
  chain.reset();
  chain.setAlerts({ ...chain.alerts, cover: false });
  chain.run();
  chain.cover();
  assert.equal(chain.notice, null);
});

test("Sentinel flags a new incoming plan and alerts the lead only after every peer is ready", () => {
  const { chain } = rehearsal();
  chain.setAlerts({ ...chain.alerts, listener: "Aldren", enabled: true });
  chain.distribute("Group");
  assert.equal(chain.notice.kind, "offer");
  chain.setAlerts({ ...chain.alerts, listener: "Liora" });
  for (const name of chain.order.slice(1)) {
    chain.respond(name, chain.revision, "Accepted");
    chain.respond(name, chain.revision, "Ready");
    assert.equal(chain.notice, null);
  }
  chain.respond("Brom", chain.revision, "Accepted", "Complete Heal", "Mira");
  chain.respond("Brom", chain.revision, "Ready");
  assert.equal(chain.notice.kind, "ready");
  assert.ok(chain.people.every(p => p.socials.every(s => s === null)));
  chain.setAlerts({ ...chain.alerts, listener: "Mira", offer: false });
  chain.configure({ ...chain.plan, target: "Kael" }, chain.order);
  chain.distribute("Tells");
  assert.equal(chain.notice, null);
});

test("personal libraries support edits, rename, copies and deletion without applying", () => {
  const {chain} = rehearsal();
  const data = new Map();
  const store = {getItem: k => data.get(k), setItem: (k, v) => data.set(k, v)};
  const book = new Lifeline.PresetBook(chain, store);
  const draft = {plan: {...chain.plan, style: "continuous", cast: 10, recovery: 2.5, recast: 0, buffer: 0},
    order: [...chain.order], backup: "Brom"};
  assert.equal(book.save("Liora", "Friday", draft), "");
  assert.match(book.save("Liora", "FRIDAY", draft), /already exists/);
  assert.equal(book.save("Liora", "Friday 2", draft), "");
  draft.plan.cast = 12;
  draft.order.reverse();
  assert.equal(book.save("Liora", "Weekend", draft, "Friday"), "");
  const [weekend, copy] = new Lifeline.PresetBook(chain, store).list("Liora");
  assert.equal(weekend.name, "Weekend");
  assert.equal(weekend.plan.interval, 2.9);
  assert.equal(copy.plan.interval, 2.5);
  assert.equal(copy.order[0], "Liora");
  assert.equal(weekend.order[0], "Mira");
  assert.deepEqual(book.list("Mira"), []);
  assert.equal(book.remove("Liora", "Weekend"), "");
  assert.equal(book.list("Liora").length, 1);
  assert.equal(chain.plan.style, "cch");
  assert.equal(chain.revision, 1);
  chain.run();
  assert.equal(chain.applyDraft(weekend), false);
  chain.reset();
  assert.equal(chain.applyDraft(weekend), true);
  assert.equal(chain.revision, 2);
  assert.equal(chain.active, "Mira");
  assert.equal(chain.idle, true);
  assert.equal(chain.cycle, 14.5);
});

test("Auto raid follows the leader quietly and never falls back outside a raid", () => {
  const {chain} = rehearsal();
  assert.equal(chain.ucsMode, "Auto raid");
  assert.equal(chain.ucsAudience, "LLRaid0fdcd19c");
  assert.equal(Lifeline.raidRoom("LIORA"), chain.ucsAudience);
  assert.ok(chain.ucsReady("Aldren"));
  const count = chain.events.length;
  assert.ok(chain.setRaidLeader(""));
  assert.equal(chain.ucsAudience, "");
  assert.equal(chain.ucsStatus, "no raid");
  assert.equal(chain.distribute("Hidden UCS"), false);
  assert.equal(chain.setRaidLeader("Unknown"), false);
  assert.ok(chain.setRaidLeader("Aldren"));
  assert.equal(chain.ucsAudience, Lifeline.raidRoom("Aldren"));
  assert.equal(chain.events.length, count);
  assert.equal(chain.plan.channel, "Raid");
  assert.equal(chain.active, "Liora");
});

test("Named rooms and joined membership use ordinary UCS channels", () => {
  const {chain} = rehearsal();
  const generated = chain.generateRoom();
  assert.match(generated, /^LL[0-9a-f]{8}$/);
  assert.notEqual(chain.generateRoom(), generated);
  assert.equal(chain.ucsMode, "Auto raid");
  assert.ok(chain.setUcsChannel("Named", generated, false));
  assert.equal(chain.ucsStatus, "off");
  assert.equal(chain.ucsAudience, generated);
  assert.deepEqual(Lifeline.ucsModes, ["Auto raid", "Named"]);
  assert.equal(chain.reservedRoom("HSAddons"), false);
  for (const room of ["", "1raid", "Team:secret", "a".repeat(25), "Raid 1"]) {
    assert.equal(chain.setUcsChannel("Named", room), false);
    assert.equal(chain.ucsAudience, generated);
  }
  assert.ok(chain.setUcsChannel("Joined only", "Team7"));
  assert.equal(chain.ucsStatus, "not joined");
  assert.equal(chain.distribute("Hidden UCS"), false);
  chain.mockJoined.add("team7");
  assert.ok(chain.ucsReady("Liora"));
  assert.ok(chain.distribute("Hidden UCS"));
  chain.setRaidLeader("");
  assert.equal(chain.ucsAudience, "Team7");
  assert.equal(chain.syncStatus("Aldren"), "Pending");
  assert.equal(chain.setUcsChannel("Default"), false);
  assert.equal(chain.ucsAudience, "Team7");
  assert.ok(chain.setUcsChannel("Named", "HSAddons"));
  assert.equal(chain.ucsMode, "Named");
  assert.equal(chain.ucsAudience, "HSAddons");
  assert.equal(chain.reservedRoom("hsaddons"), true);
  assert.equal(chain.reservedRoom("Team7"), false);
  assert.ok(chain.mockJoined.has("team7"));
  assert.ok(chain.ucsReady("Liora"));
  assert.equal(chain.syncStatus("Aldren"), "Not sent");
});

test("leader changes invalidate hidden offers and buttons and stop only a hidden rotation", () => {
  const {chain} = rehearsal();
  const book = new Lifeline.PresetBook(chain);
  const plan = {...chain.plan, channel: "Hidden UCS"};
  assert.equal(book.save("Liora", "Round", {plan, order: chain.order, backup: "Brom"}), "");
  assert.ok(book.send("Liora", "Round", "Hidden UCS").length);
  const offer = book.inbox.get("Aldren");
  chain.run();
  chain.setRaidLeader("Mira");
  assert.equal(chain.mode, "running");
  assert.match(book.receive("Aldren", offer, "New round"), /changed/);
  assert.ok(chain.configure(plan, chain.order));
  assert.ok(chain.distribute("Hidden UCS"));
  assert.ok(chain.respond("Aldren", chain.revision, "Accepted"));
  assert.ok(chain.respond("Aldren", chain.revision, "Ready"));
  const item = chain.draft("Liora", "heal");
  chain.run();
  chain.setRaidLeader("Brom");
  assert.equal(chain.syncStatus("Aldren"), "Not sent");
  assert.equal(chain.mode, "idle");
  assert.match(chain.press(item), /Plan changed/);
  chain.setRaidLeader("Mira");
  assert.equal(chain.valid(item), false);
});

test("mock UCS listeners keep readiness separate from ordinary call channels", () => {
  const {chain} = rehearsal();
  const {revision} = chain;
  chain.setMockUcs([]);
  assert.equal(chain.distribute("Hidden UCS"), false);
  assert.equal(chain.setMockUcs(["Unknown"]), false);
  assert.equal(chain.setMockUcs(["Liora", "Aldren", "Elowen", "Mira"]), true);
  chain.setStatus("Mira", "Offline");
  assert.ok(chain.distribute("Hidden UCS"));
  assert.equal(chain.syncStatus("Aldren"), "Pending");
  for (const name of ["Mira", "Elowen", "Brom"]) assert.equal(chain.syncStatus(name), "Not sent");
  assert.match(chain.draft("Liora", "heal").lines.at(-1), /^\/rsay Healing/);
  assert.ok(chain.respond("Aldren", revision, "Accepted"));
  chain.setMockUcs(["Liora"]);
  assert.equal(chain.respond("Aldren", revision, "Ready"), false);
  chain.setMockUcs(["Liora", "Aldren"]);
  assert.ok(chain.respond("Aldren", revision, "Ready"));
  assert.match(chain.events[0].text, /Liora via mock UCS/);
  assert.ok(chain.distribute("Raid"));
  assert.equal(chain.syncStatus("Aldren"), "Pending");
  assert.ok(chain.respond("Aldren", revision, "Declined"));
  assert.match(chain.events[0].text, /tell Liora/);
  assert.equal(chain.active, "Liora");
  assert.equal(chain.revision, revision);
});

test("mock hidden handoffs never export plain commands or advance for a disconnected healer", () => {
  const {chain} = rehearsal();
  chain.setMockUcs([]);
  const plan = {...chain.plan, channel: "Hidden UCS"};
  assert.equal(chain.configure({...plan, style: "tank"}, chain.order), false);
  assert.ok(chain.configure(plan, chain.order));
  assert.ok(chain.distribute("Tells"));
  assert.equal(chain.respond("Aldren", chain.revision, "Accepted"), false);
  const item = chain.draft("Liora", "heal");
  assert.match(item.lines.at(-1), /^Mock UCS · Healing Thorne - Aldren/);
  assert.deepEqual(chain.plainSocial("Liora", "heal", "Liora", {gem: 5, target: "Thorne", next: "Aldren"}), []);
  const before = chain.events.length;
  assert.match(chain.press(item), /needs mock UCS/);
  assert.equal(chain.active, "Liora");
  assert.equal(chain.events.length, before);
  chain.setMockUcs(["Liora", "Aldren"]);
  assert.ok(chain.respond("Aldren", chain.revision, "Accepted"));
  assert.equal(chain.press(item), "");
  assert.equal(chain.active, "Aldren");
  assert.match(chain.events[0].text, /^Mock UCS/);
  assert.equal(chain.press(chain.draft("Aldren", "skip")), "");
  assert.match(chain.events[0].text, /^Mock UCS · Skipping/);
});

test("hidden preset rehearsal shares only with mock listeners and still requires review", () => {
  const {chain} = rehearsal();
  chain.setMockUcs([]);
  const book = new Lifeline.PresetBook(chain);
  const draft = {plan: {...chain.plan, channel: "Hidden UCS"}, order: chain.order, backup: "Brom"};
  assert.equal(book.save("Liora", "Tank team", draft), "");
  assert.deepEqual(book.send("Liora", "Tank team", "Hidden UCS"), []);
  chain.setMockUcs(["Liora", "Elowen", "Mira"]);
  chain.setStatus("Mira", "Offline");
  assert.deepEqual(book.send("Liora", "Tank team", "Hidden UCS"), ["Elowen"]);
  const offer = book.inbox.get("Elowen");
  assert.equal(offer.via, "Hidden UCS");
  assert.deepEqual(book.list("Elowen"), []);
  assert.equal(book.receive("Elowen", offer, "My team"), "");
  assert.equal(book.list("Elowen")[0].plan.channel, "Hidden UCS");
  assert.equal(chain.plan.channel, "Raid");
  assert.equal(chain.syncStatus("Elowen"), "Not sent");
});

test("a shared preset carries typed fields, requires review and cannot replace a saved name", () => {
  const {chain} = rehearsal();
  const book = new Lifeline.PresetBook(chain);
  const draft = {plan: {...chain.plan, channel: "Joined channel", channelName: "Heals", channelNumber: 5,
    compact: true, follow: true, notes: "private", command: "/cast 1"}, order: chain.order,
    backup: "Brom", bar: [3], socials: [4]};
  assert.equal(book.save("Liora", "Plan 1", draft), "");
  assert.deepEqual(book.send("Liora", "Plan 1", "Tells", "Elowen"), ["Elowen"]);
  assert.deepEqual(book.list("Elowen"), []);
  const first = book.inbox.get("Elowen");
  assert.deepEqual(Object.keys(first).sort(), ["backup", "name", "order", "plan", "sender", "via"]);
  assert.deepEqual(first.plan, {style: "cch", channel: "Joined channel", channelName: "Heals",
    target: "Thorne", interval: 3, spell: "Complete Heal"});
  chain.setStatus("Brom", "Offline");
  const sent = book.send("Liora", "Plan 1", "Raid");
  assert.equal(sent.length, 6);
  assert.ok(!sent.includes("Brom"));
  assert.match(book.receive("Elowen", first, "Plan 1", 1), /changed/);
  const offer = book.inbox.get("Elowen");
  assert.ok(book.receive("Elowen", offer, "Plan 1", 11));
  assert.equal(book.receive("Elowen", offer, "Plan 1", 2), "");
  assert.equal(book.list("Elowen")[0].plan.channelNumber, 2);
  assert.equal(book.list("Liora")[0].plan.channelNumber, 5);
  book.send("Liora", "Plan 1", "Channel 6");
  assert.match(book.receive("Elowen", book.inbox.get("Elowen"), "Plan 1", 3), /already exists/);
  assert.equal(chain.syncStatus("Mira"), "Not sent");
  assert.equal(chain.revision, 1);
  assert.ok(chain.people.every(person => person.socials.every(slot => slot === null)));
});

test("saved choices reject invalid values, malformed storage and failed writes", () => {
  const {chain} = rehearsal();
  const draft = {plan: chain.plan, order: chain.order, backup: "Brom"};
  const data = [{...draft, name: "Good"}, {...draft, name: "good"}, {...draft, name: "/bad"},
    {...draft, name: "Invalid", plan: {...chain.plan, spell: "unknown"}}];
  const book = new Lifeline.PresetBook(chain, {getItem: () => JSON.stringify(data), setItem: () => {throw Error();}});
  assert.deepEqual(book.list("Liora").map(item => item.name), ["Good"]);
  assert.match(book.remove("Liora", "Good"), /unavailable/);
  assert.equal(book.list("Liora").length, 1);
  const memory = new Lifeline.PresetBook(chain);
  for (const name of ["", "-bad", "abc!", "a".repeat(33), "<script>"]) assert.ok(memory.save("Liora", name, draft));
  for (const plan of [{style: "__proto__"}, {target: "Bad"}, {interval: 0}, {style: "stagger", gaps: [1]},
    {channel: "Joined channel", channelNumber: 1, channelName: "Raid:password"}])
    assert.ok(memory.save("Liora", "Invalid", {...draft, plan: {...draft.plan, ...plan}}));
  for (const order of [["Liora"], ["Aldren", "Brom"], ["Liora", "Liora"], ["Liora", "Unknown"]])
    assert.ok(memory.save("Liora", "Invalid", {...draft, order}));
  assert.deepEqual(memory.list("Liora"), []);
  for (let i = 0; i < 24; ++i) assert.equal(memory.save("Liora", "Setup " + i, draft), "");
  assert.match(memory.save("Liora", "Too many", draft), /full/);
  assert.equal(memory.save("Liora", "Raid's 2nd-team.v2_1", draft, "Setup 0"), "");
});

test("every healing style survives a save and load, including rotation and backup edits", () => {
  const {chain} = rehearsal();
  const library = new Lifeline.PresetBook(chain);
  const order = ["Brom", "Liora", "Mira", "Aldren"];
  for (const [style, option] of Object.entries(Lifeline.styles)) {
    const plan = {...chain.plan, target: "Thorne", style, spell: option.spell, second: "Kael", interval: 3,
      cast: 10, recovery: 2.5, recast: 0, buffer: 0, gaps: [2, 3, 4, 3]};
    assert.equal(library.save("Liora", style, {plan, order, backup: "Caelis"}), "");
    assert.equal(chain.applyDraft(library.list("Liora").at(-1)), true);
    assert.equal(chain.plan.style, style);
    assert.deepEqual(chain.order, order);
    assert.equal(chain.backup.name, "Caelis");
    assert.equal(chain.member("Nysera").role, "Group");
    assert.equal(chain.mode, "idle");
    assert.equal(chain.events.some(e => e.text.includes("/cast")), false);
  }
});
