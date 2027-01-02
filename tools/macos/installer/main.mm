// BG3 Access for the Mac: puts the mod into the player's folder, starts the game with it, takes it out again.
// Built by tools/macos/build-app.sh. Everything is asked and told in system dialogs, which VoiceOver reads by itself.
//   "BG3 Access" --install | --remove | --status    the same without dialogs, for tests; BG3ACCESS_HOME stands in for the
//                                                   home folder then. --steam-on and --steam-off need it: they change
//                                                   Steam's settings there without closing Steam
// What changes on the player's Mac:
//   ~/Library/Application Support/BG3Access/library   the extender and Prism; game.txt, installed.txt and the logs beside it
//   ~/Library/BG3Access/start                         the script that starts the game with them
//   the game's folder in Documents                    Mods/BG3Access.pak, one entry in modsettings.lsx, 15 key bindings
//   Steam's launch options of the game                only when the player says yes
#import <AppKit/AppKit.h>
#include "Files.h"
#include <functional>
#include <string>
#include <sys/stat.h>
#include <sys/xattr.h>
#include <unistd.h>
#include <vector>

namespace {

constexpr char App[] = "1086940", Module[] = "BG3Access", Kept[] = ".before-bg3access", Made[] = ".bg3access-created";
NSString* const GameId = @"com.larian.bg3";
NSString* const SteamId = @"com.valvesoftware.steam";

NSString* S(std::string const& s) { return [NSString stringWithUTF8String:s.c_str()] ?: @""; }
std::string C(NSString* s) { return s ? s.UTF8String : ""; }

// German, English, Russian by the system's language.
NSString* T(NSString* de, NSString* en, NSString* ru)
{
    static int const language = [] {
        NSString* first = NSLocale.preferredLanguages.firstObject ?: @"en";
        return [first hasPrefix:@"de"] ? 0 : [first hasPrefix:@"ru"] ? 2 : 1;
    }();
    return language == 0 ? de : language == 2 ? ru : en;
}

// ---------------------------------------------------------------- files

bool Exists(std::string const& path) { return access(path.c_str(), F_OK) == 0; }

bool Read(std::string const& path, std::string& out)
{
    NSData* data = [NSData dataWithContentsOfFile:S(path)];
    if (!data) return false;
    out.assign((char const*)data.bytes, data.length);
    return true;
}

bool Write(std::string const& path, std::string const& text, mode_t mode = 0644)
{
    [NSFileManager.defaultManager createDirectoryAtPath:S(path).stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
    NSData* data = [NSData dataWithBytes:text.data() length:text.size()];
    return [data writeToFile:S(path) atomically:YES] && chmod(path.c_str(), mode) == 0;
}

// The new file comes under its name in one step: a game that runs keeps the old one. Files of a downloaded
// program carry a mark that would keep the system from loading them; the player has already agreed to open us.
bool Copy(std::string const& from, std::string const& to, mode_t mode = 0644)
{
    std::string data;
    if (!Read(from, data) || !Write(to, data, mode)) return false;
    removexattr(to.c_str(), "com.apple.quarantine", 0);
    return true;
}

void Keep(std::string const& path) { std::string text; if (!Exists(path + Kept) && Read(path, text)) Write(path + Kept, text); }

// ---------------------------------------------------------------- where everything is

struct Places
{
    std::string Home, Support, Start, Player, Steam, Payload, Game, GameVersion;
    std::string Order() const { return Player + "/PlayerProfiles/Public/modsettings.lsx"; }
    std::string Keys() const { return Player + "/PlayerProfiles/Public/inputconfig_p1.json"; }
    std::string Settings() const { return Player + "/PlayerProfiles/Public/config.lsf"; }
    std::string Package() const { return Player + "/Mods/BG3Access.pak"; }
    std::string Library() const { return Support + "/library/libbg3access.dylib"; }
    std::string Record() const { return Support + "/installed.txt"; }
};

std::string Version() { return C([NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"]); }

bool IsGame(std::string const& app) { return Exists(app + "/Contents/MacOS/Baldur's Gate 3"); }

Places Find()
{
    Places p;
    auto home = getenv("BG3ACCESS_HOME");
    p.Home = home ? home : C(NSHomeDirectory());
    p.Support = p.Home + "/Library/Application Support/BG3Access";
    p.Start = p.Home + "/Library/BG3Access/start";
    p.Player = p.Home + "/Documents/Larian Studios/Baldur's Gate 3";
    p.Steam = p.Home + "/Library/Application Support/Steam";
    p.Payload = C(NSBundle.mainBundle.resourcePath) + "/payload";
    std::vector<std::string> folders{ p.Steam };
    std::string text;
    if (Read(p.Steam + "/steamapps/libraryfolders.vdf", text))
        for (auto const& folder : files::LibraryFolders(text)) folders.push_back(folder);
    for (auto const& folder : folders)
        if (auto app = folder + "/steamapps/common/Baldurs Gate 3/Baldur's Gate 3.app"; p.Game.empty() && IsGame(app)) p.Game = app;
    if (p.Game.empty() && Read(p.Support + "/game.txt", text)) {
        while (!text.empty() && (text.back() == '\n' || text.back() == '/')) text.pop_back();
        if (IsGame(text)) p.Game = text;
    }
    if (!p.Game.empty()) p.GameVersion = C([[NSDictionary dictionaryWithContentsOfFile:S(p.Game + "/Contents/Info.plist")] objectForKey:@"CFBundleShortVersionString"]);
    return p;
}

NSRunningApplication* Running(NSString* identifier)
{
    // The list is kept up to date by the run loop alone.
    [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    for (NSRunningApplication* app in [NSRunningApplication runningApplicationsWithBundleIdentifier:identifier]) if (!app.terminated) return app;
    return nil;
}

std::string InstalledVersion(Places const& p)
{
    std::string text;
    if (!Read(p.Record(), text) || !Exists(p.Library())) return "";
    return text.substr(0, text.find('\n'));
}

// ---------------------------------------------------------------- putting it in and taking it out

NSString* InstallKeys(Places const& p, std::vector<NSString*>& report)
{
    std::string text;
    bool const fresh = !Read(p.Keys(), text);
    if (fresh) {
        std::string keyboard, pad;
        auto engine = p.Game + "/Contents/Data/Engine.pak";
        if (files::PackedFile(engine, "PlayerProfiles/Eoc/keyboard_1.json", keyboard) && files::PackedFile(engine, "PlayerProfiles/Eoc/controller_1.json", pad))
            text = files::MergeBindings(keyboard, pad);
        if (text.empty()) return T(@"Die Tastenbelegung des Spiels ließ sich nicht lesen.", @"The game's key bindings could not be read.", @"Не удалось прочитать назначения клавиш игры.");
    }
    // A file this app made, and nobody changed since, stays one of ours (Remove).
    std::string made;
    bool const ours = fresh || (Read(p.Keys() + Made, made) && made == text);
    auto moved = files::MoveKeys(text);
    if (!moved && !fresh) return nil;
    if (!fresh) Keep(p.Keys());
    if (!Write(p.Keys(), text)) return T(@"Die Tastenbelegung ließ sich nicht schreiben.", @"The key bindings could not be written.", @"Не удалось записать назначения клавиш.");
    if (ours) Write(p.Keys() + Made, text);
    report.push_back([NSString stringWithFormat:T(@"%d Aktionen des Spiels gehen jetzt mit Steuerung plus ihrer Taste.", @"%d of the game's actions now answer to Control plus their key.",
        @"Действий игры, которые теперь вызываются сочетанием Control и их клавиши: %d."), moved]);
    return nil;
}

// Nil when all went well, otherwise what stood in the way.
NSString* Install(Places const& p, std::vector<NSString*>& report)
{
    std::string order, meta;
    if (p.Game.empty()) return T(@"Baldur's Gate 3 wurde nicht gefunden.", @"Baldur's Gate 3 was not found.", @"Игра Baldur's Gate 3 не найдена.");
    if (!Read(p.Order(), order)) return T(@"Die Liste der Mods ist nicht lesbar. Wurde das Spiel schon einmal gestartet, und darf BG3 Access auf den Ordner Dokumente zugreifen?",
        @"The list of mods cannot be read. Has the game been started once, and may BG3 Access use the Documents folder?",
        @"Список модов не читается. Запускалась ли игра хотя бы раз и есть ли у BG3 Access доступ к папке «Документы»?");
    if (!Read(p.Payload + "/meta.lsx", meta)) return T(@"Diese App ist unvollständig. Bitte lade sie neu.", @"This app is incomplete. Please download it again.", @"Приложение повреждено. Скачайте его заново.");

    size_t from, to;
    bool const listed = files::ModEntry(order, Module, from, to);
    if (!listed && !files::AddModEntry(order, meta))
        return T(@"Die Liste der Mods hat eine unbekannte Form. Es wurde nichts geändert.", @"The list of mods has an unknown form. Nothing was changed.", @"Список модов имеет неизвестный вид. Ничего не изменено.");
    for (auto name : { "libbg3access.dylib", "libprism.dylib" })
        if (!Copy(p.Payload + "/" + name, p.Support + "/library/" + name, 0755))
            return T(@"Die Bibliothek ließ sich nicht kopieren.", @"The library could not be copied.", @"Не удалось скопировать библиотеку.");
    if (!Copy(p.Payload + "/start.sh", p.Start, 0755) || !Write(p.Support + "/game.txt", p.Game + "\n"))
        return T(@"Das Startskript ließ sich nicht anlegen.", @"The start script could not be made.", @"Не удалось создать сценарий запуска.");
    if (!Copy(p.Payload + "/BG3Access.pak", p.Package()))
        return T(@"Die Mod ließ sich nicht in den Ordner Mods kopieren.", @"The mod could not be copied into the Mods folder.", @"Не удалось скопировать мод в папку Mods.");
    if (!listed) {
        Keep(p.Order());
        if (!Write(p.Order(), order)) return T(@"Die Liste der Mods ließ sich nicht schreiben.", @"The list of mods could not be written.", @"Не удалось записать список модов.");
    }
    if (auto problem = InstallKeys(p, report)) return problem;
    Write(p.Record(), Version() + "\n" + p.GameVersion + "\n");
    return nil;
}

void Remove(Places const& p)
{
    std::string text, made;
    if (Read(p.Order(), text) && files::RemoveModEntry(text, Module)) Write(p.Order(), text);
    unlink(p.Package().c_str());
    if (Read(p.Keys(), text)) {
        // A file of ours that nobody changed goes; in any other only our own moves are taken back.
        if (Read(p.Keys() + Made, made) && made == text) unlink(p.Keys().c_str());
        else if (files::MoveKeys(text, true)) Write(p.Keys(), text);
    }
    // Larian's rules stay accepted: other mods need them as well.
    for (auto const& path : { p.Keys() + Made, p.Keys() + Kept, p.Order() + Kept, p.Settings() + Kept, p.Start, p.Support + "/game.txt", p.Record(),
            p.Support + "/library/libbg3access.dylib", p.Support + "/library/libprism.dylib" }) unlink(path.c_str());
    rmdir((p.Support + "/library").c_str());
    rmdir((p.Home + "/Library/BG3Access").c_str());
}

// ---------------------------------------------------------------- Steam's launch options

// Settings of every Steam account on this Mac that knows the game.
std::vector<std::string> SteamSettings(Places const& p)
{
    std::vector<std::string> found;
    for (NSString* account in [NSFileManager.defaultManager contentsOfDirectoryAtPath:S(p.Steam + "/userdata") error:nil]) {
        auto file = p.Steam + "/userdata/" + C(account) + "/config/localconfig.vdf";
        std::string text, options;
        if (Read(file, text) && files::LaunchOptions(text, App, options)) found.push_back(file);
    }
    return found;
}

bool StartsThroughUs(Places const& p)
{
    auto settings = SteamSettings(p);
    std::string text, options;
    for (auto const& file : settings) if (!Read(file, text) || !files::LaunchOptions(text, App, options) || options.find(p.Start) != 0) return false;
    return !settings.empty();
}

// Steam for the Mac takes the first word of the options for the program. What the player had for the game itself stays.
std::string OptionsWithUs(std::string const& start, std::string const& before)
{
    auto command = before.find("%command%");
    auto rest = command == std::string::npos ? before : before.substr(command + 9);
    auto first = rest.find_first_not_of(" \t");
    return start + " %command%" + (first == std::string::npos ? "" : " " + rest.substr(first));
}

bool SetSteam(Places const& p, bool on)
{
    bool all = true;
    for (auto const& file : SteamSettings(p)) {
        std::string text, options, kept;
        if (!Read(file, text) || !files::LaunchOptions(text, App, options)) { all = false; continue; }
        // The account's number is the folder's name.
        auto memory = p.Support + "/steam-" + C(S(file).stringByDeletingLastPathComponent.stringByDeletingLastPathComponent.lastPathComponent) + ".txt";
        bool const ours = options.find(p.Start) == 0;
        if (on == ours) continue;
        if (on) { Write(memory, options); Keep(file); }
        else Read(memory, kept);
        if (!files::SetLaunchOptions(text, App, on ? OptionsWithUs(p.Start, options) : kept) || !Write(file, text)) { all = false; continue; }
        if (!on) unlink(memory.c_str());
    }
    return all;
}

// ---------------------------------------------------------------- dialogs

int Ask(NSString* title, NSString* text, std::vector<NSString*> const& buttons)
{
    NSAlert* alert = [NSAlert new];
    alert.messageText = title;
    alert.informativeText = text;
    for (auto button : buttons) [alert addButtonWithTitle:button];
    // Escape leaves by the last button, whatever it is called.
    if (buttons.size() > 1) alert.buttons.lastObject.keyEquivalent = @"\e";
    [NSApp activateIgnoringOtherApps:YES];
    return (int)([alert runModal] - NSAlertFirstButtonReturn);
}

void Tell(NSString* title, NSString* text) { Ask(title, text, { T(@"OK", @"OK", @"ОК") }); }

// Waits until the condition holds, with a window that says for what. False when the time is up.
bool Wait(NSString* text, double seconds, std::function<bool()> done)
{
    NSWindow* window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 460, 90) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
    window.title = @"BG3 Access";
    window.releasedWhenClosed = NO;
    NSTextField* label = [NSTextField wrappingLabelWithString:text];
    label.frame = NSMakeRect(20, 40, 420, 36);
    NSProgressIndicator* bar = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(20, 14, 420, 16)];
    bar.indeterminate = YES;
    [bar startAnimation:nil];
    [window.contentView addSubview:label];
    [window.contentView addSubview:bar];
    [window center];
    [window makeKeyAndOrderFront:nil];
    NSAccessibilityPostNotificationWithUserInfo(window, NSAccessibilityAnnouncementRequestedNotification,
        @{ NSAccessibilityAnnouncementKey: text, NSAccessibilityPriorityKey: @(NSAccessibilityPriorityHigh) });
    NSDate* end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    bool ok = false;
    while (!(ok = done()) && end.timeIntervalSinceNow > 0) {
        NSEvent* event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:[NSDate dateWithTimeIntervalSinceNow:0.25] inMode:NSDefaultRunLoopMode dequeue:YES];
        if (event) [NSApp sendEvent:event];
    }
    [window close];
    return ok;
}

NSString* Join(std::vector<NSString*> const& lines)
{
    NSMutableString* all = [NSMutableString new];
    for (auto line : lines) if (line.length) [all appendFormat:@"%@%@", all.length ? @"\n\n" : @"", line];
    return all;
}

bool GameIsRunning()
{
    if (!Running(GameId)) return false;
    Tell(T(@"Das Spiel läuft noch", @"The game is still running", @"Игра ещё запущена"),
        T(@"Bitte beende Baldur's Gate 3 zuerst.", @"Please quit Baldur's Gate 3 first.", @"Сначала закройте Baldur's Gate 3."));
    return true;
}

void OpenSteam()
{
    NSURL* steam = [NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:SteamId] ?: [NSURL fileURLWithPath:@"/Applications/Steam.app"];
    [NSWorkspace.sharedWorkspace openApplicationAtURL:steam configuration:[NSWorkspaceOpenConfiguration configuration] completionHandler:nil];
}

// Steam reads its settings when it starts and writes them when it quits, so it must not run while they change.
bool ChangeSteam(Places const& p, bool on)
{
    NSRunningApplication* steam = Running(SteamId);
    bool const ran = steam != nil;
    if (ran) {
        [steam terminate];
        if (!Wait(T(@"Bitte warten. Steam wird beendet.", @"Please wait. Steam is closing.", @"Подождите. Steam закрывается."), 60, [] { return Running(SteamId) == nil; })) {
            Tell(T(@"Steam wurde nicht beendet", @"Steam did not close", @"Steam не закрылся"),
                T(@"Die Startoption wurde nicht geändert. Beende Steam selbst und öffne BG3 Access dann noch einmal.",
                  @"The launch options were not changed. Quit Steam yourself, then open BG3 Access again.",
                  @"Параметры запуска не изменены. Закройте Steam сами и снова откройте BG3 Access."));
            return false;
        }
    }
    bool const ok = SetSteam(p, on);
    if (ran) OpenSteam();
    // Until 2026-12-25 nothing was said then, and the player started a silent game.
    if (!ok) Tell(T(@"Steam ließ sich nicht ändern", @"Steam could not be changed", @"Настройки Steam не изменены"), on
        ? [NSString stringWithFormat:T(@"Die Mod ist installiert, aber die Startoption steht nicht in Steam. Starte das Spiel mit dieser App, oder trage die Startoption selbst ein: in Steam das Spiel wählen, Eigenschaften, Allgemein, Startoptionen. Der Text dafür: %@ %%command%%",
            @"The mod is installed, but the launch options are not in Steam. Start the game with this app, or enter them yourself: choose the game in Steam, Properties, General, Launch Options. The text for it: %@ %%command%%",
            @"Мод установлен, но параметры запуска не записаны в Steam. Запускайте игру через эту программу или впишите их сами: выберите игру в Steam, «Свойства», «Общие», «Параметры запуска». Текст: %@ %%command%%"), S(p.Start)]
        : T(@"Die Startoption steht noch in Steam, deshalb bleibt BG3 Access installiert. Lösche sie in Steam unter Eigenschaften, Allgemein, Startoptionen und entferne BG3 Access dann noch einmal.",
            @"The launch options are still in Steam, so BG3 Access stays installed. Clear them in Steam under Properties, General, Launch Options, then remove BG3 Access again.",
            @"Параметры запуска остались в Steam, поэтому BG3 Access не удалён. Очистите их в Steam: «Свойства», «Общие», «Параметры запуска», затем удалите BG3 Access ещё раз."));
    return ok;
}

// Keys of the mod that macOS keeps for itself, as they are set on this Mac. The numbers are those of macOS's own
// settings file; a shortcut that is not in it is as macOS comes, and these four are on then. The public
// CopySymbolicHotKeys is no help: it also lists keys that count only inside Mission Control, plain arrows among them.
NSString* TakenKeys()
{
    NSDictionary* shortcuts = [[[NSUserDefaults alloc] initWithSuiteName:@"com.apple.symbolichotkeys"] dictionaryForKey:@"AppleSymbolicHotKeys"];
    NSMutableArray* taken = [NSMutableArray new];
    auto look = [&](NSString* number, NSString* name) { NSNumber* on = shortcuts[number][@"enabled"]; if (!on || on.boolValue) [taken addObject:name]; };
    look(@"32", T(@"Steuerung plus Pfeil hoch", @"Control plus Up Arrow", @"Control плюс стрелка вверх"));
    look(@"33", T(@"Steuerung plus Pfeil runter", @"Control plus Down Arrow", @"Control плюс стрелка вниз"));
    look(@"12", T(@"Steuerung plus F1", @"Control plus F1", @"Control плюс F1"));
    look(@"7", T(@"Steuerung plus F2", @"Control plus F2", @"Control плюс F2"));
    std::vector<NSString*> notes;
    if (taken.count) notes.push_back([NSString stringWithFormat:T(
        @"macOS benutzt diese Tasten der Mod selbst: %@. Schalte sie ab unter Systemeinstellungen, Tastatur, Tastaturkurzbefehle, Bereiche Mission Control und Tastatur.",
        @"macOS uses these keys of the mod itself: %@. Switch them off in System Settings, Keyboard, Keyboard Shortcuts, sections Mission Control and Keyboard.",
        @"macOS сама использует эти клавиши мода: %@. Отключите их: Системные настройки, Клавиатура, Сочетания клавиш, разделы Mission Control и Клавиатура."),
        [taken componentsJoinedByString:@", "]]);
    if (![NSUserDefaults.standardUserDefaults boolForKey:@"com.apple.keyboard.fnState"]) notes.push_back(T(
        @"Die Tasten F1 bis F12 brauchen auf diesem Mac zusätzlich die Taste Fn. Ändern lässt sich das unter Tastaturkurzbefehle, Bereich Funktionstasten.",
        @"The keys F1 to F12 need the Fn key as well on this Mac. You can change that in Keyboard Shortcuts, section Function Keys.",
        @"На этом Mac клавиши F1–F12 нажимаются вместе с Fn. Это меняется в разделе «Функциональные клавиши» сочетаний клавиш."));
    return Join(notes);
}

// The game makes its folders at its first start; until then there is no list of mods to enter ours into.
bool FirstStart(Places const& p)
{
    if (Exists(p.Order())) return true;
    if (Ask(T(@"Das Spiel wurde noch nie gestartet", @"The game has never been started", @"Игра ещё ни разу не запускалась"),
        T(@"Baldur's Gate 3 legt seine Ordner beim ersten Start an. BG3 Access startet das Spiel jetzt einmal ohne Sprache, wartet auf die Ordner und beendet es wieder. Das dauert bis zu fünf Minuten. Steam muss laufen.",
          @"Baldur's Gate 3 makes its folders at the first start. BG3 Access now starts the game once without speech, waits for the folders and quits it again. This takes up to five minutes. Steam has to run.",
          @"Baldur's Gate 3 создаёт свои папки при первом запуске. BG3 Access сейчас один раз запустит игру без речи, дождётся папок и закроет её. Это займёт до пяти минут. Steam должен работать."),
        { T(@"Spiel einmal starten", @"Start the game once", @"Запустить игру один раз"), T(@"Abbrechen", @"Cancel", @"Отмена") }) != 0) return false;
    NSTask* game = [NSTask new];
    game.executableURL = [NSURL fileURLWithPath:@"/usr/bin/arch"];
    game.arguments = @[ @"-arm64", @"-e", @"SteamAppId=1086940", @"-e", @"SteamGameId=1086940", S(p.Game + "/Contents/MacOS/Baldur's Gate 3"), @"-NoLauncher", @"1" ];
    game.currentDirectoryURL = [NSURL fileURLWithPath:S(p.Game + "/Contents/MacOS")];
    if (![game launchAndReturnError:nil]) return false;
    bool const made = Wait(T(@"Bitte warten. Das Spiel legt seine Ordner an.", @"Please wait. The game is making its folders.", @"Подождите. Игра создаёт свои папки."), 300,
        [&] { return Exists(p.Order()) || !game.running; });
    if (made) Wait(T(@"Bitte warten. Das Spiel wird beendet.", @"Please wait. The game is quitting.", @"Подождите. Игра закрывается."), 10, [] { return false; });
    if (game.running) [game terminate];
    [game waitUntilExit];
    if (Exists(p.Order())) return true;
    Tell(T(@"Die Ordner des Spiels fehlen noch", @"The game's folders are still missing", @"Папок игры всё ещё нет"),
        T(@"Starte das Spiel einmal über Steam und öffne BG3 Access dann noch einmal.", @"Start the game once through Steam, then open BG3 Access again.", @"Запустите игру один раз через Steam и снова откройте BG3 Access."));
    return false;
}

// Whether the game will load mods. It loads none while Larian's modding rules stand as not accepted in the player's
// settings, and asks for them only on a page of its own that the mod cannot read then.
bool AcceptModPolicy(Places const& p, bool ask)
{
    std::string settings;
    if (!Read(p.Settings(), settings) || files::Setting(settings, files::ModPolicy) != 0) return true;
    if (ask && Ask(T(@"Larians Regeln für Mods annehmen?", @"Accept Larian's rules for mods?", @"Принять правила Larian для модов?"),
        T(@"Baldur's Gate 3 lädt keine Mod, solange diese beiden Texte nicht angenommen sind:\n\nDatenschutz für Mods: https://baldursgate3.game/modding-privacy/\n\nNutzungsbedingungen für Mods: https://baldursgate3.game/modding-terms/\n\nDas Spiel fragt danach nur in seinem Menü Mods, und dort kann die Mod noch nicht vorlesen. Mit Ja trägt BG3 Access in deine Spieleinstellungen ein, dass du beide annimmst, so wie es die Taste Annehmen im Spiel tut. Mit Nein bleibt das Spiel stumm, bis du sie dort selbst annimmst.",
          @"Baldur's Gate 3 loads no mod until these two texts are accepted:\n\nModding Privacy Policy: https://baldursgate3.game/modding-privacy/\n\nModding Terms of Use: https://baldursgate3.game/modding-terms/\n\nThe game asks for them only in its Mods menu, and the mod cannot read that page yet. With Yes, BG3 Access marks both as accepted in your game settings, as the game's own Accept button does. With No, the game stays silent until you accept them there yourself.",
          @"Baldur's Gate 3 не загружает моды, пока не приняты эти два документа:\n\nПолитика конфиденциальности моддинга: https://baldursgate3.game/modding-privacy/\n\nУсловия использования моддинга: https://baldursgate3.game/modding-terms/\n\nИгра спрашивает об этом только в своём меню «Моды», а мод ещё не может прочитать это окно. «Да»: BG3 Access отметит в настройках игры, что вы приняли оба, как это делает кнопка «Принять» в игре. «Нет»: игра будет молчать, пока вы не примете их там сами."),
        { T(@"Ja, beide annehmen", @"Yes, accept both", @"Да, принять оба"), T(@"Nein", @"No", @"Нет") }) != 0) return false;
    uint32_t const yes = 1;
    Keep(p.Settings());
    return files::Setting(settings, files::ModPolicy, &yes) == 0 && Write(p.Settings(), settings);
}

void InstallWithDialogs(Places const& p)
{
    if (GameIsRunning() || !FirstStart(p)) return;
    std::vector<NSString*> report;
    if (auto problem = Install(p, report)) return Tell(T(@"Die Installation ist fehlgeschlagen", @"The installation failed", @"Установка не удалась"), problem);
    if (!AcceptModPolicy(p, true)) report.push_back(T(@"Larians Regeln für Mods sind nicht angenommen. Das Spiel lädt die Mod erst danach.",
        @"Larian's rules for mods are not accepted. Until they are, the game does not load the mod.", @"Правила Larian для модов не приняты. Без них игра не загрузит мод."));
    report.push_back(TakenKeys());
    if (StartsThroughUs(p) || SteamSettings(p).empty()) {
        Tell(T(@"BG3 Access ist installiert", @"BG3 Access is installed", @"BG3 Access установлен"), Join(report));
        return;
    }
    report.push_back(T(@"Soll auch Steam das Spiel mit BG3 Access starten? Dann genügt dort die Taste Spielen. Dafür wird Steam kurz beendet und wieder geöffnet.",
        @"Shall Steam start the game with BG3 Access as well? Then its Play button is enough. Steam closes for a moment and opens again for this.",
        @"Запускать игру с BG3 Access и из Steam? Тогда достаточно кнопки «Играть». Для этого Steam ненадолго закроется и откроется снова."));
    if (Ask(T(@"BG3 Access ist installiert", @"BG3 Access is installed", @"BG3 Access установлен"), Join(report),
        { T(@"Ja, in Steam eintragen", @"Yes, set it in Steam", @"Да, вписать в Steam"), T(@"Nein", @"No", @"Нет") }) != 0) return;
    if (ChangeSteam(p, true)) Tell(T(@"Fertig", @"Done", @"Готово"), T(@"Steam startet das Spiel ab jetzt mit BG3 Access.", @"Steam now starts the game with BG3 Access.", @"Теперь Steam запускает игру с BG3 Access."));
}

void RemoveWithDialogs(Places const& p)
{
    if (GameIsRunning()) return;
    if (Ask(T(@"BG3 Access entfernen?", @"Remove BG3 Access?", @"Удалить BG3 Access?"),
        T(@"Die Mod, die Bibliothek und die geänderten Tasten werden zurückgenommen. Spielstände bleiben.",
          @"The mod, the library and the changed keys are taken back. Saved games stay.",
          @"Мод, библиотека и изменённые клавиши будут убраны. Сохранения останутся."),
        { T(@"Entfernen", @"Remove", @"Удалить"), T(@"Abbrechen", @"Cancel", @"Отмена") }) != 0) return;
    bool steam = false;
    for (auto const& file : SteamSettings(p)) {
        std::string text, options;
        steam |= Read(file, text) && files::LaunchOptions(text, App, options) && options.find(p.Start) == 0;
    }
    // While Steam still points to the start script, the script has to stay.
    if (steam && !ChangeSteam(p, false)) return;
    Remove(p);
    Tell(T(@"BG3 Access ist entfernt", @"BG3 Access is removed", @"BG3 Access удалён"), T(@"Die App selbst kannst du in den Papierkorb legen.", @"You can put the app itself into the Trash.", @"Само приложение можно переместить в Корзину."));
}

bool StartGame(Places const& p)
{
    if (GameIsRunning()) return false;
    if (StartsThroughUs(p)) return [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:@"steam://rungameid/1086940"]];
    if (!Running(SteamId)) {
        OpenSteam();
        // Steam has to be signed in before the game asks it; there is no sign of that from outside.
        if (!Wait(T(@"Bitte warten. Steam wird geöffnet.", @"Please wait. Steam is opening.", @"Подождите. Открывается Steam."), 60, [] { return Running(SteamId) != nil; })) return false;
        Wait(T(@"Bitte warten. Steam meldet sich an.", @"Please wait. Steam is signing in.", @"Подождите. Steam выполняет вход."), 20, [] { return false; });
    }
    NSTask* game = [NSTask new];
    game.executableURL = [NSURL fileURLWithPath:S(p.Start)];
    game.arguments = @[ S(p.Game) ];
    return [game launchAndReturnError:nil];
}

// The logs of the last starts and macOS's own crash reports of the game, for a bug report. Nothing is sent.
void SaveReport(Places const& p)
{
    NSFileManager* disk = NSFileManager.defaultManager;
    NSDateFormatter* now = [NSDateFormatter new];
    now.dateFormat = @"yyyy-MM-dd-HHmm";
    NSString* name = [@"BG3Access-" stringByAppendingString:[now stringFromDate:NSDate.date]];
    NSString* folder = [NSTemporaryDirectory() stringByAppendingPathComponent:name];
    [disk createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:nil];
    // The library keeps six logs (macos/Main.mm in the port); after a crash the player may have started again more than once.
    for (NSString* log in [disk contentsOfDirectoryAtPath:S(p.Support) error:nil])
        if ([log isEqualToString:@"installed.txt"] || ([log hasPrefix:@"extender"] && [log hasSuffix:@".log"]))
            [disk copyItemAtPath:[S(p.Support) stringByAppendingPathComponent:log] toPath:[folder stringByAppendingPathComponent:log] error:nil];
    // The mod's own records of the last two days: fights, walks, screens.
    NSString* own = S(p.Support + "/Script Extender/A11y");
    NSString* records = [folder stringByAppendingPathComponent:@"A11y"];
    [disk createDirectoryAtPath:records withIntermediateDirectories:YES attributes:nil error:nil];
    for (NSString* file in [disk contentsOfDirectoryAtPath:own error:nil]) {
        NSDate* changed = [disk attributesOfItemAtPath:[own stringByAppendingPathComponent:file] error:nil].fileModificationDate;
        if (changed && changed.timeIntervalSinceNow > -2 * 86400)
            [disk copyItemAtPath:[own stringByAppendingPathComponent:file] toPath:[records stringByAppendingPathComponent:file] error:nil];
    }
    NSString* crashes = S(p.Home + "/Library/Logs/DiagnosticReports");
    NSArray* reports = [[disk contentsOfDirectoryAtPath:crashes error:nil] filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF BEGINSWITH 'Baldur' AND SELF ENDSWITH '.ips'"]];
    reports = [reports sortedArrayUsingSelector:@selector(compare:)];
    for (NSString* report in [reports subarrayWithRange:NSMakeRange(reports.count > 3 ? reports.count - 3 : 0, MIN(reports.count, 3u))])
        [disk copyItemAtPath:[crashes stringByAppendingPathComponent:report] toPath:[folder stringByAppendingPathComponent:report] error:nil];
    NSString* target = [NSString stringWithFormat:@"%@/Desktop/%@.zip", S(p.Home), name];
    NSTask* pack = [NSTask launchedTaskWithExecutableURL:[NSURL fileURLWithPath:@"/usr/bin/ditto"] arguments:@[ @"-c", @"-k", @"--keepParent", folder, target ] error:nil terminationHandler:nil];
    [pack waitUntilExit];
    [disk removeItemAtPath:folder error:nil];
    bool const ok = pack && pack.terminationStatus == 0;
    Tell(ok ? T(@"Der Bericht liegt auf dem Schreibtisch", @"The report is on the Desktop", @"Отчёт на рабочем столе") : T(@"Der Bericht ließ sich nicht schreiben", @"The report could not be written", @"Не удалось записать отчёт"),
        ok ? [NSString stringWithFormat:T(@"%@.zip enthält die Protokolle der letzten Starts, also auch alles, was gesprochen wurde, und die Absturzberichte des Spiels. Es wurde nichts verschickt.",
            @"%@.zip holds the logs of the last starts, with everything that was spoken, and the game's crash reports. Nothing was sent.",
            @"%@.zip содержит журналы последних запусков, включая всё произнесённое, и отчёты о сбоях игры. Ничего не отправлено."), name] : @"");
}

int Dialogs()
{
    [NSApplication sharedApplication];
    NSApp.activationPolicy = NSApplicationActivationPolicyRegular;
    [NSApp finishLaunching];
    for (;;) {
        auto p = Find();
        auto title = S("BG3 Access " + Version());
        if (p.Game.empty()) {
            if (Ask(title, T(@"Baldur's Gate 3 wurde in keiner Steam-Bibliothek gefunden. BG3 Access braucht die Steam-Fassung des Spiels.",
                @"Baldur's Gate 3 was found in no Steam library. BG3 Access needs the Steam version of the game.",
                @"Baldur's Gate 3 не найдена ни в одной библиотеке Steam. BG3 Access нужна версия игры из Steam."),
                { T(@"Spiel selbst auswählen", @"Choose the game", @"Выбрать игру"), T(@"Beenden", @"Quit", @"Выйти") }) != 0) return 0;
            NSOpenPanel* panel = [NSOpenPanel openPanel];
            panel.message = T(@"Wähle die App Baldur's Gate 3", @"Choose the app Baldur's Gate 3", @"Выберите приложение Baldur's Gate 3");
            panel.canChooseFiles = YES;
            if ([panel runModal] == NSModalResponseOK && IsGame(C(panel.URL.path))) Write(p.Support + "/game.txt", C(panel.URL.path) + "\n");
            continue;
        }
        auto installed = InstalledVersion(p);
        std::vector<NSString*> text;
        std::string proven;
        Read(p.Payload + "/proven.txt", proven);
        while (!proven.empty() && proven.back() == '\n') proven.pop_back();
        if (installed.empty()) text.push_back(T(@"BG3 Access macht Baldur's Gate 3 mit VoiceOver spielbar. Es ist noch nicht installiert.",
            @"BG3 Access makes Baldur's Gate 3 playable with VoiceOver. It is not installed yet.", @"BG3 Access позволяет играть в Baldur's Gate 3 с VoiceOver. Он ещё не установлен."));
        else if (installed == Version()) text.push_back(T(@"BG3 Access ist installiert.", @"BG3 Access is installed.", @"BG3 Access установлен."));
        else text.push_back([NSString stringWithFormat:T(@"Installiert ist Version %@. Diese App enthält Version %@.", @"Version %@ is installed. This app holds version %@.", @"Установлена версия %@. Это приложение содержит версию %@."), S(installed), S(Version())]);
        if (!proven.empty() && !p.GameVersion.empty() && p.GameVersion != proven) text.push_back([NSString stringWithFormat:T(
            @"Dein Spiel hat Version %@, geprüft ist BG3 Access mit %@. Es kann funktionieren, muss aber nicht.",
            @"Your game is version %@, BG3 Access was checked with %@. It may work or not.", @"Версия вашей игры — %@, BG3 Access проверен с %@. Мод может и не заработать."), S(p.GameVersion), S(proven)]);
        auto const install = installed.empty() ? T(@"Installieren", @"Install", @"Установить") : installed == Version() ? T(@"Neu installieren", @"Install again", @"Установить заново") : T(@"Aktualisieren", @"Update", @"Обновить");
        auto const start = T(@"Spiel starten", @"Start the game", @"Запустить игру"), remove = T(@"Entfernen", @"Remove", @"Удалить"),
            report = T(@"Bericht sichern", @"Save a report", @"Сохранить отчёт"), quit = T(@"Beenden", @"Quit", @"Выйти");
        std::vector<NSString*> buttons = installed.empty() ? std::vector<NSString*>{ install, quit }
            : installed == Version() ? std::vector<NSString*>{ start, install, remove, report, quit } : std::vector<NSString*>{ install, start, remove, report, quit };
        auto const chosen = buttons[Ask(title, Join(text), buttons)];
        if (chosen == install) InstallWithDialogs(p);
        else if (chosen == start) { if (StartGame(p)) return 0; }
        else if (chosen == remove) RemoveWithDialogs(p);
        else if (chosen == report) SaveReport(p);
        else return 0;
    }
}

}

int main(int argc, char** argv)
{
    @autoreleasepool {
        std::string const what = argc > 1 ? argv[1] : "";
        bool const steam = (what == "--steam-on" || what == "--steam-off") && getenv("BG3ACCESS_HOME");
        if (what == "--accept-policy" && getenv("BG3ACCESS_HOME")) return AcceptModPolicy(Find(), false) ? 0 : 1;
        if (!steam && what != "--install" && what != "--remove" && what != "--status") return Dialogs();
        auto p = Find();
        if (steam) return SetSteam(p, what == "--steam-on") ? 0 : 1;
        if (what == "--install") {
            std::vector<NSString*> report;
            auto problem = Install(p, report);
            printf("%s\n", C(problem ?: Join(report)).c_str());
            return problem ? 1 : 0;
        }
        if (what == "--remove") return Remove(p), 0;
        printf("game %s (%s)\ninstalled %s\nsteam accounts with the game %zu, through us %d\n%s\n", p.Game.c_str(), p.GameVersion.c_str(), InstalledVersion(p).c_str(),
            SteamSettings(p).size(), StartsThroughUs(p), C(TakenKeys()).c_str());
        return 0;
    }
}
