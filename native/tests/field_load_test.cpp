// Checks field_load.hpp's build check over the tick read from both exes: each build passes and resolves its own
// targets, fails with the other's, and a changed byte is refused. Build.ps1 -Test builds and runs it.
#include "../src/field_load.hpp"
#include "field_fixture.hpp"

#include <cstdio>
#include <vector>

using namespace BossRematchNative;

static int failures = 0;
#define CHECK(cond)                                                                 \
    do {                                                                            \
        if (!(cond)) { std::printf("FAIL %s:%d %s\n", __FILE__, __LINE__, #cond); ++failures; } \
    } while (0)

int main()
{
    const auto& epic = FieldLoad::Builds[0];
    const auto& steam = FieldLoad::Builds[1];
    FieldLoad::Targets t{};
    CHECK(FieldLoad::check_code(epic, FieldFixture::epic_tick, t).empty());
    CHECK(t.load_request == 0x141352C60 && t.g2 == 0x1491D8560 && t.field_reset == 0x14142968C);
    CHECK(FieldLoad::check_code(steam, FieldFixture::steam_tick, t).empty());
    CHECK(t.g2 == 0x1491D8580 && t.flow_flag == 0x141371E4C && t.g == 0x148F325B8);
    CHECK(!FieldLoad::check_code(epic, FieldFixture::steam_tick, t).empty());   // Steam's targets
    CHECK(!FieldLoad::check_code(steam, FieldFixture::epic_tick, t).empty());

    std::vector<uint8_t> tick(FieldFixture::epic_tick, FieldFixture::epic_tick + FieldLoad::TickSize);
    tick[0x1BC] ^= 1;  // inside the store of the slot
    CHECK(FieldLoad::check_code(epic, tick.data(), t).rfind("the field-load tick's bytes differ", 0) == 0);

    if (failures) return 1;
    std::printf("field_load_test: ok\n");
    return 0;
}
