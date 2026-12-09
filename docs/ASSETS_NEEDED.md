# Assets necesarios

El juego hoy usa solo primitivas de Godot (cajas, esferas, cilindros) y sonidos sintetizados en tiempo de ejecución. Esta es la lista de assets finales que hacen falta. Ninguno está en el repo: no se agregan binarios inventados.

**Cómo se enchufa un asset:** todas las rutas ya están declaradas en `data/`. Basta con copiar el archivo a esa ruta (y dejar que Godot lo importe): el código lo usa si existe y, si no, cae a la primitiva o al sonido sintetizado. No hay que tocar código.

| Qué | Dónde está la ruta | Respaldo si falta |
|---|---|---|
| Efectos de sonido | `data/audio/audio.json` → `sfx.<id>.path` | Tono sintetizado (`fallback`) |
| Ambiente por bioma | `data/audio/audio.json` → `ambient.<bioma>` | Silencio |
| Música de menú | `data/audio/audio.json` → `menu_music` | Silencio |
| Música por bioma | `data/biomes/<bioma>.json` → `music` | Silencio |
| Modelos 3D | `data/art/models.json` | Primitivas actuales |
| Ilustraciones del bestiario | `assets/bestiary/<id>.png` | Recuadro con los colores de la especie |

## Fuentes recomendadas (CC0, sin atribución obligatoria)

- **Kenney** (kenney.nl): *Nature Kit*, *Survival Kit*, *Animal Pack*, *Interface Sounds*, *Impact Sounds*, *UI Pack*. Ideal para residuos, estación, vegetación low-poly y sonidos de interfaz.
- **Quaternius** (quaternius.com): *Ultimate Animated Animal Pack*, *Stylized Nature MegaKit*, *Ultimate Nature Pack*. Animales con animación de caminar/volar para los arquetipos de fauna.
- **Poly Haven** (polyhaven.com): texturas de suelo (pasto, barro, arena, roca), HDRI de cielo y algunos modelos de rocas y troncos.
- Para sonidos de fauna real: **freesound.org** filtrando por licencia CC0 (revisar cada archivo).

Registrar en `data/credits/credits.json` cada pack usado aunque sea CC0 (es buena práctica y Steam lo agradece).

## Audio

Formato: `.ogg` (Vorbis), mono para efectos, estéreo para música y ambiente. Los ambientes y la música deben hacer bucle sin cortes (activar *Loop* en la importación).

### Efectos (`assets/audio/sfx/`)

| Archivo | Cuándo suena | Nota |
|---|---|---|
| `collect.ogg` | Recoger un residuo | Corto (< 0.2 s). El tono sube con el combo: que suene bien de ×1 a ×1.6. |
| `collect_critical.ogg` | Recogida crítica | Más brillante que `collect`. |
| `collect_rare.ogg` | Residuo raro | Campanita o destello. |
| `deposit.ogg` | Reciclar en la estación | Máquina + monedas. |
| `purchase.ogg` | Comprar mejora o automatización | Caja registradora suave. |
| `talent.ogg` | Comprar un talento | Tono orgánico, semilla que brota. |
| `photo.ogg` | Sacar foto | Obturador de cámara. |
| `barrier_open.ogg` | Se abre una zona | Troncos que ruedan / alambre que cae. |
| `achievement.ogg` | Logro desbloqueado | Fanfarria corta (< 1.5 s). |
| `tide.ogg` | Sube la marea (costa) | Ola que rompe. |
| `wind.ogg` | Ráfaga de viento (pastizal) | Viento fuerte, 1–2 s. |
| `rebirth.ogg` | Renacer del bioma | Acorde largo y luminoso. |
| `ui_click.ogg` | Botones de menús | Clic muy corto. |
| `jump.ogg` | Saltar | Paso/impulso suave, muy corto. |
| `vacuum.ogg` | Aspiradora encendida | Zumbido de motor; se repite cada ~0.3 s mientras se mantiene el clic (ideal: un loop sin cortes). |
| `vacuum_pull.ogg` | Un residuo entra en la aspiradora | "Fup" corto; el tono sube con el combo. |
| `boss_roar.ogg` | Aparece una montaña de basura | Rugido de chatarra, latas y bolsas (1–2 s). |
| `boss_telegraph.ogg` | El jefe prepara la onda | Golpe grave que crece (~1 s, igual al aviso rojo). |
| `boss_shockwave.ogg` | Sale la onda | Golpe seco contra el suelo. |
| `boss_hit.ogg` | La aspiradora le pega al jefe | Plástico arrugándose, muy corto. |
| `boss_defeated.ogg` | Jefe o pedazo vencido | Derrumbe de basura + acorde positivo. |
| `player_hurt.ogg` | Te alcanza una onda | Golpe sordo, sin gritos. |
| `player_faint.ogg` | Te desmayas | Tono descendente suave. |
| `build_place.ogg` | Colocar una construcción | Golpe de herramienta + "clunk" de máquina que arranca. |
| `build_denied.ogg` | Clic en un lugar en rojo | "Bup" corto y grave, sin agresividad. |
| `battery_empty.ogg` | La batería solar de la aspiradora se agota | Motor que se apaga en descenso, ~0.4 s. |

### Ambiente por bioma (`assets/audio/ambient/`, en bucle, 1–3 min)

| Archivo | Contenido sugerido |
|---|---|
| `temperate_forest.ogg` | Pájaros de monte (zorzal, benteveo), hojas, arroyo lejano. |
| `wetland.ogg` | Ranas, chajá a lo lejos, agua quieta, insectos. |
| `atlantic_coast.ogg` | Olas, viento costero, gaviotas. |
| `grassland.ogg` | Viento en el pasto, tero, grillos. |

### Música (`assets/audio/music/`, en bucle)

| Archivo | Uso | Ambiente sugerido |
|---|---|---|
| `menu.ogg` | Menú principal | Guitarra criolla tranquila. |
| `temperate_forest.ogg` | Bosque templado | Guitarra suave, pájaros de fondo. |
| `wetland.ogg` | Humedal · Bañados del Este | Pads húmedos. |
| `atlantic_coast.ogg` | Costa atlántica | Percusión liviana. |
| `grassland.ogg` | Pastizal y quebradas | Milonga lenta. |

## Modelos 3D (`.glb`, low-poly, Y arriba, 1 unidad = 1 m)

El origen del modelo va en los pies (o en la base). El código lo instancia dentro del nodo y le aplica la escala de la especie. Paleta de colores planos o una textura atlas compartida: así todo usa pocos materiales.

### Fauna (`assets/models/fauna/`, uno por arquetipo)

`bird`, `owl`, `bat`, `fox`, `deer`, `skunk`, `quadruped`, `wader`, `swan`, `reptile`, `turtle`, `frog`, `seal`, `cetacean`, `penguin`, `crab`, `armadillo`.

Con animación de caminar o volar en bucle (el código hoy anima por transformaciones; una `AnimationPlayer` con `idle`/`walk` se puede conectar después). Si se consigue un modelo por especie, se declara en `models.json` → `species.<id>` y tiene prioridad sobre el arquetipo.

### Vegetación (`assets/models/vegetation/`)

| Archivo | Estilo | Bioma |
|---|---|---|
| `native_tree.glb` | Árbol nativo (coronilla, canelón, arrayán) | Bosque, y árboles plantados |
| `reeds.glb` | Juncos y totoras | Humedal |
| `butia_palm.glb` | Palmera butiá | Costa |
| `espinillo.glb` | Espinillo y arbustos | Pastizal |

La vegetación de fondo se dibuja con `MultiMeshInstance3D`: con modelos finales conviene un mesh de una sola superficie por especie vegetal para mantener el batching.

### Residuos (`assets/models/waste/`, ~30 cm, que se lean a 10 m)

`plastic_bottle`, `aluminum_can`, `paper`, `glass`, `battery`, `oil_drum`, `plastic_bag`, `fishing_net`, `rope`, `cigarette_butts`, `rusty_wire`, `tire`.

### Props (`assets/models/props/`)

| Archivo | Qué es |
|---|---|
| `recycling_station.glb` | Estación de reciclaje del centro (el anillo animado y las luces se mantienen). |
| `volunteer.glb` | Voluntario con chaleco y bolsa. |
| `drone.glb` | Dron de recolección (cuatro rotores). |
| `compost_bin.glb` | Compostera de tablas junto a la estación (~1.5 × 1.5 × 1 m, tapa abierta). Va en `props.compost_bin`. Si se usa, el montón de abono que crece se pierde: dejar un nodo `Pile` o usar la primitiva. |
| `vacuum.glb` | Aspiradora en primera persona (tubo + boquilla), ~60 cm, apuntando a −Z. Va en `data/art/models.json` → `props.vacuum`. Si se usa, reemplaza los 6 tubos y 6 boquillas por nivel que hoy se arman con primitivas (`data/art/vacuum_looks.json`); para conservar esa progresión harían falta variantes por tramo. |

### Construcciones (`assets/models/buildings/`)

| Archivo | Qué es |
|---|---|
| `stream_purifier.glb` | Depuradora del arroyo, ~3.5 × 3.5 m y ~2.2 m de alto: base de hormigón, pileta, dos tanques y un caño que sale hacia −Z (hacia el agua). Va en `data/art/models.json` → `buildings.purifier`. El fantasma verde/rojo del modo construir usa siempre la primitiva. |
| `fruit_basket.glb` | Cesta de mimbre con asa y paño, ~1.4 m de diámetro y ~1.3 m de alto con el asa. Va en `buildings.fruit_basket`. Las frutas las agrega el juego encima (a 0.7 m de alto), no van en el modelo. |

### Jefes de basura (`assets/models/bosses/`)

Uno por jefe y por pedazo (si falta el del pedazo se usa el del jefe, achicado). Id = nombre de archivo y clave en `data/art/models.json` → `bosses`.
Montículos de basura con ojos, ~2,4 m de alto, que se lean como «criaturas hechas de residuos» y no den miedo de verdad.

| Archivo | Jefe |
|---|---|
| `raiz_negra.glb` | Bosque: raíces, bolsas y cartón. Pedazos: `raicilla_bolsa`, `brote_lata`. |
| `barro_plastico.glb` | Bañado: barro, bidones, camalotes. Pedazos: `camalote_sucio`, `bidon_errante`. |
| `marea_negra.glb` | Costa: redes, botellas, tapitas. Pedazos: `red_fantasma`, `tapita_furiosa`. |
| `tolvanera.glb` | Pastizal: alambre, bolsas voladoras, polvo. Pedazos: `bolsa_voladora`, `alambre_suelto`. |

## Texturas (Poly Haven, 1K o 2K)

- Suelo: pasto seco y pasto verde (el color se mezcla según la restauración), barro, arena.
- Agua: normal map para el arroyo, el bañado y el mar.
- Roca para las puntas rocosas y las quebradas.

## Ilustraciones del bestiario (40)

Una ilustración o foto con licencia por especie, 512×512 PNG, en `assets/bestiary/<id>.png`:

- **Bosque templado:** bird (hornero), benteveo, owl (lechuza de campanario), zorzal, comadreja, gato_montes, skunk (zorrillo), fox (zorro gris), bat (moloso), deer (venado de campo).
- **Humedal:** carpincho, garza_blanca, chaja, coipo, cisne_cuello_negro, espatula, rana_criolla, morrocoyo, lobito_rio, yacare.
- **Costa atlántica:** gaviota_cocinera, ostrero, lagartija_arena, cangrejo_siri, lobo_un_pelo, pinguino, tortuga_verde, lobo_fino, franciscana, ballena_franca.
- **Pastizal:** tero, perdiz_chica, lechucita, carancho, mulita, cardenal_amarillo, huron, pava_monte, gato_pajonal, nandu.

Si se usan fotos, cada una necesita su licencia y su crédito en `data/credits/credits.json`.

## Interfaz

- Fuente con buen soporte de tildes y de emoji, o íconos propios para 🌱 🏆 📷 ☀ ☾ ♧ (por ejemplo *Nunito* o *Atkinson Hyperlegible*, ambas con licencia OFL).
- Íconos de mejoras, automatización y talentos (64×64).
- Glifos de botones de mando (Kenney *Input Prompts*, CC0) para mostrar A/X/Y/Start en la ayuda.
- Arte de logros para Steam (256×256, en color y en gris).
- Cápsulas de tienda de Steam (tamaños en `docs/STEAM_CHECKLIST.md`).
- Ícono del ejecutable `icon.ico` (16, 32, 48 y 256 px) para el preset de Windows, y un logo para la pantalla de carga.
