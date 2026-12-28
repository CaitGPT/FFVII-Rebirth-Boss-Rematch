#include "return_ticket.h"
#include <windows.h>
#include <algorithm>
#include <cctype>
#include <cstring>
#include <ctime>
#include <memory>

namespace Ticket {
std::string Utf8(const std::wstring& text)
{
    std::string out(size_t(WideCharToMultiByte(CP_UTF8, 0, text.data(), int(text.size()), nullptr, 0, nullptr, nullptr)), 0);
    WideCharToMultiByte(CP_UTF8, 0, text.data(), int(text.size()), out.data(), int(out.size()), nullptr, nullptr);
    return out;
}
namespace {
const char kReadmeText[] =
    "Boss Rematch return folder.\n\n"
    "While a rematch runs, this folder holds a copy of every FINAL FANTASY VII REBIRTH save file as it was before the\n"
    "rematch. The mod copies them back when the rematch ends, or at the next game start if the game closed mid-rematch.\n\n"
    "If the mod has been removed and ticket.txt is still here: with the game closed, copy every .sav file from this\n"
    "folder back into the save folder named in ticket.txt (save_dir), replacing the files there.\n";
constexpr long long kOld = 24 * 60 * 60;        // seconds; see PutBack

Path Join(const Path& folder, const std::wstring& name) { return folder + L"\\" + name; }
bool Exists(const Path& path) { return GetFileAttributesW(path.c_str()) != INVALID_FILE_ATTRIBUTES; }
std::wstring Wide(const std::string& text, UINT page)   // empty when it isn't valid UTF-8
{
    const DWORD strict = page == CP_UTF8 ? MB_ERR_INVALID_CHARS : 0;
    std::wstring out(size_t(MultiByteToWideChar(page, strict, text.data(), int(text.size()), nullptr, 0)), 0);
    MultiByteToWideChar(page, strict, text.data(), int(text.size()), out.data(), int(out.size()));
    return out;
}
// A folder as a ticket or marker names it: ours is UTF-8; the Lua version's is in the code page of whichever Windows call gave it.
Path Folder(const std::string& text)
{
    for (const UINT page : {UINT(CP_UTF8), UINT(CP_ACP), UINT(CP_OEMCP)}) {
        const Path path = Wide(text, page);
        if (!path.empty() && Exists(path)) return path;
    }
    const Path path = Wide(text, CP_UTF8);
    return path.empty() ? Wide(text, CP_ACP) : path;
}

struct File {
    HANDLE handle = INVALID_HANDLE_VALUE;
    File(const Path& path, DWORD access, DWORD share, DWORD how) : handle(CreateFileW(path.c_str(), access, share, nullptr, how, FILE_ATTRIBUTE_NORMAL | FILE_FLAG_SEQUENTIAL_SCAN, nullptr)) {}
    ~File() { Close(); }
    File(const File&) = delete;
    File& operator=(const File&) = delete;
    void Close() { if (handle != INVALID_HANDLE_VALUE) CloseHandle(handle); handle = INVALID_HANDLE_VALUE; }
    explicit operator bool() const { return handle != INVALID_HANDLE_VALUE; }
    long long Size() const { LARGE_INTEGER n; return GetFileSizeEx(handle, &n) ? n.QuadPart : -1; }
    bool Read(void* to, DWORD size, DWORD* got) const { return ReadFile(handle, to, size, got, nullptr) != 0; }
    bool Write(const void* from, DWORD size) const { DWORD done; return WriteFile(handle, from, size, &done, nullptr) && done == size; }
};
constexpr DWORD kChunk = 1 << 20;
constexpr size_t kLargest = 64 << 20;            // a save is 23 MB
bool ReadAll(const File& file, std::string* text)
{
    text->clear();
    std::string part(1 << 16, 0);
    for (DWORD got;;) {
        if (!file.Read(part.data(), DWORD(part.size()), &got)) return false;
        if (!got) return true;
        text->append(part, 0, got);
        if (text->size() > kLargest) return false;
    }
}
bool ReadText(const Path& path, std::string* text)
{
    const File file(path, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, OPEN_EXISTING);
    return file && ReadAll(file, text);
}
bool Same(const Path& a, const Path& b)
{
    const File x(a, GENERIC_READ, FILE_SHARE_READ, OPEN_EXISTING), y(b, GENERIC_READ, FILE_SHARE_READ, OPEN_EXISTING);
    if (!x || !y || x.Size() < 0 || x.Size() != y.Size()) return false;
    const auto p = std::make_unique<char[]>(kChunk), q = std::make_unique<char[]>(kChunk);
    for (long long left = x.Size(); left > 0;) {
        DWORD m, n;
        if (!x.Read(p.get(), kChunk, &m) || !y.Read(q.get(), kChunk, &n) || !m || m != n || memcmp(p.get(), q.get(), m) != 0) return false;
        left -= m;
    }
    return true;
}
std::string Error(const char* step, const Path& path)
{
    const DWORD error = GetLastError();
    return std::string(step) + " " + Utf8(path) + ": error " + std::to_string(error);
}

// Through a temporary file beside the target, read back, then swapped in by one Windows call, so the target is always whole.
bool SwapIn(const Path& temporary, const Path& to, std::string* why)
{
    if (MoveFileExW(temporary.c_str(), to.c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)) return true;
    *why = Error("replace", to);
    DeleteFileW(temporary.c_str());
    return false;
}
bool Copy(const Path& from, const Path& to, std::string* why)
{
    const Path temporary = to + L".brtmp";
    {
        const File in(from, GENERIC_READ, FILE_SHARE_READ, OPEN_EXISTING);
        if (!in) { *why = Error("open", from); return false; }
        File out(temporary, GENERIC_WRITE, 0, CREATE_ALWAYS);
        if (!out) { *why = Error("open", temporary); return false; }
        const auto part = std::make_unique<char[]>(kChunk);
        bool ok = true;
        for (DWORD got = 1; ok && got;) ok = in.Read(part.get(), kChunk, &got) && (!got || out.Write(part.get(), got));
        ok = ok && FlushFileBuffers(out.handle);
        if (!ok) { *why = Error("write", temporary); out.Close(); DeleteFileW(temporary.c_str()); return false; }
    }
    if (!Same(from, temporary)) { *why = "read-back differs: " + Utf8(temporary); DeleteFileW(temporary.c_str()); return false; }
    if (!SwapIn(temporary, to, why)) return false;
    if (!Same(from, to)) { *why = "read-back differs: " + Utf8(to); return false; }
    return true;
}
bool WriteText(const Path& to, const std::string& text, std::string* why)
{
    const Path temporary = to + L".brtmp";
    {
        File out(temporary, GENERIC_WRITE, 0, CREATE_ALWAYS);
        if (!out) { *why = Error("open", temporary); return false; }
        if (!out.Write(text.data(), DWORD(text.size())) || !FlushFileBuffers(out.handle)) { *why = Error("write", temporary); out.Close(); DeleteFileW(temporary.c_str()); return false; }
    }
    std::string back;
    if (!ReadText(temporary, &back) || back != text) { *why = "read-back differs: " + Utf8(temporary); DeleteFileW(temporary.c_str()); return false; }
    return SwapIn(temporary, to, why);
}

struct Entry { std::wstring name; long long size; };
struct Contents { std::string save_dir, time; std::vector<Entry> files; };
template <class F> void Lines(const std::string& text, F each)   // key=value
{
    for (size_t at = 0; at < text.size();) {
        const size_t end = std::min(text.find_first_of("\r\n", at), text.size());
        const std::string line = text.substr(at, end - at);
        const size_t cut = line.find('=');
        if (cut != std::string::npos && cut > 0) each(line.substr(0, cut), line.substr(cut + 1));
        at = end + 1;
    }
}
bool IsSaveName(const std::string& name)        // ff7rebirth000.sav to 099, common, device: a ticket can't name anything else
{
    if (name == "ff7rebirthcommon.sav" || name == "ff7rebirthdevice.sav") return true;
    return name.size() == 17 && name.compare(0, 11, "ff7rebirth0") == 0 && isdigit(uint8_t(name[11])) && isdigit(uint8_t(name[12])) && name.compare(13, 4, ".sav") == 0;
}
bool ReadTicket(const Path& return_dir, Contents* t, std::string* why)
{
    std::string text;
    if (!ReadText(Join(return_dir, kTicket), &text)) { *why = Error("read", Join(return_dir, kTicket)); return false; }
    bool ok = true;
    Lines(text, [&](const std::string& key, const std::string& value) {
        if (key == "save_dir") t->save_dir = value;
        else if (key == "time") t->time = value;
        else if (key == "file") {
            const size_t cut = value.find(' ');
            const std::string name = value.substr(0, cut);
            if (cut == std::string::npos || !IsSaveName(name)) ok = false;
            else t->files.push_back({Wide(name, CP_UTF8), atoll(value.c_str() + cut + 1)});
        }
    });
    if (!ok || t->save_dir.empty() || t->files.empty() || t->time.empty() || t->time.find_first_not_of("0123456789") != std::string::npos) { *why = "the ticket can't be read"; return false; }
    return true;
}

Marker Parse(const std::string& text)
{
    Marker m;
    m.exists = true;
    Lines(text, [&](const std::string& key, const std::string& value) {
        if (key == "format") m.format = atoi(value.c_str());
        else if (key == "owner") m.owner = value;
        else if (key == "state") m.state = value;
        else if (key == "return_dir") m.return_dir = value;
        else if (key == "save_dir") m.save_dir = value;
        else if (key == "return_slot") m.return_slot = value;
        else if (key == "since") m.since = value;
    });
    if (m.format < 1 || m.state.empty() || m.return_dir.empty()) { m = Marker{}; m.exists = m.unparsed = true; m.state = "pending"; }
    return m;
}
bool WriteMarker(const Path& folder, const Marker& m, std::string* why)
{
    return WriteText(Join(folder, kMarker), "format=" + std::to_string(m.format) + "\nowner=" + m.owner + "\nstate=" + m.state + "\nreturn_dir=" + m.return_dir +
                     "\nsave_dir=" + m.save_dir + "\nreturn_slot=" + m.return_slot + "\nsince=" + m.since + "\n", why);
}
Result Fail(std::string why) { Result r; r.what = std::move(why); return r; }

// Everything but the markers
Result PutBack(const Path& return_dir)
{
    Result r;
    if (!Pending(return_dir)) { r.ok = true; r.what = "nothing_pending"; return r; }
    Contents t;
    std::string why;
    if (!ReadTicket(return_dir, &t, &why)) return Fail(why);
    const Path save_dir = Folder(t.save_dir);
    if (!Exists(save_dir)) return Fail("the save folder is not there: " + Utf8(save_dir));
    // Every backup is checked before the first file is changed.
    for (const Entry& f : t.files) {
        const File file(Join(return_dir, f.name), GENERIC_READ, FILE_SHARE_READ, OPEN_EXISTING);
        if (!file || file.Size() != f.size) return Fail("backup missing or wrong size: " + Utf8(f.name));
    }
    // A ticket left for more than a day (the mod was removed mid-rematch, say): the player may have gone on playing, so what is replaced
    // is kept in the return folder.
    const bool old = _time64(nullptr) - atoll(t.time.c_str()) > kOld;
    const std::wstring time = Wide(t.time, CP_UTF8);
    for (const Entry& f : t.files) {
        const Path from = Join(return_dir, f.name), to = Join(save_dir, f.name);
        if (Same(from, to)) continue;
        const Path kept = Join(return_dir, L"replaced-" + time + L"-" + f.name);
        if (old && Exists(to) && !Exists(kept) && !Copy(to, kept, &why)) return Fail("keep: " + why);
        if (!Copy(from, to, &why)) return Fail(why);
        ++r.restored;
    }
    // A save file that wasn't there before the rematch came from it: moved into the return folder, not deleted.
    for (const std::wstring& name : SaveFiles(save_dir)) {
        if (std::any_of(t.files.begin(), t.files.end(), [&](const Entry& f) { return f.name == name; })) continue;
        const Path from = Join(save_dir, name);
        if (!MoveFileExW(from.c_str(), Join(return_dir, L"created-" + time + L"-" + name).c_str(), MOVEFILE_COPY_ALLOWED | MOVEFILE_WRITE_THROUGH)) return Fail(Error("set aside", from));
        ++r.set_aside;
    }
    // Once more, all of them, before the ticket goes.
    for (const Entry& f : t.files) if (!Same(Join(return_dir, f.name), Join(save_dir, f.name))) return Fail("still differs after restore: " + Utf8(f.name));
    if (!DeleteFileW(Join(return_dir, kTicket).c_str())) return Fail(Error("remove", Join(return_dir, kTicket)));
    for (const Entry& f : t.files) DeleteFileW(Join(return_dir, f.name).c_str());
    DeleteFileW(Join(return_dir, kReadme).c_str());   // it explains the backups, which are gone now
    r.ok = true;
    r.what = "restored";
    r.files = int(t.files.size());
    return r;
}
}  // namespace

bool Load(const Path& path, std::string* data) { return ReadText(path, data); }
bool Save(const Path& path, const std::string& data, std::string* why) { return WriteText(path, data, why); }
std::vector<std::wstring> SaveFiles(const Path& save_dir)
{
    std::vector<std::wstring> names;
    wchar_t name[32];
    for (int n = 0; n < 100; ++n) {
        swprintf_s(name, L"ff7rebirth%03d.sav", n);
        if (Exists(Join(save_dir, name))) names.push_back(name);
    }
    for (const wchar_t* other : {L"ff7rebirthcommon.sav", L"ff7rebirthdevice.sav"}) if (Exists(Join(save_dir, other))) names.push_back(other);
    return names;
}
bool Pending(const Path& return_dir) { return Exists(Join(return_dir, kTicket)); }
Marker ReadMarker(const Path& folder)
{
    std::string text;
    if (!Exists(Join(folder, kMarker))) return {};
    if (!ReadText(Join(folder, kMarker), &text)) text.clear();   // there, but not readable: set
    return Parse(text);
}
std::string State(const std::vector<Path>& folders)
{
    std::string state;
    for (const Path& folder : folders) {
        const Marker m = ReadMarker(folder);
        if (m.exists && state != "pending") state = m.state;
    }
    return state;
}
void Clear(const std::vector<Path>& folders) { for (const Path& folder : folders) DeleteFileW(Join(folder, kMarker).c_str()); }

Result Open(const Path& save_dir, const Path& return_dir, const std::vector<Path>& folders, const std::string& note, int return_slot)
{
    if (Pending(return_dir) || !State(folders).empty()) return Fail("return_pending");
    const std::vector<std::wstring> names = SaveFiles(save_dir);
    if (names.empty()) return Fail("no save files in " + Utf8(save_dir));
    CreateDirectoryW(return_dir.c_str(), nullptr);
    const std::string now = std::to_string(_time64(nullptr));
    std::string text = "state=armed\nsave_dir=" + Utf8(save_dir) + "\nnote=" + note + "\ntime=" + now + "\n", why;
    for (const std::wstring& name : names) {
        const Path to = Join(return_dir, name);
        if (!Copy(Join(save_dir, name), to, &why)) return Fail(why);
        const File file(to, GENERIC_READ, FILE_SHARE_READ, OPEN_EXISTING);
        text += "file=" + Utf8(name) + " " + std::to_string(file.Size()) + "\n";
    }
    if (!WriteText(Join(return_dir, kReadme), kReadmeText, &why)) return Fail(why);
    // The ticket last: from here on, the next start restores.
    if (!WriteText(Join(return_dir, kTicket), text, &why)) return Fail(why);
    Marker m;
    m.format = kMarkerFormat;
    m.owner = "BossRematch";
    m.state = "pending";
    m.return_dir = Utf8(return_dir);
    m.save_dir = Utf8(save_dir);
    m.return_slot = std::to_string(return_slot);
    m.since = now;
    for (const Path& folder : folders)
        if (!WriteMarker(folder, m, &why)) {    // the saves are still untouched: take it all back, or every later rematch would be refused
            DeleteFileW(Join(return_dir, kTicket).c_str());
            Clear(folders);
            return Fail("marker: " + why);
        }
    Result r;
    r.ok = true;
    r.what = "open";
    r.files = int(names.size());
    return r;
}

Result Restore(const Path& return_dir, const std::vector<Path>& folders, bool at_start)
{
    Result r = PutBack(return_dir);
    if (!r.ok || r.what == "nothing_pending") return r;
    if (at_start) { Clear(folders); return r; }
    for (const Path& folder : folders) {
        Marker m = ReadMarker(folder);
        if (!m.exists || m.unparsed) { Clear({folder}); continue; }
        m.state = "restored";
        std::string why;
        if (!WriteMarker(folder, m, &why)) { r.ok = false; r.what = "marker: " + why; }
    }
    return r;
}

Result RecoverAtStart(const Path& folder)
{
    const Path path = Join(folder, kMarker);
    Result r;
    r.ok = true;
    r.what = "nothing_pending";
    if (!Exists(path)) return r;
    const File marker(path, GENERIC_READ | DELETE, 0, OPEN_EXISTING);   // ours alone until we are done
    if (!marker) {
        const DWORD error = GetLastError();
        if (error == ERROR_FILE_NOT_FOUND) return r;
        return Fail(error == ERROR_SHARING_VIOLATION ? "busy" : "the marker can't be opened: error " + std::to_string(error));
    }
    std::string text;
    if (!ReadAll(marker, &text)) return Fail("marker_unreadable");
    const Marker m = Parse(text);
    if (m.unparsed) return Fail("marker_unreadable");
    if (m.format > kMarkerFormat) return Fail("marker_format_" + std::to_string(m.format));
    if (!m.owner.empty() && m.owner != "BossRematch") return Fail("marker_of_" + m.owner);   // only the mod that set it restores
    r = PutBack(Folder(m.return_dir));
    if (!r.ok) return r;
    if (r.what == "nothing_pending") r.what = "cleared_restored";
    FILE_DISPOSITION_INFO gone = {TRUE};
    if (!SetFileInformationByHandle(marker.handle, FileDispositionInfo, &gone, sizeof(gone))) return Fail(Error("remove", path));
    return r;
}
}  // namespace Ticket
