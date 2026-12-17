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
let route = Lifeline.ucs;
let owner = sim.active;
let type = "heal";
let backupSlot = sim.scheduled;
let picked = null;
let presetOwner = "Liora";
let browserStorage;
try { browserStorage = localStorage; } catch { /* Session-only rehearsal in restricted browsers. */ }
const library = new Lifeline.PresetBook(sim, browserStorage);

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

function liveStrip() {
  if (sim.style.direct) return "";
  const session = sim.live;
  const hint = session ? session.history[0] || (compact ? "" : "Liora · ") + session.rules.role
    : "Tank swaps & delay · share in Sync first";
  return `<div class="live-strip">
    <button data-act="live" title="Review live raid controls">${icon("shield", 14)}Live</button>
    ${compact && session ? `<select id="operator" aria-label="Simulate live controls as" title="Simulate live controls as">
      ${options(sim.raidNames, session.actor)}</select>` : ""}
    <span class="${session ? "accent" : "dim"}">${sim.fallbackReason ? "Raid fallback · " + sim.fallbackReason + " · " : ""}${hint}</span>
  </div>`;
}

function quickControls() {
  const {tank, delay, target} = sim.quickActions;
  if (!tank && !delay) return "";
  return `<div class="quick-controls" role="group" aria-label="Live adjustments">
    ${tank ? `<select id="quick-target" aria-label="Simulated current target" title="Simulate targeting a living raid tank">
        <option value="">${sim.replacementTanks.length ? "Target…" : "No target"}</option>
        ${options(sim.replacementTanks, target)}</select>
      <button data-act="quick-tank" ${target ? "" : "disabled"}>Swap to target</button>` : ""}
    ${delay ? '<button data-act="quick-delay">Delay</button>' : ""}
  </div>`;
}

function compactPanel() {
  const { style, plan, active, next } = sim;
  const current = sim.member(active);
  return `<section class="hud ${sim.mode === "missed" || sim.blocked ? "late" : ""} ${style.direct ? "solo" : ""}">
    ${liveStrip()}
    ${lanes()}
    <div class="line">
      ${style.timed ? dial() : portrait(style.direct ? 8 : current.index, 50)}
      <div class="cue">
        <div class="line">
          <h2>${style.callsOnly ? style.name : sim.localSpell(active)}</h2>${transport()}
        </div>
        <div class="target">${icon(style.ownGroup ? "users" : "shield", 15)}<b>${sim.target}</b>
          <span>·</span> ${style.timed ? fmt(sim.gap(sim.scheduled, active)) + " gap" : style.callsOnly ? "Call only" : style.name}
        </div>
        <div class="handoff">${style.timed ? portrait(current.index, 23) : ""}<b class="accent">${active}${current.index ? "" : " (You)"}</b>
          ${style.direct ? "· " + current.status : icon("arrow",15) + next}
        </div>
      </div>
    </div>
    ${buttons()}
    ${quickControls()}
  </section>`;
}

function chain() {
  const { style, plan } = sim;
  const active = sim.member(sim.active);
  const overview = `<div class="overview">
    <div class="spell">${portrait(8, 46)}<div><h2>${style.callsOnly ? style.name : sim.localSpell(sim.active)}</h2>
      <div class="target">${icon(style.ownGroup ? "users" : "shield", 15)}${style.current || style.ownGroup ? "" : "Target "}<b>${sim.target}</b></div></div></div>
    <div class="metric">${style.timed ? `<span>${plan.style === "stagger" ? "Next gap" : "Interval"}</span><b>${icon("clock")}${fmt(sim.gap(sim.scheduled, sim.active))}</b>`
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
  return `${overview}${liveStrip()}${lanes()}<div class="split">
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
      <span>${icon("shield")} ${sim.style.direct ? "On demand · " + sim.target : "Tank team heals " + sim.plan.target}</span></div>
    <div class="assignment labels"><span>Healer</span><span>Class</span><span>Role</span><span>Assignment</span><span>Status</span></div>
    ${sim.people.map(p => `<div class="assignment">
      ${who(p)}<span class="job">${p.job}</span>
      <strong class="role ${p.role}">${icon(roleIcons[p.role])}${p.role}</strong>
      <span class="duty">${p.role === "Tank" ? (sim.style.direct ? sim.target : sim.targetFor(p.name) + " · " + position(p.name))
        : p.role === "Backup" ? (sim.style.direct ? "On standby" : "Cover " + sim.plan.target) : escapeText(p.note)}</span>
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
  const hidden = route === Lifeline.ucs;
  const listeners = sim.people.filter(p => sim.ucsReady(p.name)).length;
  const blocked = hidden && (!sim.ucsReady("Liora") ||
    !recipients.some(name => name !== "Liora" && sim.ucsReady(name)));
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
    const next = direct ? sim.localSpell(name) : backup && !accepted ? "Choose on review" : sim.after(slot) + (sim.style.timed ? " · " + fmt(sim.gap(slot, name)) : "");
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
        <button class="primary" data-act="distribute" ${blocked ? "disabled" : ""}>${icon("send")}${sent ? "Redistribute" : "Distribute"} hotkeys</button>
      </div>
    </div>
    <div class="roster">
      <div class="section-head"><h2>Hotkey sync <span class="count">Lead · Liora</span></h2>
        <span class="readiness"><progress value="${ready}" max="${recipients.length}" aria-label="Ready healers"></progress>${ready} / ${recipients.length} ready</span></div>
      <div class="sync-row labels"><span>Healer</span><span>Assignment</span><span>${direct ? "Local spell" : "Next call"}</span><span>Reply</span></div>
      ${rows}
      <p class="sync-hint">${icon(stale ? "loop" : "chat", 15)}<span>${blocked
        ? sim.ucsStatus === "no raid" ? "Join a raid or choose a different UCS channel."
        : sim.ucsStatus === "not joined" ? "Join the named channel first. Check UCS channel to simulate membership."
        : sim.live?.lostAt != null ? "Waiting for Liora to reconnect. Check Live controls → Raid."
        : "Enable Hidden UCS for Liora and another assigned healer before sending."
        : stale
        ? "Plan changed. Redistribute to request a new review. Old buttons stay disabled."
        : hidden ? "All listeners can read plans and replies. Choose the call channel separately in Setup."
        : sent ? "Review as each healer. Mark ready after setup."
        : "Each healer reviews the plan and builds their own hotkeys."}</span>
      </p>
      <div class="sync-channel">
        <label class="check"><input type="checkbox" id="ucs-enabled" ${sim.ucsEnabled ? "checked" : ""}>Hidden UCS</label>
        <span>${sim.ucsMode} · <b>${sim.ucsAudience || "Waiting for a raid leader"}</b></span>
        <small class="${sim.ucsStatus === "ready" ? "good" : "warn"}">${sim.ucsStatus === "ready" ? listeners + " listening" : sim.ucsStatus}</small>
        <button data-act="ucs" aria-label="Hidden UCS settings">UCS channel</button>
        ${direct ? "" : '<button data-act="live-permissions">Live controls</button>'}
      </div>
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
    ${p.index && p.offer.session && sim.live?.id === p.offer.session
      ? `<label class="check"><input id="follow-live" type="checkbox" checked>Follow live changes</label>
        <p>Trust ${sim.live.coordinator} and authorized raid members to change tanks and delay for this session. You still press each cast.</p>` : ""}
    <p>Accept to build buttons locally. You'll review each save and place it yourself. ${!p.index ? "" :
      route === Lifeline.ucs ? "Your reply uses the shared mock UCS channel." : "Your reply goes to Liora by tell."}</p>`, "Accept plan");
  const slot = () => $("#cover-slot")?.value || name;
  const spell = () => $("#local-spell")?.value || sim.plan.spell;
  const number = () => sim.joined ? Number($("#local-number").value) : undefined;
  function preview() {
    const turn = slot();
    const liveOwner = sim.live && (!p.index || $("#follow-live")?.checked) ? sim.live.coordinator : null;
    $(".slot-info").textContent = sim.style.direct ? "On demand · " + sim.target : position(turn) + " · " + sim.targetFor(turn, liveOwner) + " → " + sim.after(turn)
      + (sim.style.timed ? " in " + fmt(sim.gap(turn, liveOwner)) : "");
    $(".offer-preview").innerHTML = codePreview(sim.draft(name, "heal", turn, spell(), number(), liveOwner));
  }
  function reply(decision) {
    if (!sim.respond(name, revision, decision, spell(), slot(), number(), !!$("#follow-live")?.checked))
      sim.log(route === Lifeline.ucs || sim.plan.channel === Lifeline.ucs
        ? "Check mock UCS settings for Liora and " + name + "." : "Offer changed. Review the latest plan.", "warn");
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
    p.plain = { revision: sim.revision, gem: 0, number: sim.callNumber(owner), slots: {} };
  }
  const profile = p.plain;
  profile.slots[slot] ??= { target: sim.targetFor(slot, null), next: sim.after(slot) };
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
  if (plain && sim.plan.channel === Lifeline.ucs) return `<section class="buttons-page">${heading}
    <p>Hidden UCS requires Lifeline. Choose a regular call channel in Setup to export plain social commands.</p></section>`;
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
        ${effectivePreview(item)}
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

let displayedFallback;
function render() {
  displayedFallback = sim.fallbackReason;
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
    `<button data-act="settings" ${!sim.idle ? 'disabled title="Stop the chain to change the plan"' : ""}>${icon("edit", 17)}Setup</button>` +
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

function liveControls(section = "tank", actor = sim.live?.actor, quick = false) {
  const session = sim.live;
  if (!session) {
    show("Live raid controls", `<h3>Switch tanks or adjust timing during a rotation</h3>
      <p>Join a raid, then distribute hotkeys via Hidden UCS. Liora coordinates the session. No updates are sent through public chat.</p>
      <p>Healers can follow changes when accepting the plan. Every cast still needs a press.</p>
      <button type="button" class="primary" data-act="distribution">${icon("share")}Open distribution</button>`);
    return;
  }
  const {coordinator, current, rules, applied} = session;
  const gaps = sim.liveGaps();
  const first = gaps[0];
  const alternate = sim.plan.style === "alternate";
  const listening = applied.has(actor);
  const assigned = sim.recipients.includes(actor);
  const denied = section !== "raid" && sim.liveDenied(actor, section);
  const selected = sim.quickActions.target;
  if (quick && (denied || (section === "tank" && !selected))) {
    sim.log(denied || "Select a living raid tank first.", "warn");
    return render();
  }
  const rulesText = rules.role + (rules.delegates.length ? " · " + rules.delegates.join(", ") : "");
  const sections = {tank: "Tank", delay: "Delay", permissions: "Permissions", raid: "Raid"};
  const check = (id, title, checked, value = "") => `<label class="check">
    <input type="checkbox" name="${id}" value="${value}" ${checked ? "checked" : ""}>${title}</label>`;
  const fallbackText = () => sim.fallbackReason ? "Raid fallback active · " + sim.fallbackReason
    : sim.contactGraceLeft ? "Normal access · " + Math.ceil(sim.contactGraceLeft / 1000) + "s until raid fallback"
    : "Normal access · fallback armed";
  const header = `<div class="live-summary">
    <div class="live-meta"><b>${coordinator} · Coordinator</b><span>${sim.ucsAudience}</span></div>
    <h3>${current.target}${alternate ? " / " + current.second : ""} · ${sim.style.timed ? fmt(first) + " first gap" : "Call only"}</h3>
    <p>${rulesText}</p>
    ${rules.fallback ? `<p id="fallback-state" class="accent">${fallbackText()}</p>` : ""}
    ${session.history.length ? `<details><summary class="accent">Last change #${session.seq} · ${session.history[0]}</summary>
      ${session.history.slice(1).map((entry, i) => `<p>#${session.seq - i - 1} · ${entry}</p>`).join("") || "<p>No earlier changes.</p>"}</details>` : ""}
  </div>`;
  const error = message => {
    if (modal.open) $("dialog [role=alert]").textContent = message;
    else { sim.log(message, "warn"); render(); }
  };
  if (quick && section === "tank" && !alternate)
    return confirmReview(sim.reviewLive(actor, "tank", {slot: "target", name: selected}, true));
  let controls;
  if (section === "tank") {
    const choices = sim.replacementTanks;
    controls = `${alternate ? `<label>Tank slot<select name="slot">
        <option value="target">First tank · ${current.target}</option>
        <option value="second">Second tank · ${current.second}</option></select></label>` : ""}
      ${quick ? `<h3>Current target · ${selected}</h3>` : `<label>Living raid tank<select name="tank" required><option value="">Choose replacement…</option>
        ${options(choices)}</select></label>`}
      <p>${choices.length ? "Changes the target on each follower’s next press. This won’t redirect a cast in progress." : "No replacements available. Check the raid roster."}</p>`;
  } else if (section === "delay") {
    controls = `<div class="live-stepper">
      <button type="button" data-step="-1" aria-label="Decrease delay by 0.1 seconds">−0.1</button>
      <label>First gap (seconds)<input type="number" name="seconds" value="${first.toFixed(1)}" min="0.5" max="60" step="0.1" required></label>
      <button type="button" data-step="1" aria-label="Increase delay by 0.1 seconds">+0.1</button></div>
      <p>From 0.5 to 60 seconds in tenths. Every gap shifts by the same amount starting at the next handoff. The current timer and turn stay in place.</p>
      ${sim.plan.gaps ? `<p class="accent">Current gaps · ${gaps.map(fmt).join(" / ")}</p>` : ""}`;
  } else if (section === "permissions") {
    controls = `<label>Who can adjust<select name="role">${options(Lifeline.liveRoles, rules.role)}</select></label>
      <div id="delegates" ${rules.role === "Named delegates" ? "" : "hidden"}>
        <p>Choose up to three raid members.</p>
        <div class="delegate-list">${sim.raidNames.filter(name => name !== coordinator)
          .map(name => check("delegate", name, rules.delegates.includes(name), name)).join("")}</div>
      </div>
      ${check("fallback", "Allow any raid member during coordinator downtime", rules.fallback)}
      <p>Confirmed death or linkdead status grants access immediately. Zoning or disconnecting requires 15 seconds without contact. Normal access returns on reconnect.</p>
      ${check("tank", "Allow tank swaps", rules.tank)}
      ${check("delay", "Allow delay changes", rules.delay)}
      <p>Only the coordinator can change permissions. Unknown health or another zone alone never enables fallback.</p>`;
  } else {
    const eligible = !assigned || ["Ready", "Accepted"].includes(sim.syncStatus(actor));
    controls = `<div class="live-summary">
      <h3>${actor} · ${actor === coordinator ? "Coordinator" : !listening ? "Not following" : assigned ? "Following" : "Observer"}</h3>
      <p>${assigned ? "Following updates your session’s tank and timing. Your saved plan stays unchanged." : "Observe and help when authorized. Your own plan and buttons stay unchanged."}</p>
      ${actor === coordinator ? '<button type="button" id="end-session">End session…</button>' : !eligible ? '<button type="button" data-act="distribution">Review hotkey offers</button>' :
        `<button type="button" id="membership">${listening ? "Leave session" : assigned ? "Follow live changes" : "Join as observer"}</button>`}
      ${listening && applied.get(actor) !== current ? '<button type="button" id="refresh-session">Refresh live changes</button>' : ""}
      </div>
      <h3>Simulate raid health</h3>
      <div class="fields">${[coordinator, ...Lifeline.tanks].map(name => `<label>${name} health
        <select data-health="${name}">${options(name === coordinator ? Lifeline.coordinatorStates : Lifeline.health, sim.health.get(name))}</select></label>`).join("")}</div>
      <p>Try Zoning or Disconnected for 15 seconds, then choose Alive to restore normal access. Enable fallback in Permissions first.</p>`;
  }
  const navigation = quick ? `<p>Adjusting as <b>${actor}</b></p>` : `
    <label>Simulate as<select id="actor">${options(sim.raidNames, actor)}</select></label>
    <div class="live-tabs">${Object.entries(sections).map(([key, name]) =>
      `<button type="button" data-live="${key}" aria-pressed="${section === key}">${name}</button>`).join("")}</div>`;
  const title = quick ? (section === "tank" ? "Swap to target" : "Adjust delay") : "Live raid controls";
  show(title, `${header}${navigation}
    <fieldset class="live-fields" ${denied ? "disabled" : ""}>${controls}</fieldset>
    <p class="warn" role="alert">${denied || ""}</p>`, denied || section === "raid" ? "" : "Review change");
  const form = $("dialog form");
  const fields = form.elements;
  if (rules.fallback && !sim.fallbackReason && sim.contactGraceLeft) {
    const update = () => {
      if (!modal.open || !form.isConnected || sim.live !== session) return;
      $("#fallback-state").textContent = fallbackText();
      if (sim.contactGraceLeft) setTimeout(update, Math.min(1000, sim.contactGraceLeft));
      else if (denied) liveControls(section, actor);
    };
    update();
  }
  form.onclick = ({target}) => {
    if (target.dataset.step) {
      const seconds = fields.seconds;
      const amount = Math.round((seconds.valueAsNumber || first) * 10) + Number(target.dataset.step);
      seconds.value = (Math.max(5, Math.min(600, amount)) / 10).toFixed(1);
      error("");
    }
    if (target.dataset.live) liveControls(target.dataset.live, actor);
    if (target.id === "end-session") return confirmReview(sim.reviewLive(actor, "end"));
    if (target.id === "membership" || target.id === "refresh-session") {
      if (!sim.followLive(actor, !listening || target.id === "refresh-session")) return error("Check your Hidden UCS connection and accepted plan.");
      render();
      liveControls(section, actor);
    }
  };
  form.onchange = ({target}) => {
    if (target.id === "actor") {
      sim.selectOperator(target.value);
      render();
      return liveControls(section);
    }
    if (target.name === "role") $("#delegates").hidden = target.value !== "Named delegates";
    if (target.dataset.health) {
      sim.setHealth(target.dataset.health, target.value);
      render();
      liveControls(section, actor);
    }
  };
  form.onsubmit = event => {
    event.preventDefault();
    if (denied || section === "raid") return;
    const input = section === "tank" ? {slot: fields.slot?.value || "target", name: quick ? selected : fields.tank.value}
      : section === "delay" ? Number(fields.seconds.value) : {
        role: fields.role.value, delegates: new FormData(form).getAll("delegate"),
        fallback: fields.fallback.checked, tank: fields.tank.checked, delay: fields.delay.checked
      };
    confirmReview(sim.reviewLive(actor, section, input, quick));
  };
  function confirmReview(review) {
    if (review.error) return error(review.error);
    const input = review.value;
    const permissions = review.kind !== "permissions" ? "" : `<p>Tank swaps ${input.tank ? "on" : "off"} · Delay ${input.delay ? "on" : "off"} · Downtime fallback ${input.fallback ? "on" : "off"}</p>`;
    const cycle = values => sim.clocks.map((_, lane) =>
      fmt(values.reduce((sum, value, i) => sum + (sim.laneOf(sim.order[i]) === lane ? value : 0), 0))).join(" / ");
    const timing = review.gaps ? `<p>Cycle · ${cycle(gaps)} → ${cycle(review.gaps)}</p>
      <p>New gaps · ${review.gaps.map(fmt).join(" / ")}</p>
      ${sim.plan.style === "continuous" && input < sim.plan.interval
        ? '<p class="warn">Faster than the no-downtime cycle. Healers may still be recovering.</p>' : ""}` : "";
    show("Review live change", `${header}<h3>${review.summary}</h3>${permissions}${timing}
      <p>${actor} sends this change to session followers over Hidden UCS. Your saved plan and buttons stay intact. No spell is cast.</p>
      ${review.notice ? `<div class="live-notice">
        <label class="check"><input id="announce" type="checkbox" checked>Announce to ${sim.joined ? "@" + sim.plan.channelName : "Raid"}</label>
        <p>Also post one visible message for players without Lifeline.</p>
        <code class="snippet">${escapeText(review.notice)}</code>
      </div>` : ""}
      <p class="warn" role="alert"></p>`, "Confirm change");
    $("dialog form").onsubmit = e => {
      e.preventDefault();
      const problem = sim.applyLive(review, !!$("#announce")?.checked);
      if (problem) return error(problem);
      modal.close();
      render();
    };
  }
}

function mockUcsSettings() {
  const manual = sim.ucsMode === "Joined only";
  const leaders = ["No raid", ...sim.people.map(p => p.name)];
  show("UCS channel", `<div class="ucs-row">
      <label>Mode<select name="mode">${options(Lifeline.ucsModes, manual ? "Named" : sim.ucsMode)}</select></label>
      <button type="button" id="generate-room">${icon("loop", 15)}Generate raid channel</button>
    </div>
    <div id="raid-room">
      <label>Raid leader<select name="leader">${options(leaders, sim.raidLeader || "No raid")}</select></label>
      <p>Join quietly when a raid forms. A new leader changes the channel. Leave automatically when the raid ends.</p>
    </div>
    <div id="named-room">
      <label>Channel name<input name="room" autocomplete="off" maxlength="64" value="${sim.ucsName}"></label>
      <p>Give the same name to each healer. Never enter a password here.</p>
      <label class="check"><input type="checkbox" name="automatic" ${manual ? "" : "checked"}>Auto join &amp; leave quietly</label>
      <label class="check" id="joined-room"><input type="checkbox" name="joined">Simulate existing UCS membership</label>
    </div>
    <div class="ucs-summary" aria-live="polite"><b></b><p></p></div>
    <div class="ucs-listeners"><h3>Simulated listeners</h3>
    <div class="fields">${sim.people.map(p => `<label class="check">
      <input type="checkbox" name="subscriber" value="${p.name}" ${sim.mockUcs.has(p.name) ? "checked" : ""}>
      ${p.name}${p.status === "Offline" ? " · offline" : ""}</label>`).join("")}</div></div>
    <p>Normal UCS permissions apply in game. Saving clears hidden offers and stops hidden rotations. Save only keeps UCS off. No messages leave this rehearsal.</p>`,
    "Save & join");
  const form = $("dialog form");
  const {mode, leader, room, automatic, joined} = form.elements;
  const save = form.querySelector('[type="submit"]');
  const off = document.createElement("button");
  off.textContent = "Save only";
  save.after(off);
  const raid = () => leader.value === "No raid" ? "" : leader.value;
  const selectedMode = () => mode.value === "Named" && !automatic.checked ? "Joined only" : mode.value;
  function update() {
    const named = mode.value === "Named";
    const listen = selectedMode() === "Joined only";
    const invalid = named && !Lifeline.validRoom(room.value);
    $("#raid-room").hidden = named;
    $("#named-room").hidden = !named;
    $("#joined-room").hidden = !listen;
    const preview = named ? room.value : Lifeline.raidRoom(raid());
    $(".ucs-summary b").textContent = invalid ? "Choose a channel name" : preview || "Waiting for a raid leader";
    $(".ucs-summary p").textContent = invalid ? "Use 1–24 letters or digits, starting with a letter."
      : !named ? (preview ? "Only raid members’ messages are accepted. Other listeners can still read them." : "Waiting for a raid. No messages will be sent.")
      : listen ? "Joined only. Manage membership yourself in UCS, including passwords or invitations."
      : "Listeners can read all data. A generated name does not control access.";
    save.textContent = listen ? "Save & listen" : "Save & join";
    off.disabled = save.disabled = invalid;
  }
  const membership = () => { joined.checked = sim.mockJoined.has(room.value.toLowerCase()); };
  room.oninput = () => { membership(); update(); };
  form.onchange = update;
  $("#generate-room").onclick = () => {
    mode.value = "Named";
    room.value = sim.generateRoom();
    automatic.checked = true;
    membership();
    update();
    room.select();
  };
  membership();
  update();
  form.onsubmit = event => {
    event.preventDefault();
    if (!sim.setUcsChannel(selectedMode(), room.value, event.submitter !== off, raid())) return;
    if (sim.ucsMode === "Joined only") {
      const key = room.value.toLowerCase();
      if (joined.checked) sim.mockJoined.add(key);
      else sim.mockJoined.delete(key);
    }
    sim.setMockUcs(new FormData(event.target).getAll("subscriber"));
    sim.log("Hidden UCS · " + sim.ucsStatus + ". " + (sim.plan.channel === Lifeline.ucs
      ? "Review hidden hotbuttons and restart the rotation." : "No plans sent."));
    modal.close();
    render();
  };
}

function reviewHiddenDistribution() {
  const selected = sim.recipients.filter(name => sim.ucsReady(name));
  show("Share via Hidden UCS", `<p>${sim.ucsMode} · <b>${sim.ucsAudience}</b></p><p>Simulated recipients · ${selected.join(", ")}</p>
    <p>This shares the plan with all mock listeners. Only assigned healers get a hotkey offer. Replies use the same shared channel.</p>
    ${sim.style.direct || !sim.raidLeader ? "" : "<p>Liora coordinates live tank swaps and delay over Hidden UCS. Healers can opt out. Other raid members may join as observers.</p>"}
    <p>Rotation calls still use <b>${sim.plan.channel}</b>. No messages leave this browser.</p>`, "Confirm send");
  $("dialog form").onsubmit = event => {
    event.preventDefault();
    sim.distribute(Lifeline.ucs);
    modal.close();
    render();
  };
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

const styles = {
  cch: ["clock", "Keep the same gap between healers."],
  continuous: ["loop", "Fit one round into a spell’s reuse time."],
  stagger: ["log", "Set a different gap after each turn."],
  paired: ["users", "Run two rotations on one tank."],
  alternate: ["shield", "Switch tanks on every turn."],
  relay: ["chat", "Call the next healer without casting."],
  tank: ["shield", "Target one tank and request a quick heal."],
  group: ["users", "Heal your group and keep your target."],
  spot: ["heal", "Heal the player you have targeted."],
  hot: ["heart", "Start a heal that ticks over time."],
  cure: ["other", "Remove an effect from your target."]
};
const defaultGaps = size => Array.from({length: size}, (_, i) => i % 2 ? 3.5 : i === size-1 ? 3 : 2.5);
const setupButton = (id, label, glyph = "", theme = "", disabled = false) =>
  `<button type="button" data-setup="${id}" class="${theme}" ${disabled ? "disabled" : ""}>${glyph ? icon(glyph) : ""}${label}</button>`;
const nextStep = label => `<button type="button" class="primary" data-setup="next" aria-label="Next · ${label}">
  ${icon("arrow")}<span>Next<span class="step-name"> · ${label}</span></span></button>`;
const choice = (key, label, list, current) =>
  `<label>${label}<select name="${key}">${options(list, current)}</select></label>`;
const localNumber = (number = 1) =>
  `<label>Local channel number<select name="channelNumber">${numberOptions(10, number, "/")}</select></label>`;
const timingValues = {cast: 10, recovery: 2.5, recast: 0, buffer: 0};
const heading = (title, message) => `<div><h2>${title}</h2><p>${message}</p></div>`;

function styleChoices({plan}) {
  const direct = !!Lifeline.styles[plan.style].direct;
  const entries = Object.entries(Lifeline.styles).filter(([, item]) => !!item.direct === direct);
  return `${heading("How will you heal?", direct
    ? "Heal when needed. Every press requests one cast with no rotation or timer."
    : "CCH means Complete Heal chain. Healers take turns to keep heals landing regularly. Each player still presses to cast.")}
    <div class="method" role="group" aria-label="Healing method">
    ${["Chain", "On demand"].map((name, i) => `<button type="button" aria-pressed="${direct === !!i}" data-setup="method:${i}">${icon(i ? "heal" : "link", 15)}${name}</button>`).join("")}</div>
    <div class="style-options" role="group" aria-label="Healing style">${entries.map(([id, item]) =>
      `<button type="button" data-setup="style:${id}" aria-label="${item.name}" aria-pressed="${id === plan.style}">
        <strong>${icon(styles[id][0], 17)}${item.name}${id === plan.style ? icon("check", 16) : ""}</strong>
        <span>${styles[id][1]}</span></button>`).join("")}</div>`;
}

function teamChoices({plan, order, backup}) {
  const style = Lifeline.styles[plan.style];
  const direct = !!style.direct;
  const reserve = sim.people.filter(p => p.job === "Cleric" && !order.includes(p.name)).map(p => p.name);
  const alternate = plan.style === "alternate";
  const paired = plan.style === "paired";
  const instruction = direct ? (style.current ? "Select a friendly player before casting." : style.ownGroup
    ? "Choose a group spell. Your current target stays selected." : "Your button will select this tank before casting.")
    : alternate ? "Odd slots heal the first tank. Even slots heal the second. Use an even number of healers."
    : paired ? "Odd slots form lane A and even slots form lane B. Start each lane separately."
    : "The top healer goes first. Use the arrows to change who follows each call.";
  return `${heading(direct ? "Who will you heal?" : "Set the healing order", instruction)}
    <div class="setup-pair">
    ${style.callsOnly ? "" : choice("spell", "Spell", Lifeline.spellsFor(plan.style), plan.spell)}
    ${style.current || style.ownGroup ? "" : choice("target", "Tank target", Lifeline.tanks, plan.target)}
    ${alternate ? choice("second", "Second tank", Lifeline.tanks, plan.second) : ""}
    ${direct ? "" : choice("backup", "Backup healer", ["None", ...reserve], backup || "None")}</div>
    ${direct ? `<p>These healers can receive hotkeys in Sync. They can press whenever needed.</p>
        <div class="direct-team">${order.map(name => who(sim.member(name))).join("")}</div>`
    : `<div id="order">${order.map((name, i) => `<div><span class="number">${i+1}</span>${who(sim.member(name))}
        <small>${paired ? "Lane " + "AB"[i%2] : alternate ? (i % 2 ? plan.second : plan.target) : ""}</small>
        ${[["up", !i], ["down", i === order.length-1], ["x", order.length <= (paired ? 4 : 2)]].map(([symbol, blocked]) =>
          `<button type="button" class="tool" data-setup="${symbol}:${i}" aria-label="${symbol === "x" ? "Remove " + name : "Move " + name + " " + symbol}" ${blocked ? "disabled" : ""}>${icon(symbol, 15)}</button>`).join("")}
      </div>`).join("")}</div>
      <div class="add-healer">${reserve.filter(name => name !== backup).map(name => setupButton("add:" + name, "Add " + name, "heal")).join("")}</div>
      <p>A backup can cover one missed turn. Choose None to add the backup to the rotation. Removed healers move to Group 1 when you apply.</p>`}`;
}

function callsChoices({plan, order}) {
  const style = Lifeline.styles[plan.style];
  const channels = style.direct ? Lifeline.channels : [...Lifeline.channels.filter(c => !style.callsOnly || c !== "Silent"), "Tell next", Lifeline.ucs];
  const summaries = {
    Raid: "Everyone in your raid can see /rsay calls. Sync and live changes use a separate channel.",
    Group: "Only your group sees these messages.",
    "Joined channel": "Use an existing channel for visible calls. Check its name and local number with /list on each character.",
    "Tell next": "Only the next healer receives the call.",
    [Lifeline.ucs]: "Handoffs use the UCS channel in Sync. Each healer must be listening. No chat command is sent.",
    Silent: "Keep the display local. No chat, including emergency calls."
  };
  const numeric = (key, label, min = .5) => `<label>${label}<input name="${key}" type="number" min="${min}" max="60" step=".001" required value="${plan[key]}"></label>`;
  let timing = "";
  if (plan.style === "continuous") {
    timing = `<div class="timing">
      ${numeric("cast", "Cast (s)", .001)}${numeric("recovery", "Recovery (s)", 0)}${numeric("recast", "Recast (s)", 0)}${numeric("buffer", "Buffer (s)", 0)}
      <output></output></div>
      <p>Cast is how long the spell takes. Recovery delays your next spell. Recast delays this spell. The longer delay sets the wait. Buffer adds extra time for lag.</p>`;
  } else if (style.timed) {
    timing = `<div class="setup-pair">${numeric("interval", plan.style === "stagger" ? "Opening delay (seconds)" : "Interval (seconds)")}
      <p>${plan.style === "stagger" ? "Time to prepare before the lead healer’s first turn." : "Time from one press to the next healer’s cue."}</p></div>`;
    if (plan.style === "stagger") timing += `<label>Gaps after each healer (seconds)<input name="gaps" maxlength="100" value="${escapeText(plan.gaps)}"></label>
      <p>Enter ${order.length} gaps in order, separated by commas. The last gap leads back to ${order[0]}.</p>`;
  }
  return `${heading(style.timed ? "How far apart are the calls?" : style.direct ? "Where should SOS go?" : "How will you call the next healer?",
    style.direct ? "Your heal stays quiet. Only the emergency button uses this channel." : style.callsOnly ? "Each press hands off by chat. You cast separately." :
    plan.style === "continuous" ? "Split one spell cycle evenly across all healers. Check these example times against your spell." : "The timer shows when to press. It holds at zero until someone acts.")}
    ${timing}
    <div class="setup-pair">${choice("channel", "Channel", channels, plan.channel)}<p>${summaries[plan.channel]}</p></div>
    ${plan.channel === "Joined channel" ? `<div class="setup-pair"><label>Joined channel name<input name="channelName" required maxlength="64" value="${escapeText(plan.channelName)}"></label>${localNumber(plan.channelNumber)}</div>` : ""}
    <p>Use Sync to send hotkeys separately. You can share a preset through a different channel.</p>`;
}

function draftSummary({plan, order, backup}, title = "Draft preview") {
  const style = Lifeline.styles[plan.style];
  const target = style.current ? "Selected player" : style.ownGroup ? "Your group" : plan.second && plan.style === "alternate" ? plan.target + " / " + plan.second : plan.target;
  const valid = sim.preset({plan, order, backup}, true);
  const timing = valid?.plan;
  const channel = plan.channel === "Joined channel" ? escapeText(plan.channelName) : plan.channel;
  const total = [0, 0];
  const rows = order.map((name, i) => {
    const paired = plan.style === "paired";
    const lane = paired ? i % 2 : 0;
    const start = total[lane];
    if (timing) total[lane] += timing.gaps?.[i] ?? timing.interval;
    return `<div>${portrait(sim.member(name).index, 22)}${name}<span>${paired ? "AB"[lane] + " · " : ""}
      ${style.callsOnly ? "Call " + (i+1) : !timing ? "—" : "+" + fmt(start)}</span></div>`;
  }).join("");
  return `<div class="preview-head"><span>${title}</span><strong>${style.name}</strong></div>
    <div class="plan-facts">
      ${style.callsOnly ? "" : `<div>${icon("heal", 15)}${plan.spell}</div>`}
      <div>${icon("shield", 15)}${target}</div><div>${icon("chat", 15)}${channel || "Choose channel"}</div>
    </div>
    ${style.direct ? `<p>On demand · No timer</p><p>Hotkey recipients</p><p>${order.join(", ")}</p>` :
      `<div class="cue-order"><p>${style.callsOnly ? "Call order" : "Time from first healer"}</p>${rows}</div>
      ${backup ? `<div class="reserve-note">${icon("backup")}${backup} on backup</div>` : ""}
      ${style.timed && timing ? `<b class="accent">${total[1] ? "A " + fmt(total[0]) + " · B " + fmt(total[1]) : fmt(total[0])} per round</b>` : ""}`}`;
}

function reviewChoices({plan, order, backup}) {
  const style = Lifeline.styles[plan.style];
  const opening = plan.style === "continuous" ? Lifeline.spacing(plan, order.length).at(-1) : plan.interval;
  const first = order[0];
  const next = order[plan.style === "paired" ? 2 : 1];
  const target = style.ownGroup ? "your group" : style.current ? "the currently selected player" : plan.target;
  const points = [
    style.direct ? "Choose when to heal. You can use the display or a reviewed hotbutton."
      : (style.callsOnly ? "The first call belongs to " + first + "." : "Start gives the lead healer " + fmt(opening) + " to prepare. " + first + " leads" + (plan.style === "paired" ? " lane A and " + order[1] + " leads lane B." : " the round.")),
    style.callsOnly ? "Call next passes the turn to " + next + ". Use your own spell button to heal."
      : "Press Cast heal to request " + plan.spell + " on " + target + "." + (style.direct ? "" : " The turn passes to " + next + "."),
    style.direct ? (plan.channel === "Silent" ? "Emergency calls are off." : "Press Emergency call to ask for help.") :
      (backup ? "If a healer misses a turn, " + backup + " can cover it. " : "") + "Skip passes the turn without a cast."
  ];
  return `${heading("Ready to rehearse?", "Check your settings and see how a turn works.")}
    <ol class="review-steps">${points.map(point => `<li>${point}</li>`).join("")}</ol>
    <p>Applying this setup resets the rotation. Review outdated hotbuttons before use. No casts happen automatically.</p>
    <p>Save a preset to reuse or share this setup without changing the active plan.</p>`;
}

function timingReview(plan) {
  if (!Lifeline.styles[plan.style].timed) return "";
  const details = plan.style === "continuous"
    ? `Cast ${fmt(plan.cast)} · Recovery ${fmt(plan.recovery)} · Recast ${fmt(plan.recast)} · Buffer ${fmt(plan.buffer)}`
    : plan.style === "stagger" ? `Opening delay ${fmt(plan.interval)} · Gaps ${plan.gaps.map(fmt).join(", ")}`
    : `Interval ${fmt(plan.interval)}${plan.style === "paired" ? " in each lane" : ""}`;
  return `<div class="timing-review"><h3>${icon("clock")}Timing</h3><p>${details}</p></div>`;
}

function settings(openLibrary = false) {
  let draft, step = 0, source = "", selected = "", action = "", notice = "";
  let offer, delivery = Lifeline.ucs, recipient;
  let scope;
  function load({plan, order, backup, name}) {
    const target = plan.target || Lifeline.tanks[0];
    const gaps = plan.style === "stagger" && plan.gaps || defaultGaps(order.length);
    draft = {plan: {...timingValues, target, second: Lifeline.tanks.find(t => t !== target),
      channelName: "Heals", channelNumber: 1, ...plan, gaps: gaps.join(", ")}, order: [...order], backup};
    source = name || "";
    step = 0;
  }
  load({plan: sim.plan, order: sim.order, backup: sim.backup?.name || ""});

  function edited() {
    const plan = {...draft.plan};
    if (plan.style === "stagger") plan.gaps = plan.gaps.split(",").map(Number);
    return {...draft, plan};
  }
  function validate() {
    const {plan, order} = edited();
    if (plan.style === "alternate") {
      if (plan.target === plan.second) return [1, "Choose two different tanks."];
      if (order.length % 2) return [1, "Use an even number of healers. Remove a slot or add another healer."];
    }
    if (plan.style === "paired" && order.length < 4) return [1, "Add at least four healers for two rotations."];
    if (plan.channel === "Joined channel" && !/^[A-Za-z0-9_-]{1,64}$/.test(plan.channelName))
      return [2, "Use only letters, numbers, underscores and hyphens in a channel name."];
    if (plan.channel === "Joined channel" && sim.reservedRoom(plan.channelName))
      return [2, "This channel carries add-on data. Pick Hidden UCS or another joined channel."];
    if (sim.preset(edited())) return;
    if (plan.style === "stagger") return [2, "Enter one gap per slot and an opening delay, each from 0.5 to 60 seconds."];
    if (plan.style === "continuous") return [2, "Use 0 to 60 seconds for each time, a positive cast and at least 0.5 seconds between turns."];
    return [2, "Enter 0.5 to 60 seconds with up to three decimal places."];
  }
  function error(message) {
    const box = scope.querySelector("[role=alert]");
    box.textContent = message;
    box.scrollIntoView({block: "nearest"});
  }
  function check() {
    const issue = validate();
    if (!issue) return true;
    step = issue[0];
    draw();
    error(issue[1]);
    return false;
  }
  function chooseStyle(id) {
    const {plan} = draft;
    if (plan.style === id) return;
    const style = Lifeline.styles[id];
    Object.assign(plan, {style: id, spell: style.spell, interval: style.interval || 3});
    if (style.ownGroup) plan.channel = "Group";
    if (style.direct && plan.channel === Lifeline.ucs) plan.channel = "Silent";
    if (style.direct && plan.channel === "Tell next" || style.callsOnly && plan.channel === "Silent") plan.channel = "Raid";
    if (id === "stagger") plan.gaps = defaultGaps(draft.order.length).join(", ");
  }

  function updatePreview() {
    const draftPlan = edited();
    $("#setup-preview").innerHTML = draftSummary(draftPlan, source ? "Editing · " + escapeText(source) : "Draft preview");
    if ($(".timing output")) {
      const preview = sim.preset(draftPlan);
      $(".timing output").textContent = preview
        ? fmt(preview.plan.gaps.reduce((sum, n) => sum + n, 0)) + " cycle · " + draft.order.length + " healers · " + fmt(preview.plan.interval) + " first gap"
        : "Check the times and channel before continuing.";
    }
  }
  function frame(title, body, preview, actions, extra = "", info = "") {
    modal.innerHTML = `<form class="setup-form" novalidate>
      <header>${icon("heart", 19)}<h2 id="modalTitle">${title}</h2>${extra}${tool("cancel", "x", "Close dialog")}</header>
      <div class="setup-scroll">
        ${notice ? `<p class="setup-success" role="status">${icon("check", 15)}${escapeText(notice)}</p>` : ""}
        <div class="setup-layout"><div class="setup-card">${body}</div>
          <aside id="setup-preview" aria-label="Plan summary">${preview}</aside>
        </div>
        <div class="warn" role="alert"></div>
      </div>
      <div class="actions">${info}${actions}</div>
    </form>`;
    notice = "";
    scope = modal.querySelector("form");
    scope.onsubmit = event => event.preventDefault();
    scope.onclick = event => {
      const button = event.target.closest("[data-setup]");
      if (button) handle(...button.dataset.setup.split(":"));
    };
    if (!modal.open) modal.showModal();
    modal.scrollTop = 0;
    $("#modalTitle").tabIndex = -1;
    $("#modalTitle").focus({preventScroll: true});
  }
  function draw() {
    const style = Lifeline.styles[draft.plan.style];
    const labels = ["Style", style.direct ? "Spell & target" : "Team", style.timed ? "Timing & calls" : "Calls", "Review"];
    const steps = `<div class="setup-steps" role="group" aria-label="Setup steps">${labels.map((name, i) =>
      `<button type="button" data-setup="step:${i}" ${i === step ? 'aria-current="step"' : ""} aria-label="${name}">
       <span>${i + 1}</span>${name}</button>`).join("")}</div>`;
    const body = [styleChoices, teamChoices, callsChoices, reviewChoices][step](draft);
    const save = setupButton("save", source ? "Save as copy" : "Save preset", "save");
    const actions = (source ? setupButton("update", "Update preset", "save") : "") + save +
      `<span class="push"></span>` + (step ? setupButton("back", "Back") : setupButton("cancel", "Cancel"))
      + (step === 3 ? setupButton("apply", "Apply changes", "check", "primary") :
        nextStep(labels[step+1]));
    frame("Healing setup", steps + body, "", actions,
      setupButton("library", "Saved presets", "grid", "open-library"));
    updatePreview();
    scope.oninput = ({target: field}) => {
      if (field.name === "backup") draft.backup = field.value === "None" ? "" : field.value;
      else draft.plan[field.name] = field.type === "number" || field.name === "channelNumber" ? Number(field.value || NaN) : field.value;
      scope.querySelector("[role=alert]").textContent = "";
      updatePreview();
    };
    scope.onchange = ({target: field}) => {
      if (["channel", "backup", "second", "target"].includes(field.name)) {
        draw();
        scope.elements[field.name].focus({preventScroll: true});
      }
    };
  }
  const list = () => library.list(presetOwner);
  const entry = () => list().find(item => item.name === selected);
  const otherPlayers = () => sim.people.filter(p => p.name !== presetOwner && p.status !== "Offline").map(p => p.name);
  function saved() {
    const all = list();
    const item = entry() || all[0];
    selected = item?.name || "";
    const incoming = library.inbox.get(presetOwner);
    const body = `<div class="setup-pair">
        ${choice("owner", "Preview as", sim.people.map(p => p.name), presetOwner)}
        <p>${all.length} / 24 saved · ${library.storage ? "This browser" : "This session"}<br>Each healer has a private library.</p></div>
      ${incoming ? setupButton("receive", "Review preset from " + incoming.sender, "send", "cast") : ""}
      ${all.length ? `<div class="preset-list" role="group" aria-label="Saved presets">${all.map((row, i) =>
        `<button type="button" data-setup="select:${i}" aria-pressed="${row.name === selected}">
          ${icon(styles[row.plan.style][0])}<span><b>${escapeText(row.name)}</b><small>${Lifeline.styles[row.plan.style].name} · ${row.order.length} healers</small></span>${icon("right", 15)}</button>`).join("")}</div>
      <div class="library-tools">${setupButton("rename", "Rename", "pencil")}${setupButton("delete", "Delete", "x")}
        ${setupButton("share", "Share preset", "share", "cast")}</div>
      <p>Load a preset into Setup to edit it. This replaces the draft only. Your active plan stays unchanged.</p>`
        : heading("Keep a setup for later", "Save the current draft here, then load, change or share it whenever you need it.")}`;
    frame("Saved presets", body, draftSummary(item || edited(), item ? "Saved preview" : "Current draft"),
      setupButton("resume", "Back to setup") + (item ? setupButton("load", "Load into setup", "edit", "primary")
        : setupButton("save", "Save preset", "save", "primary")));
    scope.elements.owner.onchange = event => {
      if (presetOwner !== event.target.value) source = "";
      presetOwner = event.target.value;
      selected = "";
      saved();
    };
    scope.querySelector(".preset-list [aria-pressed=true]")?.scrollIntoView({block: "nearest"});
  }
  function manage(mode) {
    action = mode;
    const create = mode === "save";
    const update = mode === "update";
    const item = create || update ? edited() : entry();
    const name = create ? "" : update ? source : item.name;
    const [title, prompt, submit] = {
      save: ["Save a preset", "Give this draft a name you’ll remember. Saving leaves the active plan unchanged.", "Save preset"],
      update: ["Update preset", "Replace the saved settings for “" + name + "” with this draft? Previously shared copies stay unchanged.", "Confirm update"],
      delete: ["Delete preset", "Remove “" + name + "” from this library? Your active plan and previously shared copies stay unchanged.", "Confirm delete"],
      rename: ["Rename preset", "Choose a new name for “" + name + "”. The saved settings stay the same.", "Save name"]
    }[mode];
    frame(title, heading(presetOwner + "’s library", escapeText(prompt)) + (mode === "delete" || update ? "" :
      `<label>Preset name<input name="presetName" maxlength="32" placeholder="Friday raid" value="${escapeText(name)}" autocomplete="off"></label>
       <p>Start with a letter or number. Up to 32 characters.</p>`),
    draftSummary(item, mode === "delete" || mode === "rename" ? "Saved preview" : "Draft preview"),
    setupButton(create || update ? "resume" : "library", "Cancel") + setupButton("commit", submit, "", mode === "delete" ? "emergency" : "primary"));
    scope.elements.presetName?.select();
  }
  function commit() {
    const remove = action === "delete";
    const name = scope.elements.presetName?.value.trim() ?? (remove ? selected : source);
    const rename = action === "rename";
    const message = remove ? library.remove(presetOwner, selected)
      : library.save(presetOwner, name, rename ? entry() : edited(), rename ? selected : action === "update" ? source : null);
    if (message) return error(message);
    if (rename && source === selected) source = name;
    if (remove && source === selected) source = "";
    if (!remove && !rename) source = name;
    selected = remove ? "" : name;
    notice = (remove ? "Deleted " : rename ? "Renamed to " : "Saved ") + name + ". The active plan is unchanged.";
    saved();
  }

  function share(confirm = false) {
    const item = entry();
    const hidden = delivery === Lifeline.ucs;
    const peers = otherPlayers().filter(name => !hidden || sim.ucsReady(name));
    const blocked = hidden && (!sim.ucsReady(presetOwner) || !peers.length);
    if (!peers.includes(recipient)) recipient = peers[0];
    const tell = delivery === "Tells";
    const destination = tell ? "a tell to " + recipient : hidden ? delivery + " · " + sim.ucsAudience : delivery;
    const fields = confirm ? `<p>From ${presetOwner} via ${destination}. ${tell ? "Only this healer receives a copy." : "Everyone listening can see this preset."}</p>`
      : `<div class="setup-pair">${choice("via", "Share via", Lifeline.routes, delivery)}
        ${tell ? choice("recipient", "Recipient", peers, recipient) : "<p>Everyone listening can see the preset.</p>"}</div>`;
    frame(confirm ? "Confirm delivery" : "Share preset",
      heading(escapeText(item.name), "Simulation only. No messages leave this browser.") + fields + timingReview(item.plan) +
      `<p>Includes the name, spell, targets, team, timing and call channel. Each healer reviews a copy. Personal notes, local channel numbers and hotkeys stay private.</p>`,
      draftSummary(item, "Shared settings"), setupButton(confirm ? "share" : "library", "Back")
      + setupButton(confirm ? "send" : "confirm", confirm ? "Send preset" : "Review delivery", "send", "primary",
        blocked || !peers.length || sim.member(presetOwner).status === "Offline"));
    if (blocked) error("In Sync, enable mock UCS for " + presetOwner + " and another online healer.");
    else if (sim.member(presetOwner).status === "Offline" || !peers.length) error("Both healers must be available to share.");
    scope.onchange = ({target: field}) => {
      if (field.name === "via") { delivery = field.value; share(); }
      if (field.name === "recipient") recipient = field.value;
    };
  }
  function send() {
    const peers = library.send(presetOwner, selected, delivery, recipient);
    if (!peers.length) return error("Choose another recipient or channel.");
    const body = heading("Sent for review", "Choose a healer below to open the simulated delivery. Their active plan and saved presets are untouched.")
      + `<div class="library-tools">${peers.map(peer => setupButton("receive:" + peer, "Review as " + peer, "users")).join("")}</div>`;
    frame("Shared via " + delivery, body, draftSummary(entry(), "Shared settings"), setupButton("library", "Done"));
  }
  function receive(peer) {
    if (peer && peer !== presetOwner) {
      presetOwner = peer;
      selected = source = "";
    }
    offer = library.inbox.get(presetOwner);
    if (!offer) return saved();
    const body = heading(escapeText(offer.name), "From " + offer.sender + " via " + offer.via + ". Review the settings before adding a new copy to " + presetOwner + "’s library.")
      + timingReview(offer.plan)
      + `<label>Save copy as<input name="presetName" value="${escapeText(offer.name)}" maxlength="32"></label>
      ${offer.plan.channelName ? localNumber() + "<p>Use /list to find your own number for this channel.</p>" : ""}
      <p>Saving does not activate the plan, write a hotbutton or request a cast.</p>`;
    frame("Review as " + presetOwner, body, draftSummary(offer, "Incoming preset"),
      setupButton("decline", "Decline") + setupButton("import", "Save a copy", "save", "primary"));
  }
  function handle(key, value) {
    const {order, plan} = draft;
    const index = Number(value);
    switch (key) {
      case "cancel": return modal.close();
      case "library": return saved();
      case "select": selected = list()[index].name; return saved();
      case "load": load(entry()); notice = "Loaded " + source + " for editing. Apply after reviewing."; break;
      case "resume": break;
      case "save":
      case "update": if (check()) manage(key); return;
      case "rename":
      case "delete": return manage(key);
      case "commit": return commit();
      case "share": return share();
      case "confirm": return share(true);
      case "send": return send();
      case "receive": return receive(value);
      case "decline": library.inbox.delete(presetOwner); notice = "Offer dismissed."; return saved();
      case "import": {
        const name = scope.elements.presetName.value.trim();
        const message = library.receive(presetOwner, offer, name, Number(scope.elements.channelNumber?.value));
        if (message) return error(message);
        selected = name;
        notice = name + " saved for " + presetOwner + ". Load it to make changes.";
        return saved();
      }
      case "step": if (index !== 3 || check()) step = index; else return; break;
      case "back": step--; break;
      case "next":
        if (validate()?.[0] <= step && !check()) return;
        step++; break;
      case "method":
        if (!!index !== !!Lifeline.styles[plan.style].direct) chooseStyle(index ? "tank" : "cch");
        break;
      case "style": chooseStyle(value); break;
      case "up":
      case "down": {
        const to = index + (key === "up" ? -1 : 1);
        move(order, index, to);
        draw();
        const direction = to === 0 ? "down" : to === order.length - 1 ? "up" : key;
        scope.querySelector(`[data-setup="${direction}:${to}"]`).focus();
        return;
      }
      case "x":
      case "add": {
        const gaps = plan.gaps.split(",");
        if (key === "x") { order.splice(index, 1); gaps.splice(index, 1); }
        else { order.push(value); gaps.push(plan.interval); }
        plan.gaps = gaps.map(gap => String(gap).trim()).join(", ");
        break;
      }
      case "apply":
        if (!check()) return;
        if (!sim.applyDraft(edited())) return error("Stop the rotation before applying this draft.");
        return finishEdit();
    }
    draw();
    if (["style", "method", "step"].includes(key)) scope.querySelector(`[data-setup="${key}:${value}"]`)?.focus({preventScroll: true});
  }
  if (openLibrary) saved(); else draw();
}

function move(list, from, to) {
  list.splice(to, 0, list.splice(from, 1)[0]);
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
      : `<p>${sim.style.direct ? "On demand · " + sim.target : (role === "Tank" ? "In the rotation for " : "Reserve for ") + sim.plan.target}</p>`;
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

function effectivePreview(item) {
  if (!sim.live?.applied.has(item.owner)) return codePreview(item);
  const live = sim.draft(item.owner, item.type, item.slot, undefined, undefined, item.owner);
  return codePreview(live) + "<p>Live target and delay apply on press. Saved labels and plain socials stay unchanged.</p>";
}

function reviewButton() {
  const review = { item: draft(), slot: sim.free(owner) };
  show("Review hotbutton", `<div class="line">${who(sim.member(owner))}<b>${review.item.label}</b></div>
    ${effectivePreview(review.item)}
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
    <h3>Live raid changes</h3>
    <p>Share hotkeys via Hidden UCS and accept as a healer to follow Liora. Open Live to review a tank swap or new delay. In Raid, try another member or simulate coordinator downtime. Permissions controls who can help. Every cast still needs a press.</p>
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
    case "ucs": return mockUcsSettings();
    case "live": return liveControls(value);
    case "quick": return liveControls(value, sim.live?.actor, true);
    case "distribution":
      modal.close();
      compact = false;
      tab = "sync";
      route = Lifeline.ucs;
      break;
    case "distribute":
      if (route === Lifeline.ucs) return reviewHiddenDistribution();
      sim.distribute(route);
      break;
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
  if (target.id === "operator") sim.selectOperator(target.value);
  if (target.id === "quick-target" && sim.live) sim.live.selectedTarget = target.value;
  if (target.id === "ucs-enabled") {
    sim.setUcsChannel(sim.ucsMode, sim.ucsName, target.checked);
    sim.log("Hidden UCS · " + sim.ucsStatus + ". No plans sent.");
  }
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
if (["#setup", "#presets"].includes(location.hash)) settings(location.hash === "#presets");
setInterval(() => {
  if (sim.fallbackReason !== displayedFallback) render();
  if (!sim.clocks.some(clock => clock.mode === "running")) {
    if (displayedNotice) drawNotice();
    return;
  }
  if (sim.tick()) render();
  else drawTime();
}, 50);
