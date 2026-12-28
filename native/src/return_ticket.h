// The return ticket: the player's saves, put back after a rematch. The same files and the same order of steps as the Lua version
// (return_ticket.lua, 1.0.5), so a rematch begun with either version can be ended by the other.
//
// Before a rematch loads, every save file is copied to the return folder and read back; only then is the ticket written, then the marker,
// and only then may the rematch put its save in the autosave slot. The return copies every file back, moves save files the rematch made
// into the return folder, checks every file again and removes the ticket last. Every step can be repeated: closing the game at any point
// leaves either no ticket and untouched saves, or a ticket that the next start finishes.
//
// Files only: no game, no threads. Safe before the game has started.
#pragma once
#include <string>
#include <vector>

namespace Ticket {

using Path = std::wstring;                      // folders without a trailing backslash

inline constexpr wchar_t kTicket[] = L"ticket.txt", kMarker[] = L"return-pending.txt", kReadme[] = L"README.txt";
inline constexpr int kMarkerFormat = 1;

struct Result {
    bool ok = false;
    std::string what;                           // "restored", "nothing_pending", "cleared_restored", "busy", or why it failed
    int restored = 0, set_aside = 0, files = 0;
};
struct Marker {
    bool exists = false, unparsed = false;      // one that can't be read counts as set and pending
    int format = 0;
    std::string owner, state, save_dir, return_dir, return_slot, since;   // UTF-8 as we write them; 1.0.5 wrote Windows' own code page
};

std::string Utf8(const std::wstring& text);
bool Load(const Path& path, std::string* data);                           // a whole file
bool Save(const Path& path, const std::string& data, std::string* why);   // checked, and swapped in whole

std::vector<std::wstring> SaveFiles(const Path& save_dir);                // the names that are there
bool Pending(const Path& return_dir);
Marker ReadMarker(const Path& folder);
std::string State(const std::vector<Path>& marker_folders);               // "pending", "restored" or ""
void Clear(const std::vector<Path>& marker_folders);                      // once the player's own save has loaded back

// Backs everything up and writes the ticket, then a marker in each folder. Refuses with "return_pending" while an earlier one is open.
Result Open(const Path& save_dir, const Path& return_dir, const std::vector<Path>& marker_folders, const std::string& note, int return_slot);
// Puts everything back. at_start: nothing is loaded yet, so the markers go; otherwise they say "restored" until Clear.
Result Restore(const Path& return_dir, const std::vector<Path>& marker_folders, bool at_start);
// At the game's start: finishes what this folder's marker says. While it works, the marker is locked, so the UE4SS version of the mod,
// which may be starting at the same moment, sees none and leaves the files alone.
Result RecoverAtStart(const Path& marker_folder);

}  // namespace Ticket
