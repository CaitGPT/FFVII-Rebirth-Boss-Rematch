#include "rematch_files.h"
#include <windows.h>
#include <algorithm>
#include <ctime>
#include "graft.h"

namespace RematchFiles {
namespace {
constexpr wchar_t kAutosave[] = L"\\ff7rebirth000.sav";
bool Exists(const Path& path) { return GetFileAttributesW(path.c_str()) != INVALID_FILE_ATTRIBUTES; }
long long SavedTime(const Path& path)           // reads those 8 bytes only
{
    long long time = -1;
    const HANDLE f = CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_EXISTING, 0, nullptr);
    if (f == INVALID_HANDLE_VALUE) return -1;
    OVERLAPPED at = {};
    at.Offset = DWORD(Graft::kTimeAt);
    DWORD got = 0;
    if (!ReadFile(f, &time, 8, &got, &at) || got != 8) time = -1;
    CloseHandle(f);
    return time;
}
std::wstring Newest(const Path& folder, long long* time)
{
    std::wstring best;
    *time = -1;
    for (const std::wstring& name : Ticket::SaveFiles(folder)) {
        if (!isdigit(name[10])) continue;       // common and device aren't slots
        const long long t = SavedTime(folder + L"\\" + name);
        if (t > *time) { *time = t; best = name; }
    }
    return best;
}
std::vector<std::wstring> Folders(const Path& in)
{
    std::vector<std::wstring> names;
    WIN32_FIND_DATAW f;
    const HANDLE search = FindFirstFileW((in + L"\\*").c_str(), &f);
    if (search == INVALID_HANDLE_VALUE) return names;
    do if ((f.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) && f.cFileName[0] != L'.') names.push_back(f.cFileName);
    while (FindNextFileW(search, &f));
    FindClose(search);
    return names;
}
bool WriteGraft(Rematch* r, const Path& player, const Path& pack_file, long long after, std::string* why)
{
    std::string save, pack;
    if (!Ticket::Load(pack_file, &pack)) { *why = "the checkpoint pack can't be read: " + Ticket::Utf8(pack_file); return false; }
    if (!Ticket::Load(player, &save)) { *why = "can't be read: " + Ticket::Utf8(player); return false; }
    if (!Graft::Build(&save, pack, why)) return false;
    r->graft_time = std::max(Graft::kTicksAt1970 + _time64(nullptr) * Graft::kTicksPerSecond, after + Graft::kTicksPerSecond);
    Graft::SetTime(&save, r->graft_time);
    return Ticket::Save(r->save_dir + kAutosave, save, why);
}
}  // namespace

Path FindSaves(const Path& documents, const std::string& store, std::string* why)
{
    Path base = documents;
    std::replace(base.begin(), base.end(), L'/', L'\\');
    while (!base.empty() && base.back() == L'\\') base.pop_back();
    if (base.empty()) { *why = "the game named no Documents folder"; return {}; }
    base += L"\\My Games\\FINAL FANTASY VII REBIRTH";
    Path best;
    long long best_time = -1;
    for (const bool any : {false, true}) {      // this copy's store first
        for (const char* name : {"EOS", "Steam"}) {
            if (!any && store != name) continue;
            const Path in = base + L"\\" + std::wstring(name, name + strlen(name));
            for (const std::wstring& account : Folders(in)) {
                const Path folder = in + L"\\" + account;
                long long time = -1;
                if (Exists(folder + L"\\ff7rebirthcommon.sav") && !Newest(folder, &time).empty() && time > best_time) { best = folder; best_time = time; }
            }
        }
        if (!best.empty()) return best;
    }
    *why = "no saves under " + Ticket::Utf8(base);
    return {};
}

Rematch Prepare(const Request& q)
{
    Rematch r;
    r.save_dir = FindSaves(q.documents, q.store, &r.why);
    if (r.save_dir.empty()) return r;
    // Beside the store folders, so that no cloud sync picks the copies up
    const size_t store = r.save_dir.find_last_of(L'\\', r.save_dir.find_last_of(L'\\') - 1);
    r.return_dir = r.save_dir.substr(0, store) + L"\\BossRematch-return";
    long long time = -1;
    r.player = Newest(r.save_dir, &time);
    r.slot = _wtoi(r.player.c_str() + 10);
    const Ticket::Result opened = Ticket::Open(r.save_dir, r.return_dir, q.markers, q.note, r.slot);
    if (!opened.ok) {
        r.why = opened.what != "return_pending" ? "backup: " + opened.what
              : "the saves of an earlier rematch are still in " + Ticket::Utf8(r.return_dir) + ". README.txt there says how to put them back";
        return r;
    }
    r.files = opened.files;
    r.ok = WriteGraft(&r, r.return_dir + L"\\" + r.player, q.pack, time, &r.why);
    if (!r.ok) {
        const Ticket::Result back = Ticket::Restore(r.return_dir, q.markers, true);
        if (!back.ok) r.why += "; and the saves couldn't be put back yet: " + back.what;
    }
    return r;
}
bool Renew(Rematch* r, const Path& pack, std::string* what)
{
    const long long now = SavedTime(r->save_dir + kAutosave);
    if (now >= 0 && now == r->graft_time) { *what = "unchanged"; return true; }
    if (!WriteGraft(r, r->return_dir + L"\\" + r->player, pack, now, what)) return false;
    *what = "rebuilt";
    return true;
}
}  // namespace RematchFiles
