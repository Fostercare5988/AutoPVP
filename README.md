# AutoPVP [Fostercare5988]

Battlegrounds, arenas and open-world PvP in one addon, for OctoWoW (WoW 1.12.1). It
replaces AutoBG and AutoArena.

**Each place has its own settings.** Warsong Gulch, Arathi Basin, Alterac Valley, the arenas
and the open world each keep their own frame positions, sizes, sounds and switches. You set a
place up once, and it is there when you enter.

## What it does

**Queues and matches**

- Queues the battlegrounds you tick and an arena (skirmish or rated), with one button or at login.
- A pop rings, flashes the taskbar and counts down the invite.
- After a match it can leave and queue again, and in a battleground release your spirit.
- In Alterac Valley, while you lead the raid, everyone else is made an assistant.

**The enemy team**

- One row for each enemy: health, cast bar, PvP trinket and racial cooldowns, distance and line of
  sight, stealth, raid mark, and how many of your group target each one. A green **+** marks a
  healer: one seen healing his team. Left click targets, right click focuses, Shift-click tells
  your team.
- In arenas also: mana, whom each enemy targets, crowd control with its time left, diminishing
  returns, cooldowns and pets. The other team is looked for from the moment you enter. A slot stays
  "?" until the game shows who is there.
- A stealth card while you see a hidden enemy, at any distance. Click it to target; Rogues can make
  the click cast Sap.

**The battleground**

- Timers for Arathi bases, Alterac towers, graveyards and mines, the Warsong flags (back after a
  capture, and a dropped one's return), the game start and the spirit healer. Ctrl-click announces
  one.
- Both Warsong flag carriers, with health, stacks and distance, the enemy carrier's also when he is
  out of sight (grey).
- The Arathi Basin estimate: win or loss, when, and the bases you need.
- A warning when an enemy opens a flag in Arathi Basin.

**The open world**

- The enemy players around you, with level, class, health and distance.

**Learned while you play**

Some numbers are the server's own, and OctoWoW publishes none of them. AutoPVP measures them quietly
and shows them only once your games have proven them; until then they are simply not on screen:

- which crowd control shortens which (diminishing returns), spell by spell;
- the spirit healer's clock, so the wave shows from the moment you enter;
- how long a dropped Warsong flag lies before it goes back;
- whether the map's flag places give the enemy carrier's distance;
- the Arathi Basin resource ticks.

## Settings

`/autopvp` (or `/abg`, `/aa`) opens the settings, also under AddOn Options: the page of the place
you are in, or else the first page.

- **AutoPVP**: what you queue for (each battleground with its teams, the arena with its type), Queue
  at login and Queue now, the pop alert and the minimap button.
- **A page for each place** (Warsong Gulch, Arathi Basin, Alterac Valley, Arenas, Open World): what
  happens when a match ends, and every frame and warning there, each with its own switch. *Rows
  show* picks what an enemy's row shows, *Racial cooldowns* which races' cooldowns, *Timers* which
  countdowns.
- **Sizes**, under each match's page: the enemy frame and the timer bars.

*Preview frames* shows that place's frames, from anywhere, so you can drag them where you want them
there.

The **minimap button** queues, leaves queues and switches the enemy frame, the stealth card and the
sounds of where you are. Right-click it for the settings.

| Command | |
| --- | --- |
| `/autopvp q` | Queue everything ticked; `q wsg`, `ab`, `av` or `arena` queues one |
| `/autopvp leave` | Leave your queues |
| `/autopvp efc` | Target the enemy flag carrier; `fc` targets yours |
| `/autopvp sap` | Sap the enemy on the stealth card, your target kept |

Key Bindings > AutoPVP: a key to target or focus enemy 1 to 5, and to target either flag carrier.

## DLLs it calls

- **ClassicAPI** (required)
- **NamPower** (required)
- **UnitXP SP3**: line of sight, and the search for the other team in arenas
- **SuperWoW**: a wider nameplate range while that search runs

## Install

1. Delete the `AutoBG` and `AutoArena` folders, if you have them.
2. Unzip the release into `Interface\AddOns`, so that `Interface\AddOns\AutoPVP\AutoPVP.toc` exists.
3. Restart the game.
