// Steam's launch options and the other text rules of the Mac installer (tools/macos/installer/Files.h):
//   clang++ -std=c++20 tests/macos/files-test.cpp -lcompression -o /tmp/files-test && /tmp/files-test
#include "../../tools/macos/installer/Files.h"
#include <cassert>
#include <cstdio>

int main()
{
    using namespace files;
    std::string const plain = "\"UserLocalConfigStore\"\n{\n\t\"Software\"\n\t{\n\t\t\"Valve\"\n\t\t{\n\t\t\t\"Steam\"\n\t\t\t{\n\t\t\t\t\"apps\"\n\t\t\t\t{\n"
        "\t\t\t\t\t\"1086940\"\n\t\t\t\t\t{\n\t\t\t\t\t\t\"LastPlayed\"\t\t\"5\"\n\t\t\t\t\t\t\"cloud\"\n\t\t\t\t\t\t{\n\t\t\t\t\t\t\t\"x\"\t\t\"1\"\n\t\t\t\t\t\t}\n\t\t\t\t\t}\n"
        "\t\t\t\t\t\"7\"\n\t\t\t\t\t{\n\t\t\t\t\t\t\"LaunchOptions\"\t\t\"-other\"\n\t\t\t\t\t}\n\t\t\t\t}\n\t\t\t}\n\t\t}\n\t}\n\t\"1086940\"\t\t\"noise\"\n}\n";
    std::string s = plain, value;
    assert(LaunchOptions(s, "1086940", value) && value.empty());
    assert(!LaunchOptions(s, "999", value));
    assert(SetLaunchOptions(s, "1086940", "/Users/a/Library/BG3Access/start %command%"));
    assert(LaunchOptions(s, "1086940", value) && value == "/Users/a/Library/BG3Access/start %command%");
    assert(LaunchOptions(s, "7", value) && value == "-other");
    assert(SetLaunchOptions(s, "1086940", "say \"hi\" C:\\x"));
    assert(LaunchOptions(s, "1086940", value) && value == "say \"hi\" C:\\x");
    assert(SetLaunchOptions(s, "1086940", ""));
    // Set back to nothing the file differs by the empty value alone.
    auto line = s.find("\t\t\t\t\t\t\"LaunchOptions\"\t\t\"\"\n");
    assert(line != None && s.substr(0, line) + s.substr(line + 26) == plain);
    std::string broken = "\"UserLocalConfigStore\"\n{\n";
    assert(!SetLaunchOptions(broken, "1086940", "x") && broken == "\"UserLocalConfigStore\"\n{\n");
    auto folders = LibraryFolders("\"libraryfolders\"\n{\n\t\"0\"\n\t{\n\t\t\"path\"\t\t\"/a b\"\n\t\t\"apps\"\n\t\t{\n\t\t\t\"path\"\t\t\"no\"\n\t\t}\n\t}\n\t\"1\"\n\t{\n\t\t\"path\"\t\t\"/c\"\n\t}\n}\n");
    assert((folders == std::vector<std::string>{ "/a b", "/c" }));
    std::string keys = "{\"ToggleMap\": [\"ctrl+key:m\"], \"Shove\":[ \"key:v\" , \"key:m\"]}";
    assert(MoveKeys(keys) == 1 && keys == "{\"ToggleMap\": [\"ctrl+key:m\"], \"Shove\":[ \"ctrl+key:v\" , \"key:m\"]}");
    assert(MoveKeys(keys, true) == 2);
    // The panels keep their plain key, and get Ctrl beside it once.
    auto const panels = std::string("{\"ToggleJournal\": [ \"key:j\", \"c:x\" ], \"UIToggleAlchemy\": [\"key:q\"], \"ToggleInspiration\": [\n  \"ctrl+key:p\"\n]}");
    keys = panels;
    assert(MoveKeys(keys) == 1 && keys.find("\"ToggleJournal\": [ \"key:j\", \"ctrl+key:j\", \"c:x\" ]") != None && MoveKeys(keys) == 0);
    assert(MoveKeys(keys, true) == 1 && keys == panels);

    // config.lsf with two settings, built the way the game writes it.
    auto add = [](std::string& s, uint32_t v) { s.append((char const*)&v, 4); };
    std::string strings, nodes, attributes, values;
    char const* names[] = { "Config", "ConfigEntry", "MapKey", "Type", "Value" };
    add(strings, 5);
    for (std::string name : names) { uint16_t one = 1, length = (uint16_t)name.size(); strings.append((char*)&one, 2); strings.append((char*)&length, 2); strings += name; }
    auto id = [](uint32_t n) { return n << 16; };
    add(nodes, id(0)); add(nodes, ~0u); add(nodes, ~0u); add(nodes, ~0u);
    std::pair<char const*, uint32_t> const settings[] = { { "ShowFirstTimeSetup", 7 }, { ModPolicy, 0 } };
    for (uint32_t n = 0; n < 2; ++n) {
        auto [key, number] = settings[n];
        auto length = (uint32_t)strlen(key) + 1, first = (uint32_t)attributes.size() / 16;
        add(nodes, id(1)); add(nodes, 0); add(nodes, n == 0 ? 2 : ~0u); add(nodes, first);
        add(attributes, id(2)); add(attributes, 22 | length << 6); add(attributes, first + 1); add(attributes, (uint32_t)values.size());
        values.append(key, length);
        add(attributes, id(4)); add(attributes, 4 | 4 << 6); add(attributes, ~0u); add(attributes, (uint32_t)values.size());
        add(values, number);
    }
    std::string file = "LSOF";
    add(file, 7); file.append(8, '\0');
    for (size_t size : { strings.size(), size_t(0), nodes.size(), attributes.size(), values.size() }) { add(file, (uint32_t)size); add(file, 0); }
    add(file, 0); add(file, 1);
    file += strings + nodes + attributes + values;
    uint32_t yes = 1;
    auto const before = file;
    assert(Setting(file, "ShowFirstTimeSetup") == 7 && Setting(file, ModPolicy) == 0 && Setting(file, "Nothing") == NoEntry && file == before);
    assert(Setting(file, ModPolicy, &yes) == 0 && Setting(file, ModPolicy) == 1 && Setting(file, "ShowFirstTimeSetup") == 7 && file.size() == before.size());
    assert(Setting(file = "LSOF", ModPolicy) == NotUnderstood);
    puts("all passed");
}
