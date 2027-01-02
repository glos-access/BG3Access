# Combat

Design for turn-based combat with the keyboard. Agreed 2026-11-20. The user-facing design is
copied from WH40KRTAccess (`src\RTAccess`), which went
through several rounds of blind-player feedback; the BG3 data and commands were confirmed in a
live Nautiloid fight (probes `probes/probe-combat.lua`, `probes/probe-aim.lua`). This supersedes
the controller-era `combat-support-research.md`.

Nothing here drives the mouse. Every action goes through the game's own view-model commands or
the native task path already used by world navigation.

## Model

- Exploration stays the default layer in combat. The cursor and scanner keep working.
- Tab enters the HUD, a graph screen with stops: Status, Actions, Party, Combat, Gauges. Tab
  cycles stops (the graph's group cycling); Escape, or Tab past the last stop, returns to
  exploration and says so.
- Speech: anything caused by a key press interrupts. Automatic speech (turn changes, combat
  log) queues and is spoken in arrival order.
- Visual parity: say only what a sighted player can see. Health the game hides is "health
  unknown".

## Action bar (Tab screen)

The screen mirrors the game's bar left to right (agreed with the player 2026-11-20; layout in
"The game's action bar" below). Stops, Tab / Shift+Tab: Character (portrait, character sheet,
level up while the game offers it, movement), Weapons (equipped weapons, weapon set, dual wield, light source), Actions, Resources
("1 of 2 left", in words: a German voice read "1/1" as a date; click = the game's filter,
and the filtering row adds "filter on", said again under the cursor when Enter switches it;
the reactions follow as rows, on or off: a reaction is spent like a resource, and a part of
their own was one more Tab for two or three rows, the player's wish of 2026-12-18), Sections (the tabs; Custom is where 1–0 work; listed only while a section
is picked, to show all again: with all shown, Ctrl+Up/Down already jumps between the bars as
zones of Actions, and the stop was a second way to the same place, heard 2026-12-18),
Turn and rest (End turn, Cancel end turn, Flee, turn-based mode, rests, camp: only what the bar
shows), Turn order. The bar's own options (the lock and the rows) are left out: the rows only
change how many icons are drawn, and the lock only keeps a mouse from dragging slots. Labels are the game's: tab names, button
tooltips, input-event captions with their shortcut. Every button runs the command its click
runs in HotBar.xaml.

Actions is one stop with a zone per bar section in the bar's order (Common with the side bar,
Class, Items, Passives, Custom); arrows run through all, Ctrl+Up/Down jump between sections and
say the section's tab name. The Custom zone stays even when empty (drop target).

Number keys (2026-12-18). The game's number keys (`UISelectSlot1`..`12`: 1 to 0, Minus,
Equals) fire the Custom bar's first row. Its grid fills down each column first (LSGrid,
Orientation Vertical, two rows on the keyboard), so key k is slot (k - 1) times the rows
(`Bar.Height`): key 2 is slot 2. The first build counted the slots along the row, and an action
asked onto 3 came to 2 (2026-12-18). A sighted player fills that bar by dragging; a drop ends
as a request in the server's hotbar system (`esv::hotbar::System`, `AddSlot` and `RemoveSlot`,
mapped in the extender). So no drag is played here: Backslash on an action (the key left of
Enter, # on a German board and * on a French one; SDL reports it as BACKSLASH or, on some ISO
boards, NONUSHASH, and both are taken), then a number key, and the server
(`a11y-world-server.lua`, `M.hotkey`) asks the system to put that action on the key's Custom
slot. What held that key is removed, and so is the action on any other key: it moves, as a
drag moves it, and is not copied. The add is asked first, and the removals only once the key
holds the action, so an add the game refuses leaves every key as it was (until the review of #5
both went into the queues at once, and a refused add left the key empty). An action already on
the key is not asked again. Backslash
then Backspace takes the action off every number key. The wait for the number ends after five
seconds, and on a change of screen or character, saying nothing; until the review of #5 it had
no end, and a number key ten minutes later, or on the next character's bar, was still taken.
The request names the character whose bar is read, not the world layer's own, which is not
read again while the bar is open (after F2 it named the one selected before). The keyboard's
bars are told from the pad's by `Bar.Controller`. The filtered and variants views (`SingleHotBar`) have no bar index
the server knows, so Backslash is not offered there.

Everything the client sends is checked on the server before it reaches the game's queue: a
whole key number from 0 to 12, a key within the Custom bar's columns (`Bar.Width`) and a slot
within its size, a bar and slot the character has, a slot that holds an action. The client
names the action too (a spell's PrototypeID, a passive's PassiveName, an item's uuid: the
strings the server's hotbar element holds in `SpellId.Prototype`, `Passive` and `Item`), and the
server takes it where it now sits on that bar, since a bar repacks when a potion is used up. An
action it cannot find there by that name is refused, and the player hears it was not found and
no key changed. Until the review of #5 the slot asked for was taken instead, and the answer said
the name that was asked for over whatever the slot held; a passive, with no PrototypeID, was
never named at all. The answer names the action the server placed, and the client says the
name it asked for only when the two agree. Each request carries a count the answer
echoes, so two keys asked in quick succession are each answered with their own action. The
answer is said only once the Custom bar shows the change, looked at every ten ticks for about
two seconds at most for the add and as long again for the removals. A refusal is said with its
reason where the player can act on it: an action not found on its bar, a key past the Custom
bar's columns (the bar's name, then "no slot for key 8"); every other one as the game not taking it. The bar's lock does not stop it. Tried first as a one-off on a test
character: taken at once, key 1 then readied Jump in the world; placing and taking off heard
for a spell, a potion and an item on keys 1, 2 and 5. Each action on a number key names it on
its own bar too ("key 1"), as the answer names it: Minus and Equals by the key's printed sign
where the player's layout prints another one there (ß on QWERTZ), else by their word.

The bar's lock (`PlayerCharacterProperties.HotBarUnlocked`,
`LockHotBarCommand`) is not on this screen. In HotBar.xaml it gates only the mouse's drag
behaviour (`DragGameObjectGridBehavior.AllowDrag`); whether the commands check it too is not
known. If they refuse while the bar is locked, the move unlocks it, moves the slot and locks it
again, so the bar stays as the player left it: a locked bar keeps a resting palm on a touchpad
from dragging slots away unheard, and the keyboard player never needs it open otherwise.

Per slot, in this order (RTAccess `ActionBarNodes.cs`):

1. "unavailable", only when it is
2. name
3. the game's reason it cannot be used, in its own words; where it gives none, what the slot lacks
4. cost: action / bonus action / reaction, spell slot level
5. range
6. uses left, cooldown, concentration
7. "has levels" for spells that can be cast at higher levels
8. "key Z"

What the action aims at ("targets a creature", "area") is not said: the game's bar shows neither a
word nor an icon for it. The words were ours, read from `TargetingType`, and wrong for area spells
such as Grease, whose kind is "Target" too (2026-12-28).

The game's reason is not on the slot but on its tooltip (`UnavailableReasons`). The pad's wheel has
the game make one for the slot under the stick (`CreateFocusedTooltipDataCommand`, read from
`FocusedSlotTooltipData`), and the keyboard's bar has the same command: it is run for the one slot the
cursor lands on, the lines are read and the tooltip is taken back. The line of an unavailable action
therefore waits for one more read of the bar: the game has the tooltip ready in the update after the
command (read live 2026-12-28: "Darf nicht bedroht sein." on Hide). The list is empty where only an
action or a spell slot is lacking, which our own words say. Not yet heard; each answer is traced as
`unavailable <name>: lines=N`. A slot of the wheel
reached with the d-pad, not the stick, and a variant in the fly-out say only what they lack.

Space opens the game tooltip in the existing tooltip reader. Enter readies the action; on an
unavailable slot it speaks the reason. Backspace opens and closes the level rows after a
spell that can be cast at higher levels.

Toggleable passives stay focused on Enter. The reader uses the game's slot IsActive
value for the initial state and speaks changes on refresh. I is an alias for Enter
in the world, including when aiming.

A spell with variants (Knowledge of the Ages, Chromatic Orb) readies nothing when clicked: the
game shows its variants on the bar where the actions were (HotBar.xaml
`IsShowingAContainerWithVariants`, the `SingleHotBar`), the keyboard's half of the two-step deck
the pad opens as a fly-out. Enter clicks it as any slot, the bar stays open, and the cursor
lands on the first variant once the game lists them; nothing more is said, the spell's name is
in each variant. Escape there is the deck's own close button (`CloseFilterBtn`), and the cursor
lands on the spell again. Until 2026-12-09 the click closed the bar as if the spell were
readied, "Aiming Knowledge of the Ages" was said, and the variants had to be found by Tab.
Such a spell is known by its own `SpellVariants` list (Knowledge of the Ages: 5, each variant
none), traced as `variants <name>: N listed`. The open deck is no sign of one: it is still open
when a variant is pressed, and the first build, which took it for one, kept the bar open on
every variant and put the cursor back on the first instead of aiming (2026-12-09).

## Targeting

Readying an action returns focus to exploration and announces it: "Aiming Claws". Readying
another action while aiming announces the new one.

The mod says only what a sighted player can see; no tutorial hints and no reasons of its own.
Why an action cannot be used comes from the game (the preview's reason, the cursor text). It is
said first, before the hit chance, so a target that cannot be hit is known at the first word.

- Period / comma cycle enemies / allies; each entry adds the game preview:
  "Imp 2, 7 of 13 health, 4 m, 65% to hit, can kill, 1 of 3". The word the
  cursor shows under the hit chance comes after it, "Advantage" or "Disadvantage" (neither when
  both apply, as the cursor hides both then), in the game's own words; the reasons only in O. It had been left out, and a 20%
  ranged shot with an enemy beside the archer gave no hint why (2026-12-04).
  The preview is read once the game's preview task (`InputController.PreviewTask`, a
  `CharacterTask_Spell` with its `Spell` and `Target`) names the aimed creature and the readied
  action, or a variant of it, or a higher level of it (`RootSpellID`: Cure Wounds at level 2 is
  previewed as `Target_CureWounds_2`, and had no preview until 2026-12-09), on a later tick once
  a frame has changed none of the game's answer (`answerSettled` in the combat host). The game
  works the answer out in steps, one frame each: the task takes the target, then its firing
  spot, then a verdict from the flight drawn the frame before, from wherever that flight
  started; with a walk to the firing spot the route comes back and the verdict is given again.
  Read a tick after the task named the point, a jump said "Path is interrupted!" (a flight still
  launched at the old spot) and "Not enough movement" (the room check still to come), and the
  final answer was another each time; the aim-frames record of 2026-12-10, 48 aims, settled 3 to
  6 frames after each aim on the answer that then stood. So what is compared, frame by frame,
  is the task's target, result, firing spot, verdict, reasons and route, the cast's targeting
  and the flight shown, while the flight starts at the cast's start and, for a creature, the
  result names it; an answer still changing a second after the match is read as it stands and
  traced. The result's target is the firing-spot search: it names the new creature once the
  search is done, a spot found or not, 1 to 13 frames in. The second fight that day showed why
  it counts: Fire Bolt on the spider on its web stood two frames at "blocked, 55%" from where
  Gale stood, then the game found a spot up on the web and allowed it at 65%; "blocked" was
  said. An open route request (`PathId`) was counted as unsettled at first and is not: one
  stayed open 19 frames on an answer long final, and that ettercap was never said. Replayed
  over both fights (70 aims), every aim the game took was read on the answer that then stood.
  A spell with a projectile that finds its own way (Magic Missile: the second of its
  `Trajectories` has `ProjectilePath` Pathfind) shows the blocked straight flight, often still
  ending at the last target, until the way round is found, up to 0.23 s later (2026-12-27). The
  game says itself when that search is over: the preview's projectile step (0x141ee0b00) sets the
  flight entry's byte at +9 (`field_9`) from the search's result, and `CannotFindPath` when there is
  no way; for a flight that searches none it is true from the start. So "blocked" waits for it. A
  fixed 0.4 s stood in for it until 2026-12-28.
  The waits each part of the answer had before (whose firing spot, whose flight, whether the two
  agree, whose the HUD's task is) went the same day: in the 50 aims said under the settle rule
  none of them held an aim back, and the HUD task's own target was never once readable. Only the
  HUD tooltip's action is still checked, the HUD being a copy the settle rule does not watch. The numbers in `UIData` carry
  neither, and read a fixed 0.12 s after aiming they were at times the last target's: Command
  on Mari with the ranged attack's damage, Holy Flame with "Target cannot be self" and
  Lae'zel's main-hand damage (2026-12-05). After a second without it, "No preview for this
  target" is said and the game's task is traced in the combat trace (`log-<session>-combat-trace-<part>.txt`). A task that cannot be read
  counts as not naming it; the fixed wait that stood in for that case is gone (2026-12-07).
  The preview says what the game's cursor shows (`CursorText.xaml`), under its conditions: the
  hit chance only while `HitChanceDesc.ShowDescription` is on, "can kill", the attack of
  opportunity warning, the task's own lines, and "cannot be healed" with its cause. No damage:
  the game shows none on the cursor or the target. The target panel's hit chance and damage
  range are commented out in the game's files ("hidden as a test"; the Patch 8 files, which do
  not say since when, and the damage preview mods exist because no released version showed
  it), and the field behind them, `DamagePreviewWithResistances`, keeps the last damaging action's
  numbers: Hold Person said Healing Word's healing as "4 to 7 damage", and Healing Word "100% to
  hit" on every ally (2026-12-09). The action's damage is on its card (Space on the action bar).
- O: full breakdown, the row the target panel shows under the health bar while aiming
  (`TargetInfo.xaml`, `ModifiersPresenter`): each bonus and penalty by name, and each advantage
  and disadvantage with its reason. It also said the base chance, which the game shows nowhere,
  until 2026-12-10.
- Shift+Semicolon (Ö on a German keyboard, the key right of L everywhere; B + left trigger on the
  pad), Rogue Trader Access's threat key: who can attack the planned spot on their next turn,
  else where the character stands, by name and in turn order: "Melee: Andorn, Haseid. Ranged:
  Mari", or "No enemy can reach". The same check as the safe tock below, by name; the ranged
  half is the same estimate.
- The planned spot (Rogue Trader Access's "desired position"). In a fight, with an action
  readied or not (since 2026-12-06), where the cursor comes to rest (the pad's stick, W, A, S, D; since 2026-12-26 also
  beyond this turn's walk, for a spot a jump away; the path said tells which), where Home puts it on
  the scanner's object (since 2026-12-28, with no word more than Home's own), or where
  the first Delete plants a move is the planned spot. While it stands, a target's preview is
  the game's own answer from there, said as "From there": its targeting verdict (too far, out
  of sight, too high ...) and its hit chance with Advantage / Disadvantage, through the fork's
  `Ext.Navigation.ValidateFrom` and `GetHitChance`. One part the game takes from where the
  character stands, whatever the spot: the disadvantage of a ranged attack while an enemy other
  than the target threatens the attacker. `threatAt` asks that at the spot, by the game's own rule
  (2026-12-29); the aim log has it as `threat`. It goes when the character moves, the turn
  passes or the fight ends; resting the cursor on the character, or bringing it back there, gives it up. While it stands, places (a
  target's direction and distance, the scanner's) are said from it too. The game itself only ever
  previews from where the character stands or from the spot it would walk to first; the stick
  does not move that spot (logged 2026-12-05).
- The planned spot only answers; the click never goes from it. So Enter's question names the shot
  that will be made, from where the character stands or the game's firing spot, and is asked even
  with the question switched off when the last answer was "From there" (2026-12-26). At bare ground
  an action meant for a creature says "on the ground at the cursor"; the game allows it there.
- Each new planned spot is heard as sounds, no words (2026-12-06; heard in the grove fight of
  2026-12-07: the school sound where a goblin was in Ray of Frost's reach and none 1.5 m further
  east, the bow, the safe tock, and no tock on grease). First what
  the character could attack from there: with a spell readied, that spell's school; with a
  weapon attack readied or nothing readied, a drawn sword when a melee attack reaches an enemy,
  else a drawn bow when a ranged one does. Each is the fork's `ValidateFrom` from the spot plus
  `ProjectilePathFrom` for the flight. With an enemy picked for the readied action (the last one
  aimed at), the sound is for that enemy alone, until the turn passes
  or the character changes (readying an action keeps it, picked before or not); objects and allies looked at in between leave the pick (2026-12-26:
  20 spots in a row sounded for an enemy in the open while the one meant stood behind a wall).
  Then a short tock when no enemy can attack the spot on
  its next turn:
  none can walk within 2.5 m of it on its full movement (the game's path search from that
  enemy), and none has it within its walk plus its longest damaging spell or attack range with
  a clear straight line from where it stands now; and the spot is not in a hazard (fire, acid, a
  poison cloud: the world layer's surface check). The enemy half is an estimate: corners an
  enemy could step round are not checked, and an unread spell book counts as a bow. All
  eleven sounds are our own cues of at most 0.35 s, `combat/<name>.wav`, cut from the game's
  own (`tools/cut-combat-cues.py`, which names each source): the game's events, played by name,
  chose a variant at random, and the bow's plays nothing without a weapon switch the layer
  does not set. Every spot's answer is logged as `[combat] <seconds> reach {json}`.
- The flight from another spot (2026-12-27): where the exact spot is blocked, the game has the
  character take a free place beside it and shoots, so `flightFrom` (a11y-combat-host) asks the tiles
  within 0.75 m that can be stood on as well. The extender's check flies to the point the hover
  holds (`GetAimPoint`), no longer to one up to 0.6 m above it. Before, "From there, blocked" could
  be said where the game shot: 6 of about 100 aims. Our answer and the game's stand side by side in
  the aim log (`check`, with `beside`).
- A shot the game calls "Path is interrupted!" says what blocks it instead, from the game's own
  flight preview (the fork's `ClientSpellPreviewProjectilePath` on the cast entity): the creature
  or object in the way as "blocked by Spider Web", else "blocked", the metres to where the flight
  is cut off and how far up or down from the height the flight starts at. The name stood alone until 2026-12-10, and "Spinnennetz, 35%
  to hit" sounded like a state of the target, not what is in the way. No direction: the target's ping gives it. From a planned spot the
  flight is checked the same way, through the fork's `Ext.Navigation.ProjectilePathFrom` (the
  preview writer's own steps, from a given standing spot), and what blocks it is measured from
  the planned spot.
- With no planned spot, the preview names the game's firing spot when the game would have the
  character walk before acting, first, since the game's numbers are from there: "firing spot
  route 14.5 m, 2 m higher, 49% to hit ..." (the cast's CastStartPosition; the length is the
  game's walking route there, to compare with the movement left, else the straight line; outside a
  fight it is the preview task's own `PathDistance`, once its search is done and when it ends at that
  spot, since our route counts climbs there: 7.4 m said for 1.64 on 2026-12-11). The
  hazard that walk ends in or crosses follows it ("ends in Grease"), and the one it begins in
  ("begins in Grease") unless the same is named: slipping on the way ends the action uncast.
  That is where "Not enough movement" on a ranged attack comes from: the shot is blocked from
  here and the nearest free spot is beyond the movement left. In a fight, Enter on such a
  target plans the way there as Enter does for an enemy beyond reach with nothing readied: the
  first press says the game's refusal, the route to the firing spot, this turn's share of it and
  the hazard that share meets ("Not enough movement. firing spot route 15 m, this turn 9 m,
  6 m still to go, on the way: Fire, in 8 m"); the second walks that share, uses nothing, and keeps the
  firing spot as the goal said at the next turn. The walk lets the readied action go, since the
  game walks with nothing readied. Until 2026-12-20 Enter only said the refusal again (Gale's
  Fire Bolt and Wyll's Eldritch Blast on a spider up in its web).
- Enter after a scanner step uses the action on the selected creature (the world passes it on
  as `interactReview`, what I was until 2026-12-19); Enter after a move of the cursor uses it at
  the cursor. Backspace cancels targeting and otherwise opens the target's menu.
- An action with no target to choose (SpellType Shout: Blade Ward) is readied by the game all the
  same: it shows "Click to confirm" at the cursor (CursorText.xaml) and casts it from the character
  wherever the click falls. So readying it says "Confirm Blade Ward" (the pad page's words), the
  scanner aims it at nobody else, and Enter or I, wherever the cursor is, uses it on the character
  (2026-12-26: "Blade Ward on Astarion, 100% to hit" was said, and the caster got it).
- An object with hit points that the game lets be targeted (the scanner item's `targetable`:
  `Health` and `CanBeTargeted`, a barrel that opens too) is aimed at like a creature while an
  action is readied, and the game's preview answers for it (an area spell that strikes its target
  with an attack roll, Ice Knife, included). Enter with the cursor on a creature
  or such an object uses the action on it, not on the ground under it; an area or a ground-only
  action keeps the cursor's point. Enter goes the way I does (`useTarget`): a target not aimed
  at yet is aimed at first, and once the game's preview on it has come the action is used, or
  the game's refusal or "The game has not readied ..." is said and nothing is clicked (review
  of #49, 2026-12-16). A second Enter, or an I, while that preview is waited for uses the
  target once, not again when the preview comes; a preview that never comes for the target
  says "No preview for this target" and clicks nothing. Until 2026-12-15 I on an oil barrel
  said "No target" and Enter cast Fire Bolt at the ground. With nothing readied nothing
  changes: I on a barrel is still the world's interaction (`breakable` is as it was). Played
  on 2026-12-17 with Main Hand Attack: Enter on a Wooden Chest the scanner was on, and Enter
  on a Wicker Basket while the scanner was on a Vase (the aim moved, the click followed 38 ms
  later, the Vase was not touched). The refusal, "The game has not readied ...", the second
  press and the preview that never comes are tested offline only.
- An action used at the ground only, whose SpellFlags say it cannot target a character or an
  item (Jump), takes no creature as its target, and where the cursor rests is where it goes:
  no walking route and no planned spot there, but the game's own answer for that point once
  its preview is the action there ("Not enough space", "Target is too far!", else "can be used
  here", with "provokes attacks of opportunity" when the game warns of it (at a step to a creature
  the warning follows the answer, and only with a walk to a firing spot; in both cases it is read
  three updates after the answer, see "provokes attacks of opportunity" below); traced as "point
  preview"). Until 2026-12-09 a jump aimed at each spider said "No preview for this target" and
  every rest said the walking route. The answer is taken once it has settled (see "Targeting"
  above); until 2026-12-10 it was taken a tick after the match, and two jumps of seven said a
  passing verdict. Where the game takes no target at all (it empties the cast's target, likely
  beyond the jump's reach, and gives no reason), "No preview for this target" is still said: five
  such points on 2026-12-10, each about 4.6 m from Gale. Until 2026-12-10 the warning was left
  out: a jump that walked to its take-off spot out of an ettercap's reach drew its attack
  unannounced. A point beyond the jump's own reach is taken by walking to a take-off spot
  first (the cast's `CastStartPosition`), and the walk and the jump both come out of the
  movement: in place of "can be used here" the walk is said, by the game's route there, with the
  hazard it ends in or crosses, "walk 2.9 m, then jump, on the way: Fire, in 1.1 m"; the jump's
  own reach is not said (too many numbers, the player, 2026-12-20). Until then Gale and Wyll
  each walked about 3 m through a burning web to their take-off, caught fire, and had heard only
  "can be used here".
  The action stays readied afterwards (a second attack). Not on our turn: "Not your turn".
- Enter on an enemy picked in the scanner with nothing readied attacks it with the main hand,
  as a click does.
- Enter on a breakable object ("can be broken") picked in the scanner with nothing readied
  attacks it the same way, in
  a fight or out of one, one attack a press. The world's interaction readied the game's attack
  on a spider-silk cocoon and never struck (2026-12-11). An object the game offers no attack
  on is said so and not clicked. Out of a fight there is no turn to plan: when the game says
  the object is too far, Enter says so with the distance, and Enter again walks the game's route there
  (our hover let go first, since the game takes no walk while its attack preview stands), to
  the spot the game's own preview would attack from. That second press is for the character that
  heard it, where it stood then; an enemy in reach the game never previews an attack on is said so
  and not clicked, as an object is.
- Out of a fight, the outcome of a party member's own action is read from the log as in a fight
  (hit, damage, miss, resisted); another's action out of a fight stays unsaid.
- "X on Y" and "Attacking Y" are said once the game has taken the click, and a click it does not take says
  the game's reason after 15 updates instead of a second or two (`awaitTaken`, 2026-12-28). Until then the
  sentence came with the key press: "Fire Bolt on Eagle Eye Neem", and a second later "Target is too far!".
  The signs are the game's: a target more in the cast's `Targets` (two updates after the click), a running
  task with `IsExecuting` (three). Traced as "click taken" and "click not taken". Not yet heard.
- Several targets (Magic Missile's three darts) and a pool of hit points (Sleep's 24), read live
  on 2026-12-15 with `probes/probe-multi.lua`:
  - The readied slot's `MaxTargets` and `MaxTargetingHP` (0 without a pool). Readying says
    "Aiming Magic Missile, targets: 3" or "Aiming Sleep, targets: up to 6, hit points: 24".
  - The slot keeps the spell's lowest level. The cast holds the spell of the level really cast
    (`ClientSpellCastState.Spell.Prototype`, Projectile_MagicMissile_2), chosen in the bar or
    the game's own step up once the lowest has no slots left, and that spell's stats give the
    level (`PowerLevel`) and the targets (`AmountOfTargets`, unless it is a formula): "Aiming
    Magic Missile, level 2 spell, targets: 4". The cast comes a moment after the slot, so the
    sentence waits for it, half a second at most. Before, the count was the slot's three, and
    the third dart was taken for the cast: "Nothing happened" (2026-12-27).
  - The targets taken so far are the cast's own `ClientSpellCastTargeting.Targets`, one more
    after each click (`SpellTargetingState` stayed 1 throughout). Each one taken is said from
    that list, not from the key press: "Barton, target 1 of 3", with "hit points left: 22" for
    a pool. A click that only takes one target says no "Magic Missile on Barton"; the click
    that takes the last one is the cast and says it. A click the list does not grow after
    within two seconds says "The game refused the action", unless the list has shrunk or a
    cast is under way (`h.casting`): the game casting by itself once Sleep's pool is used up
    empties the list (review of #49; not seen live, where one target of 6 hit points left the
    pool at 18 and Shift+Enter cast). A target the game gives no name is said by its count,
    "targets chosen: 2 of 6".
  - The pool left is the limit less the current hit points of the targets taken. The task's
    own `HPTargetValues` and `TargetValues` (`CurrentSelection`, `CurrentValue`, `MaxValue`,
    `Remaining`) count the hovered target in and keep a stale value off a valid target (Sleep's
    numbers were still there with Magic Missile readied), so they are not used.
  - A target over the pool is the game's own refusal, "Too many Hit Points", said as any other.
  - When nothing is left to take (the game's "No target." on Enter, with a target taken), the
    refusal names the way on, as the bar's tick button does: "No target. Finish Selection,
    Shift+RETURN" (2026-12-26, Sleep with three goblins of six targets). On the pad it names the
    game's own held button, "hold A" (`ForceCastButton` in ActionResources_c.xaml), except after a
    scanner step, when A is the mod's and the game would not see the hold.
  - Shift+Enter casts with the targets taken so far: the bar's `ForceCastCommand`, which the
    task's `CanForceCast` allows from the first target on. O adds "targets chosen: 1 of 3" and
    the pool left. With an action of one target it casts nothing and says "Fire Bolt takes
    only one target" (heard 2026-12-18); with a choice from the bar the game has not readied, "The game has not
    readied ...".
  - The targeting is read once a frame for all of this (`h.targeting`), and the answer said is
    checked against the game's on the 0.2 s poll.
  - The game can change its answer after it was said: Magic Missile on a creature 19.3 m off
    (range 18 m) was "100% to hit" 27 ms after the aim, and "Cannot Find Path" seconds later,
    once the game had looked for a way into range from a ledge. Every I then said only
    "Cannot Find Path" and clicked nothing (2026-12-15). The answer said is remembered, and one
    that differs and has held for 0.6 s is said in its place while the aim stands and nothing
    has been clicked (`followAnswer`); a preview that flickers never holds that long.
  - A second step after the target, seen live on 2026-12-15 with a Scroll of Revivify
    (`Teleportation_Revivify_Scroll`): the click on the body makes it the one target's
    `Target2` and turns `SpellTargetingState` to 2, and the task's Info then holds the game's
    prompt "Choose destination." (h23ecb62d...) beside its reason for the hovered place
    ("Target is blocked!" on the body itself, "Target can't be a creature."). Before it the
    Info holds "Choose target to resurrect." (h661a179b...) and the reason for each creature
    ("Target must be Dead.", "Can't target self."). Both prompts are said once, when their step
    begins, and left out of every answer. In the second step the aim on the body is let go and
    the action is aimed at the ground as Jump is (`c.destination`, `c.aimsAtGround`): the
    cursor's rest says the game's answer for the place, Enter uses it there, a place the game
    refuses is not clicked, and I says the prompt.
  - An item's slot (a scroll) has no `PrototypeID`: the readied spell is read from the cast
    (`ClientSpellCastState.Spell.Prototype`). Until then the scroll's name stood in for it, no
    preview ever matched, and every target said "No preview for this target".
  - Heard the same day: the scroll raised Shaladoor ("Choose destination.", "can be used
    here", then the cast). Two things were still wrong on the way. The task's `RootCastSpell`
    was not the cast's spell, so each answer was thrown away as another spell's ("No preview
    for this target"): with an item's slot that check is skipped. And a teleport's
    `AreaRadius` made it an area spell, its outline of the bodies it could raise said as
    "hits allies: Shaladoor, Gale": `h.areaKind` gives a Teleportation none.
  - An item thrown from its own slot (Caustic Bulb, 2026-12-17) is the game's `Throw_Throw`
    at `SpellTargetingState` 2 from the start, the item already its one target's `Target2`,
    that target's `TargetingType` "Throw". Taken for a second step it was aimed at the ground
    only: the scanner said nothing on any creature, and the cursor on a creature's own place
    was "Path is interrupted!". `h.targeting` marks it (`throw`) and it is aimed like any
    action: "49% to hit, Disadvantage, hits allies: Wyll" on a creature, and I threw it. The
    cursor's rest on open ground still says what the throw would catch there ("catches Wicker
    Basket", 2026-12-18). Enter at a place the game refuses says the reason and throws
    nothing, as in a second step (`c.thrown`), but for a refusal the click walks past
    (`walksFirst`): out of a fight the character walks into range and throws, so no refused
    place was found to hear it, and it is tested offline only. Seen with that one item; Throw
    from the bar, whose first step is what to throw, has not been heard since.
  - An item's slot names no spell for the tooltip either: with a Scroll of Ray of
    Enfeeblement and with the bulb the task's `RootCastSpell` was empty (2026-12-17), so
    whether the tooltip is still the last action's cannot be told there. What holds the answer
    back is the game's preview task naming the readied spell on the target
    (`h.previewMatches`): from Fire Bolt to the scroll the first answer waited 0.77 s for it.
  - Not done: taking one chosen target back (Backspace still cancels the whole action; the
    game's own input for it is not known). The second step is known from that one scroll;
    Revivify as a spell, and other spells with a second step, have not been seen.
- Who an area spell catches, from the game's own outline: the fork's
  `ClientSpellPreviewHighlights` on the cast entity (`ecl::spell_preview::HighlightsComponent`),
  a set of entities that the spell preview keeps each frame from the spell's own targeting
  (FUN_141ed98a0 on bg3_dx11), the chosen target and everyone only caught by the area alike; the
  spell task adds up its HP for a spell with an HP limit, Sleep's (FUN_141fbabd0). It is not the
  task's `HighlightTargets`: the spell task only clears that one, the hover outline of other
  tasks. Read statically on 2026-12-07; every answer is logged as `[combat] <seconds> area {json}`.
  - With a spell readied whose stats give it an area (`AreaRadius`, `ExplodeRadius`, a `Zone` or
    a `Wall`), the keyboard's cursor coming to rest aims the game there (the hover, as the
    mouse resting there would), and the set is said once the game has worked it out for that
    point, queued after the path: right after the spell preview system's update
    (`Ext.Entity.OnSystemPostUpdate("ClientSpellPreview")`), when the cast's own targeting,
    which that system reads (`ClientSpellCastTargeting`), names the point (its `Target` or
    `AdjustedTarget` within 1 m). No guessed wait. A point the game never answers for in a
    second is only logged, as the set then still belongs to an earlier aim. The answer: "hits allies: Lae'zel, you, catches Goblin, Goblin archer", or
    "catches nobody". WrathAccess's readout on the stop, not on every step. Allies come first
    and always by name, then every other creature by name, then the things; more than four
    things are counted ("catches Zurk, Tale, catches 5 others": until 2026-12-27 the two goblins
    were in the number). The same set
    at the next rest is not said again. On the pad the game's cursor is already there. Resting
    on the creature aimed at keeps that aim: its preview and the others its area catches are the
    answer there (the point's aim had cleared Ice Knife's hit chance on the goblin, 2026-12-10).
  - After an aimed creature's preview, waiting in the same way for the game's answer for that
    creature, the others its area catches (Ice Knife's blast, a
    Fireball on a goblin): "85% to hit, hits allies: Lae'zel, catches Goblin
    archer". Not from a planned spot for a cone or a square, which turn with where the caster
    stands.
  - A cone or a square from the caster (`Zone`: Thunderwave) aimed at a creature is aimed at its
    place instead, since the game's preview of a zone names no creature: waiting for one said
    "No preview for this target" on every target (2026-12-10). The game pulls a point beyond the
    zone's reach in along the same line, so its answer counts when its aim lies within 10
    degrees of that direction from the caster. Who the zone catches is said on each creature
    chosen, "No preview for this target" when the game gives no answer, and the question before
    the use names them again, "catches nobody" as well (2026-12-27: a Cleave known to catch
    nobody was asked about as "No preview for this target" and spent). The game keeps a zone's set
    for the way the character faces, and it turns to a new aim over some frames: the set of the
    first update said "catches nobody" of a goblin 1.1 m away (2026-12-27). So the answer waits
    until the character has turned to the game's own aim and two updates agree; Enter
    before that asks without it, and it follows. Read in bg3_dx11.exe (2026-12-28): the client's
    steering (0x14193b5c0) turns the character each frame by its speed toward
    `SteeringComponent.TargetRotation` and lands on that angle itself; the longest turn logged took
    0.53 s. Without the turn there is no answer, where the last direction's was given after 0.8 s
    before. I uses the zone at
    the creature's place. A zone chosen in the bar, not readied, is clicked once the game's
    preview is that zone at that place (its target within 1 m, or that way within 10 degrees),
    not on the creature, which it never names: every chosen zone was refused (2026-12-10).
  - A throw outlines the object thrown too; it sits in the thrower's inventory and is left out
    (it was said as "catches Spiked Bulb", 2026-12-10). An object that bursts when it breaks
    is previewed by the game with its template's own Throw action radius (`OnUsePeaceActions`,
    `FallbackPreviewRadius`, 4 m for the Spiked Bulb, whose destruction casts
    `Projectile_SpikedBulb` with `ExplodeRadius` 4). The throw's own outline does not hold that
    burst: the bulb missed the ettercap, broke, and hit three of the party with only the bulb
    said. So for such an object everyone in the fight (the party, out of one) within that
    radius of where the flight ends is caught as well, said first with the reach: "bursts, 4 m,
    hits allies: Astarion, Wyll, Gale, catches Ettercap". The aimed creature is named there too
    (a miss still bursts beside it), and so is a party member down at 0 HP.
  - What a spell leaves on the ground is not said: in the game's spell data the surface is as
    large as the blast or smaller in 145 of 150 spells with both, and the player knows the spell.
- Later: for area spells, period cycles the best aiming spots (most enemies, fewest allies).

On the pad the game's own target cycle is the list. Each d-pad step to a new target is said by
the world layer exactly as period says it, preview included; a target that stays is not said
again unless a press asked for it. The cycle offers what the party sees, as a sighted player
sees it, while the scanner lists what the acting character sees; a target the scanner does not
hold is read from the creature itself (`targetItem` in the world host, its side from the combat
host), with place, health and the one preview, but no place in a list. Before, those were said
by name alone (2026-12-04: Barton named bare 43 times in one fight); they are logged as
`target-outside-scanner`. The cycle holds only what the readied action may target in
reach (the spell's `CycleConditions`; Mage Armour: allies without armour within 1.5 m), so it
can hold one target or none. A press of previous or next target (d-pad left, right) is said in
one place only. While the cycle holds more than one, that is the game's target change: the game
moves its target a few frames after the press, and reading on the press said the old target
before the new one (heard 2026-12-04, every name twice). A cycle that cannot change is said on
the press itself, by the game's own count of what it holds (`SelectableObjects`): its one
target again, the one the game hovers when it keeps no selection, or "No target" when it holds
none. That is the pad's general rule for a press that moves nothing (`docs/graph-kernel.md`,
follow mode). The hover counts as that target only when the cycle holds it: with an action
just readied the game rests its hover on the character itself, which was said, with "Target
cannot be self", on the first press before every Sneak Attack (2026-12-05). The character
itself is a target when the cycle holds it (Mage Armour on Gale). The game's cursor text is not read on the pad: the game rewrites it by itself when a
turn begins and after every action ("Main hand attack, 75%"), and reading it cut the combat log
short (heard 2026-12-03).

## Movement

First Delete plans: "Reachable, costs 6 of 9 m, 3 left." Second Delete on the same spot
walks (to be replaced by plain left/right clicks, see the world-click rework). No time limit between presses.

Every walk in a fight waits for the game's own answer first (`h.moveTo`, a few frames). A walk the game refuses is not clicked, and its reason is said in place
of "Moving": four parts of the way to a door were clicked under "Target point is not reachable" and
said to be under way (2026-12-28).

That is the rule for Enter as well (`c.confirm`, the setting "Movement keys ask for confirmation
in battle", on by default, 2026-12-23): an attack, a readied action, a door, a person or a way
out is said first with what the way costs, "press again to confirm", and the same press again does
it, beside the target too. It guards against a press by accident and against acting on a preview
heard for another place, so the question holds only for the same target, turn, position, movement
and readied action, and any other command lets it go. With the setting off one press acts, but an
attack whose way provokes says the game's warning first, since nothing said it before.

A way too far for this turn has the warning for this turn's part of it, at the cursor's rest, at the
first Delete and at Enter's question; until 2026-12-23 it had none. What speaks against a way goes
together wherever one is planned, in the world or the fight, and is worded in one place
(`Reasons.way`): the hazard on it, and who attacks the character as it leaves their reach.

That second answer is the game's own for the very way (`opportunityAttacks` in the world host, the
fork's `GetOpportunityAttacks`, 2027-01-01): its `ecl::attack_range::TrackingSystem` puts a mark at each
attacker on a previewed walk, by one check per straight stretch (`0x141b2d420`) with those who can
react at all (`0x141b2dc40`), and the same two are asked about our route, for the part the movement left
covers. So it is said at once with the way, and by name ("provokes attacks of
opportunity from ..."), as the mark stands at the attacker; one the game does not show stays nameless.
It answers for ways the game does not preview as well: toward an enemy too far away, or to a firing
spot with an action readied. The move preview's flag (below) is only
traced beside it then ("opportunity attacks: ours ..., the game's preview ..."). An extender without
the function falls back to the flag (`c.warnWay`). There, on the pad, the hover goes to the way's end
for the question, as on the keyboard: with the stick on Gale the game previewed the walk onto Gale,
1 m and more from where it ends, the answer counted as another walk's, and Wyll left a spider's reach
unwarned (2027-01-01).

A planned walk that would provoke attacks of opportunity says so after the route, queued:
"provokes attacks of opportunity". The answer is the game's own move preview, the
`ActiveTask.AoOWarning` behind the "Provokes Attack of Opportunity" line on a sighted player's
cursor (`CursorText.xaml`): on the keyboard the hover names the planned spot as a resting mouse
would (`previewWalk` in the combat host), on the pad the game's cursor already stands there. So
the player hears exactly what the game shows, and nothing when the game shows nothing; which
exemptions (Disengage, hiding, an enemy without its reaction) that flag already honours is being
read from the game, not assumed. It is read once the game's answer has settled (as above) after its preview task is a move
(`CharacterTask_MoveTo`) whose `Target.Position` lies within 1 m of the spot, so the warning is
that walk's; before 2026-12-07 it was read a fixed 0.12 s after the hover. The flag itself comes
later than the way: the game notes that a way leaves an enemy's reach (`0x14079c9c0`), applies the
note and lets the interface copy it (`0x1416f0890`), one client update each, and marks nothing as
new. So it is read three updates after the finished search, counted in updates and not in seconds
(2026-12-28); one update after it, four of 53 recorded walks heard a warning the game took back. The first version
also waited for the task's `PreviewPathCalculated`, and the fight that afternoon took it back:
four planned walks, the task's target exactly on the spot each time, and the flag never set, so
no warning could ever have been said. It is only traced now, with `PathDistance`, until someone
learns what it marks. A move preview that does not come within a second says nothing and is
traced. Rogue Trader Access names the enemy on its plant
line; the game's flag does not, so neither do we yet. A 4.4 m walk past Andorn drew one with no
warning (2026-12-05), which is why it is there.

Beyond this turn's movement (2026-11-28, the player's request), the move goes as far as the
movement allows along the game's own route:

- Planning says "Too far, 40 m. This turn 9 m of the way, 31 m still to go". The second press
  walks and says "Moving 9 m toward Transponder, 31 m still to go".
- The click goes on the goal itself, and the game ends the walk (since 2026-12-28). Read in
  bg3_dx11.exe: with a move's path found (0x142062130) the game holds it against the movement left
  (0x142060a30) and, too long, marks it limited and puts its end on its own path node there
  (`HasLimitPath`, `PathLimitDistance` of the preview task). Its cursor then says "Not enough
  movement", which refuses no click; "not reachable" means no path all the way to the point
  (0x14205f810). Live: Wyll sent 22.5 m to a door walked 8.9 m of 9, Astarion 9 m of 23.
- Under the hover the game searches for a way in a fight with a horizon of 1600 instead of 32000
  (0x142061490), and calls a goal very far away not reachable: a door 34 to 37 m off, five times of
  five. The game is then asked for the nodes of our own route there instead, from the first beyond this
  turn's movement on, and walks toward the first it finds a way to (`h.combatMove`). Its bare move order
  (`ActAt`) was tried first: taken every time, walked three times of six (2026-12-28). With no movement
  left it is refused at once, for that reason. Enter on bare ground walks the same way.
- The game searches a way over several frames, and an answer read before it is done is the last goal's.
  It says itself when it is done: the search's goal is the preview task's `StartTargetInfo`, its number
  `PathId`, which is -1337 again once finished (0x1420619d0, 0x142062130); only then are `CanReachTarget`
  and `HasLimitPath` this goal's (`h.walkPreviewMatches`). The HUD's reasons are read once its verdict
  agrees with the task's. The second in `h.moveTo` only ends a wait for an answer that never comes, and
  then nobody is sent.
- Every plan and question with a walk in it names the hazard on it, at any distance: the one it begins
  in, then the one it ends in or the first it crosses (`wayHazard`, `costText`, both from
  `h.hazardOnRoute`). In a fight the walk itself does not say it again.
- Until then this turn's point was cut out of the route here, 0.3 m short and stepped back 0.5 m at a
  time until the game's route there fitted. On a stair the game found no way to that point, four
  times of four; its own end of the same way lay 0.9 m beside it.
- Orders in a fight went through the story's own Osiris commands on the server
  (a11y-world-server) from 2026-11-28 to 2026-12-08. In the Avernus fight (live 2026-11-28)
  both ways the mod had were refused: the controller order (`Ext.Navigation.ActAt`) answered
  "no executable action for target", and the injected left click did nothing, on the ground
  or on an enemy, even with the game's preview saying it could.
  - Moves: `Osi.CharacterMoveToPosition(char, x, y, z, "Run", event)`, with the server's own
    check of the movement left (`M.combatMove`). Lae'zel 1.5 m, movement 9 -> 7.5.
  - Actions on a creature: `Osi.UseSpell(char, spell, target)` (`M.combatUse`). With the boar
    out of reach Lae'zel ran her movement and kept her action, which read as the game keeping
    its rules. It did not: a cast through UseSpell charges nothing. Live 2026-12-08 lenar shot
    Piercing Shot, an action and once a short rest, five times in one turn, and the game kept
    readying it, since it had never been charged (combat trace: five "server use" lines, no
    turn between them). The pad's A cannot do that, and the keyboard must not either.
  - Both are gone: an action and a move in a fight are the player's own click again, now as
    the game's `Action1` event (see "Using an action"), so the game casts or walks and charges
    the action, the cooldown and the movement itself, refusing what it refuses a sighted
    player. The click of 2026-11-28 had two causes for doing nothing, both found since: the
    wrong character below, and injected input dying while the keyboard and mouse belong to no
    player after the pad (2026-12-04, Shift+I).
  - Three of the game's refusals are ones its own click walks past (in a fight a creature whose
    flight is only blocked is not clicked any more: it walked 0 of 32 times, 2026-12-26): "Target is too far!",
    "Target is out of sight!" and "Path is interrupted!". A sighted player clicks through them
    and the character first walks to where the action can be used. I held them back as dead
    clicks until 2026-12-09, when both Jumps clicked at the cursor under "Target is too far! |
    Path is interrupted!" were made, and the player found creatures said to be blocked struck
    after a walk. I and the pad's A now click through them (any other reason beside them still
    refuses), and each such click is traced in `combat-trace.txt` two and eight seconds later
    ("walk-first"): how far the character went, the movement it cost and the log lines that
    came, to learn whether the game always finds the way.
  - It does not. On 2026-12-10 three clicks on a phase spider up in its web, under "Path is
    interrupted!" alone, moved nobody, cost nothing and drew no log line, and the player, who
    had heard only "Fire Bolt on Phase Spider", tried twice more. A click through these
    refusals that has done none of the three by the first look now says the game's reason
    after all, and is not followed further; a new click ends the watch on the one before. The
    first look came after two seconds, which was heard as a long wait the same day; a walk the
    game starts shows within frames, so it comes after one second now. A refusal says only the
    reason: "Path is interrupted!, 55% to hit" had sounded as if the bolt was cast after all.
  - A click the game accepts can do nothing too. On 2026-12-11, out of a fight, its preview said
    yes for the main-hand attack on a web 37.7 m of way off, the click went, and lenar neither
    moved nor struck while "Main Hand Attack on Web" was said. A click accepted with the game's
    firing spot a walk away is now followed by the same first look, and one that did none of the
    three says "Nothing happened".
  - Enter at the cursor had been left out of all this. On 2026-12-13 the walk's jump put the
    cursor on a landing behind a wall; the game's preview said "Path is interrupted!", Enter
    clicked four times, nothing happened, and "Jump at the cursor" was said each time. Enter
    now holds to the same rules as I, once the game's preview is for the point under the
    cursor: a refusal is said and not clicked, one its click walks past is clicked and
    followed. A preview not known to be for the point under the cursor is not taken for its
    answer, and the click goes; but that click is followed too. The same day, after a fall,
    the Jump at the character's own place was clicked three times under "Not enough space |
    Path is interrupted!" and "Jump at the cursor" was said each time: the preview was not
    taken for that point. Such a click that has done nothing by the first look says the game's
    reason, or "Nothing happened" when it gave none, and why the preview did not count is
    traced ("cursor preview not for"). A new press on a point ends the watch on the click
    before it, so an old click's "Nothing happened" never follows a new refusal; a cone pulled
    in toward the caster counts as the point's, as for I; with no input controller nothing is
    checked or followed, as before. Not known from the game: whether a quick ground action out
    of a fight that costs nothing and writes no log line is then called "Nothing happened".
    The review of #6 (2026-12-19) found two ways this refused what the game allows. The
    preview was read at the press, so a passing answer could be taken as final; Enter on a
    point now waits for the game's answer there as Enter on a creature does, by the rule the
    cursor's rest uses (settled: the task for the point, then a frame that changes nothing,
    PREVIEW_GIVE_UP at most), and decides then; an answer already settled for that point and
    still the game's is used at once, and one that never comes clicks and follows as above.
    And any point on the line from the caster counted as the cursor's, at any height: a jump
    previewed 3 m out was refused for the cursor 8 m out, and the floor's preview for the same
    spot 5 m up. Only a cone or a square counts its pulled-in target now, and a point's preview
    must lie within the game's high ground (HighGroundThreshold, 2.3 m) above or below it.
    That still let the last point's preview answer for a new one close to it: the foot of a
    refused 2 m ledge answered for the floor above, when the game took a few frames to move its
    preview (the follow-up of 2026-12-20). A new aim now notes where the preview's target stood
    before the game was aimed, and the preview counts only once it has left that place, or
    lies within 0.1 m of the new point. One that stays there through six looks and 0.3 s is the
    answer all the same: 9 of 67 rests of a jump, most of them beside a creature, a door or a
    fire bowl, waited the whole second and said "No preview for this target" (2026-12-27). The
    trace names why a point got no answer: it showed the landing moved aside, 1.1 m off a spider,
    so a preview that rests within 2 m on the same level counts as well.
- That refusal had a second cause. ClientControl was on two party members, Shadowheart and
  "Us" (the intellect devourer), and `Nav.me()` took the first, Us, whose turn it was not and
  whose input controller was inactive. Routes and cuts were then measured from Us while the
  game acted for Shadowheart, and the point clicks came back "cannot execute"
  (A11y/combat-trace.txt). `Nav.me()` now takes the character whose input controller is
  active, and keeps the last such one through an enemy's turn.
- The goal is kept across turns: each of our turns starts with "to Transponder: 31 m, about 4
  turns". It is dropped on arrival, at the end of the fight, or when a move in reach is
  planned somewhere else.
- Enter on an enemy picked in the scanner with nothing readied: within reach the game walks and
  strikes, as before. When the game refuses and the enemy is beyond this turn's movement, the
  first Enter plans the
  walk ("Too far, 15 m. This turn 9 m of the way, 6 m still to go") and the second runs
  toward it as far as the movement goes ("Moving 9 m toward Imp 3, 6 m still to go"), and
  the enemy becomes the kept goal. One press walked at once until 2026-12-09, when a press
  meant for a Magic Missile the game had just used up sent Gale 8.5 m toward a spider 38 m
  away by its route. The plan holds for that enemy, turn and spot.
- The game's own handling of an out-of-range move order was not tried first; the move goes
  through the same controller order as a normal walk.

## Keys that answer

- R: status. Name, health, action, bonus action, reaction, movement, then the character's effects
  by name, buffs and harms alike, as the icons under its portrait and on the bar show them
  (`SelectedCharacter.StatusEffects`). R was meant to say them from the start, but the list it
  reads was never filled, and none was said until 2026-12-09. Their turns left are on the
  game's card.
- Shift+R: initiative order in one line.
- U: who is around, in groups, in a fight or out of one (since 2026-12-10; see
  `docs/world-navigation.md`, "Who is around, in groups").

Final keys must be checked against world navigation (L is taken) and the game defaults.

## Automatic

- "Your turn, Us, action, bonus action, 9 m" / "Imp's turn, enemy".
- Every combat log line: hits, misses, damage, saves, deaths, conditions. The blow that ends a
  fight is said before "Combat over", and the log speaks on for a second after it; until
  2026-12-27 both were lost, as the log is quiet outside a fight.
  A line is new by
  the entry itself, not by its place: the game puts a late damage line or a death under its
  attack, above lines already shown, and reading only the end said the last line twice and
  lost the inserted one (2026-12-04). However many lines come at once, all are said: a cap of
  eight left a whole Ice Knife unsaid, a death among it (2026-12-06). Fewer entries than before
  is the game trimming a full log by more than it adds, and its new line is said as any other
  (the old place rule took it for a refill and said nothing). The one batch left out is
  the game's refill of the whole log after a load, known by no entry from before being left;
  it is logged as "log rebuilt" in the combat trace.
  Out of a fight only some lines are said (rolls, being spotted, harm, statuses, deaths); a heal
  on one of the party (`ls.VMHealedEntry`, "lenar healed Astarion by 12 hit points") is one of
  them since 2026-12-09, when a heal cast to try the spell levels went unsaid.
  A poll that finds the same count, first and last entry reads nothing more: any new line
  changes one of them. Every five seconds the whole log is read anyway, and a line found there
  under an unchanged count, first and last is logged as a warning (2026-12-07).
- A miss and an effect coming or going stand over the head and in the log; in a fight only the log's
  line is said (user, 2026-12-28). The game puts both up in the same moment: over 212 logs the two
  were spoken up to a quarter of a second apart, in either order, which is no more than the two
  readers' polls differ. So the notices reader (`a11y-notices.lua`) gives each word over a head
  to `overheadLogged`: a line of the right kind with the same name and effect, read since the last
  look at the heads, tells it; one the log's next two reads do not tell is said from the head. Some
  effects have no line at all ("Singing", "Lured" at the harpies). "Critical Miss!" and "Critical
  Hit!" are always said, since the log leaves out "critical".
- A saving throw stands in both places too. It is said by the log alone, by the same rule (`SavingThrow` over the
  head, `HitResisted` in the log); a death save by the head alone (`DeathSavingThrow`), whose words are clearer,
  and the log's sentence only when no head told it (user, 2026-12-28). Not yet heard.
- The steered character's name when it changes (F1-F4, [ and ], a portrait click), in and out
  of a fight (2026-12-05). Not when the game loads, and in a fight not when a turn
  announcement made within 0.4 s, before or after the change, already names them.
- A shared turn as the portraits show it (2026-12-18). Party members next to each other in
  initiative act in one turn, and the game marks it only in pictures: their portraits are
  large, the selected one's arrow is lit, and one that has pressed End Turn lies under an
  hourglass while the others still act. Its ending is a request (`EndTurnRequested`), and the
  recap over the End Turn button (`EndTurnRecap` in `HotBar.xaml`) offers Cancel End Turn for it
  while it could still act (`CanAct`, and only when the game says so); `UICancelEndTurn` is
  Space, like End Turn. So the turn order says "acting now" and "turn ended, can be taken
  back", and Shift+R also "selected" (the bar's rows leave that to its Character part: as the
  row's selected state, switching character with F1 to F4 said "not selected" on the row under
  the cursor); R adds the others in the turn after the selected character, each with what it
  has left or "down", read only when R asks; and a character picked under its hourglass is
  named with it. "Acting now" had been
  read from `TurnBased.IsActiveCombatTurn`, which stays set on one that has ended; for the
  party in the turn it is the list's `IsCurrentTurn` now. Read from the game's files and
  executable. Space on the keyboard ends the turn and takes the ending back (tried in a fight,
  2026-12-18); the bar's Turn and rest part offers Cancel end turn as well while the game shows
  it. The new sentences of the turn order are not heard yet. Shift+R had said the game's own
  "Selected" after the name, and in Russian it landed mid-sentence: "Тав Выбрано ходит сейчас"
  (review of #6, 2026-12-19). The selected one is said in a sentence of the mod's own now, with
  the name and the state as arguments, so each language puts them in its own order.

## BG3 additions

- Reaction prompts: a graph screen with React / Don't react.
- End turn stays the game's Space. Optional: with an action or bonus action left, warn once
  and require a second press.

## On the pad

The pad is another input to the same fight, not another fight: what the keyboard says, the
pad says, from the same code. Checked live on 2026-12-03 unless said otherwise.

- The fight is read from whichever HUD widget is up (the pad's HUD has no `HotBar`). Turns
  ("Your turn: Shadowheart. Shadowheart: action, bonus action, reaction, 9 m movement";
  "Intellect devourer's turn, enemy"), the combat log and an end-turn request are said as on
  the keyboard. Turns have one source, the game's turn state read here: the game's own turn and
  fight-start banners (notification types `CombatTurn`, `CombatStarted`) are left out of the
  notices reader, which said each of our turns a second time ("Your turn. Lae'zel"). One of
  ours acting before the HUD lists the party in turn is not said until the list fills; it had
  been said as another's turn ("Lae'zel's turn") and never corrected (2026-12-04). One of the
  party at 0 in that list is named with the game's word, "Your turn: Tav, Gale Downed", so it
  does not sound as if it could act (2026-12-05: Gale named among those acting for four rounds
  while she lay dying).
- Actions come from the game's own radial, not from the Tab screen: the graph follows the slot
  under the stick, the spell variants fly-out and the quick menu on the view button, with the
  tooltip in the reader on Back (`docs/graph-kernel.md`). Choosing a slot is announced as a
  readied action is on the keyboard: "Aiming Fire Bolt". The radial is titled by its page, the
  bar the shoulder buttons turn to, in the name the keyboard bar gives it ("Common", the class's
  name, "Items"), with its place among that bar's pages: "Cleric, page 2 of 2". It is not called
  "Radial menu", and an empty slot says nothing: the game plays its own sounds for both, and the
  words came before every slot of a fight, 115 times, and 36 empty slots as "empty" (2026-12-05).
  The page was first named through the bar list's SelectedIndex, which the game never sets, so
  every wheel was titled with the graph's own fallback, "Main menu" (2026-12-21); the page's
  DataContext is its bar, and the page's StartIndex its place. A wheel with no name to read has
  no title.
- A on a spell with variants (Command) or with levels to cast it at, or on Throw, swaps the
  pages for the game's single wheel (SingleBar, its slots the model's SingleHotBar), titled by
  the game's own line above it ("Select Variant", "Select Spell Slot Level", "Select Item"). It
  is read and stepped with the d-pad like a page; it was read as one unnamed slot, the d-pad
  dead, until 2026-12-21. The game opens the levels only when more than one level can be cast;
  with one it aims at once at that level (heard 2026-12-21: Arms of Hadar with only level 2
  castable aimed as level 2, Guiding Bolt with two opened its levels). A passes through either
  way, and logs how many levels the spell has and how many can be cast.
- Targets are the game's own d-pad cycle, each said as period says it, preview included (see
  Targeting). A is the game's own confirm, where Enter and I are on the keyboard. A target the
  game will not take, it refuses in silence, so the A says the game's reason, as I does ("Can't
  reach destination"); the three it walks past are its own to carry out (see above). Heard missing on 2026-12-04: Charge, Sneak
  Attack and Sleep pressed again and again with nothing said. The A that picks the action on
  the radial does not count; it aims at the character itself.
- The reaction prompt is followed in the graph.
- The keys that answer sit under a held Back: Back + Y status (R; the aim breakdown, O, while
  aiming), Back + X turn order (Shift+R), Back + Start the summary (U), Back + LB / RB the log
  (L / Shift+L). End turn is the game's Y, cancel it the game's B.

Moving in a fight is not moving out of one. Out of a fight the left stick walks the character:
the running task is `MoveController`, and the camera's `SelectMode` is off. In a fight the game
never runs `MoveController`. On our turn `SelectMode` is on, the stick moves the game's own
selector over the ground, the preview task is `MoveTo` with its cost, and the character stays
where it is until A, when `MoveTo` runs and it walks. On an enemy's turn `SelectMode` goes off
again. So the stick is the pad's first Delete, the plan, and A its second, the walk.

The pad's cursor follows that selector on our turn (the camera's look-at point), so the stick
plays the wall tones and sonar as W, A, S, D do. The camera is read every 0.2 s, so the cursor
counts as moving until it has stood still for 0.45 s; then the keyboard's resting line is said
once, "Path length", what it costs where that differs and what is left after, in place of the game's cursor text; resting on the
character itself asks for no path, as there is nowhere to walk (the game finds no route to the
ground it stands on, which was said as "No path to cursor", 2026-12-04). Readying an action
or picking a target makes the game jump its selector onto the creature; as the keyboard's cursor
stays put while period and comma choose, the pad's does not follow those jumps while an action
is readied. A move the left stick makes with the action readied and the radial shut is
followed and heard as without one (2026-12-06), so a spot can be planned while aiming; the
first such push is logged as `pad-aim-stick`, with where the game had its selector.

The game moves that spot by itself as well: onto whoever acts, back to the character when our
turn begins, onto the target after an action. Each of those was said as if the stick had moved
it, the character and "No path to cursor" over the turn and the combat log (heard 2026-12-03
and 12-04). So the cursor follows the spot always but speaks only for a move the left stick
made, from the push until it has rested after the stick is let go (`Pad.leftStickPushed`, past
the walk-cancelling dead zone). A move the game made alone is logged once as
`pad-follow-quiet`. Out of a fight the pan mode keeps the same rule. The keyboard's cursor never
follows the camera and is moved only by its keys, so it had nothing to change.

B and a flick of the left stick step the cursor one cell, the keyboard's Shift+W, A, S, D, with
the same readout (`docs/world-navigation.md`, "On the pad"). A stepped cursor stays where it was
stepped until the game's own spot, its d-pad target or the character moves. In a fight, on our
turn, the game's hover is put on the stepped cell (the combat host's aim override, as B + X
uses it), so the game's own A acts there: walks there, or casts a readied action at it. After a
step the resting path line follows the cell readout instead of cutting it off, on the keyboard
too. The steps are `pad-step` records in the world diagnostics.

Still to compare by ear, since the pad has no Tab screen: what the screen gives that the pad's
HUD and radials may not. Spell slots and other resources (R names action, bonus action,
reaction and movement only), reactions on or off, Flee, casting at a higher level, the weapon
set and the light source.

## Data and commands (live, 2026-11-20)

`HotBar` widget, `gui::DCHotBar` data context:

| Purpose | Source |
| --- | --- |
| Slots | `CurrentPlayer.SelectedCharacter.PlayerCharacterProperties.KeyboardHotBars[]`: `HotBarType` (CommonHotBar, ClassHotBar, ItemHotBar, PassivesHotBar, FixedSideBar, CustomHotBar), `SlotList[]` of `ls.VMHotBarSlot` (`CanUse`, `HotKey`, `SlotType`, `Content`; `IsActive`: the action readied, or on a `SlotType` Passive its switch, said as on or off) |
| Slot content | `ls.VMCharacterAction`: `Name`, `MainCost`, `CostSummary[]`, `TargetingType`, `PrototypeID`, `SpellSlotLevel`, `SpellUpcast[]`, `SpellVariants[]`, `IsConcentrationSpell`, `CooldownType`, `MaxTargets`, `ShortDescription` |
| Ready, cancel | `UseSlotCommand(slot)`, `ActionCancelCommand` (both confirmed) |
| Use on creature | `TargetGameobjectCommand(combatant VM)` (confirmed by ref/bg3, not yet here) |
| Other | `ForceCastCommand`, `EndTurn`, `CancelEndTurn`, `LaunchUpcastCommand`, `ReleaseConcentrationCommand`, `SwitchWeaponSetCommand`, `InterruptChangeAskCommand`, `SelectActiveCharacterCombatant` |
| Preview | `CurrentPlayer.UIData`: `ActiveSlot`, `ActiveTask` (`PreviewType`, `CanExecute`, `CanForceCast`, `LethalOutcome`, `AoOWarning`, `Info[]`), `HitChanceDesc` (`TotalHitChance`, `BaseHitChance`, `Advantages`, `Disadvantages`, `Modifiers`), `DamagePreviewWithResistances` (`Min`, `Max`), `MovementResourceCostPreview`, `ActionResourcesCostPreview`, `CurrentPartyCharactersInTurn` |
| Turn order | Entity components (see "Using an action"); `CombatantsOverlay` data context `Combatants[]`: `Order`, `CurrentCombatant` (`ls.Character`: `Name`, `EntityUUID`, `IsCurrentTurn`). Names can be unresolved (`ResStr_…`); fall back to the entity's name. Health comes from the entity. |
| Resources | entity `ActionResources`: ActionPoint, BonusActionPoint, Movement, ReactionActionPoint |

## Open problem: the preview follows the mouse

`probe-aim` (2026-11-20): with Claws ready, the `ActiveTask` described the location under the
physical pointer ("Место вне досягаемости") and `HitChanceDesc` / damage stayed 0.
`CycleNextObjectCommand` executes but does nothing in keyboard mode: `CanCycleTargets` is false
and `PickingHelper.Selection` stays empty; that cycle belongs to the controller.

So the hover must name our target for as long as we aim. `ActAt` already writes the player
picking helper (`TargetOverride`, `Inner` hit slots), but restores it when the call returns. The
next native step is a persistent aim override in `ClientNavigation.inl`: set a target entity
or point, reapply it after the game's per-frame picking update until cleared, and clear it on
cancel, use, turn end, or loss of keyboard ownership. Then read the preview from `UIData`.

The per-frame update is the `ecl::PickingHelperManager` ECS system (`PickingHelper` in
`ExtSystemType`). SE already offers `Ext.Entity.OnSystemPostUpdate("PickingHelper", fn)`, which
runs right after it, so no new engine hook is needed. `probe-aim`'s `aim(name)` writes a
character hover there every frame; `aim(name, "pre")` tries the pre-update instead. Next launch:
ready an attack, `aim` an enemy, and read `state`. A filled `HitChanceDesc` means the override
can live in Lua (or as a small native `ApplyAim` sharing ActAt's hit construction).

**Solved, live 2026-11-20 (Nautiloid helm, Main Hand Attack on an imp):** with the post-update
write, the next read gave `ActiveTask.CanExecute=true`, `HitChanceDesc` total 85 / base 85 /
melee, damage 2-7, one observable damage preview. The physical pointer played no part. After
`aim(nil)` and `ActionCancelCommand` the task returned to MoveTo. The override stays in Lua.
The write must skip dead targets' character slot (corpses use `DeadCharacter`, as in ActAt).

**Native since 2026-12-03.** The hover a hit writes is built in one place, `WorldAction.h`
(`ClassifyHit`, `PlaceHover`, `AimHover`), and `Ext.Navigation.WriteHover(point, entity)` writes
it for the frame; the Lua post-update calls it and keeps only the timing (what is aimed, and
until when). The kind matters: an item is 1, a corpse 2, a living character 0, as ActAt has it.
A Lua copy that knew only dead or alive wrote an item as a living character when the object
menu (B + X, Shift+I) aimed at one, and the game then hung in its own update. Unlike ActAt,
WriteHover leaves the controller's `Selection` as it is; whether the pad's X wants the
selection set instead of the hover is still to hear.

**Two points, not one (2026-12-27).** In a fight in the goblin camp six shots of the party, and
one dart of a Magic Missile, were spent with neither hit nor miss, each with a fair chance and no
block said. All flew at targets as low as the shooter or lower. The hover had put the target's
own place, the floor under its feet, in every position it writes. The game keeps two: the hit's own
(`CharacterPosition`, `DeadCharacterPosition`, `ItemPosition`), which a spell's target takes as
the place to fly to (`0x141f714c0`, `0x141c422e0`), and the floor in `Position`, read only when
nothing is named. The pad's target cycle (`0x141c49310`) fills the first from the target's
physics body, else the middle of what is seen of it (`0x141c40640`). WriteHover now asks that same
function, for creatures, corpses and objects alike; a point aimed at, and ActAt, stay as they were.
The aim log's `aim` and `finish` say where the shot is meant to go and where its flight ends.

## Using an action (live 2026-11-20)

Installing the client Spell task does not attack: `ActAt` on the aimed imp chose task type 4
(Spell, priority 25), installed it ready, and nothing happened; the combat log showed only the
imps' attacks. The task takes its target from the click. So use is the player's own click: the
aim override keeps the hover on the target (or on the cursor point for Enter), and the game's
`Action1` event, the one the left button and the pad's A are bound to, is fired through the
game's own dispatch (`Ext.Input.FireInputEvent`, as Backspace fires ContextMenu), pressed and a
frame later released. The fork fires it with the raw input of the player's own binding of the
event (`InputScheme.InputBindings`), so it arrives as the left click. Until 2026-12-08 it was
`Ext.Input.InjectRawInput("left2", pressed, 1)` into the game's raw input injection queue
(`InputManager.InputInjects`), which the game drops while the keyboard and mouse belong to no
player: after the pad it took no injected right click (5 of 6 menus before the radial, 0 of 25
after), while the pad's own B + X always worked. On the pad, a move the layer gives (a goal, a
walk in a fight) is the pad's A tapped on the aimed point; a readied action the player uses
with A. A move with an action readied cancels it first, as a sighted player's right click
does, or the click would cast there. The OS cursor does not move. No AI or Osiris casting.

The OS cursor not moving has a price we met on 2026-12-10: in one game session not one fired
click did anything, sixteen attacks and three walks, while the game's preview under the hover
said yes each time and the same click on the same Ettercap had hit an hour before. The trace
said only that the event went out. So each fired click now traces what the game's dispatch
answered, which listener took it (by its vtable's place in the executable, comparable between
sessions), the player's device as the input manager keeps it, and where the game believes the
pointer is (`Ext.Graph.MouseOver`: over the interface or the world, the position, and the
element under it with its named ancestors). A click with the pointer resting on the interface is
the interface's, not the hovered target's; whether that was the session's trouble is for the
next dead click to tell.

It told the same evening: eleven attacks and four walks, every one with the game's pointer on
the action bar's background (`HotBar > HotbarsBg`), unmoved through a reload and a new turn. The
game keeps its own pointer, a position in window pixels that only its SDL pump writes, on a real
mouse movement; the interface works out from it what lies under the pointer, and a keyboard
player's pointer lies wherever it was left. So before every click the layer looks where the
game's pointer lies, and if that is the interface it rests the pointer on open world
(`Ext.Input.RestCursor`: the game's own pointer, then the game's own mouse motion event, so the
interface looks again, as after a real move; the OS pointer is not moved and the game does not
change device). The first spot is taken at the key press itself, so it settles in the two frames
the hover waits before any click; further spots are tried in turn, each looked at two frames
later. The click goes out once the game finds no interface under the pointer, or is not made and
that is said. An action's own sentence ("Attacking Imp", "Fire Bolt on Imp") waits for the click
to go, and a click not made says only why: "Attacking" was said for a click never made. Every
rest is traced with where the pointer was and where it went. The hover a click needs is held a
full second from the click itself: a readied attack from the bar is let go on the combat tick
after its click, and that release now waits.
With nothing readied, I on an enemy is the same click with a temporary hover (one second), the
game's default attack; the game readying its default attack under that hover is not announced
as aiming. Beyond this turn's reach I walks this turn's part of the route toward the enemy, as
a move, and keeps it as the goal. Where the route says beyond reach and the game's preview says
the attack can be made, the yes must hold for half a second: on a phase spider up in its web the
preview went yes and no every few frames, and a press that caught a yes attacked into nothing
instead of walking (2026-12-10). A yes that holds, as for an enemy beside a character with no
movement left, is an attack.

Tried and failed, live 2026-11-20: an SDL `SDL_MOUSEBUTTONDOWN`/`UP` pair pushed through SE's
`SDL_PollEvent` hook was ignored by the game (the hover readied the attack, nothing ran).

A hover on the ground needs the pointer off the interface as well: with it on the minimap, where it
lies again each time the player comes back from another window, the game made no preview task for any
spot, while creatures went on being previewed (2026-12-28). So each new point aimed at (a planned walk,
a jump, an area) rests the pointer the same way first (`freePointer`). Not yet heard.

Hovering a creature or a body makes the game preview its default attack in `ActiveSlot` with
`SlotIndex` -1; a slot readied from a bar has its real index (0 and up). Only the latter is
"aiming". The pad's radial, though, readies the main-hand and ranged attacks into slot -1 as
well (2026-12-04: nothing was said, the HUD counted as plain, and A went to the scanner, so the
attack never reached the target while Charge, chosen the same way, did). The radial tells the
combat host which action the stick is on; slot -1 holding that action within two seconds is
readied, and stays so while the game keeps it. Lae'zel's ranged attack used by I on 2026-11-20 hit (5 piercing) and killed; two
earlier attacks (Hamstring Shot, Fire Bolt) logged only their "uses" line, cause unknown.
An attack chosen in the bar can sit in slot -1 too: once the game's own cast holds that action
(`h.holds`), the choice lasts exactly as long as that (2026-12-28: forgotten here after a minute,
still readied in the game, and a walk's click shot at the ground). One the game never held is
forgotten after a minute.

Fight state, turns and the roster come from the character's components
(`CombatParticipant.CombatHandle.CombatState.Participants`, `TurnBased.IsActiveCombatTurn`):
live 2026-11-20 the `CombatantsOverlay` widget was not found during a fight, so nothing was
announced. The overlay now only lends its order when present. It was looked up by its
`x:Name`, while widgets are found by their `ContextName` first, and the overlay's is
`Combatants` (`CombatantsOverlay.xaml`); it is now looked up by that.

Who counts as an enemy is the overlay's word too: each portrait's
`CurrentCombatant.PlayerRelation`, which the game tints the frame by (`TurnOrderLib.xaml`:
Enemy red, Ally green, Regular neutral, Player ours). It was the combat team, anyone outside the
party in a team other than ours, and the grove fight of 2026-12-07 showed why that was wrong:
Wyll, Zevlor, Aradin, Barth and Remira fight beside the party in a team of their own, each turn
of theirs was "enemy", the reach sounds tested them as targets and the safe tock as threats, and
an area spell would have counted them among the others instead of warning about them as allies.
For a creature the overlay does not show, the server's own relation decides (`Osi.IsEnemy`, the
same word the scanner's categories come from; the world's `h.side`), so the scanner and the fight
cannot disagree about it. One the server has not answered for yet is asked about and is neutral
until then; the combat team, which decided here until 2026-12-23, is no hostility. A relation the layer
does not know is logged once as a warning, as is whether the value reaches Lua as that word at all.

Whoever the game hides (`a11y-shown.lua`) and its overlay leaves out is not in the turn order, and
their turn passes without a word, where it was "Hidden foe's turn" (review of #28, 2026-12-23).

## Order

1. Persistent aim override and preview read-back. Done (Lua, `a11y-combat-host.lua`).
2. HUD on Tab: Status, Actions and Turn order stops; Enter readies; automatic turn speech.
   Built (`a11y-graph-combat.lua`), not yet tried in game.
3. Targeting keys: period/comma with preview and O work (live 2026-11-20). I and Enter now
   click through the injected raw left button; not yet tried.
4. Combat log (L / Shift+L, new lines queued), R, Shift+R, U. The log renders correctly
   (live); the rest not yet tried.
5. Two-press movement: built, not yet tried. Reactions: to do.
6. Area-spell aiming spots; end-turn confirmation: to do.

Vanilla keys: `tools/rebind-vanilla.ps1` moves the game's actions on the mod's keys to
Ctrl+key (Sneak, Map, Tadpole powers, Character, Shove, Inventory, Spellbook, Throw, Jump,
Short rest, Tactical camera, Reactions, Party view, Dual wielding, Turn-based mode) in
`PlayerProfiles\Public\inputconfig_p1.json`. F1-F4 stay. Written 2026-11-20; whether the
game loads it is checked at the next launch.

Code: `a11y-combat.lua` (pure, tested in `tests/combat.lua`), `a11y-combat-host.lua` (game
reads, commands, the aim override), `a11y-graph-combat.lua` (the Tab screen); world
navigation hands it each announced creature and first refusal of each key.

A refusal says the game's own words first (the preview's Info lines). Often it has none, as for
an attack with the action used up; then `a11y-reasons.lua` holds what the action costs (the stats'
UseCosts) against what the character has (ActionResources) and names what lacks: "needs action".
The aim, Enter on an enemy, the action bar (once its tooltip has given no reason) and a refused walk
all ask there; a new reason goes there too.

## The game's action bar, as a sighted player sees it (live 2026-11-20)

Mapped read-only with `probes/probe-hotbar.lua` (`PH.run()` tree, `PH.tips()` tooltips), out of
combat, keyboard layout (`DCHotBar.Layout = Common`, `NumberOfRows = 2`). Left to right:

- **LeftPart**: `ClassIcon` button (opens the character panel, arg `ToggleCharacterPanel`; its
  tooltip is the `ToggleInventory` input event's caption and key), `Portrait` with `HealthLabel`
  ("10/10") and the tooltip "Double-click to centre the camera" (`h6f500b99`), which the class
  icon said by mistake until 2026-12-13.
- **LevelUpHolder**: `HotBarLevelUpButton` (`StartLevelUp`, parameter the selected character),
  text `he3ccedd0` ("Level Up"). Collapsed unless `Stats.Level.LevelUpAvailable`, and in combat,
  downed or dead; disabled while `UIData.AllowInteraction` is false. The game has no key for it.
- **WeaponSlots**: `MeleeWeapon` / `RangedWeapon` buttons (ls.VMItem; `UseMeleeWeaponCommand`,
  `UseRangedWeaponCommand`), `WeaponSetSwitcher`: `MeleeToggle` / `RangedToggle` radio buttons,
  `DualWieldToggle`, `LightSourceToggle` (tooltip "Вкл./выкл. источник света").
- **Concertina** of six bars side by side, each a ListBox of slots (`ls.VMHotBarSlot`:
  `SlotIndex`, `HotKey` text, `BoundEvent`, `CanUse`, `IsActive`, `IsNew`, `Content`), with a
  sizer (`PART_SizerThumb`/`Shutter`) to resize: CommonHotBar (12), ClassHotBar, ItemHotBar,
  PassivesHotBar, FixedSideBar, CustomHotBar (empty here). Bars carry `CellColumns`,
  `SavedCellColumns`, `NumberOfBars`, `LastUsedColumn`.
- **ActionResources**: one `VMActionResourceCostPreview` per resource (action, bonus, spell slots
  with levels), each with a tooltip, plus `CantripResourceButton` (`FilterCantripsCommand`;
  resources filter the bar via `FilterActionResourceCommand`).
  A spell slot box has no name of its own, only its level (`ActionResource.TypeId` `SpellSlot` or
  `WarlockSpellSlot`, `Level`, drawn as a Roman numeral), and the Resources part, which listed a
  box by its name, said none of them until 2026-12-21. They are now one row per kind with every
  level in it ("Spell Slots, level 1, 0 of 4 left, level 2, 1 of 2 left"), named with the game's
  own words; the game pools a multiclass character's slots, so only a warlock's pact slots
  make a second row. The row is read only: a level's filter is on the bar's own box. The game
  lists every level up to the highest with a maximum of 0 for those the character has no slot
  of ("level 8, 0 of 0" heard with only levels 1 and 2); those are left out.
- **ActiveInterruptList**: `ReactionsLineBtn` (arg `ToggleInterrupts`) listing `ls.VMInterrupt`
  (PlayerCharacterProperties.Interrupts).
- **BottomLinks** (deck tabs): `HotbarDeckButton_Reset`, `_Common`, `_Class`, `_Items`,
  `_Passives`, `_Custom` (`SetCurrentShownDeckCommand`, `SetIsShowingCustomDeckCommand`,
  `IsShowingCustomDeck`).
- **RightPart**: `MovementCircle` (movement left), `EnterFTBButton` (turn-based mode,
  `ToggleTurnBasedMode`), `RestMenu` (short rest, long rest, go to camp; tooltip "Меню лагеря и
  отдыха"), `hotbarOptions`: `LockHotbarButton` ("Блокировка переключения панели быстрого
  доступа", `LockHotBarCommand`, `PlayerCharacterProperties.HotBarUnlocked`),
  `IncreaseHotbarRowsButton` ("Добавить строки"), `DecreaseHotbarRowsButton` ("Убрать строки").
- Keyboard shortcuts on the bar itself: `LaunchJump/Shove/Throw/HideActionBinding`, shown as the
  Common slots' `HotKey` (Ctrl+Z, Ctrl+V, Ctrl+X, Ctrl+C). Number keys (`UISelectSlot1..12`)
  act on the Custom bar only; it is filled by dragging (`DragSlotCommand`,
  `DragCharacterActionCommand`, `DropOnHotBarCommand`, `SwapSlotCommand`, `ClearSlotCommand`).
- Combat-only parts (End turn, Flee) were not visible out of combat: `EndTurn`, `CancelEndTurn`,
  `Flee`, `PlayerCharacterProperties.CanEndTurn` / `EndTurnRequested` / `CanFlee`.

Button `Command` bindings do not read through `GetProperty` (nil); the command names above come
from the DCHotBar property list and the element names.
