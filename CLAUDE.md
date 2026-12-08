# TRush – instrucciones para Claude Code

## Proyecto
Juego incremental 3D en primera persona de restauración ecológica (fauna nativa de Uruguay/Sudamérica). Godot 4.7, GDScript, renderer GL Compatibility, física Jolt. Objetivo: publicar en Steam.

## Comandos
- Validar import: `godot --headless --editor --path . --quit`
- Smoke test de arranque: `godot --headless --path . --quit-after 10`
- Ejecutar: abrir `project.godot` en Godot 4.7 y F5.
- Corre ambos comandos de validación antes de dar una tarea por terminada.

## Estructura
- `scenes/` escenas, `scripts/` código (`ui/`, `environment/`), `data/` JSON de balance y contenido, `docs/` documentación.
- Escena principal: `scenes/main/main.tscn`. Guardado en `user://`.

## Reglas
- Balance y contenido (precios, mejoras, especies, biomas, logros) van en `data/`, nunca hardcodeados.
- Tipado estático en GDScript (`var x: int`, `:=`), `class_name` en scripts reutilizables, señales para comunicar sistemas.
- Cambios al formato de guardado: subir `save_version` y escribir migración.
- Texto visible al jugador en español y envuelto en `tr()`.
- No añadir assets binarios inventados; listar lo necesario en `docs/ASSETS_NEEDED.md`.
- Commits pequeños en español en ramas `feat/...`; nunca push a `main` sin que el usuario lo pida.
- Al terminar una tarea: qué cambió, cómo probarlo en el juego y qué queda pendiente.
