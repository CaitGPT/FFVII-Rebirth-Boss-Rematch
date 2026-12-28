// The helper's site search (src/sites.hpp) on exe files, offline: sites_test.exe <ff7rebirth_.exe>, one exe a run.
// The exe is loaded without running it; nothing runs in a game. On the two 1.005 copies the
// answer must equal the addresses the 1.0.2 helper carried (its tables, checked byte for byte then, and in the game;
// the getter by its signature scan); on any other build every site must be found, and is printed. Exit code: number of
// failures.
#include <windows.h>

#include <cstdio>
#include <string>

#include "../src/sites.hpp"
#include <internal.h>   // the mod base: which EXE it reads

using namespace BossRematchNative;
namespace
{
    // The 1.0.2 helper's addresses (RVAs; it wrote them at the preferred base 0x140000000), keyed by the PE link stamp.
    struct Oracle
    {
        uint32_t stamp;
        const char* name;
        uint32_t getter, global, force_hard;
        uint32_t runner, by_name, lane_table, g;
        uint32_t tick, busy, g2, flow_flag, fire_restart, f, hide_pause, s, field_reset, load_request;
    };
    constexpr Oracle Oracles[] = {
        {0x6A176A26, "epic-1.005", 0xc215e8, 0x91d8560, 0x7039785, 0x1176a58, 0x11769b0, 0x8fef240, 0x8f325f8,
         0xdce338, 0xf1321c, 0x91d8560, 0x1371e58, 0x14b6de4, 0x1367bfc, 0xfe213c, 0x8a5b8c, 0x142968c, 0x1352c60},
        {0x6A16CED2, "steam-1.005", 0xc215e8, 0x91d8580, 0x7039745, 0x1176a58, 0x11769b0, 0x8fef240, 0x8f325b8,
         0xdce338, 0xf1321c, 0x91d8580, 0x1371e4c, 0x14b6dd4, 0x1367bfc, 0xfe213c, 0x8a5b8c, 0x142967c, 0x1352c60},
    };
    uint32_t Stamp(const uint8_t* base)
    {
        const auto* dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(base);
        return reinterpret_cast<const IMAGE_NT_HEADERS64*>(base + dos->e_lfanew)->FileHeader.TimeDateStamp;
    }
    uint32_t R(uintptr_t a) { return static_cast<uint32_t>(a ? a - reinterpret_cast<uintptr_t>(ImageBase()) : 0); }
}

int main(int argc, char** argv)
{
    SetPriorityClass(GetCurrentProcess(), IDLE_PRIORITY_CLASS);
    int failures = 0;
    for(int i = 1; i < argc && i < 2; ++i) {
        const std::wstring path(argv[i], argv[i] + std::strlen(argv[i]));
        ImageBase() = LoadLibraryExW(path.c_str(), nullptr, DONT_RESOLVE_DLL_REFERENCES);
        if(!ImageBase()) { std::printf("FAIL %s: cannot load\n", argv[i]); return 1; }
        rb::exe = reinterpret_cast<uintptr_t>(ImageBase());
        const uint32_t stamp = Stamp(reinterpret_cast<const uint8_t*>(ImageBase()));
        const Oracle* o = nullptr;
        for(const auto& c : Oracles) if(c.stamp == stamp) o = &c;
        std::printf("%s (stamp %08X%s%s)\n", argv[i], stamp, o ? ", " : "", o ? o->name : "");

        Sites::Difficulty d;
        Sites::Action a;
        Sites::Field f;
        std::string whyD, whyA, whyF;
        const bool okD = Sites::FindDifficulty(d, whyD), okA = Sites::FindAction(a, whyA), okF = Sites::FindField(f, whyF);
        if(okD) std::printf("  difficulty: GetDifficulty %#x global %#x PlayerHard %#x\n", R(d.getter), R(d.global), R(d.force_hard));
        else { std::printf("  FAIL difficulty: %s\n", whyD.c_str()); ++failures; }
        if(okA) std::printf("  action: RunActionOnLane %#x RunActionOnLaneName %#x LaneTable %#x Manager %#x\n", R(a.runner), R(a.by_name), R(a.lane_table), R(a.g));
        else { std::printf("  FAIL action: %s\n", whyA.c_str()); ++failures; }
        if(okF)
            std::printf("  field load: PauseTick %#x IsSaveBusy %#x Root %#x SetFlag %#x FireRestart %#x F %#x Hide %#x Manager %#x S %#x FieldReset %#x LoadRequest %#x\n",
                        R(f.tick), R(f.busy), R(f.g2), R(f.flow_flag), R(f.fire_restart), R(f.f), R(f.hide_pause), R(f.g), R(f.s),
                        R(f.field_reset), R(f.load_request));
        else { std::printf("  FAIL field load: %s\n", whyF.c_str()); ++failures; }
        if(o && okD && okA && okF) {
            const bool same = R(d.getter) == o->getter && R(d.global) == o->global && R(d.force_hard) == o->force_hard
                && R(a.runner) == o->runner && R(a.by_name) == o->by_name && R(a.lane_table) == o->lane_table && R(a.g) == o->g
                && R(f.tick) == o->tick && R(f.busy) == o->busy && R(f.g2) == o->g2 && R(f.flow_flag) == o->flow_flag
                && R(f.fire_restart) == o->fire_restart && R(f.f) == o->f && R(f.hide_pause) == o->hide_pause && R(f.g) == o->g
                && R(f.s) == o->s && R(f.field_reset) == o->field_reset && R(f.load_request) == o->load_request;
            std::printf("  %s: the 1.0.2 helper's addresses for %s\n", same ? "same as" : "FAIL: differs from", o->name);
            if(!same) ++failures;
        }
    }
    if(Action::raw_name(7, 2) != 0x0000000200000007ULL) { std::printf("FAIL raw_name\n"); ++failures; }
    std::printf("%d failure(s)\n", failures);
    return failures;
}
