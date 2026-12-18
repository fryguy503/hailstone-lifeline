# Lifeline

Lifeline coordinates healing in Hailstone’s **Modern** UI. The add-on accepts one cast request per explicit button or action command. It has no automatic casting, polling for low HP, retries, queued spells or delayed casts. Starting a timer, receiving a call, saving a social and picking up a button never invoke a spell.

**Lifeline 0.8.1** · [Quick player FAQ](FAQ.md) · [Visual guide to communication, macros and all six chain styles (PDF)](https://github.com/fryguy503/hailstone-lifeline/releases/download/v0.8.1/Lifeline-0.8.1-Visual-Guide.pdf)

Use **Hidden UCS** for messages between clients and **Visible calls** for the handoffs players read in raid, group or a joined channel. [Test comms](#test-comms-before-the-pull) shows who heard whom. [Manual healers](#include-manual-healers) can keep their slots and use ordinary chat macros. Only the first Lifeline healer in each lane runs the ready check.

## Install Lifeline

1. In Hailstone **0.7.3-beta or later**, open **Add-ons** on the login screen. Paste `https://github.com/fryguy503/hailstone-lifeline`, review the signed Lifeline package and choose **Install**. The same [Lua package](https://github.com/fryguy503/hailstone-lifeline/releases/latest) serves Windows, Linux and macOS. You can skip Sentinel if offered.
2. Use the Modern interface. After entering a zone, type `/lua run lifeline`. The first run opens **Setup**. On later logins, Lifeline remembers whether you left the window open or closed for this character and server. Use `/lifeline` to toggle the window, `/lifeline compact` or `/lifeline full` to show a specific view and `/lifeline stop` to stop following locally. `/lua stop lifeline` unloads the script.
3. Follow the four steps in **Setup**. **Save plan** writes one active plan per world and character under `scripts/config/lifeline/` and resets its timer. The compact checkbox determines the saved opening view.

Use the add-on manager so Hailstone chooses the right script folder for your version. The server must allow player scripts, Lifeline’s capabilities and the individual commands. Lifeline has a Modern UI window only. The Gamepad pack has no Lifeline window.

### Upgrading from 0.7.0

Update every Lifeline player, including the backup. With no saved plan, setup starts with **Internal → Hidden UCS** and **Visible calls → Raid**. Existing plans and presets keep their previous routing. A saved Group or Raid plan still uses chat for ready checks until you change **Internal**. A saved Hidden UCS plan shows **Off** for visible calls.

To switch an existing team, connect each Lifeline player to the same [Hidden UCS room](#hidden-ucs), change **Setup → Timing & calls**, save the plan and distribute it again. Review and replace old Lifeline hotbuttons after a route or assignment change. Older clients cannot accept a plan that separates internal messages from visible calls.

Hidden UCS and [live raid controls](#live-raid-controls) need a Hailstone build with [per-add-on channels](https://github.com/projecthailstone/hailstone-client/pull/472) and working UCS. Teams without that support can still use **Internal → Use visible chat**.

## Set up a heal

1. **Style** — Choose **Take turns** for a Complete Heal chain (CCH) or manual calls. Choose **On demand** to heal a tank, group or selected player whenever you press. Each option explains the effect.
2. **Team & spell** — For timed or on-demand heals, choose a beneficial spell from **Memorized spells** or type its exact name. For a tank heal, enter the tank or select a player and choose **Use my target**. For a rotation, enter names in order or add raid members from **Add +**. Pick a healer to move up, move down or remove. Keep the backup outside the order. **Calls only** leaves casting to your own spell key. For on-demand heals, **Share with** is optional and only lists hotkey recipients.
3. **Timing & calls** — A gap is the wait between turns. A round ends when the first healer comes up again. The preview shows each offset from the first turn. Choose how [clients and players communicate](#choose-the-two-channels). For a shared rotation, match the channels, roster, tank, timing and manual flags on every Lifeline client.
4. **Review** — Check your own turn, target, spell and handoff. **Save plan** activates the draft and resets the timer. To keep a reusable copy, enter a name and choose **Save preset**. You can do either or both. A saved preset by itself leaves the active plan and timer alone.

For two clerics and a backup druid, try **Take turns → Even spacing**. A 10-second cast with 2.5 seconds of recovery and zero recast takes 12.5 seconds to reuse. At the default three-second gap, a cleric’s next turn comes after only six seconds. A 6.5-second gap gives each cleric 13 seconds. Check your own timing and allow for delay. See [all six chain styles](#chain-presets).

## Choose the two channels

In **Setup → Timing & calls**, set **Internal** to **Hidden UCS**. Choose **Raid**, **Group** or a joined channel such as `@HealTeam` for **Visible calls**. This turns on **Follow matching calls**. The UCS room and the visible channel must be separate.

| Setting | What travels there |
| --- | --- |
| **Internal → Hidden UCS** | Plan and preset sharing, ready checks and replies, starts, turn updates, availability, backup decisions and test reports. Lifeline uses these messages to advance the display. |
| **Visible calls → Raid, Group or @name** | Readable heal, skip, relay, SOS and cover announcements. A mixed team also sees a ready prompt and a first-turn cue when a manual healer starts. During a test, each participating player sends one numbered notice. |

For example, the raid sees `Healing Thorne - Aldren next in 2.5s`. The pull and turn code stays in UCS. Seeing a public announcement does not advance a Lifeline client a second time. The opener also listens for [designated manual healers’ macros](#include-manual-healers).

To use a channel that appears as `/1`, join it first, check `/list` and select its **name** in Setup. A teammate may see the same room as `/3`. Use the local number for that character’s macros.

| Other setup | Behavior |
| --- | --- |
| **Visible calls → Off** | Hidden UCS only. Keep **Follow matching calls** on for a shared rotation. The test checks UCS alone. |
| **Internal → Use visible chat** | Legacy shared rotation. The opener posts the ready check in the selected chat channel. Replies return by tell and handoffs include turn codes. |
| **Tell next** | Only the next healer receives a tell. Coordinate readiness and cover manually. |
| **Silent** | Local timing without announcements or SOS. Use **Called** to move the display. |
| **Follow matching calls** off, where offered | Start and track turns locally. Incoming handoffs and cover requests are ignored. |

## Test comms before the pull

1. Save or accept the plan and check **Sync → UCS channel** on each Lifeline client. The same room should show **ready**. That status describes the local connection.
2. Before the ready check, the first Lifeline healer in the lane opens **Chain → Test comms**. The test is available with at least two Lifeline participants, including the assigned backup. Test each lane separately.
3. The other Lifeline healers and the backup press **Send test** once within 30 seconds. Each participating client sends a UCS signal and, if enabled, a visible test line. Each responder sends one receipt over UCS when all signals arrive or the listening window ends. Allow the opener five more seconds for reports.
4. Read the opener’s **Listener** rows in **Full → Chain**. With two clerics and a druid, each row should show **2/2** under **Hidden UCS** and **2/2** under **Visible** if enabled. A result of **3/3 clients verified** means each client heard both other players on every tested channel.

| Delivery details | What to check |
| --- | --- |
| **Chat missing from Liora** | The named listener missed Liora’s visible notice. Verify both characters’ group, raid or joined channel, local numbers and chat filters. |
| **UCS missing from Liora** or **Both missing from Liora** | Compare UCS room, plan, version, channel access and whether Liora pressed **Send test**. Check visible membership too if both are missing. |
| **No report** or **No signal or report** | The opener lacks the listener’s results. Check that client’s screen, connection and plan. Have them stay in the test until their report is sent. |
| **Manual** | Check the player’s macro by hand. They do not need Lifeline and are excluded from the client count. |

Run **Test comms** again after fixing a problem. **Start** ends the test and opens a separate ready check. Testing is optional and never marks a healer ready, advances a turn or requests a spell.

## Start a shared rotation

Save or accept matching plans on the Lifeline clients. Each healer can use their own memorized spell. For two clerics and a backup druid, Cleric 1 runs the check. Cleric 2 and the druid reply. Nobody needs to press Start at the same time.

1. **First Lifeline healer** — Press **Start** to open a 60-second ready check. You count as ready. With **Two lanes**, each lane has its own opener. Only the selected lane includes the backup. The player who shared the plan can be someone else.
2. **Other Lifeline healers and backup** — Check your tank, gem and availability. Press **Ready** or **Not ready**. With **Internal → Hidden UCS**, both the check and replies travel over UCS. Change your answer while the check is open or press **Reset** to withdraw. **Sync → Mark ready** reports hotkey setup separately.
3. **Opener** — Check the count in compact view or individual replies in **Full → Chain**. Wait for all replies, including [manual confirmations](#include-manual-healers). **Recheck** asks everyone again. After expiry or a plan, tank or timing change, use **Start** for a new check.

### Do I press Start chain and then Cast heal?

Once everyone is ready, the opener chooses one path. The first three rows assume slot 1 runs Lifeline.

| Opening | What to press | When the next healer takes over |
| --- | --- | --- |
| Timed, cast immediately | **Start & Cast** | One press requests the first heal and sends the handoff. The second healer’s countdown starts on that call. |
| Timed, prepare first | **Start chain**, then **Cast heal** when ready | Only the opening countdown starts at first. **Cast heal** requests the spell and sends the handoff. |
| Calls only | **Start chain**, your normal spell key, then **Call next** | **Call next** passes the turn. Lifeline has no spell or timer in this style. |
| Manual healer in slot 1 | The first Lifeline healer presses **Start chain**. The manual player casts separately and sends their handoff. | The opener relays that handoff over UCS. **Start & Cast** is unavailable for a manual first slot. |

Other Lifeline healers see **Listening** before the check and **Waiting for call** after a separate start. They follow the first handoff without pressing Start. The backup tracks the turn on **Standby** without a countdown or missed-turn warnings.

### Cover one turn

1. A Lifeline healer in the rotation presses **Cover** for the **current** slot. The backup sees **COVER REQUEST** with the scheduled healer and tank. The scheduled healer keeps the turn until the backup accepts.
2. The backup has **10 seconds** to respond. In a timed chain, **Cover & Heal** checks the backup’s own memorized spell, targets and verifies the current tank, sends the acceptance, requests one cast and hands off to the usual successor. The backup returns to **Standby**. A failed spell or target check leaves the request open until expiry. A failed acceptance stops the cast. If only the handoff fails, use **Resend call**.
3. To cast later, choose **Accept cover**. At **COVER NOW**, check the tank and press **Cast heal**. A timed replacement gets the full interval, even after a miss. In **Calls only**, use your normal spell key and **Call next**.
4. The requester, opener or scheduled healer can cancel. **Decline**, cancellation or timeout leaves the turn in place. A handoff clears the pending request. Another request needs a fresh response.

**SOS** asks for extra healing without moving the turn. **Local cover** changes only your display. With **Silent**, **Tell next** or following off, coordinate manually. These setups have no team ready check. **Tell next** cues only the named successor. In **Two lanes**, Cover is available only in the lane assigned to the backup.

### Availability and missed calls

- **Availability** — During a shared run, set your own status to **Ready**, **OOM**, **Break** or **Offline**. Your lane sees the change. An unavailable healer’s turn pauses until they return to Ready, skip or get coverage. An unavailable backup cannot accept cover. Availability during a run is separate from the pre-pull check.
- **Missing call** — The sender can use **Resend call** to repeat their latest start or handoff while it’s still current. This never casts again or restarts a running countdown. A player who answered Ready and missed the start can join on a matching handoff or the opener’s first-slot Cover request while the check is open. A later matching call can catch up a follower who is less than one round behind.
- **Plan mismatch** — Compare versions, internal and visible channels, tanks, order, manual names, macro formats, backup, style and timing. Save or accept the corrected plan and repeat the check. If the group loses track, agree on the current healer before correcting a display or restarting together.
- **Next pull** — The opener presses **Reset**, then **Start**. Teammates still following simply answer again. Anyone who paused, zoned or used `/lifeline stop` should press **Reset** locally before the next check.

Lifeline checks the sender, channel, plan, pull and turn to ignore repeated or stale internal handoffs. Chat and UCS delivery are best effort. A call reports the player’s action and cannot confirm that a heal landed.

## Include manual healers

A manual healer uses their own spell key and posts a chat macro on the visible channel. Keep the player **in the rotation**, including in slot 1 if that is their usual turn. Each lane needs at least one rotation member running Lifeline. The backup also runs Lifeline and stays outside the order.

1. Choose **Internal → Hidden UCS** and a shared visible channel. In **Setup → Team & spell**, pick a healer and check **Flag selected**, or enter the names under **Manual names**. Save the plan and distribute it to the Lifeline players.
2. Open **Assignments → Manual macros**. Give each flagged healer their lines for the current slot, tank and successor. In **Two lanes**, use the slot number within that healer’s lane. The coordinator can see macros for both lanes. Use **Handoff** or **Guild line 1** followed by **Guild line 2** for a turn. **Ready**, **Not ready** and **Skip** are separate actions. These chat lines do not cast a spell.
3. The first Lifeline healer in the lane presses **Start**. Manual healers answer the visible prompt with the generated **Ready** or **Not ready** line. After a player confirms directly, the opener can click **Confirm** beside their manual slot in **Full → Chain**. **Undo ready** withdraws that confirmation. The opener cannot override a **Not ready** reply. Ask that player to send **Ready** when ready.
4. After the check passes, use **Start chain** if slot 1 is manual. The opener announces who heals first. Keep the opener connected and following. Only that client translates valid manual handoffs into UCS updates.

### Switch a waiting healer for one pull

In **Full → Chain**, the opener can press **Use manual** beside a waiting rotation member during the 60-second ready check. This requires **Hidden UCS** and a visible channel. The opener sends the assignment to Lifeline clients on UCS and tells the player their slot and tank in chat. Give them their lines from **Assignments**. Other players keep their replies.

The slot still needs the player’s visible **Ready** line or **Confirm** after a direct reply. A **Not ready** reply blocks the start. Neither the opener nor the backup can be switched. To clear a temporary assignment, choose **Recheck** and collect fresh replies. A reset, stop or expired check clears it too. Saved plans, presets and manual flags stay unchanged.

### Edit the guild’s wording

Before the check, choose **Setup → Team & spell → Macro formats**. Enter up to 96 characters of chat text for **Handoff**, **Skip**, **Ready**, **Not ready**, **Guild line 1** and **Guild line 2**. Leave the channel command, casting and pauses in the player’s own social. Clear a field to restore that line or choose **Restore defaults** for all six.

| Token | Meaning |
| --- | --- |
| `{slot}` or `{marker}` | Include one on every line. Slot 2 in a lane gives `2` or `22222`. |
| `{tank}` or `%T` | Required except on Guild line 2. The first inserts the planned name. For `%T`, target the planned tank so the game sends the correct name. |
| `{next}` | Required on Handoff, Skip and Guild line 2. The last healer hands back to the first in their lane. |
| `{healer}` | Optional name of the manual caller. |

For example, `[{slot}] {healer} CH on {tank} >>> {next}!` becomes `[2] Liora CH on Thorne >>> Mira!`. Lifeline matches the text literally, ignoring case and extra spaces. Each expanded line must be distinct and fit in 180 characters. The opener checks the actual speaker, visible channel and assigned slot. Only that slot can hand off its turn.

Check the preview, choose **Review plan → Save plan** and share the plan over Hidden UCS. Formats travel with shared plans and presets even if you have no manual players yet. Give each manual player the finished lines in **Assignments → Manual macros**.

### Existing two-line raid macro

Suppose Aldren is manually healing Thorne in slot 1, with Selina next. Selina runs the check if she is the first Lifeline healer. Aldren can keep these raid lines if the client accepts `/rs` for raid chat.

```text
/rs 11111 INC CH on %T 11111
/rs 11111 Selina you're next!! 11111
```

Aldren must target Thorne so the first line reaches the opener as `11111 INC CH on Thorne 11111`. Both lines must come from Aldren in the chosen channel on Aldren’s turn. The first line starts a **15-second** window. The second must arrive before it expires, with the correct slot marker and successor. Only the second line passes the turn. A literal `%T`, wrong target, wrong speaker or late second line cannot complete the handoff.

### Compact calls for a manual slot

For a different team with a manual healer in slot 2, Thorne as tank and Mira next, use the appropriate line from **Assignments** each time. These are four independent buttons.

| Action | Raid chat example |
| --- | --- |
| Ready for this check | `/rsay LL 2 Ready on Thorne` |
| Unable to start | `/rsay LL 2 Not ready on Thorne` |
| Hand off after requesting a heal | `/rsay LL 2 CH on Thorne - Mira next` |
| Skip this turn | `/rsay LL 2 Skip on Thorne - Mira next` |

For Group use `/gsay`. For a joined channel, each player checks `/list` and uses their own number, for example `/1 LL 2 CH on Thorne - Mira next`. Recheck the macros after tank, roster or lane changes. If the backup has accepted **Cover**, the original healer’s macro cannot pass that covered turn.

## Save, change and share presets

**My presets** holds up to 24 saved setups per character and server in a separate `presets-<tag>.lua` file. Existing 0.3.0 active plans still load. A preset keeps your team, manual slots, macro formats, spell, timing, channel choices, local display choices and private assignment notes. Pick a unique name of up to 32 characters. Start with a letter or digit. Use English letters, digits, spaces, periods, underscores, apostrophes or hyphens.

- **Edit** — Open **Setup → My presets**, pick a name and choose **Edit preset**. Use any step to make changes. In **Review**, choose **Update preset → Confirm update** or enter another name and choose **Save a copy**. Activate it separately with **Save plan**. You can also rename or delete a saved entry from **My presets**.
- **Send** — Choose **Share preset** from the library or open **Sync → Presets**. Presets with separate internal and visible channels require **Hidden UCS** and Lifeline 0.8.1 or later. Other presets can also use tells, group, raid or a joined channel. Check the preview, then choose **Review share → Confirm send**. Keep Sync open for joined channels. The recipient can be outside the named team.
- **Receive** — Open **Sync → Inbox**. For tells, joined channels or Hidden UCS from outside your raid, set the sender's exact character name first. Inspect the sender and the proposed settings. Edit **Save as** if the name is taken and choose **Save copy**, or choose **Dismiss**. Saving a copy never overwrites a preset, changes the active plan, sends a reply, places hotbuttons or casts.

Everyone on a broadcast channel can read the preset name, participants, manual slots, targets, spell, timing and call destination. Private notes, display choices, alerts, commands, bindings, hotbar slots and UCS room settings stay local. A copy is independent. Send a fresh copy for later changes.

Use **Sync → Distribute** when each assigned healer needs to review their personal hotkeys for the active plan and report setup readiness. Use the same Lifeline version on every client for a shared rotation.

## Server rules

| Hailstone setting | What works |
| --- | --- |
| `[socials] mode = off` with Lifeline scripts and commands allowed | The Modern display, sync and Lifeline hotbuttons can work. Each saved button contains one plain command with empty Lua press and face fields. |
| `[scripts] player = off` for this player-installed script | Lifeline cannot start. Its display, chat sync and `/lifeline` buttons need the running script. If the server allows ordinary socials, use the offline planner to prepare manual plain socials instead. |
| Player scripts allowed with limited capabilities or commands | The full add-on needs `read,commands,target,actions,chat,events,ui`, the Me, Spawn and Target TLOs and permission for the chosen commands. Missing permissions can prevent the script or individual features from working. |

Check the server rules in Hailstone’s add-on UI. See [Hailstone’s script and social controls](https://github.com/projecthailstone/hailstone-client/blob/f0ece3a0e6f566929a8459edd2d244167562ef63/docs/plugins.md). Ask the server owner which features are permitted. A plain button that calls `/lifeline` still depends on the script.

**Manual option without Lua** — To participate in a Lifeline rotation, ask for your [manual macros](#include-manual-healers) from **Assignments**. For a team working entirely without Lifeline, use the [plain social planner](index.html#plain) in a browser. Enter the actual names and spell gem, confirm the channel number against `/list` and copy the lines into an empty **Commands** social. Verify your target and gem before pressing. Plain socials cannot check turns, verify healing or synchronize the team. Distribute edits manually.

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

**Older Sentinel versions** — Sentinel 1.0.3 supports the original notification categories. The [Sentinel 1.0.2 chat rules](extras/sentinel-1.0.2.json) cover older handoff formats and requests for extra heals. They cannot check a local plan, see the countdown or track UCS ready checks and cover replies. Disable old text rules in Sentinel to prevent duplicates.

## Share hotkeys

1. **Coordinator** — In **Setup**, choose a chain preset or direct style, enter the healers and save the plan. For a direct style, **Share with** lists recipients without imposing turns. The coordinator need not be in the rotation.
2. **Healers** — Start Lifeline and open `/lifeline sync`. The **Inbox** listens to raid members and group chat by default. For tells, a joined channel or Hidden UCS outside a raid, set the coordinator’s exact character name first. This restricts all proposals to that name. A recipient needs no existing plan.
3. **Coordinator** — Open **Sync → Distribute**. Review names, lanes, targets, offsets and next calls. Plans with separate internal and visible channels always use **Hidden UCS**. Under **Share via**, choose the route if offered, then **Distribute hotkeys → Confirm send**. Everyone listening to a broadcast can read it. Only assigned Lifeline healers and the backup get a hotkey offer. **Manual** slots stay in order and have no hotkey reply to send. Use **Stop sharing** to cancel unsent messages.
4. **Healers** — Inspect the sender, assignment and generated lines. **My spell** lets you choose a memorized spell, such as **Nature’s Touch** for the backup druid. Verify the timing and target type. Following is on for a plan with separate channels. Choose **Accept plan** or **Decline**. The reply goes over UCS for a hidden offer or by tell for a visible one. Acceptance replaces your active plan, preserves your notes, opens the full view and resets the timer. It never writes a social or presses a key.
5. **Healers** — Use the display, or open **My set → Review hotkey set**. **Confirm set** rechecks all reviewed slots, reuses exact safe matches and writes missing buttons to empty slots. Pick up and place each button manually. If a write fails halfway, review again to reuse successful writes. **Mark ready** explicitly tells the coordinator you’re set.
6. **Coordinator** — Check **Pending**, **Accepted**, **Ready** and **Declined**. Hotkey readiness counts only assigned Lifeline recipients. The [pre-pull check](#start-a-shared-rotation) also requires manual healers to confirm. **Needs update** means the plan changed. Redistribute it to collect fresh replies. An unchanged resend retains existing replies. A new revision cannot use old replies. Lifeline does not inspect anyone’s hotbar or spell state.

### Channels and delivery

**Share via** sends setup data. **Internal** controls how clients coordinate a rotation. **Visible calls** selects the player announcements. Plans with separate channels always share over UCS. For other plans, **Share via** still lets you choose tells, group, raid, a joined channel or Hidden UCS. A hidden offer alone does not move a legacy chat rotation’s ready check onto UCS.

The Modern window reads joined channel names from the chat filters. A joined-channel share verifies its name and number before every part. For a regular call, the window refreshes the name-to-number mapping about every 150 ms. A missing mapping or one older than 300 ms blocks the press before casting. After reordering channels, verify `/list` and let the display refresh. Channel names use ASCII letters, digits, hyphens and underscores.

UCS uses `SY1` for sharing. Ordinary chat sharing uses `[LL SY1]`. The message includes the roster, manual assignments, targets, timing, spell, channel choices, a revision and a checksum. Each recipient builds the hotbuttons locally. The data omits the sender’s UCS room setting, personal notes, hotbar slots, key bindings, commands and Lua. The checksum detects damage. Verify the sender before accepting.

Large proposals go out in parts at least 1.25 seconds apart. Partial messages expire after 30 seconds and complete offers after three minutes. Zoning stops queued distribution and clears unaccepted offers. Chat filters, server limits and dropped messages can require a resend. The active plan persists per character and world. The inbox, sender restriction and response tracking last for this script session.

### Live raid controls

For a raid, choose **Sync → UCS channel → Auto raid** and **Setup → Timing & calls → Internal → Hidden UCS**. Set **Visible calls** to **Raid**. Everyone in the raid can read a handoff like `Healing Thorne - Aldren next in 2.5s` while the clients coordinate on the raid leader’s UCS channel. To announce calls in a different room, use `/join HealTeam` and select `@HealTeam` in Setup.

1. **Start a session.** The player who distributes a rotation through **Sync → Distribute → Hidden UCS** becomes its coordinator. This can be someone other than the raid leader. Recipients check the sender, review their hotbuttons and decide whether to **Follow live changes** when accepting. An unassigned raid member can open **Live! → Join as observer** to help without replacing their own plan.
2. **Choose permissions.** Open **Live → Permissions**. The default is **Coordinator only**. Pick **Named delegates** for up to three other raid members or **Any raid member** for open control. Allow tank and delay changes independently. Only the coordinator can change permissions. A delegate or observer must be in the raid and participating in this session.
3. **Change tanks.** Open the separate **Live** button at the top of the compact or full display. Choose **Tank**, select a living raid member in your zone or use your current target. Alternating chains let you replace either tank. Review the old and new names, then confirm. No one targets or casts until their next press.
4. **Adjust timing.** In **Live → Delay**, enter a first gap of 0.5 to 60 seconds in tenths. Review the new cycle before confirming. Every gap moves by the same amount, including staggered gaps, and each must stay in range. A change overrides the computed no-downtime timing. The current turn keeps its countdown and the next handoff uses the new gap. Call relays have no delay.

**In compact view**, a separate row below the healing buttons shows only the changes you can make in the connected session. Target a different living raid member in your zone and press **Swap to target**. For alternating tanks, pick **First tank** or **Second tank**. Check both names and press **Confirm swap**. Lifeline checks your target again before sending. To change timing, press **Delay**, type a gap or use the 0.1-second buttons, then check the cycle and press **Apply delay**. The timer and heal buttons stay visible throughout the review.

On a raid or visible joined channel, the confirmation screen offers a readable announcement. Clear the checkbox to tell only Lifeline participants. The sender checks the visible destination again and submits the UCS change first. Received updates never send a second announcement. If you change tanks, review any manual macros with the new target before resuming.

**Coordinator downtime** is optional. Check **Allow any raid member during coordinator downtime** to temporarily let participants make the enabled changes. Confirmed death or a positive link-dead flag can enable access immediately. The coordinator sends quiet check-ins every five seconds while this option is on. Three missed intervals allow takeover during zoning or a disconnect. This is a contact timeout, so a stalled connection can look the same. Being in a different zone with working UCS does not trigger takeover. A player who loses their own UCS connection cannot make changes and gets a fresh grace period on reconnect.

When the coordinator returns to the same session, normal permissions resume. After a long absence the returning client asks the latest editor for missed changes. Check **Recent changes** and use **Refresh** to reconcile differences. UCS delivery is best effort. If the original client restarted, the raid leader changed or clients disagree, review and distribute a fresh plan.

**Leave live** returns you to your saved targets and timing. A changed rotation stops so you can check it before restarting. When the coordinator leaves, Lifeline sends an end notice if UCS is available. Live adjustments keep your personal spell, saved setup, presets, and existing Lifeline command buttons. A placed button can still show the original tank name. Check the live target before pressing it. Plain socials created without Lifeline do not follow changes.

### Hidden UCS

Hidden UCS uses ordinary Universal Chat Service channels to reach players on separate computers, including players in other zones on the same server. Use a Hailstone build with per-add-on UCS channels. Update all participating Lifeline clients to 0.8.1, including the backup.

**Server owners** — No additional configuration is needed. The server must provide working UCS channels. Normal permissions for player scripts, add-ons, chat, events and channel commands apply.

**Players**

1. Open `/lifeline sync` and check the audience and status. New characters on a compatible client start with **Auto raid** enabled. Join a raid and wait for **ready**. Older saved choices, including opting out, are preserved. For a previous shared-channel setup, open **UCS channel**, choose **Auto raid** and press **Save & join** on each client.
2. Outside a raid, enter the sender’s character name in **Sync → Inbox** and choose **Set coordinator**. Inside a raid this is optional. A set name restricts offers to that player.
3. The coordinator reviews **Sync → Distribute → Share via** or **Sync → Presets → Send via**. Plans with separate channels require **Hidden UCS**. Replies to a hidden hotkey offer also use UCS. Presets never send replies.
4. Choose the [internal and visible channels](#choose-the-two-channels). Save the plan or accept the shared copy. The first Lifeline healer in each lane can use [Test comms](#test-comms-before-the-pull) before opening the ready check. Each player controls their own casting.

#### Choose the audience in Sync → UCS channel

| Choice | How it works |
| --- | --- |
| **Auto raid** | Each client derives the same channel name from the raid leader. Lifeline listens only to current raid members. A leadership change moves the team to the new leader’s channel. Leaving the raid ends the subscription. Without a leader, Lifeline waits. Membership changes stay off visible chat. |
| **Named** | Enter the same name on each client. Use 1–24 English letters or digits starting with a letter. **Generate raid channel** suggests a fresh name for your team. Share it yourself and choose **Save & join**. **Auto join & leave quietly** starts checked. |
| **Joined only** | Choose **Named**, uncheck **Auto join & leave quietly**, and choose **Save & listen**. Manually join the UCS channel first. Hailstone leaves membership under your control. |

**Upgrading** — Existing opt-outs stay off. Previous shared-channel selections appear under **Named** as `HSAddons` or the specific name recorded in your settings. Other add-ons and teams may listen there. Use **Auto raid** to switch to your raid’s channel. If your Hailstone build lacks per-add-on channel selection, update it before using Hidden UCS.

**Save only** stores the selection with Hidden UCS off. Clear the **Hidden UCS** checkbox at any time to stop listening. Settings apply per character and server profile. Receiving plans never changes membership. Automatic membership uses a normal UCS slot. Hailstone manages it while needed and may keep a channel that the player or another add-on still uses.

Changing the UCS room, including an Auto raid leader change, clears outstanding UCS offers, pending sends, test results and readiness replies. Rotations using UCS stop. Check the new audience, review the Lifeline hotbuttons, share again and retest. Chat-only rotations keep their existing call route.

**Privacy** — Hidden means omitted from normal Hailstone chat. Even a generated name or a leader-based name can be guessed. The server and anyone listening can read the roster, spells, targets and replies. A hotkey offer appears only for listed players who trust the sender. A shared preset can reach any trusted listener. For restricted access, have the server enforce password or invitation rules and choose **Joined only**. If your UCS server supports password-protected channels, the manual command is `/join TeamName:password` with both values replaced. Enter only the channel name in Lifeline. Never put a password in a preset or chat message.

**Channel status** — **Not joined** means you still need to join manually. **No raid** means no leader is available. If a channel or API changes, review the selection and save again. Lifeline never switches to another audience on a failed join.

**If it fails** — Check Sync. Update an unsupported client, check chat and channel command permissions for **disabled**, free a UCS channel slot for **full**, or wait for a connection if **joining** or **offline**. Turn Hidden UCS off and on after a failed join. A failed internal send never redirects its data to public chat.

Lifeline checks UCS and the selected visible destination before targeting for a shared heal. If a requested cast’s handoff fails, tell the next healer. Once the connection returns, **Resend call** repeats the message without recasting. If UCS succeeded and only the visible announcement failed, check the raid, group or joined channel and reach any manual healer directly. To return to chat-only coordination, remove manual flags, select **Internal → Use visible chat** with a shared visible destination and save the plan on the team.

### Optional filter for ordinary chat sharing

For a legacy plan using ordinary chat sharing, each player can join a dedicated channel such as `/join HealTeam`. Select that joined channel in **Sync** for data and keep **Visible calls** on Group or Raid. Outside a raid, set the coordinator in **Sync → Inbox** first.

On Hailstone 0.7.4-beta and later, each player can use `/filter name add *[LL SY1]` to hide matching sync lines in the chat window. If custom filters are disabled, `/filter name on` enables the whole list. Undo the new entry with `/filter name remove *[LL SY1]`. The filter matches across channels and characters sharing those settings. Add-ons still receive the messages, and chat logs can retain them. Anyone joined can read the traffic. This filter does not hide legacy chat handoffs such as `Healing Thorne - Aldren next in 3.0s [A1B2C3D4-0]`.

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
- The **Assignments** view includes the tank rotation and backup, manual macro examples for each lane, free-text group assignments, other duties and recent activity. Mana readings are advisory. A missing reading displays as unknown.

## One-press controls and hotkeys

Use **Cast heal** on the full or compact display. For a physical key, open **Hotbuttons** on the casting character, select the heal, skip or emergency action and inspect the preview. Choose **Review empty slot**, then **Confirm save**. Use **Pick up social** and put the button into a free hotbar slot yourself. Use that slot’s existing key binding. No key bindings are overwritten. Repeat for additional actions.

The saved social contains one plan-specific `/lifeline` command. Keep the script running. Each press checks the active plan and character, and a chain heal or skip also checks your turn. Changed action settings require a fresh review. The script rechecks the exact memorized spell and readiness, resolves a named tank by exact PC name and confirms the result before requesting a cast. If targeting fails, retry manually. A chat line describes intent. The host does not report successful healing through `mq.cmd`. Other scripts can invoke registered slash commands, so keep Lifeline commands out of automation.

## Offline preview and verification

The browser rehearsal uses a single local clock per lane. Use the Modern add-on for separate channels, communication tests, mixed manual rotations, the multiplayer ready check, confirmed cover, shared availability and **Resend call**.

Download and extract the [source archive](https://github.com/fryguy503/hailstone-lifeline/archive/refs/heads/main.zip), then open `index.html` locally in a browser. Open [Setup](index.html#setup) to try the four steps. Each simulated player has a separate preset library in browser storage when available. Shared copies stay in this rehearsal and pending invitations clear on reload. Use the bell for Sentinel, **Sync** for hotkey sharing and **Hotbuttons → Plain social** for manual setup. The rehearsal models all players locally and uses example command text. Sentinel audio styles are visual examples in the browser. The native Lua version checks the active character and generates guarded socials. The web assets stay out of the add-on archive.

- Run each `tests/*_test.lua` file with Lua from this checkout. `lua tests/comms_test.lua` checks communication, custom macro validation, one-pull assignments and backup casting. `lua tests/host_test.lua` covers the opener, backup, separate channels, per-listener results, manual macros, shared status and missed calls. `lua tests/control_test.lua` exercises multiple clients, stale messages, permissions and failover. `lua tests/raid_test.lua` checks the evidence used for roster, target and availability decisions. Tests use simulated host, script and UI APIs.
- To verify the fallback, build `tests/sentinel_kit_test.cpp` with Sentinel 1.0.2’s `src/engine.cpp`, C++20 and its `src` and `vendor` include paths. Pipe `extras/sentinel-1.0.2.json` to the executable. The companion Sentinel branch tests the notification service in its own SDK harness.
- Run `node --test tests/model.test.js` for the companion. `node tests/browser.cjs` needs Playwright and Chrome.
- On Windows, run `./tests/Preview.ps1 -ClientDir <Hailstone-runtime> -GameDir <game-assets> -Mode full` with PowerShell 7.4 or newer. Modes include `full`, `compact`, `compact-swap`, `compact-delay`, `tank`, `delay`, `permissions`, `hotkeys`, `setup`, `team`, `plan`, `presets`, `spot`, `continuous`, `sync`, `review` and `alerts`. The isolated Hailstone viewer runs the actual Lua view against a fixed synthetic state. Each run stages a temporary runtime and PNG under ignored `checks/`. Keep game imagery out of source control.
- Rebuild with `./Package.ps1 -ClientSource <hailstone-client-checkout>`. This reads Hailstone’s `tools/make_addon.py` from `upstream/main` and creates an unsigned package under `release/unsigned/`. Maintainers can pass `-Signer` and `-SigningKey` with the existing Hailstone signer and Lifeline key outside the checkout. This verifies both signatures and updates the [repository manifest](hailstone-addon.txt). Publish the signed `hailstone-addon.txt` and ZIP from `release/v0.8.1/` together. Attach `Lifeline-0.8.1-Visual-Guide.pdf` as a separate release asset. The repository manifest uses absolute download URLs.

The baseline implementation follows [Hailstone f0ece3a0](https://github.com/projecthailstone/hailstone-client/tree/f0ece3a0e6f566929a8459edd2d244167562ef63) and its [script API](https://github.com/projecthailstone/hailstone-client/blob/f0ece3a0e6f566929a8459edd2d244167562ef63/docs/scripting-reference.md), [plugin windows](https://github.com/projecthailstone/hailstone-client/blob/f0ece3a0e6f566929a8459edd2d244167562ef63/docs/plugins.md) and [social API](https://github.com/projecthailstone/hailstone-client/blob/f0ece3a0e6f566929a8459edd2d244167562ef63/docs/ui-api-reference.md). The manifest requests read, commands, target, actions, chat, events and UI access and the Me, Spawn and Target TLOs. Ordinary chat sync works without Hidden UCS. The optional Hidden UCS integration detects `hailstone.ucs_status`, `hailstone.ucs_subscribe`, `hailstone.ucs_send` and `hailstone.ucs_channel` at runtime and uses existing `events` and `chat` permissions.
