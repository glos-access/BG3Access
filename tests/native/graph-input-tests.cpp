#include "GraphInput.h"
#include <iostream>
#include <stdexcept>

using bg3se::graph::Input;
void Check(bool ok, char const* message) { if (!ok) throw std::runtime_error(message); }

int main() {
    try {
        Input input;
        Input::Keys keys{};
        keys[40] = keys[41] = keys[43] = keys[81] = keys[82] = true;
        auto time = Input::Time{};
        auto press = [&](int key, bool repeat = false, bool shift = false, bool other = false) {
            return input.Process(key, true, repeat, shift, other, false, time);
        };
        auto release = [&](int key) { return input.Process(key, false, false, false, false, false, time); };
        Check(!press(82), "inactive input must pass through");
        input.Publish("main/1", keys, time);
        Check(!press(82, true), "do not capture an already-held game key");
        Check(!release(82), "release belongs to game");
        Check(press(82), "graph arrow captured");
        auto event = input.Poll(time);
        Check(event && event->Key == 82 && event->Context == "main/1", "queued arrow");
        Check(press(82, true), "arrow repeat captured");
        input.Reset();
        Check(!input.Poll(time), "reset drops pending commands");
        input.Publish("settings/2", keys, time);
        Check(press(82, true) && !input.Poll(time), "held repeat cannot cross context");
        Check(release(82), "old captured release remains captured");
        Check(press(40), "activation captured");
        Check(press(40, true), "activation repeat consumed");
        Check(input.Poll(time).has_value() && !input.Poll(time), "activation dispatched once");
        release(40);
        Check(!press(40, false, false, true), "Ctrl/Alt shortcuts pass through");
        Check(!release(40), "modifier shortcut release passes");
        Check(press(43, false, true), "Shift Tab captured");
        Check(input.Poll(time)->Shift, "Shift preserved");
        release(43);
        Check(!press(4), "text letters pass through");
        release(4);
        // A graph that asks for typed letters takes each key for the letter its layout types.
        auto type = [&](int key, char32_t letter, bool ctrl = false, bool other = false) {
            return input.Process(key, true, false, false, ctrl, other, letter, time);
        };
        Check(!type(4, U'a'), "a typed letter passes while the graph has not asked for letters");
        release(4);
        Check(!input.WantsText(time), "no letters are asked for yet");
        input.Publish("settings/2", keys, Input::Keys{}, true, time);
        Check(input.WantsText(time), "the graph asks for letters");
        Check(type(4, char32_t{0x444}), "a letter is taken, as the layout types it");
        event = input.Poll(time);
        Check(event && event->Key == 4 && event->Text == char32_t{0x444}, "the letter is handed on with its key");
        Check(press(4, true) && !input.Poll(time), "a held letter is consumed and typed once");
        Check(release(4), "its release is the graph's");
        Check(!type(30, 0), "a key that types no letter in this layout stays the game's");
        release(30);
        Check(!type(4, U'a', true), "Ctrl with a letter stays the game's");
        release(4);
        Check(!type(4, U'a', false, true), "Alt with a letter stays the game's");
        release(4);
        Check(type(40, 0), "a key owned by its place keeps that meaning");
        event = input.Poll(time);
        Check(event && event->Key == 40 && event->Text == 0, "and carries no letter");
        release(40);
        // Shift with a letter is still the letter, and Shift is handed on.
        auto typeShift = [&](int key, char32_t letter) {
            return input.Process(key, true, false, true, false, false, letter, time);
        };
        Check(typeShift(5, U'b'), "Shift with a letter is taken");
        event = input.Poll(time);
        Check(event && event->Text == U'b' && event->Shift, "and keeps its Shift");
        release(5);
        // A key the graph owns by its place wins over the letter it would type there.
        auto letterKeys = keys;
        letterKeys[4] = true;
        input.Publish("settings/2", letterKeys, Input::Keys{}, true, time);
        Check(type(4, U'a'), "an owned key that types a letter is taken");
        event = input.Poll(time);
        Check(event && event->Key == 4 && event->Text == 0, "as its place, not as the letter");
        release(4);
        // Ctrl+F1 stays the graph's while letters are asked for.
        auto f1 = Input::Keys{};
        f1[58] = true;
        input.Publish("settings/2", keys, f1, true, time);
        Check(type(58, 0, true), "Ctrl+F1 is taken while letters are asked for");
        event = input.Poll(time);
        Check(event && event->Key == 58 && event->Ctrl && event->Text == 0, "as the chord it is");
        input.Process(58, false, false, false, true, false, time);
        // A search beginning or ending changes the owned keys on the same screen: the letters
        // typed meanwhile stay queued, a key owned by place does not.
        Check(type(6, U'c') && type(81, 0), "a letter and an arrow queued");
        release(6); release(81);
        auto searchKeys = keys;
        searchKeys[41] = searchKeys[42] = true;
        input.Publish("settings/2", searchKeys, f1, true, time);
        event = input.Poll(time);
        Check(event && event->Text == U'c' && !input.Poll(time), "the letter survives the change of owned keys, the arrow does not");
        // Letters fill the queue like any key: past its capacity the whole burst goes.
        for (size_t i = 0; i <= Input::Capacity; ++i) { type(7, U'd'); release(7); }
        Check(!input.Poll(time), "a burst of letters past the capacity is dropped whole");
        // Reset, an expired lease and focus loss each stop asking for letters.
        input.Publish("settings/2", keys, Input::Keys{}, true, time);
        input.Reset();
        Check(!input.WantsText(time), "reset stops asking for letters");
        input.Publish("settings/2", keys, Input::Keys{}, true, time);
        Check(!input.WantsText(time + Input::Lease), "an expired lease stops asking for letters");
        input.Publish("settings/2", keys, Input::Keys{}, true, time);
        input.WindowFocus(false);
        Check(!input.WantsText(time), "focus loss stops asking for letters");
        input.WindowFocus(true);
        input.Publish("settings/2", keys, Input::Keys{}, true, time);
        input.Publish("settings/2", keys, time);
        Check(!input.WantsText(time) && !type(4, U'a'), "asking no longer gives the letters back to the game");
        release(4);
        Check(press(81), "lease test press");
        time += Input::Lease;
        Check(!input.Poll(time), "expired lease discards input");
        Check(release(81), "lease expiry preserves captured release");
        Check(!press(40), "expired lease releases new keys");
        release(40);
        input.Publish("main/3", keys, time);
        press(81);
        input.WindowFocus(false);
        Check(!input.Available(), "background client must not focus UI or announce attachments");
        Check(!input.Publish("main/3", keys, time), "background client cannot grab input");
        Check(!input.Poll(time), "focus loss drops queue");
        input.WindowFocus(true);
        Check(input.Available(), "foreground keyboard mode can discover a graph");
        Check(!press(40), "focus regain requires fresh publication");
        release(40);
        input.Publish("main/4", keys, time);
        for (size_t i = 0; i <= Input::Capacity; ++i) { press(81); release(81); }
        Check(!input.Poll(time), "overflow cancels entire burst");
        Check(!press(40), "overflow cannot leave activation after lost navigation");
        release(40);
        input.Publish("main/5", keys, time);
        press(81); release(81);
        input.Publish("settings/6", keys, time);
        Check(!input.Poll(time), "context transition clears old screen input");
        press(82); release(82);
        input.Publish("settings/6", keys, time);
        Check(input.Poll(time).has_value(), "lease renewal retains current commands");
        Check(!input.Process(-1, true, false, false, false, false, time), "invalid key rejected");
        Check(!input.Process(512, true, false, false, false, false, time), "out-of-range key rejected");
        input.ControllerInput();
        Check(!input.Available(), "controller input disables keyboard UI discovery");
        Check(!input.KeyboardMode() && !input.Publish("main/7", keys, time), "controller input yields to game and legacy reader");
        Check(!press(82) && input.KeyboardMode(), "fresh navigation key resumes keyboard mode");
        release(82);
        Check(input.Publish("main/8", keys, time), "keyboard graph can reattach");
        // Difficulty delegates only horizontal keys to BG3. Returning to the
        // description/tooltip restores capture and clears the old key burst.
        auto presetKeys = keys;
        presetKeys[79] = presetKeys[80] = false;
        input.Publish("difficulty/1", presetKeys, time);
        Check(!press(79) && !press(79, true), "native preset press and repeats pass through");
        Check(!release(79) && !input.Poll(time), "native release passes without a graph command");
        auto readerKeys = presetKeys;
        readerKeys[79] = readerKeys[80] = true;
        input.Publish("difficulty/1", readerKeys, time);
        Check(press(79), "description captures horizontal arrows");
        input.Publish("difficulty/1", presetKeys, time);
        Check(!input.Poll(time), "changing the owned key set discards queued adjustment");
        Check(release(79), "previously captured release stays consumed after returning to native input");
        Check(!press(79) && !release(79), "next fresh preset arrow is delivered to the game");
        // Ctrl+Up/Down jump between zones only where a screen publishes them.
        auto zoneKeys = Input::Keys{};
        zoneKeys[81] = zoneKeys[82] = true;
        input.Publish("saves/1", keys, zoneKeys, time);
        Check(press(81, false, false, true), "published Ctrl arrow captured");
        auto jump = input.Poll(time);
        Check(jump && jump->Key == 81 && jump->Ctrl && !jump->Shift, "Ctrl preserved");
        Check(press(81, true, false, true) && input.Poll(time)->Ctrl, "Ctrl arrow repeats");
        release(81);
        Check(!press(40, false, false, true), "unpublished Ctrl chord passes through");
        release(40);
        Check(press(82) && !input.Poll(time)->Ctrl, "plain arrow is not a Ctrl jump");
        release(82);
        Check(!input.Process(81, true, false, false, true, true, time), "Ctrl+Alt passes through");
        input.Process(81, false, false, false, true, true, time);
        input.Publish("saves/1", keys, time);
        Check(!press(81, false, false, true), "dropping the Ctrl keys returns the chord to BG3");
        release(81);
        std::cout << "Graph input ownership, lifetime, repeat and overflow checks passed\n";
        return 0;
    } catch (std::exception const& error) {
        std::cerr << error.what() << '\n';
        return 1;
    }
}
