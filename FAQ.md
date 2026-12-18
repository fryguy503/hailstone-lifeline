# Lifeline 0.7.0 player FAQ

[Download the visual guide (PDF)](https://github.com/fryguy503/hailstone-lifeline/releases/download/v0.7.0/Lifeline-0.7.0-Visual-Guide.pdf) · [Install or update Lifeline](README.md#install-lifeline)

## How do we set up two clerics and a druid?

1. Update **all three** to Lifeline 0.7.0. In Modern, run `/lua run lifeline` in a zone. Type `/lifeline` to show the window.
2. Choose **Setup → Take turns → Even spacing**. Put the clerics in order and the druid in **Backup**. Match the tank and timing. For a 12.5-second spell reuse, a 6.5-second gap gives each cleric 13 seconds.
3. Under **Timing & calls**, everyone enables **Follow matching calls** and picks the same **Call channel**. Group works if all three are grouped. Raid, a joined channel and Hidden UCS also work.
4. **Save plan** on each character or use **Sync → Distribute**. The druid can select a memorized **Nature’s Touch** under **My spell** before **Accept plan**.

## Who presses Start?

Only Cleric 1. **Start** opens a 60-second check and counts the opener as ready. Cleric 2 and the druid each press **Ready** or **Not ready**. Change your answer or press **Reset** to withdraw.

Cleric 1 checks replies in **Full → Chain**. Use **Recheck** to ask again or **Start** after expiry. **Sync → Mark ready** only confirms hotkey setup.

## Do I press Start chain and then Cast heal?

Yes, if you want a countdown first. Once everyone is ready, Cleric 1 chooses one path.

| Goal | What to press |
| --- | --- |
| Cast now | **Start & Cast** requests the heal and calls Cleric 2 in one press. |
| Count down first | **Start chain**, then **Cast heal** when ready. |
| Use Calls only | **Start chain**, your normal spell key, then **Call next**. There’s no countdown. |

Cleric 2’s countdown starts on the first timed handoff. Press **Cast heal** on your turn. The druid follows on **Standby** without a timer.

## How does Cover work?

If Cleric 2 is up, either cleric can press **Cover**. **Cleric 2 keeps the turn until the druid accepts.** The druid has 10 seconds to press **Accept cover** or **Decline**. After a decline, cancellation or timeout, ask again if needed.

At **COVER NOW**, check the tank and press **Cast heal** or **Cast late**. In Calls only, heal separately and press **Call next**. Cleric 1 is next. The druid returns to **Standby**. **SOS** asks for extra heals without moving the turn.

## What if a call goes missing?

The sender can press **Resend call** without casting again. For **Local cover** or a missing check, compare active plans, **Follow matching calls** and the call channel. **Silent** and **Tell next** cannot reach everyone. Visible checks need tells for replies. Hidden UCS needs the same room showing **ready**. [More recovery steps](README.md#availability-and-missed-calls).

Between pulls, the opener presses **Reset**, then **Start**. Teammates still following just reply. Anyone who paused, zoned or used `/lifeline stop` should reset locally first.

## Which chain style fits?

| Style | Use it for |
| --- | --- |
| Even spacing | One fixed gap |
| No downtime | One turn each per spell reuse cycle |
| Custom gaps | A different wait after each healer |
| Two lanes | Two independent chains on one tank, four or more healers |
| Alternate tanks | Odd and even turns on different tanks |
| Calls only | Manual handoffs without a timer |
