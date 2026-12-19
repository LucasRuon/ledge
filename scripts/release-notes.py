#!/usr/bin/env python3
"""Print the GitHub release notes for a version.

Usage: scripts/release-notes.py <version> <sha256>
Reads docs/releases/<version>.md: the English "What's new" list, a line "<!-- pt-BR -->",
then the Portuguese list. Adds the download links, install steps and checksum around them.
"""
import pathlib, re, sys

root = pathlib.Path(__file__).resolve().parent.parent
version, sha = sys.argv[1], sys.argv[2]
if not re.fullmatch(r"[0-9]+(\.[0-9]+)*", version) or not re.fullmatch(r"[0-9a-f]+", sha):
    sys.exit("usage: release-notes.py <version> <sha256>")
source = root / "docs" / "releases" / f"{version}.md"
parts = source.read_text(encoding="utf-8").split("<!-- pt-BR -->")
if len(parts) != 2 or not parts[0].strip() or not parts[1].strip():
    sys.exit(f"{source}: write the English notes, a line <!-- pt-BR -->, then the Portuguese notes.")
english, portuguese = (p.strip() for p in parts)
url = f"https://github.com/LucasRuon/ledge/releases/download/v{version}/Ledge-{version}.dmg"

print(f"""**[Download Ledge-{version}.dmg]({url})** · macOS 26 or later, Apple Silicon

### What's new
{english}

### Install or update
Open the .dmg and drag Ledge to Applications (replace the old copy). This preview is not notarized: the first time, macOS blocks it; open **System Settings › Privacy & Security** and click **Open Anyway**.

SHA-256: `{sha}`

---

### Português
**[Baixar Ledge-{version}.dmg]({url})** · macOS 26 ou mais recente, Apple Silicon

{portuguese}

**Instalar ou atualizar:** abra o .dmg e arraste o Ledge para Aplicativos (substitua a cópia antiga). Esta prévia não é notarizada: na primeira vez o macOS bloqueia; abra **Ajustes do Sistema › Privacidade e Segurança** e clique em **Abrir Mesmo Assim**.""")
