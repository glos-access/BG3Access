#pragma once
// What the installer changes in files of the game and of Steam, as text: the mod list (modsettings.lsx), the key
// bindings (inputconfig_p1.json), Steam's launch options (localconfig.vdf), and the reading of the game's packages.
// The rules are those of tools/installer/setup.cpp, the Windows installer, where they are proven.
#include <compression.h>
#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <strings.h>
#include <string>
#include <utility>
#include <vector>

namespace files {

constexpr size_t None = std::string::npos;

// ---------------------------------------------------------------- the mod list

inline std::string Attribute(std::string const& s, std::string const& id)
{
    auto a = s.find("<attribute id=\"" + id + "\"");
    if (a == None) return "";
    auto close = s.find("/>", a), v = s.find("value=\"", a);
    if (v == None || v > close) return "";
    auto e = s.find('"', v + 7);
    return e == None ? "" : s.substr(v + 7, e - v - 7);
}

// The module's <node id="ModuleShortDesc"> ... </node>, whole lines.
inline bool ModEntry(std::string const& s, std::string const& folder, size_t& from, size_t& to)
{
    std::string const open = "<node id=\"ModuleShortDesc\">";
    for (size_t at = 0; (at = s.find(open, at)) != None; at += open.size()) {
        auto end = s.find("</node>", at);
        if (end == None) return false;
        if (Attribute(s.substr(at, end - at), "Folder") != folder) continue;
        from = s.rfind('\n', at);
        from = from == None ? at : from + 1;
        to = s.find('\n', end);
        to = to == None ? s.size() : to + 1;
        return true;
    }
    return false;
}

inline bool RemoveModEntry(std::string& s, std::string const& folder)
{
    size_t from, to;
    if (!ModEntry(s, folder, from, to)) return false;
    s.erase(from, to - from);
    return true;
}

// Adds the module as the last entry of Mods, from the attributes of its meta.lsx.
inline bool AddModEntry(std::string& s, std::string const& meta)
{
    std::string const nl = s.find("\r\n") != None ? "\r\n" : "\n";
    auto mods = s.find("<node id=\"Mods\"");
    auto tagEnd = mods == None ? None : s.find('>', mods);
    if (tagEnd == None) return false;
    auto lineStart = s.rfind('\n', mods);
    auto indent = s.substr(lineStart + 1, mods - lineStart - 1);
    if (indent.find_first_not_of(" \t") != None) indent.clear();
    auto in1 = indent + "    ", in2 = in1 + "    ", in3 = in2 + "    ";
    auto entry = in2 + "<node id=\"ModuleShortDesc\">" + nl;
    struct { char const* Name; char const* Type; char const* Default; } const attributes[] = {
        { "Folder", "LSString", "" }, { "MD5", "LSString", "" }, { "Name", "LSString", "" }, { "PublishHandle", "uint64", "0" },
        { "UUID", "guid", "" }, { "Version64", "int64", "36028797018963968" }
    };
    for (auto const& a : attributes) {
        auto value = Attribute(meta, a.Name);
        entry += in3 + "<attribute id=\"" + a.Name + "\" type=\"" + a.Type + "\" value=\"" + (value.empty() ? a.Default : value) + "\"/>" + nl;
    }
    entry += in2 + "</node>" + nl;
    if (s[tagEnd - 1] == '/') { // no entries at all
        s.replace(mods, tagEnd + 1 - mods, "<node id=\"Mods\">" + nl + in1 + "<children>" + nl + entry + in1 + "</children>" + nl + indent + "</node>");
        return true;
    }
    auto children = s.find("<children>", tagEnd), nodeEnd = s.find("</node>", tagEnd);
    if (children == None || (nodeEnd != None && nodeEnd < children && s.find("<node", tagEnd) > nodeEnd)) return false;
    auto close = s.find("</children>", children); // entries hold no <children> of their own
    auto at = close == None ? None : s.rfind('\n', close);
    if (at == None || at < children) return false;
    s.insert(at + 1, entry);
    return true;
}

// ---------------------------------------------------------------- key bindings

// Actions of the game that give up their plain key to the mod and move to Ctrl with the same key.
inline constexpr struct { char const* Action; char const* Key; bool Beside = false; } KeyMoves[] = {
    { "ToggleSneak", "c" }, { "ToggleMap", "m" }, { "UIToggleTadpolePowers", "b" }, { "ToggleCharacterOverview", "n" },
    { "Shove", "v" }, { "ToggleInventory", "i" }, { "ToggleSpells", "k" }, { "Throw", "x" }, { "Jump", "z" },
    { "ShortRest", "y" }, { "ToggleTacticalCamera", "o" }, { "ToggleReactions", "l" }, { "TogglePartyCharacterView", "tab" },
    { "ToggleDualWielding", "r" }, { "ToggleCombatMode", "u" },
    // The game's panels that answer inside another screen too. There a letter searches the list, in the world the plain key stays free:
    // these three get Ctrl beside it. The same list as tools/rebind-vanilla.ps1.
    { "ToggleJournal", "j", true }, { "UIToggleAlchemy", "h", true }, { "ToggleInspiration", "p", true },
};

// Where a binding stands inside the action's own list. The quotes belong to it, so "key:m" is not found in "ctrl+key:m".
inline size_t FindBinding(std::string const& s, std::string const& action, std::string const& binding)
{
    auto quoted = "\"" + action + "\"";
    for (size_t at = 0; (at = s.find(quoted, at)) != None; at += quoted.size()) {
        auto colon = s.find_first_not_of(" \t\r\n", at + quoted.size());
        if (colon == None || s[colon] != ':') continue;
        auto open = s.find_first_not_of(" \t\r\n", colon + 1);
        if (open == None || s[open] != '[') continue;
        auto close = s.find(']', open), key = s.find(binding, open);
        return close == None || key > close ? None : key;
    }
    return None;
}

inline bool SwapBinding(std::string& s, std::string const& action, std::string const& from, std::string const& to)
{
    auto key = FindBinding(s, action, from);
    if (key == None) return false;
    s.replace(key, from.size(), to);
    return true;
}

// Takes the second of two bindings away again, with the comma in front of it.
inline bool DropBinding(std::string& s, std::string const& action, std::string const& binding)
{
    auto key = FindBinding(s, action, binding);
    auto comma = key == None ? None : s.find_last_not_of(" \t\r\n", key - 1);
    if (comma == None || s[comma] != ',') return false;
    s.erase(comma, key + binding.size() - comma);
    return true;
}

inline int MoveKeys(std::string& s, bool back = false)
{
    int moved = 0;
    for (auto const& move : KeyMoves) {
        auto plain = std::string("\"key:") + move.Key + "\"", ctrl = std::string("\"ctrl+key:") + move.Key + "\"";
        if (!move.Beside) moved += back ? SwapBinding(s, move.Action, ctrl, plain) : SwapBinding(s, move.Action, plain, ctrl);
        else if (back) moved += FindBinding(s, move.Action, plain) != None && DropBinding(s, move.Action, ctrl);
        else moved += FindBinding(s, move.Action, ctrl) == None && SwapBinding(s, move.Action, plain, plain + ", " + ctrl);
    }
    return moved;
}

using Bindings = std::vector<std::pair<std::string, std::vector<std::string>>>;

// "Action": [ "binding", ... ] in the order of the file; the strings stay raw. False when it is not that shape.
inline bool ParseBindings(std::string const& s, Bindings& out)
{
    auto text = [&s](size_t& i, std::string& v) {
        auto e = i + 1;
        while (e < s.size() && s[e] != '"') e += s[e] == '\\' ? 2 : 1;
        if (e >= s.size()) return false;
        v = s.substr(i + 1, e - i - 1);
        i = e + 1;
        return true;
    };
    auto const* space = " \t\r\n";
    auto i = s.find_first_not_of(space, s.compare(0, 3, "\xef\xbb\xbf") == 0 ? 3 : 0);
    if (i == None || s[i++] != '{') return false;
    for (;;) {
        i = s.find_first_not_of(" \t\r\n,", i);
        if (i == None) return false;
        if (s[i] == '}') return true;
        std::string name;
        if (s[i] != '"' || !text(i, name)) return false;
        i = s.find_first_not_of(space, i);
        if (i == None || s[i] != ':') return false;
        i = s.find_first_not_of(space, i + 1);
        if (i == None || s[i++] != '[') return false;
        std::vector<std::string> list;
        for (;;) {
            i = s.find_first_not_of(" \t\r\n,", i);
            if (i == None) return false;
            if (s[i] == ']') { ++i; break; }
            std::string v;
            if (s[i] != '"' || !text(i, v)) return false;
            list.push_back(v);
        }
        out.emplace_back(name, list);
    }
}

// The game takes the player's file as the whole set, so one made from the keyboard's defaults gets the
// controller's defaults as well. Empty when either text is not a binding file.
inline std::string MergeBindings(std::string const& keyboard, std::string const& pad)
{
    Bindings all, more;
    if (!ParseBindings(keyboard, all) || !ParseBindings(pad, more)) return "";
    for (auto const& entry : more) {
        auto it = std::find_if(all.begin(), all.end(), [&](auto const& e) { return e.first == entry.first; });
        if (it == all.end()) it = all.insert(all.end(), { entry.first, {} });
        for (auto const& b : entry.second)
            if (std::find(it->second.begin(), it->second.end(), b) == it->second.end()) it->second.push_back(b);
    }
    std::string r = "{\n";
    for (size_t n = 0; n < all.size(); ++n) {
        r += "  \"" + all[n].first + "\": [";
        for (size_t b = 0; b < all[n].second.size(); ++b) r += (b ? ", \"" : " \"") + all[n].second[b] + "\"";
        r += std::string(all[n].second.empty() ? "]" : " ]") + (n + 1 < all.size() ? ",\n" : "\n");
    }
    return r + "}\n";
}

// ---------------------------------------------------------------- Steam's settings (Valve's KeyValues text)

struct Token { char Type; size_t Begin, End; int Depth; std::string Value; };

inline bool Tokens(std::string const& s, std::vector<Token>& t)
{
    t.clear();
    int depth = 0;
    for (size_t i = 0; i < s.size();) {
        auto c = s[i];
        if (c == '/' && i + 1 < s.size() && s[i + 1] == '/') {
            i = s.find('\n', i);
            if (i == None) break;
        } else if (c == '{') t.push_back({ '{', i, i + 1, depth++, "" }), ++i;
        else if (c == '}') {
            if (depth == 0) return false;
            t.push_back({ '}', i, i + 1, --depth, "" });
            ++i;
        } else if (c == '"') {
            Token k{ '"', i, 0, depth, "" };
            for (++i; i < s.size() && s[i] != '"'; ++i) {
                if (s[i] == '\\' && i + 1 < s.size()) { ++i; k.Value += s[i] == 'n' ? '\n' : s[i] == 't' ? '\t' : s[i]; }
                else k.Value += s[i];
            }
            if (i >= s.size()) return false;
            k.End = ++i;
            t.push_back(k);
        } else ++i;
    }
    return depth == 0;
}

// The key directly inside the block that opens at t[open]; None for the top level.
inline size_t Key(std::vector<Token> const& t, size_t open, char const* key)
{
    int depth = open == None ? 0 : t[open].Depth + 1;
    for (auto i = open == None ? 0 : open + 1; i < t.size(); ++i) {
        if (t[i].Depth < depth) break;
        if (t[i].Type != '"' || t[i].Depth != depth) continue;
        if (strcasecmp(t[i].Value.c_str(), key) == 0) return i;
        ++i; // its value or the '{' of its block
    }
    return None;
}

inline size_t Block(std::vector<Token> const& t, size_t open, char const* key)
{
    auto k = Key(t, open, key);
    return k != None && k + 1 < t.size() && t[k + 1].Type == '{' ? k + 1 : None;
}

inline size_t Apps(std::vector<Token> const& t)
{
    auto b = None;
    for (auto key : { "UserLocalConfigStore", "Software", "Valve", "Steam", "apps" })
        if ((b = Block(t, b, key)) == None) break;
    return b;
}

// Whether the account's settings know the game at all, and its launch options.
inline bool LaunchOptions(std::string const& s, char const* app, std::string& value)
{
    std::vector<Token> t;
    value.clear();
    if (!Tokens(s, t)) return false;
    auto apps = Apps(t);
    auto a = apps == None ? None : Block(t, apps, app);
    if (a == None) return false;
    auto k = Key(t, a, "LaunchOptions");
    if (k != None && k + 1 < t.size() && t[k + 1].Type == '"') value = t[k + 1].Value;
    return true;
}

inline bool SetLaunchOptions(std::string& s, char const* app, std::string const& value)
{
    std::vector<Token> t;
    if (!Tokens(s, t)) return false;
    auto apps = Apps(t);
    auto a = apps == None ? None : Block(t, apps, app);
    if (a == None) return false;
    std::string quoted = "\"";
    for (auto c : value) { if (c == '\\' || c == '"') quoted += '\\'; quoted += c; }
    quoted += '"';
    auto k = Key(t, a, "LaunchOptions");
    if (k != None && k + 1 < t.size() && t[k + 1].Type == '"') s.replace(t[k + 1].Begin, t[k + 1].End - t[k + 1].Begin, quoted);
    else s.insert(t[a].End, "\n" + std::string(t[a].Depth + 1, '\t') + "\"LaunchOptions\"\t\t" + quoted);
    return true;
}

// "path" of every library in steamapps/libraryfolders.vdf.
inline std::vector<std::string> LibraryFolders(std::string const& s)
{
    std::vector<Token> t;
    std::vector<std::string> found;
    if (!Tokens(s, t)) return found;
    for (size_t i = 0; i + 1 < t.size(); ++i)
        if (t[i].Type == '"' && t[i].Depth == 2 && t[i].Value == "path" && t[i + 1].Type == '"') found.push_back(t[i + 1].Value);
    return found;
}

// ---------------------------------------------------------------- a number in the game's settings (config.lsf)

// The game loads no mod at all while this setting stands at 0; without the entry, or without the file, it does
// (notes/first-start.md). Its own page for it cannot be read, because the mod is not loaded then.
inline constexpr char ModPolicy[] = "WasLarianModPolicyAccepted";
constexpr int NotUnderstood = -1, NoEntry = -2;

// LSF version 6 or 7 as the game writes it, uncompressed: "LSOF", version, engine version, then size and size on disk
// of strings, keys, nodes, attributes and values, a compression byte, 3 bytes, whether there is sibling data; the
// sections follow in the order strings, nodes, attributes, values, keys. With "want" the entry takes that value; it
// has to be there already. The same reading as ConfigInt in tools/installer/setup.cpp.
inline int Setting(std::string& file, std::string const& setting, uint32_t const* want = nullptr)
{
    auto number = [](std::string const& s, size_t at) { uint32_t v; memcpy(&v, s.data() + at, 4); return v; };
    if (file.size() < 64 || file.compare(0, 4, "LSOF") != 0 || number(file, 4) < 6 || number(file, 4) > 7) return NotUnderstood;
    uint32_t size[5];
    for (int i = 0; i < 5; ++i) {
        size[i] = number(file, 16 + i * 8);
        if (number(file, 20 + i * 8)) return NotUnderstood; // compressed
    }
    if (file[56] != 0 || number(file, 60) != 1) return NotUnderstood;
    enum { Strings, Keys, Nodes, Attributes, Values };
    std::string section[5];
    size_t at = 64, valuesAt = 0;
    for (int i : { Strings, Nodes, Attributes, Values, Keys }) {
        if (at + size[i] > file.size()) return NotUnderstood;
        if (i == Values) valuesAt = at;
        section[i] = file.substr(at, size[i]);
        at += size[i];
    }
    auto const& strings = section[Strings]; auto const& nodes = section[Nodes]; auto const& attributes = section[Attributes]; auto const& values = section[Values];
    if (nodes.size() % 16 || attributes.size() % 16 || strings.size() < 4) return NotUnderstood;
    std::vector<std::pair<uint32_t, std::string>> names;
    at = 4;
    for (uint32_t bucket = 0, buckets = number(strings, 0); bucket < buckets; ++bucket) {
        uint16_t count = 0, length = 0;
        if (at + 2 > strings.size()) return NotUnderstood;
        memcpy(&count, &strings[at], 2);
        at += 2;
        for (uint32_t i = 0; i < count; ++i) {
            if (at + 2 > strings.size()) return NotUnderstood;
            memcpy(&length, &strings[at], 2);
            at += 2;
            if (at + length > strings.size()) return NotUnderstood;
            names.emplace_back(bucket << 16 | i, strings.substr(at, length));
            at += length;
        }
    }
    auto name = [&](char const* s) { for (auto const& n : names) if (n.second == s) return n.first; return 0xffffffffu; };
    auto const entry = name("ConfigEntry"), mapKey = name("MapKey"), valueName = name("Value");
    if (name("Config") == 0xffffffffu) return NotUnderstood;
    if (entry == 0xffffffffu || mapKey == 0xffffffffu || valueName == 0xffffffffu) return NoEntry;
    for (size_t node = 0; node < nodes.size(); node += 16) {
        if (number(nodes, node) != entry) continue;
        std::string key;
        size_t value = None;
        auto a = number(nodes, node + 12);
        for (size_t guard = 0; a != 0xffffffffu && a * 16ull < attributes.size() && guard < attributes.size(); ++guard) {
            auto id = number(attributes, a * 16), kind = number(attributes, a * 16 + 4), offset = number(attributes, a * 16 + 12);
            auto type = kind & 63, length = kind >> 6;
            if (offset + (size_t)length > values.size()) return NotUnderstood;
            if (id == mapKey && (type == 20 || type == 22 || type == 23)) key = std::string(values.substr(offset, length).c_str());
            if (id == valueName && type == 4 && length == 4) value = offset;
            a = number(attributes, a * 16 + 8);
        }
        if (key != setting) continue;
        if (value == None) return NotUnderstood;
        auto now = number(values, value);
        if (want) memcpy(&file[valuesAt + value], want, 4);
        return (int)now;
    }
    return NoEntry;
}

// ---------------------------------------------------------------- the game's packages (LSPK version 18)

inline bool ReadAt(FILE* f, uint64_t at, void* data, size_t size) { return fseeko(f, (off_t)at, SEEK_SET) == 0 && fread(data, 1, size, f) == size; }

inline bool PackedFile(std::string const& package, std::string const& wanted, std::string& out)
{
    auto f = fopen(package.c_str(), "rb");
    if (!f) return false;
    bool ok = false;
    struct __attribute__((packed)) { char Magic[4]; uint32_t Version; uint64_t List; uint32_t Size; } head;
    struct __attribute__((packed)) Entry { char Name[256]; uint32_t Low; uint16_t High; uint8_t Part, Flags; uint32_t Size, Unpacked; };
    uint32_t counts[2];
    if (ReadAt(f, 0, &head, sizeof(head)) && !memcmp(head.Magic, "LSPK", 4) && head.Version == 18 && ReadAt(f, head.List, counts, 8)
        && counts[0] < 1000000 && counts[1] < (256u << 20)) {
        std::string packed(counts[1], '\0');
        std::vector<Entry> entries(counts[0]);
        auto size = entries.size() * sizeof(Entry);
        if (ReadAt(f, head.List + 8, packed.data(), packed.size())
            && compression_decode_buffer((uint8_t*)entries.data(), size, (uint8_t const*)packed.data(), packed.size(), nullptr, COMPRESSION_LZ4_RAW) == size)
            for (auto const& e : entries) {
                if (e.Part != 0 || strncmp(e.Name, wanted.c_str(), sizeof(e.Name)) != 0) continue;
                std::string data(e.Size, '\0');
                if (!ReadAt(f, e.Low | (uint64_t)e.High << 32, data.data(), data.size())) break;
                auto method = e.Flags & 15;
                if (method == 0) { out = data; ok = true; break; }
                if (method != 1 && method != 2) break;
                // zlib's two bytes of header are not part of what Apple's decoder reads
                size_t skip = method == 1 ? 2 : 0;
                out.assign(e.Unpacked, '\0');
                ok = data.size() > skip && compression_decode_buffer((uint8_t*)out.data(), out.size(), (uint8_t const*)data.data() + skip, data.size() - skip,
                    nullptr, method == 1 ? COMPRESSION_ZLIB : COMPRESSION_LZ4_RAW) == out.size();
                break;
            }
    }
    fclose(f);
    return ok;
}

}
