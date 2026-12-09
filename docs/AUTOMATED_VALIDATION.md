# Validación automática con Godot

El workflow `.github/workflows/godot-check.yml` descarga Godot 4.7.2 y en cada push a main/ramas feat y en cada pull request:

1. Comprueba que las traducciones estén completas (`tools/i18n_extract.py --check`) y que `docs/steam/` esté al día (`tools/steam_export.py --check`).
2. Importa el proyecto en modo headless con los warnings como errores y falla si aparece alguno.
3. Inicia el proyecto durante unos frames para detectar errores de arranque.
4. Corre los tests headless (`tests/test_runner.gd`).
5. Simula 10 h de economía (`tools/simulate_economy.gd --check`) y falla si no se cumplen los objetivos de `economy.simulation_targets`: primer Renacer entre 45 y 60 min, esperas entre compras acotadas y ningún multiplicador por encima del 60%. El CSV queda como artifact.

Con un tag `v*`, o a mano desde Actions con «Exportar builds», un segundo job descarga las plantillas de exportación y genera los builds de Windows y Linux como artifacts.

## Correrlo en tu PC

```
godot --headless --editor --path . --quit
godot --headless --path . --quit-after 10
godot --headless --path . -s res://tests/test_runner.gd
godot --headless --path . -s res://tools/simulate_economy.gd -- --hours=10 --check
python tools/i18n_extract.py --check
python tools/steam_export.py --check
```

El último comando termina con `TESTS: N comprobaciones OK.` (código de salida 0) o lista cada fallo (código 1).

### Validación estricta (warnings como errores)

Godot 4.7 no imprime los warnings de GDScript al correr headless. Para verlos, copiá `tools/strict_warnings.cfg` como `override.cfg` en la raíz (está en `.gitignore`), corré los comandos y después borrá `override.cfg`. Cualquier warning aparece como `SCRIPT ERROR ... (Warning treated as error.)`.

## Qué cubren los tests

- Que los JSON de `data/` se carguen y tengan valores coherentes.
- Precio exponencial, compra ×1 / ×10 / Máx y nivel máximo.
- Stats derivados de las mejoras (multiplicador de reciclaje según data/upgrades).
- Formato de números grandes (`1.23K`, `4.56M`, notación científica).
- Guardado y carga JSON (dinero, mejoras, bolsa, logros, residuos recogidos).
- Migración del guardado viejo `trush_save.cfg`.
- Que los logros y especies no se repitan al recargar.
- InputMap sin eventos duplicados.
- Que la escena principal coloque los residuos en las mismas posiciones al recargar.
- Biomas, zonas, talentos, Renacer, misiones, fotos, opciones, audio y menús.
- Capa Platform sin Steam: logros con `steam_api_name` válido y único, Rich Presence y Steam Cloud simulada (la copia más nueva gana, la vieja o dañada se ignora, queda respaldo local).
- Pantalla de carga, versión del proyecto y presets de exportación.

Los tests usan `user://test_trush_save.*`; nunca tocan tu partida real.

La validación automática no sustituye probar controles, interfaz, iluminación ni rendimiento visual en una computadora.
