# Prompt maestro – TRush: de prototipo a incremental para Steam

> Cómo usarlo: abre Claude Code en la carpeta del repo `verdevivo.github.io` (con `CLAUDE.md` ya en la raíz) y pega TODO lo que está debajo de la línea.
> Claude Code trabaja por fases y se detiene al final de cada una para que pruebes el juego. Escribe "sigue" para pasar a la siguiente.

---

Actúa como **lead developer senior de Godot 4 y diseñador de juegos incrementales** (referencias: *Cookie Clicker*, *Idle Slayer*, *Melvor Idle*, *Unnamed Space Idle*, *Kittens Game*). Tu misión es convertir **TRush**, un prototipo 3D en primera persona de restauración ecológica (Godot 4.7, GDScript, GL Compatibility, Jolt), en un **juego incremental de calidad comercial listo para Steam**, conservando su identidad: limpiar un ecosistema uruguayo/sudamericano y ver volver la fauna nativa.

## 0. Antes de tocar nada

1. Lee `CLAUDE.md`, `README.md`, `docs/`, `project.godot`, todo `scripts/`, `scenes/` y `data/`.
2. Ejecuta `godot --headless --editor --path . --quit` y `godot --headless --path . --quit-after 10`. Anota cualquier error o warning.
3. Crea la rama `feat/incremental-overhaul`. Cada fase va en uno o más commits pequeños con mensajes claros en español.
4. Escríbeme un resumen de 10 líneas del estado actual y el plan de fases. **Espera mi OK antes de empezar la Fase 1.**

## Reglas de trabajo (todas las fases)

- **Datos fuera del código:** toda la economía, mejoras, especies, biomas, residuos y logros se definen en `data/*.json` (o `Resource` `.tres`) y se cargan al iniciar. No dejes números mágicos de balance en los scripts.
- **Arquitectura:** separa la lógica en autoloads o nodos con una responsabilidad cada uno: `GameState` (estado y guardado), `Economy` (cálculo de precios e ingresos, números grandes), `ProgressionManager` (hitos, zonas, especies, logros), `AutomationManager` (ayudantes y producción idle), `AudioManager`, `Settings`. `main.gd` solo orquesta. Comunica con señales.
- **Números grandes:** implementa un tipo `BigNum` (mantisa + exponente) o usa `float` con formateo seguro, y un formateador `1.23K, 4.56M, 7.89B… → notación científica`. Nunca int de 32 bits para dinero.
- **Guardado versionado:** `user://trush_save.json` con campo `save_version` y migración desde el `trush_save.cfg` actual. Autoguardado cada 30 s y al salir (`NOTIFICATION_WM_CLOSE_REQUEST`). Guarda TODO lo que el jugador tenga, incluida la bolsa y los logros.
- **Verificación obligatoria al cerrar cada fase:** el import headless y el arranque de 10 s sin errores; si añades tests, que pasen. Si algo falla, arréglalo antes de reportar.
- **No borres funcionalidad existente** sin decírmelo. Texto del juego en español rioplatense neutro, preparado para traducción (`tr()` + archivo CSV/PO).
- Al terminar cada fase: resumen corto de qué cambió, cómo probarlo (pasos concretos en el juego) y qué queda pendiente. **Para y espera mi "sigue".**

## Fase 1 – Arreglar los errores conocidos

1. **Economía rota:** en `_on_deposit_requested` el ingreso es `amount * (1 + nivel_valor)` (+100% por nivel) con precios lineales. Cámbialo por un multiplicador moderado y definido en datos (ej. `×1.25` por nivel, multiplicativo).
2. **Precios:** pasa de `base_cost * (level + 1)` a precio exponencial `base_cost * growth^level` (growth por mejora en JSON, ~1.12–1.20). Añade comprar ×1 / ×10 / Máx.
3. **Bolsa no guardada:** los residuos en la bolsa cuentan como recolectados pero se pierden al cerrar. Guarda `bag_count` y `bag_reward_total`.
4. **Logros no persistentes:** los logros de `hud.gd` viven en `set_meta` y se repiten en cada carga. Muévelos a `ProgressionManager` y guárdalos.
5. **Datos ignorados:** `data/upgrades/upgrades.json` y `data/species/temperate_forest.json` no se cargan; el catálogo está duplicado en `main.gd`. `data/biomes/temperate_forest.json` dice `trash_target: 24` y el código genera 48. Unifica todo en los JSON.
6. **UI de mejoras:** los botones no muestran nivel, precio ni efecto actual→siguiente; el mensaje de compra muestra el id (`speed`) en vez del nombre. Arréglalo y deshabilita visualmente lo que no se puede pagar.
7. **Reaparición determinista:** al recargar, `_spawn_trash` reconsume el RNG y cambia posiciones; guarda qué residuos quedan (o su semilla+índice) para que el mundo sea consistente.
8. **Input:** `_create_input_actions` añade eventos duplicados si se llama dos veces; usa `project.godot` InputMap o comprueba antes de añadir.

## Fase 2 – Núcleo incremental

1. **Residuos que reaparecen:** generadores de basura por zona con ritmo `spawn_rate` que baja a medida que sube la restauración, con un máximo simultáneo. El bosque nunca se queda vacío, pero un bosque más sano ensucia menos.
2. **Ingreso pasivo por restauración:** cada % restaurado da ingreso por segundo (ecoturismo, bonos de carbono) para que limpiar mejore la economía y no solo cierre la partida.
3. **Automatización** (el corazón del género), comprable y mejorable:
   - Voluntarios: deambulan, recogen residuos y los llevan a la estación (modelos simples, se ven trabajar).
   - Drones de recolección: más rápidos y caros, se desbloquean más tarde.
   - Compostadora / planta de clasificación: convierte residuos en más valor de forma pasiva.
   - Cada automatización tiene niveles, coste exponencial y se muestra su producción por segundo.
4. **Progreso offline:** al volver, calcula lo ganado mientras el juego estaba cerrado (tope configurable, ej. 8 h, ampliable con mejoras) y muéstralo en un panel de "Mientras no estabas…".
5. **Ciclo día/noche sin tiempo muerto:** las mejoras se compran en cualquier momento. La noche se vuelve una fase con actividad propia: residuos nocturnos raros con más valor, fauna nocturna (lechuza, zorrillo, murciélago) y plantar árboles. Los turnos ya no bloquean al jugador.
6. **Recolección manual con sensación:** combos por recoger rápido (multiplicador que decae), residuos raros brillantes, crítico ocasional.

## Fase 3 – Meta-progresión y contenido

1. **Prestigio "Renacer del bioma":** al restaurar el 100% da **Semillas** (fórmula tipo `floor(sqrt(total_ganado / K))`). Las Semillas se gastan en un **árbol de talentos permanente** (15–25 nodos: multiplicadores, automatización inicial, más tiempo offline, inicio con zonas abiertas…). El prestigio reinicia dinero, mejoras normales y residuos; conserva semillas, talentos, bestiario y logros.
2. **Biomas:** convierte el bosque en el primer bioma de varios con datos propios: **Bosque templado → Humedal (Bañados) → Costa atlántica → Pastizal / Quebrada**. Cada uno con residuos, fauna nativa, música y una mecánica distintiva (ej. Humedal: residuos que flotan y se mueven; Costa: mareas que traen basura por oleadas).
3. **Zonas reales:** las zonas Arroyo y Borde salvaje dejan de ser carteles. Ponles barreras físicas (troncos, alambrado) que se abren al llegar al hito, residuos de más valor y contenido propio.
4. **Bestiario completo:** 8–12 especies por bioma con nombre científico, rol ecológico y foto/ilustración. Cada especie da un bono pequeño permanente (ej. Hornero +5% ingresos). Añade "fotografiarlas" con una cámara (tecla F) para completar la ficha.
5. **Logros:** 40+ logros en datos (preparados para mapearse a logros de Steam), con panel propio.
6. **Misiones/objetivos cortos** que guíen al jugador en la primera hora, y un **tutorial** breve y omitible.

## Fase 4 – Calidad, sensación y pulido

1. **Juice:** números flotantes al recoger y depositar, partículas, tween de la bolsa, sonido de recogida que sube de tono con el combo, animación de la estación, el bosque se vuelve visiblemente más verde (color de terreno, más flores, niebla que se disipa) según el % de restauración.
2. **Audio:** `AudioManager` con buses Música/Efectos/Ambiente. Si no hay assets, deja nodos y rutas preparados en `assets/audio/` con una lista de los sonidos necesarios en `docs/ASSETS_NEEDED.md`; no inventes archivos binarios.
3. **Arte:** sustituye primitivas donde sea razonable con mallas simples bien hechas o deja `PackedScene` intercambiables. Lista en `docs/ASSETS_NEEDED.md` los modelos y texturas a conseguir (CC0: Kenney, Quaternius, Poly Haven).
4. **UI completa:** menú principal, pausa, opciones (sensibilidad del mouse, invertir Y, FOV, volúmenes, calidad gráfica, pantalla completa, idioma), créditos. UI escalable a 1080p y 4K, navegable con teclado/mando.
5. **Rendimiento:** usa `MultiMeshInstance3D` para pasto, rocas y árboles; objetivo 144 FPS en PC media. Reutiliza materiales en vez de crear uno por instancia.
6. **Balance:** escribe un script `tools/simulate_economy.gd` (headless) que simule 10 h de juego con una estrategia razonable y exporte un CSV con dinero, mejoras y prestigios por minuto. Ajusta para que: el primer prestigio llegue a ~45–60 min, siempre haya una compra a menos de ~2 min, y ningún multiplicador domine. Explícame la curva.

## Fase 5 – Preparación para Steam

1. Integración opcional de **GodotSteam** detrás de una capa `Platform` (que el juego funcione sin Steam): logros, Steam Cloud para el guardado, Rich Presence.
2. Presets de exportación Windows/Linux, icono, versión en `project.godot`, pantalla de carga.
3. Actualiza el workflow de CI para validar import, arranque, tests y la simulación de economía.
4. Actualiza `README.md` (en español, con capturas pendientes) y crea `docs/STEAM_CHECKLIST.md` con lo que falta y depende de mí (página de tienda, capturas, tráiler, precio, Steamworks).

## Criterio de "terminado"

- Cero errores y warnings relevantes en import y arranque.
- Una partida nueva se entiende sin explicación y engancha en los primeros 5 minutos.
- Siempre hay algo que comprar o un objetivo cercano; la automatización permite jugar en modo idle.
- Guardado/carga/offline robustos, con migración desde el guardado viejo.
- Toda la economía está en datos y documentada en `docs/ECONOMY.md`.

Empieza por el paso 0.
