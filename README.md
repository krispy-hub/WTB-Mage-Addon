# WTB Mage

A WoW Forever addon for Mages selling portals.

When someone in say, yell, a chat channel, or whisper says they want to buy a
port (for example, "WTB port to Ironforge"), a popup appears asking whether to
invite that player. Click **Invite** to invite them to your party, or
**Dismiss** to skip them. If more requests come in while the popup is open,
they wait in a queue and are shown one at a time.

## Install

Copy the `WTBMage` folder into your WoW `Interface/AddOns` folder, then log in
or type `/reload` in game.

## Commands

- `/wtbmage test` shows a test popup so you can check the layout.
- `/wtbmage on` and `/wtbmage off` turn chat watching on or off.
- `/wtbmage sound on` and `/wtbmage sound off` turn the alert sound on or off.
- `/wtbmage reset` moves the popup back to the center of the screen.
- `/wtbmage` shows the current settings.

The popup can be dragged to a new position, and the position is saved.
Popups expire after 90 seconds if you do not answer them. Chat watching only
runs on Mage characters; the test popup works on any character.
