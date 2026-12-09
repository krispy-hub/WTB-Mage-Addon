# WTB Mage

A WoW Forever addon for Mages selling portals and conjured water/food.

## Invite popup

When someone in a monitored chat asks for a port or consumables, a simple
popup appears for 20 seconds with just their name, their location when it can
be known, for example Orgrimmar (General), your zone for
Say/Yell, guild roster zone for guildmates, otherwise Unknown (Whisper), and what they
said. Click **Invite** to invite them or **Dismiss** to skip them. Extra
requests queue up and show one at a time. The popup alert sound plays the
ready-check sound when a popup appears; it can be turned off in Settings.

Buyer combinations only, for example wtb port, wtb tb, lf tb port, lf uc
port, wtb org, need port, looking for a portal, or wtb water. Buyer intent
is wtb, lf, need, looking, or buying, plus a service word (port, portal,
water, food, conjured, bread) or a destination city. Other mages advertising
ports have no buyer intent, and seller words (wts, selling, available,
offering) never trigger it. The popup has a Who button: clicking it runs a
/who lookup and replaces the location with their actual zone.

## Main window

Type `/wtb` to open the main window. It has three tabs so the display and the
settings stay separate:

- **Overview**: total net gold, total gold with Portals and Consumables
  sub-lines, total expenses, and the announce earnings controls (Say, Yell,
  Guild, Party, Raid, Trade, or General).
- **Settings**: monitor chat master toggle, per-channel toggles (Say, Yell,
  General, Trade, Guild, Party, Raid, Whisper, other channels), popup alert
  sound, auto-invite toggle with keyword (default `inv`), Rune of Portals
  cost, test popup, and reset totals (click twice to confirm).
- **Log**: every recorded sale, expense, and portal cast, newest first.

Totals and settings are saved between sessions and only reset when you use
Reset totals.

Auto-invite works whenever its own toggle is on, even if the Whisper channel
toggle is off. When the keyword is `inv`, a whispered "invite" counts too.
The game blocks addons from sending an invite straight from a whisper event,
so the keyword brings the invite popup up immediately and one click on Invite
sends it. The Overview tab shows monitoring, class, auto-invite state, and
the last whisper or request the addon saw, with what it did about it.

## How sales are recorded

- A completed trade where the other player gave you money is recorded as a
  sale. If conjured water/food was in your side of the trade it counts as
  consumables, otherwise it counts as a portal sale.
- Casting a Portal spell logs the cast and adds the Rune of Portals cost to
  expenses, unless your rune count did not drop (for example, a talent removed
  the reagent). The rune cost is editable in Settings and updates
  automatically when you buy runes from a vendor.
- Portal rune expenses only count while monitoring is on, so free portals
  for friends or guildmates do not skew your net. Unrelated gold trades are
  also ignored while monitoring is off.
- Missed a sale? Add it manually with `/wtb add portal 1g` or
  `/wtb add consumables 50s`.

Example: a 1g Orgrimmar port with an 18s rune reads as total net gold 82s,
total gold 1g, portals 1g, consumables 0g, total expenses 18s.

## Install

Copy the `WTBMage` folder into your WoW `Interface/AddOns` folder, then log in
or type `/reload` in game.

## Commands

- `/wtb` opens or closes the main window (`/wtbmage` and `/wtbport` also work).
- `/wtb test` shows a test popup.
- `/wtb on` and `/wtb off` turn monitoring on or off.
- `/wtb log` opens the window on the Log tab.
- `/wtb status` prints class, monitoring, channels, auto-invite, and sound.
- `/wtb debug` toggles debug prints explaining why port, water, and whisper
  messages did or did not trigger.
- `/wtb announce` posts earnings to the selected chat.
- `/wtb add portal 1g` / `/wtb add consumables 50s` records a sale manually.

Chat watching, auto-invite, and sale tracking only run on Mage characters.
The window and test popup work on any character.
