# Lifeline 0.6.0 player FAQ

[Download the one-page guide](https://github.com/fryguy503/hailstone-lifeline/releases/download/v0.6.0/Lifeline-0.6.0-FAQ.pdf) · [Install or update Lifeline](README.md#install-lifeline)

## How do we set up two clerics and a druid?

1. Update **all three** to Lifeline 0.6.0 in **Add-ons**. Use Modern. In a zone, run `/lua run lifeline`. Type `/lifeline` to show or hide the window.
2. In **Setup → Take turns → Even spacing**, put only the clerics in order. Put the druid in **Backup**. Match the tank and timing. Allow enough time for each cleric to finish casting and recover before their next turn.
3. Under **Timing & calls**, everyone enables **Follow matching calls** and chooses the same **Call channel**. Group is easiest if all three are grouped. Raid, a joined channel and Hidden UCS also work.
4. **Save plan** on each character or share the plan through **Sync → Distribute**. When accepting, the druid can pick **Nature's Touch** under **My spell**. Check that the correct spell is memorized. Saving a preset alone leaves the active plan unchanged.

## Who presses Start?

Only the first cleric. **Start** asks the team to check in for this pull. The opener counts as ready.

| Who | What to do |
| --- | --- |
| Second cleric and druid | Each presses **Ready** or **Not ready**. You can change your answer while the check is open. |
| First cleric | Check the replies in **Full → Chain**. When everyone is ready, press **Start chain**, then **Cast heal** for the opening handoff. |
| Second cleric | Your timer begins on the opening handoff. Press **Cast heal** on your turn. |
| Druid | Wait on **Standby**. You can track the clerics without a countdown. |

**Mark ready** under Sync confirms hotkey setup. Each pull has its own check. Missing or negative replies hold the start. **Recheck** asks everyone again. If 60 seconds pass, press **Start** for a new check.

## Who does Cover replace?

The healer whose turn is on screen. If Cleric 2 is up, either cleric can press **Cover** once. The druid sees **COVER NOW**, checks the tank, and presses **Cast heal** or **Cast late**. The next turn goes to Cleric 1. The druid returns to standby. **SOS** asks for extra healing and leaves the turn alone.

## Why does it say Local cover, or why is a reply missing?

Check all three active plans and the **Call channel**. **Share via** only controls how you distribute the plan. **Tell next** and **Silent** cannot reach everyone. A visible check needs tells for replies. Hidden UCS needs a shared room showing **ready**. A paired chain checks each lane separately and includes the backup in the selected lane.

## What if we use Calls only?

All three choose **Calls only**. Answer the same ready check. Heal with your usual spell key, then press **Call next**. This style has no spell or countdown. A missed timer means a timed plan is active.

## How do we restart?

Between pulls, the opener presses **Reset** then **Start**. Teammates still following simply answer again. Anyone who paused, zoned or used `/lifeline stop` should press **Reset** locally before the new check.
