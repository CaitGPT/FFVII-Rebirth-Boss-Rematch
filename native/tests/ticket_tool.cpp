// The files side from the command line, for ticket_test.py and files_test.py.
#include "../src/rematch_files.h"
#include "../src/return_ticket.h"
#include <windows.h>
#include <cstdio>
int wmain(int n, wchar_t** a)
{
    Ticket::Result r;
    const std::wstring what = n > 1 ? a[1] : L"";
    const auto folders = [&](int from) { return std::vector<std::wstring>(a + from, a + n); };
    if (what == L"prepare" && n > 6) {          // documents, store, pack, "again" (the game saves over it) or "once", marker folders
        const std::wstring store = a[3];
        RematchFiles::Rematch m = RematchFiles::Prepare({a[2], store == L"EOS" ? "EOS" : store == L"Steam" ? "Steam" : "", a[4], folders(6), "test"});
        std::string again;
        if (m.ok && !wcscmp(a[5], L"again")) {
            RematchFiles::Renew(&m, a[4], &again);
            std::string save, why;
            Ticket::Load(m.save_dir + L"\\ff7rebirth000.sav", &save);
            save.assign(save.size(), 'z');
            Ticket::Save(m.save_dir + L"\\ff7rebirth000.sav", save, &why);
            m.ok = RematchFiles::Renew(&m, a[4], &why);
            again += "," + why;
        }
        printf("%d|%s|%ls|%d|%d|%s\n", m.ok, m.why.c_str(), m.player.c_str(), m.slot, m.files, again.c_str());
        return 0;
    }
    if (what == L"open" && n > 3) r = Ticket::Open(a[2], a[3], folders(4), "test", 13);
    else if (what == L"restore" && n > 3) r = Ticket::Restore(a[2], folders(3), false);
    else if (what == L"recover" && n > 2) r = Ticket::RecoverAtStart(a[2]);
    else if (what == L"state") { r.ok = true; r.what = Ticket::State(folders(2)); }
    else return 2;
    printf("%d|%s|%d|%d|%d\n", r.ok, r.what.c_str(), r.restored, r.set_aside, r.files);
    return 0;
}
