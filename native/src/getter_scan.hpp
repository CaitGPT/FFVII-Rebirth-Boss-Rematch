// Finds the game's GetDifficulty(bool ignoreOverride) by its code bytes, the same signature as
// tools/live/difficulty_live.py, and resolves the two rip-relative addresses it reads. No Windows or UE4SS code here,
// so tests/scan_test.cpp can check it over a plain byte buffer.
#pragma once

#include <array>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <vector>

namespace BossRematchNative
{
    // mov rax,[rip+G]; test rax,rax; jz; test cl,cl; jnz; cmp [rax+0xBCA],cl; jnz; mov rax,[rax+0x100];
    // mov rax,[rax+0x28]; add rax,0x10; jz; cmp byte [rip+F],0; jnz; mov al,[rax+0x20]; ret
    // -1 is a wildcard byte.
    constexpr std::array<int16_t, 54> GETTER_SIGNATURE{
        0x48, 0x8B, 0x05, -1, -1, -1, -1,          // 0  mov rax,[rip+G]   (displacement at 3)
        0x48, 0x85, 0xC0,                          // 7  test rax,rax
        0x74, -1,                                  // 10 jz
        0x84, 0xC9,                                // 12 test cl,cl
        0x75, -1,                                  // 14 jnz
        0x38, 0x88, 0xCA, 0x0B, 0x00, 0x00,        // 16 cmp [rax+0xBCA],cl
        0x75, -1,                                  // 22 jnz
        0x48, 0x8B, 0x80, 0x00, 0x01, 0x00, 0x00,  // 24 mov rax,[rax+0x100]
        0x48, 0x8B, 0x40, 0x28,                    // 31 mov rax,[rax+0x28]
        0x48, 0x83, 0xC0, 0x10,                    // 35 add rax,0x10
        0x74, -1,                                  // 39 jz
        0x80, 0x3D, -1, -1, -1, -1, 0x00,          // 41 cmp byte [rip+F],0   (displacement at 43, 7 bytes long)
        0x75, -1,                                  // 48 jnz
        0x8A, 0x40, 0x20,                          // 50 mov al,[rax+0x20]
        0xC3};                                     // 53 ret

    constexpr size_t GLOBAL_DISP_AT = 3, GLOBAL_NEXT_IP = 7;
    constexpr size_t FORCE_DISP_AT = 43, FORCE_NEXT_IP = 48;

    // Offsets on G (the difficulty manager): TOptional<EDifficulty> value, then its is-set flag; the Options holder.
    constexpr uintptr_t OVERRIDE_VALUE = 0xBC9, OVERRIDE_FLAG = 0xBCA;
    constexpr uintptr_t OPTIONS_HOLDER = 0x100, OPTIONS_INNER = 0x28, OPTIONS_VALUE = 0x30;

    struct GetterMatch
    {
        uint64_t getter{};      // address of the getter's first byte
        uint64_t global{};      // address of the pointer to G
        uint64_t force_hard{};  // address of the byte that stores the player's own Hard setting
    };

    inline int32_t read_i32(const uint8_t* p)
    {
        int32_t v;
        std::memcpy(&v, p, sizeof v);
        return v;
    }

    inline bool matches_at(const uint8_t* p)
    {
        for (size_t i = 0; i < GETTER_SIGNATURE.size(); ++i)
            if (GETTER_SIGNATURE[i] >= 0 && p[i] != static_cast<uint8_t>(GETTER_SIGNATURE[i])) return false;
        return true;
    }

    // Every match in bytes, where bytes[0] sits at base_address. The caller requires exactly one.
    inline std::vector<GetterMatch> find_getter(const uint8_t* bytes, size_t size, uint64_t base_address)
    {
        std::vector<GetterMatch> out;
        const size_t n = GETTER_SIGNATURE.size();
        if (!bytes || size < n) return out;
        const uint8_t* end = bytes + (size - n + 1);
        for (const uint8_t* p = bytes; p < end;)
        {
            p = static_cast<const uint8_t*>(std::memchr(p, 0x48, static_cast<size_t>(end - p)));
            if (!p) break;
            if (matches_at(p))
            {
                const uint64_t at = base_address + static_cast<uint64_t>(p - bytes);
                GetterMatch m;
                m.getter = at;
                m.global = at + GLOBAL_NEXT_IP + static_cast<int64_t>(read_i32(p + GLOBAL_DISP_AT));
                m.force_hard = at + FORCE_NEXT_IP + static_cast<int64_t>(read_i32(p + FORCE_DISP_AT));
                out.push_back(m);
            }
            ++p;
        }
        return out;
    }
}
