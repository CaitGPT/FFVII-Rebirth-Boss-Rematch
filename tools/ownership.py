"""Classify story flags and resident work rows as player- or story-owned, from data/ownership.json.

    python tools/ownership.py report            # counts per rule, and the unmatched families that fell to the default
    python tools/ownership.py flag <name>       # which rule decides one flag

Used by tools/graft.py. Reads StoryFlag.csv and ResidentWork.csv (Epic 1.005 export).
"""
from __future__ import annotations

import collections
import json
import re
import sys
from functools import lru_cache
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import savefile as sf  # noqa: E402

RULES = Path(__file__).resolve().parents[1] / "data" / "ownership.json"


@lru_cache(maxsize=None)
def rules() -> dict:
    return json.loads(RULES.read_text(encoding="utf-8"))


def owner(kind: str, name: str) -> tuple[str, str]:
    """('player' | 'story', reason) for a flag ('flags') or resident work row ('resident_work')."""
    table = rules()[kind]
    for pattern, reason in table.get("story_first", []):
        if re.search(pattern, name):
            return "story", reason
    for pattern, reason in table["player"]:
        if re.search(pattern, name):
            return "player", reason
    return table["default"], "default"


@lru_cache(maxsize=None)
def flag_owners() -> dict[int, str]:
    return {index: owner("flags", name)[0] for index, name in sf.flag_names().items()}


@lru_cache(maxsize=None)
def work_owners() -> dict[int, str]:
    return {index: owner("resident_work", name)[0] for index, name in sf.work_names().items()}


def report() -> dict:
    out = {}
    for kind, names in (("flags", sf.flag_names()), ("resident_work", sf.work_names())):
        by_reason = collections.Counter(owner(kind, n)[1] for n in names.values())
        defaults = collections.Counter(re.sub(r"\d+", "#", "_".join(n.split("_")[:2]))
                                       for n in names.values() if owner(kind, n)[1] == "default")
        out[kind] = {"total": len(names), "player": sum(v for k, v in by_reason.items() if k != "default"),
                     "by_rule": dict(by_reason.most_common()),
                     "default_families_top": dict(defaults.most_common(40))}
    return out


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    if len(sys.argv) > 2 and sys.argv[1] == "flag":
        print(owner("flags", sys.argv[2]))
    else:
        print(json.dumps(report(), indent=1, ensure_ascii=False))
