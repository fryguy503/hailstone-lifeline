# Lifeline 0.8.0 player FAQ

[Visual guide (PDF)](https://github.com/fryguy503/hailstone-lifeline/releases/download/v0.8.0/Lifeline-0.8.0-Visual-Guide.pdf) · [Install or update](README.md#install-lifeline)

## Does the ready check use Hidden UCS?

**Yes, when Internal is set to Hidden UCS.** Checks and replies stay in that room. Players see readable handoffs and requests for help on the visible channel. Manual healers get a visible ready prompt.

Older plans keep their routes. To switch, change **Internal** under **Setup → Timing & calls**, save and redistribute. **Share via** alone only changes plan delivery.

## How do we set up two clerics and a druid?

1. Update all three to Lifeline 0.8.0. In Modern, run `/lua run lifeline` in a zone.
2. In **Sync → UCS channel**, choose **Auto raid** if raiding. Otherwise use **Named** with the same room on all three clients. Wait for **ready**.
3. Under **Setup → Take turns → Even spacing**, list only the clerics in order and put the druid in **Backup**. A 6.5-second gap gives each cleric 13 seconds between turns. Check your spell timing.
4. Choose **Internal → Hidden UCS**. Set **Visible calls** to **Group**, **Raid** or a separate joined room. For `/1`, check `/list` and select the room’s name. **Off** keeps UCS coordination without announcements.
5. Save matching plans or [share one](README.md#share-hotkeys). The druid can select **Nature’s Touch** under **My spell** before **Accept plan**.

## Can everyone hear each other?

Cleric 1 opens **Chain → Test comms**. Cleric 2 and the druid each press **Send test** within 30 seconds. Each player sends a UCS signal and, if enabled, one visible test line.

In **Full → Chain**, look for **3/3 clients verified** and **2/2** per listener on each tested channel. **Chat missing from Liora** on the druid’s row means the druid missed Liora’s visible call. [Troubleshoot delivery](README.md#test-comms-before-the-pull). Testing excludes manual players and never marks anyone ready.

## Who starts and casts?

Only Cleric 1 presses **Start**. Cleric 2 and the druid have 60 seconds to press **Ready** or **Not ready**. Change an answer or **Reset** to withdraw. **Sync → Mark ready** only confirms hotkey setup.

Once everyone is ready, Cleric 1 chooses one path.

| Goal | Press |
| --- | --- |
| Cast now | **Start & Cast** |
| Count down first | **Start chain**, then **Cast heal** |
| Calls only | **Start chain**, your normal spell key, then **Call next** |

Cleric 2’s timer starts on the first timed handoff. The druid stays on **Standby** without a timer.

## Can a manual healer go first?

Yes. Use Hidden UCS and a visible channel. Under **Team & spell**, select that healer in slot 1 and check **Flag selected**. Share their lines from **Assignments → Manual macros**.

The first Lifeline healer runs the check. The manual player sends their Ready line, or the opener clicks **Confirm** after hearing directly from them. The opener cannot override **Not ready**.

Choose **Start chain**. The manual healer casts separately. If Selina is next, the raid macro can use these two lines.

```text
/rs 11111 INC CH on %T 11111
/rs 11111 Selina you're next!! 11111
```

The opener must see the planned tank’s name after `%T` expands. The same scheduled healer must send the second line on that channel within 15 seconds to pass the turn. [See one-line handoffs and ready macros](README.md#include-manual-healers).

## How does Cover work?

Either cleric can request **Cover** for the current healer. That healer keeps the turn until the druid presses **Accept cover**. A decline, cancellation or 10-second timeout leaves the turn unchanged.

At **COVER NOW**, the druid checks the tank and presses **Cast heal** or **Cast late**. The usual successor goes next and the druid returns to **Standby**. **SOS** requests extra healing without moving the turn.

## What if a call goes missing?

The sender can use **Resend call** without casting again. Lifeline keeps internal traffic off public chat if UCS fails. [Check recovery steps](README.md#availability-and-missed-calls).

## Which chain style fits?

| Style | Use it for |
| --- | --- |
| Even spacing | One fixed gap |
| No downtime | One turn each per spell reuse cycle |
| Custom gaps | A different wait after each healer |
| Two lanes | Two independent chains on one tank, four or more healers |
| Alternate tanks | Odd and even turns on different tanks |
| Calls only | Manual handoffs without a timer |
