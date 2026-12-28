// The files of a rematch: finds the player's saves, backs them all up (return_ticket.h) and puts the rematch's save in the autosave slot.
// Files only, no game; the backup reads and writes about 2.5 GB, so it belongs on a thread of its own.
#pragma once
#include "return_ticket.h"

namespace RematchFiles {
using Ticket::Path;

struct Request {
    Path documents;                             // the game's own idea of Documents; it can be moved
    std::string store;                          // "EOS" or "Steam" when the game's folder tells, else ""
    Path pack;                                  // checkpoints\<id>.bin
    std::vector<Path> markers;
    std::string note;
};
struct Rematch {
    bool ok = false;
    std::string why;
    Path save_dir, return_dir;
    std::wstring player;                        // the player's newest save: the rematch's is made from it, and the return loads it
    int slot = -1, files = 0;
    long long graft_time = -1;
};

// The folder with the player's saves: Documents\My Games\FINAL FANTASY VII REBIRTH\<store>\<account>. With several, of this copy's
// store, the one the game wrote to last.
Path FindSaves(const Path& documents, const std::string& store, std::string* why);
// Nothing of the player's is changed until every file is backed up and checked. After a failure everything is as it was.
Rematch Prepare(const Request& request);
// Before the rematch's save is loaded (again): when the game has saved over it since, it is made anew from the backup, stamped newest.
bool Renew(Rematch* rematch, const Path& pack, std::string* what);

}  // namespace RematchFiles
