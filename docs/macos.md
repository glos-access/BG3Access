# BG3 Access on the Mac

Русская версия: [macos.ru.md](macos.ru.md)

BG3 Access also runs in the Mac version of Baldur's Gate 3 and speaks through VoiceOver. It is new: there is no
release for the Mac yet, and not everything has been played through.

## What you need

- A Mac with an Apple chip (M1 or newer) and macOS 14.7.1 or newer, as the game itself asks for.
- Baldur's Gate 3 from Steam. The Mac App Store version does not work: macOS shuts it off from other programs.
- VoiceOver switched on.

## Installing

1. Unpack `BG3Access-mac-<version>.zip` and open "BG3 Access".
2. macOS stops the app the first time, because it is not signed by a developer Apple knows. Close the message. Open
   System Settings, Privacy & Security, go to the end of the page and press "Open Anyway" beside BG3 Access. The button is
   there for about an hour after you tried to open the app. macOS asks for your password, then the app opens.
3. Choose "Install". macOS may ask whether BG3 Access may use the Documents folder: allow it, the game keeps its mods there.
4. If the game has never been started, BG3 Access offers to start it once so that it makes its folders.
5. The app asks whether Steam shall start the game with BG3 Access as well. If you say yes, Steam closes for a moment and
   opens again, and from then on its Play button is enough.

Nothing in the game's own folder is changed, so a game update cannot remove BG3 Access. After an update of the game
it may still need a new version of BG3 Access; the app tells you when your game is newer than the one it was checked with.

## Playing

Press Play in Steam, or open BG3 Access and choose "Start the game". Larian's start window is skipped. The first
words come after a few seconds, while the game loads.

## Keys

The keys are those of [keys.md](keys.md). On a Mac keyboard:

- Ctrl is the Control key, not Command.
- Delete is the forward delete key: Fn and Backspace on keyboards without one.
- Home, End, Page Up and Page Down are Fn with Left, Right, Up and Down Arrow.
- Letters are named by their place on an American keyboard. On a German one Y and Z are swapped, so the jump, Ctrl+Z in the
  list, is Control and the key with the Y on it. In the game BG3 Access names its keys as they are printed on a German
  keyboard when the game is in German, and on a French one when it is in French. For any other keyboard choose "Keyboard
  layout" in the mod's settings, Ctrl+Shift+M.
- Backslash, which puts an action on a number key, is the key left of Return: # on a German keyboard.
- F1 to F12 may need the Fn key as well. You can change that in System Settings, Keyboard, Keyboard Shortcuts, Function Keys.

macOS itself uses Control with Up Arrow and Down Arrow for Mission Control, and Control with F1 and F2. Switch these off in
System Settings, Keyboard, Keyboard Shortcuts, sections Mission Control and Keyboard. After installing, BG3 Access names
those that are still on.

VoiceOver takes the arrow keys and letters for itself while Quick Nav is on. Switch both kinds off for the game: VO, Shift
and Q for the arrow keys, VO and Q for the letters. VO stands for the VoiceOver keys, Control and Option.

## What VoiceOver says

What you press is answered at once and cuts off what was being said. What the mod says by itself, a fight's events for
example, waits until VoiceOver has finished; lines that wait together come as one. The Control key silences VoiceOver and
drops what is waiting.

## Known gaps

- Windows of other mods, such as Mod Configuration Menu, are read and can be used, but they are not drawn on the screen.
- Controllers are built in but have not been tried with a real one yet.
- Mods that change passives or interrupts while the game runs do not reach the game's own copies of them.

## Reporting a problem

Open BG3 Access and choose "Save a report". It puts a zip file on the Desktop with the logs of the last starts, the mod's
records of the last two days and the game's crash reports. The logs hold everything that was spoken. Nothing is sent by itself.

## Removing it

Open BG3 Access and choose "Remove". The mod, the library, the moved keys and Steam's launch options go back to what they
were. Saved games stay. Then put the app into the Trash.

## Sources

- https://support.apple.com/en-us/102445 (opening an app macOS stops)
- https://support.apple.com/guide/voiceover/quick-nav-vo27943/mac (Quick Nav)
- https://support.apple.com/en-us/102650 (Fn with the arrow keys)
