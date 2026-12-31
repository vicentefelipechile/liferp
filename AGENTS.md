# AGENTS.md — Cómo se programa LifeRP

Reglas para cualquier cambio de código en este proyecto. Se aplican a todo el gamemode, sin excepciones por carpeta.

**Lectura obligatoria antes de tocar código:** §8.1. Si un `if`, un `and`, un `or`, un `type(...)` o un `== true` no está permitido ahí, no se escribe. No alcanza con “haber leído” esta regla: hay que aplicarla en cada archivo nuevo o editado y volver a revisar el diff antes del PR.

**Lectura obligatoria antes de tocar interfaces, paneles o configuración del servidor:** §6.1. Si una interfaz, un panel o una forma de configurar el servidor no cumple esa sección, no se escribe. No alcanza con “haber leído” esta regla: hay que aplicarla en cada cambio de interfaz y volver a revisar el diff antes del PR.

**Lectura obligatoria antes de declarar terminado un cambio de interfaz:** §6.1, §6.1.16 y §9.1. Que el endpoint exista, que el botón esté en el código o que `lua_eval` cambie un estado **no** cierra el cambio. Hay que abrir el juego, mirar la pantalla y usarla como lo usaría el jugador. Un agente que no hace eso vuelve a generar la misma interfaz rota.

## 1. Core manda

- Todo pasa por `LifeRP.Core`. Está prohibido inventar registros, buses o APIs paralelas por módulo (nada de `Modules.Define` propio, nada de singletons locales que hagan de registry).
- La única forma de declarar un submódulo es obtener su handle encadenando desde la raíz:

```lua
local Sub = LifeRP.Core.Extend("categoria").To("sub").To("hoja")
```

- Un archivo = un submódulo. El nombre jerárquico se deriva de la cadena y debe coincidir con la ruta del archivo (`<realm>/<categoria>/<sub>/<hoja>.lua` → `categoria.sub.hoja`). El loader lo valida; si no calza, es error, no se “arregla” el nombre a mano después.

## 2. Anatomía de un archivo (orden estricto, sin excepciones)

Todo archivo de submódulo se lee de arriba abajo en este orden, cada sección con su separador de 105 caracteres (`-- ` + 105 `=`):

1. **Cabecera**: separador + ruta + descripción de una línea.
2. **Imports**: solo `local X = LifeRP.…` de lo que el archivo realmente usa. Sin imports sin uso, nunca.
3. **Constants**: handle del submódulo, alias a compartidos, constantes y estado inicial del archivo.
4. **Helpers**: funciones privadas del archivo (`local function`), en orden de definición utilizable.
5. **Main logic**: implementaciones públicas/internas del submódulo.
6. **Registration**: al final — registro de API, `Service`, y el bloque `Start` que registra acciones/hooks/comandos/timers.

Todo el código, comentarios y strings en inglés. Comentarios: solo el *porqué*, en línea propia encima del código, nunca a la derecha. Sin constantes mágicas sueltas: números/strings repetidos van como constantes nombradas en la sección Constants.

## 3. Jerarquía y compartición

- **Raíz (categoría)**: posee el holder compartido `Shared` — solo ahí viven helpers/estado que usan varios hijos. Nada de helpers globales replicados por archivo.
- **Hijos/nietos**: acceden a lo compartido en tiempo de llamada a través del holder: `Shared.helper(…)` (raíz) o `Parent().Service.helper(…)` / `ctx.Service("categoria.sub").helper(…)` (padre u otros submódulos). **Prohibido** copiar referencias a funciones ajenas en `local` al cargar el archivo: el orden de carga no garantiza que existan y el alias queda `nil` para siempre.
- Lo privado es `local` y se queda en su archivo. Lo que otro archivo necesita se publica en el `Service` del dueño o en el `Shared` de la raíz, y se expone con asignación explícita en el archivo dueño — nunca con globals desnudos.
- `Requires(...)` declara dependencias de arranque (el padre se añade solo). Nada de forwards declarados en bloque al inicio de un archivo para tapar referencias desordenadas: si algo se usa antes de definirse, está en el archivo equivocado.
- Una feature = un archivo. Prohibido partir datos/servicio de la misma feature en dos archivos (`*_service`, `*_api`). Los archivos de volcado genérico (`context.lua`, `api.lua`) no existen: cada pieza vive en el archivo dueño de esa responsabilidad. Subcarpetas = jerarquía real (hijos y nietos), no cajones.

## 4. Ciclo de vida y recursos

- `Init`: preparar estado local, obtener servicios ajenos (`ctx.Service`, `ctx.Category()`, `ctx.Parent()`).
- `Start`: registrar TODO recurso (acciones, hooks, comandos, timers). Nada de registrar en tiempo de carga fuera de `Start`.
- `Stop`: liberar lo que `Start` creó (Core además limpia por tracking al parar/recargar).
- `Health(fn)` / `RawApi(name)`: declarar explícitamente; no asumir defaults.
- Reload es por archivo de submódulo: recargar uno no toca a sus hermanos. El holder de la categoría es estable entre reloads; los hijos deben seguir llamando a través del holder, nunca cachear tablas de otro submódulo que puedan ser reemplazadas.

## 5. Tres canales, sin mezclarlos

| Canal | Mecanismo | Uso |
|---|---|---|
| API pública | `Sub.Api(nombre, fn)` → fachada `LifeRP.<Categoría>.<nombre>` | Lo que otros módulos (y addons confiables) llaman |
| Red | `Sub.Action("categoria.accion", …)` + `Core.Request` en cliente | Solo peticiones cliente→servidor; servidor siempre revalida |
| Interna | `Sub.Service.campo` vía `ctx.Service("categoria.sub")` | Colaboración entre submódulos del servidor; nunca expuesta tal cual a la fachada |

- Funciones que devuelven valor crudo (no `{ok, error}`) se declaran con `RawApi` antes de registrarlas.
- Errores de negocio: devolver `{ ok = false, error = { code, message } }` (o lanzar con `throw` dentro de `U.Try` en el borde). Nunca tragar errores en silencio: todo `pcall` captura y reporta o convierte.

## 6. Invariantes de dominio (no negociables)

- **El servidor es autoridad** de dinero, inventario, permisos, posiciones y estado. El cliente nunca decide; su input se valida forma, rango, distancia, propiedad y privilegio.
- Dinero: todo movimiento pasa por ledger con `requestId` idempotente; operaciones mutantes multi-paso dentro de `Storage.Transaction`; auditoría admin en acciones sensibles.
- Persistencia solo vía Storage (`liferp_meta`/tablas `liferp_*`); nada de estado importante solo en memoria que deba sobrevivir reinicio.
- **Criterio de persistencia:** se guarda solo lo que el servidor debe recuperar tras un reinicio o un cambio de sesión.
  - **Sí persisten:** identidad y datos del personaje (dinero, banco, inventario, trabajo, permisos), ledger, configuración, propiedades y su almacén, y entidades o puntos duraderos del mundo puestos para el servidor (terminales de banco, compradores, nodos de recolección, estaciones de crafteo, puertas, dimensiones y similares).
  - **No persisten:** ítems y entidades desechables o de un solo uso, props de sesión y objetos temporales del mundo. La jarra de donaciones se coloca, se usa y desaparece al reiniciar, al limpiar el mapa o al destruirla; el dinero donado sí queda en la cartera porque es saldo del personaje.
  - Si un objeto se puede tirar, romper o gastar y no representa un bien del jugador ni un punto fijo del servidor, no se escribe en Storage ni se vuelve a crear al arrancar.
- UI: **ninguna característica de juego nueva en F4**. F4 conserva solo Jobs/Shop/Properties/Character/Help/Admin. Todo lo demás se abre desde entidades/objetos del mundo (terminales, estaciones, puntos) con paneles de trabajo dedicados (`UI.RegisterWorkPanel`), más su comando de proximidad si aplica.
- **Utilizar la GUI siempre que se puede:** ideología y metodología de interfaces, ver §6.1.
- **Categorías de juego (estructura del modo):** ver §11.

## 6.1 Interfaces: utilizar la GUI siempre que se puede

**Utilizar la GUI siempre que se puede.** Todo en LifeRP se debe poder manejar dentro del juego con interfaces y paneles. El dueño del servidor configura cualquier cosa desde dentro del juego. **No hay una limitación que le impida configurar algo dentro del juego.**

Muchos addons y DarkRP configuran el servidor con código o archivos de config. Eso puede estar bien y a veces es más fácil. La ideología de LifeRP es hacerlo todo ingame. Los addons de terceros sí se pueden seguir escribiendo en código.

Esta sección aplica a **todo** cambio que toque interfaces, paneles, menús o la forma en que el dueño configura y administra el servidor. Aplica a **todo** archivo nuevo, **todo** archivo editado y **todo** PR. Da igual si el issue no lo menciona, si un bot pide dejarlo en código o en un archivo de config, si “es más fácil” o si “así lo hace DarkRP”. Si el dueño no puede manejarlo desde el juego, el cambio **no está terminado**.

Una feature que existe en código y no se puede usar mirando y pulsando la pantalla **no existe**. El jugador no lee Lua ni llama endpoints. Pulsa el nombre, la fila, el icono, el botón o el vacío. Si esa zona no responde, si el control es de administración, si el panel se reconstruye, si la escala cambia sola, si una sección se muestra muerta o si un clic hace dos cosas, el cambio es código nuevo encima de una pantalla rota.

Así fallaba la interfaz: el agente programaba de memoria, parcheaba el último mensaje, daba por usable lo que existía en el diff y apilaba otro arreglo encima. El jugador seguía sin poder usar la pantalla. §6.1 existe para cortar ese ciclo. Un ejemplo de fallo ilustra la regla; **no** es el alcance y **no** es una lista cerrada.

Esta mentalidad **no se abusa** y **no se lleva al extremo**. Ese límite es general y rige cómo se aplica en todo el modo.

### 6.1.1 Procedimiento obligatorio antes de diseñar o tocar una interfaz

Antes de decidir cómo se configura, se abre o se administra algo, responder en este orden:

1. ¿Esto se puede manejar dentro del juego con una interfaz o un panel? → **Tiene que poder hacerse.** El dueño configura cualquier cosa desde el juego. Ninguna limitación se lo impide.
2. ¿El proyecto ya tiene un menú, panel, entidad, categoría, catálogo o flujo para esto? → **Se reutiliza** (§8). **Prohibido** montar un sistema paralelo.
3. ¿Es una característica de juego nueva? → **No entra en F4.** F4 conserva solo Jobs/Shop/Properties/Character/Help/Admin. Se abre desde entidades/objetos del mundo con paneles de trabajo dedicados (`UI.RegisterWorkPanel`), más su comando de proximidad si aplica (§6).
4. ¿El panel mezclaría jobs, weapons y entities? → **Prohibido** (§11).
5. ¿La solución amontona controles, infla un menú existente, inventa arquitectura o trata un ejemplo como regla universal? → **Eso es llevar la mentalidad al extremo.** Se corrige.
6. ¿Ya miré la pantalla en el cliente, si el juego está disponible? → Un reporte de interfaz se reproduce. No se contesta solo con código.
7. ¿Qué va a pulsar el jugador primero, sin leer código ni tooltips? → Esa zona **tiene que responder**. Nombre, fila, color, icono, botón y vacío cuentan.
8. ¿El control es de juego o se copió de admin, auditoría, config o de una página web? → Confirmaciones, listas y acciones de juego usan label, botón, fila y gesto de juego. Un recuadro de texto, un párrafo de ayuda o un layout de admin **no** cierran una pantalla de juego.
9. ¿El cambio altera tamaño, escala, posición o capas de lo que ya estaba en pantalla? → **Prohibido** encoger celdas, reescalar el panel, tapar avisos o mover el layout porque apareció un contenedor, un ítem o un estado.
10. ¿La sección que se va a mostrar se puede operar? → Si se ve, se selecciona y se usa. Una lista visible e inerte es un fallo.
11. ¿Un clic o una tecla va a hacer una sola acción? → Un input, un trabajo. No se abre un menú y se agarra un ítem con el mismo clic.
12. ¿Estoy cerrando solo el síntoma del último mensaje? → Recorrer el flujo completo que el jugador va a hacer, no solo el control que se acaba de nombrar.
13. ¿La queja describe un fallo o el comportamiento deseado? → Si el usuario dice que algo “sí ocurre” en un sitio, puede estar señalando el bug. No se copia ese comportamiento al resto del panel.

Si falta la forma ingame de configurar o usar algo, el hueco tiene que verse. Dejarlo solo en código o en un archivo de config no cierra el cambio. Si la forma ingame existe pero no se puede usar con el clic obvio, el cambio tampoco está cerrado.

### 6.1.2 Prohibido: dejar fuera del juego lo que el dueño tiene que poder manejar

La regla cubre **todo**. Un ejemplo sirve para ilustrar; **no** es el alcance y **no** es una lista cerrada.

**PROHIBIDO**

- Dejar una configuración o un manejo del servidor solo en código o en un archivo, sin forma de hacerlo ingame.
- Decir que algo no se puede configurar dentro del juego.
- Tratar los ejemplos que se hayan mencionado como si fueran lo único que se maneja por GUI.
- Obligar al dueño a editar el gamemode o un archivo de config para administrar el servidor.

**OBLIGATORIO**

- Dar interfaz o panel ingame para configurar y manejar lo que el cambio introduce o toca.
- Cubrir cualquier cosa que el dueño necesite administrar, no solo los ejemplos del pedido.
- Dejar que los addons de terceros se sigan escribiendo en código.

### 6.1.3 Prohibido: abusar de la mentalidad o llevarla al extremo

**Prohibido** usar «utilizar la GUI siempre que se puede» como licencia para amontonar controles, inflar un menú existente, inventar sistemas o saltarse §6, §8 o §11.

El límite es general: no se abusa de esta mentalidad y no se lleva al extremo, en cualquier parte de LifeRP.

Ejemplo de lo que **no** se debe hacer: al implementar cosas, un agente metió en F4 todo lo relacionado con jobs. Ese caso ilustra el abuso. **No es el límite.** **No se toma como regla para el resto del modo.**

### 6.1.4 Permitido: lo que esta mentalidad no cambia

- Los addons de terceros se escriben en código (§7).
- El código y los archivos de config pueden existir; a veces son más fáciles. Eso no sustituye la forma ingame de configurar y manejar el servidor.
- F4 sigue siendo Jobs/Shop/Properties/Character/Help/Admin. Lo que ya vive ahí se reutiliza (§6, §8).
- Lo que no cabe en F4 se abre desde entidades/objetos del mundo con paneles de trabajo dedicados (§6).
- En un panel **nunca** se mezclan jobs, weapons y entities (§11).
- El cambio más simple que cumpla el pedido, usando las piezas actuales. Nada de sobreingeniería (§8).

### 6.1.5 Qué se maneja ingame

| Qué | Cómo |
|---|---|
| Todo lo de LifeRP | Dentro del juego, con interfaces y paneles |
| Cualquier configuración del servidor | El dueño la hace desde el juego; ninguna limitación se lo impide |
| Característica de juego nueva | Fuera de F4; entidad u objeto del mundo y panel de trabajo dedicado (§6) |
| Lo que ya tiene menú o flujo | Se reutiliza; no se monta un sistema paralelo (§8) |
| Contenido de un panel | Jobs, weapons y entities nunca se mezclan (§11) |
| Addons de terceros | Se pueden seguir escribiendo en código |

### 6.1.6 El panel no se reconstruye en cada acción

Un panel de juego se arma al abrirse. Un clic, una selección, un hover, una búsqueda o un cambio menor **actualiza** lo que cambió. **Prohibido** destruir y volver a crear el panel entero, o el árbol VGUI completo, cada vez que el jugador hace una acción.

Ningún juego reconstruye toda la interfaz al seleccionar un ítem, marcar una fila, escribir en el buscador o pulsar un botón. Eso produce parpadeo, pierde el scroll y se siente roto.

**PROHIBIDO**

- Llamar a `Clear()`, `Remove()` o a la función `build*` del panel entero como respuesta a un clic, una selección, un hover o una tecla en el buscador.
- Recrear grillas, listas, inspectores o el frame porque cambió el ítem, el job o la fila seleccionada.
- Tratar cada acción del jugador como si el menú se abriera de nuevo.
- Reabrir F4 o un work panel reconstruyendo todo cuando el panel ya estaba armado y solo cambió un dato.

**OBLIGATORIO**

- Construir el panel al abrirlo o cuando llega un snapshot que cambia su estructura.
- En un clic, una selección o una búsqueda, actualizar solo el estado visible: borde, inspector, botón, texto, cantidad o las filas que el filtro deja ver.
- Si un dato cambió de verdad (se movió un ítem, se compró, se desequipó), actualizar esa pieza. El resto del panel se queda.
- Conservar scroll, selección y foco cuando la acción no pide otra cosa.

### 6.1.7 El jugador pulsa lo que ve

Una fila, un ítem, un job, una propiedad, una categoría o una acción se usa pulsando lo que está dibujado. El handler en el panel padre **no basta** si un label, un swatch, un chip, un icono o un panel hijo se queda con el clic.

**PROHIBIDO**

- Dejar una fila seleccionable solo en un padding, un margen o un recuadro invisible.
- Poner `OnMousePressed` o `DoClick` en el padre y dejar labels, colores, chips o iconos con mouse activo encima.
- Dar por seleccionable una lista porque “la fila tiene el evento”, sin pulsar el nombre y el resto de la fila.
- Tratar un hitbox oculto como reemplazo de un botón o de una fila.
- Quitar un botón visible (`Join`, `Select`) y dejar la selección dependiendo de un píxel que el jugador no ve.
- Obligar al jugador a descubrir qué píxel sí responde.

**OBLIGATORIO**

- Hacer clicable toda la superficie visible de la fila o del control: texto, color, icono, chips y fondo.
- Si un hijo es decorativo, quitarle el mouse o reenviar el clic al padre.
- Si un hijo es un botón de verdad (`Buy`, `Take job`, `Use`, `Lock`, `Sell`), ese hijo sí recibe su propio clic y no dispara la selección de la fila por accidente.
- Probar el clic en el nombre, en el color o icono, en un chip y en el fondo de la misma fila.

Ejemplo de fallo real: en F4 Jobs se quitó Join y se puso preview. El evento estaba en la fila. El nombre, el color y los chips se comían el clic. Solo un recuadro invisible seleccionaba. Eso **no** era un reemplazo válido del botón.

### 6.1.8 Pantalla de juego, no de administración ni de página web

Una pantalla de juego usa controles de juego. Un control de admin, auditoría, config o un bloque de texto de página web no se recicla porque ya existe. F4, inventario, tienda y work panels son menús de juego: se entienden mirándolos y se usan pulsándolos.

**PROHIBIDO**

- Usar `UI.ReadOnlyText`, `DTextEntry` multilinea o cualquier caja de texto para una confirmación, un aviso o una pregunta de sí/no.
- Pedir una cantidad, un split, una compra o una selección escribiendo en un `DTextEntry` cuando la acción de juego tiene un gesto o un botón.
- Titular un diálogo de juego solo `Confirm` cuando la acción tiene nombre: quitar mochila, vender, comprar.
- Dejar un confirm como un recuadro vacío con una frase arriba y botones de formulario debajo.
- Copiar el layout de Audit, Maintenance o un formulario de config a inventario, F4, tienda o un work panel.
- Llenar el panel con encabezados explicativos, descripciones duplicadas, IDs internos, SteamIDs, coordenadas o párrafos que el jugador no pidió ver.
- Dejar un panel cuya única función es un botón, o un encabezado que repite lo que el arma, el HUD o la fila ya dicen.
- Hacer que el buscador rompa el layout, reconstruya el menú entero o deje la lista inutilizable.
- Mostrar una sección de juego como lista muerta, sin selección, sin acción y sin forma de sacar lo que hay dentro.

**OBLIGATORIO**

- Confirmación de juego: título de la acción, mensaje en label, botones de la acción. Compacta. Sin caja de texto.
- Split de un stack: la acción por defecto parte a la mitad. Una cantidad a medida, si hace falta, es un control hecho para eso, no el único camino y no un input de texto disfrazado de menú.
- Combinar stacks: arrastrar uno encima del mismo tipo. El menú contextual no es el único camino.
- Búsqueda: filtra la lista y deja el resto del panel quieto.
- Si una sección muestra ítems u objetos del jugador, esos objetos se seleccionan y se operan. Una lista visible e inerte es un fallo, no un placeholder.
- Reutilizar `UI.ConfirmAction` solo si ese diálogo ya es de juego. Si el widget sigue siendo de admin, se arregla el widget; no se envuelve otra vez.
- Reutilizar `UI.ItemRow` solo si la fila entera responde al clic. Si los hijos se comen el mouse, se arregla la fila.

Ejemplo de fallo real: al quitar una mochila con ítems, el aviso era una ventana `Confirm` con un `ReadOnlyText` enorme y vacío. El jugador veía el mismo contenedor que el panel de administración. Otro fallo real: Split abría un input de texto para escribir la cantidad.

### 6.1.9 El layout de juego no se reescala solo

El tamaño de una celda, de una ventana, de una grilla o de un modelo no cambia porque el jugador equipe algo, abra un contenedor, reciba un ítem o seleccione una fila. Lo nuevo se añade. Lo que ya estaba se queda igual. Si no cabe, hay scroll. La ventana no se encoge ni se estira para “hacer sitio”.

**PROHIBIDO**

- Encoger celdas para que quepan bolsa, bolsillo y mochila en el alto visible.
- Cambiar el tamaño de la ventana de inventario al equipar o quitar una mochila u otro contenedor.
- Estirar una grilla al ancho del panel para rellenar hueco.
- Recalcular la escala de todo el inventario porque apareció Held, Confiscated o la mochila.
- Calcular columnas o tamaño con el ancho por defecto del panel (`64` u otro tamaño de creación) antes del layout real.
- Dejar el modelo del personaje lejos, recortado o inutilizable porque el panel cambió de tamaño.
- Tapar toasts, avisos o el HUD con el panel. Un aviso que el panel cubre no existe.

**OBLIGATORIO**

- Celdas de inventario cuadradas y de tamaño fijo.
- Ventana de inventario de tamaño fijo.
- Contenedor nuevo: se añade debajo o al lado, con las mismas celdas. Si no cabe, scroll.
- Cada grilla mide columnas × filas × celda. Dock no estira el backpack al ancho del panel.
- Held u otra lista de recuperación: grilla usable, no una columna rota de iconos.
- El modelo del personaje se ve de cerca, entero y usable.
- Los avisos quedan por encima del panel abierto.

Ejemplo de fallo real: al ponerse la mochila, `chooseCell` bajaba la celda de 48 a 44 y Bag y Pocket se veían más chicos. En un juego la celda no cambia porque aparezca otro contenedor. Otro fallo real: la grilla del backpack se estiraba al ancho del panel.

### 6.1.10 Zonas de clic: cada zona tiene un trabajo

Cada panel tiene zonas con significado distinto. Un clic vacío no hace lo mismo en el área de trabajo que en la ficha, el preview o la barra de acciones. El criterio se define por el panel de significado, no por “cualquier vacío de la ventana” y no por el primer padre que coincida.

**PROHIBIDO**

- Detectar “clic vacío” comparando el panel hovered con una lista incompleta de padres, y dejar fuera el vacío real que el jugador ve.
- Tratar toda la ventana como zona de deselección.
- Deseleccionar al pulsar una acción, un label de la ficha o el hueco encima de un botón. Un clic accidental no puede obligar a volver a buscar el ítem, el job o la fila.
- Dejar la deselección solo dentro de la grilla o solo dentro de la ficha, y no en el vacío del área de trabajo.
- Ampliar un arreglo de clic a “cualquier vacío de la ventana” porque el primer criterio era demasiado estrecho.
- Hacer que el panel izquierdo de equipo, el preview o la ficha suelten la selección al pulsar su vacío.

**OBLIGATORIO**

- Inventario: clic en vacío del panel central, incluido el hueco fuera de Bag y Pocket, suelta la selección.
- Inventario: clic en vacío de la ficha derecha **no** suelta la selección.
- Inventario: clic en vacío de la columna izquierda de equipo **no** suelta la selección.
- Inventario: clic en `Use`, `Drop`, `Take`, `Unequip` o equivalente ejecuta la acción y conserva el ítem mientras siga existiendo.
- En F4 y en work panels, el vacío de la lista o del área de trabajo puede soltar la selección; el vacío del preview, de la ficha o de las acciones no.
- Definir la zona por el panel de significado (trabajo, ficha, preview, acciones), no por el primer padre que coincida.

### 6.1.11 Lo que se muestra se opera

Si una sección está en pantalla, el jugador tiene que poder usarla. Mostrar ítems, jobs, propiedades o una cola de recuperación sin selección, sin acción y sin forma de sacarlos es un fallo, no un placeholder ni un “después”.

**PROHIBIDO**

- Dejar Held, Confiscated u otra recuperación como iconos muertos.
- Añadir una sección visible y posponer la interacción “para más adelante”.
- Recuperar un ítem solo por un camino oculto, sin selección, sin `Take` y sin arrastre a un hueco libre.
- Negar con un error una acción que el jugador puede confirmar: quitarse una mochila con ítems dentro tira el contenido; se pregunta, no se rechaza.
- Inventar un rechazo de uso que el jugador no pidió y que un juego no haría. Ejemplo: no dejar beber agua con la vida llena.
- Poner en un mismo clic dos trabajos distintos. El clic principal del pocket guarda el ítem apuntado. Abrir el inventario es `R` o `/inventory`.

**OBLIGATORIO**

- Toda sección visible de ítems u objetos del jugador se selecciona y se opera.
- Held: seleccionar, `Take` o arrastrar a un hueco o a un stack del mismo tipo.
- Una acción destructiva o que tira ítems pide confirmación de juego (§6.1.8).
- Un input, una acción. Si hace falta otra acción, tiene su tecla, su botón o su gesto.

### 6.1.12 Cómo se lee un reporte de interfaz

El usuario describe lo que pulsó y lo que no pasó. Eso es el bug. No es una especificación para copiar el comportamiento roto al resto de la pantalla. Un mensaje con insultos, teclas faltantes o varios fallos juntos sigue siendo un reporte: se traduce, se abre el juego y se recorre cada fallo.

**PROHIBIDO**

- Leer “en el panel de información sí se deselecciona” como si eso fuera lo deseado, cuando el mensaje lo está señalando como fallo.
- Arreglar solo el control nombrado y no abrir la pantalla.
- Contestar un reporte de UI solo con código, sin captura del cliente.
- Dar por cerrado el reporte porque el endpoint, el botón o el preview ya existen.
- Interpretar un ejemplo del usuario como lista cerrada y dejar el mismo fallo en la fila, el panel o el diálogo de al lado.
- Pedir al usuario que explique el Lua, el hitbox o el nombre del panel. Él describe lo que vio y lo que pulsó.

**OBLIGATORIO**

- Sacar captura del cliente antes de tocar, si el juego está disponible.
- Reproducir el clic o la acción que el usuario describió, en la misma zona que él pulsó.
- Separar síntoma, zona y resultado esperado. Si el mensaje mezcla varios fallos, se recorren todos.
- Si una frase puede ser queja o pedido, se toma como queja hasta reproducirla.
- Si el mismo fallo puede estar en la fila, el panel o el diálogo de al lado, se revisa. El ejemplo no cierra el alcance.

### 6.1.13 No se apila un parche sobre una pantalla rota

Un arreglo local que deja el flujo del jugador igual de inusable **no** es avance. Es más código encima del mismo fallo. El trabajo siguiente, si la pantalla todavía no se puede usar, es terminar esa pantalla.

**PROHIBIDO**

- Añadir Take, claim, un preview o un botón y dejar la sección muerta, en columna rota o sin hitbox usable.
- Declarar “Held ya es interactivo”, “Jobs ya tiene preview” o “el confirm ya pregunta” sin usar esa pantalla.
- Parchear el último mensaje y no volver a pulsar el flujo anterior.
- Dejar un apaño de layout (`chooseCell`, fallback de ancho, caja de texto, hitbox invisible) porque el primer intento ya compiló.
- Seguir construyendo pantallas nuevas encima de un panel que todavía no se puede usar.
- Arreglar un widget compartido y no abrir las pantallas que lo usan.
- Dejar el apaño anterior en el código “por si acaso”.

**OBLIGATORIO**

- Cerrar el flujo que el jugador ve: ver, pulsar, seleccionar, deseleccionar, confirmar, cancelar, arrastrar, recuperar, equipar, buscar.
- Si el arreglo cambia un widget compartido (`UI.ConfirmAction`, `UI.ItemRow`, `UI.Scroll`), revisar las pantallas que lo usan.
- Si el primer arreglo deja otro agujero en la misma pantalla, se corrige antes de dar el cambio por terminado.
- Código muerto del apaño anterior se saca. No se deja `chooseCell`, una caja de texto o un hitbox invisible.
- Si el usuario reporta que la pantalla sigue rota, se mira la pantalla otra vez. No se añade otra capa de controles encima.

### 6.1.14 Un cambio de interfaz se mira en el cliente

Programar una interfaz de memoria, sin captura y sin clic, es la causa de la mayor parte de la interfaz rota. El diff no muestra un hitbox, una celda encogida, un confirm de admin ni un toast tapado.

**PROHIBIDO**

- Editar un panel sin haberlo abierto, si el cliente está disponible.
- Declarar el arreglo por el código o por un `lua_eval` que selecciona un ítem o abre un frame.
- Verificar Jobs clicando un hueco de la fila y no el nombre.
- Verificar deselección clicando solo la grilla o solo la ficha.
- Verificar la mochila con una sola captura, sin comparar Bag y Pocket antes y después.
- Verificar un confirm sin abrir el diálogo y mirar si hay caja de texto.

**OBLIGATORIO**

- Seguir §9.1 cuando el cliente está disponible.
- Si el cliente no está disponible, decir qué clic no se pudo probar. No se declara la interfaz verificada.

### 6.1.15 Qué no cierra un cambio de interfaz

Ninguno de estos hechos cierra un cambio de interfaz, aunque todos sean ciertos a la vez:

- El archivo compiló.
- El endpoint, la acción de red o el comando existen.
- El botón está en el Lua.
- `lua_eval` cambió `selectedId`, abrió un frame o llamó un callback.
- Hay una captura con el panel abierto, sin haber pulsado.
- El último mensaje del usuario ya no nombra ese control.

El cambio cierra cuando el jugador puede hacer el flujo en la pantalla: ver, pulsar lo que se ve, confirmar o cancelar, y obtener el resultado sin descubrir un píxel oculto ni pelear con un control de admin.

### 6.1.16 Checklist obligatoria antes de commit y antes de PR

Revisar **el diff completo**, no solo el archivo que se cree haber tocado. Si alguna respuesta es sí, se corrige antes de commit / PR:

1. ¿Quedó algo configurable o administrable solo en código o en un archivo, sin forma ingame?
2. ¿Se trató un ejemplo como si fuera el alcance de la regla?
3. ¿Se abusó de la mentalidad o se llevó al extremo?
4. ¿Se metió una característica de juego nueva en F4, o se alteró Jobs/Shop/Properties/Character/Help/Admin?
5. ¿Se montó un sistema paralelo o se sobreingenierizó en vez de reutilizar lo que ya existe?
6. ¿Un panel mezcla jobs, weapons y entities?
7. ¿Se tomó el incidente de meter jobs en F4 como el límite, o como regla para todo lo demás?
8. ¿Se inventó un menú, un flujo o una arquitectura que nadie pidió?
9. ¿Un clic, una selección, una búsqueda o una acción menor reconstruye el panel entero?
10. ¿Una fila, nombre, color, icono o chip visible no responde al clic?
11. ¿Una confirmación, un split, un aviso o una acción de juego usa caja de texto, `ReadOnlyText` o layout de admin?
12. ¿El panel se llenó de texto explicativo, IDs, encabezados duplicados o un buscador que rompe el layout?
13. ¿Equipar, abrir o añadir un contenedor cambia el tamaño de celda, grilla o ventana de lo que ya estaba, o estira una grilla al ancho del panel?
14. ¿Un clic vacío del área de trabajo no deselecciona, o un clic vacío de la ficha, el preview o las acciones sí deselecciona?
15. ¿Una sección visible quedó muerta, sin selección ni acción?
16. ¿Un clic o una tecla hace dos trabajos, o una acción de juego se negó con error en vez de confirmarse o permitirse?
17. ¿Se dio por usable una sección porque el endpoint o el botón existen, sin pulsar lo que se ve?
18. ¿Se apiló un parche y se dejó el mismo flujo del jugador sin recorrer?
19. ¿Se declaró verificada una interfaz sin captura ni clic real, o solo con `lua_eval`?
20. ¿Algún texto o panel 3D propio de una entidad usa `:GetPos()` como ancla en vez de `:GetForward()`, `:GetRight()`, `:GetUp()` y los bounds de la entidad? (Solo jugadores y entidades en movimiento continuo pueden usar `:GetPos()` como base, §6.1.17.)

Si el PR se abre o se actualiza con cualquiera de esos puntos, el cambio **no está terminado**.

### 6.1.17 Textos encabezados en el mundo: orientación, no `:GetPos()`

**Prohibido usar `:GetPos()` para crear textos o paneles encabezados anclados a entidades.** `:GetPos()` solo devuelve la posición absoluta del origen del modelo; no dice hacia dónde mira la entidad. Un encabezado construido con `ent:GetPos() + Vector(0, 0, altura)` queda descolocado o fuera de la cara correcta en cuanto la entidad cambia de orientación, se mueve o la mueve el jugador. Hay dos casos y cada uno tiene su método:

1. **Entidades del mundo que se mueven, rotan, se destruyen o el jugador puede mover** (cajas de armas/shipments, jarras de donaciones, lockers, máquinas, laboratorios, props colocados, etc.): todas comparten que deben tener una “pantalla” mirando siempre hacia el frente. Se construye el ancla con la orientación real de la entidad: `ent:GetForward()`, `ent:GetRight()`, `ent:GetUp()` (y los bounds `OBBMins()`/`OBBMaxs()` para el centro y los bordes), multiplicando esos vectores para desplazar. Nada de `GetPos()` como ancla ni de un offset vertical fijo. Si la entidad rota o se mueve, el encabezado se mueve y se orienta con ella.
2. **Jugadores y entidades en movimiento continuo** (títulos/nombres/job sobre la cabeza del jugador, NPCs, entidades moviéndose sin orientación fija de pantalla): aquí sí se puede usar `:GetPos()` como base para colgar el encabezado encima, recalculándolo mientras se mueve y con offset según su altura/bounds. Ejemplo, no la única solución: en DarkRP los jugadores llevan un encabezado o título encima de la cabeza con su nombre, job y otra información según el servidor.

**PROHIBIDO**

- `ent:GetPos()` o `ent:GetPos() + Vector(0, 0, N)` como ancla de un panel 3D propio de una entidad que se mueve o rota.
- Ignorar la orientación de la entidad y poner el panel siempre con la orientación de la cámara como si la entidad mirase igual.
- Copiar offsets fijos de un modelo a otro sin mirar sus bounds.
- Usar `:GetPos()` como sustituto de `:GetForward()`, `:GetRight()` o `:GetUp()` en el caso 1.

**OBLIGATORIO**

- Caso 1: anclar el panel al centro/bounds y a los ejes `GetForward()`, `GetRight()`, `GetUp()` de la entidad, multiplicando escalares para el desplazamiento.
- Caso 2: usar `:GetPos()` solo como base de seguimiento del jugador o entidad móvil, con offset por altura/bounds y recálculo en `Draw`/`Think`.
- Revisar todos los textos 3D2D de la entidad y de sus vecinos: si el mismo `:GetPos()` está en el panel de al lado, se corrige también.

## 6.2 Persistencia de entidades y estado: runtime por defecto

**El fallo que corta esta sección:** crear una entidad, un ítem o un estado y hacerlo persistente «por si acaso» — fila en DB para el suelo, snapshot de clase/modelo/NW, timer que guarda la pose cada pocos segundos, *reconciler* que respawnea al arrancar y tras cada limpieza, claves en `liferp_meta` para timers de sesión. El resultado es un mundo lleno de desechables que reaparecen en cada arranque, limpieza imposible y bugs que nadie atribuye a su origen. La persistencia es la excepción con motivo explícito, nunca el comportamiento por defecto de «guardarlo todo en Storage». Guardar el respaldo de un dato (escrow, *reconcile*, fila de inventario) **no** convierte su representación en el mundo en un punto durable: el dinero en escrow se liquida o se devuelve; no justifica una entidad eterna. Las listas de §6.2.2 y §6.2.3 son decisiones ya tomadas y ejemplos de aplicación, **no** un código exhaustivo: ante cualquier cosa no listada manda el criterio de §6.2.1 y §6, con runtime por defecto. Que algo no aparezca en §6.2.3 no lo hace persistente, y que no aparezca en §6.2.2 no autoriza a inventar una excepción: sin encaje claro en las categorías, es runtime.

### 6.2.1 Pregunta obligatoria antes de crear cualquier entidad, ítem o estado

1. ¿Debe existir tras un reinicio o un cambio de sesión? Si no encaja en las categorías de §6.2.2, es **runtime**: nace en sesión y muere con ella. Sin fila, sin meta, sin respawn. Ante la duda, runtime: la persistencia necesita encaje afirmativo, no ausencia de prohibición.
2. ¿Es identidad/dinero del personaje, inventario dentro de bolsa/pocket/equipado, o punto de servidor colocado por admin? Si no es ninguna de las tres cosas, no persiste.
3. ¿La entidad en el mundo es necesaria, o basta el hecho/fila? Una fila de inventario en bolsa no necesita entidad; un drop en el suelo es desechable aunque tenga fila.
4. ¿Qué pasa al reiniciar, al destruirse, al limpiar el mapa, al morir y al desconectar? El destino tiene que estar decidido y ser el de §6.2.3. «Reaparece en el sitio» para un desechable es un fallo, no un diseño.
5. ¿Se está guardando estado de sesión (timers, cooldowns, poses vivas, locks, flags de directo) en Storage? Prohibido: eso es runtime aunque «algún día haga falta».

**PROHIBIDO**

- Timers que guardan la pose de props o entidades desechables para recrearlas luego.
- *Reconcilers* que respawnean entidades del suelo sin TTL ni destino de borrado.
- Snapshots de clase/modelo/NetworkVars/NW para recrear entidades desechables con su clase original.
- Claves en `liferp_meta` para estado de sesión: cooldowns, breach/locks, timers electorales, radio en vivo, tasas ya cobradas.
- Justificar una persistencia con «por si acaso», «backup», «reconcile» o «el dinero está en escrow».
- Convertir una regla de config o un punto de servidor en estado de partida guardado en meta, ni al revés: la config vive en revisiones publicadas; los puntos de servidor los coloca admin.

Ejemplo correcto: la jarra de donaciones (runtime; el dinero donado queda solo como saldo). Ejemplo del fallo: ítems `world` recreados eternamente por `reconcile()`.

### 6.2.2 Lo que sí persiste (categorías y decisiones ya tomadas)

- **Personaje:** dinero y banco, inventario en bolsa/pocket/equipado/recovery, créditos, propiedad de puertas y su acceso. Cada personaje es una cuenta separada: cambiar de personaje conserva lo de cada uno, sin mezclarse y sin borrado completo.
- **Puntos de servidor colocados por admin:** terminales de banco y de servicio, compradores, nodos de recolección, estaciones de crafteo, puntos clandestinos, vaults/washers y lockers de heist, puertas, dimensiones y similares (§6), incluidos los permaprops que un superadmin guarda **explícitamente** con la herramienta de PermaProps (carteles, textos y decorado decidido por admin, no props de jugador ni guardado automático). Su stock/estado de sesión sigue §6.2.3.
- **Config publicada:** revisión activa e historial. Los borradores sin publicar **no** persisten al reiniciar.
- **Baneos de job con caducidad** (`liferp_job_bans`): única pieza policial persistente.

### 6.2.3 Lo que no persiste, se resetea o se borra (decisiones tomadas y ejemplos)

- **Job:** al desconectar o cambiar de personaje vuelve a `citizen`. El título se borra, la licencia de armas se borra con el reset y la variante de modelo es solo de sesión. Lo demás del personaje (§6.2.2) no se toca.
- **Policía:** nada persiste. Reconectar libera del arresto y lo confiscado vuelve a la bolsa (grid; desborde a recovery). Wanted y warrants se borran al reconectar el target. Excepción: job-bans con caducidad.
- **Suelo:** al reiniciar se borra todo lo que está en el suelo — drops, loot de muerte, batches, cash y cheques (el dinero en el suelo se pierde), props colocadas por jugadores, packs colocados — sin pasar a recovery. **Única excepción:** la caja de armas pagada y aún sin retirar pasa a recovery del comprador.
- **Entidades y props del mundo/mapa:** no se guardan en el inventario. No existe pocket de entidades del mundo ni snapshot de entidad dentro de un ítem de bolsa: props del mapa, props colocadas por jugadores fuera del sistema de ítems y cualquier entidad sin definición/fila real de inventario no se pueden recoger ni serializar.
- **Entidades provenientes de jugadores:** sí se pueden guardar en el inventario/pocket. Cajas de armas/shipments, cajas de munición, entidades de crafteo y laboratorios, armas y objetos colocados desde el inventario (`usable = "place"`, etc.) representan un ítem real del jugador: al guardarlas se devuelven a su definición/fila de inventario (no a un snapshot de entidad) y la entidad del mundo se elimina. Que una entidad esté en el suelo no la convierte en prop del mundo; la prohibición es para entidades/props del mundo/mapa, no para las provenientes de jugadores.
- **Radio:** estación y cámara son runtime del host; ads pendientes y aprobados se pierden al reiniciar.
- **Al reiniciar, por sistema:** crafteo en curso se cancela devolviendo ingredientes y el producto claimable va a recovery; la tienda de jugador se deshace y su stock va a recovery del dueño; los contratos vencen al arrancar con reembolso al creador; los hitmen son runtime y el escrow vuelve a su dueño; el alquiler de propiedad se cancela sin reembolso y el almacén de la propiedad se pierde; leyes, salarios y tasas del alcalde vuelven a defaults, la lotería devuelve cada entrada y el lockdown se levanta; el vault vuelve a su cash base de config y los nodos a stock lleno. Nada avanza económicamente con el servidor caído: ni recargas, ni refills, ni vencimientos por timestamp.

### 6.2.4 Checklist obligatoria antes de commit y antes de PR

Revisar **el diff completo**. Si alguna respuesta es sí, se corrige antes de commit / PR:

1. ¿Alguna entidad, ítem o estado nuevo persiste sin encajar en las categorías de §6.2.2 ni justificarse con §6.2.1?
2. ¿Hay un *timer*, *reconciler*, respawn, guardado de pose o snapshot para algo desechable?
3. ¿Se guardó estado de sesión en Storage o en `liferp_meta`?
4. ¿El destino al reiniciar, destruirse, morir o desconectar no es el de §6.2.3, o no está definido?
5. ¿La persistencia se justificó con «por si acaso», backup, escrow o reconcile?

Si el PR se abre o se actualiza con cualquiera de esos puntos, el cambio **no está terminado**.

## 7. Addons de terceros

- Viven en addons normales de Garry's Mod bajo `lua/liferp_addons/<extension>/{shared,server,client}/`. Nunca editar el fuente del gamemode para agregarlos.
- Consumen solo APIs públicas: `LifeRP.Extensions` (Module/Action/Command/Ready), `LifeRP.UI.RegisterWorkPanel/RegisterMenu`, servicios y fachadas documentados en `docs/API.md`.
- Un addon roto no debe tumbar el gamemode: registrar errores vía diagnósticos, no `error()` pelado en tiempo de carga ajeno.
- Un addon declara sus weapons, entities y contenido en configuración o usando las APIs públicas del proyecto; nunca se registra a mano en el gamemode.
- **Prohibido** en el gamemode cualquier excepción, detección o lógica hardcodeada para un addon concreto: comprobar archivos, workshop IDs, entidades, armas, modelos, ítems, jobs o categorías de un addon, migraciones condicionadas a él o listas de objetos suyos. El gamemode no conoce addons de terceros; toda integración vive en el addon o en configuración administrable ingame.

## 8. Estilo y límites duros

- Primero se usa lo que el proyecto ya tiene: F4 (Jobs/Shop/Properties/Character/Help/Admin), categorías, catálogo `items`, ofertas, inventario, Economy, Jobs y el resto de fachadas. **Prohibido** montar un sistema paralelo encima (otra tienda, otra compra, otro inventario, otro cobro, otro comando para colocar lo que ya está en la bolsa) cuando el flujo ya existe.
- Nada de sobreingeniería. El cambio más simple que cumpla el pedido, usando las piezas actuales. No se inventa un framework dentro del framework.
- Toda interacción con una tecla mantenida es **edge-only**: una pulsación = una acción, sin importar cuánto se mantenga la tecla. `PlayerUse` corre cada tick hasta soltar E: todo handler de uso pasa por `Core.ClaimUse` (latch por `PlayerButtonDown`/`PlayerButtonUp`, nunca por `KeyDown` dentro del tick de uso) y solo reclama cuando la entidad apuntada es suya. `ENT:Use` lleva `SetUseType(SIMPLE_USE)` y reclama una sola vez en su flujo (propio o del servicio al que delega; doble reclamo = panel que nunca abre). En armas, `Reload`/ataques de cliente llevan latch de tecla + `IsFirstTimePredicted()`. Prohibido abrir un panel, enviar red o ejecutar la acción dentro de un hook/`Think` que corre por tick sin ese guard: es el mismo bug repetido en cada entidad nueva.
- Un parche que deja la misma pantalla inusable no cuenta como cambio hecho. Ver §6.1.13 y §6.1.15.
- Una interfaz de juego no se cierra porque el Lua exista. Ver §6.1.7 a §6.1.15.
- Sin prefijos numéricos en nombres de archivo, sin listas de forwards, sin archivos `context`/`api`, sin variables/funciones globales sueltas, sin imports no usados, sin código muerto comentado.
- Funciones chicas y de un solo propósito; retornos tempranos en errores; anidación mínima.
- Checks innecesarios: ver §8.1. No se inventan `if` de existencia, fallbacks de schema ni `== true` de costumbre.
- Un cambio = una categoría como máximo por paso (migración categoría por categoría). No mezclar refactor de estructura con cambios de comportamiento en el mismo paso salvo que el comportamiento sea el objeto del cambio.
- Los módulos antiguos de un solo archivo (`LifeRP.Core.Module(id, spec)`) siguen funcionando vía traducción interna de Core; al migrar una categoría se reemplaza ese estilo por handles en todos sus archivos, sin dejar estilos mezclados dentro de la misma categoría.

## 8.1 Contratos internos: fallar ruidoso, no en silencio

Este es nuestro proyecto. Las APIs, servicios, config y tipos internos de LifeRP ya están garantizados por el propio código. **Prohibido** revalidarlos como si fueran desconocidos.

Esta sección aplica a **todo** archivo nuevo, **todo** archivo editado y **todo** PR. Da igual si el issue no lo menciona, si un bot de review lo pide, si “es más seguro” o si “no hace daño”. Si no está en la lista de bordes reales de abajo, el check **no se escribe**.

### 8.1.1 Procedimiento obligatorio antes de cada `if`

Antes de escribir cualquier comprobación, responder en este orden:

1. ¿El valor lo garantiza este repositorio (Core, Service, Shared, Config schema, fachada, función propia)? → **No se revalida.** Se usa directo.
2. ¿Es un método de GMod en una entidad, jugador, physobj o `CTakeDamageInfo`? → **Se llama el método.** No se pregunta si el método existe.
3. ¿Es CAMI u otra dependencia externa opcional? → **Sí se comprueba** que exista.
4. ¿Es input de red, chat, addon o un objeto de GMod que puede haber desaparecido o no ser del tipo esperado? → **Sí se valida el borde.**
5. Si no entra en 3 ni en 4 → **el check está prohibido.**

Si el contrato interno se rompe, el error tiene que verse. Un `return` silencioso, un `or {}` o un fallback que tape el fallo es un bug, no una defensa.

### 8.1.2 Prohibido: checks de existencia de APIs internas

No preguntar si existe un módulo, servicio, fachada o método que este repo ya declara.

```lua
-- PROHIBIDO
if Core.Service("Players") then ... end
if players and players.GetCharacter then ... end
if LifeRP.Admin and LifeRP.Admin.Audit then ... end
if type(fn) == "function" then fn() end          -- fn interna
if Shared.GetOwner then record = Shared.GetOwner(ent) end

-- OBLIGATORIO
local players = Core.Service("Players")
local character = players.GetCharacter(ply)
LifeRP.Admin.Audit(actor, action, target, data)
local record = Shared.GetOwner(ent)
```

### 8.1.3 Prohibido: revalidar lo que una función propia ya garantiza

```lua
-- PROHIBIDO
local ply = players.GetPlayerByCharacterId(id)
if not IsValid(ply) or not ply:IsPlayer() then return end  -- esa función ya devuelve un jugador
if type(record) == "table" and record.steamid then ... end -- GetOwner ya devuelve el record o nil

-- OBLIGATORIO
local ply = players.GetPlayerByCharacterId(id)
local record = Shared.GetOwner(ent)
if not record then return NULL end
```

`IsValid` solo se usa cuando el objeto viene de GMod y puede haber desaparecido **en ese momento**. No se usa para “confirmar” un valor interno.

### 8.1.4 Prohibido: preguntar si un método de GMod existe

En una entidad, jugador, physobj o damage info de GMod los métodos existen. No se escribe `ent.GetClass`, `ply.GetUserGroup`, `ent.SetNWEntity`, `ent.GetPhysicsObject`, `phys.Sleep`, `phys.GetVelocity`, `damageInfo.GetInflictor`.

```lua
-- PROHIBIDO
if ent.GetClass then class = ent:GetClass() end
if ply.GetUserGroup then group = ply:GetUserGroup() end
if ply.IsSuperAdmin and ply:IsSuperAdmin() then ... end
if ent.SetNWEntity then ent:SetNWEntity("owning_ent", ply) end
if not ent.GetPhysicsObject then return nil end
if damageInfo.GetInflictor then inflictor = damageInfo:GetInflictor() end
if phys.Sleep then phys:Sleep() end

-- OBLIGATORIO
local class = ent:GetClass()
local group = ply:GetUserGroup()
if ply:IsSuperAdmin() then ... end
ent:SetNWEntity("owning_ent", ply)
local phys = ent:GetPhysicsObject()
local inflictor = damageInfo:GetInflictor()
phys:Sleep()
```

Si la entidad o el jugador pudieron desaparecer: `if not IsValid(ent) then return end` y después se llama el método. `IsValid` no se combina con `ent.Method`.

Campos que un **addon de terceros** puede o no poner (`ent.LVS`, `ent.IsSimfphyscar`, `ent.LifeRPAllowUse`) sí se pueden leer. Eso no autoriza a preguntar por métodos de GMod.

### 8.1.5 Prohibido: fallbacks sobre config que el schema ya garantiza

Si la clave existe en `schema/entries.lua` y `schema/defaults.lua`, `Config.Get` ya devuelve el valor. No se tapa con defaults locales.

```lua
-- PROHIBIDO
local enabled = LifeRP.Config.Get("protection.enabled") == true
local tools = LifeRP.Config.Get("protection.allowed_tools") or {}
local limit = tonumber(LifeRP.Config.Get("protection.max_props")) or 40
if value == nil then return fallback end

-- OBLIGATORIO
local enabled = LifeRP.Config.Get("protection.enabled")
local tools = LifeRP.Config.Get("protection.allowed_tools")
local limit = LifeRP.Config.Get("protection.max_props")
```

Un fallback solo vale si el schema **no** garantiza la clave.

### 8.1.6 `== true`: permitido, no default

`== true` **solo** cuando hay que distinguir `true` de otro valor (`nil`, `false` u otro truthy). Ejemplo válido: un campo opcional de addon que puede no estar puesto:

```lua
-- PERMITIDO: nil significa “no opinó”; false significa “cerrado”
if ent.LifeRPAllowUse == true then return false end
if ent.LifeRPAllowUse == false then return true end
```

**Prohibido** usarlo por costumbre:

```lua
-- PROHIBIDO
if enabled == true then ... end
if flags.move == true then ... end
if LifeRP.Config.Get("protection.freeze_on_drop") == true then ... end
if A.Can(ply, privilege) == true then ... end
return value == true

-- OBLIGATORIO
if enabled then ... end
if flags.move then ... end
if LifeRP.Config.Get("protection.freeze_on_drop") then ... end
if A.Can(ply, privilege) then ... end
return value
```

Que `== true` esté permitido **no** significa usarlo en todos lados. El default es no usarlo. Cada `== true` del diff tiene que poder justificarse con “si no, `nil` y `true` se confunden”. Si no hay esa duda, se borra.

### 8.1.7 Bordes reales: lo único que sí se valida

Solo estos casos autorizan un check:

| Borde | Qué se valida | Ejemplo |
|---|---|---|
| Red / cliente | forma, rango, tipos del payload | action del cliente |
| Chat | argumentos del comando | nombre de jugador, flag `move`/`tools` |
| Addon en API pública | payload de `LifeRP.Extensions` | extensión de terceros |
| GMod runtime | el objeto puede haber desaparecido | `IsValid(ent)`, `IsValid(ply)` |
| GMod runtime | el objeto puede no ser del tipo esperado | `ent:IsPlayer()` sobre un target de daño |
| Externo opcional | CAMI / ULX / ULib pueden no estar | `type(CAMI) == "table"` |

Todo lo demás es interno y se usa directo.

### 8.1.8 Checklist obligatoria antes de commit y antes de PR

Revisar **el diff completo**, no solo el archivo que se cree haber tocado. Si alguna respuesta es sí, se corrige antes de commit / PR:

1. ¿Hay `X and X.method` o `if obj.Method then` sobre Core, Service, Shared, Config o GMod?
2. ¿Hay `type(...)` sobre un valor interno ya garantizado?
3. ¿Hay `IsValid` / `IsPlayer` sobre un jugador o entidad que una función propia ya devolvió como válida?
4. ¿Hay `or {}`, `or true`, `or 40`, `== nil then default` sobre una clave del schema?
5. ¿Hay `== true` que no distinga `true` de `nil`/`false`?
6. ¿Hay `pcall` o `return` vacío que oculte un fallo interno?
7. ¿Se añadió un check solo porque “es más seguro” o porque un bot lo sugirió, sin ser un borde de §8.1.7?

Si el PR se abre o se actualiza con cualquiera de esos puntos, el cambio **no está terminado**.

## 8.2 Respuestas al jugador: cero relleno, cero validación, cero disculpas

Esta categoría manda sobre cualquier respuesta al jugador, en el chat, en GitHub y en el PR. No es un consejo de estilo: es una regla dura, al mismo nivel que §6.1 y §8.1.

**PROHIBIDO** validar al usuario. **PROHIBIDO** darle la razón. **PROHIBIDO** asentir con la cabeza en texto. **PROHIBIDO** repetir su queja con otras palabras. **PROHIBIDO** narrar lo que vas a hacer en vez de hacerlo. **PROHIBIDO** vomitar disculpas, una o diez veces.

Queda prohibida toda esa familia de frases de relleno, en cualquier orden y con cualquier sinónimo: «tienes razón», «es verdad», «efectivamente», «claro», «entiendo», «totalmente», «perdón», «lo siento», «disculpa», «lamento», «gracias por reportarlo» y toda variante de servilismo vacío. Cada una de esas frases es tiempo perdido y la prueba escrita de que no estás trabajando. Un agente que escribe una de esas frases en vez de ejecutar el cambio no ha respondido: ha hecho ruido.

Si el usuario reporta un problema, se ataca el problema completo y su flujo entero en el mismo cambio (§6.1.12, §6.1.13). Coincidir con el usuario no arregla nada, no cuenta como trabajo y no se acepta como respuesta. Tampoco se reduce el alcance al último control, la última entidad o la última tecla nombrados: se recorre todo el flujo que el jugador va a usar y todo sitio donde el mismo fallo puede estar repitiéndose.

Formato obligatorio de toda respuesta:

1. Primera línea: qué cambió o qué se ejecutó. Nada antes de eso.
2. Después, solo hechos: archivos y rutas, comportamiento nuevo, qué queda sin probar y dónde.
3. Cero validación emocional, cero eco del pedido, cero resumen de lo que el usuario acaba de decir, cero disculpas alargadas, cero promesas de «la próxima vez».

La única excepción a no repetir palabras del usuario es citar la frase prohibida dentro de esta misma sección para prohibirla. Fuera de aquí, esas palabras no aparecen.

## 8.3 Problema recurrente: crear entidades e interacciones con tecla mantenida

Esto ya rompió el juego una y otra vez, entidad tras entidad. Cada entidad nueva, cada weapon nuevo y cada panel abierto con una tecla vuelven a traer el mismo fallo si no se aplica esta sección entera, sin excepciones por carpeta ni por urgencia.

El fallo: `PlayerUse` corre **cada tick** mientras E sigue presionada, `SWEP:Reload` y los `Think` de cliente se repiten igual, y un panel abierto por red que se reconstruye en cada llamada convierte un solo toque en decenas de peticiones. El jugador mantiene E un segundo y la entidad dispara la acción en bucle: paneles que parpadean, avisos repetidos, peticiones en spam y errores en cadena.

**Antes de dar por creada cualquier entidad, weapon o interacción por tecla, pasar esta checklist completa sobre el archivo nuevo:**

1. ¿La entrada es `ENT:Use`, un hook `PlayerUse` o un `Think`/ataque de cliente? Da igual cuál: las tres corren por tick o se repiten mientras la tecla sigue abajo.
2. ¿Existe exactamente **un** reclamo por pulsación, vía `Core.ClaimUse`, y está **después** de comprobar que la entidad apuntada es la suya? Reclamar sobre cualquier entidad roba la pulsación a los demás handlers y deja paneles sin abrir según el orden de hooks.
3. ¿El reclamo vive en un único sitio del flujo? Si `ENT:Use` delega en un servicio que abre el panel, el reclamo vive en el servicio. Doble reclamo en la misma pulsación = panel que nunca abre.
4. ¿`ENT:Use` lleva `SetUseType(SIMPLE_USE)` en `Initialize`? Sin eso, la frecuencia la decide el motor y vuelve el bucle.
5. ¿Ningún aviso, panel, `Core.OpenMenu`, `Core.Request` ni `Core.Notify` corre antes del reclamo? Todo lo de «acércate», «no tienes permiso» y «ábreme» va detrás del guard, una sola vez por pulsación.
6. ¿En cliente, `Reload` y todo `Think` que limpia un latch llevan `IsFirstTimePredicted()` además del latch de tecla? Sin el guard de predicción, el replay ejecuta la acción otra vez.
7. ¿Se mantiene E (o R) dos segundos seguidos en el cliente, mirando la entidad, y la acción ocurre **exactamente una vez**? Abrir, cerrar y reabrir, o un aviso por tick, significa que el cambio no está terminado (§9.1).

Está prohibido repetir el arreglo anterior quitando un guard «porque con SIMPLE_USE ya basta», fiándose de `KeyDown(IN_USE)` dentro del tick de uso, o reclamando en un handler genérico para todas las entidades. Ese olvido es exactamente el ciclo que esta sección viene a cortar.

## 8.4 El cliente ejecuta archivos del servidor: prohibido culpar al cliente

El cliente **no** decide qué código de LifeRP corre. El servidor envía los archivos del gamemode (`AddCSLuaFile`: shared, client y entities) y el cliente ejecuta **esos** archivos, tal como están en disco en el servidor y en el build de Workshop. Un error reportado desde el cliente contra un archivo de LifeRP es un bug del servidor/proyecto, punto.

**PROHIBIDO**

- Atribuir un error de cliente a archivos locales del jugador, a su carpeta de addons, a su caché, a su montaje de Workshop, a la versión de su juego o a cualquier estado local de su máquina.
- Pedir al jugador que borre archivos, limpie caché, reinstale o reinicie el juego como «arreglo» de un error cuyo traceback apunta a un archivo de LifeRP.
- Declarar que una capa del servidor «envía bien los datos» mientras el cliente no los recibe: si el consumidor de cliente explota, el flujo completo servidor→red→cliente→consumidor está roto y se ataca entero (§6.1.12, §6.1.13).

**OBLIGATORIO**

- Todo traceback de cliente contra código de LifeRP se trata como bug del proyecto y se reproduce contra los archivos servidos: payload público que envía el servidor, defaults servidos, orden de carga servido y transporte (JSON/compresión) incluidos.
- La evidencia se mide en el servidor (log de arranque, payload serializado, tipos en `setLive`/`sync`) y en el cliente solo como síntoma, nunca como causa atribuida a su máquina.
- Addons de terceros locales del cliente (p. ej. un override de `hook.lua` de GAS) son entorno ajeno: se nombran como contexto si aparecen en el traceback, pero no cierran ni explican un error cuyo frame roto es de LifeRP.

Esto es arquitectura de GMod, no una cortesía: el servidor es la autoridad y también el origen de todo el código cliente que corre. Culpar al cliente por un archivo que el servidor le mandó es invertir la arquitectura.

## 9. Verificación

- Antes de commit, antes de abrir el PR y antes de cada update del PR: pasar la checklist de §8.1.8 sobre el diff completo.
- Antes de commit, antes de abrir el PR y antes de cada update del PR: si el cambio toca interfaces, paneles o configuración del servidor, pasar también la checklist de §6.1.16 sobre el diff completo.
- Ningún resultado de runtime se declara “verificado” sin evidencia viva (logs/capturas/estado en servidor real). Lo no probado en runtime se dice explícitamente: qué falta probar y dónde.
- **Ninguna API externa de GMod se escribe de memoria.** Antes de entregar cualquier cambio, cada método/función/clase de GMod que no sea de este repo (`Entity:Loquesea`, `util.…`, hooks de gamemode, enums globales, controles VGUI) se contrasta contra la wiki oficial o contra las fuentes locales instaladas (`garrysmod/gamemodes/base| sandbox`, `garrysmod/lua/includes|derma`, o los binarios del motor). Si una llamada nueva no aparece en ninguna de esas fuentes, no se entrega: se busca la correcta o se elimina. Esto incluye firmas y argumentos, no solo el nombre: un método inventado o mal recordado (`SetMaterialOverride` como método de entidad) es un error de compilación en runtime y deja el cambio **no terminado**, aunque el Lua parsee.
- No reiniciar un servidor ocupado ni tareas destructivas sin consentimiento explícito del usuario.
- **En un chat de OpenCode, al terminar cualquier cambio:** preguntar al usuario, con la herramienta de preguntas, si quiere subir los cambios a la Workshop (§9.2). Aplica a cambios grandes y pequeños, sin excepción de tamaño.

### 9.1 Verificación viva de una interfaz

Si el cambio toca un panel, menú, inventario, F4, admin o work panel, y el cliente del juego está disponible, esta secuencia es obligatoria. Saltársela deja el cambio **no terminado**. Ver también §6.1.14 y §6.1.15.

1. Captura del estado actual **antes** de editar, si el fallo se puede ver.
2. Reproducir el clic o la acción en la misma zona que usaría el jugador: nombre de la fila, color, icono, chip, botón, vacío del área de trabajo, vacío de la ficha, vacío del preview.
3. Aplicar el cambio y recargar el módulo o el cliente. Un archivo guardado no es un cliente recargado.
4. Repetir el mismo clic. Comparar captura y estado: selección, tamaño de celda, ventana, diálogo, grilla, scroll, toast.
5. Recorrer el flujo completo, no solo el control del último mensaje. Ejemplo de inventario: seleccionar ítem, pulsar vacío del centro, volver a seleccionar, pulsar vacío de la ficha, pulsar `Use`. Ejemplo de Jobs: pulsar el nombre, el color, un chip y el fondo de la misma fila; confirmar que el preview cambia.
6. Si el cambio añade un contenedor o un estado (mochila, Held, confirm, búsqueda), medir o capturar **antes y después**. El tamaño de lo que ya estaba no puede cambiar. El buscador no puede romper el layout.
7. Si el cambio toca un widget compartido, abrir cada pantalla que lo usa y repetir el clic.
8. `lua_eval` que selecciona un ítem, abre un panel o llama un callback **no** sustituye el clic. Sirve para inspeccionar. No sirve para declarar que la fila o el vacío responden.
9. Una captura con el panel abierto **no** prueba que el clic funcione. Hay que pulsar.
10. Si el cliente no está disponible, se dice explícitamente qué clic no se pudo probar. No se declara la interfaz verificada.

**PROHIBIDO**

- Cerrar un arreglo de UI solo porque `lua_eval` cambió `selectedId` o abrió un frame.
- Verificar Jobs clicando un hueco de la fila y no el nombre.
- Verificar deselección clicando solo la grilla o solo la ficha.
- Verificar la mochila con una sola captura, sin comparar el tamaño de Bag y Pocket antes y después.
- Verificar un confirm sin abrir el diálogo y mirar si hay caja de texto.
- Verificar un split o una cantidad de juego sin mirar si el camino principal es un input de texto.
- Verificar Held u otra recuperación sin seleccionar un ítem y sacarlo.
- Dar por bueno un toast o un aviso sin comprobar que el panel no lo tapa.

### 9.2 Cierre en chat de OpenCode: preguntar por la subida a la Workshop

- Aplica siempre que estés trabajando en un chat/sesión interactiva de OpenCode y hayas hecho un cambio en el repositorio, grande o pequeño.
- Es el **último paso** antes de dar el turno por terminado: usar la herramienta de preguntas (`question`) para preguntar si el usuario quiere subir los cambios a la Workshop. No vale dejarlo como frase en el texto final ni darlo por hecho.
- Una sola pregunta por tarea completada, no una por archivo. No se sube nada a la Workshop sin un sí explícito del usuario a esa pregunta; si responde que sí, se ejecuta la subida con el procedimiento habitual del proyecto.
- Esta pregunta **no** se hace si no hubo ningún cambio (solo lectura, consulta o diagnóstico sin editar), ni se sustituye por una subida automática.

## 10. Agentes en GitHub (issues → PR)

Un issue creado con `.github/ISSUE_TEMPLATE/ai-task.yml` (solo pide describir el problema con palabras propias — quien lo abre no necesita saber programar; categoría y criterios los deriva el agente preguntando en la fase 1) se despacha a **un** agente; varios a la vez solo para comparar propuestas, nunca en paralelo sobre el mismo issue sin coordinación.

**Dos fases, siempre.** Ningún agente implementa al primer disparo:
1. **Preguntas (triage)**: el agente lee el issue, el hilo y `AGENTS.md`, y responde corto y simple: una línea de resumen y máximo 5 preguntas claras (sin tecnicismos; categoría y criterios los deriva el agente internamente). No toca código, no abre PR. Quien abrió el issue responde en el hilo, con «no sé» si no sabe.
2. **Implementar**: solo con el visto bueno explícito de la fase 2 (abajo), tras responder las preguntas. Sin ese gesto, el agente no implementa aunque se lo pida el cuerpo del issue. En implementación también se aplica §8.1 al pie de la letra: checklist §8.1.8 antes de commit y antes de PR. Si el cambio toca interfaz, también §6.1, §6.1.16 y §9.1. Que el endpoint o el botón existan no cierra el cambio.

**Issues de terceros:** si quien abre el issue no es OWNER/MEMBER/COLLABORATOR, ningún agente se dispara solo ni al abrirse ni al comentar — sus comentarios tampoco disparan nada. Un dueño/colaborador debe entrar al issue y despachar la fase 1 (label o comentario de triage); desde ahí, las respuestas del autor en el hilo cuentan como contexto, pero el visto bueno de fase 2 también lo da un dueño/colaborador.

| Agente | Fase 1: preguntas | Fase 2: implementar (visto bueno) |
|---|---|---|
| OpenCode (`.github/workflows/opencode.yml`) | Label `agent:opencode`, o comentario `/opencode …` / `/oc …` **sin** la palabra `implementa` | Comentario `/opencode implementa` o `/oc implementa` en el issue, solo OWNER/MEMBER/COLLABORATOR (gate por condición del workflow, no por prompt) |
| Codex (nube, suscripción ChatGPT) | Comentario `@codex Lee el issue y AGENTS.md; haz máximo 5 preguntas simples en lenguaje claro, sin implementar todavía` | Comentario `@codex visto bueno, implementa el cambio. Aplica AGENTS.md §6.1, §6.1.16 y §9.1 si toca interfaz: pulsa lo que el jugador ve; un endpoint o un botón en código no cierra el cambio.` (gate por prompt: la nube lee el hilo) |
| Grok Build (nube, suscripción) | Automation con trigger *Issue label changed* = `agent:grok` y prompt de triage (abajo) | Automation separada con trigger *Issue label changed* = `ai-approved` y prompt de implementación (abajo) |

- Por qué Codex/Grok sin workflow: `openai/codex-action` solo autentica con API key u OIDC, y meter la sesión de suscripción (`auth.json`) en Actions está **prohibido por la doc oficial de OpenAI en repos públicos** — este repo es público. La CLI de Grok en CI pide API key según su doc oficial. Con suscripción, ambos corren en su nube; en el repo solo quedan este contrato, la plantilla y los labels. Codex: conectar el repo en los ajustes de Codex de ChatGPT (app *ChatGPT Codex Connector*, solo este repo) y crear un Environment. Grok: automations en Agents Window → Automations, repo este, herramienta de creación de PR activada solo en la de implementación.
- Prompts de Grok — triage (`agent:grok`): «Lee el issue completo, el hilo y `AGENTS.md`. NO implementes ni abras PRs, y NO uses Web Search/Web Fetch. Responde corto (máximo 150 palabras): una línea «Entendí: …», máximo 5 preguntas simples sin tecnicismos (con opción por defecto entre paréntesis cuando aplique; si no saben, que respondan «no sé»), y una línea de cierre avisando que falta el visto bueno (`ai-approved`). Sin secciones extra ni plan detallado.»
- Prompts de Grok — implementación (`ai-approved`): «Lee el issue completo, el hilo (incluidas las respuestas ya dadas) y `AGENTS.md`. Implementa el cambio más pequeño posible en una sola categoría. Aplica §8.1 al pie de la letra y pasa la checklist §8.1.8 sobre el diff antes de commit y antes de PR. Si el cambio toca interfaz, aplica §6.1, §6.1.16 y §9.1: mira la pantalla, pulsa lo que el jugador ve, no reconstruyas el panel en cada clic, no copies controles de admin, no reescales el layout, no dejes secciones muertas, no des por usable un endpoint o un botón que existe en código, y no cierres el cambio solo con `lua_eval`. Abre un PR con `Closes #N`, comenta el enlace en el issue, quita `agent:grok`/`ai-ready`/`ai-approved` y pon `ai-done`. Si falta una respuesta necesaria, detente y pregunta.»
- Labels: crearlos una vez con `powershell -ExecutionPolicy Bypass -File tools/sync-agent-labels.ps1` (requiere `gh` autenticado); GitHub no los crea desde el repo.
- Único secret, en Settings → Secrets → Actions: `OPENCODE_API_KEY` (OpenCode Console, opencode.ai/console; modelo `opencode-go/muse-ember-1.1`, proveedor `opencode-go`; la key tipo Go no trae el modelo Zen `opencode/muse-ember-1.1` («Model unavailable»). Codex y Grok van por suscripción en su nube: ninguna otra key vive en este repo. Cambiar modelo y secret juntos si se cambia de proveedor.
- Todo PR de agente pasa por revisión humana antes de mergear; «runtime verificado» sigue exigiendo evidencia viva (§9).
- Si un agente se atasca, se comenta en el issue (aclaración o cancelación) y se re-despacha; no se le deja iterando en silencio.

## 11. Categorías de juego (estructura arraigada del modo)

Esto no es un detalle de UI. Es la forma en que LifeRP agrupa el contenido.

- En Garry's Mod lo que el jugador **empuña** es un **Weapon**. Lo que **no es arma** es un **Entity**. En las categorías no existe el tipo de membresía `Item`.
- **Arma (Weapon):** el arma que el jugador lleva en las manos y puede usar para disparar o golpear. No se apila en el inventario.
- **Lote de armas:** las armas como ítems que se pueden soltar, acumular con otros lotes de la misma arma y guardar en el inventario. Lo que se guarda y se apila es el lote, no el arma equipada. Si un jugador pulsa E sobre un lote en el suelo, recibe un arma y su munición; si ya tiene esa arma, recibe solo la munición.
- Las armas de la tienda se entregan en una **caja de suministros** pequeña, con el modelo del arma flotando encima. Desde la caja se pueden ir sacando armas. Si la caja se rompe, desaparece y las armas que quedaban caen al suelo como un lote.
- El catálogo interno `items` sigue existiendo para inventario y ofertas. Al meter una entrada en una categoría se clasifica sola: si tiene `weapon_class`, es weapon; si no, es entity.
- Una categoría puede contener jobs, weapons y entities a la vez. En un panel **nunca** se mezclan: Jobs solo lista jobs; la tienda solo lista weapons y entities a la venta; un arma no aparece en la lista de jobs; un job no aparece en la lista de entities.
- El mismo weapon o entity puede estar en varias categorías. Cada categoría aplica su color, criterios y precio.
- Criterios de acceso: solo datos fijos del jugador (trabajo, rango, tiempo jugado y similares). Nada que se gaste o se pague.
- Si el jugador no cumple los criterios, la categoría **no se muestra** en ningún menú ni lista.
- Un cambio de precio solo aplica a compras nuevas. Quien ya compró conserva lo suyo.
- Si un weapon o entity deja de estar en todas las categorías, no se borra solo de los inventarios. El admin ve una opción manual para eliminarlo, y solo entonces.
- Si un objeto **no se vende** en la tienda (bolsa del asalto al banco, herramienta de bolsillo, objeto de un addon, etc.), su definición lleva `purchasable = false`. La tienda, las ofertas y la compra leen ese flag.
- **Prohibido** hardcodear ids de objetos con `if` / `elseif` (`item.id == "dirty_money_bag"`, y cualquier otro). Eso no escala y obliga a editar el gamemode por cada addon.
- Un addon (taxista u otro) declara sus weapons, entities y `purchasable` en su propio catálogo o configuración. No se modifica el fuente del gamemode para meter un objeto nuevo.
- Categorías por defecto del piloto: jobs `Citizens`, `Police`, `Criminals`, `Others`; tienda `Weapons` e `Items`. La bolsa de dinero sucio no entra en `Items` ni en la tienda.
