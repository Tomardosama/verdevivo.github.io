# Checklist para publicar TRush en Steam

Lo que ya está hecho en el repositorio y lo que depende de vos. Marcá cada casilla a medida que avances.

## Ya preparado en el código

- [x] Capa `Platform` (`scripts/autoload/platform.gd`). El juego funciona igual con Steam y sin él (`--no-steam` lo fuerza).
- [x] Logros:
  - 43 logros, cada uno con su `steam_api_name`;
  - se desbloquean al momento;
  - al cargar la partida se vuelven a enviar los que se ganaron sin Steam.
- [x] Steam Cloud por API (Remote Storage):
  - sube `trush_save.json` como máximo cada 2 minutos y al salir;
  - al arrancar baja la copia de la nube si es más nueva.
- [x] Rich Presence: `steam_display` = `#Status_Menu` o `#Status_Playing`, con `biome` y `percent`. Las frases en inglés y español están en `docs/steam/rich_presence.vdf`.
- [x] Presets de exportación para Windows y Linux. La CI genera los builds con un tag `v*`.
- [x] La versión está en `project.godot` (`0.5.0`) y se ve en el menú.
- [x] Pantalla de carga.
- [x] Español e inglés completos.
- [x] Créditos para GodotSteam y Steamworks.

## 1. Cuenta y app en Steamworks (vos)

- [ ] Crear la cuenta de Steamworks: datos bancarios, impuestos, identidad.
- [ ] Pagar el Steam Direct fee (USD 100 por juego) y obtener el **App ID**.
- [ ] Poner el App ID en `data/platform/platform.json` → `steam.app_id`. Para desarrollo local alcanza con crear `steam_appid.txt` con el número junto al ejecutable; está en `.gitignore`.
- [ ] Mientras no haya App ID, probar con 480 (Spacewar). Los logros no van a coincidir, pero el inicio, la nube y la presencia sí se pueden probar.

## 2. GodotSteam (vos, unos minutos)

- [ ] Descargar la versión **GDExtension** de GodotSteam compatible con Godot 4.7 (godotsteam.com o la Asset Library del editor).
- [ ] Copiarla en `addons/godotsteam/`. No hace falta tocar código: `Platform` detecta el singleton `Steam` solo.
- [ ] Al abrir el juego desde Steam, el menú debe decir «v0.5.0 · Steam».
- [ ] Versión de GodotSteam: el backend soporta la firma vieja y la nueva de `steamInitEx`. Si Steam no inicia, revisá la consola: aparece «Platform: Steam no se inicializó (…)».
- [ ] Decidir si los binarios de GodotSteam se versionan en git o se instalan en cada máquina. Si se versionan, la CI los incluye en el export sin cambios.

## 3. Configuración en Steamworks (vos)

- [ ] **Logros:** cargar los 43 desde `docs/steam/achievements.csv`.
  - El API name, el nombre y la descripción tienen que coincidir.
  - Faltan los íconos: 256×256 px, uno en color (desbloqueado) y otro en gris (bloqueado) por logro.
  - El CSV se regenera con `python tools/steam_export.py`.
- [ ] **Steam Cloud:**
  - activarlo con una cuota de 1 MB y 4 archivos (el guardado pesa unos pocos KB);
  - no configurar Auto-Cloud para el mismo archivo, porque el juego ya usa la API.
- [ ] **Rich Presence:** subir `docs/steam/rich_presence.vdf` y verificarlo con el tester de Rich Presence de Steamworks.
- [ ] **Depots:** uno para Windows y otro para Linux. Las opciones de lanzamiento son `TRush.exe` y `TRush.x86_64`, cada uno con su `.pck` al lado.
- [ ] **Subir los builds** con SteamPipe (`steamcmd` + `app_build.vdf`), tomando los artifacts de la CI.
- [ ] **Steam Deck (opcional):** el mando ya funciona. Falta probar el texto a 1280×800 y pedir la verificación.

## 4. Página de la tienda (vos)

- [ ] **Nombre definitivo**, revisando que «TRush» no choque con otra marca.
- [ ] **Descripción:**
  - corta (≤ 300 caracteres) y larga, en español e inglés;
  - la base puede salir de las secciones «Cómo se juega» y «Contenido» del README.
- [ ] **Capturas:** al menos 5, en 1920×1080.
  - Sugeridas: bosque sucio y restaurado, bañado de noche con basura que brilla, costa con la marea, tienda con voluntarios y drones, panel de especies y talentos.
  - Antes de capturar, reemplazar las primitivas por los modelos de `docs/ASSETS_NEEDED.md`.
- [ ] **Tráiler** de 30 a 60 s:
  - abrir con el bioma sucio, después el ciclo recoger → reciclar → comprar, la automatización trabajando, la fauna que vuelve, el Renacer y el cambio de bioma;
  - cerrar con el logo y «Deseado / Wishlist».
- [ ] **Imágenes de la tienda** (tamaños actuales de Steam):

  | Imagen | Tamaño |
  |---|---|
  | Header capsule | 920×430 |
  | Small capsule | 462×174 |
  | Main capsule | 1232×706 |
  | Vertical capsule | 748×896 |
  | Page background | 1438×810 |
  | Library capsule | 600×900 |
  | Library hero | 3840×1240 |
  | Library logo | 1280×720, PNG transparente |
  | Ícono de la app | 184×184 |

- [ ] **Ícono del ejecutable:** `icon.ico` con 16, 32, 48 y 256 px, que va en `application/icon` del preset de Windows. Hoy se usa `icon.svg`.
- [ ] **Etiquetas:** Incremental, Idle, Clicker, Casual, Relaxing, Nature, First-Person, Simulation, Singleplayer, Educational.
- [ ] **Cuestionario de clasificación por edades** (IARC): sin violencia y sin compras dentro del juego.
- [ ] **Idiomas declarados:** español e inglés, en interfaz y subtítulos. No hay voces.
- [ ] **Requisitos mínimos:**
  - la base es GL Compatibility, que corre en GPUs con OpenGL 3.3;
  - medir en una PC modesta antes de declararlos.

## 5. Precio y lanzamiento (vos)

- [ ] **Precio:** los incrementales indie de alcance similar suelen salir entre USD 4,99 y 9,99.
  - Revisá el precio regional sugerido por Steam para Argentina, Uruguay y Brasil.
  - Lo decidís vos.
- [ ] **Descuento de lanzamiento** (10–20%) y fecha.
- [ ] **Página «Próximamente»:** publicarla al menos 2 semanas antes de pedir la revisión del lanzamiento. Ideal: varios meses, para juntar wishlists.
- [ ] **Steam Next Fest:** evaluar una demo, por ejemplo el primer bioma hasta el primer Renacer.
- [ ] **Revisión de Valve:** página y build tienen revisiones separadas, de unos días hábiles cada una.

## 6. Antes de pedir la revisión del build (vos y yo)

- [ ] **Jugar una partida completa en ventana:**
  - primer Renacer a los ~45–60 min;
  - que no haya esperas largas.
- [ ] **Probar en Windows y en Linux** (o en Steam Deck) los builds exportados por la CI.
- [ ] **Steam Cloud en dos PCs:** guardar en una, abrir en la otra y confirmar que baja la partida.
- [ ] **Logros:**
  - que aparezcan al momento;
  - que «Reiniciar estadísticas» en Steamworks permita volver a ganarlos.
- [ ] **Assets finales** (modelos, audio, música) y créditos actualizados.
- [ ] **Subir `config/version`** y crear el tag `vX.Y.Z` para que la CI exporte.
