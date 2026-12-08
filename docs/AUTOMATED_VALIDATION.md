# Validación automática con Godot

El workflow `.github/workflows/godot-check.yml` descarga Godot 4.7 y hace tres comprobaciones en cada push a main/ramas feat y en cada pull request:

1. Importa el proyecto en modo headless y analiza los scripts.
2. Inicia el proyecto durante unos frames para detectar errores de arranque.
3. Corre los tests headless (`tests/test_runner.gd`) con los warnings de GDScript tratados como errores.

## Correrlo en tu PC

```
godot --headless --editor --path . --quit
godot --headless --path . --quit-after 10
godot --headless --path . -s res://tests/test_runner.gd
```

El último comando termina con `TESTS: N comprobaciones OK.` (código de salida 0) o lista cada fallo (código 1).

### Validación estricta (warnings como errores)

Godot 4.7 no imprime los warnings de GDScript al correr headless. Para verlos, copiá `tools/strict_warnings.cfg` como `override.cfg` en la raíz (está en `.gitignore`), corré los comandos y después borrá `override.cfg`. Cualquier warning aparece como `SCRIPT ERROR ... (Warning treated as error.)`.

## Qué cubren los tests

- Que los JSON de `data/` se carguen y tengan valores coherentes.
- Precio exponencial, compra ×1 / ×10 / Máx y nivel máximo.
- Stats derivados de las mejoras (multiplicador de reciclaje ×1.25 por nivel).
- Formato de números grandes (`1.23K`, `4.56M`, notación científica).
- Guardado y carga JSON (dinero, mejoras, bolsa, logros, residuos recogidos).
- Migración del guardado viejo `trush_save.cfg`.
- Que los logros y especies no se repitan al recargar.
- InputMap sin eventos duplicados.
- Que la escena principal coloque los residuos en las mismas posiciones al recargar.

Los tests usan `user://test_trush_save.*`; nunca tocan tu partida real.

La validación automática no sustituye probar controles, interfaz, iluminación ni rendimiento visual en una computadora.
