#include "KeySign.h"
#include <cwctype>
#include <iostream>
#include <map>
#include <stdexcept>

using bg3se::keyboard::PrintedSign;
using bg3se::keyboard::ScanOf;
void Check(bool ok, char const* message) { if (!ok) throw std::runtime_error(message); }

// What a layout types on a scan code, bare and with the shift, as Windows' kbdfr, kbdgr and kbdru.dll have it.
using Layout = std::map<unsigned, std::pair<wchar_t, wchar_t>>;

int main() {
    try {
        auto sign = [](Layout const& layout, int key) {
            auto printed = PrintedSign(key,
                [&](unsigned scan, bool shift) -> wchar_t {
                    auto entry = layout.find(scan);
                    return entry == layout.end() ? 0 : shift ? entry->second.second : entry->second.first;
                },
                // Windows' capitals for the letters used here; the sharp s has none.
                [](wchar_t unit) -> wchar_t {
                    if (unit >= L'a' && unit <= L'z') return static_cast<wchar_t>(unit - 32);
                    return unit == 0xF6 || unit == 0xF9 ? static_cast<wchar_t>(unit - 32) : unit;
                },
                [](wchar_t unit) { return (unit >= L'a' && unit <= L'z') || unit == 0xF6 || unit == 0xF9 || unit == 0xDF; });
            return printed;
        };
        // SDL scancodes.
        constexpr int A = 4, M = 16, Y = 28, Minus = 45, LeftBracket = 47, Backslash = 49, IsoHash = 50, Semicolon = 51,
            Apostrophe = 52, Return = 40, One = 30, F1 = 58;
        Check(ScanOf(A) == 0x1E && ScanOf(M) == 0x32 && ScanOf(17) == 0x31 && ScanOf(29) == 0x2C, "letters by place");
        Check(ScanOf(Backslash) == 0x2B && ScanOf(IsoHash) == 0x2B && ScanOf(100) == 0x56, "both names of the key beside Enter");
        Check(ScanOf(Return) == 0 && ScanOf(One) == 0 && ScanOf(F1) == 0 && ScanOf(-1) == 0, "other keys have no sign to ask for");

        Layout french{ {0x1E, {L'q', L'Q'}}, {0x32, {L',', L'?'}}, {0x27, {L'm', L'M'}}, {0x28, {L'\xF9', L'%'}}, {0x1A, {L'^', L'\xA8'}} };
        auto q = sign(french, A), comma = sign(french, M), u = sign(french, Apostrophe), accent = sign(french, LeftBracket);
        Check(q && q->Unit == L'Q' && q->Letter, "AZERTY prints Q on A's place");
        Check(comma && comma->Unit == L',' && !comma->Letter, "and a comma on M's");
        Check(u && u->Unit == 0xF9 && u->Letter, "a letter whose shift types a sign stays small, as printed");
        Check(accent && accent->Unit == L'^' && !accent->Letter, "a dead key by its accent");
        Check(!sign(french, Y), "a key that types nothing has no sign");

        Layout german{ {0x1E, {L'a', L'A'}}, {0x15, {L'z', L'Z'}}, {0x27, {L'\xF6', L'\xD6'}}, {0x0C, {L'\xDF', L'?'}} };
        Check(sign(german, Y)->Unit == L'Z' && sign(german, Semicolon)->Unit == 0xD6, "QWERTZ prints its capitals");
        Check(sign(german, Minus)->Unit == 0xDF && sign(german, Minus)->Letter, "and the sharp s");

        Layout russian{ {0x1E, {L'\x444', L'\x424'}}, {0x35, {L'.', L','}} };
        Check(!sign(russian, A) && !sign(russian, 56), "a layout without Latin letters answers for none of its keys");
        std::cout << "Key sign checks passed\n";
        return 0;
    } catch (std::exception const& error) { std::cerr << error.what() << '\n'; return 1; }
}
