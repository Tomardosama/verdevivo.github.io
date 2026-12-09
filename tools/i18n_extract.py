"""Extrae los textos traducibles de TRush y actualiza i18n/translations.csv.

Uso (desde la raíz del proyecto):
    python tools/i18n_extract.py           # agrega claves nuevas, conserva traducciones
    python tools/i18n_extract.py --check   # falla si hay claves sin traducir

La clave de cada fila es el texto en español tal como aparece en el código
(tr("...")) o en los JSON de data/. Godot importa el CSV y genera los
.translation automáticamente.
"""

import csv
import glob
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CSV_PATH = os.path.join(ROOT, "i18n", "translations.csv")
LOCALES = ["es", "en"]

# Campos de los JSON que se muestran al jugador envueltos en tr().
JSON_KEYS = {
    "name", "short_name", "display_name", "description", "text", "title",
    "unlock_message", "bonus_text", "habitat", "role", "suffix", "label",
    "lines", "mechanic", "mechanic_text", "hint", "purchase_message", "effect_text",
    "crosshair_styles",
}
# Carpetas de data/ que no contienen texto visible.
JSON_SKIP = {"art", "audio", "platform"}
# Archivos de esas carpetas que sí tienen texto visible (nombres de los aspectos de la aspiradora).
JSON_INCLUDE = {"vacuum_looks.json"}

TR_LITERAL = re.compile(r'\btr\(\s*"((?:[^"\\]|\\.)*)"')


def _unescape(text):
    return text.replace('\\"', '"').replace("\\n", "\n").replace("\\\\", "\\")


def script_strings():
    found = []
    for path in sorted(glob.glob(os.path.join(ROOT, "scripts", "**", "*.gd"), recursive=True)):
        with open(path, encoding="utf-8") as handle:
            for match in TR_LITERAL.finditer(handle.read()):
                found.append(_unescape(match.group(1)))
    return found


def _walk(value, found, key=None):
    if isinstance(value, dict):
        for child_key, child in value.items():
            _walk(child, found, child_key)
    elif isinstance(value, list):
        for child in value:
            _walk(child, found, key)
    elif isinstance(value, str) and key in JSON_KEYS and value.strip():
        found.append(value)


def data_strings():
    found = []
    for path in sorted(glob.glob(os.path.join(ROOT, "data", "**", "*.json"), recursive=True)):
        folder = os.path.basename(os.path.dirname(path))
        if folder in JSON_SKIP and os.path.basename(path) not in JSON_INCLUDE:
            continue
        with open(path, encoding="utf-8") as handle:
            _walk(json.load(handle), found)
    return found


def load_existing():
    rows = {}
    if os.path.exists(CSV_PATH):
        with open(CSV_PATH, encoding="utf-8", newline="") as handle:
            for row in csv.DictReader(handle):
                rows[row["keys"]] = row
    return rows


def main():
    keys = []
    for text in script_strings() + data_strings():
        if text not in keys:
            keys.append(text)
    existing = load_existing()
    missing = [key for key in keys if not existing.get(key, {}).get("en")]
    if "--check" in sys.argv:
        for key in missing:
            print("Sin traducir:", key)
        sys.exit(1 if missing else 0)
    os.makedirs(os.path.dirname(CSV_PATH), exist_ok=True)
    with open(CSV_PATH, "w", encoding="utf-8", newline="") as handle:
        writer = csv.writer(handle, lineterminator="\n")
        writer.writerow(["keys"] + LOCALES)
        for key in keys:
            row = existing.get(key, {})
            writer.writerow([key, key, row.get("en", "")])
    print("%d claves, %d sin traducir al inglés." % (len(keys), len(missing)))


if __name__ == "__main__":
    main()
