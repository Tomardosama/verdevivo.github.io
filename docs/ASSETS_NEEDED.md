# Assets necesarios

El juego hoy usa solo primitivas de Godot (cajas, esferas, cilindros) y colores definidos en `data/`. Esta es la lista de assets finales que hacen falta. Ninguno está en el repo: no se agregan binarios inventados.

Cuando llegue un asset, se referencia desde el JSON correspondiente (por ejemplo `"illustration"` en la especie o `"music"` en el bioma) y el código lo usa si existe, con la primitiva como respaldo.

## Música (una pista por bioma, en bucle)

Rutas ya declaradas en `data/biomes/*.json` → `music`:

| Archivo | Bioma | Ambiente sugerido |
|---|---|---|
| `assets/audio/music/temperate_forest.ogg` | Bosque templado | Guitarra criolla suave, pájaros de fondo |
| `assets/audio/music/wetland.ogg` | Humedal · Bañados del Este | Pads húmedos, ranas, chajá a lo lejos |
| `assets/audio/music/atlantic_coast.ogg` | Costa atlántica | Olas, viento, percusión liviana |
| `assets/audio/music/grassland.ogg` | Pastizal y quebradas | Viento, milonga lenta, tero |

El `AudioManager` que reproduce estas pistas llega en la Fase 4.

## Ilustraciones del bestiario (40)

Hoy la ficha muestra un recuadro con los dos colores de la especie. Hace falta una ilustración o foto con licencia por especie, 512×512 PNG, en `assets/bestiary/<id>.png`:

- **Bosque templado:** bird (hornero), benteveo, owl (lechuza de campanario), zorzal, comadreja, gato_montes, skunk (zorrillo), fox (zorro gris), bat (moloso), deer (venado de campo).
- **Humedal:** carpincho, garza_blanca, chaja, coipo, cisne_cuello_negro, espatula, rana_criolla, morrocoyo, lobito_rio, yacare.
- **Costa atlántica:** gaviota_cocinera, ostrero, lagartija_arena, cangrejo_siri, lobo_un_pelo, pinguino, tortuga_verde, lobo_fino, franciscana, ballena_franca.
- **Pastizal:** tero, perdiz_chica, lechucita, carancho, mulita, cardenal_amarillo, huron, pava_monte, gato_pajonal, nandu.

Si se usan fotos, cada una necesita su licencia y su crédito (por ejemplo, Creative Commons con atribución en `CREDITS.md`).

## Modelos 3D de fauna (opcional, reemplazan a los arquetipos)

Hoy cada especie se arma por arquetipo (`model` en `data/species/*.json`): bird, owl, bat, fox, deer, skunk, quadruped, wader, swan, reptile, turtle, frog, seal, cetacean, penguin, crab, armadillo. Un `.glb` low-poly por arquetipo, con animación de caminar o volar, ya mejoraría mucho. Lo ideal es uno por especie.

## Efectos de sonido

- Recoger residuo (normal, crítico y raro).
- Depositar en la estación.
- Comprar mejora y talento.
- Obturador de la cámara (foto).
- Barrera que se abre (troncos y alambrado).
- Marea que sube (costa) y ráfaga de viento (pastizal).
- Renacer del bioma.
- Logro desbloqueado.

## Vegetación y entorno

- Árbol nativo (coronilla, canelón, arrayán) para el bosque y para los árboles plantados.
- Juncos y totoras para el humedal.
- Palmera butiá para la costa.
- Espinillo y arbustos para el pastizal.
- Texturas de suelo (pasto, barro, arena) y de agua.

## Interfaz

- Fuente con buen soporte de tildes y de emoji, o íconos propios para 🌱 🏆 📷 ☀ ☾.
- Íconos de mejoras, automatización y talentos (64×64).
- Arte de logros para Steam (256×256, en color y en gris).
