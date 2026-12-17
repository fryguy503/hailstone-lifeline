"use strict";

const $ = selector => document.querySelector(selector);
const panel = $("#window");
const modal = $("dialog");
const tabs = { chain: ["link", "Heal Chain"], assignments: ["users", "Assignments"], hotbuttons: ["grid", "Hotbuttons"], sync: ["share", "Sync"] };
const statusOptions = ["Ready", "Out of mana", "On break", "Offline"];
const buttonTypes = { heal: ["heal", "Heal + call"], skip: ["skip", "Skip turn"], emergency: ["alert", "Emergency"] };
const fmt = Lifeline.seconds;
const escapeText = str => str.replaceAll("&", "&amp;").replaceAll("<", "&lt;").replaceAll(">", "&gt;").replaceAll('"', "&quot;");
const options = (list, current) => list.map(x => `<option ${x === current ? "selected" : ""}>${x}</option>`).join("");
const numberOptions = (max, current, prefix = "") => Array.from({ length: max }, (_, i) =>
  `<option value="${i+1}" ${current === i+1 ? "selected" : ""}>${prefix}${i+1}</option>`).join("");
const tool = (action, symbol, label, disabled = false) =>
  `<button type="button" class="tool" data-act="${action}" title="${label}" aria-label="${label}" ${disabled ? "disabled" : ""}>${icon(symbol, 17)}</button>`;
const portrait = (index, size = 30) =>
  `<span class="portrait" style="width:${size}px;height:${size}px;background-position:${index % 3 * 50}% ${Math.floor(index / 3) * 50}%"></span>`;
const who = p => `<span class="who">${portrait(p.index)}<b>${p.name}</b>${p.index === 0 ? '<small class="you">You</small>' : ""}</span>`;
const sim = new Lifeline();
let compact = location.hash === "#compact";
let plain = location.hash === "#plain";
let tab = location.hash === "#sync" ? "sync" : plain ? "hotbuttons" : "chain";
let route = "Tells";
let owner = sim.active;
let type = "heal";
let backupSlot = sim.scheduled;
let picked = null;
let pendingOrder;

function statusControl(p) {
  const color = p.status === "Ready" ? "good" : p.status === "Offline" ? "dim" : "warn";
  return `<label class="status ${color}">
    <i></i><span>${p.status === "Out of mana" ? "OOM" : p.status}</span>${icon("down", 13)}
    <select aria-label="${p.name} status" data-status="${p.name}">${options(statusOptions, p.status)}</select>
  </label>`;
}

function rotation() {
  const rows = sim.order.map((name, index) => {
    const p = sim.member(name);
    const mana = p.status === "Out of mana" ? 0 : p.mana;
    return `<div class="row ${sim.active === name ? "selected" : ""}" data-row="${index}" draggable="${sim.idle}">
      <span class="handle" title="${sim.idle ? "Drag to reorder or use Edit chain" : "Stop before reordering"}">${icon("grip", 15)}${sim.paired ? "AB"[index % 2] : index + 1}</span>
      ${who(p)}
      <span class="mana">${p.status === "Offline" ? "—" : `<span><i style="width:${mana}%"></i></span>${mana}%`}</span>
      <span class="offset">${sim.style.timed ? "+" + fmt(sim.offset(name)) : sim.after(name)}</span>${statusControl(p)}
    </div>`;
  }).join("");
  const b = sim.backup;
  return `<section class="roster">
    <div class="section-head"><h2>Healer rotation <span class="count">${sim.order.length}</span></h2>
      <span>${icon("loop", 14)} ${sim.paired ? "AB"[sim.lane] + " · " : ""}${sim.style.timed ? fmt(sim.cycle) + " cycle" : "Call only"}</span>
    </div>
    <div class="rotation">
      <div class="row labels"><span>#</span><span>Healer</span><span>Mana</span><span>${sim.style.timed ? "Offset" : "Next"}</span><span>Status</span></div>
      ${rows}
    </div>
    <div class="reserve ${sim.covering ? "selected" : ""}">
      <strong>${icon("backup", 17)} Backup</strong>
      ${b ? `${who(b)}${statusControl(b)}
        <button data-act="cover" ${!sim.canCover ? "disabled" : ""}>${sim.covering ? "Covering" : "Use backup"}</button>`
        : '<span>Unassigned</span><button data-act="assignments">Assign backup</button>'}
    </div>
  </section>`;
}

function transport() {
  const running = sim.mode === "running";
  const missed = sim.mode === "missed";
  const editLabel = sim.style.direct ? "Edit plan" : "Edit chain";
  const playLabel = running ? "Pause" : missed ? "On hold" : sim.mode === "idle" ? "Start chain" : "Resume";
  const edit = compact ? tool("settings", "edit", editLabel) : `<button data-act="settings">${icon("edit")}${editLabel}</button>`;
  const play = compact ? tool("play", running ? "pause" : "play", playLabel, sim.blocked || missed)
    : `<button class="primary" data-act="play" ${sim.blocked || missed ? "disabled" : ""}>
      ${icon(running ? "pause" : "play", 15)}${playLabel}
    </button>`;
  return `<div class="actions">
    ${sim.idle ? edit : tool("stop", "stop", "Stop and reset chain")}
    ${sim.style.timed ? play : ""}
  </div>`;
}

function dial() {
  const label = sim.blocked ? "Unavailable" : sim.mode === "missed" ? "Missed turn" : sim.mode === "paused" ? "Paused" : "Next cast";
  return `<div class="dial">
          <svg viewBox="0 0 176 176" aria-hidden="true">
            <circle cx="88" cy="88" r="82" class="ticks" pathLength="120"/>
            <circle cx="88" cy="88" r="73" class="track"/>
            <circle cx="88" cy="88" r="73" class="progress" pathLength="100" stroke-dasharray="100" transform="rotate(-90 88 88)"/>
          </svg>
          <div><span>${label}</span><div class="seconds"><b id="seconds"></b>s</div></div>
        </div>`;
}

function buttons() {
  const healing = sim.style.callsOnly ? "Call next" : sim.mode === "missed" ? "Cast late" : "Cast heal";
  const backup = sim.backup;
  return `<div class="cast-actions">
    <button class="cast" data-act="heal" ${sim.blocked ? "disabled" : ""}>${icon(sim.style.callsOnly ? "chat" : "heal")}${healing}</button>
    ${sim.style.direct ? "" : `<button data-act="skip">${icon("skip")}Skip</button>`}
    ${compact && !sim.style.direct ? `<button data-act="cover" class="Backup" aria-label="Use backup"
      title="${backup ? backup.name + " · " + backup.status : "No backup assigned"}"
      ${!sim.canCover ? "disabled" : ""}>${icon("backup")}${sim.covering ? "Covered" : "Backup"}</button>` : ""}
    ${sim.plan.channel === "Silent" ? "" : `<button class="emergency" data-act="emergency" aria-label="Emergency call">${icon("alert")}${compact ? "SOS" : "Emergency call"}</button>`}
  </div>`;
}

function lanes() {
  if (!sim.paired) return "";
  return `<div class="lanes">${sim.clocks.map((clock, i) => {
    const name = clock.covering ? sim.backup.name : sim.laneOrder(i)[clock.turn];
    return `<button data-act="lane-${i}" aria-label="Lane ${"AB"[i]}" aria-pressed="${sim.lane === i}">
      <b>${"AB"[i]}</b>${name} <span class="${clock.mode === "missed" ? "warn" : "dim"}" id="lane${i}">${clock.mode}</span>
    </button>`;
  }).join("")}</div>`;
}

function compactPanel() {
  const { style, plan, active, next } = sim;
  const current = sim.member(active);
  return `<section class="hud ${sim.mode === "missed" || sim.blocked ? "late" : ""} ${style.direct ? "solo" : ""}">
    ${lanes()}
    <div class="line">
      ${style.timed ? dial() : portrait(style.direct ? 8 : current.index, 50)}
      <div class="cue">
        <div class="line">
          <h2>${style.callsOnly ? style.name : sim.localSpell(active)}</h2>${transport()}
        </div>
        <div class="target">${icon(style.ownGroup ? "users" : "shield", 15)}<b>${sim.target}</b>
          <span>·</span> ${style.timed ? fmt(sim.gap(sim.scheduled)) + " gap" : style.callsOnly ? "Call only" : style.name}
        </div>
        <div class="handoff">${style.timed ? portrait(current.index, 23) : ""}<b class="accent">${active}${current.index ? "" : " (You)"}</b>
          ${style.direct ? "· " + current.status : icon("arrow",15) + next}
        </div>
      </div>
    </div>
    ${buttons()}
  </section>`;
}

function chain() {
  const { style, plan } = sim;
  const active = sim.member(sim.active);
  const overview = `<div class="overview">
    <div class="spell">${portrait(8, 46)}<div><h2>${style.callsOnly ? style.name : sim.localSpell(sim.active)}</h2>
      <div class="target">${icon(style.ownGroup ? "users" : "shield", 15)}${style.current || style.ownGroup ? "" : "Target "}<b>${sim.target}</b></div></div></div>
    <div class="metric">${style.timed ? `<span>${plan.style === "stagger" ? "Next gap" : "Interval"}</span><b>${icon("clock")}${fmt(sim.gap(sim.scheduled))}</b>`
      : `<span>Mode</span><b>${style.callsOnly ? "Call only" : "On demand"}</b>`}</div>
    <div class="metric"><span>${style.direct ? "SOS channel" : "Channel"}</span><b>${icon("chat")}${sim.callLabel(sim.active)}</b></div>
    ${transport()}
  </div>`;
  if (style.direct) return `${overview}<div class="split">
    <section class="roster manual">
      <div class="section-head"><h2>${style.name}</h2>${who(active)}</div>
      ${codePreview(sim.draft(active.name, "heal"))}
      <p>${style.ownGroup ? "Heal your group without changing targets." : style.current ? "Select a friendly target before pressing. Your target stays selected." : "Target the assigned tank and request one cast."} There is no rotation or timer.</p>
      <button data-act="hotbuttons">${icon("grid")}Prepare hotbutton</button>
    </section>
    <section class="countdown solo">
      <div class="dial">${portrait(8, 60)}</div>
      <h2>${sim.target}</h2>
      <div class="following">${statusControl(active)}</div>
      ${buttons()}
    </section>
  </div>`;
  return `${overview}${lanes()}<div class="split">
    ${rotation()}
    <section class="countdown ${sim.mode === "missed" || sim.blocked ? "late" : ""}">
      ${style.timed ? dial() : `<div class="dial relay">${portrait(active.index, 70)}<b>${sim.blocked ? "Unavailable" : "Call only"}</b></div>`}
      <h2>${active.name}${!active.index ? ' <small>(You)</small>' : ""}</h2>
      <div class="following">${sim.covering ? "Covering " + sim.scheduled : "Up next"} ${icon("arrow", 14)} <b>${sim.next}</b></div>
      ${buttons()}
    </section>
  </div>`;
}

const roleIcons = { Tank: "shield", Group: "users", Backup: "backup", Other: "other" };
function assignments() {
  return `<section class="assignments">
    <div class="section-head"><h2>Healing assignments <span class="count">${sim.people.length}</span></h2>
      <span>${icon("shield")} Tank team heals ${sim.plan.target}</span></div>
    <div class="assignment labels"><span>Healer</span><span>Class</span><span>Role</span><span>Assignment</span><span>Status</span></div>
    ${sim.people.map(p => `<div class="assignment">
      ${who(p)}<span class="job">${p.job}</span>
      <strong class="role ${p.role}">${icon(roleIcons[p.role])}${p.role}</strong>
      <span class="duty">${p.role === "Tank" ? sim.targetFor(p.name) + (sim.style.direct ? "" : " · " + position(p.name))
        : p.role === "Backup" ? "Cover " + sim.plan.target : escapeText(p.note)}</span>
      ${statusControl(p)}${tool("assign-" + p.name, "pencil", "Edit " + p.name + " assignment")}
    </div>`).join("")}
  </section>`;
}

function codePreview(item) {
  if (!item.lines.length) return `<div class="snippet">Skip this turn locally. No chat or cast.</div>`;
  return `<div class="snippet">${item.lines.map((line, i) =>
    `<div><span>${i+1}</span><code>${escapeText(line)}</code></div>`).join("")}</div>`;
}

function draft() {
  return sim.draft(owner, type, !sim.style.direct && owner === sim.backup?.name ? backupSlot : owner);
}

function position(name) {
  const lane = sim.laneOf(name);
  return (sim.paired ? "Lane " + "AB"[lane] : "Chain") + " " + (sim.laneOrder(lane).indexOf(name) + 1);
}

const states = {
  "Not sent": ["dim", "minus"], Pending: ["dim", "clock"], Accepted: ["accent", "check"],
  Declined: ["warn", "x"], Ready: ["good", "check"], "Needs update": ["warn", "loop"]
};

function sync() {
  const { recipients, plan, revision } = sim;
  const direct = sim.style.direct;
  const ready = recipients.filter(name => sim.syncStatus(name) === "Ready").length;
  const stale = recipients.some(name => sim.syncStatus(name) === "Needs update");
  const sent = recipients.some(name => sim.member(name).offer);
  const rows = recipients.map(name => {
    const p = sim.member(name);
    const backup = p.role === "Backup";
    const state = sim.syncStatus(name);
    const [tone, symbol] = states[state];
    const accepted = ["Accepted", "Ready"].includes(state);
    const slot = backup && accepted ? p.offer.slot : name;
    const action = accepted ? "builder" : "offer";
    const label = accepted ? "Hotkeys" : "Review";
    const next = direct ? sim.localSpell(name) : backup && !accepted ? "Choose on review" : sim.after(slot) + (sim.style.timed ? " · " + fmt(sim.gap(slot)) : "");
    return `<div class="sync-row ${backup ? "reserve-row" : ""}" data-recipient="${name}">
      ${who(p)}
      <span class="assignment-name ${p.role}">${direct ? sim.target : backup ? "Backup" + (accepted ? " · " + slot : "") : position(name) + " · " + sim.targetFor(name)}</span>
      <span class="next-name">${next}</span>
      <span class="ack ${tone}">${icon(symbol, 15)}${state}</span>
      <button data-act="${action}-${name}" aria-label="${label} for ${name}"
        ${p.status === "Offline" || (!accepted && state !== "Pending") ? "disabled" : ""}>${p.status === "Offline" ? "Offline" : label}${icon("right", 13)}</button>
    </div>`;
  }).join("");
  const target = direct ? sim.target : plan.second ? plan.target + " / " + plan.second : plan.target;
  return `<section class="sharing">
    <div class="overview">
      <div class="spell">${portrait(8, 44)}<div><h2>${sim.style.name} <small class="you">v${revision}</small></h2>
        <div class="target">${icon("shield", 14)}${target} · ${sim.style.callsOnly ? "Call only" : plan.spell}</div></div></div>
      <label>Send via<select id="route">${options(Lifeline.routes, route)}</select></label>
      <div class="actions">
        ${tool("settings", "edit", direct ? "Edit plan" : "Edit chain", !sim.idle)}
        <button class="primary" data-act="distribute">${icon("send")}${sent ? "Redistribute" : "Distribute"} hotkeys</button>
      </div>
    </div>
    <div class="roster">
      <div class="section-head"><h2>Hotkey sync <span class="count">Lead · Liora</span></h2>
        <span class="readiness"><progress value="${ready}" max="${recipients.length}" aria-label="Ready healers"></progress>${ready} / ${recipients.length} ready</span></div>
      <div class="sync-row labels"><span>Healer</span><span>Assignment</span><span>${direct ? "Local spell" : "Next call"}</span><span>Reply</span></div>
      ${rows}
      <p class="sync-hint">${icon(stale ? "loop" : "chat", 15)}${stale
        ? "Plan changed. Redistribute to request a new review. Old buttons stay disabled."
        : sent ? "Review as each healer. Replies go to Liora by tell. Mark ready after setup."
        : "Share plan details only. Each healer reviews and builds their own hotkeys."}</p>
    </div>
  </section>`;
}

function openBuilder(name) {
  plain = false;
  owner = name;
  if (sim.style.direct) sim.player = name;
  backupSlot = sim.member(name).offer.slot;
  type = "heal";
  picked = null;
  tab = "hotbuttons";
}

function reviewOffer(name) {
  const p = sim.member(name);
  const { revision, route } = p.offer;
  const backup = p.role === "Backup";
  show("Review hotkeys · v" + revision, `<div class="line">${who(p)}<span class="dim">${p.index ? "From Liora via " + route : "Leader copy"}</span></div>
    <h3>${sim.style.name} · ${sim.plan.channel === "Silent" ? "No chat" : (sim.plan.channelName || sim.plan.channel) + (sim.style.direct ? " SOS" : " calls")}</h3>
    ${sim.joined ? `<label>Local call channel<select id="local-number">${numberOptions(10, sim.plan.channelNumber, "/")}</select></label>
      <p>Check <b>/list</b> for ${sim.plan.channelName}. Its number can differ for each healer.</p>` : ""}
    ${backup ? `<label>Covering<select id="cover-slot">${options(sim.order, sim.scheduled)}</select></label>` : ""}
    ${sim.style.callsOnly ? "" : `<label>Local spell<select id="local-spell">${options(Lifeline.spellsFor(sim.plan.style), sim.plan.spell)}</select></label>`}
    <div class="slot-info"></div>
    <div class="offer-preview"></div>
    <p>Accept to build buttons locally. You'll review each save and place it yourself. ${p.index ? "Your reply goes to Liora by tell." : ""}</p>`, "Accept plan");
  const slot = () => $("#cover-slot")?.value || name;
  const spell = () => $("#local-spell")?.value || sim.plan.spell;
  const number = () => sim.joined ? Number($("#local-number").value) : undefined;
  function preview() {
    const turn = slot();
    $(".slot-info").textContent = sim.style.direct ? "On demand · " + sim.target : position(turn) + " · " + sim.targetFor(turn) + " → " + sim.after(turn)
      + (sim.style.timed ? " in " + fmt(sim.gap(turn)) : "");
    $(".offer-preview").innerHTML = codePreview(sim.draft(name, "heal", turn, spell(), number()));
  }
  function reply(decision) {
    if (!sim.respond(name, revision, decision, spell(), slot(), number())) sim.log("Offer changed. Review the latest plan.", "warn");
    else if (decision === "Accepted") openBuilder(name);
    modal.close();
    render();
  }
  preview();
  const form = $("dialog form");
  form.onchange = preview;
  form.onsubmit = event => { event.preventDefault(); reply("Accepted"); };
  const decline = document.createElement("button");
  decline.textContent = "Decline";
  decline.type = "button";
  decline.className = "warn";
  decline.onclick = () => reply("Declined");
  $("dialog .actions").prepend(decline);
}

function plainProfile(slot) {
  const p = sim.member(owner);
  if (p.plain?.revision !== sim.revision) {
    p.plain = { revision: sim.revision, healer: owner, gem: 0, number: sim.callNumber(owner), slots: {} };
  }
  const profile = p.plain;
  profile.slots[slot] ??= { target: sim.targetFor(slot), next: sim.after(slot) };
  return { ...profile, ...profile.slots[slot] };
}

function refreshPlain() {
  const slot = draft().slot;
  const lines = sim.plainSocial(owner, type, slot, plainProfile(slot));
  $("#plain-text").value = lines.join("\n");
  $("#select-lines").disabled = !lines.length;
  $("#line-count").textContent = lines.length ? lines.length + " of 5 lines" :
    $(".plain-fields input:invalid") ? "Use 1–32 letters for each name." : "Choose the gem you memorized.";
}

function plainBuilder(slot, choices) {
  const profile = plainProfile(slot);
  const { style } = sim;
  const cast = type === "heal" && !style.callsOnly;
  const chat = sim.plan.channel !== "Silent" && (!style.direct || type === "emergency");
  const tank = !style.current && !style.ownGroup;
  const handoff = !style.direct && (type !== "emergency" || sim.plan.channel === "Tell next");
  const field = (id, text) => `<label>${text}<input data-plain="${id}" maxlength="32" required pattern="[A-Za-z]{1,32}" value="${escapeText(profile[id])}"></label>`;
  return `<div class="builder">
    ${choices}
    <section class="preview plain-preview">
      <div class="line">${portrait(sim.member(owner).index)}<b>${style.direct ? style.name : position(slot)} template</b>${icon("arrow")}${chat ? sim.plan.channelName || sim.plan.channel : "No chat"}</div>
      <div class="plain-fields">
        ${cast ? `<label>Spell gem<select data-plain="gem"><option value="0">Choose 1–12</option>${numberOptions(12, profile.gem)}</select></label>` : ""}
        ${chat ? field("healer", "Your name") : ""}
        ${chat && tank ? field("target", "Tank name") : ""}
        ${chat && handoff ? field("next", "Next healer") : ""}
        ${chat && sim.joined ? `<label>Local channel<select data-plain="number">${numberOptions(10, profile.number, "/")}</select></label>` : ""}
      </div>
      <textarea aria-label="Plain social commands" spellcheck="false" id="plain-text" readonly rows="3" placeholder="Complete the fields to view commands."></textarea>
      <div class="line"><span id="line-count" role="status"></span>
        <button id="select-lines" data-act="selectlines" class="primary">Select lines</button></div>
    </section>
  </div>
  <section class="placement manual-notes">
    <h3>Manual setup · No Lua or live sync</h3>
    <p>Use only where ordinary socials are allowed. ${chat ? "Replace sample names. " : ""}${chat && sim.joined ? "Check <b>/list</b> for " + sim.plan.channelName + ". " : ""}Copy each line into an empty Commands social, then place it yourself.</p>
    <p>${cast ? (style.ownGroup ? "Check your group" : "Select and verify the friendly target manually") + " and confirm the gem holds " + sim.localSpell(owner) + " before each press. " : ""}${chat && cast ? "The call can go out even if the cast fails." : ""}</p>
    <p>After a plan or channel change, review and update each social manually.</p>
  </section>`;
}

function hotbuttons() {
  const { style } = sim;
  const candidates = style.direct && !plain ? sim.directPlayers : [...sim.order];
  if (!style.direct && sim.backup) candidates.push(sim.backup.name);
  const silent = sim.plan.channel === "Silent";
  if (((style.direct || (plain && silent)) && type === "skip") || (silent && type === "emergency")) type = "heal";
  if (!candidates.includes(owner)) owner = candidates.includes(sim.active) ? sim.active : candidates[0];
  if (!sim.order.includes(backupSlot)) backupSlot = sim.scheduled;
  const p = sim.member(owner);
  const item = draft();
  const syncState = sim.syncStatus(owner);
  const types = { ...buttonTypes };
  if (silent) {
    types.heal = ["heal", "Cast heal"];
    delete types.emergency;
    if (plain) delete types.skip;
  }
  if (style.callsOnly) types.heal = ["chat", "Call next"];
  if (style.direct) {
    types.heal = ["heal", "Cast heal"];
    delete types.skip;
  }
  const heading = `<div class="section-head">
    <h2>${plain ? "Plain social" : "Hotbutton builder"}</h2>
    <div class="actions">${plain ? tool("settings", "edit", "Edit plan", !sim.idle) : ""}
      <button data-act="plain">${icon("grid", 15)}${plain ? "Simulator" : "Plain social"}</button>
    </div>
  </div>`;
  const choices = `<div class="choices">
    <label>Healer<select id="owner" ${candidates.length === 1 ? "disabled" : ""}>${options(candidates, owner)}</select></label>
    ${!style.direct && p.role === "Backup" ? `<label>Covering<select id="slot">${options(sim.order, backupSlot)}</select></label>` : ""}
    <div class="types">${Object.entries(types).map(([id, [symbol, title]]) =>
      `<button aria-pressed="${type === id}" data-act="type-${id}">${icon(symbol)}${title}</button>`).join("")}</div>
  </div>`;
  if (plain) return `<section class="buttons-page">${heading}${plainBuilder(item.slot, choices)}</section>`;
  const destination = type === "emergency" && sim.plan.channel !== "Tell next" ? sim.callLabel(owner) + " chat"
    : style.direct ? sim.target : sim.after(item.slot) + " next";
  const saved = p.socials.map((social, i) => !social ? "" :
    `<option value="${i}" ${i === picked ? "selected" : ""} ${sim.valid(social) ? "" : "disabled"}>#${i+1} · ${social.label}${sim.valid(social) ? "" : " (outdated)"}</option>`).join("");
  return `<section class="buttons-page">
    ${heading}
    ${["Accepted", "Ready"].includes(syncState) ? `<div class="sync-banner">
      <span class="${syncState === "Ready" ? "good" : "accent"}">${icon("check")}${owner} · ${syncState} v${sim.revision}</span>
      <p>Use the display or place a saved button, then confirm readiness.</p>
      ${syncState === "Accepted" ? `<button data-act="ready">Mark ready</button>` : `<button data-act="sync">Back to Sync</button>`}
    </div>` : ""}
    <div class="builder">
      ${choices}
      <div class="preview">
        <div class="line">${who(p)} ${icon("arrow")}${destination}</div>
        ${codePreview(item)}
        <div class="line"><span>${sim.free(owner) < 0 ? "No free social slots" : "Empty social #" + (sim.free(owner) + 1)}</span>
          <button data-act="review" class="primary" ${sim.free(owner) < 0 ? "disabled" : ""}>${icon("save")}Review &amp; save</button></div>
      </div>
    </div>
    <div class="placement">
      <div class="line"><h2>${owner}’s hotbar</h2>
        <select aria-label="Social to place" id="picked" ${saved ? "" : "disabled"}>
          <option value="">${saved ? "Pick a saved social to place" : "No saved buttons yet"}</option>${saved}</select></div>
      <div class="bar ${picked !== null ? "placing" : ""}">${p.bar.map((index, i) => {
        const social = p.socials[index];
        const active = social && sim.valid(social);
        const hint = !social ? "Place in slot " : !active ? "Outdated slot " : picked !== null ? "Occupied slot " : "Press " + social.label + " in slot ";
        return `<button data-act="bar-${i}" title="${hint + (i + 1)}" aria-label="${hint + (i + 1)}"
          ${social ? (picked !== null || !active ? "disabled" : "") : (picked === null ? "disabled" : "")}>
          <small>${i+1}</small>${social ? `${icon(active ? types[social.type][0] : "alert", 18)}${active ? social.label : "Outdated"}` : picked !== null ? "+" : ""}
        </button>`;
      }).join("")}</div>
      <p>${picked !== null ? "Choose an empty slot to place the saved button. Occupied slots stay locked." :
        "Press a placed button to rehearse it. " + (style.direct ? "One cast per press." : "Current turn is " + sim.active + "’s.") + " Right-click a slot to unpin."}</p>
    </div>
  </section>`;
}

function alertBanner({ kind, text, listener, style }) {
  return `<div class="alert-banner ${["missed", "sos"].includes(kind) ? "urgent" : ""}">
    ${icon("bell", 21)}
    <div><small>Sentinel · ${listener} · ${style} preview</small><strong>${escapeText(text)}</strong></div>
  </div>`;
}

let displayedNotice;
function drawNotice() {
  const notice = sim.notice && sim.notice.expires > sim.now() ? sim.notice : null;
  if (notice === displayedNotice) return;
  displayedNotice = notice;
  const banner = $("#sentinel");
  banner.hidden = !notice;
  banner.innerHTML = notice ? alertBanner(notice) : "";
}

function drawTime() {
  drawNotice();
  const remaining = sim.remaining;
  const seconds = (Math.ceil(remaining / 100) / 10).toFixed(1);
  if ($("#seconds")) {
    $("#seconds").textContent = seconds;
    $(".progress").style.strokeDashoffset = 100 - remaining * 100 / sim.clock.duration;
  }
  if (sim.paired) sim.clocks.forEach((clock, lane) => {
    const label = $("#lane" + lane);
    if (label && clock.mode === "running") label.textContent = (Math.ceil(Math.max(0, clock.deadline - sim.now()) / 100) / 10).toFixed(1) + "s";
  });
  const text = sim.active + " · " + (sim.style.timed ? seconds + "s" + (sim.mode !== "running" ? " · " + sim.mode : "") : sim.style.name);
  if ($("#mini").textContent !== text) $("#mini").textContent = text;
}

function render() {
  // Keep the keyboard on the same control when a turn or a selection redraws the window.
  const focus = document.activeElement;
  const selector = focus.dataset.act ? `[data-act="${focus.dataset.act}"]`
    : focus.dataset.status ? `[data-status="${focus.dataset.status}"]`
    : focus.id ? "#" + focus.id : null;
  const last = sim.events[0];
  panel.classList.toggle("compact", compact);
  const toggle = compact ? "Full view" : "Compact";
  $("#titlebar").innerHTML = `${icon("heart", 25)}<h1>Lifeline</h1><span id="mini" class="${!compact && tab !== "chain" && sim.mode !== "idle" ? "visible" : ""}"></span>
    <div class="tools"><span class="simulation"><i></i>Simulation</span>
      <button data-act="compact" class="tool toggle" title="${toggle}" aria-label="${toggle}">${icon(compact ? "full" : "compact", 15)}<span>${toggle}</span></button>
      <button class="tool" data-act="alerts" aria-label="Sentinel alerts" title="Sentinel alerts" data-service="${sim.alerts.enabled ? sim.alerts.service : "Off"}">${icon("bell", 17)}</button>
      ${tool("help", "help", "About Lifeline")}
      ${tool("min", panel.classList.contains("mini") ? "expand" : "minus", panel.classList.contains("mini") ? "Expand" : "Minimize")}
      ${tool("close", "x", "Close Lifeline")}
    </div>`;
  $("nav").innerHTML = Object.entries(tabs).map(([key, [symbol, label]]) =>
    `<button data-act="${key}" ${tab === key ? 'aria-current="page"' : ""}>${icon(symbol, 17)}${label}</button>`).join("") +
    (plain && tab === "hotbuttons" ? "<kbd>Commands</kbd>" : "<kbd>/lifeline</kbd>");
  $("#page").innerHTML = compact ? compactPanel() : { chain, assignments, hotbuttons, sync }[tab]();
  if ($("#plain-text")) refreshPlain();
  $("footer").innerHTML = `${icon("log", 18)}<time>${last.time}</time>
    <span role="status" class="${last.tone}" title="${escapeText(last.text)}">${escapeText(last.text)}</span>
    <button data-act="history">${icon("history", 15)}History</button>`;
  drawTime();
  clampPosition();
  if (selector && !modal.open) panel.querySelector(selector)?.focus({preventScroll: true});
}

function show(title, html, submit = "") {
  modal.innerHTML = `<form><header><h2 id="modalTitle">${title}</h2>${tool("cancel", "x", "Close dialog")}</header>
    <div class="modal-body">${html}</div>
    ${submit ? `<div class="actions"><button type="button" data-act="cancel">Cancel</button>
      <button type="submit" class="primary">${submit}</button></div>` : ""}
    </form>`;
  modal.showModal();
}

function alertSettings() {
  const config = sim.alerts;
  const toggle = (key, title) => `<label class="check"><input type="checkbox" name="${key}" ${config[key] ? "checked" : ""}>${title}</label>`;
  show("Sentinel alerts", `<div class="alert-head line">${toggle("enabled", "Enable Sentinel alerts")}<small></small></div>
    <div class="fields">
      <label>Simulated service<select name="service">${options(Lifeline.alertServices, config.service)}</select></label>
      <label>Preview as<select name="listener">${options(sim.people.map(p => p.name), config.listener)}</select></label>
    </div>
    <fieldset class="alert-options">
      <label>Alert style<select name="presentation">${options(Lifeline.alertStyles, config.style)}</select></label>
      <h3>Notify me about</h3>
      <div class="fields">${Object.entries(Lifeline.alertCategories).map(([key, title]) => toggle(key, title)).join("")}</div>
    </fieldset>
    <div class="alert-test line">
      <button class="cast" type="button" id="test-alert">${icon("bell")}Test alert</button>
      <p id="alert-hint"></p>
    </div>
    <div id="alert-example" role="status" hidden></div>`, "Save alerts");
  const form = $("dialog form");
  const fields = form.elements;
  const example = $("#alert-example");
  function read() {
    const settings = { service: fields.service.value, listener: fields.listener.value, style: fields.presentation.value };
    for (const key of ["enabled", ...Object.keys(Lifeline.alertCategories)]) settings[key] = fields[key].checked;
    return settings;
  }
  function update() {
    const { enabled, service } = read();
    const state = enabled ? service : "Off";
    const badge = $(".alert-head small");
    badge.textContent = state;
    badge.className = state === "Available" ? "good" : state === "Off" ? "dim" : "warn";
    $(".alert-options").disabled = !enabled;
    $("#test-alert").disabled = state !== "Available";
    example.hidden = true;
    $("#alert-hint").textContent = {
      Available: "Visual rehearsal only. Chime and voice show labels without playing audio.",
      Off: "Alerts are optional. Enable them to test a banner.",
      Absent: "Sentinel is unavailable. Lifeline still works without alerts.",
      Paused: "Sentinel is paused. Alerts are skipped until it resumes."
    }[state];
  }
  form.onchange = update;
  $("#test-alert").onclick = () => {
    example.innerHTML = alertBanner({ ...read(), kind: "test", text: "Test alert · Your turn" });
    example.hidden = false;
  };
  form.onsubmit = event => {
    event.preventDefault();
    sim.setAlerts(read());
    modal.close();
    render();
  };
  update();
}

function settings() {
  const { style, spell, target, channel, interval } = sim.plan;
  const styles = [false, true].map(direct => `<optgroup label="${direct ? "Personal heals" : "Chain presets"}">${
    Object.entries(Lifeline.styles).filter(([, entry]) => !!entry.direct === direct).map(([id, entry]) =>
      `<option value="${id}" ${id === style ? "selected" : ""}>${entry.name}</option>`).join("")}</optgroup>`).join("");
  const tanks = ["Thorne", "Kael", "Velora"];
  const timing = {cast: 10, recovery: 2.5, recast: 0, buffer: 0};
  const gaps = sim.plan.style === "stagger" && sim.plan.gaps || sim.order.map((_,i) =>
    i%2 ? 3.5 : i === sim.order.length - 1 ? 3 : 2.5);
  pendingOrder = [...sim.order];
  show("Healing plan", `<section class="plan-fields"><label>Healing style<select name="style">${styles}</select></label>
  <div class="fields">
    <label>Spell<select name="spell"></select></label>
    <label>Tank target<select name="target">${options(tanks, target)}</select></label>
    <label>Second tank<select name="second">${options(tanks, sim.plan.second || tanks.find(t => t !== target))}</select></label>
    <label>Interval (seconds)<input name="interval" type="number" required min="0.5" max="60" step="0.1" value="${interval}"></label>
    <label>Channel<select name="channel">${options([...Lifeline.channels, "Tell next"], channel)}</select></label>
  </div>
  <fieldset class="fields channel-mapping">
    <label>Joined channel name<input name="channelName" required pattern="[A-Za-z0-9_\\-]{1,64}" maxlength="64" value="${sim.plan.channelName || "Heals"}"></label>
    <label>Local channel number<select name="channelNumber">${numberOptions(10, sim.plan.channelNumber || 1, "/")}</select></label>
    <p>Check <b>/list</b> on each character. Enter a channel name only. Distribution uses its own route.</p>
  </fieldset>
  <label>Gaps after each healer (seconds)<input name="gaps" required value="${gaps.join(", ")}"></label>
  <fieldset class="fields timing">${Object.entries(timing).map(([name, value]) => `
    <label>${name[0].toUpperCase() + name.slice(1)} (s)<input name="${name}" type="number" min="${name === "cast" ? .001 : 0}" max="60" step=".001" required value="${sim.plan[name] ?? value}"></label>`).join("")}
    <output></output></fieldset>
  <p id="plan-hint"></p></section>
  <section class="plan-order">
  <h3 id="order-title">Rotation order</h3><div id="order"></div>
  <label class="check" id="even-count"><input type="checkbox" required><span></span></label>
  </section>
  <div class="warn" role="alert"></div>`, "Apply changes");
  const fields = $("form").elements;
  const values = () => Object.fromEntries(Object.keys(timing).map(name => [name, fields[name].valueAsNumber]));
  function cycle() {
    const sample = Lifeline.spacing(values(), pendingOrder.length);
    const duration = sample.reduce((sum, gap) => sum + gap, 0);
    $(".timing output").textContent = Number.isFinite(duration)
      ? fmt(duration) + " cycle · " + pendingOrder.length + " healers · " + fmt(sample[0]) + " first gap" : "Enter all timings.";
  }
  $(".timing").oninput = cycle;
  function updateChannel() {
    $(".channel-mapping").hidden = $(".channel-mapping").disabled = fields.channel.value !== "Joined channel";
  }
  fields.channel.onchange = updateChannel;
  function updateStyle(reset) {
    const id = fields.namedItem("style").value;
    const entry = Lifeline.styles[id];
    const channels = entry.direct ? Lifeline.channels : [...Lifeline.channels.filter(c => !(entry.callsOnly && c === "Silent")), "Tell next"];
    const current = reset && entry.ownGroup ? "Group" : fields.channel.value;
    fields.channel.innerHTML = options(channels, current);
    updateChannel();
    const choices = Lifeline.spellsFor(id);
    fields.spell.innerHTML = options(choices, reset ? entry.spell : spell);
    if (reset && entry.interval) fields.interval.value = entry.interval;
    fields.spell.parentNode.hidden = !!entry.callsOnly;
    fields.target.parentNode.hidden = !!entry.current || !!entry.ownGroup;
    fields.interval.parentNode.hidden = fields.interval.disabled = !entry.timed || id === "continuous";
    fields.gaps.parentNode.hidden = fields.gaps.disabled = id !== "stagger";
    fields.second.parentNode.hidden = fields.second.disabled = id !== "alternate";
    $(".timing").hidden = $(".timing").disabled = id !== "continuous";
    $("#even-count").hidden = $("#even-count input").disabled = id !== "alternate" || pendingOrder.length % 2 === 0;
    cycle();
    orderList();
    $("[role=alert]").textContent = "";
    $(".plan-order").hidden = !!entry.direct;
    $("#plan-hint").textContent = entry.direct ? (entry.ownGroup ? "Heal your group without changing targets."
      : entry.current ? "Keep your selected friendly target." : "Target the assigned tank.") + " Each press requests one cast. Only emergency calls use chat."
      : entry.callsOnly ? "Pass the turn by chat. No targeting, casting or countdown."
      : id === "continuous" ? "Example timing only. Cast time plus the longer of recovery or recast, plus buffer. All assigned slots count. Verify actual spell readiness before pressing."
      : id === "paired" ? "Odd slots use lane A, even slots use B. Start each lane separately. Each lane needs at least two healers."
      : id === "alternate" ? "Odd slots heal the first tank. Even slots heal the second. An even count keeps the pattern on wraparound."
      : id === "stagger" ? "Interval sets the opening countdown. Each comma-separated gap sets the delay after that slot, including wraparound."
      : "Choose the time between calls. Edit tank membership in Assignments. Outdated buttons will be disabled.";
  }
  fields.namedItem("style").onchange = () => updateStyle(true);
  updateStyle(false);
  $("form").onsubmit = event => {
    event.preventDefault();
    const data = Object.fromEntries(new FormData(event.target));
    const error = message => { $("[role=alert]").textContent = message; };
    data.interval = Number(data.interval || interval);
    if (data.channel === "Joined channel") data.channelNumber = Number(data.channelNumber);
    if (data.style === "stagger") {
      data.gaps = data.gaps.split(",").map(Number);
      if (data.gaps.length !== pendingOrder.length || !Lifeline.validGaps(data.gaps) ||
          data.gaps.some(n => Math.round(n * 1000) / 1000 !== n))
        return error("Enter one gap per slot, from 0.5 to 60 seconds with up to three decimal places.");
    }
    if (data.style === "continuous") Object.assign(data, values());
    if (data.style === "alternate" && data.target === data.second) return error("Choose two different tanks.");
    const order = [...pendingOrder];
    const release = !$("#even-count").hidden ? order.pop() : null;
    if (!sim.configure(data, order, release)) return error(data.style === "continuous" ?
      "Adjust timing to allow 0.5 to 60 seconds per slot." : "Paired CCH requires at least four assigned healers.");
    finishEdit();
  };
}

function move(list, from, to) {
  list.splice(to, 0, list.splice(from, 1)[0]);
}

function orderList() {
  const style = $("[name=style]").value;
  $("#even-count span").textContent = "Move " + pendingOrder.at(-1) + " to Group 1 for an even rotation.";
  $("#even-count input").checked = false;
  $("#order").innerHTML = pendingOrder.map((name, i) => `<div>
    ${i+1} ${who(sim.member(name))}
    ${style === "paired" ? "Lane " + "AB"[i%2] : style === "alternate" ? "Tank " + (i%2+1) : ""}
    ${tool("up-" + i, "up", "Move " + name + " up", !i)}
    ${tool("down-" + i, "down", "Move " + name + " down", i === pendingOrder.length-1)}
  </div>`).join("");
}

function assignment(name) {
  const p = sim.member(name);
  const choices = Object.keys(roleIcons).filter(role => {
    if (role === "Tank") return p.job === "Cleric";
    if (role === "Backup") return p.job === "Cleric" && (!sim.backup || sim.backup === p);
    return true;
  });
  show("Edit assignment", `<div class="line">${who(p)} ${p.job}</div>
    <label>Role<select name="role">${options(choices, p.role)}</select></label>
    <div id="detail"></div>
    <p>Tank and backup changes reset the rotation. Keep at least two clerics on the tank. To switch backups, reassign the existing backup first.</p>
    <div class="warn" role="alert"></div>`, "Save assignment");
  const detail = () => {
    const role = $("[name=role]").value;
    $("#detail").innerHTML = role === "Group"
      ? `<label>Group<select name="note">${options(Array.from({length: 12}, (_,i) => "Group " + (i+1)), p.note)}</select></label>`
      : role === "Other" ? `<label>Duty<input required name="note" pattern=".*\\S.*" maxlength="40" value="${p.role === "Other" ? escapeText(p.note) : ""}" placeholder="Cures, spot heals…"></label>`
      : `<p>${role === "Tank" ? "In the rotation for " : "Reserve for "}${sim.plan.target}</p>`;
  };
  detail();
  $("[name=role]").onchange = detail;
  $("form").onsubmit = event => {
    event.preventDefault();
    const data = new FormData(event.target);
    if (sim.assign(name, data.get("role"), (data.get("note") || "").trim())) finishEdit();
    else $("[role=alert]").textContent = sim.paired ? "Paired CCH requires four healers." : sim.plan.style === "continuous"
      ? "Keep two or more healers and gaps between 0.5 and 60 seconds." : sim.plan.style === "alternate"
      ? "Switch to Even CCH before changing an alternating rotation’s size." : "Keep at least two clerics in the rotation.";
  };
}

function finishEdit() {
  picked = null;
  modal.close();
  render();
}

function reviewButton() {
  const review = { item: draft(), slot: sim.free(owner) };
  show("Review hotbutton", `<div class="line">${who(sim.member(owner))}<b>${review.item.label}</b></div>
    ${codePreview(review.item)}
    <p>Save to ${owner}’s empty social <b>#${review.slot+1}</b>? You’ll choose a hotbar slot next. Saving won’t run these commands.</p>
    <label class="check"><input type="checkbox" required> I reviewed the simulated commands.</label>`, "Save social");
  $("form").onsubmit = event => {
    event.preventDefault();
    if (sim.save(review.item, review.slot)) picked = review.slot;
    else sim.log("This draft or slot changed. Review again.", "warn");
    modal.close();
    render();
  };
}

function help() {
  show("About Lifeline", `<p>This offline companion to <b>/lifeline</b> uses synthetic players, mana and slots. Reload to reset everything.</p>
    <h3>Healing styles</h3>
    <p>Choose Compact for quick actions. Edit the plan to try timed CCH, staggered heals, paired lanes or a call-only relay. Direct heals rehearse one cast per press as Liora or a healer who accepted your plan.</p>
    <h3>Run a rotation</h3>
    <p>Open the bell for optional Sentinel alerts. Preview a healer’s cues, backup and emergency calls, new hotkey offers or readiness replies. No sound plays here.</p>
    <p>Drag rows while stopped or use Edit chain. Each healer’s offset is measured from the first cast. Start gives the lead one interval. You play every healer. Cast or skip to pass the turn.</p>
    <p>At zero, the chain waits. Cast late, let the backup cover one turn, or skip. Use a status menu to simulate downtime. An emergency call only adds a chat request to History.</p>
    <h3>Hotbuttons</h3>
    <p>Choose Plain social for manual Commands text where the server allows ordinary socials. Select your own gem and verify the target before pressing. Rebuild each social after changes. There is no script, timer or live sync in a plain social.</p>
    <p>In Sync, choose a route and distribute a plan. Review as each healer, choose a local spell and accept or decline. Mark ready when using the display or after placing a button. Plan edits require a fresh review. All messages stay in this rehearsal.</p>
    <p>Review, save, then click an empty slot. Only a player press rehearses the button. No targeting, casting, chat, saves or synchronization reach the game. A real add-on needs host permissions, memorized spells and server support for its commands. Chat cannot confirm a heal.</p>`);
}

function playButton(item) {
  const error = sim.press(item);
  if (error) sim.log(error, "warn");
}

function hotbar(index) {
  if (picked !== null) {
    if (!sim.place(owner, picked, index)) sim.log("Placement failed. Check the social and slot.", "warn");
    picked = null;
  } else {
    const p = sim.member(owner);
    playButton(p.socials[p.bar[index]]);
  }
}

function action(id) {
  const [key, value] = id.split("-");
  if (key in tabs) {
    if (key === "hotbuttons" && tab !== key) {
      owner = sim.active;
      backupSlot = sim.scheduled;
      picked = null;
    }
    tab = key;
  } else switch (key) {
    case "settings": return settings();
    case "alerts": return alertSettings();
    case "plain":
      plain = !plain;
      if (sim.style.direct && !plain) owner = sim.player;
      picked = null;
      break;
    case "selectlines":
      $("#plain-text").focus();
      return $("#plain-text").select();
    case "distribute": sim.distribute(route); break;
    case "offer": return reviewOffer(value);
    case "builder": openBuilder(value); break;
    case "ready":
      if (sim.respond(owner, sim.revision, "Ready")) tab = "sync";
      else sim.log("Check the shared revision and healer availability.", "warn");
      break;
    case "assign": return assignment(value);
    case "cancel": return modal.close();
    case "help": return help();
    case "review": return reviewButton();
    case "history":
      return show("Chain history", `<div class="events">${sim.events.map(e =>
        `<div><time>${e.time}</time><span class="${e.tone}">${escapeText(e.text)}</span></div>`).join("")}</div>`);
    case "up":
    case "down": {
      const to = Number(value) + (key === "up" ? -1 : 1);
      move(pendingOrder, Number(value), to);
      orderList();
      const direction = to === 0 ? "down" : to === pendingOrder.length - 1 ? "up" : key;
      $(`[data-act="${direction}-${to}"]`).focus();
      return;
    }
    case "close":
      sim.clocks.forEach((_, lane) => sim.pause(lane));
      panel.hidden = true;
      $("#reopen").hidden = false;
      return;
    case "min": panel.classList.toggle("mini"); break;
    case "compact": compact = !compact; break;
    case "lane": sim.lane = Number(value); break;
    case "play": sim.mode === "running" ? sim.pause() : sim.run(); break;
    case "stop": sim.reset(); sim.log("Chain stopped. Rotation reset."); break;
    case "cover": sim.cover(); break;
    case "heal":
    case "skip":
    case "emergency": playButton(sim.draft(sim.active, key, sim.scheduled)); break;
    case "type": type = value; picked = null; break;
    case "bar": hotbar(Number(value)); break;
  }
  render();
}

document.addEventListener("click", event => {
  const button = event.target.closest("[data-act]");
  if (button) action(button.dataset.act);
});
$("#reopen").onclick = () => {
  panel.hidden = false;
  panel.classList.remove("mini");
  $("#reopen").hidden = true;
  render();
};
panel.oninput = ({target}) => {
  const key = target.dataset.plain;
  if (!key) return;
  const profile = sim.member(owner).plain;
  const part = ["target", "next"].includes(key) ? profile.slots[draft().slot] : profile;
  part[key] = target.tagName === "SELECT" ? Number(target.value) : target.value;
  refreshPlain();
};
panel.onchange = ({target}) => {
  if (target.dataset.plain) return;
  if (target.dataset.status) sim.setStatus(target.dataset.status, target.value);
  if (target.id === "route") route = target.value;
  if (target.id === "owner") {
    owner = target.value;
    if (sim.style.direct && !plain) sim.player = owner;
    picked = null;
  }
  if (target.id === "slot") { backupSlot = target.value; picked = null; }
  if (target.id === "picked") picked = target.value === "" ? null : Number(target.value);
  render();
};

panel.oncontextmenu = event => {
  const button = event.target.closest('[data-act^="bar-"]');
  if (!button) return;
  event.preventDefault();
  const i = Number(button.dataset.act.split("-")[1]);
  const p = sim.member(owner);
  if (p.bar[i] === null) return;
  p.bar[i] = null;
  sim.log("Unpinned button " + (i+1) + ". The saved social is unchanged.");
  render();
};

let dragged;
panel.ondragstart = event => {
  const row = event.target.closest("[data-row]");
  if (!row || !sim.idle) return event.preventDefault();
  dragged = Number(row.dataset.row);
  event.dataTransfer.setData("text/plain", row.dataset.row);
  event.dataTransfer.effectAllowed = "move";
};
panel.ondragover = event => {
  if (dragged === undefined) return;
  event.preventDefault();
  const row = event.target.closest("[data-row]");
  $(".drag-over")?.classList.remove("drag-over");
  row?.classList.add("drag-over");
};
panel.ondragend = () => {
  dragged = undefined;
  $(".drag-over")?.classList.remove("drag-over");
};
panel.ondrop = event => {
  event.preventDefault();
  const row = event.target.closest("[data-row]");
  if (dragged === undefined || !row || dragged === Number(row.dataset.row)) return;
  const order = [...sim.order];
  move(order, dragged, Number(row.dataset.row));
  dragged = undefined;
  sim.configure(sim.plan, order);
  render();
};

let offset;
function clampPosition() {
  if (panel.style.left === "") return;
  panel.style.left = Math.min(Math.max(0, innerWidth - panel.offsetWidth), Math.max(0, parseFloat(panel.style.left))) + "px";
  panel.style.top = Math.min(Math.max(0, innerHeight - panel.offsetHeight), Math.max(0, parseFloat(panel.style.top))) + "px";
}

const titlebar = $("#titlebar");
titlebar.onpointerdown = event => {
  if (event.button || event.target.closest("button") || innerWidth < 760 || panel.offsetHeight > innerHeight) return;
  const rect = panel.getBoundingClientRect();
  offset = {x: event.clientX - rect.left, y: event.clientY - rect.top};
  titlebar.setPointerCapture(event.pointerId);
};
titlebar.onpointermove = event => {
  if (!offset) return;
  panel.style.position = "absolute";
  panel.style.left = (event.clientX - offset.x) + "px";
  panel.style.top = (event.clientY - offset.y) + "px";
  clampPosition();
};
titlebar.onlostpointercapture = () => { offset = null; };
window.onresize = () => panel.removeAttribute("style");

render();
if (location.hash === "#sentinel") alertSettings();
setInterval(() => {
  if (!sim.clocks.some(clock => clock.mode === "running")) {
    if (displayedNotice) drawNotice();
    return;
  }
  if (sim.tick()) render();
  else drawTime();
}, 50);
