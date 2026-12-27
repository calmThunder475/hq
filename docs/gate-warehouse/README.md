# Mini gate before M5: one warehouse, designed for HQ

> **Approved by the owner on 23 December 2026: the main design.** The people in these pictures are superseded by owner
> change 10: the team is now human-looking employees and toolbots together. That look is in
> [round-3](round-3/), approved on 24 December. The hall's new layout, owner change 11, is in [round-4](round-4/),
> approved on 24 December.

You asked for one original design instead of copies of the photos. This is the one I'd build: **the honeycomb hall**.

| Overview | Walk-in | Engineering, close up | Night |
|---|---|---|---|
| [day](1-overview.jpg) | [day](2-walk-in.jpg) | [day](3-close.jpg) | [walk-in](4-night.jpg), [overview](5-night-overview.jpg) |

## Why this one

- **You can read the whole office at a glance.** Each department is a six-sided floor with its name woven into the front
  edge and one accent colour. The hub is the wooden one in the middle, and wide paths run between them. The shape is the
  same as the badges over them.
- **Nothing stands in front of the floor.** The gallery runs along the two far walls only, so the overview always sees
  every desk, and the glass meeting and training rooms look out over the hall.
- **The light has a reason.** The roof is a row of steel teeth, each with a wall of glass, so daylight falls in bands
  across the floor and moves with your clock. The round window in the brick wall is a real clock, showing your time.
- **It grows naturally.** One more bay is one more tooth in the roof and up to three more floors. The slim yellow hoist
  parked over the gallery comes out to build it.
- **People face each other.** Three desks meet in the middle, instead of long rows.
- **One landmark you'll remember:** a curved black steel stair around a living tree.

From your references I kept ideas only: the height and daylight, riveted steel and concrete, galleries, warm wood, soft
furniture and the calm mood. The building, layout, crane, stair, desks and camera angles are new.

## Lighter variants of the same hall

| | Overview | Walk-in |
|---|---|---|
| **Raw:** block walls, worn grey steel, trestle desks, painted outlines instead of rugs | [day](raw-overview.jpg) | [day](raw-walk-in.jpg) |
| **Golden hour:** brick all round, darker wood, low sun | [day](golden-overview.jpg) | [day](golden-walk-in.jpg) |

I'd take the main design over both. The light follows your clock, so it turns golden every evening anyway, and raw
separates the departments least. A mix is fine too, such as "the main one with brick on every wall".

## What I need from you

Answered: yes to the main design. M5 now waits for round 4.

## Good to know

- These are Blender renders. The app draws the hall live, so it will come close but not match them exactly; M5 starts by
  measuring that.
- From above, a standing board can cover the woven name behind it (Business, Marketing). The board carries the name too.
- One thing differs from your change file: it asked for mezzanines along both long sides. A second gallery on the near
  side would hide desks from the overview, so I'd add more floor by making the hall longer first.
- The numbers on badges and screens are made up for the pictures. In the app they are always real. B hides the badges.
- Not in the pictures yet: morning light, a prop for each role, speech bubbles, a bay being built, a second level.

The first round, which was closer to the photos, is in [first-round](first-round/) for the record.

Every model, material and letter is made for HQ by the scripts in `Art/blender/warehouse/`. To remake a picture:

```
/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup -P Art/blender/warehouse/shoot.py -- best overview day out.png 2000 96
swift Art/blender/warehouse/overlay.swift badges out.png out.json out.jpg
```
