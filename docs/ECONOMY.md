# Economía de TRush

Todos los números de balance viven en `data/`. Este documento explica qué significa cada uno y cómo se combinan. El código que los aplica está en `scripts/autoload/economy.gd`.

## Archivos

| Archivo | Contenido |
|---|---|
| `data/balance/economy.json` | Stats base del jugador, duración de día y noche, radio de la estación, premio de prestigio, intervalo de autoguardado, modos de compra. |
| `data/upgrades/upgrades.json` | Mejoras: coste base, crecimiento, nivel máximo, efectos y cómo se muestran. |
| `data/automation/automation.json` | Voluntarios, drones y compostadora: coste, crecimiento, condición de desbloqueo y parámetros de trabajo. |
| `data/waste/waste_types.json` | Tipos de residuo: recompensa, espacio en la bolsa y aspecto. |
| `data/biomes/temperate_forest.json` | Cantidad de residuos (`trash_target`), semillas de generación, zonas (y dónde reaparece basura), ritmo de reaparición y archivo de especies. |
| `data/species/temperate_forest.json` | Especies y el % de restauración que las atrae. |
| `data/achievements/achievements.json` | Logros, su condición y su id para Steam. |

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

**Stats** (velocidad, bolsa, alcance, turno, multiplicador de reciclaje):

```
stat = (base + Σ efectos "add" × nivel) × Π (efecto "mult" ^ nivel)
```

**Ingreso por depósito:**

```
ingreso = Σ recompensa de cada residuo en la bolsa × value_multiplier
value_multiplier = 1.25 ^ nivel de "Valor de reciclaje"
```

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

**Recolección manual:** recoger antes de `window_seconds` desde la última recogida sube el combo: `multiplicador = min(1 + step × (combo − 1), max_multiplier)` → ×1.1, ×1.2… hasta ×2. Además hay `critical.chance` (8%) de crítico ×3.

**Automatización:** todo tiene precio exponencial como las mejoras.

- **Voluntarios / drones:** cada nivel suma un ayudante visible. Producción estimada:
  `min(niveles × capacidad / estimated_trip_seconds, residuos que aparecen por segundo) × recompensa media × value_multiplier`.
  Todos los ayudantes compiten por la misma basura, así que la oferta pone un techo.
- **Compostadora:** cada residuo depositado (por el jugador o un ayudante) suma 1 unidad de material (tope `stock_cap`). Procesa `nivel × units_per_second_per_level` unidades/s y cada una vale `value_per_unit × value_multiplier`.

**Plantar árboles (noche, tecla T):** el árbol `n` cuesta `planting.base_cost × planting.growth^n`; cada uno sube el ingreso por restauración un `bonus_per_planted_tree` (3%).

**Progreso offline:** al volver se cuentan como máximo `offline_cap_hours` (8 h + 1 h por nivel de *Bitácora de campo*):

```
ganado = (ingreso por restauración + voluntarios/drones) × segundos × offline.efficiency (80%)
       + material de compost procesable en ese tiempo × valor × 80%
```

Si pasaron menos de `offline.min_seconds` (60 s) no se muestra el panel.

**Prestigio:** al llegar al 100% de restauración, el bioma vuelve a llenarse de residuos (nuevas posiciones con semilla `trash_seed + prestigios`) y se ganan `money_reward_per_prestige × número de prestigio`. Se conservan dinero, mejoras, especies, zonas y logros. (La Fase 3 lo reemplaza por Semillas y árbol de talentos.)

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

- La curva completa (primer prestigio a los 45–60 min, siempre una compra a menos de 2 min) se ajusta en la Fase 4 con `tools/simulate_economy.gd`.
