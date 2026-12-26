# Decisiones de diseño — Garage TCG

- Nombre de la app: **Garage TCG**; en el lanzador de Android/iOS aparece **GARAGE TCG**. El identificador interno del paquete sigue siendo `garaje_tcg` para que las actualizaciones se instalen encima de la versión anterior.

## Plataforma y datos
- Flutter + Riverpod + **Drift (SQLite)**. Isar/Hive descartados por estar casi abandonados; los datos son relacionales y las estadísticas son agregaciones SQL.
- 100 % local, sin servidor. Preparado para sincronización futura: IDs UUID v7, `createdAt/updatedAt`, borrado lógico `deletedAt`.
- **Los matches son la única fuente de verdad.** Las estadísticas de jugador, mazo y ranking se calculan por consulta. Al cerrar temporada se congelan en `ranking_snapshots` y `deck_snapshots`.
- Cada match guarda el mazo de cada lado, así las estadísticas de un mazo no dependen del jugador.
- Solo **Yu-Gi-Oh!** por ahora (campo `game = 'ygo'` listo para otros juegos).

## Diseño visual
- App siempre en modo oscuro: fondo negro `#000000`, acento verde neón `#8CF04C` (puerta del logo), verdes medios `#5FB86A` / `#3E7A4E` para bordes y marcos, texto verde claro `#C9F7B4` y secundario `#7FA886`.
- Brillos ("glow") verdes en títulos, logo y tarjetas destacadas. Derrota en rojo suave `#FF5C5C` y empate en ámbar `#E6C84F` para que los resultados se distingan.
- Icono y pantalla de carga: logo sobre negro.
- Fuente única **Inter** (OFL) empaquetada en `assets/fonts`, recortada a caracteres latinos (~70 KB por peso): se ve igual en cualquier teléfono.
- Toda eliminación pide confirmación (jugador, torneo, inscripción, fusión de mazos, resultado de un match, drop).

## Perfil de jugador
- Datos personales: nickname, nombre, Konami/COSSY ID, teléfono, notas (BD v3 añade `konami_id` y `phone`).
- Todo lo demás se calcula desde los matches: historial (torneo, fase, rival, mazos, marcador visto desde el jugador, V/D/E), mazos usados (torneos con ese mazo, PJ, V/D/E, WR%, última vez) y totales (títulos = 1º en torneos terminados). El BYE aparece en el historial pero no cuenta como partida.

## Torneo
- **Matches al mejor de 3** (gana quien llega a 2 juegos). Marcador `J1 - Empates - J2`, solo se aceptan: 2-0-0, 2-0-1, 0-0-2, 1-0-2 y 1-1-1 (empate del match). En Top Cut no se acepta 1-1-1. El BYE se registra 2-0-0. Se guardan los juegos (columnas `games1`, `gamesDraw`, `games2`) y el resultado del match se deriva del marcador.
- Rondas Swiss (1-15) y Top Cut (Sin Top / 4 / 8 / 16 / 32) se eligen al crear el torneo y se pueden ajustar solo durante la inscripción. **Al generar la ronda 1 quedan fijos.** La app solo muestra una sugerencia orientativa; nunca cambia la configuración por su cuenta. Al empezar se comprueba que haya jugadores suficientes para el Top elegido.
- Swiss: V=3, E=1, D=0. El BYE cuenta como victoria. Desempates: OMW% (piso 33 %) → OOMW% → GW% (% de juegos ganados propio, piso 33 %; el BYE cuenta 2-0).
- Rondas sugeridas (valor por defecto): ceil(log2 N), mínimo 3.
- Top Cut según asistencia: **menos de 15 jugadores → Top 4** (mínimo 6 jugadores); 15+ → Top 8; 24+ → Top 16; 48+ → Top 32. Se siembra 1 vs N según el Swiss (el 1 y el 2 solo se cruzan en la final). Los jugadores retirados no entran al Top.
- Pairings: ronda 1 aleatoria; después por puntos, con orden aleatorio dentro de cada grupo de puntos. Backtracking sin repetir rivales; solo se repite rival si es imposible evitarlo. El BYE va al jugador con menos puntos que aún no haya tenido BYE.
- En el Top Cut no hay empates: cada match necesita un ganador.
- **Doble derrota** (solo Swiss): si se acaba el tiempo y el match no terminó, el organizador marca la casilla "Doble derrota" y queda 0-0-0 con derrota para los dos (0 puntos, cuenta como partida jugada y como rival enfrentado). No es automática. Se guarda como `result = doubleLoss`.
- **Tiempo por ronda**: 45 min por defecto, configurable de 5 a 120 (de 5 en 5) al crear el torneo o durante la inscripción; al generar la ronda 1 queda fijo (BD v4: `tournaments.round_minutes`). En la ronda actual se inicia el reloj a mano ("Iniciar tiempo"), se puede reiniciar o detener; se guarda la hora de inicio (`rounds.timer_started_at`), así sigue bien aunque se cierre la app. Al llegar a 0 avisa (vibración, sonido y mensaje) y muestra el tiempo extra; nunca pone resultados.
- **3º/4º se decide con una partida por el 3er puesto.**
- Posiciones 5-8, 9-16, … se ordenan por standing Swiss dentro de su tramo.

## Ranking trimestral
- Temporada = trimestre natural.
- Escala escalonada +100 por nivel (editable en la BD, tabla `points_scale_entries`):
  - Top 4: 400 / 300 / 200 / 100
  - Top 8: 500 / 400 / 300 / 200 / 5-8: 100
  - Top 16: 600 / 500 / 400 / 300 / 5-8: 200 / 9-16: 100
  - Top 32: 700 / 600 / 500 / 400 / 5-8: 300 / 9-16: 200 / 17-32: 100
- **Fuera del Top Cut: 0 puntos.**
- Desempates: puntos, mejor posición, winrate, menos torneos.
- Tabla con: #, jugador, puntos, último mazo, PJ, V, D, E, WR%, torneos y mejor posición. Solo cuentan torneos terminados; PJ excluye BYE.
- Se puede consultar cualquier temporada (selector en el título), no solo la actual.
- **Exportación** (ranking y tier list): una sola imagen PNG compartida como foto, ajustada al máximo de WhatsApp HD (≈3900 px por el lado largo; hay que tocar "HD" en WhatsApp). El **ranking** sale con la tabla completa en una sola columna, de arriba abajo (sin repartir en columnas); si es muy larga la imagen pasa de 3900 px (mínimo 1,5× de densidad, tope 8000 px por límite de la GPU). La **tier list** se exporta como un póster parecido a las tier lists de referencia: fondo oscuro con textura, título grande "»»» TIER LIST" con la marca y la temporada, y un tablero redondeado con una fila por tier (etiqueta de color a la izquierda, imágenes cuadradas de los mazos con su nombre a la derecha, 10 por línea, por puesto), sin la tabla. (Se probó enviarla como documento, pero no se veía bien en el teléfono del que la recibe.)
## Puntuación de mazos (tier list)
Konami no publica fórmula de tier list (sus "Deck Breakdown" de YCS solo cuentan mazos por fase); se usa el criterio de la comunidad (Master Duel Meta / Duel Links Meta: Power = tops recientes) adaptado a nuestros torneos:
- **Power** = Σ puntos de cada piloto en el Top: Campeón 8 · Finalista 6 · 3º-4º 4 · Top 8 2 · Top 16 (o Top 32) 1 · fuera del Top 0. En torneos sin Top Cut cuentan como Top los 4 primeros.
- **Presencia** = inscripciones con el mazo ÷ inscripciones (con mazo) de la temporada.
- **Conversión** = entradas al Top ÷ inscripciones con el mazo.
- **Tier** relativo al mejor Power de la temporada: S ≥ 70 %, A ≥ 40 %, B ≥ 15 %, C el resto (> 0); **Rogue/Local** = Power 0 (sin Top).
- Orden y desempates: Power → Conversión → Presencia → nombre.
- Pestaña **Mazos** = tabla de la temporada: #, tier, mazo, Power, Presencia, Conversión, uso, jugadores distintos, entradas al Top, títulos, mejor posición, PJ, V, D, E, WR% y V en Top (informativas). Solo torneos terminados; la doble derrota cuenta como derrota para ambos mazos.
- (Hasta oct-2026 se usaba Score = PP × (0.5 + WRp); se cambió a petición de Lachy por el criterio de tops.)
- Se muestra la tier list (filas S/A/B/C/Rogue) y la tabla; al exportar solo sale la tier list en imagen (ver Exportación). El **texto y el color** de la etiqueta de cada tier se editan tocándola en la pantalla de Mazos (paleta o código de color); se guardan en el teléfono (SharedPreferences) y se usan en pantalla, en la tabla y en la imagen. Por defecto: S rojo, A naranja, B amarillo, C verde, Rogue/Local morado (tonos apagados).
- **Catálogo de mazos**: 163 mazos: los 55 de https://edisonformat.net/decks (competitivos, rogue y casual) y 96 más de https://formatlibrary.com/deck-gallery/edison (categoría "Más mazos"), más **Jinzo OTK** y los mazos de los Torneos #1 y #2 · T4 2026 añadidos a mano. Alias que se fusionan solos al abrir: "Hybrid" → Hybrid Blackwing, "Dark Jinzo OTK" → Jinzo OTK. En "Gestionar mazos" hay buscador. Imágenes **circulares**: el arte de la carta más representativa de cada mazo; los mazos que combinan dos arquetipos llevan media imagen de cada uno. Los de Edison que no están en Format Library usan el frente de su caja. Todos vienen dentro de la app con su imagen (`assets/decks/*.webp`, `deck_catalog.dart`) y se cargan en la BD al abrir (BD v5: `decks.image_path`). Al asignar mazo se abre una cuadrícula con imágenes, búsqueda y filtro por categoría; un mazo que no esté se añade con nombre y foto opcional de la galería. En la tier list aparece la imagen cuadrada de cada mazo con su nombre encima, ordenada por puesto. Las fotos propias no viajan en la copia de seguridad.
- Crear, renombrar y fusionar mazos pasa a "Gestionar mazos" (botón en la barra de Mazos).

## Licencias (offline)
- Ver `docs/LICENCIAS.md`. Firma Ed25519: la app lleva la clave pública (`lib/core/license/license_config.dart`); el administrador firma con la privada desde el **Modo administrador** del móvil (7 toques en la versión, en Ajustes) o con `tools/generador_licencias.html` en el PC.
- Licencia ligada al código del teléfono (hash de ANDROID_ID) con vencimiento por meses (1 mes en adelante). Aviso diario 7 días antes. Al vencer, pantalla de bloqueo con el código, introducir licencia y exportar datos.
- Protección contra atrasar la fecha (última fecha vista, tolerancia 36 h).
- Sin clave pública configurada la app no pide licencia (modo desarrollo).
- Sin servidor no hay desactivación remota: el control es la duración de la licencia.

## Copias de seguridad
- Exportar/importar toda la BD en un archivo `.gtcg` (importar = **integrar**, ver abajo): cabecera + SQLite (VACUUM INTO) comprimido + sello HMAC-SHA256 con clave interna. Solo se aceptan archivos exportados por la app (de cualquier teléfono); se detectan archivos dañados.
- Importar INTEGRA los datos (ver "Importar = integrar"). Antes se guarda una copia automática (las 5 últimas) para poder deshacer. Una copia de una versión anterior de la BD se actualiza sola; una de una versión más nueva se rechaza.
- La licencia NO va en la copia (está fuera de la BD).

## Pendiente de confirmar
- Torneos de menos de 6 jugadores: no tienen Top Cut, así que no dan puntos de ranking.

## Bloqueo de capturas de pantalla
- Android `FLAG_SECURE` en toda la app: no se pueden hacer capturas ni grabar la pantalla (sale en negro, también en "apps recientes"). Exportar ranking/tier list sigue funcionando (la imagen la genera la app).
- Activo por defecto. Solo se desactiva desde **Modo administrador → Seguridad**, con la clave desbloqueada con el PIN; vale para ese teléfono (preferencia `screen_protection_off`, la lee MainActivity al arrancar). No evita fotos con otra cámara.

## Modo administrador solo en el teléfono del organizador
- Solo aparece (Ajustes → Administrador) y solo se puede abrir en los teléfonos de `lib/core/license/admin_devices.dart` (código de teléfono de Ajustes → Licencia; hoy solo el de Lachy, QT4Q-G5NW-BHMW-BJY4). Se quitó el desbloqueo tocando 7 veces la versión.
- Si el administrador cambia de teléfono o lo restablece de fábrica, hay que añadir el código nuevo y compilar. Con ello, el interruptor de capturas también queda solo en su teléfono.

## Importar = integrar (no reemplazar)
- Importar un `.gtcg` ya no borra los datos del teléfono (`backup_merge.dart`): la copia se migra al esquema actual, se adjunta (`ATTACH`) y se integra en una transacción.
- **Torneos**: el de la copia reemplaza al del teléfono con el mismo nombre (sin distinguir mayúsculas/espacios) o el mismo id, con rondas, partidas, inscripciones y puntos; los demás se añaden; los que solo están en el teléfono se quedan. Los torneos borrados en la copia se ignoran.
- **Jugadores** por id o apodo (se completan datos vacíos), **mazos** por id o nombre, **temporadas** por año y trimestre. La escala de puntos y los ajustes del teléfono no se tocan. Las fotos de otro teléfono no viajan.
- Antes se guarda una copia automática. "Deshacer una importación" sí REEMPLAZA todo por la copia automática elegida.

## Mejoras Fase 1 (análisis de octubre 2026)
- **Top Cut con drops**: si al terminar el Swiss quedan menos jugadores activos que el Top elegido, el cuadro se reduce al mayor que se pueda llenar (Top 8 con 7 activos → Top 4; con 3 → final directa; con 1 → sin Top) y se guarda ese tamaño en el torneo. El botón de avanzar avisa antes. La línea de corte de la clasificación cuenta solo jugadores activos.
- **Resultado de un toque**: botones 2-0 · 2-1 · Empate · 1-2 · 0-2 (leídos desde el jugador de la izquierda) y, en Swiss, ID y Doble derrota. Cada toque guarda al instante, sin aviso (se quitó el "Deshacer": el aviso tapaba la pantalla demasiado tiempo). Para corregir: tocar otro botón o "Borrar resultado".
- **ID (empate intencional)**: se guarda como empate 0-0-0: 1 punto cada uno y no cuenta juegos (no altera el GW%). Solo en Swiss.
- **Compartir**: "Compartir ronda" (pestaña Rondas) y "Compartir" (Clasificación), como texto para WhatsApp (ganador en negrita) o como imagen.
- **Licencia**: no se puede activar con la fecha anterior a la emisión. Volver a pegar la misma licencia (o una más vieja) ya no quita el bloqueo de fecha atrasada; solo una licencia nueva y recién emitida lo quita. La última fecha vista nunca retrocede. Limitación: borrar los datos de la app borra también esa fecha (sin servidor no se puede evitar del todo).
- **Firma**: en el servidor de compilación (CI=true) la compilación falla si faltan los secretos de firma, en vez de firmar con la clave de debug (cambiaría el código de todos los teléfonos y las licencias dejarían de valer). En la PC sigue el respaldo con la clave de debug.
- **Copia de Android desactivada** (`allowBackup=false` y reglas de extracción): los datos y la licencia no viajan solos a la nube de Google ni a otro teléfono; las copias se hacen con `.gtcg`.

## Mejoras Fase 2
- **Corregir rondas cerradas**: mientras el torneo esté en el Swiss se pueden cambiar los resultados de rondas Swiss anteriores (la clasificación se recalcula; los cruces ya hechos no cambian). En una ronda cerrada no se puede dejar un resultado pendiente. Al iniciar el Top Cut el Swiss queda fijo. Con el torneo terminado no se cambia nada.
- **Deshacer ronda** (botón al final de la ronda actual): borra cruces y resultados de la ronda actual y reabre la anterior. Desde la 1ª ronda del Top Cut vuelve al Swiss (se borran las posiciones Swiss guardadas); desde la ronda 1 vuelve a la inscripción. No se puede en un torneo terminado. Si el Top se había reducido por drops, queda el tamaño reducido.
- **Importar con vista previa**: antes de integrar se muestra cada torneo de la copia y qué se hará (Añadir / Reemplazar / No importar), editable:
  - Mismo torneo (mismo id) o mismo nombre y misma fecha → Reemplazar, salvo que el del teléfono tenga cambios más recientes (se mira la última modificación del torneo, sus rondas, partidas e inscripciones) → No importar, con aviso.
  - Mismo nombre y otra fecha → Añadir como otro torneo (se puede elegir reemplazar).
  - Borrado en este teléfono → No importar (se puede restaurar). Temporada cerrada en el teléfono → No se importa.
  - Jugadores y mazos borrados en la copia también se traen (si tienen partidas), sin reactivar nada borrado o fusionado en el teléfono. Una temporada nueva entra activa.
- **Cerrar temporada** (pantalla Ranking): exige que todos sus torneos estén terminados; guarda la foto del ranking de jugadores y de la tabla de mazos. El ranking de una temporada cerrada sale de la foto (no cambia aunque se renombre un jugador). Sus torneos quedan bloqueados (no se editan, borran ni se crean torneos en esas fechas). Se reabre desde **Modo administrador → Temporadas cerradas** (borra la foto). La **tier list** también: al cerrar se guarda su foto (Power, Presencia, Conversión, tier, pilotos, V/D/E) y en una temporada cerrada se muestra y exporta la foto, aunque después se renombre o fusione un mazo (la imagen sí es la actual del mazo). Al reabrir vuelve a calcularse en vivo.
- **Pruebas** con SQLite real (`backup_merge_test`, `tournament_flow_test`); si el equipo no tiene SQLite nativo se omiten sin fallar.

## Mejoras Fase 3
- **Código quitado** (no se usaba): exportación PDF (`pdf_export.dart`, paquete `pdf`, fuentes `assets/fonts/pdf/`, tablas PDF de ranking y tier list), el canal Android `garage_tcg/share` con `DocumentShareProvider` (y su `document_share_paths.xml`, el `provider` del manifiesto y `core-ktx`), `ExportFormat` y el recurso `logo_dark` del paquete de la app (el archivo se queda: lo usa la pantalla de carga).
- **PIN de administrador**: tras 5 fallos seguidos se bloquea 15 min, luego 30 min, 1 h, 2 h… hasta 24 h; se reinicia al acertar. **Importar clave privada** solo acepta la que corresponde a la clave pública de la app; si la app ya tiene clave pública no se pueden crear claves nuevas.
- **Botón de avanzar** con texto: "Generar ronda N", "Iniciar Top N", "Siguiente ronda del Top", "Finalizar torneo".
- **Versión** 0.2.0 (el número de compilación lo pone GitHub Actions). Fijar la versión de Flutter en el workflow queda a mano (la carpeta `.github` no se toca desde aquí).

## Mejoras Fase 4
- **Penalizaciones** (solo registro, esquema v6, tabla `penalties`): Aviso, Game loss, Match loss, Descalificación, con motivo opcional y la ronda. Se ponen desde el icono de mazo/martillo de cada jugador en la pestaña Jugadores del torneo (una vez empezado), se listan arriba de esa pestaña (se pueden quitar) y en la ficha del jugador. No cambian resultados: eso se hace a mano (resultado o Drop). Viajan en las copias.
- **Inscripción tardía** (columna `tournament_players.late_rounds`): durante el Swiss, mientras queden rondas por generar, "Inscribir tarde". Cada ronda ya generada cuenta como derrota 0-2 sin rival (0 puntos; no cuenta como rival para el OMW% de nadie). Entra a emparejarse en la siguiente ronda. Puede elegir mazo después. Al deshacer rondas se recortan sus rondas perdidas.
- **Cambiar cruces** (ronda Swiss actual): "Cambiar cruces" → tocar un jugador y otro de otra mesa para intercambiarlos (el mazo va con el jugador; también con el BYE). Solo mesas sin resultado. Avisa si se repite un cruce o alguien recibe un segundo BYE, pero lo permite.
- **Mazos → Enfrentamientos**: matriz mazo contra mazo de la temporada (los 12 primeros de la tier list con partidas; victorias-derrotas(-empates) del mazo de la fila, Swiss y Top, torneos terminados; espejos en la diagonal).
- **Ficha de mazo** (tocar un mazo en la tabla o en la matriz): Power, Presencia, Conversión, inscripciones, pilotos, tops, títulos, partidas; cada torneo con su piloto, puesto y Power aportado; y sus enfrentamientos. La ficha de jugador ya tenía mazos usados e historial; ahora también sus penalizaciones.
- **Borrado lógico**: al borrar un torneo, sus puntos de ranking se marcan como borrados (no se eliminan); al cerrar/reabrir temporada, la foto anterior también. Siguen eliminándose de verdad las rondas al "Deshacer ronda" (la ronda N se vuelve a crear con el mismo número) y lo que reemplaza una importación.
- **Rutas de imagen relativas**: las fotos propias de los mazos se guardan como `docs:deck_images/…` (relativas a la carpeta de la app); las rutas absolutas antiguas se convierten solas al abrir la app, y si una ruta antigua no existe se busca el archivo por su nombre.

## Listas de mazos · Paso 1 (base de cartas e imágenes)
- **Base de cartas** `assets/cards/edison_cards.json`: cartas legales en Edison según YGOPRODeck (`format=edison`), nombre en inglés, tipo, copias permitidas por la banlist (`ban_edison`; correcciones en `tools/cards/banlist_edison.txt`) y códigos de ilustraciones alternativas. La genera `tools/cards/build_card_db.py` en un **repositorio público aparte, `garaje-tcg-cartas`** (así el código de la app sigue privado), con el workflow `tools/cards/cartas.yml`; se descarga de `https://lachy97.github.io/garaje-tcg-cartas/edison_cards.json` y se copia a `assets/cards/`. Pasos en `tools/cards/LEEME.md`. Hasta entonces la app trae una base vacía.
- **Imágenes**: el mismo workflow las baja una vez de YGOPRODeck (≈10 por segundo, sin enlazarlas directo) y las publica en GitHub Pages `lachy97.github.io/garaje-tcg-cartas` (se descartó Cloudflare: más pasos). `s/{código}.jpg` carta pequeña, `a/{código}.jpg` ilustración recortada. La app prueba los servidores en orden, comprueba que la respuesta sea un JPEG y guarda cada imagen en el teléfono la primera vez.
- **Permiso INTERNET** en Android: solo para estas imágenes; el resto de la app sigue sin conexión.
- **Ajustes → Cartas**: cuántas cartas hay, "Probar descarga de imágenes" (tiempo de cada servidor) y borrar las imágenes guardadas.

## Inscripción: último mazo y cover
- Al inscribir (normal o tardía), cada jugador aparece con su **último mazo**: el de su inscripción en el torneo empezado más reciente por fecha (sin contar el actual, los torneos en inscripción ni los borrados; si en el último no tenía mazo, vale el anterior). Se cambia con el icono de mazo antes de inscribir, o tocando al jugador ya inscrito mientras el torneo esté en inscripción.
- **Cover pagado** (esquema v7, `tournament_players.paid`): casilla "Cover" en cada inscrito, se puede marcar en cualquier momento (no con la temporada cerrada). Arriba se cuenta cuántos faltan por pagar. Al generar la ronda 1 se avisa de los que no tienen mazo o no han pagado, pero no impide empezar. Reinscribir a alguien no borra su pago. Viaja en las copias .gtcg.

## Resumen del torneo (pestaña Resumen)
- Con el torneo **terminado** aparece la pestaña **Resumen**:
  - **Metagame**: dona con un sector por mazo (jugadores que lo usaron, % del total; los inscritos sin mazo cuentan como "Sin mazo") y la leyenda completa. Colores fijos por orden de uso (16 colores; desde el 17º, gris). Arriba, la línea "Metagame" con los 3 más jugados y "+N".
  - **Participantes**: puesto final, jugador, récord de todo el torneo (Swiss y Top Cut; BYE = victoria; doble derrota = derrota; cada ronda perdida por inscripción tardía = derrota), % de victorias y mazo. Franja verde para el Top Cut. Tocar un jugador abre su ficha.
- **Exportar** (imagen para WhatsApp HD): "Participantes" con el diseño de tabla de la app y la línea de metagame; "Metagame" como póster (fondo con textura, título METAGAME, dona y leyenda en dos columnas).

## Dona con imágenes, cruces de la ronda 1 y mazo editable
- **Dona del metagame con imágenes**: cada sector se rellena con la imagen del mazo (si un mazo no tiene imagen, con un color). Los mazos que jugó **un solo jugador** se juntan en un sector **OTROS** con su propia imagen (`assets/export/otros.webp`). La leyenda lista los mazos con imagen, jugadores y %, y debajo de OTROS los nombres de los mazos que lo forman. Las etiquetas de los participantes y la línea "Metagame" muestran la imagen del mazo en vez de un color.
- **Ronda 1 con cruces definidos**: al generar la ronda 1 se elige "Al azar" o "Definir cruces". En esa pantalla se toca un jugador y luego su rival (con número impar se puede dar el BYE a mano). Las mesas definidas van primero (mesa 1, 2…); el resto se empareja al azar y, si queda uno suelto, recibe el BYE. Solo en la ronda 1; las siguientes siguen siendo Swiss.
- **Mazo editable siempre**: el mazo de un inscrito se cambia tocándolo en Jugadores en cualquier fase, también con el torneo terminado (no con la temporada cerrada). Se actualiza también en todos sus matches de ese torneo, así la tier list, la matriz de enfrentamientos y el resumen quedan coherentes.

## Ficha del jugador: enfrentamientos por rival
- Nueva tabla **Enfrentamientos por rival** (debajo de "Mazos usados"): por cada jugador contra el que ha jugado, partidas, victorias, derrotas, empates y % de victorias, sumando todos los torneos (Swiss y Top Cut). No cuentan los BYE ni las partidas sin resultado; la doble derrota cuenta como derrota.
- Orden: más partidas primero; a igualdad, el enfrentamiento más reciente. Se ven 10 y "Ver todos" despliega el resto. Franja verde si le gana más veces, roja si pierde más. Tocar un rival abre su ficha.

## Listas de mazos del Top 4 (pasos 2–4)
- **Dónde**: torneo terminado → pestaña **Resumen** → "Listas del Top 4". Cada jugador del 1º al 4º muestra "Ver lista" o "Subir lista". Sin roles todavía: lo hace quien usa la app (organizador o administrador).
- **Cargar**: importar un **.ydk** (icono de subir; las ilustraciones alternativas se convierten al código principal y las cartas que no son de Edison se avisan y se quitan) o **a mano** con el buscador (nombre en inglés; cada toque añade una copia al Main o al Side; las del Extra Deck van solas al Extra). En cada carta: + / −, mantener pulsado para moverla de sección, y la **estrella** para elegir la carta principal.
- **Avisos** (no impiden guardar): Main 40–60, Extra y Side ≤15, más de 3 copias, prohibidas/limitadas/semilimitadas de Edison, cartas del Extra en el Main y al revés, falta elegir la carta principal.
- **Datos** (esquema **v8**, tabla `deck_lists`): una lista por jugador y torneo; Main/Extra/Side como códigos separados por comas (una entrada por copia) y la carta principal. Viajan en las copias .gtcg (se integran con su torneo).
- **Ver**: cuadrícula por sección con ×N, carta principal y avisos. Menú: editar, **compartir .ydk**, borrar.
- **Imagen exportada** (una por jugador, 1600 px de ancho): logo, puesto, torneo, jugador, mazo y fecha; Main/Extra/Side con una imagen por copia (10 por fila); a la derecha la ilustración de la carta principal sobre un fondo del **tono opuesto** a su color medio (oscuro si la ilustración es clara, claro si es oscura) con borde verde neón. Las cartas sin imagen (sin conexión) salen con su nombre.
- Pendiente (paso 5): mostrar las listas en la ficha del mazo y del jugador.

## Imagen de la lista: dos modelos (v9)
- Al exportar se elige el modelo:
  - **Clásico** (vertical, 1080 px, como los carteles de torneos de Edison): ilustración de **fondo** desenfocada; la **principal** arriba a la izquierda y la **secundaria** abajo a la izquierda, fundiéndose con el fondo; título GARAGE TCG, torneo y fecha; puesto en dorado ("CAMPEÓN" / "Nº LUGAR"), jugador y mazo; MAIN en panel morado (una imagen por carta con el número de copias), SIDE en panel turquesa y EXTRA en panel naranja (una imagen por copia); al pie "LUGAR · Garage TCG" y el logo.
  - **Contraste** (horizontal, 1600 px): fondo en degradado del color que contrasta con la principal (ya no negro) y la ilustración principal grande a la derecha, sin marco, fundiéndose con el fondo; la lista a la izquierda.
- Las 3 imágenes (principal, secundaria, fondo) las elige quien sube la lista entre las cartas de la lista ("Imágenes para exportar" en el editor). Sin elegir: secundaria = primer monstruo del Extra/Main distinto de la principal; fondo = la principal.
- Esquema **v9**: `deck_lists.background_card` y `secondary_card`.
- **Ajustes (31/10)**: Clásico → Main con una imagen por copia y sin número de copias; columna izquierda dividida en dos mitades (imagen 1 arriba, imagen 2 abajo) que la llenan entera y se funden hacia la derecha; el fondo (imagen 3) solo detrás de la lista, más difuminado. Contraste → la ilustración 1 ocupa todo el alto del lado derecho; el lado de la lista lleva un fondo del **mismo tono** que la ilustración (oscuro, texto blanco). En el editor, las imágenes se llaman 1 · Arriba izq., 2 · Abajo izq. y 3 · Fondo, con un esquema de los dos modelos.
- **Formato (31/10)**: al exportar una lista se elige **Actual** (Clásico vertical 1080 px / Contraste horizontal 1600 px, alto según la lista) o **16:9** (1920 × 1080 fijo, ambos modelos). En 16:9 el tamaño de las cartas se calcula para que quepan Main, Side y Extra completos.

## Cambios 02/11
- **Ronda 1: mesa de cada cruce definido**: en "Definir cruces" se toca "Mesa N" de una pareja y se elige el número (o "Automática"). Las parejas sin mesa elegida y las que se emparejan al azar ocupan las mesas libres más bajas. No se puede repetir mesa.
- **Resumen en 3 apartados**: **Puntos** (solo los que suman puntos de ranking), **Top y metagame** (listas del Top 4 y la dona; selector **Todos / Top N** para ver solo el metagame del Top Cut; al exportar se elige **con o sin leyenda**; sin leyenda la dona sale más grande) y **Participantes** (tabla #, jugador, mazo, récord, win %).
- **Ficha del jugador en 3 pestañas**: **Resumen** (datos, estadísticas, mazos usados, penalizaciones), **Rivales** (enfrentamientos por rival) e **Historial** (partidas por torneo).
- **Matriz de enfrentamientos**: la columna de nombres y la fila de imágenes quedan fijas al desplazarse; ahora muestra hasta 20 mazos.
- **Datos**: Torneo 01/11, ronda 5 mesa 6: Cacharro 2-0 a Lachy Lawton (antes al revés). Solo el resultado de la partida; puestos finales y puntos de ranking del torneo sin cambios.

## Imagen de la lista: diseño único (02/11)
- Se deja **un solo diseño** (se quitan los modelos Clásico y Contraste): base del Contraste (fondo en degradado del tono de la ilustración principal; la ilustración ocupa todo el alto del lado derecho) y, en la zona de la lista, las letras y paneles del Clásico: GARAGE TCG + torneo · fecha, puesto en dorado, jugador, "MAZO" y el mazo; MAIN (morado, 10 por fila), SIDE (turquesa) y EXTRA (naranja), una imagen por copia.
- Abajo a la derecha: **GARAGE TCG · EDISON FORMAT**. Ya no sale el nombre de la carta principal.
- Formatos: **Actual** (1600 px de ancho, alto según la lista) o **16:9** (1920 × 1080; el Main se ajusta para que quepa).
- En el editor solo se elige la **imagen principal** (las columnas de imagen secundaria y fondo de la v9 se conservan pero no se usan).

## Clasificación vs. resultado real (v10) · 02/11
- **Clasificación** del torneo: solo la tabla Swiss (el resultado final con puntos está en Resumen → Puntos).
- Nuevas columnas `matches.standings_result` y `standings_games1/draw/2` (esquema **v10**): un resultado que cuenta **solo para el torneo** (puntos y desempates Swiss, cruces siguientes, siembra del Top y récord del Resumen) cuando el organizador decide mantener uno distinto del real. Las estadísticas de jugadores (ficha, rivales) y de mazos (matriz, fichas) usan siempre el resultado real. En la tarjeta de la partida sale "En la clasificación del torneo cuenta: …".
- Caso aplicado al actualizar a v10 (automático): Torneo 01/11, ronda 5, mesa 6 — real: Cacharro 2-0; clasificación: Lachy Lawton 2-0.
- **Dona del Top Cut**: cada mazo con su propio sector, sin agrupar en OTROS.

## Correcciones 09/11
- **Tablas**: todas las filas llevan la franja de color de la izquierda (transparente si no hay color), así el Top 8 del ranking queda alineado con el resto.
- **Ranking**: un solo botón de compartir (arriba). El selector de temporada está siempre disponible para ver temporadas anteriores.
- **Mazos**: compartir la tier list desde la barra superior (ya no al final). Tier list y enfrentamientos por temporada, con la opción **Histórico · todas las temporadas**.
- **Torneo terminado**: solo se ve el Resumen; para corregir jugadores, rondas o clasificación, botón **Editar torneo** (⚙) en la barra y **Listo** para volver.
- **Resumen**: tres pestañas con icono — **Participantes** (con la columna **Pts** de ranking; desaparece la pestaña Puntos y la tarjeta de metagame), **Deck Breakdown** (Todos / Top N) y **Listas** (de todo el Top Cut; sin Top Cut, los 4 primeros).
- **Imagen del Deck Breakdown**: título "TOURNAMENT DECK BREAKDOWN" o "TOP CUT DECK BREAKDOWN", siempre en una línea.
- **Ficha del jugador**: filtro de temporada (todas o cada temporada en la que jugó) para estadísticas, mazos, rivales e historial.
- **Un solo término: "Compartir"** para las imágenes (la copia de seguridad sigue siendo "Exportar base de datos", porque es un archivo).
- **Tamaños de letra** de la app reducidos a una escala fija: 11 · 12 · 14 · 16 · 20 · 24 (las imágenes compartidas mantienen los suyos).

## Correcciones 09/11 (2)
- **Compartir una lista**: un solo botón de compartir con tres opciones: **Imagen · Actual**, **Imagen · 16:9** y **Archivo .ydk** (ya no está aparte en el menú ⋮).
- **Listas del Top Cut**: botón **Compartir todas** (o "Compartir N de M" si faltan listas por subir) que comparte de una vez todas las listas subidas, como imágenes (en el formato elegido) o como archivos .ydk.
- **Rondas**: el tiempo de la ronda en juego queda **fijo arriba**; los cruces se desplazan por debajo.

## Cuentas y roles · preparación (09/11)
Primer paso del plan online: la app ya tiene cuentas, roles y permisos, con un **servidor simulado dentro del teléfono**. Cuando exista el servidor (Cloudflare Workers + D1, tras una prueba de conexión) solo se cambia la implementación de `AuthApi` en `lib/core/auth/auth_providers.dart`.
- **Decidido**: los jueces **no necesitan licencia** (usan la del organizador del torneo). **Lo propio es gratis**: sin licencia el jugador ve su ficha y sus torneos (abiertos y terminados), el ranking y la tier list. La licencia da las estadísticas de todos los mazos (tabla de mazos, matriz, ficha de cada mazo) y, al organizador, llevar torneos.
- **Sin cuenta = modo local**: el teléfono funciona exactamente como hasta ahora (todo permitido). La pantalla de licencia sigue igual para todos.
- **Cuenta** (Ajustes → Cuenta): usuario único (3–20, letras sin tilde, números, `.` `_`, sin distinguir mayúsculas), Gmail obligatorio y único, apodo, teléfono opcional, contraseña (≥ 8 con letras y números). Código de 6 dígitos al Gmail, válido 15 min, 5 intentos por código, 3 códigos por hora y 60 s entre códigos. Inicio de sesión con usuario o Gmail; sesión de 30 días que funciona sin conexión. Olvidé / cambiar contraseña con código al Gmail (cierra las demás sesiones).
- **Simulación**: los correos no se envían; el código aparece en un recuadro amarillo "Servidor de prueba". Las cuentas viven en `auth_sim.json` (carpeta de soporte de la app, fuera de las copias .gtcg). La primera cuenta creada en el teléfono del administrador es **Administrador**; las demás empiezan como **Jugador**.
- **Administrador** (Ajustes → Cuenta → Cuentas y roles): cambiar rol, vincular la cuenta con su ficha de jugador (una ficha por cuenta), confirmar el Gmail a mano. **Ver la app como** Organizador / Juez / Jugador para probar qué ve cada rol (aviso amarillo arriba con "Volver").
- **Permisos aplicados** (`lib/core/auth/permissions.dart`, con tests): pestaña Jugadores solo para el administrador (los demás ven **Mi ficha**); fichas ajenas bloqueadas; tabla de mazos, matriz y ficha de mazo con licencia; crear/eliminar/editar torneos, gestionar mazos, editar tiers y subir/editar listas solo organizador con licencia o administrador; copias .gtcg para administrador y organizadores; quien no lleva torneos ve solo aquellos en los que está inscrito (terminados: solo el Resumen; en juego: aviso de que llegarán en vivo con el servidor).
- Por ahora todos los torneos del teléfono cuentan como del organizador que lo usa (no hay torneos de otros hasta la sincronización). Jueces por torneo, preinscripción y sincronización: fases siguientes.

## Servidor de cuentas (09/11)
- Carpeta **`server/`**: Cloudflare Workers + D1 en JavaScript sin dependencias (solo `wrangler` para publicar). Guía paso a paso en `server/LEEME.md` (cuenta de Cloudflare, Node.js, base D1, publicar, fase 0, Brevo). Pruebas con `npm test` (Node 22, simulan D1 con SQLite).
- Sin conexión los torneos siguen funcionando; los cambios esperan en la cola.
- Publicación **desde el PC** con `npm run deploy`. Remitente de los códigos: un **Gmail nuevo del club** verificado en Brevo.
- Administrador: la cuenta registrada con el Gmail guardado en el secreto `ADMIN_EMAIL`. Sin Brevo configurado el servidor queda en **modo de pruebas** (`DEV_CODES = "1"`): devuelve el código y la app lo muestra; pasar a `"0"` antes de abrir el registro a los jugadores.
- Seguridad: PBKDF2-SHA256 100.000 iteraciones, tokens y códigos guardados como hash, 10 inicios fallidos cada 15 min.
- App: `lib/core/auth/server_config.dart` (`kServerUrl`; vacía = servidor simulado) y `HttpAuthApi`. **Ajustes → Servidor**: a qué servidor está conectada y **Probar conexión** (también con una dirección escrita a mano, para la fase 0 sin recompilar). Sin conexión la sesión guardada sigue valiendo; al abrir la app se actualizan rol y ficha.

## Sincronización · fase 2 (10/11)
- El teléfono del organizador **sube** sus datos al servidor; el servidor es la copia principal. Los torneos se siguen jugando con la base local, sin conexión.
- **Cola automática**: disparadores de SQLite (`lib/core/sync/sync_schema.dart`, se instalan al abrir la base; sin cambiar la versión del esquema) apuntan en `sync_outbox` cada fila insertada, cambiada o borrada de las 13 tablas. Así cualquier cambio (pantallas, importar .gtcg, deshacer ronda…) se sube sin tocar cada consulta.
- **Subida** (`SyncController`): cada 30 s, al volver a la app y al salir, en lotes de 200 filas (fila completa en JSON tal como está en SQLite; borrado = marca de borrado). La primera vez que una cuenta sube desde un teléfono se pone en cola todo.
- **Servidor** (`server/src/sync.js`, tabla `sync_rows`, migración `0002_sync.sql`): solo organizadores y administrador suben; gana el cambio más reciente; una fila solo la cambia quien la subió primero (o el administrador). `/v1/sync/pull` (por número de llegada) y `/v1/sync/status` quedan listos para la fase 3 (bajar datos a los jugadores según permisos) y para restaurar.
- **Ajustes → Sincronización**: pendientes, última subida, "Sincronizar ahora" y "Volver a subir todo".
- Límites conocidos: las fotos propias de jugadores y mazos no se suben (solo su ruta). "Volver a subir todo" marca las filas con la hora actual (si se usa desde un teléfono con datos viejos, pisaría datos más nuevos del servidor). Por ahora solo un teléfono organizador (el de Lachy).

## Fase 0: resultado (10/11)
- `https://garage-tcg-api.garagetcg.workers.dev/v1/health` responde. Se sigue con Cloudflare. Los torneos siguen funcionando sin conexión y los cambios esperan en la cola hasta que vuelva.
- La app avisa "El servidor no responde. Revisa la conexión" cuando no llega.

## Fase 3: app del jugador (10/11)
- **Sin licencia con cuenta**: los jugadores y jueces que inician sesión entran a la app sin licencia (lo suyo es gratis). La pantalla de licencia tiene ahora "¿Eres jugador? Iniciar sesión / Crear cuenta". Sin cuenta, o con cuenta de organizador, sigue haciendo falta la licencia.
- **Bajar datos** (teléfonos de jugadores y jueces): cada 30 s, al volver a la app y en Ajustes → Sincronización ("Actualizar ahora", "Volver a bajar todo"). Se guardan en la base local, así se ven sin conexión y las pantallas de siempre funcionan igual (ranking, tier list, Mi ficha, torneos).
- **Qué baja** (`/v1/sync/pull` filtra en el servidor, migración `0003_pull_filters.sql`): catálogo de mazos, temporadas, escalas de puntos, fotos de ranking y tier list; torneos **terminados** completos (hacen falta para calcular ranking y tier list) y los **en juego donde está inscrito**; de los demás jugadores **solo el apodo** (sin nombre, teléfono, Konami ID ni notas); solo **sus** penalizaciones. Cuando un torneo pasa a ser visible (termina o lo inscriben) llega entero.
- Decisión práctica: los resultados de los torneos terminados llegan a todos los teléfonos porque el ranking y la tier list (gratis) se calculan con ellos; la app solo deja ver la ficha propia. Los datos personales nunca salen del servidor.
- **Torneo en juego en el teléfono del jugador**: pestañas Rondas (con el tiempo de la ronda) y Clasificación, solo consulta (sin reportar, avanzar ni cambiar cruces).
- Lo que llega del servidor no se vuelve a poner en la cola de subida (los disparadores se saltan mientras hay la marca `applying`).
- Si el administrador vincula la ficha más tarde, el teléfono vuelve a bajar todo.

## Correos: SendPulse (10/11)
- Se usa **SendPulse** como alternativa a Brevo: SMTP API con OAuth (ID + Secret), HTML en base64, token de 1 h guardado en el Worker y reintento si vence. Secretos `SENDPULSE_ID`, `SENDPULSE_SECRET`, `MAIL_FROM`. Brevo sigue como alternativa (`BREVO_API_KEY`). Guía: `server/LEEME.md`, paso 9.

## Correos: Gmail del club + aprobación del administrador (10/11)
- SendPulse sin dominio propio solo deja enviar en modo prueba (50 correos, remitente de ellos) y no se quiere usar el dominio de la otra cuenta. Se envía **desde el Gmail del club por SMTP** (`server/src/smtp.js`, sockets TCP de Workers, TLS en el puerto 465, AUTH con **contraseña de aplicación**). Secretos `GMAIL_USER` y `GMAIL_APP_PASSWORD`. Orden: Gmail → SendPulse → Brevo.
- **Aprobación del administrador como respaldo**: si el correo no sale, la cuenta se crea igual (`mailFailed`) y la app lo dice; el administrador la confirma en Cuentas y roles ("Confirmar Gmail a mano") y el jugador entra con "Ya me la confirmaron: entrar". Para contraseña olvidada, "Código para cambiar la contraseña" en Cuentas y roles da un código de 15 min para mandarlo por WhatsApp; el jugador usa "Olvidé mi contraseña → Ya tengo un código".

## Ficha del mazo como la del jugador (11/11)
- La ficha de cada mazo tiene 4 pestañas y selector de temporada (o histórico): **Resumen** (Power, tier, presencia, conversión; partidas, V-D-E, winrate total, Swiss y Top Cut, torneos; **mejor y peor piloto** y **mejor y peor enfrentamiento**), **Pilotos** (cada jugador con el mazo: torneos, PJ, V-D-E, WR, Tops, mejor puesto), **Rivales** (récord contra cada mazo y contra cada jugador) e **Historial** (torneos con puesto y Power, y todas las partidas).
- Reglas: winrate = victorias ÷ partidas (empates no ganan); los totales del mazo y los enfrentamientos **no cuentan espejos** (se muestran aparte); las cifras de cada piloto **sí** los cuentan. Mejor/peor piloto y enfrentamiento: con **al menos 3 partidas** (si ningún piloto llega, entre todos). Sigue requiriendo licencia (estadísticas de mazos).
- Correo: **Ajustes → Servidor → Enviarme un correo de prueba** (solo administrador) muestra el error exacto del envío.

## Auditoría de diseño (11/11)
- Ver `docs/DISENO_UX.md`: avisos de error legibles, estados de error/carga sin parpadeo, icono de sincronización y "arrastrar para sincronizar", Torneos agrupados por estado y cabecera compacta, crear torneo con botón fijo y sugerencias aplicables, buscador de inscritos, vibración al marcar resultado, borrar jugador desde menú, Ajustes reordenado (Servidor solo administración).

## Logo nuevo y modo claro/oscuro (11/11)
- **Logo**: redibujado a partir de las imágenes del club manteniendo el diseño (casa con puerta de garaje, GARAGE, — TCG —). Un solo PNG blanco que la app tiñe (blanco en oscuro, casi negro en claro). Icono de la app y pantalla de inicio regenerados.
- **Modo de color**: Ajustes → Apariencia: Sistema (por defecto), Claro u Oscuro; se guarda en el teléfono. Los colores de la app (`AppColors`) dependen de la paleta activa; al cambiar se redibuja todo sin perder el estado.
- Las **imágenes compartidas** (ranking, tier list, torneos, informes, listas) se dibujan **siempre en oscuro**, para que se vean iguales en WhatsApp.
- **Deshacer** al borrar jugador o torneo; **bienvenida** una vez por cuenta de jugador/juez; **destacados** en la ficha del jugador. Pendiente: primera columna fija, letra grande, pantalla encendida y Semantics (ver `docs/DISENO_UX.md`).

## Tablas, letra grande, pantalla encendida y accesibilidad (11/11)
- Tablas con **columnas fijas** (hasta la del nombre) al desplazar en horizontal.
- **Letra del sistema** limitada a 130 % en toda la app; las tablas ensanchan sus columnas con ese factor.
- **Pantalla encendida** mientras corre el tiempo de ronda, solo en el teléfono que lleva el torneo (no en los de solo consulta). Nueva dependencia: `wakelock_plus`.
- **Semantics** en botones de resultado, tarjetas de mesa y filas de tablas.

## Importar la ronda 1 desde texto (11/11)
- Complementa "Compartir ronda → Texto": se pegan los cruces (el mismo texto de WhatsApp o una lista a mano: `Mesa 1: Ana vs Luis`, `3. Ana vs Luis`, `BYE: Pedro`; título, marcadores y asteriscos se ignoran) y se reconocen los apodos de los inscritos (sin importar mayúsculas ni tildes; también el nombre completo).
- **Solo ronda 1**. Dónde: al generar la ronda 1 (botón "Importar texto", además de "Definir cruces" y "Al azar"), en la pantalla de cruces de la ronda 1 (botón de pegar arriba) y, si la ronda 1 ya está generada y **sin resultados**, "Importar cruces desde texto" en la propia ronda (deshace y vuelve a generar en una sola operación; el tiempo de ronda se reinicia).
- Siempre se revisa antes de generar: los cruces importados aparecen como "definidos" y se pueden quitar o cambiar; los inscritos que no estén en el texto se emparejan al azar. Avisos: nombres no inscritos, jugadores repetidos, mesas repetidas o inexistentes (toman otra libre), más de un BYE o BYE con número par.
- Código: `lib/features/tournaments/domain/round_import.dart` (Dart puro, `test/round_import_test.dart`), `TournamentService.replaceFirstRound`.

## Acceso solo con cuenta y espaciado de botones (11/11)
- **La app solo se usa con sesión iniciada** (decisión del 11/11, reemplaza al "Continuar sin cuenta"): sin sesión solo se ve la pantalla de inicio (**Iniciar sesión** / **Crear cuenta**); no se puede navegar a nada más. Al cerrar sesión se vuelve ahí. Iniciar sesión o crear cuenta necesita conexión; la sesión se guarda en el teléfono (30 días) y funciona sin conexión. Después de la sesión sigue la licencia: organizadores y administrador la necesitan, jugadores y jueces no. La pantalla de licencia tiene "Cerrar sesión" para entrar con otra cuenta. Código: `lib/features/account/start_screen.dart` (`StartGate` envuelve a `LicenseGate`).
- Botones apilados con separación de 10 dp (Ajustes → Servidor, administrador, y en todos los diálogos cuando los botones no caben en una fila). El aviso de "Generar ronda 1" muestra las tres opciones (Al azar, Definir cruces, Importar texto) en vertical, a todo el ancho y con una línea de explicación.

## Sesión que se renueva sola y mejoras de uso (11/11)
- **Sesión deslizante**: `GET /v1/me` renueva la sesión (30 días desde ese momento) y devuelve `expiresAt`. La app lo llama al abrirse y al volver a ella (como mucho una vez por hora) si hay conexión. Así nadie se queda fuera en medio de un torneo: solo hay que volver a iniciar sesión si se pasan 30 días seguidos sin abrir la app con conexión. Necesita volver a desplegar el servidor (`npm run deploy`); con el servidor anterior la app sigue funcionando (sin renovar).
- **Iniciar sesión**: recuerda el último usuario o Gmail del teléfono y pone el cursor en la contraseña; teclado de correo sin autocorrección, "siguiente" pasa a la contraseña y "listo" entra; botón de mostrar/ocultar contraseña con nombre para lector de pantalla. El aviso de "sin conexión" dice qué revisar.
- **Botón atrás** en la pantalla principal: en Ranking, Mazos o Jugadores vuelve a Torneos; en Torneos hay que pulsarlo dos veces seguidas para salir ("Pulsa atrás otra vez para salir"), para no cerrar la app sin querer durante un torneo.

## Inscripción desde la app (11/11)
- El organizador la abre por torneo en **Jugadores → Inscripción desde la app** (solo en inscripción, con servidor). Elige **A mano** (acepta o rechaza cada solicitud, con motivo opcional) o **Se aceptan solas** (las cuentas con ficha vinculada quedan aceptadas al momento; las que no tienen ficha esperan a que el organizador elija o cree su ficha). Esquema local v11: `tournaments.online_registration` y `auto_accept`.
- El jugador ve en **Torneos → Inscripción abierta** los torneos abiertos (lista que da el servidor, así no se ven abiertos torneos que ya cerraron), pide plaza eligiendo su mazo (sale el último que usó), puede cambiar el mazo mientras está pendiente, cancelar o borrarse, y volver a pedir si lo rechazan.
- La inscripción de verdad la crea **el teléfono del organizador** (dueño del torneo): al aceptar a mano, al momento; las aceptadas solas, en la siguiente sincronización (cada 30 s con la app abierta). Las bajas de jugadores ya inscritos también se aplican ahí. El servidor solo guarda las solicitudes (tabla `registrations`, migración `0004_registrations.sql`, `npm run db:inscripcion`).
- Aceptar a una cuenta sin ficha la **vincula** a la ficha elegida (si esa ficha no es de otra cuenta).
- Los torneos en inscripción con la inscripción desde la app abierta bajan a los teléfonos de los jugadores (con los inscritos, solo apodos).
- Se cierra sola al generar la ronda 1. El cover se sigue marcando a mano.

## Decisiones de privacidad y roles (11/11)
- **Ficha pública**: los jugadores verán la ficha pública de otros (apodo, torneos, mazos, winrate), sin datos personales (pendiente: tanda 5).
- **Teléfono**: lo ven el administrador y el organizador.
- **Listas de mazo**: de todo el Top Cut; el organizador elige si se ven al momento, solo el arquetipo o al terminar (pendiente: tanda 4).
- **Juez por torneo**: todas las partidas y penalizaciones de ese torneo, sin teléfonos ni cover (pendiente: tanda 3).
- **Sesión obligatoria**; más adelante, una web pública con datos de la comunidad.
- **Servidor (hecho)**: a jugadores y jueces ya no les llegan el **cover pagado** ni las **notas del organizador**. Los **organizadores** ya no reciben todo: sus torneos completos (cover, notas, penalizaciones de todos), los datos de los jugadores (también el teléfono) y del resto lo mismo que un jugador. El administrador sigue recibiendo todo.
- Pendiente (tanda 5): que los jugadores sin licencia reciban el ranking y la tier list ya calculados en vez de todas las partidas.

## Tanda 1 de mejoras (11/11)
- **Mi mesa ahora** (Torneos, arriba): para quien tenga ficha vinculada y esté en un torneo en juego: ronda, mesa, rival, su mazo, resultado y tiempo que queda; toca para abrir el torneo.
- **Pantalla para proyectar** (icono de TV en la barra del torneo en juego, organizador): cruces y clasificación en letra grande, reloj, columnas según el ancho; cambia sola cada 20 s o con un toque; pantalla completa y sin apagarse.
- **Cupo y lista de espera** en la inscripción desde la app (esquema v12, `tournaments.capacity`, 0 = sin límite): con el cupo lleno (inscritos + aceptadas + pendientes) las solicitudes nuevas van a la lista de espera con su puesto; al liberarse plazas suben por orden de llegada (aceptadas solas o pendientes, según el modo). Aceptar a mano con el cupo lleno pide aumentarlo o rechazar a alguien.

## Compilación: Flutter fijo en 3.47 (11/11)
- Flutter 3.50 exige AGP 9.1.1+ y Gradle 9.3.1+; el proyecto usa AGP 8.11.1 + Gradle 8.14.3 (y Kotlin 2.2.20). Saltarse la comprobación no basta: el plugin de Flutter 3.50 usa la API de AGP 9 y falla con AGP 8. El workflow fija `flutter-version: 3.47.x`. Pasar a AGP 9 / Gradle 9 queda como migración aparte cuando Flutter resuelva los fallos abiertos (flutter#192167, #192111).

## Tanda 2: resultados, juez y drop desde el móvil (12/11)
- **Reportar resultado**: en "Mi mesa ahora", el jugador elige su resultado (Gané 2-0, Gané 2-1, Empate 1-1-1 —no en Top Cut—, Perdí 1-2, Perdí 0-2). El rival ve "X reportó: ganas/pierdes…" y **confirma** o dice **no es correcto**. Si los dos reportan lo mismo, queda confirmado; si no, queda **en disputa** para el juez/organizador.
- Los **confirmados** los pone solo el teléfono del organizador al sincronizar (si la mesa sigue sin resultado). Los demás se ven en **Avisos de los jugadores** (ronda actual): "Poner 2-1" para aplicarlo, o "Descartar". El resultado que ponga el organizador a mano siempre manda.
- **Llamar al juez** (con nota opcional) y **drop** desde el móvil. El drop se aplica solo al sincronizar (desde la ronda actual); la llamada al juez se marca "Atendido".
- Servidor: tabla `play_actions` (migración `0005_play.sql`, `npm run db:mesa`), rutas `/v1/play/*`.

## Tanda 3: check-in y jueces por torneo (12/11)
- **Check-in** (Jugadores del torneo, en inscripción): interruptor + código de 4 caracteres (sin 0/O ni 1/I; "Nuevo código" lo cambia). El jugador lo escribe en Torneos → Check-in; el organizador también puede marcarlo a mano en cada inscrito. Al generar la ronda 1, si hay inscritos sin check-in: **Quitarlos** / **Jugar con todos**. El código no llega a los teléfonos de los jugadores.
- **Jueces por torneo** (Jugadores → Jueces → Gestionar): cuentas con rol Juez u Organizador. El juez ve el torneo entero (partidas y penalizaciones de todos, sin cover, notas ni teléfonos) y tiene **Vista de sala** (icono de mazo en la barra): mesa por mesa, **poner resultado** (también doble derrota; lo que pone el juez manda), **tiempo extra** por mesa (total en minutos) y **penalización** (jugador, tipo, motivo). También ve y atiende los avisos de los jugadores.
- Todo lo que hacen el juez y el check-in lo aplica el teléfono del organizador al sincronizar. El tiempo extra se ve en la mesa del jugador y en la tarjeta de la mesa ("+5 MIN").
- Esquema local v13: `tournaments.check_in`, `checkin_code`; `tournament_players.checked_in`; `matches.extra_minutes`. Servidor: `tournament_staff` y columnas nuevas en `play_actions` (migración `0006_judges.sql`, `npm run db:jueces`).

## Tanda 4: listas de mazo del Top Cut y su visibilidad (12/11)
- Las listas ya eran de todo el Top Cut (el resumen usa el tamaño del Top; sin Top, el Top 4). Ahora también se pueden subir **mientras se juega el Top Cut**: icono de cartas en la barra del torneo (organizador) → "Listas del Top Cut".
- **Quién ve las listas** (icono de ojo en "Listas del Top", organizador; esquema v14 `tournaments.list_visibility`): **en cuanto se suben** (por defecto), **solo el mazo, sin las cartas**, o **al terminar el torneo**. Lo aplica el servidor: a jugadores y jueces de otros torneos no les llegan las listas ocultas; el organizador y los jueces de ese torneo las ven siempre. Si se pasa de "abiertas" a otra opción, quien ya las bajó las conserva.
- Para los jugadores, las listas no publicadas salen como "Sin publicar".

## Tanda 5: ficha pública (12/11)
- Todos (con sesión) ven la **ficha pública** de cualquier jugador: apodo, torneos, mazos, winrate, destacados y rivales. Los **datos personales** (nombre, Konami ID, teléfono, notas) y las **penalizaciones** solo los ven el propio jugador, el administrador y los organizadores (`Permissions.canSeePersonalData`). El servidor ya no envía esos datos a los jugadores.
- Se llega a una ficha tocando una fila del **ranking**, de la **clasificación** de un torneo, de los participantes del resumen, o desde rivales y mazos.
- **Ranking ya calculado (privacidad #4)**: con la ficha pública, los resultados de los torneos terminados tienen que llegar a los teléfonos igual (de ellos salen torneos, mazos y winrate de cada ficha), así que mandar el ranking calculado no ocultaría nada más y obligaría a duplicar en el servidor el cálculo del ranking y de la tier list. Se queda como está: los jugadores sin licencia reciben esas partidas pero la app no les muestra las estadísticas de mazos.

## Tanda 6: avisos en el teléfono (12/11)
- **Sin Google (Firebase)**: los avisos los genera la propia app con `flutter_local_notifications` cada vez que sincroniza (cada 30 s con la app abierta o recién cerrada, y al volver a ella). Si Android cierra la app del todo, los avisos llegan al abrirla de nuevo. No hay avisos con la app cerrada del todo; para eso haría falta un servicio en segundo plano (más batería) o Google.
- **Jugador**: ronda nueva con su mesa y rival (o BYE), quedan 5 minutos, se acabó el tiempo, su rival reportó el resultado (para confirmar), y cambios en su inscripción (aceptada, rechazada, lista de espera).
- **Organizador y jueces**: llamadas al juez, resultados en disputa y solicitudes de inscripción nuevas.
- Cada aviso sale una sola vez (se recuerdan los últimos 400). **Ajustes → Avisos** los apaga. El permiso de Android 13+ se pide la primera vez que se entra a la app.
- Android: permiso `POST_NOTIFICATIONS` y *core library desugaring* (`desugar_jdk_libs` 2.1.4) en `android/app/build.gradle.kts`, que pide el plugin.

## Correcciones (13/11)
- **Torneo borrado seguía saliendo a los jugadores** en "Inscripción abierta": el borrado es lógico (`deleted_at` en la fila), y el servidor solo miraba su marca `deleted`. Ahora inscripciones y acciones de mesa ignoran también las filas con `deleted_at` (torneos, inscritos quitados). Las bajas de inscritos tampoco cuentan ya para el cupo ni para "ya inscrito".
- **Icono de los avisos**: silueta blanca de la casa del logo (`res/drawable-*/ic_notification.png`, tintada de verde), con `res/raw/keep.xml` para que la compilación de release no la quite.
- **Jugadores del torneo**: la cabecera, las tarjetas (inscripción desde la app, check-in, jueces, penalizaciones) y el buscador ya no quedan fijos; todo se desplaza junto con la lista de inscritos.

## Mejoras de estabilidad del torneo (14/11)
- **¿Me llegan los reportes?** En la ronda actual, el organizador ve "Sincronizado hace 12 s". En ámbar a partir de 1 min; en rojo a partir de 2 min o si hay error ("los reportes de los jugadores no te llegan"), con **Reintentar**.
- **Versión mínima de la app**: cada llamada envía `X-App-Build` (número de compilación de GitHub Actions; el prefijo de arquitectura de `--split-per-abi` se quita: 2045 y 1045 = 45). Si en el servidor se pone `MIN_APP_BUILD`, las versiones anteriores (o sin cabecera) reciben 426 `update_required` y la app muestra arriba, en rojo, "Hay una versión nueva…". La sesión no se cierra por eso. `/v1/health` no se bloquea.
- **Avisos con la app minimizada**: mientras el teléfono juega, lleva o arbitra un torneo en juego, un servicio en primer plano (`flutter_foreground_task`, tipo `dataSync`) con el aviso fijo "Torneo en curso" evita que Android congele la app; se quita solo cuando ya no hay torneos en juego. Ajustes → Avisos → "Avisar con la app minimizada durante el torneo" (activado por defecto). Si se cierra la app desde Recientes, se detiene como antes.

## Seguir un torneo desde otro teléfono (14/11)
- **Problema**: si el teléfono del organizador se queda sin batería o sin datos a mitad de torneo, todo se paraba (solo ese teléfono tenía el torneo y podía cambiarlo).
- **Un teléfono a cargo por torneo** (servidor 1.9.0, migración `0007_control.sql`, `npm run db:control`): cada teléfono tiene un identificador propio (`X-Device-Id`, nombre "Teléfono 3F2A" en `X-Device-Name`). El primero que sube un torneo lo lleva. El servidor **rechaza los cambios de cualquier otro teléfono** en ese torneo (`not_controller`), también los borrados. Las versiones viejas de la app (sin identificador) no se comprueban.
- **Los organizadores ahora también bajan** del servidor sus torneos y aquellos en los que son jueces (nada más). Así otro teléfono con la misma cuenta, o el del administrador, tiene el torneo al día. Al bajar, no se pisan los cambios propios que aún no se subieron.
- **Latido**: en cada sincronización, el teléfono avisa de que sigue llevando sus torneos en juego. Si un torneo lo lleva otro, aquí se abre **solo para consultar**, con un aviso: "Este torneo lo lleva Teléfono X, activo hace 3 min" y el botón **Tomar el control**. Tomarlo bloquea al otro teléfono; lo que este no llegó a subir se pierde (se avisa antes), y el otro teléfono baja todo de nuevo para quedarse con lo del servidor.
- Puede tomar el control el **organizador dueño** del torneo (desde otro teléfono) o el **administrador**. Las filas nuevas que crea el administrador en un torneo ajeno quedan a nombre del dueño, para que este pueda retomarlo después. Un torneo de otro organizador (por ser juez) sale siempre solo para consultar.
- Quién lleva cada torneo se guarda en el teléfono: sin conexión no se toma por propio un torneo que lleva otro.

## Copia de seguridad antes de cada torneo (14/11)
- **`npm run backup`** (en `server`): exporta la base D1 entera a `server/backups/garage-tcg_AAAA-MM-DD_HHMM.sql` y guarda al lado la **marca de Time Travel** de ese momento (`.marca.txt`). La carpeta `backups` tiene su propio `.gitignore`: nunca se sube a git (correos, teléfonos, cuentas).
- **Dos capas**: Time Travel de Cloudflare (volver a cualquier minuto de los últimos 7 días en el plan gratis, con la marca o una hora) y el `.sql` en el PC para más allá de 7 días o si se pierde la base. Pasos para restaurar en `server/LEEME.md` §17.
- **Tras restaurar, los teléfonos se recuperan solos**: si un teléfono pide cambios desde una secuencia mayor que la del servidor (la base volvió atrás), el servidor responde `reset` con `seq: 0` y el teléfono baja todo de nuevo (funciona con las versiones de la app ya instaladas). Los organizadores usan "Volver a subir todo" para devolver al servidor lo que se perdió.

## Rediseño tras la auditoría con capturas (14/11)
- Todas las propuestas de `DISENO_UX.md` §10 aplicadas (detalle allí). Solo cambia la presentación: la lógica del torneo, la sincronización y el esquema no se tocan.
- Rondas: mesas con resultado en una línea, filtro de pendientes y "Faltan N" en lugar de "Generar ronda" mientras falten resultados. Se mantiene el orden por número de mesa a propósito.
- "Cerrar temporada" queda en un menú y solo para organizadores/administración.
- Nuevas para jugadores: historial contra el rival, tarjeta "Tu torneo" para compartir, cuánto falta en el ranking y los últimos torneos terminados en su pantalla de Torneos.

## Una petición por ciclo de sincronización (14/11) — servidor 1.10.0
- **Problema (auditoría)**: cada 30 s un teléfono de jugador hacía unas 8 peticiones (jueces ×3, pull, avisos ×2, inscripciones ×2) y el organizador 12 o más. Con 32 jugadores, unas 185.000 en un torneo de 6 h, por encima de las 100.000/día del plan gratis de Workers. El piloto con 5 teléfonos no lo habría mostrado.
- **`POST /v1/poll`**: el teléfono manda la lista de consultas del ciclo (`gets`: pull, jueces, mis inscripciones, mis avisos por torneo, avisos y solicitudes del organizador, pendientes) y, si lleva torneos, el latido (`beat`). El servidor las resuelve por dentro (misma lógica y permisos que cada ruta, con la sesión leída una vez) y devuelve `{results: {ruta: {status, data}}, beat}`. Cuenta como **una** petición.
- **Caché de 25 s en la app** (`HttpAuthApi.request`): las consultas GET se contestan con lo que trajo el poll (también los errores). Cualquier cambio (reportar, confirmar, aceptar, check-in…) la borra, así nunca se ve un dato viejo tras una acción propia. Subir datos, el latido y el poll no la borran.
- **Intervalo adaptativo**: 30 s solo con un torneo en juego y la app abierta (60 s minimizada); con inscripción desde la app abierta, 60 s / 5 min; sin torneos, 2 min / 5 min. Arrastrar para actualizar, Reintentar, volver a la app y Tomar el control sincronizan al momento.
- **Resultado estimado**: jugador, 1 petición cada 30 s durante el torneo; organizador, 2–3. Con 32 jugadores durante 6 h, unas 25.000 al día.
- Compatible: con un servidor anterior (sin `/v1/poll`, 404) la app vuelve a pedir cada parte por separado.

## Cambios tras el piloto (15/11) — servidor 1.11.0, esquema local v15
- **Sin licencias** (la app no se cobra: es sin fines de lucro, ver la corrección del 05/12): lo que cada uno puede hacer depende solo del rol. Todos ven las estadísticas de mazos. Fuera la pantalla de licencia, la sección de Ajustes y el bloqueo por licencia. El Modo administrador queda solo para reabrir temporadas y lo ve la cuenta admin. Los archivos de `core/license` siguen en el proyecto sin usarse (`license_config.dart` no se toca).
- **Capturas permitidas**: al arrancar se quita el bloqueo (FLAG_SECURE) y se guarda así para el próximo inicio.
- **Visitante sin cuenta**: "Entrar sin cuenta (solo ver)" en la pantalla de inicio. Ve ranking, tier list, mazos, fichas públicas y torneos terminados o con inscripción abierta. Baja de `GET /v1/public/pull` (sin sesión; mismos filtros que un jugador sin ficha) cada 5 min. No puede crear, editar ni inscribirse. El antiguo "modo local" (sin cuenta = todo permitido) desaparece. Cerrar sesión vuelve a la pantalla de inicio.
- **Organizador**: ve la lista de Jugadores y puede editar las fichas (también la suya). El servidor acepta cambios de organizadores en `players` aunque la ficha la haya creado otro.
- **Sincronizar al minimizar/volver**: como mucho una vez cada 30 s.
- **Hora de inicio**: el torneo guarda día y hora en `date`; al crearlo, 14:00 por defecto, y se cambia en Opciones. Desde esa hora (o si ya empezó) el servidor no deja pedir plaza ni darse de baja. Los torneos antiguos (00:00) se consideran sin hora en la app.
- **Drop desde el teléfono eliminado**: una vez empezado el torneo el jugador no se retira desde la app (el servidor lo rechaza). Lo hace el organizador.
- **El juez no juega**: el servidor no deja añadir como juez a quien está inscrito, ni pedir plaza a un juez del torneo. En "Inscribir" no salen los jueces.
- **Opciones del torneo** (fecha y hora, inscripción desde la app, check-in, jueces) plegadas en un botón junto a "Inscribir". Las solicitudes pendientes siguen a la vista.
- **Jueces**: confirmación al añadir o quitar.
- **Pausa del reloj** (v15 `rounds.timer_paused_at`): pausar congela el tiempo en todos los teléfonos y al reanudar se corre el inicio. Sin avisos de tiempo en pausa.
- **Torneos**: filtro por temporada (los en juego salen siempre) y orden por fecha (más recientes o más antiguos).
- **Ficha**: por defecto la temporada actual; los nombres de mazo llevan a su ficha.
- **Ficha del mazo**: pestañas Torneos (filtro por jugador y "Solo Top") y Partidas (filtros por jugador, rival y victoria/derrota).
- **Ranking**: buscador por jugador, filtro por mazo (el último que jugó en la temporada) y la fila propia en amarillo con "(tú)".
- **Mazos**: Compartir y Gestionar juntos en un botón de ajustes.
- **Avisos**: la llamada al juez ya no lleva el nombre del torneo. Menús ⋮ con borde.

## Versión web para iPhone (15/11) — servidor 1.12.0
- **Por qué**: en iPhone no se instala una APK, y publicar en el App Store o en TestFlight pide una cuenta de Apple (99 USD/año). Solución provisional: la **misma app de Flutter compilada para web**, publicada en Cloudflare Pages (`garage-tcg.pages.dev`). En Safari se puede "Añadir a pantalla de inicio". Android sigue igual.
- **Mismo código**, con estas diferencias en la web (`kIsWeb`):
  - **Base de datos**: SQLite en WebAssembly (`web/sqlite3.wasm` y `web/drift_worker.js`, compilado desde `tool/drift_worker.dart`), guardada en el navegador.
  - **Conexión**: `fetch` del navegador (paquete `http`) en lugar de `dart:io`; Android usa exactamente el mismo código que antes (`core/platform/http_transport*.dart`).
  - **Solo consulta, juego y arbitraje**: en la web nadie lleva torneos (`Permissions.webReadOnly`) y todos bajan datos. Los organizadores usan Android.
  - **Sin** avisos del sistema, servicio en primer plano, copias de seguridad, fotos propias de mazos ni descarga de cartas. Las cartas se ven directamente desde GitHub Pages y compartir imágenes usa el menú de compartir del navegador.
- **Motor de Flutter servido desde la propia web** (`--no-web-resources-cdn`): la web no depende de los servidores de Google.
- **Servidor**: CORS (`Access-Control-Allow-Origin: *` y respuesta a `OPTIONS`). Es seguro porque la sesión va en `Authorization`, no en cookies.
- **Probado** con un servidor local: la web entra sin cuenta, inicia sesión, baja los datos y muestra "Mi mesa ahora" con cuenta atrás, reportar y llamar al juez.
- **Despliegue**: workflow `build-web.yml`. Si están los secretos de Cloudflare publica solo; si no, deja la web como artefacto para publicarla a mano (LEEME §20).

## Seguridad (15/11) — servidor 1.13.0, migración 0008
- **Bloqueo de inicio de sesión sin daño al dueño**:
  - Los fallos se cuentan por **usuario y conexión** (IP de Cloudflare `CF-Connecting-IP`): quien prueba contraseñas se bloquea a sí mismo (10 fallos en 15 min) y el organizador sigue entrando desde su teléfono.
  - Además: tope de 30 fallos por conexión para cualquier usuario y de 100 por usuario sumando todas las conexiones.
- **Límites por conexión** (tabla `rate_log`):
  - 5 cuentas nuevas por hora.
  - 10 códigos por correo por hora.
  - 30 intentos de verificar o restablecer por hora.
  - Check-in: 10 códigos incorrectos por cuenta cada 15 min.
  - Sin la migración no limita (no deja a nadie fuera).
- **"Olvidé mi contraseña" con el usuario** ya no devuelve el Gmail completo, solo `l***i@gmail.com`. Antes, con saber un usuario se averiguaba su correo.
- **Cerrar sesión en todos los teléfonos** (Ajustes → Cuenta), por si se pierde un teléfono. Ruta `POST /v1/auth/logout-all`.
- **Sesiones vencidas** se borran al iniciar sesión.
- **CORS solo para la web propia** (`garage-tcg.pages.dev`, sus vistas previas y localhost para pruebas), en lugar de `*`. La app de Android no manda `Origin` y no le afecta. Las cabeceras se ponen por petición (un Worker atiende varias a la vez).
- **Cabeceras de seguridad**:
  - API: `nosniff`, `no-referrer`.
  - Web (`web/_headers` de Cloudflare Pages):
    - CSP estricta: solo scripts propios + `wasm-unsafe-eval` para el motor; conexiones solo al servidor, a las cartas y a fuentes.
    - Sin iframes (`frame-ancestors 'none'`, `X-Frame-Options: DENY`).
    - HSTS, `Permissions-Policy` y COOP.
    - El script de carga pasó a `web/carga.js` porque la CSP no admite scripts en línea.
  - Probado: la web carga, inicia sesión y sincroniza con la CSP activa.
- **Pendiente (no urgente)**:
  - Registro de acciones del administrador.
  - Guardar la sesión cifrada en el teléfono (hoy va en el almacenamiento privado de la app, sin copia de seguridad de Android).
  - Segundo factor para la cuenta admin.

## Pestaña "Datos" (15/11)
- La barra de abajo queda en **3 pestañas**: **Torneos · Datos · Mi perfil**. "Mi ficha" pasa a llamarse "Mi perfil". Quien ve la lista de jugadores (organizadores y administración) tiene **Jugadores** en su lugar, con un botón arriba para abrir su propio perfil.
- **Datos** reúne Ranking, Tier list y Enfrentamientos en pestañas, con **un solo selector de temporada** arriba para las tres. El histórico vale para la tier list y los enfrentamientos; el ranking es siempre de una temporada y lo dice si se elige el histórico.
- El botón de ajustes de Datos cambia según la pestaña: compartir el ranking o la tier list, gestionar mazos y cerrar la temporada (desde Ranking, solo organizadores y admin).
- **Filtro por mazo del ranking**: incluye a todos los que jugaron con ese mazo en al menos un torneo terminado de la temporada, no solo a quienes lo usaron por última vez (`seasonPlayerDecksProvider`, con prueba). La columna "Mazo" sigue mostrando el último.

## Incidente del primer evento oficial (15/11) — app y servidor 1.13.1
- **Qué pasó**: durante el evento se cerraron las sesiones de todos y nadie podía volver a entrar ("error de servidor").
- **Causa en la app (seguro)**: al abrir la app o al fallar una sincronización, `refreshAccount` cerraba la sesión del teléfono ante **cualquier** error que no fuera de red. Una página de error de Cloudflare (servidor saturado o límite del plan) o un 500 sacaba a todos a la vez.
- **Por qué no podían volver a entrar (muy probable)**:
  - El plan gratis de Workers da **10 ms de CPU por petición**.
  - Medido: iniciar sesión (PBKDF2, 100.000 iteraciones) cuesta unos **15–19 ms**, y una página de bajada de 1.000 filas unos **15 ms**.
  - Ese día mucha gente instaló la app o abrió la web por primera vez (bajadas completas). Tras el cierre masivo, todos intentaron iniciar sesión a la vez.
  - Muchas peticiones pasaron del límite y Cloudflare las cortó (error 1102). Pendiente confirmarlo en Cloudflare: Metrics/Observability del Worker a la hora del evento.
- **Arreglos**:
  - **La sesión solo se cierra si el servidor dice 401/404** (sesión vencida o anulada, cuenta borrada). `AuthException.status` y `sessionInvalid`.
  - Las páginas de error de Cloudflare y los 5xx cuentan como **fallo temporal**, igual que no tener conexión: el mensaje dice que la sesión sigue abierta.
  - Con el servidor fallando, la sincronización automática **espera 2 min** entre intentos (no lo satura mientras se recupera).
  - **Páginas de bajada de 250 filas** (unos 4 ms de CPU) en lugar de 1.000.
  - Pruebas: `test/server_errors_test.dart` (página de Cloudflare, 500, 401 y 429).
- **Si vuelve a pasar**: con la app nueva, nadie pierde la sesión, y al recuperarse el servidor todo sigue solo. La solución definitiva del límite de CPU es Workers Paid (5 USD/mes, 30 s de CPU por petición), si alguien puede pagarlo.
- **Causa confirmada (15/11, `wrangler tail`)**: `D1_ERROR: Your account has exceeded D1's free tier daily row read limit`. El plan gratis de D1 permite **5 millones de filas leídas al día**, y el contador se reinicia a las 00:00 UTC (hora UTC). Lo que fallaba era la base de datos, no la CPU. Por eso `/v1/health` fallaba a ratos: su `COUNT(*)` de cuentas también lee filas.

## Menos lecturas en D1 (15/11) — servidor 1.14.0, migración 0009
- **De dónde salían las lecturas**: cada teléfono sincroniza cada 30 s, y cada sincronización releía datos que no habían cambiado:
  - `play/mine` (los avisos de su mesa) recorría **todas las filas del torneo en juego** para encontrar sus partidas.
  - La bajada leía **todos los torneos** cada vez que llegaba algún cambio.
  - La bajada volvía a enviar el **torneo entero** a cada teléfono en cada ronda, y en cada cambio de su inscripción (puesto del suizo).
  - `registrations/mine` leía todos los torneos para encontrar los que tenían la inscripción abierta.
  - Varias consultas usaban un índice que no les servía: al contar plazas recorrían los inscritos de todos los torneos, y las solicitudes y avisos se buscaban fila por fila.
  - Ejemplo: 40 teléfonos × 2 sincronizaciones/min × 5 h × ~1.000 filas ≈ 24 millones.
- **Arreglos**:
  - Índices nuevos (migración `0009_lecturas.sql`, `npm.cmd run db:lecturas`): (comunidad, torneo, seq), (comunidad, tabla, torneo), estado del torneo, solicitudes por torneo y estado, avisos por cuenta y por rival. Termina con `PRAGMA optimize`.
  - `play_actions.target_player` en los reportes = el rival (la migración lo rellena en los antiguos). `play/mine` hace 2 búsquedas por índice.
  - La bajada solo mira los torneos que aparecen en el tramo (por clave).
  - Un torneo solo se completa cuando se vuelve visible: al terminar o abrir la inscripción, o con una inscripción nueva (creada hace menos de 10 min). Solo se leen las filas anteriores a `since`. Nunca en la primera descarga: `boot=1` (lo manda la app nueva) o `since=0`.
  - Estimación: unas 10–30 filas por sincronización sin cambios (antes, cientos o miles).
- **Cómo vigilarlo**: `npm.cmd run insights` (`wrangler d1 insights`) muestra las consultas que más filas leen. En el panel de Cloudflare: D1 → garage-tcg → Metrics → Rows read.
- **Si aun así no alcanza**: con Workers Paid (5 USD/mes) D1 pasa a 25.000 millones de lecturas al mes.

## Arreglos tras el primer evento (16/11) — servidor 1.15.0
- **Fichas**: cada jugador edita los datos de la suya (apodo, nombre, teléfono, Konami ID) desde su perfil; organizadores y administrador, cualquiera. No toca resultados ni estadísticas.
  - El jugador (y la versión web) guarda en el servidor: `POST /v1/players/:id/profile`. Las notas solo las cambian organizadores y el administrador.
  - El cambio queda como un cambio más de la ficha (llega a todos al sincronizar) y actualiza el apodo y el teléfono de la cuenta vinculada.
  - El organizador en Android sigue guardando en su teléfono, que lo sube.
- **Solicitudes**: el botón ya no cuenta las aceptadas. Solo muestra las pendientes; si no hay, dice "Ver solicitudes".
- **Avisos que abren su pantalla**:
  - Una solicitud nueva abre el torneo con las solicitudes desplegadas, para aceptarla.
  - El juez, las disputas y los reportes abren el torneo.
  - Los avisos de mesa y de tiempo abren Torneos.
- **Mazo de la inscripción**:
  - Hasta la hora de inicio, el jugador inscrito puede cambiar su mazo, desde la tarjeta de inscripción abierta o desde el propio torneo ("Inscrito con X · Cambiar mazo").
  - Va al servidor como una solicitud "aceptada" con el mazo nuevo, y el teléfono del organizador lo aplica al sincronizar (`registerPlayer` actualiza el mazo).
  - El organizador ya podía cambiar el mazo en cualquier fase (tocar al jugador en Jugadores).
- **Resultados**:
  - El organizador y el administrador reciben un aviso por cada reporte ("falta que confirme el rival") y por cada resultado confirmado. Es el mismo aviso por mesa, que se sustituye.
  - Si el rival no confirma, el organizador pulsa **Confirmar X** en Rondas → Avisos de los jugadores.
  - Desde otro teléfono, la web, el administrador o un juez, el panel también sale y la confirmación va al servidor como resultado de juez; la pone el teléfono que lleva el torneo.
- **Mazos ocultos hasta el final**: mientras el torneo no termina, el servidor no envía a los jugadores ni a los visitantes el mazo de los demás (inscripción, partidas y listas). Cada uno ve el suyo.
  - El organizador del torneo y sus jueces lo ven todo.
  - Al terminar, el torneo se envía entero otra vez.
  - Mi mesa y su aviso ya no muestran el mazo del rival.

## Listas del Top, cuentas y Ajustes (16/11) — servidor 1.16.0, app 0.3.0 (2)
- **Listas del Top**: con el torneo terminado, cada jugador del Top (Top Cut; sin Top Cut, los 4 primeros) sube o corrige su propia lista desde el resumen del torneo ("Subir mi lista").
  - El organizador del torneo y el administrador pueden subir todas las del Top.
  - El jugador y la versión web guardan en el servidor: `POST /v1/decklists`. El servidor comprueba que el torneo terminó y que el jugador está en el Top, y reutiliza la fila si ya había lista. El organizador en Android sigue guardando en su teléfono.
  - Borrar una lista: solo desde el teléfono del organizador.
- **Cuentas y roles**:
  - Buscador por apodo, usuario, Gmail o la ficha vinculada (apodo o nombre).
  - El administrador puede **borrar cuentas** (no la propia), con confirmación: `POST /v1/admin/accounts/:id/delete`.
  - Se van sus sesiones, solicitudes, avisos de mesa, puestos de juez y control de torneos. **La ficha de jugador no se borra**: se queda con sus resultados, sin cuenta vinculada. El Gmail queda libre.
- **Ajustes**:
  - Ya no hay ninguna sección de licencia en el código (se quitó el 15/11). Si sale, ese teléfono tiene un APK anterior.
  - "Servidor" y "Modo administrador" solo los ve la cuenta de administrador: ni otros roles, ni el administrador cuando ve la app como otro rol.
  - La app pasa a 0.3.0 (2) para distinguir el APK nuevo en Ajustes → Acerca de.

## Reportes legibles y actualización obligatoria (16/11) — servidor 1.17.0, migración 0010
- **Reportes desde quien reporta**: el organizador y el administrador ven "Pedro ganó 2-1", "Pedro perdió 0-2" o "Pedro: empate 1-1-1", en el panel de Rondas y en los avisos.
  - El marcador se sigue guardando desde el jugador 1 de la mesa. `ReportScore.said()` le da la vuelta según quién reportó.
  - Las disputas dicen lo que dice cada uno, y el botón "Confirmar 2-1" va también desde quien reportó.
- **Actualización obligatoria**:
  - El administrador, con el APK nuevo instalado, pulsa en Ajustes → Servidor → "Exigir mi versión (N)". El valor se guarda en D1 (`app_settings.min_app_build`, migración `0010_ajustes.sql`).
  - Cuenta el mayor entre ese valor y la variable `MIN_APP_BUILD`. El Worker lo lee como mucho una vez por minuto (1 fila).
  - Las compilaciones anteriores reciben 426 `update_required` con `minBuild`, y la app queda en una pantalla completa de "Actualización obligatoria".
  - El bloqueo se recuerda en el teléfono, así que tampoco se puede usar sin conexión. Si el servidor vuelve a aceptar esa versión, se olvida.
  - La versión web manda `x-app-build: web` y no se bloquea nunca (siempre es la última). También sirve de salida si el administrador se bloquea a sí mismo.
  - `/v1/health` no comprueba la versión.
  - Requisito: cada APK nuevo debe tener un número de compilación mayor (el que sale entre paréntesis en Ajustes → Acerca de).
- **Actualizar desde la propia app** (pendiente, solo análisis):
  - Alojar el APK donde se descargue fácil (Cloudflare R2, gratis hasta 10 GB y sin coste de descarga).
  - Que el servidor diga cuál es la última versión (`/v1/app/latest`: compilación, enlace por arquitectura, SHA-256, tamaño, novedades).
  - Que GitHub Actions lo publique al compilar.
  - En la app: descarga con reanudación y comprobación de SHA-256, `REQUEST_INSTALL_PACKAGES` + FileProvider + un plugin para abrir el instalador, y elegir el APK de su arquitectura.
  - Firmar siempre con la misma clave y subir el versionCode.
  - El jugador da permiso una vez para "instalar apps desconocidas" y pulsa Instalar: Android no deja instalar en silencio fuera de Play Store.

## Arreglos tras la 1.17 (16/11) — servidor 1.18.0, migración 0011
- **Lista subida por un jugador no se veía** ("FormatException: Invalid date format 1794820567Z"):
  - La base de la app guarda las fechas como **texto ISO 8601** (`build.yaml`: `store_date_time_values_as_text`), y el servidor 1.15–1.17 escribía `created_at`/`updated_at` como número en las fichas editadas y en las listas subidas.
  - Arreglo en el servidor: ahora escribe texto ISO. La migración `0011_fechas.sql` (`npm.cmd run db:fechas`) corrige las filas ya guardadas y les da un seq nuevo para que los teléfonos las vuelvan a bajar.
  - Arreglo en la app: al bajar, cualquier fecha (`*_at`) que llegue como número se convierte a texto.
- **Ranking**: el buscador y el filtro de mazo son ahora dos campos con borde, del mismo alto y a mitades. Antes el filtro era un desplegable sin borde.
- **Nombres de torneos**: formato de la comunidad **"Torneo #N · T4 2026"** (`tournament_names.dart`).
  - Al crear un torneo, el nombre por defecto es el siguiente número de la temporada de la fecha elegida: el mayor número usado + 1 o, si ninguno tiene número, los torneos de la temporada + 1. Se recalcula al cambiar la fecha mientras no se escriba otro.
  - Modo administrador → **Nombres de los torneos**: propone el nombre de cada torneo terminado, numerado por fecha dentro de su temporada. Se pueden desmarcar los de prueba, que no cuentan para el número.
  - Lo guarda el servidor (`POST /v1/admin/tournaments/rename`, solo administrador) y llega a todos al sincronizar.

## Temporadas anteriores (T1–T3 2026) y ranking global (16/11)
- **Ranking final de T1, T2 y T3 2026** (tablas de Excel de la comunidad), en `lib/features/ranking/data/historic_seasons.dart`.
  - Solo el ranking final, sin partidas ni mazos. Por jugador: puesto, puntos, PJ, PG, PP, PE (en T1 y T2 se deduce: PJ − PG − PP), torneos y mejor posición.
  - Mejor posición: "1er…4to lugar" → 1–4; "TOP 8" y "TOP 16" se guardan como texto ("Top 8") porque no se sabe el puesto exacto; "MATAU" → "Sin Top".
  - El mazo de las tablas **no** se importa.
  - Se guardan como **temporadas cerradas** con su foto (`ranking_snapshots`, `statsJson` con `games`, `bestLabel` e `imported`), igual que una temporada cerrada desde la app. Se ven al elegir la temporada en Datos → Ranking.
  - El PJ y el %WR son los del Excel (`RankingRow.games`), aunque PG+PP no siempre cuadra.
  - Se respeta el orden del Excel: en la T1, CORONA sale como "38" entre el 32 y el 33 y queda en el puesto 33; en la T3, ERNESTO CACHARRO (700) queda en el 22.
- **Importación** (Modo administrador → Temporadas anteriores, desde Android):
  - Propone la ficha de cada nombre: mismo apodo, o alias conocidos (LACHY(FRANKLIN) → Lachy Lawton, THE SAMURAI → El Samurai, ANDY AHIJADO → Andy, ALEXIS → Alexy, ANDRES C. → Andres, YEISON → Jeison). Si no hay, crea una ficha nueva.
  - Se tratan como la misma persona: LACHY PROWA = LACHY, y MIGUEL VITILIGO = MIGUEL V.
  - Se puede cambiar la ficha de cada nombre antes de importar. Repetir la importación reemplaza la foto.
  - Esas temporadas no se pueden reabrir (no tienen torneos y se perdería el ranking).
- **Ranking global** (Datos → selector → "Global · todas las temporadas"), en `RankingDao.globalRanking`:
  - Suma por ficha los puntos, V/D/E, PJ y torneos de todas las temporadas: importadas, cerradas y la actual en vivo.
  - Mejor posición = la mejor de todas. Mazo = el último conocido.
  - Mismos desempates que el de temporada. Se puede compartir como imagen ("RANKING GLOBAL").
  - El filtro por mazo mira los torneos terminados de cualquier temporada.
  - "Histórico" pasa a llamarse "Global" en el selector (también en la tier list).

## Calculadora de vida (16/11)
- Estudio y diseño en `docs/CALCULADORA_VIDA.md`. Fase 1 hecha:
  - Un solo teléfono en el centro de la mesa (mitad de arriba girada).
  - Teclado que autocompleta con "00" hasta 4 cifras, botones rápidos y ½.
  - Aviso del último cambio, deshacer y rehacer, y registro con moneda y dado.
  - Partida al mejor de 3, con confirmación al llegar a 0.
  - **Reloj de ajedrez** por jugador: solo corre el del turno, con botón "Turno" y pausa, y tiempos por duelo y en total.
  - Pantalla siempre encendida.
- Desde Mi mesa muestra la mesa y el tiempo de la ronda, y al terminar **"Reportar 2-1"** usa el reporte de siempre.
- No toca el servidor: solo viaja el resultado final.
- **Cambios del 17/11**:
  - La calculadora **no guarda las partidas**: solo vive en memoria mientras la app está abierta.
  - Más → **Reiniciar la calculadora** vuelve todo a 0.
  - Botones de **±50** (con −/+ para pasar a sumar).
  - **Vista en espejo (vertical) u horizontal**, a elegir en Más; la elección se recuerda.
- **Rediseño del 20/11**:
  - Sin barra central ni nombres; LP más grandes, que se encogen con el teclado abierto.
  - Teclado 3×3 con moneda · 0 · dado.
  - Deshacer, girar cada lado y opciones en la esquina de cada lado; Reiniciar (LP y relojes) en opciones.
  - Reloj del turno (vuelve a 0 en cada turno) además del total.
  - El primer borrar quita los "00" añadidos (ver `docs/CALCULADORA_VIDA.md` §4b).
- **Correcciones del 20/11 (2)**:
  - Moneda y dado con animación realista de 2 s (moneda que vuela y gira, dado 3D que rueda y rebota).
  - Girar cada lado de 90 en 90°.
  - Opciones reducidas a Reiniciar, Registro y Salir (más el tema).
  - Barra de vida verde→rojo intenso al bajar y azul intenso por encima de 8000.
  - 5 temas (Neón, Hielo, Faraón, Abismo, Papel).

## Torneos ajenos, cuentas para organizadores y ficha = cuenta (21/11) — servidor 1.19.0, app 0.3.1 (3)
- **Torneo que lleva otro teléfono**: el administrador (y el organizador del torneo desde otro teléfono) ve las mismas pantallas que quien lo lleva: Jugadores, Rondas y Clasificación, con la pantalla para proyectar. Antes veía la vista de jugador (solo Rondas y Clasificación).
  - Todo en solo lectura: sin inscribir, sin opciones del torneo, sin cambiar mazos, cover, check-in, drops ni penalizaciones. Las solicitudes pendientes se cuentan, pero las atiende quien lo lleva.
  - Arriba sale el aviso "Este torneo lo lleva…" con **Tomar el control**. Al tomarlo, se puede cambiar todo.
  - Como antes, los reportes de los jugadores se pueden confirmar desde ahí (van al servidor como resultado de juez y los aplica el teléfono que lo lleva).
  - Si el torneo es de otro organizador y esta cuenta no puede tomarlo (p. ej. es juez), sigue la vista de consulta de siempre.
- **Cuentas para organizadores** (Ajustes → Cuenta → **Cuentas de jugadores**):
  - El organizador ve las cuentas de su comunidad. Solo cambia las de **rol jugador**: confirmar el Gmail a mano, vincular o quitar la ficha, código para cambiar la contraseña y borrar la cuenta.
  - Las de organizadores, jueces y el administrador las ve pero no las toca. Cambiar roles sigue siendo solo del administrador.
  - En el servidor: `GET /v1/admin/accounts` filtra por comunidad para el organizador; `verify`, `player`, `reset-code` y `delete` comprueban que la cuenta sea de rol jugador y de su comunidad (403 si no).
- **Cuenta y ficha comparten apodo y teléfono**:
  - Al vincular (desde Cuentas o al aceptar una solicitud de inscripción), la ficha toma el apodo de la cuenta y, si la cuenta tiene teléfono, también el teléfono. Si la cuenta no tiene teléfono y la ficha sí, la cuenta toma el de la ficha. La app avisa antes si la ficha va a cambiar de nombre.
  - El cambio de la ficha queda como uno más (seq nuevo) y llega a todos al sincronizar. Si la ficha aún no está en el servidor, no se toca.
  - Al editar la ficha (desde el perfil, la web o el teléfono del organizador al subirla), la cuenta vinculada toma su apodo y su teléfono. El @usuario no cambia nunca.
- La app pasa a 0.3.1 (3).

## Avisos con botones, mazos ocultos, Ayudante y calculadora (24/11) — servidor 1.20.0, app 0.3.2 (4)
- **Aceptar o rechazar desde el aviso**: el aviso de solicitud nueva trae los botones **Aceptar** y **Rechazar**.
  - Aceptar solo sale si la cuenta ya tiene ficha vinculada. Si no la tiene, al tocar el aviso se abren las solicitudes para elegir la ficha.
  - Al tocar un botón se abre la app y se hace la acción: aceptar inscribe al jugador en este teléfono (el mismo código que en Solicitudes, `acceptHere`) y sincroniza. Rechazar va sin motivo.
  - El resultado se ve en el mismo aviso ("Inscrito", "Solicitud rechazada", "Solicitud ya respondida", "Falta su ficha" o el error). Tocarlo abre las solicitudes.
  - Android no deja hacerlo sin abrir la app sin un proceso aparte en segundo plano (con su propia base de datos), y eso se descartó por riesgo.
- **Mazos durante el torneo**: en Clasificación y Rondas, mientras se juega, cada jugador solo ve su propio mazo. Los ven el administrador, los organizadores y los jueces del torneo; al terminar, todos.
  - El servidor ya no enviaba los mazos ajenos desde la 1.15. Ahora la app tampoco los enseña aunque los tenga, por ejemplo al ver la app como jugador o con datos bajados antes.
  - Donde falta el mazo ya no sale "Sin mazo".
- **Rol Ayudante** (`helper`): como mucho **2 por comunidad**.
  - Lo dan el administrador (Cuentas y roles) y los organizadores (Cuentas de jugadores, solo entre Jugador y Ayudante). El servidor rechaza un tercero.
  - Es juez de **todos los torneos en juego** de la comunidad sin que lo añadan: vista de sala, poner resultados, tiempo extra, penalizaciones, atender avisos y confirmar los reportes.
  - **Puede jugar** esos torneos. No arbitra su propia mesa: el servidor lo rechaza y la vista de sala lo avisa. Tampoco se penaliza a sí mismo.
  - En el torneo que juega **no ve los mazos de los demás** mientras dura (el servidor no se los envía), aunque lo arbitre.
  - Sus torneos de juez son los que están en juego: cuando uno empieza o termina, su teléfono vuelve a bajar los datos, como un juez al que añaden.
  - El organizador también puede gestionar las cuentas de los ayudantes (confirmar, ficha, código y borrar).
- **Calculadora**: volver a un momento del registro y "Ir adelante", botones ±800 en lugar de ±50, y tocar los LP abre el teclado (ver `docs/CALCULADORA_VIDA.md` §4d).
- La app pasa a 0.3.2 (4).

## Calculadora: giro recordado, modo sumar y diálogos girados (26/11)
- El giro de cada lado se guarda en el teléfono, como el tema.
- El botón − / + deja los botones rápidos sumando hasta que se vuelve a tocar.
- Con un lado girado 90° o 270°, el diálogo de la moneda y del dado se pone apaisado y la animación ya no se sale del recuadro. Ver `docs/CALCULADORA_VIDA.md` §4e.
- Sin cambios en el servidor. Se sube junto con la siguiente tanda (tablas); la app sigue en 0.3.2 (4).

## Ranking de jugadores con puntuación (26/11) — sin cambios en el servidor ni en la base
- **Antes**: ordenado por puntos → mejor posición → winrate → menos torneos.
- **Ahora**: cada temporada desde T4 2026 y el ranking global se ordenan por una **puntuación de 0 a 100**, con 2 decimales:
  - **Fórmula**: `RANKING = P × 0,50 + M × 0,15 + WR_ajustado × 0,20 + TC_ajustado × 0,15`.
  - **P (puntos acumulados)**: PT ÷ PT del que más tiene en esa clasificación × 100.
    - PT = suma de `season_results.points`, con la escala de siempre (`points_scale_entries`, también Top 4 y Top 32; no se cambia).
    - Si nadie tiene puntos, 0.
  - **M (mejor posición)**: 1º 100 · 2º 80 · 3º 65 · 4º 50 · Top 8 35 · Top 16 20 · Top 32 10 · sin Top Cut 0.
    - Solo cuenta si el puesto entró al Top Cut de ese torneo (`position ≤ top_cut_size`): el 6º de un Top 4 vale 0.
  - **WR ajustado**: WR = (V + 0,5 × E) ÷ PJ × 100; confianza = MIN(1, √((PJ/30) × (torneos/5))); WR_aj = 50 + (WR − 50) × confianza.
    - Sin partidas, 50.
    - Partidas desde `matches`, cada una una vez: sin BYE, doble derrota = derrota, ID = empate.
  - **TC ajustado**: conversión = Top Cuts ÷ torneos con Top Cut × 100. Por torneo, Base_j = plazas ÷ inscritos × 100; Base_TC = media de los Base_j.
    - Confianza = MIN(1, torneos con Top Cut / 5); TC_aj = Base_TC + (conversión − Base_TC) × confianza.
    - Sin torneos con Top Cut, 0.
  - **Desempates**: puntos → campeonatos (1º) → WR ajustado → conversión ajustada → nombre.
- **Decisiones de Lachy**:
  - **Torneos sin Top Cut** (menos de 6 jugadores) cuentan para el winrate y los torneos, pero no para la conversión.
  - En un Top 32, el puesto 17–32 vale 10 en la mejor posición.
  - **T1–T3 2026** (importadas del Excel, sin torneos) se quedan como estaban: ranking oficial por puntos y sin puntuación.
  - **Global**: puntuación con todo. Las importadas suman puntos, PJ/V/D/E, torneos y mejor resultado ("Top 8" → 35), pero no la conversión. Campeonatos de las importadas: 1 si su mejor puesto fue 1º.
- **Participación válida**: fila en `season_results` de un torneo terminado y no borrado, con una inscripción no borrada. Inscritos = `tournament_players` no borrados del torneo. Top Cut = el tamaño guardado (el real, si se redujo por drops).
- **Se recalcula solo** al terminar, corregir o borrar un torneo o una partida: el ranking escucha esas tablas, como antes. No se guarda nada calculado.
- **Temporada cerrada**: la foto (`ranking_snapshots.statsJson`, `v: 2`) guarda los datos de la puntuación (campeonatos, mejor resultado, Top Cuts, torneos con Top Cut, suma de Base_j) y el orden de ese momento. Una foto de antes de este cambio se recalcula con sus torneos.
- **Pantalla** (Datos → Ranking):
  - Columnas: #, jugador con avatar, Punt., Pts, Mejor, PJ, V, D, E, WR%, WR aj., Torn., Tops, Conv. y Mazo.
  - Tu puesto dice tu puntuación y lo que te falta para el de arriba o para el Top 8.
  - **Tocar un jugador** abre su desglose: los 4 componentes con su peso y lo que aporta cada uno, la cuenta completa, campeonatos, Top Cuts, una gráfica de cómo evolucionan su WR y su conversión ajustados, y la tabla torneo a torneo (puesto, puntos, V-D-E, WR aj. y Conv. aj. acumulados). Desde ahí se abre su ficha.
  - La imagen para compartir lleva Punt., Pts, Mejor, PJ, WR%, WR aj., Torn, Tops y Conv.
- **Código**:
  - `features/ranking/domain/ranking_score.dart`: fórmulas, `RankingEntry`, `RankingComponents`.
  - `ranking_row.dart`: componentes, orden, `RankingAcc`.
  - `RankingDao.rankingEntries`.
  - `presentation/ranking_detail.dart`.
  - Pruebas en `test/ranking_score_test.dart`: los 14 escenarios del encargo y los ejemplos 60,3 / 75 / 70, con una base SQLite real para corregir y borrar resultados, el cambio de temporada y el cierre.

## Tier list y mazos con la puntuación del ranking (26/11)
- La tier list y la tabla de mazos usan las **mismas fórmulas que el ranking de jugadores** (`ranking_score.dart`), aplicadas a las inscripciones con cada mazo:
  - **P**: puntos de ranking ganados por sus pilotos con el mazo (`season_results.points`) ÷ los del mejor mazo × 100 (decisión de Lachy).
  - **M**: su mejor resultado en un Top Cut (1º 100 … Top 32 10; fuera del Top Cut o en torneos sin Top Cut, 0).
  - **WR ajustado**: partidas **sin espejos** (empate = media victoria); confianza = MIN(1, √((PJ/30) × (inscripciones/5))). Sin partidas, 50.
  - **TC ajustado**: Top Cuts ÷ inscripciones en torneos con Top Cut, frente a la media de plazas ÷ inscritos de esos torneos; confianza = MIN(1, inscripciones con Top Cut / 5).
  - **Puntuación** = P × 0,50 + M × 0,15 + WR_aj × 0,20 + TC_aj × 0,15.
- **Presencia** (% de inscripciones con el mazo): se sigue mostrando y es el último desempate. No entra en la fórmula (decisión de Lachy).
- **Orden**: puntuación (2 decimales) → puntos → títulos → WR ajustado → conversión ajustada → presencia → nombre.
- **Tier** relativo a la mejor puntuación: S ≥ 80 % · A ≥ 60 % · B ≥ 40 % · C el resto. **Rogue/Local** = ningún Top Cut en la temporada.
- **Tabla de mazos**: #, Tier, Mazo, Punt., Pts, Pres., Uso, Jug., PJ, V, D, E (sin espejos), WR%, WR aj., Tops, Conv., Tít. y Mejor.
- **Ficha del mazo**: puntuación, puntos, presencia y conversión arriba; partidas sin espejos (y cuántos espejos). Debajo, el mismo desglose de los 4 componentes que el ranking (`ScoreBreakdown`). En Torneos, cada piloto muestra los puntos de ranking que ganó con el mazo.
- El **Power** antiguo (8/6/4/2/1) ya no ordena nada. Se sigue calculando solo para no romper datos guardados.
- **Temporada cerrada**: la foto de mazos (`deck_snapshots`, `v: 2`) guarda los datos de la puntuación. Una foto anterior se recalcula con sus torneos.
- Pruebas en `test/deck_stats_test.dart`: componentes, espejos, torneos sin Top Cut, doble derrota, umbrales de tier y empates.

## Temas de color de la app (29/11)
- **Ajustes → Apariencia → Colores**: 11 temas, cada uno con modo oscuro y claro (el modo sigue siendo Sistema, Claro u Oscuro).
  - Por defecto: **Acero**.
  - Los demás: Oro imperial, Burdeos, Pizarra, Plata, Marino y naranja, Índigo, Cobre, Ártico, Duelista y **Neón (clásico)**, el verde de siempre.
  - Se recuerda en el teléfono (`ui.colorTheme`). Vista previa de las paletas: `paletas_garage_tcg.html`.
- **Código**:
  - `lib/app/color_themes.dart` (`AppColorTheme`, `colorThemeProvider`).
  - Cada paleta se deriva de 7 colores: fondo, superficie, acento, texto, texto secundario, borde y texto sobre el acento; a veces, un secundario (dorado en Duelista).
  - `AppPalette` añade `winColor`, `onAccentColor` y `glows`.
- **Temas sobrios**:
  - Sin brillos neón: sombra discreta en las tarjetas y títulos sin glow.
  - Resultados con victoria, empate y derrota en verde, ámbar y rojo apagados, iguales en todos (`AppColors.win` ya no es el acento).
  - El top 8 del ranking va en un degradado del acento.
- **Imágenes que se comparten**: salen con la variante oscura del tema elegido (`AppColors.exportPalette`) en lugar del neón fijo. Los temas de la calculadora no cambian.

## Roles, árbitro, torneos en juego para todos y bajas antes de empezar (29/11) — servidor 1.21.0, app 0.3.3 (5)
- **Torneos en juego para toda la comunidad**: los jugadores (y visitantes) ven los torneos en juego aunque no estén inscritos (Rondas y Clasificación), igual que los inscritos y sin los mazos de los demás.
  - El servidor los envía. Para no gastar lecturas, el torneo se completa una sola vez, al generar la ronda 1, no en cada ronda.
  - En Torneos aparecen junto a los suyos.
- **Jerarquía de roles**:
  - **Administrador**: todo; es el único que da o quita el rol de organizador.
  - **Organizador**: uno por comunidad (el servidor rechaza un segundo). En su comunidad confirma y borra cuentas, vincula fichas, da el código de contraseña y da o quita los roles **Árbitro** y **Ayudante** a cualquier jugador. No toca la cuenta del administrador.
  - **Árbitro** (antes "Juez"; internamente sigue siendo `judge`):
    - Puede haber varios en la comunidad, pero cada torneo tiene **uno solo**, elegido **antes de empezar** (Jugadores → Opciones → Árbitro → Elegir/Cambiar). Elegir otro lo sustituye.
    - Empezado el torneo ya no se cambia.
    - No puede jugar el torneo que arbitra.
    - Solo salen como candidatas las cuentas con rol Árbitro.
    - No gestiona cuentas.
  - **Ayudante**:
    - Sin límite.
    - En todos los torneos en juego de su comunidad ve los avisos y **pone y confirma resultados** (no los de su mesa). Tiempo extra y penalizaciones quedan para el árbitro y el organizador.
    - Puede jugar el torneo; mientras juega, no ve los mazos de los demás.
- **Quitar a un jugador antes de empezar**:
  - Cuando el organizador lo quita (o lo quita el check-in), su solicitud desde la app pasa a "Rechazada: el organizador te quitó del torneo". Antes seguía como "inscrito" en el teléfono del jugador. El servidor lo hace al recibir la inscripción borrada.
  - Si lo vuelve a poner, la solicitud vuelve a "inscrito".
  - Si el jugador se borra él (baja pedida), un cambio cualquiera de su inscripción (cover, check-in) ya no deshace la baja. Al quitarlo, la solicitud queda "cancelada".
- **Generar la ronda 1**: antes se sincroniza (hasta 12 s), para aplicar las altas y bajas de última hora; el check-in usa la lista ya actualizada. Antes, un jugador que se borraba poco antes podía quedar emparejado.
- **Torneo que lleva otro teléfono**: este teléfono ya no aplica las solicitudes aceptadas ni las bajas (ni desde el aviso). Antes las marcaba como hechas sin que se subieran, y el jugador quedaba inscrito o fuera solo en el servidor.

## Búsquedas sin tildes, temas en la calculadora y orden del ranking (29/11) — app 0.3.4 (6), servidor sin cambios
- Búsquedas de jugadores y mazos sin distinguir tildes ni mayúsculas ("hector" encuentra "Héctor"): `foldSearch`/`matchesSearch` en `lib/core/utils/search.dart`. El DAO de jugadores filtra en Dart en vez de con LIKE.
- La calculadora suma los 10 temas nuevos de la app a sus 5 propios. Su tema sigue siendo independiente del de la app (Ártico usa su paleta clara; el resto, la oscura).
- Ranking: orden primero por puntos de torneo y, a igualdad, por la puntuación de la fórmula (después títulos, winrate ajustado, conversión ajustada y nombre). En la tabla, la columna Pts va antes que Punt.
- Lista de un jugador: cada copia se ve como una carta (3 copias = 3 cartas), sin el "×3".
- Cabecera de Torneos: calculadora, nube de sincronización y ajustes, en ese orden.
- Calculadora: al cambiar los LP desde el teclado, el número sube o baja animado como con los botones rápidos.

## Emparejamiento por la tabla y ranking por puntos con desempate (30/11) — app 0.3.5 (7), servidor sin cambios
- **Emparejamiento Swiss**: la ronda 1 sigue igual (al azar, definir cruces o importar texto). Desde la ronda 2 se empareja por la **tabla de clasificación** (puntos → OMW% → OOMW% → GW%): 1 vs 2, 3 vs 4, 5 vs 6… Antes era por puntos con orden al azar dentro de cada grupo.
  - **Sin revanchas** (decisión de Lachy): si dos que tocan ya jugaron, el de arriba juega con el siguiente de la tabla con quien no haya jugado. Solo si es imposible se repite rival, lo menos posible.
  - El BYE va al más bajo de la tabla que aún no lo tuvo.
  - Código: `SwissPairingEngine.pairRound` usa `StandingsCalculator`. Pruebas en `test/swiss_pairing_test.dart`.
- **Ranking de jugadores** (reemplaza a la puntuación del 26/11): manda **los puntos** de los torneos. A igualdad de puntos decide el **desempate**:
  - `DESEMPATE = Tops × 0,40 + WR ajustado × 0,35 + Torneos × 0,25`. Cada uno se pasa a 0–100 respecto al mejor de la clasificación (el que más tiene vale 100).
  - **Tops** = veces que entró a un Top Cut. **Torneos**: más torneos = mejor (premia la participación; decisión de Lachy). Pesos elegidos por Lachy.
  - Después: Tops → WR ajustado → torneos → nombre.
  - El resto de la tabla es informativo: Mejor, PJ, V/D/E, WR%, Conv. y Mazo. Columnas: Pts, Desemp., Tops, WR aj. y Torn. van juntas al principio.
  - Global: de las temporadas importadas (T1–T3 2026) se cuenta 1 Top si su mejor puesto fue un Top (no cuenta para la conversión). T1–T3 por separado siguen con su ranking oficial.
  - Al tocar un jugador: sus puntos, el desglose del desempate y su evolución (WR ajustado y conversión).
- **Winrate ajustado** (para todo): `(V + ½E + 10) ÷ (PJ + 20) × 100`, es decir, se suman 20 partidas "imaginarias" al 50 %. Con pocas partidas se queda cerca del 50 %; con muchas, se acerca al real. Así un 70 % en 10 partidas (56,7) no supera a un 60 % en 100 (58,3). Sin partidas, 50.
- **Tier list**: igual que el ranking. Orden por puntos de ranking ganados con el mazo; a igualdad, desempate = Tops × 0,40 + WR ajustado (sin espejos) × 0,35 + inscripciones × 0,25; después Tops → WR ajustado → inscripciones → presencia → nombre.
  - **Tier por puntos** respecto al mejor mazo: S ≥ 75 % · A ≥ 50 % · B ≥ 25 % (cambiado el 30/11 a petición de Lachy; antes 80 · 60 · 40) · C el resto · Rogue/Local = ningún Top Cut.
- **Ficha del jugador (Destacados)**: el mejor mazo, el rival más difícil y a quién le gana más se eligen por el winrate ajustado (ya no hace falta un mínimo de partidas). El mejor mazo sale siempre, aunque sea también el más jugado.
- **Ficha del mazo**: mejor y peor piloto y mejor y peor enfrentamiento, también por el winrate ajustado (sin el mínimo de 3 partidas).
- Las fotos de temporadas cerradas guardan los mismos datos de antes: el desempate se calcula con ellos y se conserva el orden del cierre.

## Mazo Chain-Blackwing y corrección del torneo del 08/11 (30/11) — app 0.3.6 (8), servidor sin cambios
- **Mazo nuevo en el catálogo**: **Chain-Blackwing** ("Más mazos"), imagen `assets/decks/chain_blackwing.webp`. Igual que los mazos que combinan dos cosas, lleva media imagen de cada ilustración (un Blackwing a la izquierda y las cadenas a la derecha) con la raya negra en medio. Alias: "Chain Blackwing" se fusiona solo con él.
- **Corrección de datos**: en el torneo del **08/11/2026**, Lachy Lawton jugó con Chain-Blackwing. El teléfono del organizador (o del administrador) lo corrige solo, una vez, antes de subir sus cambios (`lib/core/sync/data_fixes.dart`). Cambia la inscripción y el mazo de **todas sus partidas** de ese torneo (lo mismo que cambiar el mazo a mano en Jugadores), y llega a todos al sincronizar. Así se corrigen solos la tier list, la matriz de enfrentamientos, el Deck Breakdown del torneo, la ficha del mazo y la ficha de Lachy.
  - Solo se hace una vez (marca `fix:2026-11-08:chain-blackwing` en `sync_state`). Si los datos ya estaban bien, no cambia nada. Si el torneo aún no está en el teléfono, se reintenta en la siguiente sincronización.
  - Si no se aplicara (p. ej. el torneo lo lleva otro teléfono), se hace a mano: torneo → ⚙ Editar torneo → Jugadores → tocar a Lachy Lawton → Chain-Blackwing.
  - Prueba: `test/data_fixes_test.dart`.
- **No llegó a aplicarse desde el teléfono** (Lachy seguía con Blackwing). Lo más probable: el servidor solo acepta cambios de un torneo desde el teléfono que lo lleva (`tournament_control`), y ese no era el que hizo la corrección, así que se rechazó y el teléfono volvió a bajar lo del servidor. (Por lo mismo, cambiarlo a mano desde otro teléfono tampoco habría servido.)
  - **Arreglo en el servidor**: `server/migrations/0012_chain_blackwing.sql` (`npm.cmd run db:chain`) cambia en D1 la inscripción de Lachy Lawton en el torneo del 08/11 y el mazo de su lado en todas sus partidas a Chain-Blackwing (el id del mazo que ya subió la app), con un seq nuevo para que todos los teléfonos lo bajen. Si el mazo no está en el servidor, no cambia nada. Antes y después, `npm.cmd run db:chain:ver` (solo consulta) muestra el mazo, la ficha, el torneo y el mazo actual de la inscripción.

## Tier list por el Poder del mazo (01/12) — app 0.3.7 (9), servidor sin cambios
- **Por qué**: se compararon con los datos reales de T4 2026 la tier list anterior (puntos y desempate), las 4 fórmulas propuestas por ChatGPT y una propia. Las de ChatGPT premiaban a mazos jugados una sola vez (Chain-Blackwing primero) y, con su escala fija (S ≥ 90…), dejaban más del 80 % de los mazos en F. Se eligió la "mejorada v2" (decisión de Lachy). El ranking de jugadores no cambia.
- **Poder** (`DeckStats.scoreAll`, `deck_stats.dart`):
  - **Conversión**: (Tops + 5 × esperada) ÷ (inscripciones en torneos con Top Cut + 5). La esperada es la media de plazas ÷ inscritos de sus torneos. Escala: lo esperado = 50, el doble = 100 (tope 100).
  - **Winrate**: (V + ½E + 10) ÷ (PJ + 20), sin espejos.
  - **Rendimiento**: en cada inscripción, puntos de ranking ÷ puntos del campeón de ese torneo × 100. Se promedia con 5 inscripciones imaginarias a la media de la temporada. Escala: la media = 50, el doble = 100 (tope 100).
  - **Impacto**: % de todos los Top Cut de la temporada que se llevó el mazo; en la fórmula, su raíz.
  - Cada dato se compara con el mazo promedio (media y desviación típica ponderadas por inscripciones, entre los mazos con 3 o más). Suma: Conversión 0,35 + Winrate 0,30 + Rendimiento 0,20 + Impacto 0,15. La suma se vuelve a escalar: **Poder = 50 + 10 × (suma − media) ÷ desviación**. 50 = mazo promedio; cada 10 = un escalón.
- **Tiers** (en este orden): **S** ≥ 58 · **A** ≥ 54 · **B** ≥ 50 · **C** ≥ 45 · **D** el resto · **Rogue/Local** = 3 o más inscripciones y ningún Top Cut · **Pocos datos** = menos de 3 inscripciones (decisión de Lachy: va debajo de Rogue/Local). Dentro de cada tier: Poder (2 decimales) → Tops → inscripciones → nombre.
- Con los datos al 30/11: S Vayu Turbo (63,7) y Blackwing (59,7); A Machina Gadget (57,3); B Gladiator Beast, Frog OTK, Diva Hero; 10 en C; 9 en D; Rogue/Local Chain Burn, Six Samurai y Macro Stun; 29 con pocos datos.
- **Pantalla**:
  - Tabla: Poder, Conv., WR aj., Rend., Imp. (%), Tops, Uso, Pres., Jug., PJ, V/D/E, WR%, Tít., Mejor y Pts (informativos).
  - Tier list: **tocar un mazo abre sus estadísticas** (su ficha). Los nuevos tiers D y Pocos datos tienen su etiqueta editable como los demás.
  - Ficha del mazo: Poder arriba y su desglose (cada dato, el promedio de la temporada, una barra de cuánto se separa y lo que aporta).
- **Temporada cerrada**: la foto de mazos pasa a `v: 3` (guarda la suma del rendimiento). Las fotos anteriores se recalculan con sus torneos.
- Pruebas en `test/deck_stats_test.dart`. Verificado con los datos reales: mismos valores que las imágenes de comparación.

## Tier list y tabla en pestañas separadas (03/12) — app 0.3.8 (10)
- Datos tiene ahora 4 pestañas: **Ranking · Tier list · Mazos · Enfrentamientos**. "Tier list" muestra solo la gráfica con las imágenes de los mazos (tocar un mazo abre sus estadísticas); "Mazos" muestra la tabla con el Poder y todos los datos. "Compartir tier list" sigue en la pestaña Tier list.

## Correcciones de interfaz y fotos de mazo para todos (04/12) — app 0.3.9 (11), servidor sin cambios
- **Web**: la pantalla de "Cargando…" usa el logo nuevo (`web/carga.png`, texto gris); iconos de la web (favicon, 192/512, maskable, iPhone) regenerados desde `assets/logo/app_icon.png`. En pantallas anchas (ordenador) la app se ve con el ancho de un teléfono, centrada (`_PhoneWidth`, 560): el perfil y las tablas ya no se estiran. Las casillas de estadísticas del perfil tienen alto fijo.
- **Calculadora**: botón **X** (salir) siempre a la vista en el centro, sobre la línea entre los dos lados (en la web y en iPhone no hay botón atrás).
- **Fotos propias de mazo para todos**: antes se guardaban como archivo en el teléfono que las puso (solo las veía él). Ahora se reducen (~256 px, JPEG) y se guardan dentro de la base como `data:image/jpeg;base64,…` en `decks.image_path` (máx. 40 KB; el servidor acepta filas de 64 KB), así llegan a todos los teléfonos y a la web con la sincronización y viajan en las copias .gtcg. Las fotos antiguas (`docs:deck_images/…`) las convierte solo el teléfono que las tiene, al sincronizar con cuenta de organizador o administrador (`embedLocalDeckPhotos`). Código: `lib/core/utils/deck_photo.dart`.
- **Tier list**: el tier "Rogue/Local" pasa a llamarse **F** (los peores: 3 o más inscripciones y ningún Top Cut). Las fotos de temporada antiguas con `rogue` se leen como F.
- **Pestañas iguales en toda la app** (`AppTabBar`): solo iconos (el nombre al mantener pulsado), repartidos a lo ancho y centrados, mismo estilo en Datos (Ranking, Tier list, Mazos, Enfrentamientos), perfil (Resumen, Rivales, Historial), ficha del mazo (Resumen, Pilotos, Rivales, Torneos, Partidas), torneo (Jugadores, Rondas, Clasificación) y su resumen (Participantes, Mazos, Listas).
- **Selector de temporada**: texto blanco en modo oscuro (con cualquier tema), del color del texto en modo claro; centrado de verdad (compensa la flecha). En Torneos, centrado bajo el logo y sin el botón de ordenar (siempre los más recientes primero).
- **Ranking**: el filtro de mazo deja escribir para buscar (sin tildes) además de elegir de la lista; sin texto, dice "Mazo"; la X lo quita. La tarjeta "Vas Nº…" queda alineada con el buscador y la tabla, y si estás empatado con quien tienes delante lo dice en vez de "te faltan 0,00".
- **Iconos neutros**: los iconos de la barra superior y todos los botones de icono (calculadora, ajustes, perfil, atrás…) son grises en todos los temas; solo cambian de color los que indican un estado (pestaña o sección elegida).

## Segunda tanda de correcciones (04/12) — app 0.4.0 (12), servidor 1.22.0, migración 0013
- **Textos**: se quitan de la app y de la documentación las referencias a una red o un país concretos y a conexiones especiales. Los mensajes de "sin conexión" dicen "Revisa los datos o el wifi". La imagen de las listas lleva "GARAGE TCG · EDISON FORMAT", sin bandera. La app se prepara para clubes de TCG de EE. UU. y otros países; todo lo de ahora es simulación.
- **Barra de arriba fija en todas las secciones** (`HomeActions`): calculadora, nube de sincronización y Ajustes en Torneos, Datos y Jugadores / Mi perfil. En Torneos la barra queda fija al desplazar y el logo se pliega. En Datos, Ranking y Tier list añaden solo el icono de **compartir**. **Gestionar mazos** y **Cerrar temporada** pasan a Ajustes → Organización (quien crea torneos); cerrar pide elegir la temporada abierta y confirmar.
- **Nombre obligatorio y apodo opcional**:
  - La columna `nickname` de fichas y cuentas guarda ahora el **nombre**, que es lo que se muestra en toda la app. El **apodo** va en `full_name` (ficha) y en `alias` (cuenta, nueva). Formularios: "Nombre *" y "Apodo (opcional)" (ficha y crear cuenta). El perfil muestra el apodo entre comillas debajo del nombre.
  - El apodo es **público** (sale del filtro de datos privados del servidor). El teléfono, el Konami ID y las notas siguen siendo privados.
  - Migración `0013_nombre.sql` (`npm.cmd run db:nombre`), una sola vez: las fichas con nombre completo lo pasan a nombre y su apodo de antes queda como apodo; las fichas vinculadas cuya cuenta usaba otro apodo toman ese apodo; las cuentas vinculadas toman nombre y apodo de su ficha. Con la copia del 30/11: 28 fichas y 24 cuentas con apodo.
  - **Ajustes → Cuenta → Editar nombre y apodo** (`POST /v1/me/profile`): con ficha vinculada cambia también la ficha; sin ficha, solo la cuenta. Al vincular, la ficha toma nombre, apodo y teléfono de la cuenta.
  - La corrección del torneo del 08/11 busca a Lachy Lawton por nombre o por apodo.
- **Nuevo torneo**: nombre, fecha y hora con el mismo alto (56), borde y márgenes; los selectores de rondas y minutos también alineados.
- **Opciones del torneo** (inscripción): desplegadas al abrir.
- **Cabecera del torneo** (estado, fecha, rondas, Top): debajo de las pestañas, no dentro de la barra; las pestañas quedan iguales que en el resto de la app.
- **Avisos de cuentas por confirmar**: el organizador y el administrador reciben "Cuenta nueva por confirmar" cuando una cuenta lleva más de 10 min sin confirmar su Gmail (últimos 7 días; una vez por cuenta). Toca para abrir Ajustes. `GET /v1/admin/pending-accounts`, incluido en el poll.
- **Eliminar torneo**: sale de la lista de Torneos (estaba en el ⋮ de cada tarjeta, fácil de tocar sin querer) y pasa al menú ⋮ dentro del torneo, en rojo, con confirmación y Deshacer.
- **Inscripción**: buscador, Inscribir y opciones en una barra fija arriba (mismo alto, 44); contadores, tarjetas e inscritos se desplazan debajo. El buscador sale siempre.
- **Pantalla para proyectar**: icono de panel (`dashboard`) en vez del de televisor, que parecía "enviar a la TV".
- Pestañas: todas con iconos (`AppTabBar`), verificado. El icono de la pestaña del navegador ya es el nuevo desde la 0.3.9; se verá al publicar la web.

## Tercera tanda de correcciones (05/12) — app 0.4.1 (13), servidor 1.23.0 (sin migración)
- **Calculadora con el tema de la app**: por defecto usa los mismos colores que la app (tema de Ajustes → Apariencia y modo claro u oscuro), y cambia con ellos. En Opciones de la calculadora, la primera muestra es **"Como la app"**; quien quiera otro elige cualquiera de los demás y se recuerda en el teléfono. Clave nueva `duel.themeChoice`: todos empiezan con el tema de la app (la elección anterior, `duel.theme`, no se usa).
- **Cover al terminar el torneo**: revisado el código (terminar, Top Cut, deshacer ronda, inscribir, importar y sincronizar) y no hay nada que marque el cover. En la copia del 30/11 el cover viene así del teléfono que lleva el torneo (p. ej. Torneo #8: 36 de 39 pagados, con 3 sin marcar). Se añade una prueba: un torneo completo con Top Cut termina con el cover solo en quien se marcó. Pendiente: saber en qué teléfono o vista se vio.
- **El organizador y el administrador pueden ser el árbitro** de un torneo: salen en "Elegir árbitro" junto a las cuentas con rol Árbitro (con su rol al lado) y el servidor los acepta (`/v1/staff/candidates` y `addJudge`). Como cualquier árbitro, no pueden jugar ese torneo. La "Vista de sala" (martillo) sale también en la pantalla completa del torneo cuando quien la abre es su árbitro.
- **Web distinta de la app**: la web publicada era la 0.3.8 (último push); la 0.3.9, la 0.4.0 y esta tanda aún no están subidas, por eso faltan los cambios (pestañas con iconos, ancho de teléfono, barra fija…). Se publica sola al hacer push. Además, la web ya no usa el service worker de Flutter (obsoleto): podía dejar una copia vieja en el navegador, sobre todo en iPhone con la web en la pantalla de inicio. `web/flutter_bootstrap.js` quita el que hubiera y carga siempre la última versión. Diferencias que siguen a propósito: en la web nadie lleva torneos (solo consulta, juego y arbitraje), y no hay avisos del sistema, copias de seguridad ni fotos propias. La primera carga en la web tarda más (base de datos en el navegador).

## Revisión de las 3 tandas y web igual que la app (05/12) — app 0.4.2 (14), servidor sin cambios
- **Revisado**: los 76 archivos de las tandas del 04/12 y 05/12 en el PC son idénticos a los preparados; la web publicada es la 0.4.1 (24) y el servidor la 1.23.0. La migración 0013 se aplicó: 27 fichas con apodo (p. ej. Javier "Gordito") y el apodo llega público. La versión mínima exigida está activa (compilación 69).
- **La web hace lo mismo que la app de Android**:
  - **Organizadores y administrador llevan torneos desde la web** (crear, inscribir, rondas, resultados, cerrar temporada, editar fichas, listas): antes la web era solo consulta. La web sube sus cambios como un teléfono más ("Web 3F2A" en "Este torneo lo lleva…", con Tomar el control). Lo que no se haya subido vive en el navegador: si se borran los datos del sitio, se pierde (como desinstalar la app).
  - **Avisos del navegador** (Ajustes → Avisos): los mismos avisos que en el teléfono, mientras la web está abierta (también en otra pestaña). Al activarlos el navegador pide permiso. En iPhone, solo con la web añadida a la pantalla de inicio (iOS 16.4+). Sin los botones Aceptar/Rechazar (se toca y se abre la solicitud). `core/platform/browser_notify*.dart`, dependencia `web`.
  - **Compartir listas de mazo** (imagen y .ydk) y las imágenes de las cartas en la imagen: en la web fallaban (usaban archivos del teléfono). Ahora todo va en memoria, igual en los dos (`CardImageStore.bytes`: en la web baja la carta del servidor de cartas).
  - **Fotos propias de mazo** desde la web (se reducen con el navegador) e **importar T1–T3** (Modo administrador) también desde la web.
  - Lo único que sigue solo en Android: copias .gtcg (archivos del teléfono), el aviso fijo "Torneo en curso" y la sección Cartas (en la web las cartas se ven directamente del servidor).
- **Seguridad de datos al empezar a subir**: un teléfono o la web que ya bajaba datos con esa cuenta (p. ej. una cuenta que pasa a organizador, o la web de antes) ya no vuelve a subir todo lo que tiene la primera vez; solo sus cambios. Subirlo todo podía pisar datos más nuevos o incompletos del servidor (como el cover de torneos ajenos, que no se envía).
- Nota: la web es más lenta la primera vez (la base vive en el navegador con IndexedDB; el ranking tarda unos segundos en calcularse).

## Rondas que no se veían en la web (05/12) — app 0.4.3 (15)
- En la web (y en el ordenador) la fila de rondas (Ronda 1… Top 16, Top 8, Semifinal, Final) no se podía desplazar: Flutter solo deja arrastrar con el dedo, no con el ratón ni el trackpad, así que las rondas de la derecha quedaban ocultas.
- Arreglo para toda la app (`_DragEverywhere` en `app.dart`): se arrastra con cualquier puntero, también en las pestañas, las tablas anchas y la matriz de enfrentamientos.
- La fila de rondas lleva además una barra de desplazamiento visible, para que se note que hay más a la derecha.

## Cartas de Edison que faltaban (05/12) — app 0.4.4 (16)
- **XX-Saber Gottoms no salía**: la base de cartas se genera con el API de YGOPRODeck (`format=edison`) y a esa carta le falta la etiqueta "Edison" en el API, aunque es legal (Ancient Prophecy, 2009; no está en la lista de marzo de 2010; los mazos X-Saber de Edison la usan).
- Revisadas todas las cartas de la TCG anteriores a marzo de 2010 que el API no devuelve (60). Se añaden las 15 que salieron en sobres, Duelist Packs, tins o promos legales: Chain Material, Discord, Froggy Forcefield, Gladiator Beast's Battle Manica, Ido the Supreme Magical Force, Metabo Globster, Mutant Mindmaster, Psychic Tuning, Scrubbed Raid, Shiba-Warrior Taro, Synchro Control, The Wicked Avatar, The Wicked Eraser, Tuner's Scheme y XX-Saber Gottoms (todas a 3). No se añaden las de Hidden Arsenal 2 / Duel Terminal (Ally of Justice, Genex, Worm, Flamvell, X-Saber Wayne/Pashuul/Palomuro…, fuera del pool de Edison), las de premio (WCS/WCPS) ni Tyler the Great Warrior.
- `assets/cards/edison_cards.json` ya las incluye (3675 cartas). Para el futuro, `tools/cards/extra_edison.txt` + `build_card_db.py` las añaden al regenerar la base.
- **Imágenes**: el servidor de cartas (repositorio público `garaje-tcg-cartas`) aún no tiene las de estas 15; hasta volver a ejecutar su workflow, salen con su nombre en las listas.

## La app es sin fines de lucro (05/12)
- Corrección de Lachy: la app **no se cobra**; es una herramienta gratuita para organizar los torneos. Lo que se cobra es la entrada (cover) de cada torneo, para los premios. (Antes este documento decía que la app se cobraba semanalmente: era incorrecto.)
- Consecuencia legal (ver `docs/LEGAL_CARTAS.md`): las imágenes de cartas pequeñas para identificar cartas y mazos pasan a riesgo bajo-medio (uso legítimo defendible), siempre que la app siga gratis y sin anuncios, lleve el aviso de no afiliación y se retire cualquier imagen si Konami lo pide.

## Barra de Datos centrada, filtros iguales y botón de voz (05/12) — app 0.4.5 (17)
- **Ranking**: el buscador de jugador y el filtro de mazo tienen exactamente el mismo alto (48, `kFilterHeight`).
- **Títulos centrados** en Datos, Jugadores y Mi perfil (`homeAppBar`): a la izquierda van los botones propios de la pantalla (compartir en Datos, Mi perfil en Jugadores, editar en el perfil) con el mismo ancho que la barra fija de la derecha (calculadora, nube, ajustes), así el título queda en el centro. Los botones de la barra son compactos (40) para dejar sitio al título.
- **Calculadora: botón de voz** al lado de la X (centro de la pantalla). Reproduce `assets/sounds/fak.mp3` ("Fahh", 1,9 s, mono). El audio es el "Fahh Sound Effect" que aportó Lachy (05/12), extraído de su vídeo y recortado. Origen y licencia sin verificar: si alguien con derechos lo reclama, se retira o se cambia por una grabación propia (mismo nombre de archivo). Dependencia nueva: `audioplayers`.
- **Filtros iguales en toda la app** (`FilterDropdown` y `FilterSearchField` en `common.dart`, alto `kFilterHeight` = 48): campos con borde en los que se puede escribir para buscar (sin tildes) o elegir de la lista, con X para quitarlos. Se usan en Datos → Ranking (jugador y mazo) y en la ficha del mazo: Torneos (Jugador + Todos / Solo Top) y Partidas (Jugador y Rival a mitades; Todas / Victorias / Derrotas debajo, del mismo alto). Antes la ficha del mazo usaba desplegables sin borde ("Jugador: todos ▾").

## Compartir todas las listas del Top, tiempo de ronda y grillos (10/12) — app 0.4.6 (18)
- **"Compartir todas" (listas del Top) mandaba la lista de un solo jugador repetida**: las imágenes se generaban bien (comprobado: 8 imágenes distintas), pero desde la 0.4.2 se compartían en memoria y Android perdía su nombre; share_plus les ponía un nombre genérico y algunas apps (WhatsApp) las tomaban por la misma imagen. Ahora cada archivo va con su propio nombre (`fileNameOverrides`, p. ej. `lista_1_ana_….png`), sin repetirse (`_2`, `_3`… si coinciden). Lo mismo con los .ydk.
- **Calculadora: tiempo de la ronda**. Abierta desde Mi mesa, en el centro (al lado de los botones) se ve lo que queda de ronda, igual que en Mi mesa (verde, amarillo los últimos 5 min, rojo con "+" pasado el tiempo, gris en pausa; incluye el tiempo extra del juez). Desaparece al reportar el resultado. En duelo libre no sale.
- **Botón de grillos** al lado de la voz: reproduce `assets/sounds/grillo.mp3` (6 s del "canto de grillo" que aportó Lachy el 10/12, mono, con fundido al final). Origen y licencia sin verificar: si alguien lo reclama, se retira o se cambia por otra grabación (mismo nombre de archivo).

## Imagen de la lista con el diseño de Figma (12/12) — app 0.4.7 (19)
- La imagen de cada lista sigue el diseño de Lachy en Figma ("Yu-Gi-Oh! · Decklist export template"), **1440 × 1100**:
  - Fondo verde azulado (#1D2F33); a la derecha, la ilustración de la carta principal en todo el alto, que se funde hacia la izquierda y hacia abajo.
  - Arriba: logo, **GARAGE TCG**, torneo y fecha ("TORNEO #9 T4 2026 / 29/11/26"), raya, puesto en una etiqueta dorada (CAMPEÓN / 3º LUGAR; sin puesto no sale), jugador y el mazo en grande (se achica si el nombre es largo).
  - **MAIN DECK** (panel morado, 4 filas de 10 cartas de 70 × 100), **SIDE DECK** (turquesa) y **EXTRA DECK** (marrón), 15 cartas de 46 × 66 por fila, con "N CARTAS" a la derecha. Con más de 40 cartas en el Main (o más de 15 en Side/Extra) las cartas se achican para que todo quepa en el mismo tamaño de imagen. Las secciones vacías no salen.
  - Pie: "YU-GI-OH! / DECKLIST" y "GARAGE TCG · EDISON FORMAT". El diseño decía "· CUBA": se quita, como el resto de referencias a un país (decisión del 04/12).
- Se quitan los formatos **Actual** y **16:9**: compartir una lista ofrece **Imagen** o **Archivo .ydk**.
- Letra nueva para los textos monoespaciados: **IBM Plex Mono Medium** (licencia SIL OFL 1.1). Se usa el archivo original sin recortar (el nombre "Plex" es reservado y recortar la letra cuenta como modificarla). La licencia va en `assets/fonts/OFL-IBMPlexMono.txt` y sale en la lista de licencias de la app.
- Mismo diseño en la app y en la web. Código: `DeckListPoster` en `deck_list_export.dart`.

## Mazos que desaparecieron (13/12) — app 0.4.8 (20), servidor 1.24.0, migración 0014
- **Qué pasó**: el 13/12 a las 19:48 (hora local, después del torneo de ese día) un teléfono o navegador con la base vacía entró con una cuenta de organizador o administrador. Pudo ser una instalación nueva, la web en otro navegador o la web con los datos del sitio borrados. Al abrir, la app crea el catálogo de mazos (164) y la escala de puntos (22) con ids nuevos, y en su primera sincronización los subió sin bajar antes lo del servidor.
- **Por qué desaparecieron**: el servidor aceptó esas copias. En los demás teléfonos y en la web, cada mazo nuevo llegó con el mismo nombre que el de siempre, y la base local (nombre único por mazo) lo **reemplazó** (`INSERT OR REPLACE` borra la fila que choca). Las partidas, inscripciones y fotos de temporada seguían apuntando al mazo de siempre, ya borrado del teléfono: tier list, mazos de los torneos y estadísticas, vacíos. **En el servidor no se perdió nada**: los mazos de siempre siguen ahí, solo sobran las copias. (Ya había pasado algo parecido el 15/11 y quedaban 3 escalas de puntos repetidas.)
- **Reparación del servidor** (`npm.cmd run db:mazos`, `migrations/0014_mazos_duplicados.sql`): borra las copias (un mazo o escala con el mismo nombre que otro más antiguo y sin partidas, inscripciones ni fotos que lo usen) y vuelve a enviar los que quedan con un seq nuevo. Cada teléfono los recupera solo en su siguiente sincronización. Consulta previa sin cambios: `npm.cmd run db:mazos:ver` (copias que hay y qué cuenta subió cada tanda). Probada con la copia del 05/12 más 170 copias simuladas: quedan 170 mazos, 0 nombres repetidos y ninguna partida apunta a un mazo borrado. Se puede repetir.
- **Para que no vuelva a pasar**:
  - App: una base nueva **primero baja** lo del servidor y solo sube todo si el servidor está vacío.
  - App: al bajar un mazo, una temporada o una escala con la misma clave que otra de aquí, se queda **la más antigua** (ids UUID v7, ordenados por fecha). Si la de aquí es la nueva (el catálogo recién creado), se borra sin subirla y sus partidas e inscripciones pasan a la que llega (`keepOlderRow`, `test/sync_duplicates_test.dart`).
  - Servidor 1.24.0: rechaza (`duplicate`) un mazo con el mismo nombre, o una escala con el mismo Top Cut y puesto, que otro más antiguo.
- Las versiones anteriores de la app aún podrían repetirlo en un teléfono nuevo: tras instalar la 0.4.8, el administrador pulsa "Exigir mi versión" en Ajustes → Servidor.

## Ficha equivocada de Marlon (14/12) — migración 0015, sin cambios en la app
- **Qué pasó**: un jugador nuevo, Marlon (cuenta creada hace unos días; su único torneo es el Torneo #11 · T4 2026 del 13/12, con Gladiator Beast), quedó vinculado a la ficha "Marlon" de otro jugador, que jugó el Torneo #2 (11/10), el del 30/10 y el del 11/11. Al vincular, esa ficha tomó el nombre de la cuenta ("MARLON") y lo del 13/12 quedó a nombre del otro Marlon. (La copia del 05/12 confirma que la ficha se llamaba "Marlon", sin cuenta, apodo, teléfono ni Konami ID.)
- **Arreglo en el servidor** (`npm.cmd run db:marlon`, `migrations/0015_ficha_marlon.sql`; consulta antes y después: `npm.cmd run db:marlon:ver`):
  1. Ficha nueva para el Marlon nuevo con los datos actuales de la ficha (nombre, apodo, teléfono y Konami ID, que vinieron de su cuenta).
  2. Su inscripción, partidas, puntos, lista y penalizaciones del 13/12, más su solicitud y sus reportes de mesa, pasan a la ficha nueva.
  3. La ficha de siempre vuelve a "Marlon", sin apodo, teléfono ni Konami ID (como el 05/12), con sus 3 torneos.
  4. La cuenta del Marlon nuevo queda vinculada a la ficha nueva.
  - Todo con seq nuevo: los teléfonos lo bajan solos (el teléfono del Marlon nuevo vuelve a bajar todo al cambiar su ficha). Probada con la copia del 05/12 simulando el caso con el torneo del 11/11: se mueve solo lo de ese torneo, los otros torneos de la ficha quedan igual. Se puede repetir.
- Quedan dos fichas con el nombre Marlon (más "Marlon H"): conviene ponerle un apodo a cada una para distinguirlas.
- **Aviso al vincular** (app 0.4.8, va con el arreglo de los mazos): al elegir la ficha de una cuenta (aceptar una solicitud sin ficha, o Cuentas → vincular ficha), si la ficha ya jugó torneos se pregunta **"¿Es la misma persona?"** con cuántos torneos tiene y la fecha del último; por defecto no se vincula. Las listas para elegir ficha muestran debajo de cada nombre "3 torneos · último 11/11/26" o "Sin torneos". En las solicitudes, el botón para crear una ficha nueva sale siempre: antes se ocultaba si ya había una ficha con ese nombre, y eso empujaba a elegir la del otro jugador (`features/account/link_warning.dart`, `test/link_warning_test.dart`).

## Cuenta nueva: "¿Ya jugaste en Garage TCG?" (14/12) — app 0.4.9 (21), servidor 1.25.0, migración 0016
- **Por qué**: quedaban muchas fichas sin cuenta (52 de 101 en la copia del 05/12), y vincular a mano dio el caso de Marlon (14/12).
- **Al crear la cuenta** la app pregunta (obligatorio) **"¿Ya jugaste algún torneo en Garage TCG?"**:
  - **No, soy nuevo** → al confirmar el Gmail (con el código o a mano por un organizador) el servidor le **crea una ficha nueva** (sin torneos) con su nombre, apodo y teléfono, y la vincula. Así puede inscribirse enseguida (también con "Se aceptan solas").
  - **Sí, ya jugué** → la cuenta queda sin ficha hasta que **el administrador o el organizador** le vincule la suya. Reciben el aviso "Vincula su ficha" y en Cuentas aparece arriba, en "Por vincular su ficha", con "Sin ficha · dice que ya jugó". Al vincular sigue saliendo "¿Es la misma persona?" si la ficha tiene torneos. Si no encuentran su ficha: **Crear ficha nueva** (también para cuentas de antes sin ficha).
  - El jugador ve en Ajustes → Cuenta que su ficha está pendiente.
- **Servidor**: columna `accounts.played_before` (1 sí, 0 no, NULL cuentas de antes de la pregunta, que siguen como estaban). Migración `0016_fichas_nuevas.sql` (`npm.cmd run db:fichas`), **antes** de publicar la 1.25.0 (el registro escribe esa columna). La ficha se crea como una fila más de la sincronización (UUID v7, llega a todos). `POST /v1/admin/accounts/:id/new-player` (administrador u organizador). `GET /v1/admin/pending-accounts` devuelve además `toLink`. Pruebas en `test/accounts.test.mjs`.

## Mis listas (16/12) — app 0.5.0 (22), servidor 1.26.0 (sin migración), esquema local v16
- **Para qué**: cada jugador guarda en su perfil sus listas de mazo para consultarlas, decidir qué jugar y subir la suya en un toque si queda en el Top.
- **Decisiones de Lachy**:
  1. Las ve **solo el jugador**, y el **administrador** por soporte (las ve y comparte, no las cambia). El servidor no se las envía a nadie más (ni organizadores, ni rivales, ni visitantes).
  2. La lista del torneo la siguen registrando **solo los del Top**, al terminar, como hasta ahora. No hay lista obligatoria al inscribirse.
  3. Guardar, editar y borrar **necesitan conexión**. Si guardar falla, el editor deja un **borrador** en el teléfono y al volver a abrir esa lista (o "Nueva") pregunta si recuperarlo.
  4. Como mucho **10 listas** por jugador (lo comprueba el servidor).
- **Pantalla**: Mi perfil → pestaña **Mis listas** (icono de cartas). Cada lista: mazo (opcional, del catálogo), nombre, Main/Extra/Side, fecha de edición y notas. **Nueva** (importar .ydk o a mano, con el mismo editor y los mismos avisos de Edison), **Editar**, **Duplicar**, **Compartir** (imagen con el diseño de Figma o .ydk) y **Borrar**. El administrador la ve en el perfil de cualquiera como "Listas guardadas".
- **Cambios del 16/12 (antes de publicar)**: la lista **se llama como un mazo de la base de mazos** (elegirlo es obligatorio; ya no hay nombre libre) y lleva su imagen; si el mazo se renombra, la lista toma el nombre nuevo al editarla. Para distinguir dos listas del mismo mazo están las notas. Al tocar una lista se abre su **vista**: carta principal, mazo, notas, avisos y las cartas en **cuadrícula** (una imagen por copia, como las listas del Top), con Editar, Compartir, Duplicar y Borrar. **Crear y editar** usan el editor en **formato lista** (+ / − por carta).
- **Arreglo 17/12**: al guardar una lista nueva salía "Elige el mazo de la lista" aunque se hubiera elegido: el selector de mazos devuelve el **nombre** del mazo y se buscaba como si fuera el id. Ahora se busca por nombre en la base (también un mazo recién añadido). Prueba en `test/my_decks_test.dart`.
- **En el Top**: al tocar "Subir mi lista", si el jugador tiene listas guardadas, elige una (o "Empezar de cero") y se abre el editor con esas cartas para revisarla y subirla. Se guarda una **copia** en la lista del torneo: cambiar después la guardada no cambia la del torneo.
- **Datos**: tabla local `player_decks` (v16; `player_id`, `name`, `deck_id`, `main_deck`, `extra_deck`, `side_deck`, `featured_card`, `notes`). Solo se baja del servidor (`kPullOnlyTables`, sin disparadores: el teléfono no la sube por la sincronización). En el servidor son filas `player_decks` de `sync_rows`, guardadas con `POST /v1/my-decks` (nueva o cambiada) y `POST /v1/my-decks/:id/delete`. `player_decks` no está en las tablas que acepta la subida, así que nadie la cambia por otro camino.
- Pruebas: `server/test/sync.test.mjs` (privacidad, dueño, máximo 10, borrar) y `test/my_decks_test.dart` (borrador y pestaña).

## Copias por carta, cuadro del Top Cut y hora de Cuba (20/12) — app 0.5.1 (23), servidor 1.27.0, migración 0017
- **Copias por carta**: en el editor de listas (las del Top y "Mis listas") ya no se puede pasar de **3 copias** de una carta, ni del límite de la banlist de Edison (**prohibida 0, limitada 1, semilimitada 2**), sumando Main, Extra y Side. Al tocar "+" o añadir desde el buscador sale por qué no se puede. Al importar un .ydk se quitan las copias de más (primero del Side) y se avisa. Una lista de antes con copias de más no se guarda hasta corregirla. (`maxCopies`, `overLimit`, `enforceCopyLimits` en `deck_list.dart`.)
- **Cuadro del Top Cut**: en Rondas, en cuanto empieza el Top Cut aparece el chip **Cuadro** (antes de las rondas). Abre el cuadro en brackets: una columna por ronda (Top 16, Cuartos, Semis, Final), cada cruce con el puesto del Swiss, el nombre y los juegos ganados, el ganador resaltado y líneas hacia el cruce siguiente. Las rondas aún sin generar salen con "Por definir" (o con el ganador que ya se conoce), y al final el **campeón**; debajo de la final, el 3.er puesto. Se puede ampliar y desplazar. (`top_cut_bracket_page.dart`.)
- **Hora de referencia = Cuba (y la del servidor)**:
  - **Qué pasaba**: en noviembre de 2026 Cuba **no atrasó los relojes**: sigue en UTC-4 hasta el 7/11/2027 (nota del MINEM y el MTSS). Los teléfonos con la zona horaria vieja pasaron solos a UTC-5, y muchos jugadores adelantaron la hora a mano, así que su reloj interno quedó una hora por delante. La app usaba el reloj de cada teléfono. Por eso el tiempo de las rondas salía distinto en cada uno y la inscripción se cerraba antes (en esos teléfonos ya "eran" las 11:00 a las 10:00). Además, el servidor no entendía la hora guardada ("… -05:00" con espacio) y nunca cerraba la inscripción por la hora.
  - **Ahora**: cada respuesta del servidor trae su hora (`x-server-time`) y la app la usa como **ahora** (`appNow`, `core/time/community_time.dart`) para el reloj de las rondas (iniciar, pausar, reanudar y lo que queda, en todos los teléfonos y la web), los avisos de "quedan 5 minutos" y el cierre de la inscripción. Se recuerda la última diferencia para cuando no hay conexión.
  - La **hora de inicio** de un torneo es **hora de pared de Cuba**: se guarda con los números que escribió el organizador ("11:00" → `…T11:00:00.000Z`, flotante) y la app y el servidor la convierten con las reglas de Cuba (UTC-4 del segundo domingo de marzo al primer domingo de noviembre, UTC-5 el resto, y la excepción 2026–2027). Funciona igual tenga el teléfono la zona que tenga.
  - **Migración 0017** (`npm.cmd run db:fechas2`): pasa las fechas guardadas al formato flotante, con la hora que se escribió (sin la zona del teléfono).
  - **Orden**: instalar la 0.5.1 en el teléfono del organizador, `npm.cmd run backup`, `npm.cmd run deploy`, `npm.cmd run db:fechas2` y "Exigir mi versión". Las versiones anteriores de la app verían la hora de inicio cambiada.

## Calculadora al estilo "YGO Life Points Counter" (26/12) — app 0.5.2 (24), servidor 1.28.0

- Solo 1vs1. Cada lado (el de arriba girado) en un marco de líneas finas con esquinas cortadas; de centro a borde: opciones/temas y deshacer (ir adelante tras deshacer), LP en grande en cursiva con el último cambio al lado y barra por segmentos inclinados (colores de siempre), botones − ÷ + (÷ = la mitad), dado y moneda, girar y registro en las esquinas, y el reloj del jugador.
- − y + (o tocar los LP: restar) abren el teclado de ese lado: valor con signo (tocarlo cambia restar/sumar; el "00" automático en gris), cantidades rápidas 100/500/800/1000, 1–9, "←" (borra; vacío cierra; mantener borra todo), 0 e "=" (aplica; vacío cierra).
- Botón **Reiniciar** en la fila central, junto a los grillos (con confirmación). La fila central se reduce si no cabe.
- Se mantiene todo lo anterior: temas, relojes, tiempo de ronda, voz, grillos, registro, girar por lado, deshacer/rehacer.
- Ajustes (26/12, misma versión):
  - **Animación de LP**: cuentan hasta el valor nuevo, se tiñen de rojo (baja) o verde (sube), laten y, al bajar, tiemblan; la barra baja con ellos. Vive en el estado del lado, así también se ve al aplicar desde el teclado.
  - **Girar un lado**: los cuatro iconos de las esquinas (tema, deshacer/ir adelante, girar, registro) se quedan fijos; gira entero el bloque del medio (LP, barra, − ÷ + y dado y moneda) y, con el teclado abierto, el teclado. El reloj solo se da la vuelta a 180° (de lado no cabe girado). Los diálogos siguen orientados hacia ese jugador.
  - **Paleta**: solo el tema (reiniciar, registro y salir tienen su botón a la vista).
  - **Teclado**: sin las cantidades rápidas 100/500/800/1000.

### Partidas oficiales fuera de torneo (26/12) — misma versión 0.5.2 / servidor 1.28.0

- **Qué es**: sesiones (nombre, día, notas) donde el organizador o el administrador empareja a los jugadores que elige. Cada partida guarda jugador y mazo de cada lado, marcador al mejor de 3 (J1-empates-J2; vacío = pendiente) y una nota.
- **Aparte de los torneos**: tablas propias (`official_sessions`, `official_matches`, esquema v17). No entran en torneos, ranking, tier list ni estadísticas de jugadores y mazos.
- **Quién**: crear, emparejar y anotar solo organizador y administrador (`canManageOfficial`). Cualquier organizador puede corregir lo de otro (en el servidor son tablas compartidas, como las fichas). Lo ven todos, también visitantes.
- **Dónde**: tarjeta "Partidas oficiales" en Torneos → pestañas Sesiones, Tabla (V, D, E y % de victorias; orden: victorias, %, menos derrotas, diferencia de juegos) y Cara a cara. En el perfil, pestaña Historial: récord y partidas oficiales, aparte de los torneos.
- **Sincronización**: suben como las demás tablas y el servidor las envía a todos (`ALWAYS`). Las versiones anteriores ignoraban esas filas; al actualizar a la v17 la app vuelve a bajar todo una vez (borra `pull_seq`).
- Al fusionar mazos también se pasan los de estas partidas. La fusión de copias .gtcg no las incluye.
- **Despliegue**: `npm.cmd run deploy` (sin migración). Se puede hacer antes que la app: las versiones viejas las ignoran.
