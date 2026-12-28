// The save a rematch loads: the player's own save with a checkpoint pack's story and world put in (made by tools/graft_pack.py).
// The same result as tools/graft.py, byte for byte.
#pragma once
#include <string>

namespace Graft {
// `save` becomes the graft. False and why when the pack or the save isn't what we know; `save` then means nothing.
bool Build(std::string* save, const std::string& pack, std::string* why);
// The save's own write time (FDateTime ticks, UTC). The newest one is what Continue loads.
inline constexpr size_t kTimeAt = 0x3DC0;
inline constexpr long long kTicksAt1970 = 621355968000000000, kTicksPerSecond = 10000000;
long long Time(const std::string& save);       // -1 when too short
void SetTime(std::string* save, long long ticks);
}  // namespace Graft
