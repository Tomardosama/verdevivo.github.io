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
value_multiplier = 1.25 ^ nivel de "Valor de reciclaje" × (1 + talentos y especies en %)
```

La recompensa de cada residuo ya incluye el `reward_multiplier` de la zona donde estaba (×1.5 en la segunda zona, ×2 en la tercera), y ×5 si es raro.

Antes era `× (1 + nivel)`: +100% por nivel con precios lineales, lo que rompía la economía después de unos pocos niveles.

**Restauración:** `residuos recogidos en el ciclo / trash_target` (jugador + automatización), con tope en 100%.

**Reaparición de residuos:** cada `intervalo` segundos aparece uno nuevo en una zona desbloqueada (elegida por `spawn_weight`), si hay menos de `max_active` en el mundo:

```
intervalo = lerp(interval_at_0, interval_at_100, restauración)   → 3 s al 0%, 10 s al 100%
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
- **Compostadora:** cada residuo depositado (por el jugador o un ayudante) suma 1 unidad de material (tope `stock_cap`). Procesa `nivel × units_per_second_per_level` unidades/s y cada una vale `value_per_unit × value_multiplier`.

**Plantar árboles (noche, tecla T):** el árbol `n` cuesta `planting.base_cost × planting.growth^n`; cada uno sube el ingreso por restauración un `bonus_per_planted_tree` (3%).

**Progreso offline:** al volver se cuentan como máximo `offline_cap_hours` (8 h + 1 h por nivel de *Bitácora de campo*):

```
ganado = (ingreso por restauración + voluntarios/drones) × segundos × offline_efficiency (80% base, tope 100%)
       + material de compost procesable en ese tiempo × valor × offline_efficiency
```

Si pasaron menos de `offline.min_seconds` (60 s) no se muestra el panel.

**Renacer del bioma** (reemplaza al prestigio con premio en dinero): con el bioma al 100% se elige un bioma desbloqueado y se renace en él.

```
Semillas = max(min_seeds, floor(√(dinero ganado en el ciclo / seed_divisor) × seed_multiplier × seed_multiplier del bioma))
```

Con `seed_divisor` = 100: $2.500 en el ciclo → 5 Semillas; $10.000 → 10.

- **Se reinicia:** dinero (arranca en `starting_money`), mejoras y automatización (salvo los voluntarios de *Convocatoria*), residuos, zonas, compost y árboles plantados.
- **Se conserva:** Semillas, talentos, especies avistadas y fotografiadas, logros, biomas y estadísticas.

Restaurar un bioma desbloquea el siguiente (`biomes.json`).

**Talentos:** cada rango cuesta lo que indica `costs[rango]` y algunos piden otro talento antes. Hay 20 talentos en 3 ramas, con 111 Semillas en total para completar el árbol.

**Biomas:**

| Bioma | Residuos | Valor | Semillas | Mecánica |
|---|---|---|---|---|
| Bosque templado | 48 | ×1 | ×1 | — |
| Humedal · Bañados del Este | 56 | ×1.8 | ×1.25 | Lo que flota avanza con la corriente (`speed`). |
| Costa atlántica | 60 | ×3 | ×1.5 | Cada `interval` s la marea deja `amount` residuos en la orilla. |
| Pastizal y quebradas | 64 | ×5 | ×2 | Cada `interval` s una ráfaga empuja `push` m los residuos livianos. |

**Zonas:** la primera está abierta; la segunda (35%) tiene una barrera de troncos y la tercera (70%) un alambrado. Las barreras bloquean el paso y se hunden al llegar al hito (o al empezar el ciclo, con *Corredor biológico*). Los ayudantes no recogen en zonas cerradas.

**Especies:** 10 por bioma. Al avistarlas (por % de restauración) aparecen en el mundo; fotografiarlas con **F** completa su ficha y activa su bonus permanente (+5% ingresos, +0.2 m/s, +1% crítico, +2% offline, +5% Semillas…).

## Valores actuales

| Mejora | Coste base | Crecimiento | Máx. | Efecto por nivel |
|---|---|---|---|---|
| Velocidad | 40 | 1.15 | 15 | +0.7 m/s caminando, +0.9 m/s corriendo |
| Capacidad de bolsa | 55 | 1.17 | — | +2 residuos |
| Valor de reciclaje | 70 | 1.20 | — | ×1.25 al ingreso |
| Alcance de recolección | 45 | 1.14 | 10 | +1 m |
| Duración del turno | 60 | 1.16 | 10 | +30 s de día |
| Bitácora de campo | 300 | 1.18 | 16 | +1 h de progreso offline |

| Automatización | Coste base | Crecimiento | Máx. | Se desbloquea |
|---|---|---|---|---|
| Voluntarios | 150 | 1.15 | 20 | desde el inicio |
| Drones de recolección | 2500 | 1.18 | 12 | 50% de restauración |
| Compostadora | 400 | 1.16 | — | 20 residuos recogidos en total |

Una bolsa base (5 residuos, recompensa media 7.75) vale unos $39 sin mejoras.

## Números grandes

El dinero es `float` de doble precisión (hasta ~1e308). Se muestra con `Economy.format_number`: `999`, `1.23K`, `4.56M`, `7.89B`, … hasta `Dc` (1e33) y luego notación científica (`1.50e40`).

## Pendiente

- La curva completa (primer Renacer a los 45–60 min, siempre una compra a menos de 2 min) se ajusta en la Fase 4 con `tools/simulate_economy.gd`.
- Una simulación del primer ciclo recogiendo solo el lote inicial da unos $900 y 3 Semillas; con ayudantes y más tiempo de juego sube. A calibrar con el simulador.
