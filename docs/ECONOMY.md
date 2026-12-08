# Economía de TRush

Todos los números de balance viven en `data/`. Este documento explica qué significa cada uno y cómo se combinan. El código que los aplica está en `scripts/autoload/economy.gd`.

## Archivos

| Archivo | Contenido |
|---|---|
| `data/balance/economy.json` | Stats base del jugador, duración de día y noche, radio de la estación, premio de prestigio, intervalo de autoguardado, modos de compra. |
| `data/upgrades/upgrades.json` | Mejoras: coste base, crecimiento, nivel máximo, efectos y cómo se muestran. |
| `data/waste/waste_types.json` | Tipos de residuo: recompensa, espacio en la bolsa y aspecto. |
| `data/biomes/temperate_forest.json` | Cantidad de residuos (`trash_target`), semillas de generación, zonas y archivo de especies. |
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

**Prestigio:** al llegar al 100% de restauración, el bioma vuelve a llenarse de residuos (nuevas posiciones con semilla `trash_seed + prestigios`) y se ganan `money_reward_per_prestige × número de prestigio`. Se conservan dinero, mejoras, especies, zonas y logros. (La Fase 3 lo reemplaza por Semillas y árbol de talentos.)

## Valores actuales

| Mejora | Coste base | Crecimiento | Máx. | Efecto por nivel |
|---|---|---|---|---|
| Velocidad | 40 | 1.15 | 15 | +0.7 m/s caminando, +0.9 m/s corriendo |
| Capacidad de bolsa | 55 | 1.17 | — | +2 residuos |
| Valor de reciclaje | 70 | 1.20 | — | ×1.25 al ingreso |
| Alcance de recolección | 45 | 1.14 | 10 | +1 m |
| Duración del turno | 60 | 1.16 | 10 | +30 s de día |

Una bolsa base (5 residuos, recompensa media 7.75) vale unos $39 sin mejoras.

## Números grandes

El dinero es `float` de doble precisión (hasta ~1e308). Se muestra con `Economy.format_number`: `999`, `1.23K`, `4.56M`, `7.89B`, … hasta `Dc` (1e33) y luego notación científica (`1.50e40`).

## Pendiente

- La curva completa (primer prestigio a los 45–60 min, siempre una compra a menos de 2 min) se ajusta en la Fase 4 con `tools/simulate_economy.gd`.
