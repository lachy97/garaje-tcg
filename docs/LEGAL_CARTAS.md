# Imágenes y datos de cartas: de dónde se pueden sacar legalmente (EE. UU.)

Análisis del 05/12/2026 para Garage TCG (uso en clubes de EE. UU.). **Corrección de Lachy (05/12): la app es sin fines de lucro**: no se cobra la app ni sus funciones, solo sirve para organizar los torneos; lo que se cobra es la entrada (cover) de los torneos. No es asesoría legal: antes de usarla en EE. UU., conviene que lo revise un abogado de propiedad intelectual.

## 1. Qué es de quién (ley de EE. UU.)

| Elemento | ¿Protegido? | Uso en la app |
|---|---|---|
| **Datos de la carta**: nombre, código (passcode), tipo, atributo, nivel, ATK/DEF, banlist | Son hechos. En EE. UU. los hechos y las recopilaciones sin creatividad no tienen copyright (Feist v. Rural, 1991). | **Riesgo bajo.** Es lo que guarda hoy `edison_cards.json` (código, nombre, tipo, copias). |
| **Reglas y mecánicas del juego** (Swiss, Top Cut, desempates, calculadora de LP) | Las ideas y sistemas de juego no tienen copyright (17 U.S.C. §102(b)). | **Riesgo bajo.** |
| **Texto de efecto** de las cartas | Konami lo considera protegido (YGOPRODeck lo indica en su pie). Textos cortos y funcionales: protección dudosa, pero no conviene copiarlo en masa. | Hoy **no se guarda**. Mantenerlo así. |
| **Ilustraciones / imágenes de las cartas** | Obras protegidas por copyright (Kazuki Takahashi / Studio Dice / Shueisha / Konami; derechos gestionados también por Nihon Ad Systems y 4K Media). | **Riesgo bajo-medio** en una app gratis sin fines de lucro (ver uso legítimo); alto si se cobrara. |
| **Nombres "Yu-Gi-Oh!", logos, marcas** | Marcas registradas de Konami. Se puede nombrar el juego para describir de qué va la app (uso nominativo), sin logos ni insinuar relación oficial. | Riesgo bajo si solo se nombra y se añade aviso de no afiliación. |

## 2. Fuentes analizadas

| Fuente | Datos | Imágenes | Conclusión |
|---|---|---|---|
| **YGOPRODeck API** (db.ygoprodeck.com) | Gratis, 20 peticiones/s, pide guardarlo todo localmente. No declara licencia ni prohíbe uso comercial. | Pide no enlazar sus imágenes (bajarlas una vez y alojarlas uno mismo), pero **no concede derechos**: su pie dice que imágenes y textos son © 4K Media / Konami y que no está afiliado. | **Datos: sí** (con crédito y respetando el límite). **Imágenes: no** dan permiso de Konami; alojarlas nosotros es copiarlas. |
| **Base de datos oficial de Konami** (db.yugioh-card.com, yugioh-card.com) | Términos: prohibido usar el sitio o su contenido con fines comerciales, copiar, publicar o vender sin permiso escrito; derechos reservados. | Igual: prohibido. | **No** usar (ni datos ni imágenes) sin permiso escrito. |
| **konami.com** | Términos: prohibida la reproducción, distribución, etc. de su contenido sin permiso. | Igual. | **No.** |
| **Guías de Konami para fans** (vídeos) | Solo vídeos/capturas de juego, solo residentes en Japón, sin fines comerciales. No cubren apps. | — | **No dan permiso** para una app. |
| **Yugipedia / Yu-Gi-Oh! Wiki (Fandom)** | El texto propio de la wiki suele ser CC BY-SA (exige atribución y compartir igual). | Las imágenes de cartas las suben como contenido no libre de Konami; la wiki no puede cederlas. | Útiles para **consultar** (banlists, sets). **No** para sacar imágenes. |
| **Format Library / edisonformat.net / Dueling Nexus / Duelingbook** | Webs de fans. | Usan las mismas imágenes de Konami sin licencia conocida. | **No** son fuente legal de imágenes (ni de los recortes de los mazos). |
| **Bases de simuladores (EDOPro / YGOPro, cards.cdb)** | Datos y textos recopilados por fans; los guiones tienen licencias propias. | Imágenes de Konami. | Datos: posible con su licencia; textos e imágenes: **no**. |
| **TCGplayer / Cardmarket APIs** | Acceso con aprobación y contrato; condiciones restrictivas. | Con licencia para su propio uso, no para terceros. | Solo si firmamos con ellos; **no** sirven por defecto. |

**Precedente**: en 2016 un despacho en nombre de Nihon Ad Systems envió una orden de cese a Dueling Network para retirar "toda la imaginería" del juego de cartas y de la serie; la web cerró. Era gratuita, pero era un simulador para jugar gratis (sustituía a comprar cartas), un caso distinto del nuestro.

**Uso legítimo (fair use, 17 U.S.C. §107)** con la app sin fines de lucro:
1. *Propósito*: sin lucro y con otro fin (identificar cartas y mazos al organizar torneos, no disfrutar del arte) → **a favor**. El cover de los torneos no lo cambia mientras la app no se cobre, no tenga anuncios ni se venda nada con las imágenes.
2. *Naturaleza*: ilustraciones creativas → en contra.
3. *Cantidad*: la imagen entera, aunque pequeña → algo en contra (las miniaturas pequeñas ayudan: Kelly v. Arriba, 2003; Perfect 10 v. Amazon, 2007).
4. *Efecto en el mercado*: no sustituye a comprar las cartas ni a un producto de Konami (a diferencia de un simulador para jugar gratis, como Dueling Network) → **a favor**.

Es una defensa razonable, no un permiso: Konami puede pedir que se retiren y hay que hacerlo. En la práctica tolera muchas webs de fans sin ánimo de lucro con imágenes (YGOPRODeck, Yugipedia, Format Library); la orden de 2016 fue contra un simulador del juego.

## 3. Lo que usa hoy Garage TCG

| Elemento | Origen | Riesgo |
|---|---|---|
| `assets/cards/edison_cards.json` (código, nombre, tipo, copias) | YGOPRODeck API | **Bajo** (hechos). Añadir crédito a YGOPRODeck. |
| Imágenes de cartas en las listas (`lachy97.github.io/garaje-tcg-cartas`, 7000+ imágenes) | Bajadas de YGOPRODeck y **publicadas por nosotros** en un repositorio público | **Medio**: es un banco público con todas las imágenes, más de lo que la app necesita (ver recomendación). |
| 160 imágenes de mazo (`assets/decks/*.webp`) dentro de la app | Recortes de ilustraciones (edisonformat.net, formatlibrary.com) | **Bajo-medio**: miniaturas para identificar el mazo, en una app gratis. |
| Pósteres que se comparten (tier list, listas, Deck Breakdown) | Con esas ilustraciones | **Bajo-medio**: informativas, sin venta. |
| Fotos propias de mazo que suben los organizadores | Usuarios | **Medio**: si son fotos de cartas, siguen siendo ilustraciones de Konami. Se protege con la vía DMCA (ver abajo). |
| Fondo `tierlist_bg.jpg`, logo, textura | Propios | Revisar que sean propios o con licencia. |

## 4. Opciones legales para las imágenes

1. **Licencia de Konami** (Konami Digital Entertainment, Inc., EE. UU.): la única forma de usar las imágenes oficiales con total seguridad (imprescindible si la app se cobrara). Hay que pedirla por escrito (los términos de Konami indican pedir consentimiento por escrito) y suele implicar contrato y regalías.
2. **Sin ilustraciones** (alternativa sin ningún riesgo): cada carta como una ficha dibujada por la app con su nombre, tipo (color de marco de monstruo/mágica/trampa, que no es una obra de Konami si se diseña de forma propia) y copias. Totalmente legal.
3. **Imágenes de mazo propias**: iconos o ilustraciones originales encargadas (con cesión de derechos por escrito) o generadas por nosotros sin copiar personajes reconocibles. Mientras tanto, el círculo con las iniciales que ya existe.
4. **Fotos que suben los usuarios**: permitirlas con condiciones: el usuario declara que tiene derechos; aviso y retirada (DMCA, 17 U.S.C. §512) con agente DMCA registrado en la Copyright Office y política de retirada. No elimina el riesgo si la app las usa como contenido principal.
5. **Enlazar a la carta en una web oficial** (en vez de mostrarla): legal y sin copiar; el usuario la ve fuera de la app.

## 5. Recomendación (actualizada: app sin fines de lucro)

**Riesgo con la app sin lucro: bajo-medio** para las imágenes, siempre que se cumpla todo esto:
- La app es gratis: sin suscripción, sin anuncios, sin donaciones a cambio de funciones. El cover del torneo es aparte.
- Imágenes **pequeñas** (miniaturas y la ilustración de la carta principal), solo para identificar cartas y mazos; nada de cartas a tamaño completo para imprimir.
- Aviso visible: "Yu-Gi-Oh! y sus imágenes son © Konami / 4K Media. Garage TCG es una herramienta de fans sin fines de lucro, no afiliada ni respaldada por Konami." y "Datos de cartas: YGOPRODeck".
- **Retirada inmediata** si Konami o sus representantes lo piden (y un correo de contacto visible para ello).
- El sitio de imágenes `garaje-tcg-cartas`: mejor que no sea un banco público de 7000+ imágenes. Opciones: dejarlo solo con lo que usa la app y sin índice, o que cada teléfono las baje de YGOPRODeck una sola vez (lo que ellos piden).

Si algún día la app se cobra o tiene anuncios, vuelve a ser riesgo alto (ver la versión original abajo).

### Versión original (si la app se cobrara)

- **Mantener**: datos de YGOPRODeck (sin textos de efecto), reglas, calculadora, rankings. Añadir en Ajustes → Acerca de: "Datos de cartas: YGOPRODeck" y "Yu-Gi-Oh! es una marca de Konami. Garage TCG no está afiliada ni respaldada por Konami."
- **Antes de cobrar en EE. UU.**: quitar las ilustraciones de Konami (imágenes de mazo empaquetadas, imágenes de cartas en listas y pósteres) y cerrar o vaciar el sitio público de imágenes `garaje-tcg-cartas`, salvo que se consiga una licencia de Konami.
- **Mientras sea simulación privada**: el riesgo es menor, pero el sitio público de imágenes ya es una distribución abierta; conviene cerrarlo o hacerlo privado igualmente.

## Fuentes
- YGOPRODeck API guide: https://ygoprodeck.com/api-guide/
- Konami (EU), términos del sitio Yu-Gi-Oh!: https://www.yugioh-card.com/eu/website-terms/
- Konami, términos de uso: https://www.konami.com/siteinfo/en/
- Konami, guía de vídeos de Yu-Gi-Oh! (Japón): https://www.konami.com/yugioh/guide/movieguideline
- Código de conducta Yu-Gi-Oh!: https://www.yugioh-card.com/en/about/code-of-conduct/
- Orden de cese contra Dueling Network (YGOrganization, 2016): https://ygorganization.com/cd-order-filed-against-dueling-network
- Yugipedia, política de imágenes: https://yugipedia.com/wiki/Yugipedia:Image_policy
