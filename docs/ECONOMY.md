# Economía de TRush

Todos los números de balance viven en `data/`. Este documento explica qué significa cada uno y cómo se combinan. El código que los aplica está en `scripts/autoload/economy.gd`.

## Archivos

| Archivo | Contenido |
|---|---|
| `data/balance/economy.json` | Stats base (jugador, crítico, combo, ayudantes, offline, Semillas…), duración de día y noche, radio de la estación, Renacer, cámara de fotos, autoguardado, modos de compra. |
| `data/upgrades/upgrades.json` | Mejoras: coste base, crecimiento, nivel máximo, efectos y cómo se muestran. |
| `data/automation/automation.json` | Voluntarios, drones y compostadora: coste, crecimiento, condición de desbloqueo y parámetros de trabajo. |
| `data/buildings/buildings.json` | Construcciones que se colocan en el mapa (depuradora del arroyo): máximo por bioma, coste de construir y de mejorar, reglas de colocación, ingreso y recolección automática. |
| `data/waste/waste_types.json` | Tipos de residuo: recompensa, espacio en la bolsa y aspecto. |
| `data/biomes/biomes.json` | Orden de los biomas y condición para desbloquear cada uno. |
| `data/biomes/<bioma>.json` | Residuos del bioma, `trash_target`, multiplicadores de valor y de Semillas, mecánica, aspecto, agua, zonas (con barrera y multiplicador) y reaparición. |
| `data/species/<bioma>.json` | Especies: % que las atrae, ficha del bestiario, arquetipo y colores del modelo, bonus permanente al fotografiarlas. |
| `data/talents/talents.json` | Árbol de talentos: ramas, costes en Semillas por rango, requisitos y efectos. |
| `data/achievements/achievements.json` | 43 logros, su condición y su id para Steam (`ACH_…`). |
| `data/missions/missions.json` | Misiones cortas de la primera hora y su recompensa. |
| `data/tutorial/tutorial.json` | Pasos del tutorial y qué los completa. |

## Fórmulas

**Precio de una mejora** (exponencial):

```
coste(nivel) = base_cost × growth ^ nivel
```

Comprar `n` niveles seguidos cuesta la suma geométrica:

```
coste_n = coste(nivel) × (growth^n − 1) / (growth − 1)
```

El modo **Máx.** calcula cuántos niveles alcanza el dinero con la inversa de esa suma, sin pasarse del `max_level`.

**Stats** (velocidad, bolsa, alcance, turno, multiplicador de reciclaje, crítico, combo, ayudantes, offline, Semillas…):

```
stat = (base + Σ "add") × Π "mult" × (1 + Σ "percent")
```

Suman tres fuentes, todas con los mismos tres tipos de efecto:

- **Mejoras y automatización:** cada efecto se multiplica por el nivel (`mult` se eleva al nivel). El efecto `milestone` multiplica por `value` una vez cada `every` niveles: `value ^ floor(nivel / every)`.
- **Talentos:** igual, por rango.
- **Especies fotografiadas:** su `bonus` cuenta una vez; los `add`/`percent` se escalan por `species_bonus_multiplier` (talento *Red de guardaparques*).

**Ingreso por depósito:**

```
ingreso = Σ recompensa de cada residuo en la bolsa × value_multiplier × value_multiplier del bioma
value_multiplier = (1 + 0.1 × nivel de "Valor de reciclaje") × 2 ^ floor(nivel / 25) × (1 + talentos y especies en %)
```

«Valor de reciclaje» suma +10% del valor base por nivel y se duplica cada 25 niveles (hitos). Antes era ×1.08 compuesto por nivel: con precio ×1.16 la mejora seguía pagándose sola demasiado tiempo y a los pocos Renaceres el progreso era trivial. Ahora cada nivel rinde cada vez menos en proporción (nivel 10 → ×2, nivel 24 → ×3.4, nivel 25 → ×7, nivel 50 → ×24) mientras el precio sigue creciendo ×1.15, y el hito es una meta visible.

La recompensa de cada residuo ya incluye el `reward_multiplier` de la zona donde estaba (×1.5 en la segunda zona, ×2 en la tercera), y ×5 si es raro.

Los residuos **aspirados** valen el 80% (`vacuum.value_factor`): la aspiradora es comodidad y alcance, no más dinero por residuo.

**Restauración:**

```
restauración% = residuos recogidos en el ciclo / trash_target × 100 + restoration_per_tree × árboles plantados
```

con tope en 100%. Al empezar el ciclo el mapa tiene `initial_trash` residuos; el resto de la meta llega reapareciendo, así que la restauración avanza al ritmo de la reaparición. Plantar árboles (0.5% cada uno) es lo que permite que un jugador más rico acorte el ciclo.

**Reaparición de residuos:** cada `intervalo` segundos aparece uno nuevo en una zona desbloqueada (elegida por `spawn_weight`), si hay menos de `max_active` en el mundo:

```
intervalo = lerp(interval_at_0, interval_at_100, restauración)   → 2 s al 0%, 6 s al 100% en el bosque
```

Un bosque más sano ensucia menos. De noche, con probabilidad `night_waste_chance`, aparece un residuo nocturno (pila, bidón: valen 20–30). Con probabilidad `rare_chance` el residuo es **raro**: brilla, gira y vale `rare_reward_multiplier` (×5).

**Ingreso pasivo por restauración** (ecoturismo, bonos de carbono):

```
ingreso/s = restauración% × per_restoration_percent × (1 + bonus_per_planted_tree × árboles)
```

**Recolección manual:** recoger antes de `combo_window` segundos (3.5 s base, +0.5 s por nivel de *Ritmo de combo*) desde la última recogida sube el combo: `multiplicador = min(1 + step × (combo − 1), combo_max_multiplier)` → ×1.1, ×1.2… hasta ×2 (más con *Racha*). Además hay `critical_chance` (8% base) de crítico ×`critical_multiplier` (3).

**Automatización:** todo tiene precio exponencial como las mejoras.

- **Voluntarios / drones:** cada nivel suma un ayudante visible. Producción estimada:
  `min(niveles × capacidad / estimated_trip_seconds, residuos que aparecen por segundo) × recompensa media × value_multiplier`.
  Todos los ayudantes compiten por la misma basura, así que la oferta pone un techo.
- **Compostadora:** tiene nivel máximo (20): más niveles que material no rinden. Cada residuo depositado (por el jugador o un ayudante) suma 1 unidad de material (tope `stock_cap`). Procesa `nivel × units_per_second_per_level` unidades/s y cada una vale `value_per_unit × value_multiplier`.

- **Depuradora del arroyo (construcción):** se coloca a mano en la orilla del agua desde *Automatización → Construir* (fantasma verde = se puede, rojo = no, con el motivo). Hasta `max_per_biome` (4) por bioma.
  - Construir la `n`-ésima cuesta `base_cost × cost_growth^n` ($2000 × 2.2^n); mejorarla del nivel `L` al siguiente, `upgrade_base_cost × upgrade_growth^(L−1)` ($1500 × 1.65^(L−1)), hasta el nivel 10.
  - Ingreso directo: `income_per_level × nivel × passive_multiplier × multiplicador del bioma` ($3/s por nivel en el Bosque). Escala como el ecoturismo y no con el valor de reciclaje: con ese multiplicador (×200–700 al final) tapaba todo lo demás (en la simulación llegó al 69% del ingreso).
  - Suma `passive_bonus_per_level` (2%) por nivel al ingreso por restauración, igual que los árboles.
  - Cada `interval_seconds` (5 s) atrae `items_base + floor((nivel−1)/levels_per_extra_item)` residuos libres a menos de `radius` (9 m) y los recicla al `value_factor` (80%).
  - Reglas de colocación: dentro del mapa, en una zona abierta, fuera del agua pero a menos de `max_water_distance` (7 m) de ella, lejos de la estación (9 m), de otra construcción (6 m) y de árboles; sin troncos ni barreras en la huella; y con la plata para pagarla.

**Plantar árboles (noche, tecla T):** el árbol `n` cuesta `planting.base_cost × planting.growth^n`; cada uno sube el ingreso por restauración un `bonus_per_planted_tree` (3%) y suma `restoration_per_tree` (0.5%) de restauración.

**Progreso offline:** al volver se cuentan como máximo `offline_cap_hours` (8 h + 1 h por nivel de *Bitácora de campo*):

```
ganado = (ingreso por restauración + voluntarios/drones + depuradoras) × segundos × offline_efficiency (80% base, tope 100%)
       + material de compost procesable en ese tiempo × valor × offline_efficiency
```

Si pasaron menos de `offline.min_seconds` (60 s) no se muestra el panel.

**Renacer del bioma** (reemplaza al prestigio con premio en dinero): con el bioma al 100% se elige un bioma desbloqueado y se renace en él.

Las Semillas ya **no dependen del dinero** (con el dinero, dos o tres Renaceres alcanzaban para todo). Se ganan por lo logrado en el ciclo:

```
repetición = max(repeat_floor, repeat_factor ^ veces que ya restauraste este bioma)   (1 la primera vez)
Semillas = max(min_seeds, floor((restauración + primera vez + jefes + fotos) × seed_multiplier))
  restauración = restore_seeds × seed_multiplier del bioma × repetición
  primera vez  = first_restore_bonus si es la primera vez que restauras este bioma
  jefes        = Σ reward_seeds de los jefes vencidos en el ciclo × repetición
  fotos        = seeds_per_new_photo × especies fotografiadas por primera vez en el ciclo
```

Con `restore_seeds` 3, `first_restore_bonus` 2, `repeat_factor` 0.7, `repeat_floor` 0.4 y 0.5 por foto: el primer Bosque con sus 3 jefes y 9 fotos da ~13; un Pastizal restaurado por quinta vez da ~4–5. Conviene ir a biomas nuevos, vencer jefes y fotografiar, no farmear dinero. El panel de Renacer muestra el desglose.

**Jefes (montañas de basura):** `data/bosses/bosses.json`. Al `spawn_percent` (60%) aparece el jefe del bioma; persigue al jugador y cada `interval` s marca un cono rojo y lanza una onda (se esquiva saltando). La aspiradora le baja la vida (`boss_damage_per_second` × fuerza de succión, a `boss_range_factor` × su alcance); cada 10% suelta residuos y al vencerlo se parte en 2 pedazos. **Hasta vencerlos a todos la restauración no pasa del `gate_percent` (90%).** El jugador tiene 100 de vida, regenera 8/s tras 4 s sin daño; si se desmaya pierde la bolsa y vuelve a la estación.

- **Se reinicia:** dinero (arranca en `starting_money`), mejoras y automatización (salvo los voluntarios de *Convocatoria*), construcciones, residuos, zonas, compost y árboles plantados.
- **Se conserva:** Semillas, talentos, especies avistadas y fotografiadas, logros, biomas y estadísticas.

Restaurar un bioma desbloquea el siguiente (`biomes.json`).

**Talentos:** cada rango cuesta lo que indica `costs[rango]` y algunos piden otro talento antes. Hay 23 talentos en 3 ramas, con 133 Semillas en total para completar el árbol. *Salto de tero* (4 Semillas, pide *Zancadas*) da el doble salto. *Linterna de guardaparque* (1+2+3+4+5 Semillas, sin requisitos) se prende sola de noche; cada rango suma alcance, apertura y brillo según `flashlight` en `economy.json` (16 m / 24° / 2.0 en el rango 1, +5 m / +3° / +0.6 por rango). No toca la economía. *Cesta de frutas* (3 Semillas, rama Comunidad) habilita la construcción de la cesta.

**Cesta de frutas:** `data/fruits/fruits.json`. Se construye gratis (1 por bioma, en cualquier lugar libre) y trae `slots` (3) frutas nativas distintas. Con **E** cerca (`interact_radius` 3.6 m) el jugador elige una: su efecto dura `fruit_days` días completos (día + noche con las mejoras de turno): 0.15 días base (45 s con el día de 300 s) y +0.185 por nivel de *Frutas maduras*, hasta **2 días** al nivel 10 (10 min con el día base). Así, al máximo, el efecto de la fruta de ayer sigue activo cuando comes la de hoy y se combinan. Comer la misma fruta otra vez renueva la duración, no la suma. Se come **una fruta por día**: al elegirla, las otras se pierden y la cesta vuelve a llenarse con `slots` frutas al amanecer. Frutas: Butiá (+35% velocidad), Pitanga (+50% valor al reciclar), Arazá (aspiradora +50% fuerza y +30% alcance), Guayabo del país (bolsa +50%), Mburucuyá (+10% crítico) y Ubajay (ayudantes +40% más rápidos). Los efectos activos se guardan (`boosts`, guardado v7). El simulador no modela las frutas.

**Reaparición:** el intervalo de reaparición de cada bioma se divide por `respawn_speed` (mejora *Red de avisos*, +6% por nivel, hasta ×1.6 en el nivel 10; una primera versión con +15% hasta ×2.8 dejaba ciclos de 13 min y el árbol de talentos completo en 4 h): con más basura nueva el 100% llega antes.

**Biomas:**

| Bioma | Residuos al inicio | Meta (100%) | Reaparición | Valor | Semillas | Mecánica |
|---|---|---|---|---|---|---|
| Bosque templado | 320 | 3240 | 1 → 1.3 s (máx. 380) | ×1 | ×1 | — |
| Humedal · Bañados del Este | 340 | 3120 | 1 → 1.3 s (máx. 400) | ×1.8 | ×1.25 | Lo que flota avanza con la corriente (`speed`). |
| Costa atlántica | 360 | 3500 | 0.85 → 1.1 s (máx. 420) | ×3 | ×1.5 | Cada `interval` s la marea deja `amount` residuos en la orilla. |
| Pastizal y quebradas | 380 | 3900 | 0.75 → 0.95 s (máx. 440) | ×5 | ×2 | Cada `interval` s una ráfaga empuja `push` m los residuos livianos. |

**Mucha basura desde el arranque:** cada bioma empieza con 320–380 residuos a la vista y la reaparición casi no se frena al sanar (antes se frenaba 3 veces y al final del ciclo el mapa quedaba vacío, esperando). Los biomas avanzados reaparecen más rápido porque el jugador llega con más ayudantes. La meta subió en proporción, así que el ciclo dura lo mismo pero se junta mucho más. Para que tanta basura no sea tanto dinero, toda recompensa se multiplica por `waste_reward_scale` (0.5, en `economy.json`), que se aplica al cargar `data/waste/waste_types.json`.

**Aspiradora:** 3.5 residuos/s × fuerza de succión, hasta 8 en vuelo, alcance base 4.5 m y un cono amplio (`cone_dot` 0.35). Mientras se mantiene el clic arrastra hacia la boquilla todo lo que está en el cono.

**Batería solar de la aspiradora:** `vacuum_battery` segundos de uso (25 base, +10 por nivel de *Batería ampliada*). El sol recarga `vacuum_recharge` segundos por segundo (0.45 base, +20% por nivel de *Paneles solares*), también mientras aspira; de noche solo el `night_recharge_factor` (15%). Al agotarse no vuelve a arrancar hasta tener el `restart_fraction` (20%). Con la batería base se aspira casi un minuto seguido de día y después hay que recoger a mano un rato; con unos 4 niveles de paneles alcanza para aspirar todo el día. En el simulador la parte aspirada se multiplica por `(recarga media + batería / 300 s) / 0.6`, con tope 1.

**Noche:** `economy.json → lighting`. Sol a 0.035, luz ambiente 0.06, cielo y niebla casi negros; anochece en el último 12% del día y amanece en el último 10% de la noche. Sin linterna se ven las siluetas y los residuos que brillan.

Los biomas avanzados tienen metas más bajas: llegas a ellos con talentos y especies, así que el ciclo se acorta en vez de alargarse.

**Zonas:** la base ocupa el mapa. Las otras dos son sectores grandes (`area`: [x0, z0, x1, z1]) del borde del mapa: el de 35% cerrado por una línea de troncos y el de 70% por un alambrado, en los lados que dan a la base (colisión de 5 m: no se saltan ni con doble salto). Mientras están cerrados **nunca hay basura adentro**: el lote inicial va solo a la base y lo que caería ahí (restos de jefes, marea, viento) se mueve a una zona abierta. Al llegar al hito (o al empezar el ciclo, con *Corredor biológico*) la barrera se hunde y el sector se llena de golpe con `unlock_trash` residuos (24 y 30), que valen ×1.5 y ×2; desde ahí reaparece basura con `spawn_weight` 1.5 frente a 3 de la base.

**Especies:** 10 por bioma. Al avistarlas (por % de restauración) aparecen en el mundo; fotografiarlas con **F** completa su ficha y activa su bonus permanente (+5% ingresos, +0.2 m/s, +1% crítico, +2% offline, +5% Semillas…).

## Valores actuales

| Mejora | Coste base | Crecimiento | Máx. | Efecto por nivel |
|---|---|---|---|---|
| Velocidad | 40 | 1.15 | 15 | +0.7 m/s caminando, +0.9 m/s corriendo |
| Capacidad de bolsa | 55 | 1.17 | 40 | +2 residuos |
| Valor de reciclaje | 70 | 1.15 | — | +10% al ingreso, ×2 cada 25 niveles |
| Aspiradora | 1500 | — | 1 | Se desbloquea con 30 residuos recogidos; mantén clic para aspirar |
| Alcance de la aspiradora | 450 | 1.22 | 15 | +0.6 m (base 4.5 m) |
| Fuerza de succión | 550 | 1.24 | 20 | +25% de residuos por segundo y de daño a jefes |
| Red de avisos | 400 | 1.35 | 10 | +6% de velocidad de reaparición |
| Ritmo de combo | 120 | 1.22 | 10 | +0.5 s para encadenar el combo (base 3.5 s) |
| Batería ampliada | 650 | 1.25 | 15 | +10 s de batería de la aspiradora (base 25 s) |
| Paneles solares | 700 | 1.26 | 15 | +20% de recarga solar (base 0.45 s/s) |
| Alcance de recolección | 45 | 1.14 | 10 | +1 m |
| Duración del turno | 60 | 1.16 | 10 | +30 s de día |
| Bitácora de campo | 300 | 1.18 | 16 | +1 h de progreso offline |
| Frutas maduras | 400 | 1.30 | 10 | +0.185 días de efecto por fruta; al máximo, 2 días (pide el talento *Cesta de frutas*) |

| Automatización | Coste base | Crecimiento | Máx. | Se desbloquea |
|---|---|---|---|---|
| Voluntarios | 150 | 1.20 | 20 | desde el inicio · reciclan al 75% del valor |
| Drones de recolección | 2500 | 1.18 | 12 | 50% de restauración · reciclan al 85% |
| Compostadora | 400 | 1.20 | 20 | 20 residuos recogidos en total · 0.05 u/s por nivel, $3 por unidad |

| Construcción | Construir | Mejorar | Máx. | Se desbloquea |
|---|---|---|---|---|
| Depuradora del arroyo | $2000 × 2.2^n (4 por bioma) | $1500 × 1.65^(nivel−1) | Nv. 10 | 35% de restauración · $3/s por nivel × bioma, +2% de ecoturismo por nivel, junta residuos a 9 m |
| Cesta de frutas | Gratis (1 por bioma) | — | — | talento *Cesta de frutas* · 3 frutas, eliges 1, rebrotan cada 75 s |

| Otros | Valor |
|---|---|
| Árboles | $120 × 1.2^n, hasta 50 por ciclo, +1% de restauración y +3% de ecoturismo cada uno |
| Ecoturismo | $0.10/s por punto de restauración |
| Semillas | `restore_seeds` 3, `first_restore_bonus` 2, `repeat_factor` 0.7, `repeat_floor` 0.4, `seeds_per_new_photo` 0.5 |
| Jefes | aparecen al 60%, tope del 90% hasta vencerlos; 800–1800 de vida según bioma |

**Regla de oro:** toda mejora multiplicativa tiene un precio que crece más rápido que su efecto (`growth` > multiplicador). Con «Valor de reciclaje» a ×1.25 y precio ×1.20 el simulador mostró que la mejora se pagaba sola cada vez más rápido y el dinero llegaba a infinito en 40 minutos. Un test lo vigila.

Una bolsa base (5 residuos, recompensa media 7.75 × 0.5 = 3.9) vale unos $19 sin mejoras.

## La curva (simulación de 10 h)

`tools/simulate_economy.gd` juega 10 horas seguidas sin offline y exporta una fila por minuto (dinero, ingreso, de dónde viene, restauración, niveles, Semillas, talentos, espera hasta la próxima compra…). La última corrida está en [`economy_sim_10h.csv`](economy_sim_10h.csv).

```
godot --headless --path . -s res://tools/simulate_economy.gd -- --hours=10 --out=user://economy_sim.csv
```

Usa las fórmulas reales (`Economy`, `AutomationManager`, `ProgressionManager`) y los JSON de `data/`. Lo único modelado es el jugador: camina entre residuos (más separados cuanto menos hay), vuelve a la estación al llenar la bolsa, corre el 60% del tiempo y rinde al 75% (se distrae, mira el paisaje, abre menús). La estrategia es la de un jugador razonable: compra siempre lo más barato que rinde (no compra compostadora sin material ni ayudantes que no tienen basura que juntar), planta árboles de noche, fotografía cada especie un minuto después de verla, renace apenas llega al 100% hacia el siguiente bioma sin restaurar y gasta las Semillas en el talento más barato.

### Resultado

| Ciclo | Bioma | Duración | Semillas del Renacer |
|---|---|---|---|
| 1 | Bosque | **47 min** | 13 |
| 2 | Humedal | 33 min | 15 |
| 3 | Costa | 24 min | 17 |
| 4 | Pastizal | 19 min | 22 |
| 5+ | rotan los 4 | 18–32 min | 5–10 |

- **Primer Renacer a los 47 minutos** (objetivo 45–60). Ahora la aspiradora cuesta $1500 y llega más tarde: el primer jefe tarda ~7.5 min en caer (antes ~1.5); los siguientes, ~1 min.
- **Ciclos más cortos que antes (18–32 min, antes 27–40)** gracias a *Red de avisos*: la espera para llegar al 100% se redujo sin que el ciclo se vuelva un clic. 24 Renaceres en 10 h.
- **Sin esperas largas:** la mayor espera entre compras es de 92 s (p95 19 s, mediana 2 s).
- **Semillas:** los 4 primeros Renaceres dan 13–22; después, 5–10 por ciclo. El **árbol de talentos (133 Semillas) se completa a las ~5 h 55 min** (minuto 356; antes, minuto 439).
- **Bolsa con 40 niveles** (antes 20): la bolsa sigue en la rotación de compras toda la partida y el jugador recoge una parte un poco mayor; el ritmo del ciclo no cambia.
- **Batería solar:** al principio limita la aspiradora (se recoge más a mano) y los *Paneles solares* entran en la rotación de compras; no cambia el ritmo del ciclo.
- **De dónde sale el dinero (10 h, $52M en total):** jugador 26%, voluntarios, drones y depuradoras 37%, compostadora 22%, ecoturismo e ingreso directo de las depuradoras 16%.
- **Ningún multiplicador domina:** al final el multiplicador de un residuo es ×1520, repartido (escala log) en mejora de Valor 44%, bioma 22%, combo y crítico 19%, zonas/raros/noche 8%, talentos y especies 7%.

### Cómo se lee la curva

1. **Minutos 0–10: arranque manual.** Todo lo hace el jugador. Las mejoras cuestan $40–$70 y se compran cada pocos segundos (velocidad, bolsa, alcance). El ingreso pasa de ~$120/min a ~$1.100/min.
2. **Minutos 10–30: llegan los ayudantes y la aspiradora.** Los primeros voluntarios ($150) y la compostadora ($400) se pagan solos. Hay basura de sobra (300+ residuos a la vista): el límite es cuánto junta el equipo, no la reaparición. Con 30 residuos recogidos se desbloquea la aspiradora ($1500), que funciona con batería solar.
3. **Minutos 30–53: restauración y jefe.** Al 60% aparece la montaña de basura; hasta vencerla la restauración se frena en 90%. El dinero va a Valor de reciclaje (cada nivel rinde menos; el hito del nivel 25 llega en el ciclo 2), ayudantes, aspiradora y árboles.
4. **Ciclos 2–4: un bioma nuevo por ciclo.** Cada bioma paga más (×1.8, ×3, ×5), tiene un jefe más duro y su meta es más baja, así que el ciclo se acorta (39 → 34 → 29 min). Son los ciclos que más Semillas dan.
5. **Ciclos 5+: rotación.** Repetir un bioma rinde ×0.7 por vez (piso ×0.4), así que conviene rotar. El ciclo depende del bioma: el Pastizal, más rico, se cierra en ~28 min; el Bosque tarda ~41.

Por qué el ciclo no se acorta más: la restauración depende de la basura que aparece y del jefe. Lo que el jugador puede acelerar con dinero son los árboles y la aspiradora. Es a propósito: el Renacer es un ritmo de ~25–50 minutos, no un clic.

## Números grandes

El dinero es `float` de doble precisión (hasta ~1e308). Se muestra con `Economy.format_number`: `999`, `1.23K`, `4.56M`, `7.89B`, … hasta `Dc` (1e33) y luego notación científica (`1.50e40`).

## Pendiente

- **Semillas después del árbol completo.** Desde las ~5 h 50 min las Semillas se acumulan sin uso (~6 por ciclo). Hace falta un sumidero: más talentos, un segundo nivel de prestigio o un bono por Semilla sin gastar (con cuidado de que no domine).
- **Primer jefe más largo.** Con la aspiradora a $1500 y la batería, el simulador tarda ~7 min con el primer jefe. Medirlo con jugadores; si cansa, bajar su `health` en el Bosque.
- **Jefes con jugadores reales.** El simulador asume que el jugador esquiva siempre y pelea con la aspiradora al alcance; conviene medir cuánto tarda alguien nuevo y cuántas veces se desmaya, y ajustar `health` y `attack` en `data/bosses/bosses.json`.
- **Calibrar con jugadores reales.** El modelo del jugador (velocidad efectiva, 75% de eficiencia) es una estimación; conviene medir en una partida real cuántos residuos por minuto junta alguien nuevo y ajustar `PLAYER_EFFICIENCY`.
- **Offline:** la simulación es de juego continuo. El progreso offline (ecoturismo, ayudantes y compost al 80%, tope 8 h) no se incluyó en la curva.
