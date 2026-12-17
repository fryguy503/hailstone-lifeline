"use strict";

// Names are stable IDs in this fixed, synthetic roster.
class Lifeline {
  // Example spell choices and spacing for this rehearsal, not spell data or game rules.
  static styles = {
    cch: { name: "Even CCH", spell: "Complete Heal", timed: true, interval: 3 },
    continuous: { name: "No downtime CCH", spell: "Complete Heal", timed: true },
    stagger: { name: "Staggered CCH", spell: "Complete Heal", timed: true, interval: 3 },
    paired: { name: "Paired CCH", spell: "Complete Heal", timed: true, interval: 5 },
    alternate: { name: "Alternating tanks", spell: "Complete Heal", timed: true, interval: 3 },
    relay: { name: "Manual relay", callsOnly: true },
    tank: { name: "Fast tank heal", spell: "Remedy", direct: true },
    group: { name: "Group heal", spell: "Word of Healing", direct: true, ownGroup: true },
    spot: { name: "Spot heal", spell: "Remedy", direct: true, current: true },
    hot: { name: "Heal over time", spell: "Celestial Healing", direct: true, current: true },
    cure: { name: "Cure", spell: "Cure Poison", direct: true, current: true }
  };
  static channels = ["Raid", "Group", "Joined channel", "Silent"];
  static ucs = "Hidden UCS";
  static ucsModes = ["Auto raid", "Named"];
  static validRoom(name) {
    return typeof name === "string" && /^[A-Za-z][A-Za-z0-9]{0,23}$/.test(name);
  }
  static roomTag(text) {
    let hash = 5381;
    for (const letter of text) hash = (33 * hash + letter.charCodeAt(0)) >>> 0;
    return hash.toString(16).padStart(8, "0");
  }
  static raidRoom(leader) {
    return leader ? "LLRaid" + Lifeline.roomTag(leader.toLowerCase()) : "";
  }
  static tanks = ["Thorne", "Kael", "Velora"];
  static liveRoles = ["Coordinator only", "Named delegates", "Any raid member"];
  static health = ["Alive", "Confirmed dead", "Unknown"];
  static coordinatorStates = [...Lifeline.health, "Other zone", "Zoning", "Disconnected", "Linkdead"];
  static contactGrace = 15000;
  static validNumber(n) { return Number.isInteger(n) && n >= 1 && n <= 10; }
  static spells = ["Complete Heal", "Greater Healing", "Superior Healing", "Remedy"];
  static routes = ["Tells", "Raid", "Group", Lifeline.ucs, ...Array.from({length: 10}, (_, i) => "Channel " + (i + 1))];
  static alertStyles = ["Banner", "Banner + chime", "Banner + voice"];
  static alertServices = ["Available", "Absent", "Paused"];
  static alertCategories = {
    turn: "Your turn", due: "Due & missed turns", cover: "Backup & SOS", offer: "Hotkey sync"
  };
  static spellsFor(style) {
    return ["group", "hot", "cure"].includes(style) ? [Lifeline.styles[style].spell] : Lifeline.spells;
  }

  static spacing(plan, count) {
    // Round cumulative boundaries to milliseconds so uneven divisions don't shorten the cycle.
    const cycle = Math.round((plan.cast + Math.max(plan.recovery, plan.recast) + plan.buffer) * 1000);
    const boundary = i => Math.ceil(cycle * i / count);
    return Array.from({length: count}, (_, i) => (boundary(i + 1) - boundary(i)) / 1000);
  }
  static validGaps(gaps) { return gaps.every(gap => gap >= .5 && gap <= 60); }

  constructor(now = () => performance.now()) {
    this.now = now;
    this.people = [
      ["Liora", 94], ["Aldren", 87], ["Nysera", 76], ["Caelis", 92], ["Mira", 68],
      ["Brom", 98, "Backup"], ["Elowen", 84, "Group", "Group 3"], ["Torvik", 80, "Other", "Cures & spot heals"]
    ].map(([name, mana, role = "Tank", note = ""], index) => ({
      name, mana, role, note, index, status: "Ready",
      job: index === 6 ? "Druid" : index === 7 ? "Shaman" : "Cleric",
      socials: Array(120).fill(null), bar: Array(10).fill(null)
    }));
    this.order = this.people.filter(p => p.role === "Tank").map(p => p.name);
    this.plan = { style: "cch", spell: "Complete Heal", target: "Thorne", channel: "Raid", interval: 3 };
    this.revision = 1;
    // The offline raid rehearses ordinary UCS membership without connecting to a server.
    this.ucsMode = "Auto raid";
    this.ucsEnabled = true;
    this.raidLeader = "Liora";
    this.ucsName = "";
    this.generatedRooms = 0;
    this.mockJoined = new Set();
    this.mockUcs = new Set(this.people.map(p => p.name));
    this.presetInbox = new Map();
    this.raidNames = [...this.people.map(p => p.name), ...Lifeline.tanks];
    this.health = new Map(this.raidNames.map(name => [name, "Alive"]));
    this.live = null;
    this.sessionNumber = 0;
    this.alerts = {
      enabled: false, service: "Available", style: "Banner", listener: "Liora",
      turn: true, due: true, cover: true, offer: true
    };
    this.recentAlerts = {};
    this.events = [];
    this.reset();
    this.log("Chain ready. Start the countdown or rehearse a turn manually.");
  }

  member(name) { return this.people.find(p => p.name === name); }
  get style() { return Lifeline.styles[this.plan.style || "cch"]; }
  get target() {
    if (this.style.ownGroup) return "Your group";
    if (this.style.current) return "Current target";
    return this.targetFor(this.scheduled, this.active);
  }
  targetFor(name, owner = name) {
    const settings = this.live?.applied.get(owner) || this.plan;
    return this.plan.style === "alternate" && this.order.indexOf(name) % 2 === 1
      ? settings.second : settings.target;
  }
  get paired() { return this.plan.style === "paired"; }
  laneOf(name) { return this.paired ? this.order.indexOf(name) % 2 : 0; }
  laneOrder(lane = this.lane) { return this.order.filter(name => this.laneOf(name) === lane); }
  get clock() { return this.clocks[this.lane]; }
  get mode() { return this.clock.mode; }
  get covering() { return this.clock.covering; }
  get idle() { return this.clocks.every(clock => clock.mode === "idle"); }
  get canCover() { return this.backup?.status === "Ready" && this.clocks.every(clock => !clock.covering); }
  gap(name, owner = name) {
    const base = this.plan.gaps?.[this.order.indexOf(name)] ?? this.plan.interval;
    return (Math.round(base * 1000) + (this.live?.applied.get(owner)?.delta || 0)) / 1000;
  }
  liveGaps(delta = this.live?.current.delta || 0) {
    return this.order.map(name => (Math.round(this.gap(name, null) * 1000) + delta) / 1000);
  }
  offset(name) {
    const lane = this.laneOrder(this.laneOf(name));
    return lane.slice(0, lane.indexOf(name)).reduce((sum, slot) => sum + this.gap(slot), 0);
  }
  get cycle() { return this.laneOrder().reduce((sum, slot) => sum + this.gap(slot), 0); }
  get backup() { return this.people.find(p => p.role === "Backup"); }
  get scheduled() { return this.style.direct ? this.player : this.laneOrder()[this.clock.turn]; }
  get active() { return this.covering ? this.backup.name : this.scheduled; }
  get blocked() { return this.member(this.active).status !== "Ready"; }
  after(name) {
    const lane = this.laneOrder(this.laneOf(name));
    return lane[(lane.indexOf(name) + 1) % lane.length];
  }
  get next() { return this.after(this.scheduled); }
  get remaining() {
    return this.mode === "running" ? Math.max(0, this.clock.deadline - this.now()) : this.clock.left;
  }

  log(text, tone = "") {
    this.events.unshift({ time: new Date().toTimeString().slice(0, 8), text, tone });
    this.events.length = Math.min(this.events.length, 60);
  }

  setAlerts(settings) {
    if (!this.member(settings.listener) || !Lifeline.alertStyles.includes(settings.style)
        || !Lifeline.alertServices.includes(settings.service)) return false;
    this.alerts = { ...settings };
    this.recentAlerts = {};
    this.notice = null;
    return true;
  }

  // A transient visual event is the only output. No host, sound or action dispatch.
  notify(kind, text) {
    const config = this.alerts;
    const group = {missed: "due", sos: "cover", ready: "offer"}[kind] || kind;
    if (!config.enabled || config.service !== "Available" || !config[group] || this.member(config.listener).status === "Offline") return;
    const now = this.now();
    if (now - this.recentAlerts[kind] < 1000) return;
    this.recentAlerts[kind] = now;
    this.notice = {kind, text, style: config.style, listener: config.listener, expires: now + 4000};
  }

  observing(lane) {
    const listener = this.alerts.listener;
    return this.laneOrder(lane).includes(listener) || (listener === this.backup?.name && lane === this.lane);
  }

  turnAlert() {
    if (this.active !== this.alerts.listener || this.blocked || this.style.direct) return;
    if (this.covering) this.notify("cover", "Cover " + this.scheduled + " · " + this.target);
    else this.notify("turn", "Your turn · " + (this.style.callsOnly ? "Call " + this.next : "Heal " + this.target));
  }

  clearTurnAlert() {
    if (["turn", "due", "missed", "cover"].includes(this.notice?.kind)) this.notice = null;
  }

  reset() {
    this.notice = null;
    this.lane = 0;
    this.player = this.people[0].name;
    const left = Math.round((this.plan.style === "continuous" ? this.plan.gaps.at(-1) : this.plan.interval) * 1000)
      + (this.live?.applied.get(this.order[0])?.delta || 0);
    this.clocks = Array.from({length: this.paired ? 2 : 1}, () =>
      ({turn: 0, covering: false, mode: "idle", left, duration: left, warned: false}));
  }

  tick() {
    let changed = false;
    this.clocks.forEach((clock, lane) => {
      if (clock.mode !== "running") return;
      const left = clock.deadline - this.now();
      if (left > 1000 || (left > 0 && (clock.warned || clock.duration <= 1000))) return;
      const slot = this.laneOrder(lane)[clock.turn];
      const active = clock.covering ? this.backup.name : slot;
      if (left > 0) {
        clock.warned = true;
        if (active === this.alerts.listener && this.member(active).status === "Ready")
          this.notify("due", "Heal due · " + this.targetFor(slot, active));
        return;
      }
      clock.left = 0;
      clock.mode = "missed";
      if (this.observing(lane)) this.notify("missed", "Missed turn · " + active);
      this.log(active + " missed the call. Cast late, use a backup or skip.", "warn");
      changed = true;
    });
    return changed;
  }

  run() {
    if (!this.style.timed || this.mode === "running" || this.blocked || this.mode === "missed") return;
    if (this.mode === "idle") this.turnAlert();
    this.clock.deadline = this.now() + this.clock.left;
    this.clock.mode = "running";
    this.log("Countdown started for " + this.active + ".");
  }

  pause(lane = this.lane) {
    this.tick();
    const clock = this.clocks[lane];
    if (clock.mode !== "running") return;
    clock.left = Math.max(0, clock.deadline - this.now());
    clock.mode = "paused";
    if ((clock.covering ? this.backup.name : this.laneOrder(lane)[clock.turn]) === this.alerts.listener)
      this.clearTurnAlert();
    this.log(this.paired ? "Lane " + "AB"[lane] + " paused." : "Chain paused.");
  }

  setStatus(name, status) {
    this.member(name).status = status;
    if (name === this.live?.coordinator) this.updateContact();
    this.clocks.forEach((clock, lane) => {
      const active = clock.covering ? this.backup.name : this.laneOrder(lane)[clock.turn];
      if (active === name && status !== "Ready") this.pause(lane);
    });
    this.log(name + " is " + status + (!this.style.direct && this.blocked && name === this.active ? ". Cover or skip this turn." : "."),
      status === "Ready" ? "" : "warn");
  }

  cover() {
    if (this.style.direct || !this.canCover) return;
    if (this.observing(this.lane)) this.clearTurnAlert();
    this.clock.covering = true;
    this.turnAlert();
    this.log(this.active + " will cover " + this.scheduled + " for one turn.", "accent");
  }

  get signature() {
    const p = this.plan;
    return JSON.stringify([p.style, p.spell, p.target, p.second, p.channel, p.channelName, p.channelNumber, p.interval, p.gaps,
      p.cast, p.recovery, p.recast, p.buffer, this.order, this.backup?.name]);
  }

  // Presets hold validated rehearsal choices only. Never retain a character's
  // notes, commands, approvals or local channel number in a delivery.
  preset(draft, sharing = false) {
    const {plan: p, order, backup = ""} = draft || {};
    if (!p || !Object.hasOwn(Lifeline.styles, p.style) || typeof p.style !== "string") return;
    const style = Lifeline.styles[p.style];
    const cleric = name => this.member(name)?.job === "Cleric";
    if (!Array.isArray(order) || order.length < (p.style === "paired" ? 4 : 2)
        || new Set(order).size !== order.length || !order.every(cleric)
        || (backup !== "" && (!cleric(backup) || order.includes(backup)))) return;
    if (!Lifeline.channels.includes(p.channel) && !(!style.direct && ["Tell next", Lifeline.ucs].includes(p.channel))) return;
    if (style.callsOnly && p.channel === "Silent") return;
    const plan = {style: p.style, channel: p.channel, interval: 3};
    if (!style.callsOnly) {
      if (!Lifeline.spellsFor(p.style).includes(p.spell)) return;
      plan.spell = p.spell;
    }
    if (!style.current && !style.ownGroup) {
      if (!Lifeline.tanks.includes(p.target)) return;
      plan.target = p.target;
    }
    if (p.style === "alternate") {
      if (order.length % 2 || !Lifeline.tanks.includes(p.second) || p.second === p.target) return;
      plan.second = p.second;
    }
    if (p.channel === "Joined channel") {
      if (typeof p.channelName !== "string" || !/^[A-Za-z0-9_-]{1,64}$/.test(p.channelName)) return;
      plan.channelName = p.channelName;
      if (!sharing) {
        if (!Lifeline.validNumber(p.channelNumber)) return;
        plan.channelNumber = p.channelNumber;
      }
    }
    const seconds = (value, min) => Number.isFinite(value) && value >= min && value <= 60
      && Math.round(value * 1000) / 1000 === value;
    if (p.style === "continuous") {
      for (const key of ["cast", "recovery", "recast", "buffer"]) {
        if (!seconds(p[key], key === "cast" ? .001 : 0)) return;
        plan[key] = p[key];
      }
      plan.gaps = Lifeline.spacing(plan, order.length);
      if (!Lifeline.validGaps(plan.gaps)) return;
      plan.interval = plan.gaps[0];
    } else if (style.timed) {
      if (!seconds(p.interval, .5)) return;
      plan.interval = p.interval;
      if (p.style === "stagger") {
        if (!Array.isArray(p.gaps) || p.gaps.length !== order.length || !p.gaps.every(gap => seconds(gap, .5))) return;
        plan.gaps = [...p.gaps];
      }
    }
    return {plan, order: [...order], backup: style.direct ? "" : backup};
  }

  applyDraft(draft) {
    const validated = this.preset(draft);
    if (!validated || !this.idle) return false;
    const {plan, order, backup} = validated;
    const previous = this.signature;
    const revision = this.revision;
    if (!this.configure(plan, order)) return false;
    for (const person of this.people) {
      if (order.includes(person.name)) Object.assign(person, {role: "Tank", note: ""});
      else if (person.name === backup) Object.assign(person, {role: "Backup", note: ""});
      else if (person.role === "Tank" || (!this.style.direct && person.role === "Backup"))
        Object.assign(person, {role: "Group", note: "Group 1"});
    }
    this.revision = revision + Number(previous !== this.signature);
    if (revision !== this.revision) this.live = null;
    return true;
  }

  configure(plan, order, release = null) {
    const previous = this.signature;
    if (plan.channel === Lifeline.ucs && Lifeline.styles[plan.style]?.direct) return false;
    if (plan.channel === "Joined channel" &&
        (!Lifeline.validNumber(plan.channelNumber) || !/^[A-Za-z0-9_-]{1,64}$/.test(plan.channelName || ""))) return false;
    if (plan.style === "relay" && plan.channel === "Silent") return false;
    if (plan.style === "paired" && order.length < 4) return false;
    if (plan.style === "alternate" && (!plan.second || plan.target === plan.second || order.length % 2)) return false;
    if (plan.style === "stagger" && plan.gaps && (plan.gaps.length !== order.length || !Lifeline.validGaps(plan.gaps))) return false;
    if (plan.style === "continuous" && !Lifeline.validGaps(Lifeline.spacing(plan, order.length))) return false;
    if (release) {
      if (plan.style !== "alternate" || !this.order.includes(release) || order.includes(release)) return false;
      Object.assign(this.member(release), { role: "Group", note: "Group 1" });
    }
    this.plan = { ...plan };
    this.order = [...order];
    this.recalculate();
    if (this.signature !== previous) {
      this.revision++;
      this.live = null;
    }
    this.reset();
    this.log(this.style.name + " selected. " + (this.style.direct
      ? "Press to cast as " + this.active + "." : order[0] + " leads the rotation."));
    return true;
  }

  recalculate() {
    if (this.plan.style !== "continuous") return;
    this.plan.gaps = Lifeline.spacing(this.plan, this.order.length);
    this.plan.interval = this.plan.gaps[0];
  }

  assign(name, role, note) {
    const p = this.member(name);
    if (["Tank", "Backup"].includes(role) && p.job !== "Cleric") return false;
    if (role === "Backup" && this.backup && this.backup !== p) return false;
    if (this.plan.style === "alternate" && (role === "Tank") !== (p.role === "Tank")) return false;
    if (p.role === "Tank" && role !== "Tank" && this.order.length <= (this.paired ? 4 : 2)) return false;
    if (role !== p.role && [role, p.role].some(r => r === "Tank" || r === "Backup")) {
      const slots = this.order.length + Number(role === "Tank") - Number(p.role === "Tank");
      if (this.plan.style === "continuous" && !Lifeline.validGaps(Lifeline.spacing(this.plan, slots))) return false;
      if (role === "Tank") {
        this.order.push(name);
        this.plan.gaps?.push(this.plan.interval);
      }
      if (p.role === "Tank") {
        this.plan.gaps?.splice(this.order.indexOf(name), 1);
        this.order.splice(this.order.indexOf(name), 1);
      }
      this.recalculate();
      this.revision++;
      this.live = null;
      this.reset();
    }
    Object.assign(p, { role, note });
    this.log(name + " assigned to " + (note || role + " • " + (this.style.direct ? this.target : this.plan.target)) + ".");
    return true;
  }

  // The rehearsal holds one shared plan. An invitation references that revision,
  // never commands, social contents or a hotbar address.
  get recipients() {
    return !this.style.direct && this.backup ? [...this.order, this.backup.name] : [...this.order];
  }

  syncStatus(name) {
    const offer = this.member(name).offer;
    if (!offer) return "Not sent";
    return offer.revision !== this.revision ? "Needs update" : offer.status;
  }

  get ucsAudience() {
    return this.ucsMode === "Auto raid" ? Lifeline.raidRoom(this.raidLeader) : this.ucsName;
  }

  get ucsStatus() {
    if (!this.ucsEnabled) return "off";
    if (!this.ucsAudience) return "no raid";
    if (this.ucsMode === "Joined only" && !this.mockJoined.has(this.ucsName.toLowerCase())) return "not joined";
    return "ready";
  }

  generateRoom() {
    return "LL" + Lifeline.roomTag(["Liora", Math.floor(this.now()), Math.floor(Date.now() / 1000), ++this.generatedRooms].join("|"));
  }

  reservedRoom(name) {
    return !!name && this.ucsAudience.toLowerCase() === name.toLowerCase();
  }

  setRaidLeader(leader) {
    if (leader !== "" && !this.member(leader)) return false;
    if (leader === this.raidLeader) return true;
    if (this.ucsMode === "Auto raid") return this.setUcsChannel("Auto raid", "", this.ucsEnabled, leader);
    this.raidLeader = leader;
    this.live = null;
    return true;
  }

  setUcsChannel(mode, name, enabled = true, leader = this.raidLeader) {
    const custom = mode === "Named" || mode === "Joined only";
    if ((leader !== "" && !this.member(leader)) || typeof enabled !== "boolean" ||
        (custom ? !Lifeline.validRoom(name) : mode !== "Auto raid"))
      return false;
    this.raidLeader = leader;
    this.ucsMode = mode;
    this.ucsName = custom ? name : "";
    this.ucsEnabled = enabled;
    this.resetUcs();
    return true;
  }

  resetUcs() {
    this.live = null;
    // Nothing reviewed for another audience may be sent or accepted in this one.
    const hiddenPlan = this.plan.channel === Lifeline.ucs;
    for (const p of this.people) if (hiddenPlan || p.offer?.route === Lifeline.ucs) delete p.offer;
    for (const [who, item] of this.presetInbox)
      if (item.via === Lifeline.ucs || item.plan.channel === Lifeline.ucs) this.presetInbox.delete(who);
    if (hiddenPlan) {
      this.revision++;
      this.reset();
    }
  }

  ucsReady(name) {
    if (name === this.live?.coordinator && ["Zoning", "Disconnected", "Linkdead"].includes(this.health.get(name))) return false;
    return this.ucsStatus === "ready" && this.mockUcs.has(name) && this.member(name)?.status !== "Offline";
  }

  setMockUcs(names) {
    if (!Array.isArray(names) || !names.every(name => this.member(name))) return false;
    this.mockUcs = new Set(names);
    this.updateContact();
    for (const p of this.people) {
      if (!this.mockUcs.has(p.name) && p.offer?.route === Lifeline.ucs && p.offer.status === "Pending")
        delete p.offer;
    }
    for (const [who, offer] of this.presetInbox)
      if (offer.via === Lifeline.ucs && !this.mockUcs.has(who)) this.presetInbox.delete(who);
    return true;
  }

  distribute(route) {
    if (!Lifeline.routes.includes(route) || !this.recipients.length) return false;
    const hidden = route === Lifeline.ucs;
    if (hidden && !this.ucsReady("Liora")) return false;
    if (hidden && !this.style.direct && this.raidLeader) {
      if (!this.live) this.startLive();
    } else this.live = null;
    let count = 0;
    for (const name of this.recipients) {
      const p = this.member(name);
      if (p.offer && hidden !== (p.offer.route === Lifeline.ucs)) delete p.offer;
      if (p.offer && p.offer.session !== this.live?.id) delete p.offer;
      if (hidden && !this.ucsReady(name)) continue;
      if (p.status === "Offline" || ["Accepted", "Ready"].includes(this.syncStatus(name))) continue;
      if (p.index && name === this.alerts.listener && this.syncStatus(name) !== "Pending")
        this.notify("offer", "Liora shared hotkeys · v" + this.revision);
      p.offer = { route, revision: this.revision, status: "Pending" };
      if (this.live) p.offer.session = this.live.id;
      count++;
    }
    this.log("Plan v" + this.revision + " via " + route + " · " + count + " awaiting review. "
      + (hidden ? "Mock UCS only." : "Offline healers can retry later."));
    return true;
  }

  respond(name, revision, decision, spell = this.plan.spell, slot = name, channelNumber = this.plan.channelNumber, follow = true) {
    const p = this.member(name);
    if (!this.recipients.includes(name) || revision !== this.revision || p.status === "Offline") return false;
    const previous = this.syncStatus(name);
    const hidden = p.offer?.route === Lifeline.ucs;
    if (hidden && (!this.ucsReady(name) || !this.ucsReady("Liora"))) return false;
    if (decision === "Ready") {
      if (previous !== "Accepted") return false;
    } else {
      if (previous !== "Pending" || !["Accepted", "Declined"].includes(decision)) return false;
      if (decision === "Accepted") {
        if (this.plan.channel === Lifeline.ucs && !this.ucsReady(name)) return false;
        if (!this.order.includes(slot) || (name !== slot && name !== this.backup?.name)) return false;
        if (!this.style.callsOnly && !Lifeline.spellsFor(this.plan.style).includes(spell)) return false;
        if (this.joined && !Lifeline.validNumber(channelNumber)) return false;
        Object.assign(p.offer, { spell, slot, channelNumber });
        if (follow && hidden && p.offer.session && this.live?.id === p.offer.session)
          this.live.applied.set(name, this.live.current);
      }
    }
    p.offer.status = decision;
    if (decision === "Ready" && p.index && this.alerts.listener === "Liora" &&
        this.recipients.every(peer => peer === "Liora" || this.syncStatus(peer) === "Ready"))
      this.notify("ready", "All other healers ready · v" + revision);
    if (name === this.alerts.listener && this.notice?.kind === "offer") this.notice = null;
    this.log(name + (!p.index ? " · local" : hidden ? " → Liora via mock UCS" : " → tell Liora") + " · " + decision + " v" + revision,
      decision === "Declined" ? "warn" : "good");
    return true;
  }

  localSpell(owner) {
    return ["Accepted", "Ready"].includes(this.syncStatus(owner))
      ? this.member(owner).offer.spell : this.plan.spell;
  }

  // Rehearse one coordinator and independent local copies. Live state never enters the saved plan.
  startLive() {
    const current = {target: this.plan.target, second: this.plan.second, delta: 0};
    this.health.set("Liora", "Alive");
    this.live = {
      id: ++this.sessionNumber, coordinator: "Liora", seq: 0, history: [], current, lostAt: null,
      actor: "Liora", selectedTarget: "",
      applied: new Map([["Liora", current]]),
      rules: {role: Lifeline.liveRoles[0], delegates: [], fallback: false, tank: true, delay: true}
    };
  }

  liveOnline(who) {
    return !!this.raidLeader && this.ucsStatus === "ready" && (Lifeline.tanks.includes(who) || this.ucsReady(who));
  }

  setHealth(who, state) {
    if (!this.live || !this.raidNames.includes(who)) return false;
    const coordinator = who === this.live.coordinator;
    if (!(coordinator ? Lifeline.coordinatorStates : Lifeline.health).includes(state)) return false;
    this.health.set(who, state);
    if (coordinator) this.updateContact();
    return true;
  }

  updateContact() {
    const session = this.live;
    if (!session) return;
    if (!this.liveOnline(session.coordinator)) session.lostAt ??= this.now();
    else {
      session.lostAt = null;
      session.applied.set(session.coordinator, session.current);
    }
  }

  followLive(who, enabled) {
    const session = this.live;
    if (!session || who === session.coordinator || !this.raidNames.includes(who)) return false;
    if (!enabled) return session.applied.delete(who);
    if (!this.liveOnline(who)) return false;
    if (this.recipients.includes(who) && (this.member(who).offer?.session !== session.id ||
        !["Accepted", "Ready"].includes(this.syncStatus(who)))) return false;
    session.applied.set(who, session.current);
    return true;
  }

  get contactGraceLeft() {
    const start = this.live?.lostAt;
    return start == null ? 0 : Math.max(0, start + Lifeline.contactGrace - this.now());
  }

  get fallbackReason() {
    if (!this.live?.rules.fallback) return "";
    if (this.health.get(this.live.coordinator) === "Linkdead") return "Linkdead";
    if (this.live.lostAt !== null) return this.contactGraceLeft ? "" : "No contact";
    return this.health.get(this.live.coordinator) === "Confirmed dead" ? "Dead" : "";
  }

  liveDenied(actor, kind) {
    const session = this.live;
    if (!session) return "Distribute a rotation via Hidden UCS while in a raid.";
    if (!this.liveOnline(actor)) return "Connect to the raid’s UCS channel first.";
    if (!session.applied.has(actor)) return "Open Raid to join this session and follow live changes.";
    if (session.applied.get(actor) !== session.current) return "Outdated session. Review the current settings and rejoin.";
    const {rules, coordinator} = session;
    if (kind === "end") return actor === coordinator ? "" : "Only the coordinator can end the session.";
    if (kind === "permissions") return actor === coordinator ? "" : "Only the coordinator can change permissions.";
    if (kind === "delay" && !this.style.timed) return "Call relays have no delay.";
    if (!rules[kind]) return "The coordinator disabled this control.";
    if (actor === coordinator || rules.role === "Any raid member" ||
        (rules.role === "Named delegates" && rules.delegates.includes(actor))) return "";
    if (rules.fallback) return this.fallbackReason
      ? "" : "Fallback requires a confirmed death, linkdead status or 15 seconds without coordinator contact.";
    return "Only the coordinator" + (rules.role === "Named delegates" ? " and named delegates" : "") + " can send changes.";
  }

  get replacementTanks() {
    const current = this.live?.current;
    return Lifeline.tanks.filter(name => this.health.get(name) === "Alive" &&
      name !== current?.target && name !== current?.second);
  }

  // The offline HUD simulates one operator and their current in-game selection.
  selectOperator(actor) {
    if (!this.live || !this.raidNames.includes(actor)) return false;
    if (this.live.actor !== actor) this.live.selectedTarget = "";
    this.live.actor = actor;
    return true;
  }

  get quickActions() {
    const actor = this.live?.actor;
    const tank = !this.liveDenied(actor, "tank");
    const delay = !this.liveDenied(actor, "delay");
    const target = tank && this.replacementTanks.includes(this.live.selectedTarget) ? this.live.selectedTarget : "";
    return {tank, delay, target};
  }

  reviewLive(actor, kind, input, quick = false) {
    const denied = this.liveDenied(actor, kind);
    if (denied) return {error: denied};
    const {id, seq, current} = this.live;
    const review = {id, seq, actor, kind, fallback: this.fallbackReason};
    if (quick) {
      if (actor !== this.live.actor || !["tank", "delay"].includes(kind))
        return {error: "Operator changed. Review again."};
      if (kind === "tank" && (!input?.name || input.name !== this.quickActions.target))
        return {error: "Target changed. Select a living raid tank and review again."};
      review.quick = true;
    }
    const route = this.plan.channel === "Raid" ? "/rsay"
      : this.joined && !this.reservedRoom(this.plan.channelName) ? "@" + this.plan.channelName : "";
    if (kind === "end") {
      review.summary = "End this session and return followers to their saved plan";
    } else if (kind === "permissions") {
      const {role, delegates, fallback, tank, delay} = input || {};
      if (!Lifeline.liveRoles.includes(role) || !Array.isArray(delegates) || delegates.length > 3 ||
          delegates.some(name => !this.raidNames.includes(name) || name === actor) ||
          new Set(delegates).size !== delegates.length || ![fallback, tank, delay].every(v => typeof v === "boolean"))
        return {error: "Choose up to three different raid members."};
      if (role === "Named delegates" && !delegates.length) return {error: "Select at least one delegate."};
      review.value = {role, delegates: role === "Named delegates" ? [...delegates] : [], fallback, tank, delay};
      review.summary = role + (role === "Named delegates" ? " · " + delegates.join(", ") : "");
    } else if (kind === "tank") {
      const {slot, name} = input || {};
      if (slot !== "target" && !(slot === "second" && this.plan.style === "alternate")) return {error: "Check the tank slot."};
      if (!Lifeline.tanks.includes(name) || this.health.get(name) !== "Alive") return {error: "Choose a living raid tank."};
      if (name === current.target || name === current.second) return {error: "Choose a different tank."};
      review.value = {slot, name};
      review.summary = (slot === "second" ? "Tank B" : "Tank A") + " · " + current[slot] + " → " + name;
      if (route) review.notice = route + (slot === "second" ? " Second tank swap  " : " Tank swap  ") + current[slot] + " to " + name;
    } else if (kind === "delay" && Number.isInteger(input * 10) && typeof input === "number" && input >= .5 && input <= 60) {
      const first = this.gap(this.order[0], null);
      const delta = Math.round(input * 1000) - Math.round(first * 1000);
      if (delta === current.delta) return {error: "Choose a different delay."};
      const gaps = this.liveGaps(delta);
      if (!Lifeline.validGaps(gaps))
        return {error: "Every shifted delay must stay between 0.5 and 60 seconds."};
      review.value = input;
      review.gaps = gaps;
      const oldGap = this.liveGaps()[0];
      review.summary = "First gap · " + Lifeline.seconds(oldGap) + " → " + Lifeline.seconds(input);
      if (route) review.notice = route + " First gap on " + current.target + "  " + oldGap + "s to " + input + "s";
    } else return {error: "Use 0.5 to 60 seconds in tenths."};
    return review;
  }

  applyLive(review, announce = false) {
    if (!this.live || !review || this.live.id !== review.id || this.live.seq !== review.seq)
      return "Stale review. Review the latest change first.";
    const fresh = this.reviewLive(review.actor, review.kind, review.value, review.quick);
    if (fresh.error) return fresh.error;
    if (JSON.stringify(fresh) !== JSON.stringify(review)) return "Review changed. Check the settings again.";
    const {kind, value, actor, summary} = fresh;
    const session = this.live;
    if (kind === "end") {
      this.live = null;
      this.log(actor + " ended the live session. Saved targets and delays restored.");
      return "";
    }
    if (kind === "permissions") session.rules = value;
    else {
      const next = {...session.current};
      if (kind === "tank") next[value.slot] = value.name;
      else next.delta = Math.round(value * 1000) - Math.round(this.gap(this.order[0], null) * 1000);
      session.current = next;
      if (kind === "tank" && session.selectedTarget === value.name) session.selectedTarget = "";
      for (const name of session.applied.keys()) if (this.liveOnline(name)) session.applied.set(name, next);
    }
    session.seq++;
    const last = actor + " · " + summary;
    session.history.unshift(last);
    session.history.length = Math.min(session.history.length, 4);
    this.log("Live " + session.seq + " · " + last, "accent");
    if (announce === true && fresh.notice) this.log(fresh.notice, "accent");
    return "";
  }

  get joined() { return this.plan.channel === "Joined channel"; }
  callNumber(owner) {
    return ["Accepted", "Ready"].includes(this.syncStatus(owner))
      ? this.member(owner).offer.channelNumber : this.plan.channelNumber;
  }
  callLabel(owner) {
    return this.joined ? "/" + this.callNumber(owner) + " " + this.plan.channelName : this.plan.channel;
  }
  chatPrefix(next, number) {
    if (this.plan.channel === Lifeline.ucs) return "Mock UCS ·";
    return this.joined ? "/" + number : this.plan.channel === "Raid" ? "/rsay"
      : this.plan.channel === "Group" ? "/gsay" : "/tell " + next;
  }

  // Chat already identifies the speaker. Keep both previews consistent with the Lua handoff.
  callText(type, slot, target, next, owner = null) {
    if (type === "emergency") return "Extra heals needed on " + target;
    const call = type === "skip" ? "Skipping " : this.style.callsOnly ? "Handoff for " : "Healing ";
    const delay = this.style.timed ? " in " + Lifeline.seconds(this.gap(slot, owner)) : "";
    return call + target + " - " + next + " next" + delay;
  }

  get directPlayers() {
    return [this.people[0].name, ...this.order.filter(name =>
      name !== this.people[0].name && ["Accepted", "Ready"].includes(this.syncStatus(name)))];
  }

  // A plain social is a snapshot. Chat describes the intended cast, never its outcome.
  draft(owner, type, slot = owner, spell = this.localSpell(owner), number = this.callNumber(owner), liveOwner = null) {
    const { channel } = this.plan;
    const target = this.targetFor(slot, liveOwner);
    const style = this.style;
    const next = this.after(slot);
    const chat = this.chatPrefix(next, number);
    const aim = style.ownGroup ? "group" : style.current ? "current target" : target;
    const call = chat + " " + this.callText(type, slot, aim, next, liveOwner);
    const cast = '/cast "=' + spell + '"';
    const targetCast = ["/target pc =" + target, cast];
    if (style.direct) {
      const lines = type === "skip" || (type === "emergency" && channel === "Silent") ? [] : type === "emergency" ? [call]
        : style.ownGroup || style.current ? [cast] : targetCast;
      const label = type === "emergency" ? "SOS" : style.name;
      return { owner, slot, type, label, lines, revision: this.revision };
    }
    const lines = type === "heal" && !style.callsOnly ? targetCast : [];
    if (channel !== "Silent") lines.push(call);
    // The reserve can prepare one button for each healer they might replace.
    const label = { heal: style.callsOnly ? "Call " : "Heal ", skip: "Skip ", emergency: "SOS " }[type]
      + (owner === slot ? target : "for " + slot);
    return { owner, slot, type, label, lines, revision: this.revision };
  }

  valid(draft) {
    if (!draft || !["heal", "skip", "emergency"].includes(draft.type)) return false;
    if (draft.type === "emergency" && this.plan.channel === "Silent") return false;
    if (this.style.direct) {
      if (!this.directPlayers.includes(draft.owner) || draft.slot !== draft.owner || draft.type === "skip") return false;
    } else {
      if (!this.order.includes(draft.slot)) return false;
      if (draft.owner !== draft.slot && this.backup?.name !== draft.owner) return false;
    }
    return JSON.stringify(draft) === JSON.stringify(this.draft(draft.owner, draft.type, draft.slot));
  }

  static seconds(value) {
    return value.toFixed(Math.round(value * 1000) % 100 ? 3 : 1) + "s";
  }

  // Manual text export only. A normal social cannot check the selected target,
  // the memorized spell, chat membership, turn order or the result of /cast.
  plainSocial(owner, type, slot, { gem, number, target, next }) {
    const style = this.style;
    if (this.plan.channel === Lifeline.ucs || (this.joined && this.reservedRoom(this.plan.channelName))) return [];
    if (!["heal", "skip", "emergency"].includes(type)) return [];
    if (style.direct && type === "skip") return [];
    if (!style.direct && (!this.order.includes(slot) || (owner !== slot && owner !== this.backup?.name))) return [];
    const lines = [];
    if (type === "heal" && !style.callsOnly) {
      if (!Number.isInteger(gem) || gem < 1 || gem > 12) return [];
      lines.push("/cast " + gem);
    }
    if (this.plan.channel === "Silent" || (style.direct && type === "heal")) return lines;
    if (this.joined && !Lifeline.validNumber(number)) return [];
    const name = text => typeof text === "string" && /^[A-Za-z]{1,32}$/.test(text);
    if (!style.ownGroup && !style.current && !name(target)) return [];
    if ((type !== "emergency" || this.plan.channel === "Tell next") && !name(next)) return [];
    const aim = style.ownGroup ? "group" : style.current ? "current target" : target;
    lines.push(this.chatPrefix(next, number) + " " + this.callText(type, slot, aim, next));
    return lines;
  }

  // In this fixture the first three social slots already belong to the player.
  free(owner) { return this.member(owner).socials.findIndex((item, i) => i >= 3 && !item); }

  save(draft, index) {
    const p = this.member(draft.owner);
    if (!this.valid(draft) || index < 0 || index !== this.free(p.name)) return false;
    p.socials[index] = draft;
    this.log(p.name + " saved " + draft.label + " to social " + (index + 1) + ".");
    return true;
  }

  place(owner, social, position) {
    const p = this.member(owner);
    const item = p.socials[social];
    if (!item || !this.valid(item) || p.bar[position] !== null) return false;
    p.bar[position] = social;
    this.log(item.label + " placed on " + owner + "’s bar at " + (position + 1) + ".");
    return true;
  }

  // Only called by a player action. A timer never plays a social or advances the turn.
  press(item) {
    if (!this.valid(item)) return "Plan changed. Review and save a new hotbutton.";
    if (this.joined && this.reservedRoom(this.plan.channelName)) return "Reserved UCS channel. Choose another call channel.";
    if (this.plan.channel === Lifeline.ucs && !this.ucsReady(item.owner))
      return item.owner + " needs mock UCS. Open Sync and check Hidden UCS settings.";
    // The reviewed action is fixed. Resolve its live target and delay only on this player press.
    item = this.draft(item.owner, item.type, item.slot, undefined, undefined, item.owner);
    if (item.type === "emergency") {
      const lane = this.laneOf(item.slot);
      if (!this.style.direct && item.owner !== this.alerts.listener && this.observing(lane) &&
          (this.plan.channel !== Lifeline.ucs || this.ucsReady(this.alerts.listener)) &&
          (this.clocks[lane].mode === "running" || this.style.callsOnly) &&
          (this.plan.channel !== "Tell next" || this.after(item.slot) === this.alerts.listener))
        this.notify("sos", "SOS from " + item.owner + " · " + this.targetFor(item.slot, item.owner));
      this.log(item.lines[0], "warn");
      return "";
    }
    if (this.paired) this.lane = this.laneOf(item.slot);
    if (item.slot !== this.scheduled || item.owner !== this.active)
      return "It’s " + this.active + "’s turn. This button is for " + item.owner + " in " + item.slot + "’s slot.";
    if (item.type === "heal" && this.blocked) return item.owner + " is unavailable." + (this.style.direct ? "" : " Use a backup or skip.");
    if (this.style.direct) {
      for (const line of item.lines) this.log(item.owner + " · " + line, "good");
      return "";
    }
    // Record the simulated target and cast as well as the call. No success is inferred.
    for (const line of item.lines.slice(0, -1)) this.log(item.owner + " · " + line);
    this.log(item.lines.at(-1) || item.owner + " skipped locally.", item.type === "skip" ? "warn" : "good");
    const continueRun = this.mode === "running" || this.mode === "missed";
    if (this.observing(this.lane)) this.clearTurnAlert();
    this.clock.warned = false;
    this.clock.left = this.clock.duration = Math.round(this.gap(this.scheduled, item.owner) * 1000);
    this.clock.turn = (this.clock.turn + 1) % this.laneOrder().length;
    this.clock.covering = false;
    if (continueRun) {
      this.clock.mode = this.blocked ? "paused" : "running";
      this.clock.deadline = this.now() + this.clock.left;
    }
    if (this.blocked) this.log(this.active + " is unavailable. Cover or skip this turn.", "warn");
    else if (continueRun || this.style.callsOnly) this.turnAlert();
    return "";
  }
}

// Each simulated player has a private library. Invitations only live for
// the rehearsal session, even when the browser can retain saved presets.
Lifeline.PresetBook = class {
  static limit = 24;
  static validName(name) {
    return typeof name === "string" && /^[a-z0-9][a-z0-9 ._'-]{0,31}$/i.test(name) && name === name.trim();
  }
  constructor(sim, storage) {
    this.sim = sim;
    this.storage = storage;
    this.books = new Map();
    this.inbox = sim.presetInbox;
  }
  key(who) { return "lifeline.rehearsal.presets.v1." + who; }
  list(who) {
    if (!this.sim.member(who)) return [];
    if (!this.books.has(who)) {
      const items = [];
      try {
        const raw = JSON.parse(this.storage?.getItem(this.key(who)) || "[]");
        for (const entry of raw.slice(0, Lifeline.PresetBook.limit)) {
          const draft = this.sim.preset(entry);
          if (draft && Lifeline.PresetBook.validName(entry.name)
              && !items.some(item => item.name.toLowerCase() === entry.name.toLowerCase()))
            items.push({name: entry.name, ...draft});
        }
      } catch { /* Ignore unreadable browser data. */ }
      this.books.set(who, items);
    }
    return structuredClone(this.books.get(who));
  }
  commit(who, entries) {
    try {
      this.storage?.setItem(this.key(who), JSON.stringify(entries));
    } catch { return "Browser storage is full or unavailable. Your presets are unchanged."; }
    this.books.set(who, entries);
    return "";
  }
  save(who, name, draft, replace = null) {
    if (!this.sim.member(who) || !Lifeline.PresetBook.validName(name))
      return "Start with a letter or number. Use up to 32 letters, numbers, spaces, periods, dashes, underscores or apostrophes.";
    const validated = this.sim.preset(draft);
    if (!validated) return "Check this plan in Setup before saving.";
    const entries = this.list(who);
    const index = entries.findIndex(item => item.name === replace);
    if (replace !== null && index < 0) return "The original preset is missing. Save a new copy.";
    if (entries.some((item, i) => i !== index && item.name.toLowerCase() === name.toLowerCase()))
      return "That name already exists. Choose a different name to keep both.";
    if (index < 0 && entries.length >= Lifeline.PresetBook.limit) return "All 24 slots are full. Delete a preset or update an existing one.";
    entries[index < 0 ? entries.length : index] = {name, ...validated};
    return this.commit(who, entries);
  }
  remove(who, name) {
    const entries = this.list(who);
    if (!entries.some(item => item.name === name)) return "Preset no longer exists.";
    return this.commit(who, entries.filter(item => item.name !== name));
  }
  send(sender, name, via, recipient) {
    const entry = this.list(sender).find(item => item.name === name);
    if (!entry || !Lifeline.routes.includes(via) || this.sim.member(sender).status === "Offline") return [];
    if (via === Lifeline.ucs && !this.sim.ucsReady(sender)) return [];
    const draft = this.sim.preset(entry, true);
    const peers = this.sim.people.filter(p => p.name !== sender && p.status !== "Offline"
      && (via !== Lifeline.ucs || this.sim.ucsReady(p.name))
      && (via !== "Tells" || p.name === recipient)).map(p => p.name);
    for (const peer of peers) {
      this.inbox.set(peer, {sender, via, name, ...structuredClone(draft)});
    }
    return peers;
  }
  receive(who, offer, name, channelNumber) {
    if (!offer || offer !== this.inbox.get(who)) return "This offer changed. Review the latest one.";
    if (offer.via === Lifeline.ucs && !this.sim.ucsReady(who)) return "Enable mock UCS in Sync to receive this preset.";
    const error = this.save(who, name, {...offer, plan: {...offer.plan, channelNumber}});
    if (!error) this.inbox.delete(who);
    return error;
  }
};

if (typeof module !== "undefined") module.exports = Lifeline;
