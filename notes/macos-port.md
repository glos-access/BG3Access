# macOS port

State 2026-12-29: the whole Windows extender runs in the native Mac game, with an installer app for players. The port is the
folder `macos/` of our extender (`external/bg3se`), with a README of its own, and stands on that extender's main of 2026-12-28
(37af8cbb). No release yet.

"The player" in this file is the Mac's first one, not the player of the other notes. That player has played with the port since
the evening of 2026-12-24 and heard the start pages, the main menu, five pages of the options and the automatic lines of a fight.
Everything else was played silently: the mod's words were read in the log.

## The short answer

- We port our own Windows extender (`external/bg3se`), not the foreign Mac one. The Lua layer runs unchanged.
- The Mac program carries its real C++ function names, which the Windows one does not. That is what makes it possible:
  765,426 names in 4.1.1.7854485 (`probes/macos/look.py`). 139 functions and variables are bound by name
  (`macos/bindings.txt`), so a game update needs no new addresses, only a look at what changed its form.
- Not done: see "What is missing".

## The port of our own extender

Decided 2026-12-24 after a compile test.

Why: Larian builds the Mac game from the same sources with Apple's compiler and library. The
extender's type definitions, compiled with the same compiler, get the Mac layouts by themselves.

Proven, all with Apple clang 21:

- `GameDefinitions/EntitySystem.h` and `Components/All.h` compile without an error, and so do the
  interface, level, path, template and input types and the whole Lua binding, after about ten small
  corrections and a replacement for `windows.h` (`macos/compat/`).
- `sizeof` of 1,074 component types was compared with the sizes the foreign fork read out of the
  running Mac game (`ghidra/offsets/components/live_component_sizes.json` there): 247 are in both
  lists, 246 are equal. The one difference, `eoc::BoundComponent`, is a pointer entry. Against the
  fork's list from the disassembly 699 of 733 are equal; most differences are pointer entries too.
- `ls::STDString` is a plain `std::basic_string` with a 32-bit `size_type`. Apple's library makes that
  16 bytes, the size the fork measured. No string class of our own is needed.
- The generators `make_enumerations.py`, `make_property_map.py` and `make_events.py` run unchanged.

The manager classes differed at first. Four rules explain the differences; they were read out of the
program file of 4.1.1.7854485 on 2026-12-24 (`probes/macos/look.py code ...`):

- The game's locks are its own, built on the system's semaphores: `ls::CriticalSection` takes 20 bytes
  (event, lock count from -1, recursion, the kernel's thread number, spin count 4000), `ls::SRWKernelLock` 12.
  The port has the same types and calls the game's own functions for them.
- What Windows aligns to 64 bytes for the processor's cache is aligned to 128 (`SE_CACHE_LINE`), but
  `ui::UnsafeMessageQueue` stays at 64 (constructor `gui::GameUI::GameUI()`).
- Listener classes have a second table of functions on Windows and one on the Mac, so every class is 8 bytes
  shorter after each of them (`SE_LISTENER_BASE`). The lists of the event managers hold the listener itself.
- `std::list` and `std::map` of the story engine are the ones of libc++: a list is its own end node, a map
  has no end node to test for and holds its size.

One field was added: `ls::ResourceManager` clears two pointers before its first map, not one.

Checked against constructors and accesses in the program or the fork's live measurements, all equal:
`ecs::EntityWorld` (8 fields), `ecs::ImmediateWorldCache` (3), `ecs::EntityStorageData` (6), `gui::GameUI` (12, as
far back as the tooltip manager at 0x2500), `ui::NoesisUIManager` (canvas +0x60, lock +0x198), `ecl::EocClient`
(state machine 0x88, game client 0x90, world 0x1a0), `net::GameServer` (0x650, 0x694, 0x698, 0x6b4),
`net::AbstractPeer` (message factory 0x1f8, protocol map 0x2e0), `ls::ResourceManager` (banks 0x28, lock 0xb8,
interface 0x128, size 0x140), the function table of the story engine (0x5ff0, 0xbfd8), and in
`eoc::EoCGlobalSwitches` the language at 0xc0. The fork's claim that no field of the global switches fits is
wrong at least up to there.

By value: a structure of up to 16 bytes that the compiler may copy freely travels in registers on the Mac;
on Windows the address of a copy is passed for everything that is not 1, 2, 4 or 8 bytes. The game's component
events hand over an `ecs::EntityRef` like that (`ComponentEventEntity`), and `TypedHandle` has the compiler's own
copy functions on the Mac for the same reason. A pointer to a member function takes 16 bytes (sound settings
in the global switches).

Call forms: the compiler dropped parameters that a function of the program does not use. `ls::MemoryManager::
Allocate(size, kind, int, alignment)` is called with (size, alignment). So every bound function is looked at
before it is called. `App::App()` and `ecl::GameStateMachine::Update` were merged into other functions: the
port enters at `BaseApp::Start(ls::InitStruct*)`, where memory and strings are ready, and takes
`App::Update(ls::GameTime const&)` as the client's frame.

The optimizer also turns references to small values into the values: `eoc::spell_cast::GetEntityLevel(view, entity,
manager)` takes the world, the handle and the manager there. Three floats travel in registers, an optional of up to 16
bytes too, and the place for a result comes first, before `this` (`ls::InputManager::FireInputEvents`,
`eoc::SpellPrototype::GetSpellConditions`). `macos/TargetChecks.inl` turns these calls round for the shared code. The
values for the hit chance were read in `ecl::CharacterTask_Spell::GetTaskInfo`, which fills the game's own panel.

Function tables (2026-12-24, 20:00). Apple's compiler gives a class with a virtual destructor two entries for it,
Microsoft's one, and Microsoft's puts functions of one name in the opposite order. Where the extender describes a
class by its table, the Mac needs its own order: `ls::ObjectVisitor` (61 entries), `net::AbstractPeer` (sending is
at 25 and 26), `net::BitStreamSerializer`, `ww::WwiseManager` (81 entries; ids come back as values) and the tests of
`phx::PhysXScene`. All 797 calls through tables in our code were listed with libclang and compared with the game's
tables (`probes/macos/virtual-calls.cpp`); the others agree.

Empty bases: two bases of one empty type cannot lie at one address there. `ProtectedGameObject` therefore has no
common base on the Mac; before, the list of entity handles began 64 bytes too late and every living entity counted as
dead. `probes/macos/moved-members.py` finds such classes in the compiler's layouts. Three nested `std::variant` types
are still moved by 8 bytes for the same reason: `StatsExpressionInternal::Param`, `GlobalConfigParameter::Value` and
the parameters of `esv::spell_cast::SystemEvent` and `PreviewSetRequest`. The mod does not read them.

Variants keep the number of the stored type in one byte in the game; libc++ takes four unless
`_LIBCPP_ABI_VARIANT_INDEX_TYPE_OPTIMIZATION` is defined for the whole library.

The Mac parts are in `macos/` of the port:

- `compat/` and `Platform.cpp`: the Windows types and functions the shared code uses.
- `Hook.cpp`: inline hooks of our own instead of Detours. Three instructions are moved, addresses taken
  relative to the instruction are worked out anew, the page is swapped as a whole. Dobby is not used:
  the foreign fork had heap corruption when it moved an ADRP. Tested with `tests/hook-test.cpp`.
- `Symbols.cpp`: names to addresses out of the running program's own symbol table.
- `bindings.txt`, `bind.py`, `Bindings.cpp`: which game functions and variables the extender takes.
- `Input.mm`: keys at the game's view `LSMTLView`, before the game sees them; no permission needed.
- `Speech.cpp`, `SpeechPacing.h`, `VoiceOver.cpp`: Prism's Mac library, one worker thread the main thread never waits for,
  and the queue VoiceOver does not have; see "Speech".
- `ExtenderFolder.cpp`: where `Ext.IO` keeps its files; see "The mod's own files".
- `compat/lua-locale.h`: Lua keeps the rules of the "C" locale; see "Locale".
- `Pad.cpp`: controllers and the mouse, see "Controllers".
- `TargetChecks.inl`, `FlightPath.inl`: hit chance, target, sight and flight path checks in the form Windows calls them.
- `ConsoleSocket.cpp`: the console, `nc -U "$HOME/Library/Application Support/BG3Access/console"`.
- `NullBackend.inl`: mod windows exist and answer but are not drawn.
- `noesis-headers.py`: puts two virtual functions of the interface headers back into the order the
  Mac's compiler needs. The interface functions themselves come from the game (101 of them).

- `OsirisWrappers.cpp`: the story engine, `libOsiris.dylib`, by its exported names; the node kinds by their tables.
- `CrashReporting.cpp`: the place of a crash goes to `extender.log` as `CRASH` with the calls that led there, an end by
  `abort` too. It asks for no memory: until 2026-12-25 it did, met the damage that had crashed the game, and the game stood
  still, silent, instead of ending. A second thread ends the game when the report takes longer than 5 s.

Left out on purpose: the updater, Larian's and the extender's crash windows, Optick, the picture of mod windows (they
exist, answer and are read).

### The tick

On Windows the client's hook sits behind the state machine: our Lua tick comes after the state's step and before the world's
update. The state machine is part of `App::Update` here, and until 2026-12-25 the tick ran after the whole of it. By then
`App::Update` has started the workers on the path grid, the surfaces and the shroud (`ecl::AIBatch` at +0x1378 and two more),
and `App::SyncGameJobs` waits for them only at the start of the next frame. A path search of ours and one of the worker then
ran on one `eoc::AiGrid` (`UpdatePathfinding` takes `Paths[0]` and shared lists, without a lock), which damaged the memory:
four crashes in the player's game that day. Now the tick runs in front of `ecs::EntityWorld::Update`, which `App::Update`
calls once per frame for the client's world on the same thread (+0x87c): the place it has on Windows
(`ScriptExtender::OnWorldUpdate`).

Proven with `probes/macos/path-stress.lua`, which gives both threads path searches all the time: the old library was dead
within seconds, at the place of the player's reports (`UpdatePathfinding` +3592); the new one ran 301 s with 17,562 searches
of ours and 17,556 of the worker. With an idle worker the old one had
held for 60 s: a quiet scene proves nothing.

The server's tick was right: `esv::GameStateMachine::Update` is a function of its own.

### Speech

VoiceOver keeps no queue for programs. Measured on 2026-12-25 against its own sound log, which macOS writes
(`log show --predicate 'process == "VoiceOver"'`; "client starting", "client stopping", and
"mDataByteSize (0)" at the end of each utterance):

- `tell application "VoiceOver" to output` cuts off what is being said. That is Prism's first way and the one the game uses
  (Apple events `VOAS outp` in the log, answered in 1 to 4 ms, long before anything is spoken).
- An announcement (`NSAccessibilityAnnouncementRequestedNotification`) of middle or low priority waits for speech that is no
  announcement. There is one place to wait; the next one takes it, and an announcement cuts off an announcement.
- `output` clears both. `last phrase` changes when a line is accepted, not when it is spoken.
- At the start of the player's fight twelve lines came in five seconds; VoiceOver spoke for eight. The player: "the lines do
  not wait for each other, they are skipped".

So `Speech.cpp` keeps the queue. A line of a key press goes out at once and drops what waits; the others wait for the end of
the line before, and those that waited together go out as one. The end is seen from outside, without a permission:
`proc_pidinfo` gives the thread changes of the VoiceOver process, about 1950 a second while it speaks, 800 from the last
syllable on, 100 once its queue has stopped 0.4 s later; `kAudioProcessPropertyIsRunningOutput` turns off 2 s after that. The
figures depend on the device, so a line is measured against its own middle value (`EndOfSpeech` in `SpeechPacing.h`). The gap
between two lines is 0.1 s and VoiceOver's own start. The Control key, which silences VoiceOver, drops what waits.

Every spoken line leaves `[voice] 158 letters, 4 lines: 6.95 s, fallen (1578)` in the log: how long it took and how its end was
seen ("fallen" is the normal one; "limit" or "not heard" in number would mean that the measure does not fit that Mac). In the
silent test mode the lines take the time they would, and joined ones are written out.

Checked with the real VoiceOver, five lines in two seconds: all spoken, none cut. Not yet tried in the game by ear, nor with
Bluetooth headphones or another voice.

### Locale

The game calls `setlocale(LC_ALL, "")`. In a UTF-8 locale macOS counts the byte A0 among the spaces, the second byte of the
no-break space, "à" and the Russian "Р"; Lua's `%s` cut such characters in half, Prism refuses a line with half a character, and
the line was silent: 682 texts of the German game, 9,435 of the Russian, 102,760 of the French. `compat/lua-locale.h` is put in
front of Lua's sources and gives them their own character classes, number formats and order. `Speech.cpp` also drops broken
bytes instead of the line, and says so in the log.

### The mod's own files

`Ext.IO` writes to `~/Library/Application Support/BG3Access/Script Extender`, not to the player's folder: that lies in Documents,
which macOS may keep in iCloud, and to open a file there took up to 3.3 s on the game's own thread, 33 s in one evening (a sample of
the game showed it standing in `open`). At the first start the library takes over what is in the old folder except old logs, and
waits at most 20 s for iCloud. The savegames stay where the game wants them; the start script fetches the two newest.

`extender.log` has five older ones beside it (`extender-previous.log`, `-2` to `-5`); callbacks are written from 40 ms on.

### The pointer

`ls::Cursor::m_ptr` is not Windows' `ls::gCursor`: the class holds the pointer's pictures (240 bytes, two strings in front), and
`Ext.Input.RestCursor` would have written the pointer's place over the strings whenever the mouse rested on the interface. It is no
longer bound; `RestCursor` sends the game's window a movement instead (`MovePointer` in `Input.mm`), and the system's pointer stays.
Seen live: `Ext.Graph.MouseOver` gives the new place and "interface" over the bar, no interface at the resting places. Its `MouseX`,
`MouseY` stay 0 on the Mac.

`Ext.Input.GetKeyLabel(scancode)` gives what the player's keyboard prints on a key; only here so far (German layout live: 28 is Z,
29 is Y, 51 is Ö). The Lua layer does not ask it yet: `Lang.keyName` still goes by the game's language or the layout picked.
`Ext.Navigation.GetKeySign` of glos-access/bg3se#20 asks the same on Windows, through a function that lies in `SDL.cpp`, which is empty on the
Mac. `KeyLabels.mm` has the Mac's own (`keyboard::SignOn`), compiled as soon as the header `KeySign.h` is there. Without it the game would
crash as the first key is named: the linker lets a missing name pass (`-undefined dynamic_lookup`), the library loads, and the first call ends
in nowhere (tried with a small library, 2026-12-29). `macos/tests/keylabels-test.mm` checks both against the system's German, French, American
and Russian layouts; with #20's header 22 of 22, not tried in the game.

### Forms of hooked functions

A hook must have every parameter of the function, or it destroys the ones it does not know. `RPGStats::ParseDataBuffer`
gives a structure back, so the place for it comes first, before `this`; the hook without it crashed the start
(2026-12-24, 21:07). Look at the registers with `ask.py regs` before hooking or calling anything. Read so far:

- `RPGStats::ParseDataBuffer(result, this, buffer)` stands in for Windows' ParseDataBuffers: it is called for every file,
  the first call after the loading began is the moment. `gui::GameUI::UpdateFromUI(this, time)` stands in for the
  predicates manager's step (`Ext.UI.Defer`).
- `esv::functor::ExecuteStatsFunctors(result, functors, context)` and `StatsFunctorDealDamage::Execute` (18 values, ten of
  them on the stack) have the form of Windows. The damage dealt is in `Result.Attack`, not in `Result.Hit`.
- `AppliedMaterial::TryOverrideTexture2DParameter` takes the parameter's name as its number, `LoadVirtualTexture` no material,
  `esv::SurfaceActionFactory::CreateAction` two values more.
- Windows changes one instruction of `ls::ModuleSettings::IsModded` for achievements. Here `ls::ModuleShortDesc::
  IsStandardModule` answers yes while `esv::AchievementManager::UnlockAchievement` runs.
- `(anonymous namespace)::tls_CurrentBankType` says whether a thread works with the client's or the server's templates.

### The flight path

Read in `ecl::spell_preview::PreviewSystem::UpdateProjectileAndThrowPaths`. The preview's entry, the segment query and the
fifteen captures of the step's callback are those of Windows; the sampler is `eoc::PathPreviewer` (Init and
UpdatePositions at 2 and 4 of its table, 1 and 3 on Windows). The check that picks one of several trajectories is part of
its caller there and was written anew from it (`CheckProjectileTemplate`): it walks the path from the aim back to the launch.
Proven in the first fight (21:12): creatures on the same deck are reached, with the aim at the body (1.7 m above the feet)
and the target as the thing hit; the 17 on the deck above are interrupted at the height of the floor between.

### What main's extender brought on 2026-12-29

- Key bindings (`Ext.Input.GetBindings`, `AddBinding`, `RemoveBinding`; the off switch Ctrl+Shift+F11 gives the game its plain keys back
  with them): `macos/InputBindings.inl`. `ls::InputScheme::AddInputBinding` and `RemoveInputBinding` are there by name, the second
  answers nothing. The reader of a binding text is part of `ls::InputManager::LoadInputScheme` and was written anew from it. The writer of
  the player's file, `ls::InputManager::SaveInputScheme`, belongs to the manager and not to its table (`OnSaveBindings` asks for that).
  Live: given, refused and taken back with main's own words; a key bound in the game's options while one was lent was written to the
  file, the lent one was not, and it was there again afterwards. The game writes all 222 events there, not only the changed ones.
- Where a shot aims (`WriteHover`): the pad's target cycle has the point inside `ecl::PickingHelper::SelectObject`, the middle of the body by
  `eoc::BoundComponent::GetCenter(2)`. `AimPoint` in `TargetChecks.inl` asks the same. Live: 1.00 m over the feet of the character.
- Whose an item is (`IllegalInteraction`): `ecl::Item::AllInteractionsLegal` and `PublicDomainInteractionsLegal`; the client item has its
  entity at +0x10 and its template at +0x40 as on Windows, the template's two flags lie at 0x546 and 0x548. Live: 84 of 86 answered, the
  other two are no items. An owned thing has not been met yet.
- Letters typed in a list: `TypedLetter` in `KeyLabels.mm`, from the same table as the key labels; a dead key is no letter. Live.
- Reads that may fail (the fog of the map) go through the kernel (`TryCopyMemory`), where Windows catches an exception. Live.
- `make_property_map.py` keeps a member's `__APPLE__` condition now. Until then the three conditions were put into the generated file by
  hand, and the first run of the generator lost them.
- The memory in the savegame (`a11y-knowledge`) works: the old files were taken over, saved with a quick save and read from it.

### Shift and Ctrl that stay held

Left Shift is the game's `ClimbingToggle` and left Ctrl its `DestructionToggle`, each a mode for as long as the game counts the key
as held (`ecl::CharacterInputHandler::HandleInput` writes +0x4d and +0x4f of the player's entry in `ecl::GameInput`). A key that stays
held there makes I useless: with climbing on, walking (MoveTo) beats every use, with attack mode on an attack on the object does. The
player met it three times on 27 and 28 December 2026.

How a key can stay held (read in the program, 4.1.1.7854485): `-[LSMTLView flagsChanged:]` takes the key's number from the event but its
state from the general flag alone (0x20000 Shift, 0x40000 Ctrl, 0x80000 Option, 0x100000 Command). Of two Ctrl keys held together (the
left one silences VoiceOver, the right one presses Ctrl+Page Up) the first one let go is reported as still down, and nothing ever lets
it go. A release while the client's state machine is paused is lost to the character as well (`ecl::GameInput::OnInputEvent`, state 16).
Which of these it was for the player is not proven; the safeguard does not depend on it.

The safeguard is in `macos/Input.mm` with its rules in `macos/Modifiers.h`: the port keeps a ledger of what the game was told of each
of the eight keys. Every key event is compared with it, and an event the game would misread is passed on corrected; a key the system
says is up, and the game still has down for 0.3 s, is let go (`CheckModifiers`, once a frame, from `CGEventSourceKeyState`); losing the window
lets all of them go. Each time it writes `[keys] the game still held left Control, let go (<how>). Reports: ...` with the last reports of the
key, so the next log of the player's shows the trigger. Offline: `macos/tests/modifiers-test.cpp` (in `checks.sh`). Live on 2026-12-28: a
left Ctrl pressed without a release (`!flags 59 40001` in the test console) was let go after 0.49 s.

What the player's logs of 28 December 2026 show (21 lines, 16:08 and 17:27): each time the press was reported and the release never, for
left and right Shift, left and right Control and Command, 0.2 to 0.4 s after the press; no second modifier was held, so the case above is
not the player's. All were let go by the safeguard. Since 2026-12-29 the reports name the other keys of the chord as well
(`Ledger::Other`), which should tell what they have in common.

### Controllers

The game reads controllers through Apple's framework once per frame. `cocoa::MFIInputDevice::OnStickChanged(axis, value)`
gets sticks and triggers with SDL's axis numbers and range, `ls::InputManager::InjectInput(InputRawChange, bool)` every
button, key and mouse button. Both are hooked and the steps of `SDL.cpp` run there. Raw inputs 153 to 167 are SDL's buttons 0
to 14. Controllers Apple does not know (`cocoa::HIDInputDevice`) send one raw input per stick direction with a strength from
0 to 1; that way is written but untested. `probes/macos/pad.py` plays a controller in the test mode (`!pad connect`): the game
switches to its controller screens, chords, flicks, trigger chords, walking with the stick and the mod settings answered.

### Layouts corrected with the extender's own check

At the start of a session the extender compares its component sizes with the game's and writes `ECS INTEGRITY CHECK` to the
log. Four classes were off by 8 bytes, all corrected against their constructors: `ls::Scene` (lock from 0x40, lists from
0x50), `esv::Projectile` (no counter behind the table), `esv::projectile::InitializationComponent` (no pointer in front), and
`rf::CameraController`, which is no component but failed its property check (no second table, six matrices, no 16 bytes in
front of them). The check is silent now. Known and left: `esv::ZoneAction` is 0x18 longer in its parameters.

A class of the game that derives from another begins in the padding at the base's end; where the extender writes the base as a first
member instead, what follows lies 4 bytes too late. `stats::ModifierList` was one (its `Name` is at +0x5c, read in
`CNamedElementManager<CRPGStats_Modifier_List>::Insert`): `Ext.Stats.Get(id).ModifierList` gave a wrong name or ended the game (silent
game, 2026-12-28, 15:36). `[[no_unique_address]]` puts it right. No other class holds that manager as a member in front of a small field.

### Starting and testing

`tools/macos/start-game.sh` starts the newest build. Holding the Command key at the start opens Larian's launcher, `-NoLauncher 1`
prevents it. After a crash the game leaves a folder `ModCrashSanityCheck` and starts without any mod the next time;
the library removes that folder. `BG3ACCESS_TEST=1` is the silent test mode: speech goes to the log alone, the game
stays in the background, keys come through the console (`!key <the Mac's key number> [scag]`), a modifier alone through
`!flags <key number> <flags in hex>`, and `!peek <address> [words]` shows memory.

The foreign fork stays a reference for the Mac's way of starting games and for hook pitfalls.

## For players: the installer app

`tools/macos/build-app.sh` makes `dist/BG3 Access.app` and a zip of 9 MB: installer, starter and remover in system dialogs
(German, English, Russian). The player's pages are `docs/macos.md` and `docs/macos.ru.md`. Source: `tools/macos/installer/`.

- Nothing in the game's folder is changed. The library goes to `~/Library/Application Support/BG3Access/library`, the package,
  the entry in modsettings.lsx and the 15 moved keys go to the game's folder in Documents.
- The start script lies in `~/Library/BG3Access/start`, a path without a space: Steam for the Mac takes the first word of the
  launch options for the program and allows nothing before it (read in the foreign fork's `scripts/bg3w.sh`, which found it
  out on 2026-09-23). The options are `<script> %command%`; Steam hands over the app's folder. Steam reads its settings at the
  start and writes them when it quits, so the app closes it for the change.
- `/usr/bin/arch -arm64 -e NAME=value` sets the variables: system programs drop DYLD variables they inherit.
- Larian's mod policy: as on Windows, a profile with it at 0 loads no mod; the app asks (notes/first-start.md).
- Edge panning, which Windows' installer switches off in config.lsf, is switched off by the library at every start
  (`AllowEdgePanning` in ScriptExtenderSettings.json gives it back).
- The app names shortcuts macOS keeps for itself: numbers 32 and 33 (Control with Up and Down Arrow), 12 and 7 (Control with F1 and F2) in
  `com.apple.symbolichotkeys`, read on this Mac, and `com.apple.keyboard.fnState`. `PushSymbolicHotKeyMode` could switch them
  off for the game alone, but needs the accessibility permission and would take Command-Tab as well: not used.
- Not signed by a known developer: macOS stops a downloaded copy once ("Open Anyway").
- Tests: `tests/macos/files-test.cpp` and `tests/macos/installer-test.py`, both in a home folder of their own. Not tested: the
  dialogs with VoiceOver, closing and opening Steam, the start by Steam's Play button, a game that never ran.

## What is missing

- Not heard by a player yet: world sounds, a real controller, the installer's dialogs, the start through Steam's Play button.
- `Sync` of passives and interrupts for other mods (`PassivePrototype::Init`, `InterruptPrototype::Init` and the parser of static
  boosts are part of the loading function there) and `SetRawAttribute`: both answer with an error, nothing crashes.
- The picture of mod windows, blend shape weights, the names inside nested variants (below).
- A build by Actions.
- README.md, README.ru.md and the key lists do not mention the Mac yet; that belongs to a first release.

## Facts, and how each was proven

Game and machine, 2026-12-24:

- Steam's public build is 27290467 of 2026-12-10, the same number for Windows, macOS and Linux. The
  macOS depot 1419660 takes 156.49 GB installed and 128.67 GB to download (api.steamcmd.net).
- That build is game version 4.1.1.7854485 (bg3.wiki, Patch notes).
- Larian's minimum for the Mac is macOS 14.7.1, M1, 8 GB RAM and 150 GB on an SSD; recommended are
  an M1 Pro and 16 GB (baldursgate3.game, System Requirements).
- Developed and tested on an M1 with 8 GB of memory and macOS 27.2. The silent test game takes 0.7 to 0.9 GB of memory and
  loads a saved game in 60 to 90 seconds.

The foreign Mac Script Extender, read in its source and not run by us: tdimino/bg3se-macos, v0.44.0 of 2026-09-15, and
its fork mageweaver/bg3se-macos, v0.49.0 of 2026-09-29. It runs client and server Lua in one state on the server's thread,
sends every interface call to the main thread, has no commands and hardly any properties of interface elements, and takes keys
by an event tap that cannot keep one from the game. That is why our own extender was ported instead.

The Lua layer, run here:

- The 44 Lua tests of main 396983d pass on the Mac with the extender's own Lua dialect (`tools/macos/test-lua.sh`, 2026-12-29).
  Only `localization` had to learn to list files without Windows' `cmd`.
- Stock Lua 5.4 is no stand-in: it takes the environment of `load(source, environment)` as the fourth argument, and one
  test file has more local variables than it allows.

Speech, built and started here:

- Prism v0.18.2 builds for arm64 with the backends VoiceOver and AVSpeech, and reports both as
  usable on this Mac.
- Its VoiceOver backend needs a program window. A command line tool gets AVSpeech instead, so a test
  without a window proves nothing about VoiceOver.
- It first asks VoiceOver by AppleScript, which can make macOS ask for permission once, and falls
  back to an accessibility announcement that needs none.
- Heard by the player 2026-12-24, 18:34, from a program with a window (`probes/macos/voiceover-speech.mm`):
  Prism chose the VoiceOver backend, the first sentence was cut off by the interrupting one, the
  queued one followed, 2 s later, when nothing was being said any more ("Speech" above).

## Building and testing

- `tools/macos/build-native.sh`: Prism and the extender, from a fresh checkout too (tried in an empty folder on 2026-12-29, three
  minutes on an M1). CMake can come from Kitware's macOS archive, unpacked into `build/macos/tools/cmake`; nothing is installed.
- `tools/macos/build-app.sh`: the installer app. `tools/macos/start-game.sh`: the game with the library just built.
- `tools/macos/test-lua.sh` and `probes/macos/checks.sh`: everything that can be tested without the game.
- `tools/macos/paths.sh` says where the scripts find the extender. Until the submodule stands at a commit with `macos/`, clone one
  that has it into `build/macos/se-port`.

The commands for the probes are at the top of each file in `probes/macos/`. For work on the port:

- `look.py` (names, instructions, tables, callers in the program) and `ask.py` (several questions at once; which
  registers a function reads).
- `loose.sh on` and `off`: the test game takes the Lua files of `lua/` instead of the package's; `off` at the end.
- `path-stress.lua`: load for the path search, see "The tick".
- `game.sh`, `key.py`, `pad.py`, `console.py`, `crash.py`: the silent test mode from outside: start, keys and controller with what
  the mod answers, Lua, memory, the system's crash report. A line `server` on the console sends the lines after it to the
  server's Lua, `client` back: `Osi.RequestActiveRoll`, `Osi.ActivateTrade` and `Osi.AddExplorationExperience` bring up the roll, trade and
  level-up pages in the first area.
- A fight for a test: on the server's console `Osi.CreateAt("5620024c-5d1b-477d-ace8-43e2275f6158", x+1.2, y, z, 0, 0, "")` (an intellect
  devourer), `Osi.SetFaction(id, "64321d50-d516-b1b2-cfac-2eb773de1ff6")`, `Osi.EnterCombat(id, Osi.GetHostCharacter())`; `Osi.Die(id)` ends it.
  `Osi.AddBoosts(me, "IncreaseMaxHP(80);", "", "")` keeps the character alive.
- After the folder of the project has moved: remove `CMakeCache.txt` and `CMakeFiles` in `build/macos/se-build` and build again.
- After new members in `GameDefinitions` build with `build-native.sh`, or run `macos/pull-externals.sh` in the extender: both make the
  generated sources anew.
- `checks.sh`: builds and runs all checks that need no game side by side (hook, platform, symbols, modifiers, key labels, folder, crash, speech, Lua
  locale, installer and its text rules, moved classes), a few seconds; `checks.sh speech` runs one. All passed on 2026-12-29. `installer`
  needs the app and the installed game.
- `virtual-calls.sh` and `moved-members.sh`: run both after changes to the extender's class definitions. `virtual-calls.sh` lists classes
  without a table of their name and, with "as", those whose function has another name in the game: only `GetPropertyType` (`GetType`)
  and `GetType` (`GetUserType`) on 2026-12-29, both at the right place.

## Pitfalls

- The Noesis header archive seems to order `TypeProperty::Get` and `GetCopy` for the Microsoft
  compiler: `TypePropertyImpl.h` lists them the other way round. Called through it on macOS, they
  would then reach the wrong function. `GetComponent` stands before both. At start,
  compare a few virtual function slots with the exported functions and refuse to run on a mismatch.
- Functions that return a Noesis `Ptr` or a structure need the real return type. The fork crashed
  several times on a plain pointer; compiling against the headers gets it right by itself.
- A name in the symbol table does not prove the calling convention: the linker's optimizer changed
  some local functions (the fork's `docs/PORTING.md`, "ABI CHANGED").
- Prism speaks on the main thread. The main thread must never wait for the speech worker, not even at
  exit, or both stand still.
- Keys: macOS itself takes Ctrl+Up and Ctrl+Down (Mission Control) and Ctrl+F1; on the development Mac they are switched off and
  the F keys are plain F keys. Home, End, Page Up and Page Down are Fn with an arrow key on keyboards without them.
- The game counts the modifier keys itself (`flagsChanged:`): a simulated key with a modifier needs those events as well.
- Its `flagsChanged:` takes a key's state from the general flag, so of two Shift or two Ctrl keys held together the first stays pressed for
  the game: "Shift and Ctrl that stay held", above. Losing the window does let the keys go, through `BaseApp::OnFocusChange` and
  `ReleasePressedKeys` (read on 2026-12-28; the opposite stood here before).
- The player folder lies in Documents, which macOS may keep in iCloud: with little space free it moves files out of the
  Mac minutes after they were written (`ls -lO` shows `dataless`), savegames too. On 2026-12-25 the silent test game
  stood still for over a minute on such a savegame, until `brctl download <file>` fetched it. Fetch the newest savegame
  before a test; a player with a full disk may meet the same at "Continue".
- A loose module is not enough for a reload: `Mods.BG3Access.A11yBoot.reload()` needs every module loose, as `just push` copies
  them (`probes/macos/loose.sh`). Remove them all afterwards, or they win over the next package.
- Lines of `extender.log` end in a carriage return; a script that compares them whole finds nothing.
- `game.sh` plays with the player's own savegames folder. Look before and after (`find ... -newer`) and take away what the test
  has saved. Delete such a savegame on the game's own load page: the game keeps a second copy of savegames and settings in Steam's
  cloud folder (`Steam/userdata/<number>/1086940/remote`, `_SAVE_Public` and `_PROFILE_Public`) and brings back at the next start what is
  newer there. A test save moved out of the player's folder was back, and so were a key and an option of the test, because the files put
  back had kept their old date (2026-12-29). Put `inputconfig_p1.json` and `config.lsf` back in both places, without `cp -p`. A binding
  changed in the options also leaves `inputconfig_p2.json` to `p4.json` with `{}`.

## Open questions

- Shall a Mac app be part of the next release, with which version number, and shall Actions build it?

## Sources

- https://github.com/tdimino/bg3se-macos
- https://github.com/mageweaver/bg3se-macos
- https://github.com/tdimino/bg3se-macos/issues/102
- https://api.steamcmd.net/v1/info/1086940
- https://bg3.wiki/wiki/Patch_notes
- https://baldursgate3.game/support/system-requirements_47
- https://support.apple.com/en-us/102650
