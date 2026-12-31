#include "GroundFlags.h"
#include <iostream>
#include <stdexcept>
#include <string_view>

using bg3se::navigation::WalkBarredBy;
void Check(bool ok, char const* message) { if (!ok) throw std::runtime_error(message); }

int main() {
    try {
        // AiBaseFlags and AiExtraFlags (from bit 46) as they stand in a tile's 64 bits.
        constexpr uint64_t WalkBlock = 0x2, WalkBlockCharacter = 0x10, Item = 0x80, Trap = 0x40000,
            Door = 0x400000, DoorItemBlock = 0x800000, FireOnGround = 1ull << 24, Ledge = 8ull << 46, Chasm = 1ull << 54;
        auto by = [](uint64_t flags) { return std::string_view(WalkBarredBy(flags)); };
        Check(by(0).empty(), "open ground bars no one");
        Check(by(Item) == "WalkBlockItem", "an item on the tile");
        Check(by(Chasm) == "Chasm", "a chasm's bottom");
        Check(by(Chasm | Item | Ledge) == "Chasm", "a chasm says more than what lies in it");
        Check(by(0x4) == "WalkBlock2" && by(Door | DoorItemBlock) == "Door", "a wall and a door");
        Check(by(Item | Door) == "WalkBlockItem", "an item in a doorway");
        Check(by(WalkBlock | WalkBlockCharacter | Trap | FireOnGround | Ledge).empty(), "flags outside the game's mask bar no one");
        std::cout << "Ground flag checks passed\n";
        return 0;
    } catch (std::exception const& error) { std::cerr << error.what() << '\n'; return 1; }
}
