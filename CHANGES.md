# What changed in each release

Player-facing release notes for Direct Pawn Control (and the Camera Distance and Split Screen parts that ship with it), newest first. The same notes are on the [Nexus page](https://www.nexusmods.com/dragonsdogma2/mods/2690) under Logs > Changelogs.

For one line on every change in between, see [DirectPawnControl/CHANGELOG.md](DirectPawnControl/CHANGELOG.md).

## 0.9.184 (2026-12-17)

_Ladders for played pawns, a fixed shared minimap and quieter talks in co-op_

- A played pawn can now climb ladders, the same as the Arisen.
- Co-op: the keybind cards hide while someone stops the Arisen to talk, and come back when the talk ends.
- Co-op comes back about 2 seconds after a Ferrystone lands, instead of about 7.
- Co-op: the Arisen's movement now comes only from the keyboard or controller of the player who plays the Arisen, on every frame. A drifting second controller can no longer nudge the Arisen.
- Split screen: spoken lines of pawns and people are shown once across the whole screen at the bottom centre, as in solo, not squeezed into player 1's view.
- Split screen: the shared minimap keeps its land and roads when the game's option to turn the map with the camera is on. Before, only the icons were left.
- Split Screen is now version 0.2.4.

## 0.9.183 (2026-12-16)

_A fix for characters spinning round while aiming in split screen_

- Split screen: an Archer or Magick Archer pawn no longer spins round while aiming. It started once that player's view had turned about one and a half times round the same way.
- Split screen: the same fault is fixed for a pawn who chants a spell, or aims something they carry.
- Split Screen is now version 0.2.3.

## 0.9.182 (2026-12-16)

_A fix for freezes and possible crashes, targeting on one screen_

- Fixed a fault that could freeze the game, and may also have caused crashes, while anyone played a pawn. Alone, on one screen and in split screen.
- Split screen: two possible causes of an Archer spinning round while aiming are fixed (a controller that drops out, and something standing between the camera and the Archer).
- One screen, player 1 on keyboard and mouse: whoever plays the Arisen on a controller can pick targets again, and their attacks go to the marked target.
- One screen: the game now says when somebody's pawn is down, and which button picks another character.
- Reviving somebody with a Wakestone no longer walks the Arisen away from the player who controls them.

## 0.9.181 (2026-12-15)

_The crash notes setting works, tidier files_

- The "Crash notes for bug reports" setting works again: the file it needs was missing from the download. It is still off by default.
- Tidier comments in the script files. Nothing else in how the mod plays has changed since 0.9.180.

## 0.9.180 (2026-12-15)

_Played pawns get the moves the game kept for the Arisen (free spell aim, real grabs, dodge slow motion), a possessed caster's spell ring stays on a monster's parts, split screen feels much closer to solo for every player, and a fast-switching crash is fixed_

- A played Mage or Sorcerer aims spells freely with the camera like the Arisen: Flagration goes where you look, with the game's own spell camera.
- A played caster's big chant circle faces your camera and sits where the Arisen's does, instead of being seen edge-on.
- A played pawn's spell lock-on is measured from the pawn, not from the Arisen: monster parts near you stay selectable when he is far away.
- A played pawn grabs like the Arisen: a standing enemy is picked up, not pinned down every time.
- A played pawn's buttons follow that pawn's vocation, not the Arisen's: with an Archer or Magick Archer Arisen, R1 and the face buttons no longer fire skills on other vocations.
- A played Archer can use aimed bow skills with mouse and keyboard while holding aim, and Full Blast, Meteor Shot and Heavy Rain shake the camera or controller like the Arisen's.
- A played Thief's just dodge gives the Arisen's slow motion, and a played Fighter's Hindsight Slash dodge goes by your timing only, not by a pawn's dice roll.
- A played pawn's jump attacks, and the skills that allow it, can be steered with the stick like the Arisen's.
- A played pawn breaks out of a grab with the buttons, steers jumps in the air, gets the Warrior's counter by timing, and throws what they carry where you look, like the Arisen. An Arisen nobody plays can get out of a grab on his own.
- A played Magick Archer or Mystic Spearhand pawn (with a mod that allows those vocations) gets the game's crosshair and target rings.
- An Arisen nobody plays fights better: he aims his bow skills, steps out of attacks, guards as a Fighter and dodges as a Thief.
- Revive in battle: the Arisen drops what he is doing, runs over to the fallen person and revives them; if he cannot get through, he is brought over after a few seconds.
- Co-op: start it while playing a pawn and you keep that pawn. Player 2 gets the Arisen.
- Split screen: players 2-4 on an Archer get the game's crosshair in their own view, and their arrows land on it near and far.
- Split screen: when player 2, 3 or 4 plays the Arisen as an Archer, Magick Archer or Mystic Spearhand, the crosshair and target rings show in that player's view.
- Split screen: players 2-4 get the game's aim camera for bows, bow skills and spells, and their spell ring picks monster parts from their own place and view.
- Split screen: player 1 on an Archer pawn has his crosshair and aim zoom back (missing since 0.9.179).
- Split screen: players 2-4's cameras stop at walls and stay above the ground.
- Split screen: enemy health bars in every view, placed on their enemy in player 1's view, and one boss bar across the top of the whole screen.
- Split screen, side by side on a very wide screen: the game's HUD keeps its true shape in player 1's half, with a size slider.
- Split screen: players 3 and 4 have the game's full colours and contrast, and player 2's view no longer turns half black after a layout change.
- Split screen: speech and prompts over people sit above the right head in player 1's view in every layout, keep their shape and no longer run over the edge.
- Co-op: players 3 and 4 can take the Arisen too, when nobody else is playing him.
- Co-op: when a player's character goes down, co-op and split screen go on. You keep your character, anyone can revive them by holding the interact button, and you can switch to somebody else meanwhile.
- Split screen: players 3 and 4 get their pawn back after a far jump, let go of a pawn who died and left, and never share one with another player.
- Split screen: grass, animation and detail load around every player, not only player 1.
- Split screen: players can go far apart without losing their pawn. More than 100 m from the Arisen, the edges of your view turn violet and an arrow points back to him, because enemies may not react that far out. Hold D-pad down (or F8 on the keyboard) to teleport back.
- Split screen: the big map shows the other players and the pawns.
- Split screen sound: every player hears their own fight, however far apart you are (before, the sound came from the empty middle and both were nearly silent). Can be switched off under Picture and sound.
- Split screen: frame generation is turned off by itself during co-op and comes back after, and a safety guard lowers the other views' quality when graphics memory runs short.
- Split screen: player 2's camera works with a single controller.
- Pawn commands from a played pawn are that pawn's own: To me, Go, Wait and Help work around the pawn who gives them, with the gesture. In co-op, hold up on the D-pad for explore and hold down for a high five.
- Split screen: one shared minimap on the line between the views (the middle of the screen in a grid), with roads, pawns and every player's arrow in their own colour. A player who is off the map shows as a pin at its edge.
- Split screen: each view shows the other players' health and stamina over their heads, smaller the farther away they are.
- Split screen: players 2-4's skill palette looks like the game's own, and two-button skills show both buttons.
- Split screen: the button list of players 2-4 is the game's own for their character: it changes while climbing or carrying, and what can't be used right now is gray.
- Split screen: health and stamina of players 2-4 show lost health, low health and status effects, as the game's own bars do.
- Split screen: when a monster grabs or slams the Arisen, every player keeps their own view.
- Split screen: gyro aim in each player's own view, and their right stick turns the camera the way the game's does.
- Split screen: loot prompts and pickups show in the view of the player they belong to.
- Split screen: grass, light and shadows in one view no longer change when another player turns their camera.
- Split screen: the sun shines in player 2's and player 4's views too. Those views were darker and bluer than player 1's.
- Split screen: a party member nobody plays vanishes only in the view whose camera is right up against them, not in everybody's.
- Co-op: each player's D-pad words light up only for that player's own orders, also while somebody else plays the Arisen.
- An Arisen nobody plays no longer shakes your camera when he draws his bow.
- Fixed: a crash when switching characters quickly in co-op.
- Camera Distance 2.9.22 (in the "with Camera" download): the co-op bow zoom limit is off in split screen, so the zoom no longer pumps in and out when the other player walks into view; and no more errors in the log when a co-op pawn is lost.

## 0.9.179 (2026-12-06)

_Shared-screen co-op targeting for every player (flicks, kept targets, body parts, mouse too), free bow aim on a shared screen, pawn skills that feel like the Arisen's, played pawns sprint and leap like him, a smarter Arisen against big monsters, spell rings for played casters, split screen where everyone aims in their own view_

- Shared-screen co-op: the played Arisen targets like a played pawn, whoever plays him: a small dot in his player's colour on his target, flick the right stick to switch, tap R3 to keep a target (tap again to go back to automatic). The big rings stay for split screen.
- Shared-screen co-op: target a monster's body part. Hold R3 and push the right stick toward the part (several steps per hold); the target never jumps to another enemy while you pick, and the camera ignores that player's stick until it is back near the centre.
- Shared-screen co-op, keyboard and mouse: DPC no longer uses the middle mouse button (it is the game's). Tap Alt to keep a target (or let it go), the mouse wheel switches enemies; hold Alt and roll the wheel, or hold Alt and move the mouse, to pick a part (the camera holds still while Alt is held).
- Shared-screen co-op: casting as the Arisen no longer zooms or vignettes the shared camera, and it no longer swings behind him when the spell fires. Every caster aims at their target, not along the shared camera, and keeps it to the end of the spell.
- Fixed: the played Arisen snapping round and running toward his target whatever the stick said (tapping sprint, sheathing, holding R2, or player 1's target while player 2 plays him). Every way DPC can lock him on was checked.
- Fixed: a kept target flicking on and off when the pawn turned away from it; it stays until it dies or is far away.
- A played pawn pays stamina for sprinting, like the Arisen (free in town as usual), and a sprinting jump is the Arisen's long flying leap.
- The Arisen's AI against big monsters: he steps around a large body instead of pressing against it, and picks the body part to hit the way pawns do, from the weaknesses his own skills can use (the wings of a fire-weak griffin first, then the head once it burns).
- The Arisen's AI as a caster: every spell he starts is cast (no more lost presses during a bolt), he mixes his spells, walks in to Flagration's reach before channelling it and keeps it on the target.
- The Arisen's AI as a caster against flying monsters: Salamander and the walk-in for Flagration work against fliers too, and spells that can't land are skipped.
- A played Mage or Sorcerer pawn gets spell lock-on rings while chanting, and can move the ring to another target mid-chant like the Arisen. In co-op every player's caster gets a ring on its target in that player's colour (in their own view in split screen); the Arisen keeps the game's own rings, whoever plays him.
- Split screen (early): each player's character walks, chants and aims in that player's own view, in every arrangement; player 1's camera no longer turns player 2's spells, and player 2's spells lock on to what he sees.
- Split screen: with player 2 on the Arisen, player 1's view stays on player 1's pawn, and each player's right stick turns only their own view.
- Co-op: player 2 on the Arisen walks where his stick points at any tilt (a half push used to walk him along player 1's camera).
- Co-op: player 1 keeps keyboard and mouse (plus the controller he started with); every keyboard key is player 1's, and player 2 can take the Arisen even when player 1 is on keyboard only. F7 marks a character for player 1, F6 takes it.
- A tapped sprint (Sprint option "press once") keeps a played pawn sprinting while the stick is pushed, like the Arisen.
- Crash notes for bug reports: a new setting (off by default) that keeps a short note of what DPC was doing if the game closes unexpectedly.
- Both players on pawns: player 1's pawn gets a target and the target dots show.
- Co-op keyboard: Ctrl lights player 1's skill palette (left and right Ctrl both work); player 1's button prompts and his card follow the last device he used, keyboard or controller.
- A played pawn loots every piece of a big monster's loot (each press takes the next glowing piece), skips a corpse with nothing left, and prefers an item lying nearby over a corpse.
- Any played character keeps the HUD awake.
- Shared-screen co-op: no game nameplate or vocation icon over a played character.
- Shared-screen co-op: each player's ring shows what his shot goes to. When the game picks a target by itself (an animal, a far harpy), the ring follows it; an animal gets a ring only when the game picks it. A ring fades out over about a second when its target goes, instead of vanishing.
- Shared-screen co-op: target flicks feel human. Fast repeated flicks all count, small flicks are no longer lost, nothing falls in a gap between a flick and the camera, and a flick at the end of the row no longer wraps round to the other side.
- Shared-screen co-op: a full flick switches target as soon as it reaches full, even while held; holding the flick out then hands the stick to the camera after a moment, easing in (both adjustable, and it can be switched off).
- Shared-screen co-op: R3 no longer snaps the camera behind anyone while players pick targets or parts.
- Co-op joining: player 1 keeps the controller he last used as well as keyboard and mouse; player 2 joins with a short L3 + R3 hold and gets the controller he pressed it on.
- Both players on pawns: player 1's flicks, R3 and part picking come from his own controller, and every player can pick body parts.
- Camera Distance 2.9.21 (in the "with Camera" download): in co-op, when the ground behind pushes the camera in, it tilts to look further down until it is free (then eases back); if it is still blocked at its limit, the view widens a little instead. No crane in split screen, and the lens vignette fix also holds while spells are cast.
- Shared-screen co-op, Archer and Magick Archer: holding aim is free aim where his body faces, never a snap to a target or the camera. The left stick turns the aim, the shot on release and skills fired from aim go where he points, and his ring fades while he aims. Solo play and split screen keep the game's own aiming.
- Shared-screen co-op: the played Arisen keeps his target ring through a spell (it no longer vanishes when the spell fires).
- Co-op: targeting works the same for every player, whichever character they play and whatever slot it is in.
- Controller: hold L1 and click L3 again to go on to the next character, without letting go of L1 between switches.
- A played pawn's skills feel like the Arisen's: a lone skill starts as fast as his, both buttons of a two-button skill together give that skill, and a second button pressed after the first skill has started is ignored, as in the game.
- Player 1 on keyboard and mouse sees his own key (F) on his pawn's loot and gather prompt, not a controller button.

## 0.9.178 (2026-11-26)

_No freeze on leaning / bathing pawns, Ferrystone crash fixed, co-op comes back after Ferrystones, clearer co-op controls and menus_

- Fixed: taking over a pawn that was leaning on a wall, sitting or bathing in the hot spring could freeze the game, in single player and co-op; the pawn now stands up first.
- Fixed: a crash when using a Ferrystone while playing a pawn, or just after switching back to the Arisen. DPC lets go before the teleport (no camera glide or slow motion) and you can take control again after landing.
- Co-op comes back by itself after a Ferrystone, cutscene or loading screen, with every player on the character and controller they had (on by default; ending co-op yourself ends it for good).
- Co-op: Ctrl+F6 with player 1 on a controller keeps that controller for player 1 (it gave player 1 none, so the Arisen could only move); from keyboard and mouse player 1 stays on keyboard even right after using a controller.
- Co-op: player 2 on the Arisen plays him with the game's own controls (he used to walk the way he faced and turn on his own); player 2 can turn the shared camera in every arrangement, both players on pawns included.
- Co-op: whoever opens a menu drives it. Player 1's Options or touchpad (map) opens his; a menu player 2 opens, or gets from a Rift, a shop or a talk while he plays the Arisen, stays his. Pressing buttons in the other player's menu shows who controls it.
- Co-op cards: a row at the bottom middle by default again, and player 1 gets a card on a shared screen (split screen keeps the game's HUD for player 1). Player 2 on the Arisen gets the Arisen's card and bars; every card shows its own player's controller buttons; the own-spot layout shows player 1's card.
- Fixed: the Arisen's climbing camera held the view on him when you took a pawn while he clung to a monster, so switches looked cancelled.
- A played pawn's stamina refills after a sprint (the sprint flag could stay on with the stick at rest).
- The mod is now DirectPawnControl.lua plus a DirectPawnControl folder of parts in reframework/autorun; manual installs need both (Fluffy installs both).

## 0.9.177 (2026-11-26)

_Native combat feel for played pawns, split screen (early), co-op player cards, clearer settings_

- Played pawns now read their own attack and skill state the way the Arisen does, so the game's own cancels and combo checks work for every vocation, modded ones too. A Mage or Sorcerer pawn cancels a chant with L2 / LT natively.
- Fixed: a pawn you play aimed its attacks and skills (Blink Strike and others) at enemies near the Arisen instead of the ones in front of you; the game measured its lock-on from the Arisen.
- Fixed: a pawn you play could not loot, gather or pick anything up (broken in 0.9.176).
- A pawn you play can loot dead bandits and other hostile people, not only monsters.
- Controller rumble comes from the pawn you play, not the Arisen.
- Fixed: the screen could drop you back to the Arisen for a moment during some fights (a level-up or event was taken for loading).
- While you play a pawn, the Arisen no longer shows or uses his own loot / talk / examine prompts.
- Revive with a Wakestone from your pawn: on a dead person who can be revived, your pawn's prompt says so; press twice and the Arisen comes over and does the game's own revive (out of battle; needs a Wakestone or Forgery).
- Your pawn's interact prompt is in your player colour, shows your button and says "Open chest" on chests.
- Numpad 7 (warp all pawns to you) also brings the Arisen while you play a pawn (switch in the co-op settings).
- Co-op: every player's pawn can loot, open chests, gather and pick up with their own Interact button.
- Co-op: each player's D-pad (skill button held) uses their own healing / stamina item (own bag first, then the Arisen's) and the lantern, also for a player on the Arisen.
- Co-op: one card per player: title bar in their colour, health and stamina, and the skills on their own buttons in fixed spots shaped like the controller (the card stays the same size when the skill button is held). Cards stack at the side of the screen, off the characters, with bars in the card and over each character; everything can be switched, and player 1 can have a card too.
- Co-op: the game's own health bar under a played pawn's name is hidden, so there are no double bars; each player's bars sit over their character.
- Co-op: D-pad items need the skill button held, as in the game; a plain D-pad tap gives the pawn order (Go / Come / Wait / Help) to the AI pawns, who answer aloud.
- Co-op: player 1 can have the same card as everyone else instead of the game's HUD (the game's skill palette, gauge and order cross are hidden then); on keyboard and mouse the card shows your own keys.
- Co-op: fixed player 2's controller also moving player 1's character when player 1 played a pawn on keyboard and mouse and player 2 had the Arisen.
- Co-op: when co-op ends, player 1 stays on the character he was playing.
- Co-op: with player 1 on keyboard and mouse, the button prompts stay keyboard prompts when another player uses a controller.
- A Mage you play puts her boons and support spells (Holy Affinity, the healing spot, the party heal) on the ally you look at, players and AI pawns alike.
- Settings: the main choices are at the top as rows of buttons (co-op camera, camera turning, two controllers, the Arisen while you play a pawn, switching characters); the rest is in folders named for what they hold, and the co-op folder is split into both cameras / shared screen / split screen.
- Co-op: started with Ctrl+F6 from the keyboard, the first controller anyone touches becomes player 2's (L3 + R3 on another adds players 3 and 4).
- Co-op split screen, early release and off by default: every player gets their own view (two, three or four players; side by side, stacked, across or a grid), their own camera on their right stick and their own Camera Distance preset; player 1 keeps the game's HUD fitted to his view. Turn it on with Split screen (early) in the co-op camera row. Not finished: enemy health bars, brightness of views 3 and 4, shadow pop-in. Built on guitarguy1104's DD2CouchCoop.
- Camera Distance 2.9.20: ultrawide screens no longer get a dark circle closing in at the edges (the lens vignette is scaled to the screen width; can be set to the game's or off).
- Camera Distance 2.9.20: player 1's off-screen marker shows again when player 2 plays the Arisen.
- Camera Distance 2.9.20: its presets can be used by other mods (each split-screen player can pick one).

## 0.9.176 (2026-11-23)

_No freeze when taking a leaning pawn, chant cancel, clean take-over_

- Fixed: taking control of a pawn leaning on a wall (taverns, inns) could freeze the game, at once or when switching back to the Arisen. The pawn now stands up first and the take-over follows a moment later. Same in co-op.
- Fixed: a Mage or Sorcerer pawn you play can cancel a chant with the cancel / sheathe button (L2 / LT), as the Arisen can.
- Fixed: a pawn you take control of could keep running toward wherever its AI was heading, ignoring the stick. Its current AI action now ends when you take over.
- Settings changed by a test plan (developer tool) no longer stay saved after the session.

## 0.9.175 (2026-11-23)

_Pawn skills work with Dullahan installed_

- Fixed: with Dullahan installed, a pawn you play could not use skills from a different vocation than the Arisen's while the Arisen stood idle with his weapon away. Dullahan's Rearmament option cancelled them; the mod now pauses that option while you play a pawn and turns it back on when you return to the Arisen.
- When a pawn's skill does not start, the log now says why (stamina, weapon away, or a skill added by another mod) and which skill mods are loaded.

## 0.9.174 (2026-11-23)

_Option to send what your pawn loots to the Arisen's bag_

- New option under Features: "what the pawn picks up goes into the Arisen's bag". Off by default, so the pawn who loots keeps the items, as before. With it on, corpses, chests, gather points and dropped items your played pawn picks up go into the Arisen's bag, the way looting works in the base game. Other mods can switch it too (pawn_loot_to_arisen, see API.md).
- For mod authors: API.md lists the settings other mods commonly change for a session, including the camera transition style and its sliders.

## 0.9.173 (2026-11-22)

_Other mods can switch who you play, a keyboard on / off switch, every key can be cleared, pick each player's colour_

- For mod authors: DPC_API 1.2 adds possess(character or slot) and release_pawn(), which switch who player 1 plays the same way the take-control key does. They return true or nil plus a reason and never throw. A mod that takes over the camera follow now also keeps DPC's switch transition off the camera. See API.md in the source.
- New "Keyboard shortcuts on" switch under Controls: untick it to use DPC from the controller only (controller combinations keep working).
- Every key under Controls now has a Clear button, so you can free a key (the number pad, say) for another mod without rebinding it.
- Each co-op player can pick their colour (target circle, glow, off-screen marker) under Couch co-op > Player colours, with a Preview button. New default order: cyan, white, green, magenta, red, gold. If you never changed the colours, players 1 and 2 move to cyan and white.
- White now glows a steady white.
- Camera Distance 2.9.19 (in the "with Camera" download): off-screen markers in each player's chosen colour.

## 0.9.172 (2026-11-21)

_Couch co-op for up to 4 players that just starts, any character per player, aiming on by default, a calmer co-op camera, played pawns sprint, bow skills that just work_

- Joining co-op just works: whoever plays the Arisen keeps what they play on (keyboard and mouse, or their controller), and a friend holds L3 + R3 on another controller for half a second to join. Players 3 and 4 join the same way. Ctrl + F6 starts co-op from the keyboard. Holding L3 + R3 for 3 seconds leaves.
- A joining player takes the next character: one you just pointed at with the selection arrow, else the Arisen if you are on a pawn, else the selected pawn. Each player's take-control combination goes to their next free character, the Arisen included; both players can be on pawns while the Arisen fights on his own.
- Who is who: each player's character glows in their colour (player 1 amber, 2 light blue, 3 green, 4 violet) and keeps glowing while they play it (a tick per player). A player who leaves flashes red. Each player gets a target circle and off-screen marker in their colour, their own bars and skill list, with their own controller's button names.
- Aiming and targeting on by default: tap R3 to keep a target, flick the right stick to move to the next enemy on that side, hold R3 to take player 1's target. A kept target stays beyond lock-on range, and big monsters are picked from the edge of their body.
- Every player's right stick turns the co-op camera (a slow push; a quick flick switches target), with a tick per player.
- Two controllers, rumble for player 2 and co-op resuming after loads and cutscenes are on by default. A controller that sleeps or reconnects no longer breaks co-op. Sounds no longer go quiet when the camera is pulled back.
- In the Rift the normal camera returns and the co-op markers hide; co-op carries on when you come back out.
- Pawn Tactical Wheel (if you use it) no longer pops open when a co-op player presses L1 + R3; its keyboard key still works.
- A pawn you take over no longer finishes walking to wherever it was going first, for every player.
- A played pawn keeps sprinting while you hold sprint, like the Arisen.
- Bow skills just work (on by default): special arrows are not used up while you play a pawn, and a played Archer who has none of one kind is quietly given one that weighs nothing for its carrier. Spiral Arrow and Heavenly Shot fire from the hip for player 2's Archer too.
- Keys straight to a character: Ctrl + F1 the Arisen, Ctrl + F2 / F3 / F4 pawns 1 to 3.
- A downed party member gets the game's own chime and flash, as when you play the Arisen.
- A tidier settings window: the choices that change how the mod plays at the top, co-op next, everything rarely needed folded away.
- Coming from 0.9.170 or older, settings start from the new defaults once; your key and controller bindings are kept and the old file is saved next to the new one.
- Fixes: no "Gather / Use" prompt at riftstones for a played pawn; other players' controllers can no longer move the Arisen in co-op; player 2's skill list could leave a broken window; test enemies could stay unkillable after a load.
- Camera Distance 2.9.18 (in the "with Camera" download): a calmer co-op camera for any number of players, aimed at the middle of everyone; it climbs with you, cranes up against walls, eases off in caves and returns to normal in the Rift. Edge markers in each player's colour. Your own camera settings are kept when upgrading; only the co-op settings start fresh.

## 0.9.170 (2026-11-20)

_Two-controller co-op, the pawn feels like the player, mod API_

- Couch co-op on two controllers: player 1 can play the Arisen on a controller too. With co-op off, player 2 holds L3 + R3 (both stick clicks) on their controller to join; either player holds L3 + R3 for 3 seconds to end co-op. Two PlayStation controllers, or a PlayStation and an Xbox controller, both work.
- The Arisen now follows the controller you last moved with, as the game intends. Before, a controller that went off or a second one left connected could leave the Arisen ignoring the controller in your hands while the keyboard still worked.
- While you play a pawn, sound treats it as the player: its voice settings, loudness by distance from the camera, and echo / ambience follow it.
- Skills that slow the world for the Arisen (Riotous Fury, for example) now do it for a played pawn too.
- Mod API for other REFramework mods (_G.DPC_API): who is played, events when control changes hands, and claims for camera mods. See API.md in the source.
- Off by default, not fully tested yet: co-op aiming for both players, co-op starting again after loads, rumble for player 2 (thanks joseau11).
- Camera Distance 2.9.9 (in the "with Camera" download): in co-op the camera also pulls back a little when player 2 runs ahead, and the off-screen marker hides while a menu is open.

## 0.9.169 (2026-11-19)

_Camera transition, slow motion and glow when control changes hands_

- Switching characters now has a camera transition: the camera pulls back so both characters are in view, the action slows for a moment, and it glides in behind the one you now play. Full speed returns just before the camera lands.
- Whoever you take over lights up with one of the game's own glows until the camera settles (Pawn lift by default; Revival, Can interact, Riftstone, Summon, Healing, Astral or none).
- New "Switching characters" settings near the top: camera style (Instant, Establish, Bird's-eye, Custom), slow-down, when full speed returns, and the glow.

## 0.9.168 (2026-11-19)

_Aim-camera crash fix; hip shots keep their target; the Arisen gets his own lock-on_

- Fixed a crash that could happen while playing an Archer pawn, when the camera switched into the bow aim view.
- Archer pawn: arrows and skills shot from the hip (without holding aim) no longer turn away from the monster; they home in on what you look at, as the Arisen's do.
- While you play a pawn, the Arisen now keeps a lock-on of his own for his fights, so his targeting and yours no longer interfere. New option "Give the Arisen his own lock-on while a pawn is played", on by default.

Releases before 0.9.168 are in that change log only.
