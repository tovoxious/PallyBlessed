# Changelog

## 1.1.1 (2026-12-23)

- The Buff card stays hidden while you're dead or running back as a ghost. Before, it offered your aura, which
  drops when you die. Rebless hides then too.

## 1.1.0 (2026-12-22)

- Auto Plan gives auras party by party: every group with a paladin gets Devotion, then Retribution, then
  Concentration from its own paladins. A paladin already running one of them keeps it where that fits, and a
  resistance aura someone was running moves to a paladin who has nothing to do. Before, whatever a paladin was
  running came first, so a lone paladin running a resistance aura left their group without Devotion.
- In a raid, the planner sorts paladins by group and shows the group under each name.
- New setting "Even for one player", beside Use Greater Blessings (off by default): the Buff card and Rebless use
  a Greater Blessing even when only one player of a class needs it, for the longer duration with Permanence.
- The Buff card offers your blessings first and your aura last, so aura changes in the plan no longer hold up buffing.
- New theme "None": no art, the game's own window frame for the planner and the settings, and its
  tooltip frame for the Buff card and Rebless.

## 1.0.1 (2026-12-17)

- The Buff card offers Greater Blessings without a Symbol of Kings when you have the Reagent Economy legacy
  talent, which waives reagents bought from vendors. Before, it waited for a Symbol in your bags.
- `/pb check` also says whether your Greater Blessings can be cast: Symbols in your bags, Reagent Economy, and
  what the game says.

## 1.0.0 (2026-12-17)

- First version for WoW: Forever.
- Planner: one grid of paladins and classes, plus an aura and a judgement per paladin, and exceptions for single players.
- Auto Plan fills a plan from the paladins in your group and the blessings already on people. Judgements: Wisdom,
  Light, Crusader in raids; Crusader, Wisdom, Light in dungeons; Justice only by hand. A paladin who picked the tank
  role gets Kings, Devotion Aura and Judgement of Light, unless two or more paladins are tanking.
- Clear Plan empties the plan for the whole group without leaving it.
- A plan is kept through a reload or a quick relog. It's forgotten when you leave the group (also when the group broke
  up while you were logged out), or after more than 30 minutes logged out.
- Post to raid and Whisper paladins, every line tagged `[PallyBlessed]`, only when you click (replies to
  blessing requests aside).
- Buff card: pops up out of combat when your blessing is missing or running out, or your aura is off; one click casts.
  Uses Greater Blessings when two or more of a class need one and you carry a Symbol of Kings. Hidden in combat.
- Works with paladins who don't have the addon; silent plan sync with those who do.
- Optional: in raids, only the raid leader and assistants change the plan (Auto Plan and edits).
- Page and settings ("PB Settings") in OneForAll's plugins tab, and settings in Options > AddOns.
- A settings window of its own (`/pb options`, the planner's Settings button, right-click on the minimap
  button): Esc closes it and you're straight back in the game.
- Resize the Buff card by dragging its bottom-right corner.
- Minimap button (left-click planner, right-click settings), on by default; turn it off in the settings or with `/pb minimap`.
- A short welcome line in chat at login.
- `/pb check` shows what PallyBlessed sees on one player, for bug reports.
- If the game ever blocks a call it blames on PallyBlessed, chat names the call once, so it can be reported.
- Themes for the planner window and the Buff card, picked in the settings: Ashbringer (the default, the sword lying
  across the top, crimson-and-gold corner guards), Lightbringer (Uther's hammer, slate blue corner guards), Scarlet
  Crusade (Mograine's mace, crimson and white) or Forsaken Charger (a black and gold undead horse).
- Rebless after a battle res: in combat, a button casts your blessing on people who are brought back, healers first.
- Blessing requests: a group member whispers `pb might`, `pb wisdom` or `pb kings` to get that blessing, and gets
  a whisper back. Post to raid says how to ask.
