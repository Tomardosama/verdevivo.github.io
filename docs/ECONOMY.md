# Economía de TRush

Todos los números de balance viven en `data/`. Este documento explica qué significa cada uno y cómo se combinan. El código que los aplica está en `scripts/autoload/economy.gd`.

## Archivos

| Archivo | Contenido |
|---|---|
| `data/balance/economy.json` | Stats base (jugador, crítico, combo, ayudantes, offline, Semillas…), duración de día y noche, radio de la estación, Renacer, cámara de fotos, autoguardado, modos de compra. |
| `data/upgrades/upgrades.json` | Mejoras: coste base, crecimiento, nivel máximo, efectos y cómo se muestran. |
| `data/automation/automation.json` | Voluntarios, drones y compostadora: coste, crecimiento, condición de desbloqueo y parámetros de trabajo. |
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

- **Mejoras y automatización:** cada efecto se multiplica por el nivel (`mult` se eleva al nivel).
- **Talentos:** igual, por rango.
- **Especies fotografiadas:** su `bonus` cuenta una vez; los `add`/`percent` se escalan por `species_bonus_multiplier` (talento *Red de guardaparques*).

**Ingreso por depósito:**

```
ingreso = Σ recompensa de cada residuo en la bolsa × value_multiplier × value_multiplier del bioma
value_multiplier = 1.08 ^ nivel de "Valor de reciclaje" × (1 + talentos y especies en %)
```

La recompensa de cada residuo ya incluye el `reward_multiplier` de la zona donde estaba (×1.5 en la segunda zona, ×2 en la tercera), y ×5 si es raro.

Antes era `× (1 + nivel)`: +100% por nivel con precios lineales, lo que rompía la economía después de unos pocos niveles.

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

**Recolección manual:** recoger antes de `window_seconds` desde la última recogida sube el combo: `multiplicador = min(1 + step × (combo − 1), combo_max_multiplier)` → ×1.1, ×1.2… hasta ×2 (más con *Racha*). Además hay `critical_chance` (8% base) de crítico ×`critical_multiplier` (3).

**Automatización:** todo tiene precio exponencial como las mejoras.

- **Voluntarios / drones:** cada nivel suma un ayudante visible. Producción estimada:
  `min(niveles × capacidad / estimated_trip_seconds, residuos que aparecen por segundo) × recompensa media × value_multiplier`.
  Todos los ayudantes compiten por la misma basura, así que la oferta pone un techo.
- **Compostadora:** tiene nivel máximo (20): más niveles que material no rinden. Cada residuo depositado (por el jugador o un ayudante) suma 1 unidad de material (tope `stock_cap`). Procesa `nivel × units_per_second_per_level` unidades/s y cada una vale `value_per_unit × value_multiplier`.

**Plantar árboles (noche, tecla T):** el árbol `n` cuesta `planting.base_cost × planting.growth^n`; cada uno sube el ingreso por restauración un `bonus_per_planted_tree` (3%) y suma `restoration_per_tree` (0.5%) de restauración.

**Progreso offline:** al volver se cuentan como máximo `offline_cap_hours` (8 h + 1 h por nivel de *Bitácora de campo*):

```
ganado = (ingreso por restauración + voluntarios/drones) × segundos × offline_efficiency (80% base, tope 100%)
       + material de compost procesable en ese tiempo × valor × offline_efficiency
```

Si pasaron menos de `offline.min_seconds` (60 s) no se muestra el panel.

**Renacer del bioma** (reemplaza al prestigio con premio en dinero): con el bioma al 100% se elige un bioma desbloqueado y se renace en él.

```
Semillas = max(min_seeds, floor((dinero ganado en el ciclo / seed_divisor) ^ seed_exponent × seed_multiplier × seed_multiplier del bioma))
```

Con `seed_divisor` = 2000 y `seed_exponent` = 1/3: $50.000 en el ciclo → 2 Semillas; $1M → 7; $20M → 21. La raíz cúbica hace que un ciclo 10 veces más rico dé ~2.15 veces más Semillas: renacer seguido conviene más que estirar un ciclo.

- **Se reinicia:** dinero (arranca en `starting_money`), mejoras y automatización (salvo los voluntarios de *Convocatoria*), residuos, zonas, compost y árboles plantados.
- **Se conserva:** Semillas, talentos, especies avistadas y fotografiadas, logros, biomas y estadísticas.

Restaurar un bioma desbloquea el siguiente (`biomes.json`).

**Talentos:** cada rango cuesta lo que indica `costs[rango]` y algunos piden otro talento antes. Hay 20 talentos en 3 ramas, con 111 Semillas en total para completar el árbol.

**Biomas:**

| Bioma | Residuos al inicio | Meta (100%) | Reaparición | Valor | Semillas | Mecánica |
|---|---|---|---|---|---|---|
| Bosque templado | 48 | 860 | 2 → 6 s | ×1 | ×1 | — |
| Humedal · Bañados del Este | 56 | 760 | 2.1 → 6.3 s | ×1.8 | ×1.25 | Lo que flota avanza con la corriente (`speed`). |
| Costa atlántica | 60 | 700 | 2.2 → 6.6 s | ×3 | ×1.5 | Cada `interval` s la marea deja `amount` residuos en la orilla. |
| Pastizal y quebradas | 64 | 640 | 2.4 → 7 s | ×5 | ×2 | Cada `interval` s una ráfaga empuja `push` m los residuos livianos. |

Los biomas avanzados tienen metas más bajas: llegás a ellos con talentos y especies, así que el ciclo se acorta en vez de alargarse.

**Zonas:** la primera está abierta; la segunda (35%) tiene una barrera de troncos y la tercera (70%) un alambrado. Las barreras bloquean el paso y se hunden al llegar al hito (o al empezar el ciclo, con *Corredor biológico*). Los ayudantes no recogen en zonas cerradas.

**Especies:** 10 por bioma. Al avistarlas (por % de restauración) aparecen en el mundo; fotografiarlas con **F** completa su ficha y activa su bonus permanente (+5% ingresos, +0.2 m/s, +1% crítico, +2% offline, +5% Semillas…).

## Valores actuales

| Mejora | Coste base | Crecimiento | Máx. | Efecto por nivel |
|---|---|---|---|---|
| Velocidad | 40 | 1.15 | 15 | +0.7 m/s caminando, +0.9 m/s corriendo |
| Capacidad de bolsa | 55 | 1.17 | 20 | +2 residuos |
| Valor de reciclaje | 70 | 1.16 | — | ×1.08 al ingreso |
| Alcance de recolección | 45 | 1.14 | 10 | +1 m |
| Duración del turno | 60 | 1.16 | 10 | +30 s de día |
| Bitácora de campo | 300 | 1.18 | 16 | +1 h de progreso offline |

| Automatización | Coste base | Crecimiento | Máx. | Se desbloquea |
|---|---|---|---|---|
| Voluntarios | 150 | 1.20 | 20 | desde el inicio · reciclan al 75% del valor |
| Drones de recolección | 2500 | 1.18 | 12 | 50% de restauración · reciclan al 85% |
| Compostadora | 400 | 1.20 | 20 | 20 residuos recogidos en total · 0.05 u/s por nivel, $3 por unidad |

| Otros | Valor |
|---|---|
| Árboles | $120 × 1.2^n, hasta 50 por ciclo, +1% de restauración y +3% de ecoturismo cada uno |
| Ecoturismo | $0.10/s por punto de restauración |
| Semillas | `seed_divisor` 600, `seed_exponent` 0.25 |

**Regla de oro:** toda mejora multiplicativa tiene un precio que crece más rápido que su efecto (`growth` > multiplicador). Con «Valor de reciclaje» a ×1.25 y precio ×1.20 el simulador mostró que la mejora se pagaba sola cada vez más rápido y el dinero llegaba a infinito en 40 minutos. Un test lo vigila.

Una bolsa base (5 residuos, recompensa media 7.75) vale unos $39 sin mejoras.

## La curva (simulación de 10 h)

`tools/simulate_economy.gd` juega 10 horas seguidas sin offline y exporta una fila por minuto (dinero, ingreso, de dónde viene, restauración, niveles, Semillas, talentos, espera hasta la próxima compra…). La última corrida está en [`economy_sim_10h.csv`](economy_sim_10h.csv).

```
godot --headless --path . -s res://tools/simulate_economy.gd -- --hours=10 --out=user://economy_sim.csv
```

Usa las fórmulas reales (`Economy`, `AutomationManager`, `ProgressionManager`) y los JSON de `data/`. Lo único modelado es el jugador: camina entre residuos (más separados cuanto menos hay), vuelve a la estación al llenar la bolsa, corre el 60% del tiempo y rinde al 75% (se distrae, mira el paisaje, abre menús). La estrategia es la de un jugador razonable: compra siempre lo más barato que rinde (no compra compostadora sin material ni ayudantes que no tienen basura que juntar), planta árboles de noche, fotografía cada especie un minuto después de verla, renace apenas llega al 100% hacia el siguiente bioma sin restaurar y gasta las Semillas en el talento más barato.

### Resultado

| Ciclo | Bioma | Duración | Dinero del ciclo | Semillas acumuladas | Nivel de «Valor» | Árboles |
|---|---|---|---|---|---|---|
| 1 | Bosque | **49 min** | $64K | 3 | 27 | 12 |
| 2 | Humedal | 40 min | $206K | 8 | 39 | 18 |
| 3 | Costa | 34 min | $600K | 17 | 47 | 27 |
| 4 | Pastizal | 29 min | $2.1M | 34 | 56 | 34 |
| 5–8 | Pastizal | 26–28 min | $2.6M–4.1M | 56 → 138 | 57–60 | 36–40 |
| 9+ | Pastizal | 26 min | ~$4.8M | +30 por ciclo | 61 | 40 |

- **Primer Renacer a los 49 minutos** (objetivo 45–60).
- **Siempre hay algo para comprar:** mediana de 1 s entre compras, p95 de 47 s; la mayor espera de cada ciclo va de 90 s (ciclo 1) a 158 s, y aparece al final del ciclo, cuando la restauración ya está cerca del 100% y la siguiente decisión es renacer. Ningún minuto queda «todo al máximo».
- **De dónde sale el dinero (10 h):** jugador 24%, voluntarios y drones 44%, compostadora 27%, ecoturismo 4%. En el primer ciclo el jugador hace el 98% al principio y baja al ~26% cuando llegan los ayudantes; el ecoturismo y los árboles pesan ~35% del ingreso al final del primer ciclo.
- **Ningún multiplicador domina:** al final, el multiplicador de un residuo recogido es ×2200, repartido (en escala logarítmica) en mejora de Valor 48%, bioma 21%, combo y crítico 17%, zonas/raros/noche 7%, talentos y especies 7%.

### Cómo se lee la curva

1. **Minutos 0–10: arranque manual.** Todo lo hace el jugador. Las mejoras cuestan $40–$70 y se compran cada pocos segundos (velocidad, bolsa, alcance). El ingreso pasa de ~$120/min a ~$1.100/min.
2. **Minutos 10–20: llegan los ayudantes.** Los primeros voluntarios ($150) y la compostadora ($400) se pagan solos. La basura empieza a ser el límite: el mapa se vacía y los residuos llegan al ritmo de la reaparición (uno cada 2 s, cada vez más lento a medida que el bosque sana).
3. **Minutos 20–49: restauración.** La restauración avanza al ritmo de la reaparición (~1.7% por minuto) más 1% por árbol plantado de noche. El dinero va a Valor de reciclaje, más ayudantes y árboles. A la hora del Renacer el ingreso ronda los $2.400/min.
4. **Ciclos 2–4: un bioma nuevo por ciclo.** Cada bioma paga más (×1.8, ×3, ×5) y sus metas son más bajas, así que el ciclo se acorta (40 → 34 → 29 min) aunque se empiece de cero. Los talentos (voluntarios y capital inicial, ingresos, bolsa) hacen que el arranque sea cada vez más rápido.
5. **Ciclos 5+: optimización.** Con los cuatro biomas restaurados se renace en el Pastizal. El ciclo se estabiliza en ~26 min, limitado por la reaparición y los 50 árboles. El árbol de talentos (111 Semillas) se completa hacia las 4 h 20 min (ciclo 9).

Por qué el ciclo no se acorta más: la restauración depende de la basura que aparece. Lo que el jugador puede acelerar con dinero son los árboles (hasta 50% del camino). Es a propósito: el Renacer es un ritmo de ~25–50 minutos, no un clic.

## Números grandes

El dinero es `float` de doble precisión (hasta ~1e308). Se muestra con `Economy.format_number`: `999`, `1.23K`, `4.56M`, `7.89B`, … hasta `Dc` (1e33) y luego notación científica (`1.50e40`).

## Pendiente

- **Semillas después del árbol completo.** Desde las ~4 h 20 min las Semillas se acumulan sin uso (~30 por ciclo). Hace falta un sumidero: más talentos, un segundo nivel de prestigio o un bono por Semilla sin gastar (con cuidado de que no domine).
- **Calibrar con jugadores reales.** El modelo del jugador (velocidad efectiva, 75% de eficiencia) es una estimación; conviene medir en una partida real cuántos residuos por minuto junta alguien nuevo y ajustar `PLAYER_EFFICIENCY`.
- **Offline:** la simulación es de juego continuo. El progreso offline (ecoturismo, ayudantes y compost al 80%, tope 8 h) no se incluyó en la curva.
