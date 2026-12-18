# Lifeline

Lifeline coordinates healing in Hailstone’s **Modern** UI. The add-on accepts one cast request per explicit button or action command. It has no automatic casting, polling for low HP, retries, queued spells or delayed casts. Starting a timer, receiving a call, saving a social and picking up a button never invoke a spell.

**Lifeline 0.7.0** · [Quick player FAQ](FAQ.md) · [Visual guide to calls, cover and all six chain styles (PDF)](https://github.com/fryguy503/hailstone-lifeline/releases/download/v0.7.0/Lifeline-0.7.0-Visual-Guide.pdf)

Update the whole team together, including the backup. Only the first healer presses **Start**. Once everyone answers **Ready**, a timed chain can open with **Start & Cast** or use **Start chain** followed by **Cast heal**. Shared **Cover** now needs the backup’s acceptance before the turn changes.

## Install Lifeline

1. In Hailstone **0.7.3-beta or later**, open **Add-ons** on the login screen. Paste `https://github.com/fryguy503/hailstone-lifeline`, review the signed Lifeline package and choose **Install**. The same [Lua package](https://github.com/fryguy503/hailstone-lifeline/releases/latest) serves Windows, Linux and macOS. You can skip Sentinel if offered.
2. Use the Modern interface. After entering a zone, type `/lua run lifeline`. The first run opens **Setup**. On later logins, Lifeline remembers whether you left the window open or closed for this character and server. Use `/lifeline` to toggle the window, `/lifeline compact` or `/lifeline full` to show a specific view and `/lifeline stop` to stop following locally. `/lua stop lifeline` unloads the script.
3. Follow the four steps in **Setup**. **Save plan** writes one active plan per world and character under `scripts/config/lifeline/` and resets its timer. The compact checkbox determines the saved opening view.

Use the add-on manager so Hailstone chooses the right script folder for your version. The server must allow player scripts, Lifeline’s capabilities and the individual commands. Lifeline has a Modern UI window only. The Gamepad pack has no Lifeline window.

A raid can use [Hidden UCS](#hidden-ucs) for coordination and keep readable handoffs in raid chat. [Live controls](#live-raid-controls) let the coordinator, delegates or raid adjust tanks and delays. This requires a Hailstone build with [per-add-on channels](https://github.com/projecthailstone/hailstone-client/pull/472) and working UCS. Regular chat sharing is still available on older clients.

## Set up a heal

1. **Style** — Choose **Take turns** for a Complete Heal chain (CCH) or manual calls. Choose **On demand** to heal a tank, group or selected player whenever you press. Each option explains the effect.
2. **Team & spell** — For timed or on-demand heals, choose a beneficial spell from **Memorized spells** or type its exact name. For a tank heal, enter the tank or select a player and choose **Use my target**. For a rotation, enter names in order or add raid members from **Add +**. Pick a healer to move up, move down or remove. Keep the backup outside the order. **Calls only** leaves casting to your own spell key. For on-demand heals, **Share with** is optional and only lists hotkey recipients.
3. **Timing & calls** — A gap is the wait between two turns. A round ends when the first healer comes up again. The preview shows each offset from the first turn. For a [shared rotation](#start-a-shared-rotation), enable **Follow matching calls** on each client and choose a common call channel. Every cast still takes a press.
4. **Review** — Check your own turn, target, spell and handoff. **Save plan** activates the draft and resets the timer. To keep a reusable copy, enter a name and choose **Save preset**. You can do either or both. A saved preset by itself leaves the active plan and timer alone.

For two clerics and a backup druid, try **Take turns → Even spacing**. A 10-second cast with 2.5 seconds of recovery and zero recast takes 12.5 seconds to reuse. At the default three-second gap, a cleric’s next turn comes after only six seconds. A 6.5-second gap gives each cleric 13 seconds. Check your own timing and allow for delay. See [all six chain styles](#chain-presets).

## Start a shared rotation

Use Lifeline **0.7.0** on every healer. Save or accept the same tank, turn order, backup, chain style and timing. Each healer can use their own memorized spell. Everyone enables **Follow matching calls** and selects the same **Call channel** under **Setup → Timing & calls**. Use Group, Raid, a joined channel or Hidden UCS. **Share via** controls plan delivery separately.

1. **First healer** — Press **Start** to open a 60-second ready check. You count as ready, even if someone else distributed the plan. With **Two lanes**, each lane has its own opener. Only the selected lane checks in the backup.
2. **Other healers and backup** — Check the tank, gem and your availability. Each of you presses **Ready** or **Not ready**. Replies go by tell to the opener for visible channels, or over the same Hidden UCS channel for a hidden check. Change your answer while the check is open, or press **Reset** to withdraw. **Sync → Mark ready** reports hotkey setup separately.
3. **First healer** — Check the count in compact view or individual replies in **Full → Chain**. A missing or negative answer holds the start. **Recheck** asks everyone again. After expiry or a plan, tank or timing change, use **Start** for a new check.

### Do I press Start chain and then Cast heal?

Once the team is ready, the opener chooses one path.

| Opening | What the first healer presses | When the next healer takes over |
| --- | --- | --- |
| Timed, cast immediately | **Start & Cast** | One press requests the first heal and sends the handoff. The second healer’s countdown starts on that call. |
| Timed, prepare first | **Start chain**, then **Cast heal** when ready | Only the opening countdown starts at first. **Cast heal** requests the spell and sends the handoff. |
| Calls only | **Start chain**, your normal spell key, then **Call next** | **Call next** passes the turn. Lifeline has no spell or timer in this style. |

Other healers see **Listening** before the check and **Waiting for call** after a separate start. They follow the first handoff without pressing Start. The backup tracks the turn on **Standby** without a countdown or missed-turn warnings.

### Cover one turn

1. A healer in the rotation presses **Cover** for the **current** slot. The backup sees **COVER REQUEST** with the scheduled healer and tank. The scheduled healer keeps the turn until the backup accepts.
2. The backup has **10 seconds** to press **Accept cover** or **Decline**. The requester, opener or scheduled healer can cancel. A decline, cancellation or timeout leaves the turn in place. Request cover again if needed. A handoff clears the pending request.
3. After accepting, the backup waits for **COVER NOW**, checks the tank and presses **Cast heal**. A timed replacement gets the full interval, even after a miss. In **Calls only**, use your normal spell key and **Call next**. The usual successor comes next and the backup returns to **Standby**.

**SOS** asks for extra healing without moving the turn. **Local cover** changes only your display. With **Silent**, **Tell next** or following off, coordinate manually. These setups have no team ready check. **Tell next** cues only the named successor. In **Two lanes**, Cover is available only in the lane assigned to the backup.

### Availability and missed calls

- **Availability** — During a shared run, set your own status to **Ready**, **OOM**, **Break** or **Offline**. Your lane sees the change. An unavailable healer’s turn pauses until they return to Ready, skip or get coverage. An unavailable backup cannot accept cover. Availability during a run is separate from the pre-pull check.
- **Missing call** — The sender can use **Resend call** to repeat their latest start or handoff while it’s still current. This never casts again or restarts a running countdown. A player who answered Ready and missed the start can join on a matching handoff or the opener’s first-slot Cover request while the check is open. A later matching call can catch up a follower who is less than one round behind.
- **Plan mismatch** — Compare versions, call channels, tanks, order, backup, style and timing. Save or accept the corrected plan and repeat the check. If the group loses track, agree on the current healer before correcting a display or restarting together.
- **Next pull** — The opener presses **Reset**, then **Start**. Teammates still following simply answer again. Anyone who paused, zoned or used `/lifeline stop` should press **Reset** locally before the next check.

Shared handoffs include a short code for the pull and turn. Lifeline checks the sender, channel, plan and turn to ignore repeated or stale handoffs. Chat and UCS delivery are best effort. A call reports the player’s action and cannot confirm that a heal landed.

## Save, change and share presets

**My presets** holds up to 24 saved setups per character and server in a separate `presets-<tag>.lua` file. Existing 0.3.0 active plans still load. A preset keeps your team, spell, timing, channel, local display choices and private assignment notes. Pick a unique name of up to 32 characters. Start with a letter or digit. Use English letters, digits, spaces, periods, underscores, apostrophes or hyphens.

- **Edit** — Open **Setup → My presets**, pick a name and choose **Edit preset**. Use any step to make changes. In **Review**, choose **Update preset → Confirm update** or enter another name and choose **Save a copy**. Activate it separately with **Save plan**. You can also rename or delete a saved entry from **My presets**.
- **Send** — Both players need Lifeline 0.4.0 or later. Choose **Share preset** from the library or open **Sync → Presets**. Choose one player by tell, your group, your raid, a joined channel or **Hidden UCS**. Check the preview, then choose **Review share → Confirm send**. Keep Sync open for joined channels. The recipient can be outside the named team.
- **Receive** — Open **Sync → Inbox**. For tells, joined channels or Hidden UCS from outside your raid, set the sender's exact character name first. Inspect the sender and the proposed settings. Edit **Save as** if the name is taken and choose **Save copy**, or choose **Dismiss**. Saving a copy never overwrites a preset, changes the active plan, sends a reply, places hotbuttons or casts.

Everyone on a broadcast channel can read the preset name, participants, targets, spell, timing and call channel. Use a tell for one player. Private assignment notes, display and follow settings, alerts, commands, key bindings and slots stay local. A copy is independent. Send a fresh copy for later changes.

Use **Sync → Distribute** when each assigned healer needs to review their personal hotkeys for the active plan and report setup readiness. Use the same Lifeline version on every client for a shared rotation.

## Server rules

| Hailstone setting | What works |
| --- | --- |
| `[socials] mode = off` with Lifeline scripts and commands allowed | The Modern display, sync and Lifeline hotbuttons can work. Each saved button contains one plain command with empty Lua press and face fields. |
| `[scripts] player = off` for this player-installed script | Lifeline cannot start. Its display, chat sync and `/lifeline` buttons need the running script. If the server allows ordinary socials, use the offline planner to prepare manual plain socials instead. |
| Player scripts allowed with limited capabilities or commands | The full add-on needs `read,commands,target,actions,chat,events,ui`, the Me, Spawn and Target TLOs and permission for the chosen commands. Missing permissions can prevent the script or individual features from working. |

Check the server rules in Hailstone’s add-on UI. See [Hailstone’s script and social controls](https://github.com/projecthailstone/hailstone-client/blob/f0ece3a0e6f566929a8459edd2d244167562ef63/docs/plugins.md). Ask the server owner which features are permitted. A plain button that calls `/lifeline` still depends on the script.

**Manual option without Lua** — Open the [plain social planner](index.html#plain) in a browser. Choose a healer, enter the actual character names and spell gem, and confirm the local channel number against `/list`. Select the lines and copy them into an empty **Commands** social, then place it manually. Verify your target and gem before each press. This version cannot check turns, switch targets, verify spell readiness or sync in game. A chat handoff may go out even if the spell fails. Distribute edits manually.

## Optional Sentinel notifications

Lifeline works by itself. To add alerts, install or update [Sentinel](https://github.com/fryguy503/hailstone-sentinel/releases/latest) to 1.0.4 or later through **Add-ons**. Hailstone chooses the Sentinel plugin for your platform. Use the normal plugin approval controls. The server must allow both add-ons, the local `/sentinel` command and the optional `Plugin` and `SentinelNotify` lookups.

1. Load Sentinel with `/plugin sentinel` and start Lifeline with `/lua run lifeline`. Either can load first.
2. Open **Alerts** or type `/lifeline alerts`. Check **Use Sentinel when available**, choose **Banner**, **Banner + chime** or **Banner + voice**, and select the cues you want. Enable **Ready checks & cover replies** separately for team coordination alerts.
3. Choose **Save alerts**, then **Preview alert** when connected. Preferences default off and are saved separately for this character and world. A shared plan cannot change them. To stop the integration, clear the checkbox and save.

| Cue | What triggers it |
| --- | --- |
| Your turn | Starting a countdown on your turn or advancing to you during a rotation. |
| Due and missed turns | A warning in the final second of your timed slot if it lasts more than a second. A missed turn identifies the healer when the countdown reaches zero. |
| Ready checks & cover replies | A check for you, **Not ready** for the opener, a cover request for the backup or a confirmed replacement for the other healers. Requires Sentinel 1.0.4 or later. |
| Backup and SOS | Your turn after accepting cover, or a matching emergency call from your rotation while following calls. |
| Hotkey sync | A validated incoming offer, or the last outstanding healer confirming hotkey setup to the coordinator. |

Lifeline checks the loaded plugin and `SentinelNotify.Status` before each cue. Only `v1:ready` allows a local `/sentinel notify lifeline` request. The command uses a fixed event, output style and validated character name or dash. It cannot carry a spell, a chat destination or another command. Sentinel shows a two-second banner and records the alert in its history. **Quiet mode** mutes the optional sound or speech. **Master Pause** suppresses alerts. Unloading, zoning, death or lost permissions stop notifications. New cues resume automatically when available. Stale cues never replay. Duplicate events within a second are dropped, with four alerts per second at most. The connection indicator refreshes while the tab is open. The integration never loads plugins, changes Sentinel rules or initiates casts.

**Older Sentinel versions** — Sentinel 1.0.3 supports the original notification categories. The [Sentinel 1.0.2 chat rules](extras/sentinel-1.0.2.json) cover older handoff formats and requests for extra heals. They cannot check a local plan, see the countdown or track 0.7.0 ready checks and cover replies. Shared handoffs now carry a pull and turn code, so use the current service for these alerts. Disable old text rules in Sentinel to prevent duplicates.

## Share hotkeys

1. **Coordinator** — In **Setup**, choose a chain preset or direct style, enter the healers and save the plan. For a direct style, **Share with** lists recipients without imposing turns. The coordinator need not be in the rotation.
2. **Healers** — Start Lifeline and open `/lifeline sync`. The **Inbox** listens to raid members and group chat by default. For tells, a joined channel or Hidden UCS outside a raid, set the coordinator’s exact character name first. This restricts all proposals to that name. A recipient needs no existing plan.
3. **Coordinator** — Choose **Sync → Distribute**. Review names, lanes, targets, offsets and next calls. Choose **Share via**, then **Distribute hotkeys → Confirm send**. Tells send a copy to each assigned player and backup except yourself. Group, raid, joined channels and Hidden UCS broadcast the plan to everyone listening. Only named recipients get an offer. Keep Sync open for a joined-channel send. Use **Stop sharing** to cancel remaining messages.
4. **Healers** — Inspect the sender, assignment and generated lines. **My spell** can replace the suggested spell with a local memorized one. Check its timing and target type. Choose whether to follow matching calls, then **Accept plan** or **Decline**. Both send a reply via Hidden UCS for a hidden offer or by tell for a visible one. Acceptance replaces the local active plan, preserves group and other notes, opens the full view and resets the timer. It never writes a social or presses a key.
5. **Healers** — Use the display, or open **My set → Review hotkey set**. **Confirm set** rechecks all reviewed slots, reuses exact safe matches and writes missing buttons to empty slots. Pick up and place each button manually. If a write fails halfway, review again to reuse successful writes. **Mark ready** explicitly tells the coordinator you’re set.
6. **Coordinator** — Check **Pending**, **Accepted**, **Ready** and **Declined**. A hotkey plan change shows **Needs update**. Redistribute to request new reviews. An unchanged resend retains existing replies. Switching between Hidden UCS and ordinary chat starts a new review for all healers. Old replies cannot update a new revision. A readiness reply is the healer’s report, with no inspection of their hotbar or spell state.

### Channels and delivery

**Share via** and **Setup → Timing & calls → Call channel** are independent. For example, send plans by tell, join `/join HealTeam` manually on each client and choose `@HealTeam` for handoffs. `/list` shows local numbers. A healer with `/2` and one with `/5` can use the same named channel. Calls can also use Raid, Group, Tell next, Silent or, for rotations, Hidden UCS. A call relay needs a non-silent destination. Regular chat offers use tells for replies. For Hidden UCS, Hailstone manages membership and carries the replies on the same shared channel.

The Modern window reads joined channel names from the chat filters. A joined-channel share verifies its name and number before every part. For a regular call, the window refreshes the name-to-number mapping about every 150 ms. A missing mapping or one older than 300 ms blocks the press before casting. After reordering channels, verify `/list` and let the display refresh. Channel names use ASCII letters, digits, hyphens and underscores.

The chat format `[LL SY1]` carries validated plan fields, a revision and a checksum. It sends the full roster, designated targets, timing, spell and call destination. It omits personal notes, slot numbers, key bindings, commands and Lua. The receiving client builds all actions locally. Large proposals are split into bounded messages, paced at least 1.25 seconds apart. Partial messages expire after 30 seconds and complete offers after three minutes. Zoning stops queued distribution and clears unaccepted offers. Use a common language. Chat filters, server limits and dropped messages can require a resend. The checksum detects damage and provides no authentication. Verify the sender before accepting. The active plan persists per world and character. Inbox, sender restriction and response tracking last for this script session.

### Live raid controls

For a typical raid, leave **Sync → UCS channel** on **Auto raid** and **Setup → Timing & calls** on **Raid**. Each client joins one quiet channel based on the raid leader. Healers see assignments, replies and control updates in Lifeline. Everyone in the raid can still read a handoff like `Healing Thorne - Aldren next in 2.5s [A1B2C3D4-0]` in `/rsay`. To use a visible UCS channel, join a separate room such as `/join HealTeam`, then choose `@HealTeam` in Setup. The quiet channel stays separate.

1. **Start a session.** The player who distributes a rotation through **Sync → Distribute → Hidden UCS** becomes its coordinator. This can be someone other than the raid leader. Recipients check the sender, review their hotbuttons and decide whether to **Follow live changes** when accepting. An unassigned raid member can open **Live! → Join as observer** to help without replacing their own plan.
2. **Choose permissions.** Open **Live → Permissions**. The default is **Coordinator only**. Pick **Named delegates** for up to three other raid members or **Any raid member** for open control. Allow tank and delay changes independently. Only the coordinator can change permissions. A delegate or observer must be in the raid and participating in this session.
3. **Change tanks.** Open the separate **Live** button at the top of the compact or full display. Choose **Tank**, select a living raid member in your zone or use your current target. Alternating chains let you replace either tank. Review the old and new names, then confirm. No one targets or casts until their next press.
4. **Adjust timing.** In **Live → Delay**, enter a first gap of 0.5 to 60 seconds in tenths. Review the new cycle before confirming. Every gap moves by the same amount, including staggered gaps, and each must stay in range. A change overrides the computed no-downtime timing. The current turn keeps its countdown and the next handoff uses the new gap. Call relays have no delay.

**In compact view**, a separate row below the healing buttons shows only the changes you can make in the connected session. Target a different living raid member in your zone and press **Swap to target**. For alternating tanks, pick **First tank** or **Second tank**. Check both names and press **Confirm swap**. Lifeline checks your target again before sending. To change timing, press **Delay**, type a gap or use the 0.1-second buttons, then check the cycle and press **Apply delay**. The timer and heal buttons stay visible throughout the review.

On a raid or visible UCS route, the confirmation screen offers a readable announcement. Clear the checkbox to tell only Lifeline participants. The sender checks the visible destination again and submits the quiet change first. Received updates never send a second announcement. Matching handoffs can arrive on both routes and advance the display once. Each cast still needs a press.

**Coordinator downtime** is optional. Check **Allow any raid member during coordinator downtime** to temporarily let participants make the enabled changes. Confirmed death or a positive link-dead flag can enable access immediately. The coordinator sends quiet check-ins every five seconds while this option is on. Three missed intervals allow takeover during zoning or a disconnect. This is a contact timeout, so a stalled connection can look the same. Being in a different zone with working UCS does not trigger takeover. A player who loses their own UCS connection cannot make changes and gets a fresh grace period on reconnect.

When the coordinator returns to the same session, normal permissions resume. After a long absence the returning client asks the latest editor for missed changes. Check **Recent changes** and use **Refresh** to reconcile differences. UCS delivery is best effort. If the original client restarted, the raid leader changed or clients disagree, review and distribute a fresh plan.

**Leave live** returns you to your saved targets and timing. A changed rotation stops so you can check it before restarting. When the coordinator leaves, Lifeline sends an end notice if UCS is available. Live adjustments keep your personal spell, saved setup, presets, and existing Lifeline command buttons. A placed button can still show the original tank name. Check the live target before pressing it. Plain socials created without Lifeline do not follow changes.

### Hidden UCS

Hidden UCS uses ordinary Universal Chat Service channels to reach players on separate computers, including players in other zones on the same server. Each player needs Lifeline 0.7.0 for shared rotations and a Hailstone build with per-add-on UCS channels.

**Server owners** — No additional configuration is needed. The server must provide working UCS channels. Normal permissions for player scripts, add-ons, chat, events and channel commands apply.

**Players**

1. Open `/lifeline sync` and check the audience and status. New characters on a compatible client start with **Auto raid** enabled. Join a raid and wait for **ready**. Older saved choices, including opting out, are preserved. For a previous shared-channel setup, open **UCS channel**, choose **Auto raid** and press **Save & join** on each client.
2. Outside a raid, enter the sender’s character name in **Sync → Inbox** and choose **Set coordinator**. Inside a raid this is optional. A set name restricts offers to that player.
3. The coordinator chooses **Hidden UCS** under **Sync → Distribute → Share via** or **Sync → Presets → Send via**, checks the preview and confirms. Recipients review and accept or dismiss each offer. Accept, decline and readiness replies to a hidden hotkey offer go over UCS. Presets never send replies.
4. To keep group or raid calls readable, leave **Setup → Timing & calls → Call channel** on Group or Raid. For handoffs without a chat line, choose **Hidden UCS** here too and share that plan. Each healer checks **Follow matching calls**. The first healer [opens the ready check](#start-a-shared-rotation). Only a player press can heal, skip, relay or request help.

#### Choose the audience in Sync → UCS channel

| Choice | How it works |
| --- | --- |
| **Auto raid** | Each client derives the same channel name from the raid leader. Lifeline listens only to current raid members. A leadership change moves the team to the new leader’s channel. Leaving the raid ends the subscription. Without a leader, Lifeline waits. No invite or character names go to visible chat. |
| **Named** | Enter the same name on each client. Use 1–24 English letters or digits starting with a letter. **Generate raid channel** suggests a fresh name for your team. Share it yourself and choose **Save & join**. **Auto join & leave quietly** starts checked. |
| **Joined only** | Choose **Named**, uncheck **Auto join & leave quietly**, and choose **Save & listen**. Manually join the UCS channel first. Hailstone leaves membership under your control. |

**Upgrading** — Existing opt-outs stay off. Previous shared-channel selections appear under **Named** as `HSAddons` or the specific name recorded in your settings. Other add-ons and teams may listen there. Use **Auto raid** to switch to your raid’s channel. If your Hailstone build lacks per-add-on channel selection, update it before using Hidden UCS.

**Save only** stores the selection with Hidden UCS off. Clear the **Hidden UCS** checkbox at any time to stop listening. Settings apply per character and server profile. Receiving plans never changes membership. Automatic membership uses a normal UCS slot. Hailstone manages it while needed and may keep a channel that the player or another add-on still uses.

When changing channels or raid leaders, check the new audience before sharing again. Old UCS offers, pending sends and readiness replies are cleared. Hidden rotations stop. Review and replace old hidden-call hotbuttons after upgrading or changing channels, then restart the rotation. Regular group or raid hotbuttons can stay in place.

**Privacy** — Hidden means omitted from normal Hailstone chat. Even a generated name or a leader-based name can be guessed. The server and anyone listening can read the roster, spells, targets and replies. A hotkey offer appears only for listed players who trust the sender. A shared preset can reach any trusted listener. Use tells to send to a single person. For restricted access, have the server enforce password or invitation rules and choose **Joined only**. If your UCS server supports password-protected channels, the manual command is `/join TeamName:password` with both values replaced. Enter only the channel name in Lifeline. Never put a password in a preset or chat message.

**Channel status** — **Not joined** means you still need to join manually. **No raid** means no leader is available. If a channel or API changes, review the selection and save again. Lifeline never switches to another audience on a failed join.

**If it fails** — Check the status in Sync. Update an unsupported client, check chat and channel command permissions for **disabled**, free a UCS channel slot for **full**, or wait for a connection if **joining** or **offline**. Turn Hidden UCS off and on after a failed join. To stop using it, choose a different call channel and clear the checkbox. A failed send never redirects to visible chat. If a hidden call channel is unavailable, Lifeline blocks the press before targeting. If the cast was already requested and the handoff failed, notify the next healer. Once the channel is available, use **Resend call** if it’s still shown. This repeats only the message.

### Optional filter for ordinary chat sharing

For a team on the same UCS service, each player can join a dedicated channel such as `/join HealTeam`. Select that joined channel in **Sync** for data and keep **Setup → Timing & calls** on Group or Raid for the calls people need to see. Outside a raid, set the coordinator in **Sync → Inbox** first.

On Hailstone 0.7.4-beta and later, each player can use `/filter name add *[LL SY1]` to hide matching sync lines in the chat window. If custom filters are disabled, `/filter name on` enables the whole list. Undo the new entry with `/filter name remove *[LL SY1]`. The filter matches across channels and characters sharing those settings. Add-ons still receive the messages, and chat logs can retain them. Anyone joined can read the traffic. This filter does not hide ordinary calls such as `Healing Thorne - Aldren next in 3.0s [A1B2C3D4-0]`.

## Chain presets

| Setup → Take turns | Preset | How it works |
| --- | --- | --- |
| **Even spacing** | Even CCH | Use one gap after every turn. Starts at three seconds. |
| **No downtime** | No downtime CCH | Divide one estimated reuse cycle among the scheduled healers. A healer on break still counts. The backup stays outside the calculation. |
| **Custom gaps** | Staggered CCH | Enter one wait after each healer, including the last. **Fill example** alternates 2.5 and 3.5 seconds with a three-second final gap for an odd count. |
| **Two lanes** | Paired CCH | Use at least four healers on one tank. Odd and even slots form independent lanes, initially five seconds between calls in each lane. Start each lane separately. The backup follows the selected lane. |
| **Alternate tanks** | Alternating tanks | Use two different tanks and an even number of healers. Odd slots heal the first tank and even slots heal the second. The gap starts at three seconds. A backup inherits the covered target. |
| **Calls only** | Call relay | Use your normal spell key, then **Call next**. Lifeline handles only the handoff. |

**No downtime example** — Five healers, a 10-second cast, 2.5 seconds of recovery, zero recast and zero buffer give a 12.5-second cycle. Offsets are 0, 2.5, 5, 7.5 and 10 seconds. The next lead cue is at 12.5 seconds. Lifeline adds the cast time, the longer of recovery and recast, and one buffer per cycle. It rounds absolute boundaries up to milliseconds so uneven divisions still finish on the cycle boundary. **Read gem** loads the raw record times for your exact memorized spell. Check effective values, latency and each healer’s readiness. The example is a planning assumption. Actual player presses and chat delay affect the handoffs. Expiry only changes the display. A break or miss never silently removes a slot.

## Healing styles

| Style | What one press does |
| --- | --- |
| Timed CCH | Target the named tank, request the memorized spell, and call the next healer at a fixed interval. |
| Staggered CCH | Use the same handoff with a separate gap after each healer. Enter one gap per slot, including wraparound. Leave gaps blank for uniform spacing. |
| Call relay | Call the next healer manually with no spell or countdown. Use your usual independent spell key. |
| Fast tank | Target the tank and request your selected direct heal. |
| Group heal | Request a group spell without changing targets. The spell must report Group v1 or Group v2. |
| Spot heal, HoT, Cure | Request the selected heal, heal over time or cure on the current player target. |

**Example rotation.** Set the tank to Thorne, use `Liora, Aldren, Nysera, Caelis, Mira` in that order and assign Brom as backup. Enter 3 seconds for a 15-second cycle with offsets of 0, 3, 6, 9 and 12 seconds. For a staggered example, enter `2.5, 3, 3.5, 3, 3`. These are examples of spacing between cast requests. Set your own spacing for cast time, recovery and conditions.

- Each timed handoff starts the next interval. The display holds at zero. The current healer can press **Cast late** or **Skip**, or a healer can request [cover](#cover-one-turn). Only the active character can request a chain cast.
- **Called** marks another healer’s turn locally without sending chat. Click a rotation number to select that healer locally. **Pause** freezes timing and following. **Reset** returns to the first slot and clears your check. On shared rotations, the [ready check](#start-a-shared-rotation) also applies to heal and skip hotbuttons.
- The **Assignments** view includes the tank rotation and backup, free-text group assignments, other duties and recent activity. Mana readings are advisory. A missing reading displays as unknown.

## One-press controls and hotkeys

Use **Cast heal** on the full or compact display. For a physical key, open **Hotbuttons** on the casting character, select the heal, skip or emergency action and inspect the preview. Choose **Review empty slot**, then **Confirm save**. Use **Pick up social** and put the button into a free hotbar slot yourself. Use that slot’s existing key binding. No key bindings are overwritten. Repeat for additional actions.

The saved social contains one plan-specific `/lifeline` command. Keep the script running. Each press checks the active plan and character, and a chain heal or skip also checks your turn. Changed action settings require a fresh review. The script rechecks the exact memorized spell and readiness, resolves a named tank by exact PC name and confirms the result before requesting a cast. If targeting fails, retry manually. A chat line describes intent. The host does not report successful healing through `mq.cmd`. Other scripts can invoke registered slash commands, so keep Lifeline commands out of automation.

## Offline preview and verification

The browser rehearsal uses a single local clock per lane. Use the Modern add-on for the multiplayer ready check, confirmed cover, shared availability and **Resend call**.

Download and extract the [source archive](https://github.com/fryguy503/hailstone-lifeline/archive/refs/heads/main.zip), then open `index.html` locally in a browser. Open [Setup](index.html#setup) to try the four steps. Each simulated player has a separate preset library in browser storage when available. Shared copies stay in this rehearsal and pending invitations clear on reload. Use the bell for Sentinel, **Sync** for hotkey sharing and **Hotbuttons → Plain social** for manual setup. The rehearsal models all players locally and uses example command text. Sentinel audio styles are visual examples in the browser. The native Lua version checks the active character and generates guarded socials. The web assets stay out of the add-on archive.

- Run each `tests/*_test.lua` file with Lua from this checkout. `lua tests/host_test.lua` covers the opener, backup, shared status and missed calls. `lua tests/control_test.lua` exercises multiple clients, stale messages, permissions and failover. `lua tests/raid_test.lua` checks the evidence used for roster, target and availability decisions. Tests use simulated host, script and UI APIs.
- To verify the fallback, build `tests/sentinel_kit_test.cpp` with Sentinel 1.0.2’s `src/engine.cpp`, C++20 and its `src` and `vendor` include paths. Pipe `extras/sentinel-1.0.2.json` to the executable. The companion Sentinel branch tests the notification service in its own SDK harness.
- Run `node --test tests/model.test.js` for the companion. `node tests/browser.cjs` needs Playwright and Chrome.
- On Windows, run `./tests/Preview.ps1 -ClientDir <Hailstone-runtime> -GameDir <game-assets> -Mode full` with PowerShell 7.4 or newer. Modes include `full`, `compact`, `compact-swap`, `compact-delay`, `tank`, `delay`, `permissions`, `hotkeys`, `setup`, `team`, `plan`, `presets`, `spot`, `continuous`, `sync`, `review` and `alerts`. The isolated Hailstone viewer runs the actual Lua view against a fixed synthetic state. Each run stages a temporary runtime and PNG under ignored `checks/`. Keep game imagery out of source control.
- Rebuild with `./Package.ps1 -ClientSource <hailstone-client-checkout>`. This reads Hailstone’s `tools/make_addon.py` from `upstream/main` and creates an unsigned package under `release/unsigned/`. Maintainers can pass `-Signer` and `-SigningKey` with the existing Hailstone signer and Lifeline key outside the checkout. This verifies both signatures and updates the [repository manifest](hailstone-addon.txt). Publish the signed `hailstone-addon.txt` and ZIP from `release/v0.7.0/` together. Attach `Lifeline-0.7.0-Visual-Guide.pdf` as a separate release asset. The repository manifest uses absolute download URLs.

The baseline implementation follows [Hailstone f0ece3a0](https://github.com/projecthailstone/hailstone-client/tree/f0ece3a0e6f566929a8459edd2d244167562ef63) and its [script API](https://github.com/projecthailstone/hailstone-client/blob/f0ece3a0e6f566929a8459edd2d244167562ef63/docs/scripting-reference.md), [plugin windows](https://github.com/projecthailstone/hailstone-client/blob/f0ece3a0e6f566929a8459edd2d244167562ef63/docs/plugins.md) and [social API](https://github.com/projecthailstone/hailstone-client/blob/f0ece3a0e6f566929a8459edd2d244167562ef63/docs/ui-api-reference.md). The manifest requests read, commands, target, actions, chat, events and UI access and the Me, Spawn and Target TLOs. Ordinary chat sync works without Hidden UCS. The optional Hidden UCS integration detects `hailstone.ucs_status`, `hailstone.ucs_subscribe`, `hailstone.ucs_send` and `hailstone.ucs_channel` at runtime and uses existing `events` and `chat` permissions.
