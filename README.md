# TRush

**TRush** es un juego incremental en primera persona sobre restauración ecológica. Limpias un ecosistema de Uruguay residuo por residuo, reciclas, contratas voluntarios y drones, y ves volver la fauna nativa a medida que el lugar sana. Hecho con Godot 4.7 (GDScript, renderer GL Compatibility, física Jolt). La meta es publicarlo en Steam.

> **Capturas pendientes.** Aquí van 3 o 4 capturas (bosque sucio → restaurado, bañado de noche, tienda con automatización, panel de especies) y un GIF de 10 s del ciclo recoger → reciclar → comprar. Ver [docs/STEAM_CHECKLIST.md](docs/STEAM_CHECKLIST.md).

## Cómo se juega

1. Recoge residuos con clic. El mapa arranca lleno de basura (300+ residuos) y sigue apareciendo. La bolsa tiene un límite: la ves abajo a la derecha, se va llenando y al 100% se ata y se pone naranja.
2. Llévalos a la estación de reciclaje y presiona **E** para cobrar.
3. Compra mejoras: velocidad, bolsa, valor del reciclaje, alcance, duración del día y *Red de avisos* (la basura reaparece más rápido, así el 100% llega antes). Con la casilla **Ocultar al máximo** desaparecen las que ya no se pueden subir.
4. Compra la **aspiradora**: mientras mantienes el clic arrastra todo lo que tienes adelante y lo va tragando (hasta 8 residuos a la vez). Mejora su alcance y su fuerza de succión: cada 3 niveles de alcance cambia el **tubo** y cada 4 de fuerza la **boquilla** (de manguera de jardín a tubo solar, de boquilla básica a boquilla ciclón; ver `data/art/vacuum_looks.json`). Funciona con una **batería solar** (la barra sobre la bolsa): se gasta mientras aspiras, se recarga con el sol y de noche casi nada; amplíala con *Batería ampliada* y *Paneles solares*. Si la bolsa se llena, te avisa.
5. Contrata voluntarios y drones, y compra la compostadora (la compostera está al lado de la estación y muestra cuánto material tiene): trabajan aunque no mires y siguen produciendo mientras el juego está cerrado.
6. Desde el 35% de restauración, **construye depuradoras** en la orilla del agua (*Automatización → Construir*): un fantasma te sigue la mira, en verde se puede y en rojo te dice por qué no. Hasta 4 por bioma; mejóralas desde la misma lista. Dan ingreso, suben el ecoturismo y juntan solas la basura de alrededor.
7. Con el talento *Cesta de frutas* (3 Semillas) puedes construir gratis una **cesta** con 3 frutas nativas: acércate, presiona **E** y elige una. Cada fruta da un efecto distinto por 45 s; con la mejora *Frutas maduras* al máximo dura 2 días completos, así que se combinan los efectos de las frutas de dos días seguidos. Se elige **una por día**: la cesta se vuelve a llenar al amanecer.
8. Al restaurar el bioma aparecen 10 especies nativas. Fotografíalas con **F** para completar su ficha.
9. Al 60% aparece la **montaña de basura** del bioma: te persigue y lanza ondas que esquivas saltando. Véncela con la aspiradora (se divide en pedazos); hasta entonces la restauración no pasa del 90%.
10. Al 100%, **Renace**: el bioma se reinicia, ganas Semillas para el árbol de talentos y puedes pasar al siguiente bioma.

## Contenido

- **Cuatro biomas**, cada uno con sus residuos, su fauna y su mecánica:
  - bosque templado;
  - bañado (la basura flota y se mueve);
  - costa atlántica (la marea trae residuos en oleadas);
  - pastizal (el viento arrastra lo liviano).
- **Montañas de basura**: un jefe por bioma (Raíz Negra, Barro Plástico, Marea Negra, Tolvanera) que se divide en dos pedazos más rápidos. Si te quedas sin vida pierdes lo que llevas en la bolsa y vuelves a la estación.
- **40 especies nativas**, 47 logros (con nombres de API de Steam y barra de progreso para ver cuánto falta), misiones cortas para la primera hora y un tutorial que se puede saltear.
- **Ciclo de día y noche:**
  - la noche es oscura de verdad (la *Linterna de guardaparque* se vuelve necesaria); aparecen residuos raros que brillan y fauna nocturna;
  - es el momento de plantar árboles con **T**: crece el árbol nativo del bioma (árbol del bosque, butiá en la costa, espinillo en el pastizal, ceibo en el bañado).
- **Zonas**: dos sectores grandes del mapa cerrados por una línea de troncos o un alambrado. Se abren al 35% y al 70% de restauración y en ese momento se llenan de basura que vale más (×1.5 y ×2). Mientras están cerrados no aparece nada adentro.
- **Construcciones**: depuradoras del arroyo que se colocan a mano (modo construir verde/rojo, girar con R o la rueda) y se mejoran hasta el nivel 10, y la cesta de frutas (6 frutas nativas: butiá, pitanga, arazá, guayabo del país, mburucuyá y ubajay).
- **Agua con orillas curvas**: arroyos que serpentean, lagunas redondeadas y una costa ondulada.
- **Mira** chiquita en el centro: se pone verde sobre un residuo al alcance, naranja si la bolsa está llena, dorada sobre un animal para fotografiar, y gira mientras aspiras.
- **Mundo sólido**: los árboles tienen tronco con colisión y las piedras chicas se pasan por arriba caminando. Los bordes del mapa, el mar y las barreras de las zonas no se pueden cruzar ni con doble salto. La aspiradora también le «roba» la basura que un voluntario iba a buscar.
- **Paisaje**: el mapa está rodeado por una franja de vegetación, lomadas y montañas lejanas (en la Costa, el mar sigue hasta el horizonte); muros invisibles en el borde.
- **Prestigio** «Renacer del bioma», con un árbol de 23 talentos permanentes (entre ellos *Salto de tero*, el doble salto, y la *Linterna de guardaparque*, que se prende sola de noche y en 5 rangos ilumina cada vez más lejos y más fuerte). Las Semillas salen de lo que logras en el ciclo (restaurar el bioma, vencer jefes, fotografiar especies nuevas), no del dinero; restaurar un bioma repetido rinde un 30% menos cada vez (nunca menos del 40%).
- **Economía:**
  - combos (la mejora *Ritmo de combo* da más tiempo para encadenarlos) y recogidas críticas;
  - ingreso pasivo según la restauración;
  - progreso offline con informe al volver.
- **Menú principal y pantalla de carga** con consejos y datos de fauna, pausa y opciones:
  - mouse, FOV y volúmenes por bus;
  - calidad gráfica y pantalla completa;
  - idioma español o inglés;
  - mira personalizable: estilo, color, tamaño y opacidad, con vista previa.
- **Panel de desarrollador** (🛠 en la pausa, solo en el editor y en exports de depuración): dinero, Semillas, pasar de día a noche y llenar la batería para probar sin esperar.
- **Controles:** teclado, mouse y mando.
- **Respuesta visual y sonora:**
  - números flotantes, partículas y sonido que sube con el combo;
  - el mundo se pone más verde a medida que se restaura.

## Controles

| Acción | Teclado y mouse | Mando |
|---|---|---|
| Moverse | W A S D o flechas | Stick izquierdo |
| Mirar | Mouse | Stick derecho |
| Correr | Shift | Clic del stick izquierdo |
| Saltar (esquiva las ondas de los jefes; doble salto con el talento *Salto de tero*) | Espacio | A |
| Recoger residuo | Clic izquierdo | RT |
| Aspirar (con la aspiradora) | Mantener clic izquierdo | Mantener RT |
| Reciclar en la estación / elegir fruta en la cesta | E | B |
| Fotografiar | F | X |
| Plantar árbol (de noche) | T | Y |
| Linterna (con el talento) | L | Cruz arriba |
| Construir (en modo construir) / girar / cancelar | Clic izquierdo / R o rueda / clic derecho o Esc | RT / RB / Back |
| Soltar el mouse para la tienda | Tab o clic derecho | Back |
| Pausa (si hay un panel abierto, Esc lo cierra primero) | Esc | Start |

## Ejecutarlo

Abre `project.godot` con **Godot 4.7** y presiona **F5**. La partida se guarda en `user://trush_save.json`:
- se guarda sola cada 30 s y al salir;
- se migra desde el formato viejo `trush_save.cfg`.

Opciones de línea de comandos:
- `--no-steam`: fuerza el modo sin Steam aunque GodotSteam esté instalado.

## Steam

Toda la integración pasa por el autoload `Platform` (`scripts/autoload/platform.gd`). Sin GodotSteam, o con Steam cerrado, el juego usa un backend sin conexión y funciona igual. Con GodotSteam instalado en `addons/godotsteam/`:

- **Logros:** cada logro de `data/achievements/achievements.json` se desbloquea por su `steam_api_name`.
- **Steam Cloud:**
  - al guardar se sube `trush_save.json`;
  - al arrancar se baja la copia de la nube si es más nueva;
  - la copia local queda como respaldo en `*.before_cloud`.
- **Rich Presence:** muestra el bioma y el porcentaje restaurado. Las frases están en `docs/steam/rich_presence.vdf`.

Los archivos para cargar en Steamworks (`docs/steam/achievements.csv` y `rich_presence.vdf`) se generan con `python tools/steam_export.py`. Lo que falta hacer del lado de Steam está en [docs/STEAM_CHECKLIST.md](docs/STEAM_CHECKLIST.md).

## Exportar

`export_presets.cfg` trae dos presets:
- **Windows Desktop** → `build/windows/TRush.exe`;
- **Linux** → `build/linux/TRush.x86_64`.

Ambos excluyen `tests/`, `tools/` y `docs/`. Hace falta tener instaladas las plantillas de exportación de Godot 4.7.2:

```
godot --headless --path . --export-release "Windows Desktop" build/windows/TRush.exe
godot --headless --path . --export-release "Linux" build/linux/TRush.x86_64
```

La CI exporta las dos plataformas al subir un tag `v*` o a mano (Actions → Godot validation → Run workflow → «Exportar builds»).

La versión del juego está en `project.godot` (`application/config/version`) y se ve en el menú principal.

## Desarrollo

- **Datos:** todo el balance y el contenido está en `data/*.json`. Nada de números escritos en el código. Las fórmulas y la curva están explicadas en [docs/ECONOMY.md](docs/ECONOMY.md).
- **Traducciones:**
  - todo texto visible va en `tr()`;
  - `python tools/i18n_extract.py` agrega las claves nuevas a `i18n/translations.csv`;
  - `--check` falla si falta alguna traducción al inglés.
- **Simulador de economía:** juega 10 h sin ventana y exporta un CSV por minuto. Con `--check` falla si no se cumplen los objetivos de `economy.simulation_targets`:
  ```
  godot --headless --path . -s res://tools/simulate_economy.gd -- --hours=10 --check
  ```
- **Tests:**
  ```
  godot --headless --path . -s res://tests/test_runner.gd
  ```
  Ver [docs/AUTOMATED_VALIDATION.md](docs/AUTOMATED_VALIDATION.md).
- **Assets:**
  - los modelos son primitivas;
  - el audio se sintetiza mientras tanto;
  - lo que hay que conseguir, y dónde va cada cosa, está en [docs/ASSETS_NEEDED.md](docs/ASSETS_NEEDED.md).
- **Flujo con GitHub Desktop:** [docs/GODOT_GITHUB_WORKFLOW.md](docs/GODOT_GITHUB_WORKFLOW.md).

## Estructura

```
data/       balance y contenido (JSON)
scenes/     escenas (menú, pantalla de carga, juego)
scripts/    autoloads, mundo, jugador, UI, automatización y plataforma
i18n/       traducciones (CSV + .translation generados)
tests/      tests headless
tools/      simulador de economía, extractor de traducciones, exportador para Steam
docs/       documentación de diseño, economía, assets y Steam
```
