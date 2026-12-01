// Checks the getter signature scan over byte buffers: the Epic 1.005 addresses resolve as difficulty_live.py resolves
// them, a near miss is not a match, and two copies are both reported (the mod then refuses). Build with
// -DBOSS_REMATCH_NATIVE_TESTS=ON; Build.ps1 -Test does it.
#include "../src/getter_scan.hpp"

#include <cstdio>
#include <cstdlib>

using namespace BossRematchNative;

static int failures = 0;
#define CHECK(cond)                                                                 \
    do {                                                                            \
        if (!(cond)) { std::printf("FAIL %s:%d %s\n", __FILE__, __LINE__, #cond); ++failures; } \
    } while (0)

// Writes the signature at bytes[at] (bytes[0] at base), with displacements that point at global and force_hard.
static void place(std::vector<uint8_t>& bytes, size_t at, uint64_t base, uint64_t global, uint64_t force_hard)
{
    for (size_t i = 0; i < GETTER_SIGNATURE.size(); ++i)
        bytes[at + i] = GETTER_SIGNATURE[i] >= 0 ? static_cast<uint8_t>(GETTER_SIGNATURE[i]) : 0x5A;
    const uint64_t getter = base + at;
    const int32_t g = static_cast<int32_t>(static_cast<int64_t>(global - (getter + GLOBAL_NEXT_IP)));
    const int32_t f = static_cast<int32_t>(static_cast<int64_t>(force_hard - (getter + FORCE_NEXT_IP)));
    std::memcpy(&bytes[at + GLOBAL_DISP_AT], &g, 4);
    std::memcpy(&bytes[at + FORCE_DISP_AT], &f, 4);
}

int main()
{
    // Epic 1.005: getter 0x140C215E8, global 0x1491D8560, forced-Hard byte 0x147039785.
    const uint64_t base = 0x140C00000, getter = 0x140C215E8, global = 0x1491D8560, force = 0x147039785;
    std::vector<uint8_t> bytes(0x40000, 0x48);  // all 0x48 so every position is a candidate
    place(bytes, static_cast<size_t>(getter - base), base, global, force);

    auto hits = find_getter(bytes.data(), bytes.size(), base);
    CHECK(hits.size() == 1);
    if (hits.size() == 1)
    {
        CHECK(hits[0].getter == getter);
        CHECK(hits[0].global == global);
        CHECK(hits[0].force_hard == force);
    }

    // A backwards displacement resolves too.
    std::vector<uint8_t> back(0x1000, 0xCC);
    place(back, 0x800, 0x150000000, 0x14F000000, 0x14F000010);
    hits = find_getter(back.data(), back.size(), 0x150000000);
    CHECK(hits.size() == 1 && hits[0].global == 0x14F000000 && hits[0].force_hard == 0x14F000010);

    // One fixed byte wrong (the 0xBCA offset): no match.
    auto miss = bytes;
    miss[static_cast<size_t>(getter - base) + 18] = 0xCB;
    CHECK(find_getter(miss.data(), miss.size(), base).empty());

    // A match flush with the end of the buffer is found; one cut short is not.
    std::vector<uint8_t> tail(GETTER_SIGNATURE.size() + 3, 0x90);
    place(tail, 3, 0x1000, 0x2000, 0x3000);
    CHECK(find_getter(tail.data(), tail.size(), 0x1000).size() == 1);
    CHECK(find_getter(tail.data(), tail.size() - 1, 0x1000).empty());

    // Two copies: both reported.
    auto twice = bytes;
    place(twice, 0x100, base, global, force);
    CHECK(find_getter(twice.data(), twice.size(), base).size() == 2);

    CHECK(find_getter(nullptr, 0, 0).empty());

    std::printf(failures ? "scan_test: %d failure(s)\n" : "scan_test: all passed\n", failures);
    return failures ? EXIT_FAILURE : EXIT_SUCCESS;
}
