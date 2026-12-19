#!/usr/bin/env python3
"""Sync Resources/{en,pt-BR}.lproj/Localizable.strings with the keys used in Sources.

Usage: scripts/l10n.py [new-translations.json]
English values equal their keys. Portuguese values come from the existing file plus the
optional JSON {"English key": "Tradução"}. Exits 1 if any key lacks a Portuguese value.
"""
import json, re, sys, pathlib

root = pathlib.Path(__file__).resolve().parent.parent
src = "\n".join(p.read_text() for p in (root / "Sources").rglob("*.swift"))
keys = set(re.findall(r'String\(localized: "((?:[^"\\]|\\.)*)"', src))
keys |= set(re.findall(r'\bText\("((?:[^"\\]|\\.)*)"\)', src))
# Shortcuts actions: every literal in LedgeIntents.swift is shown to people; "\(\.$files)" is "${files}".
intents = (root / "Sources/Ledge/App/LedgeIntents.swift").read_text()
intents = "\n".join(l for l in intents.splitlines() if not l.lstrip().startswith("//"))
keys |= {re.sub(r'\\\(\\\.\$(\w+)\)', r'${\1}', k) for k in re.findall(r'"((?:[^"\\]|\\.)*)"', intents)}
shortcuts = (root / "Sources/Ledge/App/LedgeShortcuts.swift").read_text()
keys |= set(re.findall(r'shortTitle: "((?:[^"\\]|\\.)*)"', shortcuts))

entry = re.compile(r'^"((?:[^"\\]|\\.)*)" = "((?:[^"\\]|\\.)*)";$', re.M)
pt_file = root / "Resources/pt-BR.lproj/Localizable.strings"
pt = dict(entry.findall(pt_file.read_text())) if pt_file.exists() else {}
if len(sys.argv) > 1:
    pt.update({k.replace('"', '\\"'): v.replace('"', '\\"') for k, v in json.loads(pathlib.Path(sys.argv[1]).read_text()).items()})

missing = sorted(k for k in keys if k not in pt)
ordered = sorted(keys, key=str.lower)
(root / "Resources/en.lproj/Localizable.strings").write_text("".join(f'"{k}" = "{k}";\n' for k in ordered))
pt_file.write_text("".join(f'"{k}" = "{pt[k]}";\n' for k in ordered if k in pt))
if missing:
    print("Missing Portuguese:", *missing, sep="\n  ")
    sys.exit(1)
print(f"{len(ordered)} keys in sync")
