"""Genera los archivos para cargar en Steamworks a partir de data/.

Uso:
    python tools/steam_export.py          # escribe docs/steam/*
    python tools/steam_export.py --check  # falla si docs/steam/ no está al día

Salidas:
    docs/steam/achievements.csv   logros (API name, nombre y descripción en es/en)
    docs/steam/rich_presence.vdf  frases de Rich Presence (english, spanish, latam)

Los textos en inglés salen de i18n/translations.csv.
"""

import csv
import io
import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "docs", "steam")


def _load(path):
    with open(os.path.join(ROOT, path.replace("res://", "")), encoding="utf-8") as handle:
        return json.load(handle)


def _english():
    with open(os.path.join(ROOT, "i18n", "translations.csv"), encoding="utf-8") as handle:
        return {row["keys"]: row["en"] for row in csv.DictReader(handle)}


def achievements_csv(english):
    output = io.StringIO()
    writer = csv.writer(output, lineterminator="\n")
    writer.writerow(["api_name", "name_es", "description_es", "name_en", "description_en", "hidden"])
    for item in _load("data/achievements/achievements.json")["achievements"]:
        name = item.get("name", "")
        description = item.get("description", "")
        writer.writerow([
            item["steam_api_name"], name, description,
            english.get(name, ""), english.get(description, ""),
            "1" if item.get("hidden", False) else "0",
        ])
    return output.getvalue()


def rich_presence_vdf(english):
    biomes = {}
    for entry in _load("data/biomes/biomes.json")["biomes"]:
        biomes[entry["id"]] = _load(entry["file"]).get("display_name", entry["id"])
    languages = [
        ("english", "In the menu", "Restoring {#Biome_%biome%} · %percent% % restored", True),
        ("spanish", "En el menú", "Restaurando {#Biome_%biome%} · %percent% % restaurado", False),
        ("latam", "En el menú", "Restaurando {#Biome_%biome%} · %percent% % restaurado", False),
    ]
    lines = [
        "// Rich Presence de TRush: subir en Steamworks > Comunidad > Rich Presence.",
        "// Generado por tools/steam_export.py. Claves que envía el juego: steam_display, biome, percent y status.",
        '"lang"',
        "{",
    ]
    for language, menu, playing, use_english in languages:
        lines += ['\t"%s"' % language, "\t{", '\t\t"tokens"', "\t\t{"]
        lines.append('\t\t\t"#Status_Menu"\t"%s"' % menu)
        lines.append('\t\t\t"#Status_Playing"\t"%s"' % playing)
        for biome_id, name in biomes.items():
            text = english.get(name, name) if use_english else name
            lines.append('\t\t\t"#Biome_%s"\t"%s"' % (biome_id, text))
        lines += ["\t\t}", "\t}"]
    lines.append("}")
    return "\n".join(lines) + "\n"


def main():
    english = _english()
    outputs = {
        "achievements.csv": achievements_csv(english),
        "rich_presence.vdf": rich_presence_vdf(english),
    }
    check = "--check" in sys.argv
    stale = []
    os.makedirs(OUT_DIR, exist_ok=True)
    for name, content in outputs.items():
        path = os.path.join(OUT_DIR, name)
        current = None
        if os.path.exists(path):
            with open(path, encoding="utf-8") as handle:
                current = handle.read()
        if current == content:
            continue
        if check:
            stale.append(name)
        else:
            with open(path, "w", encoding="utf-8", newline="\n") as handle:
                handle.write(content)
            print("escrito docs/steam/%s" % name)
    if stale:
        print("docs/steam desactualizado: %s (correr python tools/steam_export.py)" % ", ".join(stale))
        sys.exit(1)
    if check:
        print("docs/steam al día.")


if __name__ == "__main__":
    main()
