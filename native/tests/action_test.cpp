// Checks action_runner.hpp's build check over the bytes read from both exes: each build passes with its own global,
// fails with the other's, and a changed byte or a wrong tail jump is refused. Build.ps1 -Test builds and runs it.
#include "../src/action_runner.hpp"
#include "action_fixture.hpp"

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
    const auto& epic = Action::Builds[0];
    const auto& steam = Action::Builds[1];
    CHECK(Action::check_code(epic, Fixture::epic_runner, Fixture::epic_by_name).empty());
    CHECK(Action::check_code(steam, Fixture::steam_runner, Fixture::steam_by_name).empty());
    CHECK(!Action::check_code(epic, Fixture::steam_runner, Fixture::steam_by_name).empty());   // Steam's global
    CHECK(!Action::check_code(steam, Fixture::epic_runner, Fixture::epic_by_name).empty());

    std::vector<uint8_t> runner(Fixture::epic_runner, Fixture::epic_runner + 47);
    runner[16] ^= 1;  // the lane-count compare
    CHECK(Action::check_code(epic, runner.data(), Fixture::epic_by_name) == "RunActionOnLane bytes differ");

    std::vector<uint8_t> by_name(Fixture::epic_by_name, Fixture::epic_by_name + Action::ByNameSize);
    by_name[0x4B] ^= 1;  // inside "mov rcx,[rcx+0x170]"
    CHECK(Action::check_code(epic, Fixture::epic_runner, by_name.data()).rfind("RunActionOnLaneName bytes differ", 0) == 0);

    CHECK(Action::raw_name(0x1234, 0) == 0x1234ULL);
    CHECK(Action::raw_name(7, 2) == 0x0000000200000007ULL);

    if (failures) return 1;
    std::printf("action_test: ok\n");
    return 0;
}
