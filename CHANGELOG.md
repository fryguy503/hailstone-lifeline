# Changelog

## 0.6.0

- Update the whole team for shared rotations. **Start** opens a 60-second ready check. The first healer sees individual replies, including the backup's. **Start chain** unlocks when everyone confirms. Every heal still takes a press.
- Followers wait for the opening handoff. Backups stay on **Standby** without missed-turn alerts. **Cover** calls the assigned backup for the current healer and tank for one turn. **SOS** leaves the rotation unchanged.
- Use **Follow matching calls** with Group, Raid, a shared joined channel or Hidden UCS. **Local cover** identifies manual setups. See the [player FAQ](FAQ.md).

## 0.5.2

- Lifeline remembers whether you left the window open or closed for each character on each server. You can close it before saving a plan and reopen it with `/lifeline`.

## 0.5.1

Hidden UCS and live raid adjustments require working UCS and a Hailstone build with [per-add-on channels](https://github.com/projecthailstone/hailstone-client/pull/472). On clients without that API, use tells, group, raid or a joined channel for sharing. Every cast requires a player press.

- Compact view shows **Swap to target** and **Delay** below the healing controls when you have permission. Review and confirm each change without leaving the countdown.
- New raid rotations use quiet UCS for sharing and readable `/rsay` calls by default. Choose a visible joined channel for handoffs or review an optional swap or delay announcement before sending.
- Open **Live** from either view to change tanks or adjust upcoming gaps without resetting the current countdown. Saved plans and command buttons stay intact. Following live edits and joining as an observer are player choices.
- Coordinators can grant tank and timing permissions independently, name up to three delegates or let the raid edit. Optional failover covers confirmed death, a link-dead flag or 15 seconds without contact during zoning or a disconnect.
- New characters on supported clients use Auto raid for quiet UCS membership. Join the raid leader’s channel automatically and leave it when the team disbands. Previous opt-outs and shared-channel choices are preserved.
- Choose Auto raid, Named or Joined only in Sync → UCS channel. Generate a team name or enter one yourself. No automatic invite is sent.
- Changing the audience clears old UCS offers and replies and stops hidden rotations. Review hidden-call buttons after upgrading or switching rooms. Regular chat buttons stay usable.
- Hailstone’s per-add-on UCS API uses ordinary channels with no extra server configuration. Previous shared selections migrate to Named. A hidden channel does not guarantee privacy.

## 0.5.0

- Enable Hidden UCS per character in Sync to share presets and hotkeys and collect readiness replies outside the chat window. Requires a compatible Hailstone build and server opt-in. The channel is shared and anyone listening can read its data.
- Choose visible rotation calls independently, or use Hidden UCS for handoffs, skips, relays and SOS. Every heal requires a player press. Failed UCS sends never fall back to public chat.
- Normal healing, skip, relay and emergency calls omit the internal plan code and repeated character name. Existing hotbuttons keep working.
- Follow matching calls recognizes both clean calls and older tagged calls. Update all healers to follow clean handoffs. Ordinary chat sharing still uses the `[LL SY1]` format.

## 0.4.0

- Set up a rotation or on-demand heal in four steps. Preview each healer's turn, reorder the team and check what a press does before activating a plan.
- Keep up to 24 named presets per character and server. Edit, rename, duplicate or delete a saved setup while the current rotation keeps running.
- Send a reusable copy by tell, group, raid or joined channel. Review incoming presets in Sync and save them under a new name. Both players need 0.4.0 or later for preset sharing.
- Practice Setup, saving and sharing in the offline browser rehearsal.

## 0.3.0

First public release for the Hailstone Modern UI on Windows, Linux and macOS.

- Coordinate tank, group and backup assignments with a full window and a compact countdown.
- Choose an even, no-downtime, staggered, paired, alternating-tank or call-only rotation. Casts always require a player action.
- Share plans by tell, group, raid or joined channel. Review personalized buttons locally and place them manually.
- Receive optional local banners, chimes or voice alerts through Sentinel 1.0.3 or later.
