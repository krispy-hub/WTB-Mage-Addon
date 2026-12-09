# WTB Mage

A WoW Forever addon for Mages selling portals and conjured water/food.

## Invite popup

When someone in a monitored chat asks to buy a port or consumables (for
example, "WTB port to Ironforge"), a popup appears for 20 seconds showing the
player, the channel, their message, the destination if they named one, and
their location when it can be known (nearby for Say/Yell, the zone for General
chat, in a city for Trade chat, guild roster zone for guildmates). Click
**Invite** to invite them, **Dismiss** to skip them, or **Who** to put a
`/who` command for them in your chat box. Addons cannot send `/who`
automatically, so that last step needs your Enter key. Extra requests queue up
and show one at a time.

## Main window

Type `/wtb` to open the main window. It shows:

- **Total net gold**: total gold earned minus expenses
- **Total gold**: portal income plus consumable income, with a line for each
- **Total expenses**: Rune of Portals costs from portal casts
- **Rune of Portals cost**: editable (for example `18s`), and updated
  automatically when you buy runes from a vendor
- **Announce earnings**: pick Say, Yell, Guild, Party, Raid, Trade, or
  General, then post your earnings to that chat
- **Monitor chat** master toggle, plus per-channel toggles for Say, Yell,
  General, Trade, Guild, Party, Raid, Whisper, and other channels
- **Auto-invite** toggle with a keyword (default `inv`): when someone whispers
  you that keyword, they are invited automatically
- **View log**, **Test popup**, and **Reset totals** (click twice to confirm)

Totals and settings are saved between sessions and only reset when you use
Reset totals.

## How sales are recorded

- A completed trade where the other player gave you money is recorded as a
  sale. If conjured water/food was in your side of the trade it counts as
  consumables, otherwise it counts as a portal sale.
- Casting a Portal spell logs the cast and adds the Rune of Portals cost to
  expenses, unless your rune count did not drop (for example, a talent removed
  the reagent).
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
- `/wtb log` opens the transaction log.
- `/wtb announce` posts earnings to the selected chat.
- `/wtb add portal 1g` / `/wtb add consumables 50s` records a sale manually.

Chat watching, auto-invite, and sale tracking only run on Mage characters.
The window and test popup work on any character.
