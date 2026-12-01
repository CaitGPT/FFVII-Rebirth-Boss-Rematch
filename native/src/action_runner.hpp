// The game's own Action runner: RunActionOnLane(FName action, bool appendFence, uint8 lane), the function the vending
// machine's press calls with its ShopActionID on lane 0x14 (objCmn_Prog20). Found 2026-11-27 by reading both exes:
// it queues the action on that lane and the
// lane runs it on its next update, on the game thread. Boss Rematch uses it to run actCmn_JumpToTitlB (the title jump)
// once a rematch is Ready, so nothing is spawned in the world.
//
// Supported builds, checked exactly: the exe's PE time stamp and image size, the wrapper's 47 bytes, the lane-name
// function's bytes (with its call displacements left open) and the globals those bytes point at. Anything else is
// refused with the reason. Pure functions over byte views, so tests/scan_test.cpp can check them without the game.
#pragma once
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <string>

namespace BossRematchNative::Action
{
    struct Build
    {
        const char* name;
        uint32_t stamp, image_size;
        uint64_t g_va; // the global the lane-name function reads (the lane registry is [G+0x170])
    };
    // Both builds' code reads the same here; only the data global moved by 0x40.
    inline constexpr Build Builds[] = {
        {"epic-1.005", 0x6A176A26, 0x99D9000, 0x148F325F8},
        {"steam-1.005", 0x6A16CED2, 0x99D9000, 0x148F325B8},
    };
    inline constexpr uint64_t ImageBase = 0x140000000;
    inline constexpr uint64_t RunnerVa = 0x141176A58;     // RunActionOnLane
    inline constexpr uint64_t ByNameVa = 0x1411769B0;     // RunActionOnLaneName (the wrapper's tail jump)
    inline constexpr uint64_t LaneTableVa = 0x148FEF240;  // FName[61]: objCmn_Prog00..60
    inline constexpr uint8_t VendingLane = 0x14;          // objCmn_Prog20, the vending machine's lane
    inline constexpr uint64_t RegistryOffset = 0x170;     // [G+0x170], the lane registry

    // RunActionOnLane, exact (identical in both builds).
    inline constexpr uint8_t RunnerBytes[47] = {
        0xB8, 0x28, 0x00, 0x00, 0x00, 0xE8, 0x1E, 0x51, 0xFF, 0x00, 0x48, 0x2B, 0xE0, 0x41, 0x80, 0xF8,
        0x3D, 0x0F, 0x84, 0x3B, 0x64, 0x4D, 0x01, 0x45, 0x0F, 0xB6, 0xC0, 0x48, 0x8D, 0x05, 0xC6, 0x87,
        0xE7, 0x07, 0x4E, 0x8B, 0x04, 0xC0, 0x48, 0x83, 0xC4, 0x28, 0xE9, 0x29, 0xFF, 0xFF, 0xFF};
    // RunActionOnLaneName: -1 for call and rip displacements, branch offsets.
    inline constexpr int ByNamePattern[] = {
        0x48, 0x89, 0x5C, 0x24, 0x08, 0x48, 0x89, 0x74, 0x24, 0x10, 0x57, 0xB8, 0x60, 0x00, 0x00, 0x00, 0xE8, -1, -1, -1,
        -1, 0x48, 0x2B, 0xE0, 0x40, 0x8A, 0xF2, 0x48, 0x8B, 0xD9, 0x48, 0x8B, 0xD1, 0x49, 0x8B, 0xF8, 0x48, 0x8D, 0x4C,
        0x24, 0x40, 0xE8, -1, -1, -1, -1, 0x48, 0x83, 0x78, 0x08, 0x00, 0x74, -1, 0x48, 0x8B, 0xCF, 0xE8, -1, -1, -1, -1,
        0x85, 0xC0, 0x74, -1, 0x48, 0x8B, 0x0D, -1, -1, -1, -1, 0x8B, 0xD0, 0x48, 0x8B, 0x89, 0x70, 0x01, 0x00, 0x00,
        0xE8, -1, -1, -1, -1, 0x48, 0x8B, 0xF8, 0x48, 0x85, 0xC0, 0x74, -1, 0x48, 0x8B, 0xD3, 0x48, 0x8B, 0xC8, 0xE8, -1,
        -1, -1, -1, 0x40, 0x84, 0xF6, 0x0F, 0x85, -1, -1, -1, -1, 0xB0, 0x01};
    inline constexpr size_t ByNameSize = sizeof(ByNamePattern) / sizeof(int);
    static_assert(ByNameSize == 0x74);

    inline int32_t rel32(const uint8_t* at)
    {
        int32_t v;
        std::memcpy(&v, at, 4);
        return v;
    }

    // runner: RunnerBytes' size read at RunnerVa; by_name: ByNameSize bytes read at ByNameVa. Empty when they match the
    // build; otherwise why.
    inline std::string check_code(const Build& b, const uint8_t* runner, const uint8_t* by_name)
    {
        if (std::memcmp(runner, RunnerBytes, sizeof RunnerBytes) != 0) return "RunActionOnLane bytes differ";
        if (RunnerVa + 47 + rel32(runner + 43) != ByNameVa) return "RunActionOnLane's tail jump goes elsewhere";
        if (RunnerVa + 34 + rel32(runner + 30) != LaneTableVa) return "RunActionOnLane's lane table moved";
        for (size_t i = 0; i < ByNameSize; ++i)
            if (ByNamePattern[i] >= 0 && by_name[i] != static_cast<uint8_t>(ByNamePattern[i]))
                return "RunActionOnLaneName bytes differ at +" + std::to_string(i);
        if (ByNameVa + 0x48 + rel32(by_name + 0x44) != b.g_va) return "RunActionOnLaneName reads another global";
        return {};
    }

    // An FName's 8 bytes as the runner takes them by value: ComparisonIndex, then Number.
    inline uint64_t raw_name(uint32_t comparison_index, uint32_t number)
    {
        return static_cast<uint64_t>(comparison_index) | (static_cast<uint64_t>(number) << 32);
    }
}
