# PallyBlessed

A World of Warcraft: **Forever** addon (client 1.60.x, Interface 16001) for paladins: plan, post and check blessings, auras and judgements. One window, one button.

## What it does

- **Planner.** Nothing is planned until you ask. A plan survives a reload or a quick relog. It's forgotten when you leave the group, or after more than 30 minutes logged out. One grid: a row for each paladin in your group (in a raid, sorted by group, with the group under the name), a column for each class, then each paladin's aura and judgement. Click a square to switch it between Kings, Might, Wisdom and nothing. A gold border means that paladin can use the Greater Blessing for the whole class.
- **Auto Plan.** Fills in a sensible plan from the paladins in your group and what they can cast. If another paladin is already blessing a class, Auto Plan keeps that and plans around it. Auras go party by party: every group with a paladin gets Devotion, then Retribution, then Concentration from its own paladins, since those only reach their own party. A paladin who picked the tank role gets Kings, Devotion Aura and Judgement of Light (unless two or more paladins are tanking). It never posts anything by itself.
- **Clear Plan.** Empties the plan, exceptions included, for you and every PallyBlessed user in the group, without leaving the group.
- **Post to raid** and **Whisper paladins.** Two buttons that put the plan in group chat, or send each other paladin their own part. Every line starts with `[PallyBlessed]`. Nothing is ever sent unless you click (the one exception: the whisper back to a blessing request).
- **Buff card.** A small card that pops up out of combat when one of your own jobs needs doing: someone is missing your blessing, one is running out, or your aura is off. Blessings come first and the aura last, so aura changes in the plan never hold up buffing. Click it once and it casts the right spell on the right person, using a Greater Blessing when two or more of a class need it and you carry a Symbol of Kings or have the Reagent Economy legacy talent. It hides in combat and while you're dead.
- **Rebless after a battle res.** In combat, when someone is brought back (Rebirth, a soulstone, Reincarnation), a button shows where the Buff card sits: one click casts your blessing on them, right-click skips. Healers come first when several wait. If you're the one brought back, it offers your aura and your own blessing first.
- **Blessing requests by whisper.** Someone in your group whispers you `pb might`, `pb wisdom` or `pb kings` (any capitals) and gets that blessing in place of one of their planned ones, for example a feral druid who wants Might instead of Wisdom. The plan changes for everyone running PallyBlessed, and they get a whisper back saying from whom. Post to raid ends with a line telling people how to ask. Remove it again in the planner's exceptions.
- **Themes.** Pick the look of the planner and the Buff card: Ashbringer, Lightbringer, Scarlet Crusade, Forsaken Charger, or None for the game's standard window.
- **Works alone.** The other paladins don't need the addon. PallyBlessed reads the blessings that are really on people, so paladins using another addon or none at all are covered. A blessing from any paladin counts, because the same blessing from two paladins doesn't stack. Plans don't travel between different addons, so pick one plan for the raid and post it: a paladin who casts from two different plans replaces their own blessings.
- **Stays in sync.** Paladins who do run PallyBlessed share the plan silently. Whoever changed it last wins.
- **Leader and assistants only (optional).** In a raid, a raid leader or assistant can turn on "In raids, only the leader and assistants change the plan". Their plans then tell every PallyBlessed in the raid to ignore changes from anyone else, and everyone else's Auto Plan and grid are greyed out. Everyone can still post and whisper the plan.
- **OneForAll page.** With OneForAll installed, the planner and the settings also appear in its plugins tab (the jigsaw tab).
- **Minimap button.** Left-click opens the planner, right-click the settings. Drag it around the minimap, or turn it off in the settings.

Example posts:

```
[PallyBlessed] Blessings: Uther Greater Kings (all). Arthas Might (Warrior, Rogue), Wisdom (rest).
[PallyBlessed] Auras: Uther Devotion, Arthas Retribution. Judgements: Uther Wisdom, Arthas Light. Want another blessing? Whisper me "pb might", "pb wisdom" or "pb kings".
[PallyBlessed] Your blessings: Might on Warriors and Rogues. Wisdom on Priests, Mages and Warlocks. Aura: Retribution. Judgement: Light.
```

## Install

Get it from [CurseForge](https://www.curseforge.com/wow/addons/pallyblessed), with the CurseForge app or as a download. Or by hand:

1. Download the zip from the [latest release](https://github.com/tovoxious/PallyBlessed/releases/latest).
2. Extract it into `World of Warcraft\_forever_\Interface\AddOns\`. You should end up with `AddOns\PallyBlessed\PallyBlessed.toc`.
3. Start the game (or `/reload`) and make sure the addon is enabled in the AddOns list.

## Usage

1. Type `/pb` (or open OneForAll's plugins tab) to open the planner.
2. Press **Auto Plan**, then change anything you like: click a square, pick an aura or a judgement, or add an exception for one player (for example a feral druid who needs Might instead of Wisdom). **Clear Plan** starts over from nothing.
3. Press **Post to raid**, **Whisper paladins**, or both.
   Under the grid, **Still to cast** lists what each paladin still has to do. Your Buff card only shows your own part.
4. Buff with the card as it pops up. Drag it wherever you want it, and drag its bottom-right corner (it shows when your mouse is over the card) to make it bigger or smaller.

Slash commands:

- `/pb` or `/pallyblessed`: open or close the planner
- `/pb card`: show the Buff card for 15 seconds so you can drag it into place
- `/pb reset`: put the card, the planner and the settings window back where they started
- `/pb options`: open or close the settings window
- `/pb minimap`: show or hide the minimap button
- `/pb check`: show what PallyBlessed sees on your target (or `/pb check Name`), handy for bug reports

## Settings

The **Settings** button in the planner, `/pb options` or a right-click on the minimap button opens PallyBlessed's settings window (Esc closes it). The same settings are also in **Esc > Options > AddOns > PallyBlessed** and on the "PB Settings" page in OneForAll's plugins tab.

| Setting | Default | What it does |
| --- | --- | --- |
| Use Greater Blessings | On | The card uses a Greater Blessing when two or more of a class need yours and you carry a Symbol of Kings or have the Reagent Economy legacy talent |
| Even for one player | Off | Beside Use Greater Blessings: a Greater Blessing even when only one of a class needs it, which lasts longer with the Permanence legacy talent. Rebless uses it too |
| Flash the Buff card | On | A short glow when the card pops up |
| Lock the Buff card in place | Off | Stops the card from being dragged or resized |
| Show the minimap button | On | Left-click opens the planner, right-click the settings |
| In raids, only the leader and assistants change the plan | Off | Counts only when you're the raid leader or an assistant: your plans lock the raid's plan to the leader and assistants |
| Remind me when less than | 5 min | When the card offers to renew a blessing that's running out |
| Buff card size | 100 % | 75 to 150 %, also set by dragging the card's corner |
| Rebless after a battle res | On | In combat, a button casts your blessing on people who are brought back |
| Theme | Ashbringer | The art and colours of the planner and the Buff card, or None for the game's standard window |
| Take blessing requests by whisper | On | Group members whisper `pb might`, `pb wisdom` or `pb kings` to swap a blessing; they get a reply |

## Paladin buffs on Forever

- Three blessings: **Might** (melee attack power), **Wisdom** (mana) and **Kings** (stats), each with a Greater version that covers the whole class and uses a Symbol of Kings (no Symbol with the Reagent Economy legacy talent). They last an hour; the Permanence legacy talent makes Greater Blessings last 90 minutes or 2 hours. PallyBlessed reads the real time left, so either way the countdown is right.
- Each player can have one blessing from each paladin, so with three paladins everyone gets everything that helps them.
- Devotion, Retribution and Concentration Aura reach your party. The Shadow, Frost and Fire Resistance Auras reach the whole raid.
- Judgements are planned and posted only. PallyBlessed doesn't track them.

## Known limits

- In combat, in boss fights and in battlegrounds, Forever hides other players' buffs from addons. PallyBlessed keeps what it saw last and catches up when it can read buffs again. The Buff card is hidden in combat.
- Rebless can't tell whether a cast landed (out of range, global cooldown): if a click fails, cast that one by hand. Hunters are left out, because Feign Death looks like death to the game's combat-safe code. Healers come first only when roles are set (group finder or the raid leader).
- Whispered blessing requests can't be read during boss fights (the game hides whisper text from addons then). Ones that arrive in other fights are answered when the fight ends. In a raid whose plan is locked to the leader and assistants, only they can take requests.
- In battlegrounds the buff check doesn't work at all, because the game hides other players' buffs there. Planning and posting still do.
- Pets can't be buffed on Forever, so they aren't in the plan.
- Made for Forever. It hasn't been tested on Retail or Classic.
- If the game's "blocked from an action only available to the Blizzard UI" popup ever names PallyBlessed, chat also shows a "PallyBlessed: the game blocked ..." line with the name of the blocked call. Please report it on the addon's page with that line and what you were doing.

## License

MIT, see [LICENSE](LICENSE).
