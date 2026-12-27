#!/usr/bin/env python3
"""Gate against silently discarded errors (AGENTS.md §8.1).

Hard failures (no baseline):
  * bare `pcall(` statements whose result is discarded
  * `pcall( ... .Audit` / `pcall( ... Notify ...)` wrappers: Audit and the
    inventory notify functions report their own failures, so wrapping them
    in pcall only loses the error
  * fallbacks on schema-guaranteed config: `Config.Get("...") or ...` and
    `Config.Get("...") == true` (Config.Get already falls back to defaults)
  * generic `internal_error` messages outside the network/util boundary
  * `Diagnostics.Report(..., tostring(err))`: use Capture + ReportCaptured

Ratchet (tools/noisy_baseline.json, per-file counts may only decrease):
  * `or {}` occurrences
  * `== true` occurrences

Run:  python3 tools/check_noisy_failures.py [--write-baseline]
"""

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCAN_ROOT = ROOT / "gamemodes" / "liferp"
BASELINE_PATH = ROOT / "tools" / "noisy_baseline.json"

GENERIC_OK_FILES = {
    "gamemodes/liferp/gamemode/shared/core/network.lua",
    "gamemodes/liferp/gamemode/shared/base/util.lua",
}

BARE_PCALL = re.compile(r"(?:^|\bthen\s+)pcall\(")
AUDIT_PCALL = re.compile(r"pcall\(\s*[\w\.]*Audit\s*,")
NOTIFY_PCALL = re.compile(r"pcall\(\s*[\w\.]*Notify\w*\s*,")
CONFIG_FALLBACK = re.compile(r'(?:LifeRP\.)?Config\.Get\("[^"]+"\)\)?\s+(?:or\b|==\s*true\b)')
GENERIC_ERROR = re.compile(r'U\.Err\("internal_error",\s*"The [^"]*action failed')
GENERIC_REPORT = re.compile(r'Diagnostics\.Report\([^)]*tostring\((?:err|errorValue|result|state|opErr)\)')
OR_EMPTY = re.compile(r"\bor \{\}")
EQ_TRUE = re.compile(r"== true")


def iter_lua_files():
    return sorted(SCAN_ROOT.rglob("*.lua"))


def rel(path):
    return path.relative_to(ROOT).as_posix()


def collect_counts():
    counts = {}
    for f in iter_lua_files():
        text = f.read_text(errors="ignore")
        counts[rel(f)] = {
            "or_empty": len(OR_EMPTY.findall(text)),
            "eq_true": len(EQ_TRUE.findall(text)),
        }
    return counts


def main():
    if "--write-baseline" in sys.argv:
        BASELINE_PATH.write_text(json.dumps(collect_counts(), indent=1, sort_keys=True) + "\n")
        print(f"wrote {BASELINE_PATH}")
        return 0

    errors = []
    for f in iter_lua_files():
        name = rel(f)
        lines = f.read_text(errors="ignore").splitlines()
        for lineno, line in enumerate(lines, 1):
            stripped = line.strip()
            if BARE_PCALL.search(line) and not stripped.startswith("--"):
                errors.append(f"error[bare_pcall] {name}:{lineno}: discarded pcall result: {stripped[:120]}")
            if AUDIT_PCALL.search(line):
                errors.append(f"error[audit_pcall] {name}:{lineno}: Audit reports its own failures; call it directly: {stripped[:120]}")
            if NOTIFY_PCALL.search(line):
                errors.append(f"error[notify_pcall] {name}:{lineno}: inventory notify reports its own failures; call it directly: {stripped[:120]}")
            # Entity/weapon files may execute before the Config facade exists;
            # an explicit `LifeRP and LifeRP.Config and ...` guard is a load-order border.
            if CONFIG_FALLBACK.search(line) and "LifeRP and LifeRP.Config and" not in line:
                errors.append(f"error[config_fallback] {name}:{lineno}: Config.Get already falls back to schema defaults: {stripped[:120]}")
            # A generic client-facing message is allowed only when the same
            # block already emitted a captured diagnostic with traceback.
            nearby = "\n".join(lines[max(0, lineno - 15):lineno])
            if GENERIC_ERROR.search(line) and name not in GENERIC_OK_FILES and "ReportCaptured" not in nearby:
                errors.append(f"error[generic_internal_error] {name}:{lineno}: name the operation instead of a generic failure: {stripped[:120]}")
            if GENERIC_REPORT.search(line):
                errors.append(f"error[generic_report] {name}:{lineno}: use Diagnostics.Capture + ReportCaptured so the traceback survives: {stripped[:120]}")

    if BASELINE_PATH.exists():
        baseline = json.loads(BASELINE_PATH.read_text())
        current = collect_counts()
        for name, counts in current.items():
            base = baseline.get(name, {"or_empty": 0, "eq_true": 0})
            for metric in ("or_empty", "eq_true"):
                if counts[metric] > base[metric]:
                    errors.append(
                        f"error[ratchet] {name}: {metric} grew {base[metric]} -> {counts[metric]}; "
                        "remove fallbacks on guaranteed data or emit a diagnostic instead"
                    )

    if errors:
        for err in errors:
            print(err)
        print(f"[check_noisy_failures] {len(errors)} error(s)")
        return 1
    print("[check_noisy_failures] ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
