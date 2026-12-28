// Where the game code we use is, found at start-up on any build of the game, by name: no address is written here.
// Names come from the mod base's address map (rb::Address) and code is read from the EXE file on disk (rb::FileBytes), so
// another mod's hook in memory doesn't matter. Call from the mod's `search`. Writes nothing.
//
// Each address is the map's answer for its name; then its code is checked to be the shape the helper relies on, and
// the addresses that code uses must be the map's answers for the other names. Anything else turns that feature off,
// with the reason:
//   1. The difficulty override: GetDifficulty(bool ignoreOverride) reads G = *global and, unless asked not to, returns
//      the TOptional<EDifficulty> at G+0xBC9 (value) / G+0xBCA (is-set flag); then the player's Options value at
//      [[G+0x100]+0x28]+0x30, or Hard when the byte the game keeps the player's own Hard setting in is set.
//   2. The game's own Action runner: RunActionOnLane(FName action, bool appendFence, uint8 lane) refuses lane 61 and
//      over, loads the lane's FName from the lane table and tail-jumps to RunActionOnLaneName, which reads the lane
//      registry at [G+0x170] (G: game.Manager).
//   3. The field load: the pause-menu controller's tick loads slot 000 and restarts the world. Its state 1 waits for
//      IsSaveBusy(), writes the slot at sys+0x340 and sys+0x344 (sys = [*G2+0x100]) and calls LoadRequest; its state 2
//      waits for IsSaveBusy(), reads the result byte sys+0x191, clears [*G2+0x10C] and [*G2+0x110] and, on success,
//      calls FlowFlag(6, 1), FlowFlag(0xB, 1), FireRestart(), F(0), HidePause(controller, 0), sets [[*G+0x1B0]+0x7E]
//      and calls FieldReset(S()). On the builds up to 2025-03-06 the two states are split off from the tick, in another
//      order, so they are reached through the tick's own jumps and searched within.
// Every pattern is at most 16 bytes; call and rip displacements are left open.
#pragma once
#include <cstdint>
#include <cstdio>
#include <string>
#include <rb.h>

namespace BossRematchNative
{
    inline HMODULE& ImageBase() { static HMODULE m = GetModuleHandleW(nullptr); return m; }   // the tests set another EXE

    // Offsets on G (the difficulty manager): TOptional<EDifficulty> value, then its is-set flag; the Options holder.
    // GetDifficulty's code is checked to use exactly these.
    constexpr uintptr_t OVERRIDE_VALUE = 0xBC9, OVERRIDE_FLAG = 0xBCA;
    constexpr uintptr_t OPTIONS_HOLDER = 0x100, OPTIONS_INNER = 0x28, OPTIONS_VALUE = 0x30;

    namespace Action
    {
        inline constexpr uint8_t VendingLane = 0x14;       // objCmn_Prog20, the vending machine's lane
        inline constexpr uint64_t RegistryOffset = 0x170;  // [G+0x170], the lane registry

        // An FName's 8 bytes as the runner takes them by value: ComparisonIndex, then Number.
        inline uint64_t raw_name(uint32_t comparison_index, uint32_t number)
        {
            return static_cast<uint64_t>(comparison_index) | (static_cast<uint64_t>(number) << 32);
        }
    }

    namespace FieldLoad
    {
        // Offsets in the save system (sys) and the root (*G2), checked in the tick's code; and the pause controller's
        // place in S, which the tick does not show (the same on every build read).
        inline constexpr uint64_t SysOffset = 0x100, SlotA = 0x340, SlotB = 0x344, Busy = 0x190, Result = 0x191;
        inline constexpr uint64_t RootFlag = 0x10C, RootWord = 0x110;
        inline constexpr uint64_t GFlagHolder = 0x1B0, GFlag = 0x7E, Controller = 0xD8;
    }

    namespace Sites
    {
        struct Difficulty
        {
            uintptr_t getter = 0;      // GetDifficulty
            uintptr_t global = 0;      // the pointer to G
            uintptr_t force_hard = 0;  // the byte that stores the player's own Hard setting
        };
        struct Action
        {
            uintptr_t runner = 0, by_name = 0, lane_table = 0;
            uintptr_t g = 0;           // the global RunActionOnLaneName reads (game.Manager)
        };
        struct Field
        {
            uintptr_t tick = 0, busy = 0, g2 = 0, flow_flag = 0, fire_restart = 0, f = 0, hide_pause = 0, g = 0, s = 0,
                      field_reset = 0, load_request = 0;
        };

        namespace detail
        {
            inline uintptr_t Base() { return reinterpret_cast<uintptr_t>(ImageBase()); }
            inline bool InImage(uintptr_t at)
            {
                const auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(Base() + reinterpret_cast<const IMAGE_DOS_HEADER*>(Base())->e_lfanew);
                return at > Base() && at < Base() + nt->OptionalHeader.SizeOfImage;
            }
            inline uintptr_t Rel32(uintptr_t insn, int dispAt, int length)
            {
                int32_t d = 0;
                return rb::FileBytes(insn + dispAt, &d, 4) ? insn + length + d : 0;
            }
            inline std::string Hex(uintptr_t v)
            {
                char b[32];
                std::snprintf(b, sizeof b, "0x%llx", static_cast<unsigned long long>(InImage(v) ? v - Base() : 0));
                return b;
            }
            // Whether the EXE file's bytes at `at` match "48 8B ?? ...".
            inline bool Matches(uintptr_t at, const char* pattern)
            {
                for(const char* p = pattern; *p; ++at) {
                    if(*p == ' ') ++p;
                    if(*p == '?') { p += 2; continue; }
                    uint8_t b = 0;
                    if(!rb::FileBytes(at, &b, 1) || b != std::strtoul(std::string(p, 2).c_str(), nullptr, 16)) return false;
                    p += 2;
                }
                return true;
            }
            // Every place in [from, from + span) where the pattern matches; the first in `first`.
            inline int FindIn(uintptr_t from, size_t span, const char* pattern, uintptr_t& first)
            {
                int n = 0;
                for(size_t i = 0; i < span; ++i)
                    if(Matches(from + i, pattern) && n++ == 0) first = from + i;
                return n;
            }
            inline bool Name(const char* name, uintptr_t& out, std::string& why)
            {
                out = rb::Address(name);
                if(!out) why = std::string(name) + ": not found";
                return out != 0;
            }
            // The code at `at` (what) reaches `got`, which must be the map's `want` (name).
            inline bool Same(uintptr_t got, uintptr_t want, const char* what, const char* name, std::string& why)
            {
                if(got == want) return true;
                why = std::string(what) + " goes to " + Hex(got) + ", not " + name + " " + Hex(want);
                return false;
            }
        }

        // 1. The difficulty override. Fills d, or says why not. Code reads only.
        inline bool FindDifficulty(Difficulty& d, std::string& why)
        {
            using namespace detail;
            d = Difficulty{};
            uintptr_t g = 0, hard = 0;
            if(!Name("game.difficulty.GetDifficulty", g, why) || !Name("game.difficulty.PlayerHard", hard, why)) return false;
            // mov rax, [rip+global]; test rax, rax; jz; test cl, cl; jnz; cmp [rax+0xBCA], cl; jnz;
            // mov rax, [rax+0x100]; mov rax, [rax+0x28]; add rax, 0x10; jz; cmp byte [rip+hard], 0; jnz;
            // mov al, [rax+0x20]; ret
            if(!Matches(g, "48 8B 05 ?? ?? ?? ?? 48 85 C0 74 ?? 84 C9 75 ??")
               || !Matches(g + 16, "38 88 CA 0B 00 00 75 ?? 48 8B 80 00 01 00 00 48")
               || !Matches(g + 32, "8B 40 28 48 83 C0 10 74 ?? 80 3D ?? ?? ?? ?? 00")
               || !Matches(g + 48, "75 ?? 8A 40 20 C3")) { why = "GetDifficulty at " + Hex(g) + ": not the shape expected"; return false; }
            if(!Same(Rel32(g + 41, 2, 7), hard, "GetDifficulty's Hard test", "game.difficulty.PlayerHard", why)) return false;
            d.getter = g;
            d.global = Rel32(g, 3, 7);
            d.force_hard = hard;
            if(!InImage(d.global)) { why = "GetDifficulty's global is outside the image"; return false; }
            return true;
        }

        // 2. The Action runner. Fills a, or says why not. Code reads only.
        inline bool FindAction(Action& a, std::string& why)
        {
            using namespace detail;
            a = Action{};
            uintptr_t runner = 0, by_name = 0, lanes = 0, g = 0;
            if(!Name("game.action.RunActionOnLane", runner, why) || !Name("game.action.RunActionOnLaneName", by_name, why)
               || !Name("game.action.LaneTable", lanes, why) || !Name("game.Manager", g, why)) return false;
            // mov eax, 0x28; call __chkstk; sub rsp, rax; cmp r8b, 0x3D; je; movzx r8d, r8b; lea rax, [rip+lanes];
            // mov r8, [rax+r8*8]; add rsp, 0x28; jmp RunActionOnLaneName
            if(!Matches(runner, "B8 28 00 00 00 E8 ?? ?? ?? ?? 48 2B E0 41 80 F8")
               || !Matches(runner + 16, "3D 0F 84 ?? ?? ?? ?? 45 0F B6 C0 48 8D 05 ?? ??")
               || !Matches(runner + 34, "4E 8B 04 C0 48 83 C4 28 E9")) { why = "RunActionOnLane at " + Hex(runner) + ": not the shape expected"; return false; }
            if(!Same(Rel32(runner + 27, 3, 7), lanes, "RunActionOnLane's lane table", "game.action.LaneTable", why)
               || !Same(Rel32(runner + 42, 1, 5), by_name, "RunActionOnLane's tail jump", "game.action.RunActionOnLaneName", why)) return false;
            // RunActionOnLaneName: its prologue, then mov rcx, [rip+G]; mov edx, eax; mov rcx, [rcx+0x170] (the registry)
            if(!Matches(by_name, "48 89 5C 24 08 48 89 74 24 10 57 B8 60 00 00 00")) { why = "RunActionOnLaneName at " + Hex(by_name) + ": not the shape expected"; return false; }
            uintptr_t read = 0;
            if(FindIn(by_name, 0x80, "48 8B 0D ?? ?? ?? ?? 8B D0 48 8B 89 70 01 00 00", read) != 1) { why = "RunActionOnLaneName: no single read of the lane registry"; return false; }
            if(!Same(Rel32(read, 3, 7), g, "RunActionOnLaneName's global", "game.Manager", why)) return false;
            a.runner = runner; a.by_name = by_name; a.lane_table = lanes; a.g = g;
            return true;
        }

        // 3. The field load. Fills f, or says why not. Code reads only.
        inline bool FindField(Field& f, std::string& why)
        {
            using namespace detail;
            f = Field{};
            Field m;
            if(!Name("game.fieldload.PauseTick", m.tick, why) || !Name("game.save.IsSaveBusy", m.busy, why)
               || !Name("game.fieldload.Root", m.g2, why) || !Name("game.flow.SetFlag", m.flow_flag, why)
               || !Name("game.flow.FireRestart", m.fire_restart, why) || !Name("game.fieldload.F", m.f, why)
               || !Name("game.pause.Hide", m.hide_pause, why) || !Name("game.Manager", m.g, why)
               || !Name("game.fieldload.S", m.s, why) || !Name("game.fieldload.FieldReset", m.field_reset, why)
               || !Name("game.save.LoadRequest", m.load_request, why)) return false;
            const uintptr_t t = m.tick;
            // the tick: mov [rsp+8], rsi; push rdi; (frame); mov rdi, rcx; mov ecx, [rcx+0x18] (the state);
            // sub ecx, 1; je state1; sub ecx, 1; je state2
            if(!Matches(t, "48 89 74 24 08 57 B8 20 00 00 00 E8 ?? ?? ?? ??")
               || !Matches(t + 16, "48 2B E0 48 8B F9 8B 49 18 83 E9 01 0F 84 ?? ??")
               || !Matches(t + 0x22, "83 E9 01 0F 84")) { why = "the field-load tick at " + Hex(t) + ": not the shape expected"; return false; }
            const uintptr_t s1 = Rel32(t + 0x1C, 2, 6), s2 = Rel32(t + 0x25, 2, 6);
            uintptr_t at = 0;
            // state 1: call IsSaveBusy; test al, al; jnz; mov rcx, [rip+G2]; ...; the slot at sys+0x340 and +0x344;
            // call LoadRequest; mov dword [rdi+0x18], 2
            if(!Matches(s1, "E8 ?? ?? ?? ?? 84 C0 0F 85 ?? ?? ?? ?? 48 8B 0D")) { why = "the field-load tick's state 1 at " + Hex(s1) + ": not the shape expected"; return false; }
            if(!Same(Rel32(s1, 1, 5), m.busy, "state 1's first call", "game.save.IsSaveBusy", why)
               || !Same(Rel32(s1 + 13, 3, 7), m.g2, "state 1's root", "game.fieldload.Root", why)) return false;
            if(FindIn(s1, 0x40, "40 03 00 00 00", at) != 1 || FindIn(s1, 0x40, "44 03 00 00 00", at) != 1) { why = "the field-load tick's state 1: the slot is not at sys+0x340/+0x344"; return false; }
            if(FindIn(s1, 0x50, "E8 ?? ?? ?? ?? C7 47 18 02 00 00 00", at) != 1) { why = "the field-load tick's state 1: no single LoadRequest call"; return false; }
            if(!Same(Rel32(at, 1, 5), m.load_request, "state 1's load call", "game.save.LoadRequest", why)) return false;
            // state 2: call IsSaveBusy; test al, al; jnz; mov rdx, [rip+G2]; mov rax, [rdx+0x100]; mov cl, [rax+0x191];
            // the two clears; cmp cl, 1; jne; mov dl, cl; mov cl, 6; call FlowFlag; ...
            if(!Matches(s2, "E8 ?? ?? ?? ?? 84 C0 0F 85 ?? ?? ?? ?? 48 8B 15")
               || !Matches(s2 + 0x14, "48 8B 82 00 01 00 00 8A 88 91 01 00 00")) { why = "the field-load tick's state 2 at " + Hex(s2) + ": not the shape expected"; return false; }
            if(!Same(Rel32(s2, 1, 5), m.busy, "state 2's first call", "game.save.IsSaveBusy", why)
               || !Same(Rel32(s2 + 13, 3, 7), m.g2, "state 2's root", "game.fieldload.Root", why)) return false;
            if(FindIn(s2, 0x40, "C6 82 0C 01 00 00 00", at) != 1 || FindIn(s2, 0x40, "10 01 00 00 00", at) != 1) { why = "the field-load tick's state 2: the root's clears are not at +0x10C/+0x110"; return false; }
            if(FindIn(s2, 0x90, "80 F9 01 0F 85 ?? ?? ?? ?? 8A D1 B1 06 E8", at) != 1) { why = "the field-load tick's state 2: no single FlowFlag(6, 1)"; return false; }
            if(!Same(Rel32(at + 13, 1, 5), m.flow_flag, "FlowFlag(6, 1)", "game.flow.SetFlag", why)) return false;
            // mov cl, 0xB; call FlowFlag; call FireRestart; xor ecx, ecx; call F
            if(FindIn(s2, 0x90, "B1 0B E8 ?? ?? ?? ?? E8 ?? ?? ?? ?? 33 C9 E8", at) != 1) { why = "the field-load tick's state 2: no single FlowFlag(0xB, 1), FireRestart, F(0)"; return false; }
            if(!Same(Rel32(at + 2, 1, 5), m.flow_flag, "FlowFlag(0xB, 1)", "game.flow.SetFlag", why)
               || !Same(Rel32(at + 7, 1, 5), m.fire_restart, "the restart call", "game.flow.FireRestart", why)
               || !Same(Rel32(at + 14, 1, 5), m.f, "F(0)", "game.fieldload.F", why)) return false;
            // xor edx, edx; mov rcx, rdi; call HidePause; mov rax, [rip+G]; mov rcx, [rax+0x1B0]; mov byte [rcx+0x7E], 1;
            // call S; mov rcx, rax; call FieldReset
            if(FindIn(s2, 0xA0, "33 D2 48 8B CF E8 ?? ?? ?? ?? 48 8B 05", at) != 1
               || !Matches(at + 17, "48 8B 88 B0 01 00 00 C6 41 7E 01 E8 ?? ?? ?? ??")
               || !Matches(at + 33, "48 8B C8 E8")) { why = "the field-load tick's state 2: the restart's end is not the shape expected"; return false; }
            if(!Same(Rel32(at + 5, 1, 5), m.hide_pause, "HidePause", "game.pause.Hide", why)
               || !Same(Rel32(at + 10, 3, 7), m.g, "the restart's flag global", "game.Manager", why)
               || !Same(Rel32(at + 28, 1, 5), m.s, "the singleton call", "game.fieldload.S", why)
               || !Same(Rel32(at + 36, 1, 5), m.field_reset, "FieldReset", "game.fieldload.FieldReset", why)) return false;
            f = m;
            return true;
        }
    }
}
