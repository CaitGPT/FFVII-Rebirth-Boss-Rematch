#include "graft.h"
#include <algorithm>
#include <cstdint>
#include <cstring>
#include <vector>

namespace Graft {
namespace {
struct Reader {                                 // never reads past the pack's end; `ok` says whether it wanted to
    const std::string& data;
    size_t at = 0;
    bool ok = true;
    const char* Bytes(size_t n)
    {
        if (!ok || n > data.size() - at) { ok = false; return nullptr; }
        at += n;
        return data.data() + at - n;
    }
    uint32_t U32() { uint32_t v = 0; if (const char* p = Bytes(4)) memcpy(&v, p, 4); return v; }
    uint32_t Count() { const uint32_t n = U32(); if (n > data.size() / 4) ok = false; return ok ? n : 0; }
};
struct Region { size_t from, to; };
struct Chunk { size_t at, size; const char* bytes; };
struct Run { size_t at, size; const char* mask; std::vector<const char*> values; };   // no mask: whole bytes
}  // namespace

bool Build(std::string* save, const std::string& pack, std::string* why)
{
    const auto no = [&](const char* text) { *why = text; return false; };
    if (pack.compare(0, 4, "BRGP") != 0) return no("not a checkpoint pack");
    Reader r{pack, 4};
    if (r.U32() != 1) return no("a checkpoint pack of another version");
    const size_t save_size = r.U32(), length = r.U32();
    std::vector<size_t> copies(r.Count());      // where the story block lies; the first is the main one
    for (size_t& at : copies) at = r.U32();
    std::vector<Region> sections(r.Count());    // the checkpoint's whole: zeros, but for the chunks
    for (Region& s : sections) { s.from = r.U32(); s.to = r.U32(); }
    std::vector<Chunk> chunks(r.Count());
    for (Chunk& c : chunks) { c.at = r.U32(); c.size = r.U32(); c.bytes = r.Bytes(c.size); }
    std::vector<Run> runs(r.Count());           // the checkpoint's bytes in the story block
    for (Run& u : runs) {
        u.at = r.U32();
        u.size = r.U32();
        const char* whole = r.Bytes(1);
        u.mask = whole && !*whole ? r.Bytes(u.size) : nullptr;
        for (size_t c = 0; r.ok && c < copies.size(); ++c) u.values.push_back(r.Bytes(u.size));
    }
    if (!r.ok || r.at != pack.size() || copies.empty()) return no("the checkpoint pack is damaged");
    if (save->size() != save_size) { *why = "the save is " + std::to_string(save->size()) + " bytes, the checkpoint's " + std::to_string(save_size); return false; }

    std::vector<Region> all = sections;
    for (const size_t at : copies) all.push_back({at, at + length});
    std::sort(all.begin(), all.end(), [](const Region& a, const Region& b) { return a.from < b.from; });
    for (size_t i = 0; i < all.size(); ++i)
        if (all[i].from > all[i].to || all[i].to > save_size || (i && all[i].from < all[i - 1].to)) return no("the checkpoint pack's parts don't fit");
    for (const Run& u : runs) if (u.at + u.size > length) return no("the checkpoint pack's parts don't fit");
    for (const Chunk& c : chunks)
        if (std::none_of(sections.begin(), sections.end(), [&](const Region& s) { return c.at >= s.from && c.at + c.size <= s.to; })) return no("the checkpoint pack's parts don't fit");

    const std::string own = save->substr(copies[0], length);
    for (size_t c = 0; c < copies.size(); ++c) {
        char* block = save->data() + copies[c];
        memcpy(block, own.data(), length);
        for (const Run& u : runs)
            for (size_t i = 0; i < u.size; ++i) {
                const char mask = u.mask ? u.mask[i] : '\xFF';
                block[u.at + i] = char((block[u.at + i] & ~mask) | (u.values[c][i] & mask));
            }
    }
    for (const Region& s : sections) memset(save->data() + s.from, 0, s.to - s.from);
    for (const Chunk& c : chunks) memcpy(save->data() + c.at, c.bytes, c.size);
    return true;
}
long long Time(const std::string& save)
{
    long long t = -1;
    if (save.size() >= kTimeAt + 8) memcpy(&t, save.data() + kTimeAt, 8);
    return t;
}
void SetTime(std::string* save, long long ticks) { if (save->size() >= kTimeAt + 8) memcpy(save->data() + kTimeAt, &ticks, 8); }
}  // namespace Graft
