# Plan de trabajo de LifeRP — Mapping Latam

Fecha de referencia: 5 de diciembre de 2026. Versión del plan: 1.1 — evaluación de alcance y agrupación de módulos.

## 1. Objetivo y reglas del proyecto

LifeRP será un modo de juego independiente para Garry’s Mod, desarrollado desde cero alrededor de las necesidades de Mapping Latam. Recuperará conceptos de rol urbano que la comunidad considere divertidos, con una implementación propia de sus sistemas, interfaz, API y persistencia.

La prioridad del proyecto será que Mapping Latam pueda jugar, administrar, configurar, desarrollar y mantener su servidor con menos interrupciones y sin depender de cadenas de parches. GitHub y Steam Workshop serán medios de distribución pública. Las necesidades de otros servidores se atenderán cuando sean compatibles con esa dirección y con el mantenimiento que el equipo pueda asumir.

Requisitos obligatorios proporcionados por la comunidad:

1. Ningún código de DarkRP formará parte de LifeRP. Tampoco se admitirán traducciones mecánicas, fragmentos renombrados o reproducciones 1:1 de sus implementaciones.
2. La API pública seguirá el formato `LifeRP.<Modulo>.<Funcion>`.
3. La configuración operativa se podrá gestionar dentro del juego mediante permisos administrativos.
4. Los cambios habituales y los fallos recuperables no deberán obligar a cerrar y abrir el servidor.
5. El inventario será una responsabilidad central del modo de juego: completo, persistente y coordinado con sus otras mecánicas.
6. La estabilidad, el rendimiento y las herramientas de diagnóstico se diseñarán junto con el gameplay.

El problema del inventario expresado por la comunidad es su mal funcionamiento y la acumulación de addons y parches necesarios para sostenerlo. Su mera existencia en DarkRP no resuelve ese problema. LifeRP debe ofrecer un flujo completo que la comunidad pueda usar y reparar con confianza.

## 2. Revisión realizada y límites de la evidencia

Referencia: repositorio oficial `FPtje/DarkRP`, commit `5abcf7abab9e489b2d882a55d95f84c206d9d05c`. Se fija esa revisión para que las observaciones sean reproducibles aunque cambie la rama principal.

Se obtuvo el árbol completo, sin truncamiento: 455 archivos, incluidos 340 archivos Lua y 32 carpetas directas de módulos. Se recuperó el contenido de los 340 Lua y se realizó un barrido estático de estructura, declaraciones de funciones, hooks, comunicaciones, temporizadores y puntos de persistencia. El conteo aproximado es de 50.981 líneas, incluidos espacios y comentarios. Se profundizó en carga, creación y eliminación de definiciones, compras, dinero, datos del jugador, sincronización, trabajos, puertas, bolsillo y compatibilidad.

Esta revisión permite diseñar la sustitución por sistemas. No equivale a haber ejecutado todos los caminos posibles, reproducido los errores históricos de Mapping Latam ni medido rendimiento en su servidor. No se inspeccionaron los contenidos binarios de materiales, imágenes o sonidos. La validación dinámica y la investigación de incidencias concretas están incluidas en las fases de trabajo.

El archivo `Inventario_revision_DarkRP.json` conserva rutas, hashes y métricas de cobertura. No contiene código fuente de DarkRP. Las métricas son conteos léxicos, no un análisis formal de todos los posibles flujos.

### 2.1 Hallazgos que condicionan LifeRP

| Área observada | Evidencia en la referencia | Decisión para LifeRP |
| --- | --- | --- |
| Arranque y módulos | Carga por archivos y carpetas, separando servidor, cliente y compartido | Dependencias y ciclo de vida explícitos, con recursos registrados por módulo |
| Configuración | Ajustes y definiciones ejecutables en Lua, con un cargador de modificaciones | Configuración operativa como datos tipados, editables, persistentes y versionados |
| Catálogo | Existen funciones de creación y eliminación de trabajos y envíos | Diseñar publicación coordinada entre registros, jugadores, interfaz y persistencia |
| API | Funciones globales, interfaces, hooks y extensiones de metatablas conviven | Una fachada pública estable bajo `LifeRP`, con contratos documentados |
| Bolsillo | Serialización de entidades mediante mecanismos del duplicador y reconstrucción posterior | Instancias de objetos con esquema propio y adaptadores explícitos por categoría |
| Compras | Validaciones, creación de entidades y movimiento de dinero intervienen en una misma acción | Operaciones de negocio coordinadas, con identidad, resultado persistente y recuperación |
| Dinero | El pago entre jugadores aplica dos modificaciones consecutivas de saldo | Transferencias atómicas en la base de datos y resultados idempotentes |
| Persistencia | Ya hay capa SQL y migraciones | Implementación propia que trate configuración, objetos y operaciones como datos de primera clase |
| Administración y protección | Incluye FAdmin, FPP e interfaces de integración | Definir un único responsable para permisos y propiedad; evitar sistemas superpuestos |
| Compatibilidad | Hay módulos que adaptan o modifican comportamientos ajenos | Adaptadores delimitados y soportados, con diagnóstico y pruebas por integración |

Estas observaciones describen decisiones de arquitectura. No prueban por sí solas que cada flujo observado sea explotable ni atribuyen todos los problemas de un servidor al núcleo de DarkRP.

### 2.2 Evaluación de todos los módulos de referencia

Esta matriz evalúa las 32 carpetas de módulos y los dos módulos Lua situados directamente en esa carpeta. Los nombres de DarkRP identifican el objeto de estudio; no definen la arquitectura ni el contenido que LifeRP deba reproducir.

Las filas son recomendaciones de diseño. La comunidad ha pedido evaluar qué resulta necesario, combinable o prescindible; mencionar F1 y hobo como ejemplos no constituye una decisión de eliminarlos. En particular, descartar una carpeta independiente, descartar su implementación y descartar la funcionalidad son tres decisiones distintas.

| Área de referencia | Función observada | Recomendación para LifeRP y motivo | Estado de alcance |
| --- | --- | --- | --- |
| `base` | Agrupa ciclo del jugador, compras, datos, definiciones y utilidades | Repartir entre Core, Players, Inventory, Economy y Config: son responsabilidades con estados y fallos diferentes | Sustituir con diseño propio; evitar un módulo base que concentre toda la lógica |
| `jobs` | Profesiones, cambios de equipo, cupos y restricciones | Mantener Jobs como dominio: sus transiciones afectan salario, equipo y acceso | Base del rol; profesiones concretas por definir |
| `money` | Saldos, salarios, pagos y dinero representado en el mundo | Unificar dinero y comercio en Economy; la compra debe coordinar cobro y entrega | Requisito del proyecto |
| `doorsystem` | Compra, acceso, copropiedad y configuración de puertas | Agrupar puertas e inmuebles en Properties, usando la identidad de mapa común | Propuesto para rol urbano; reglas concretas por definir |
| `police` | Arrestos, búsquedas, órdenes, licencias y otras acciones de autoridad | Conservar Police separado de Jobs si se adopta ese gameplay: tiene estados temporales y recuperación propios | Alcance policial pendiente; no importar todas sus acciones automáticamente |
| `positions` | Posiciones de cárcel y aparición de profesiones | Guardar mediante Config y aplicar en Police o Players/Jobs, según el propósito | Integrar las posiciones necesarias; no crear Maps solo para estas funciones |
| `chat` | Canales, comandos y selección de destinatarios | Mantener Chat: la política del servidor debe seguir funcionando al reconstruir menús | Conjunto de canales y comandos por definir |
| `chatindicator` | Indicador visual de escritura | Componente de UI que consume el estado de comunicación | Evaluar utilidad; no necesita un módulo independiente |
| `chatsounds.lua` | Sonidos disparados por el chat | Característica de Chat con límites de frecuencia, si se desea | Pendiente; no requisito inicial demostrado |
| `f1menu` | Ayuda, buscador de comandos y panel de documentación | Evaluar qué ayuda necesita el jugador; si se conserva, integrarla como vista de UI alimentada por los comandos disponibles | No se ha decidido retirar la ayuda, su acceso por F1 ni conservar su diseño |
| `f4menu` | Vistas de profesiones y compras | UI mostrará las acciones de Jobs, Economy e Inventory; F4 será una asignación de acceso si se elige | Se necesita acceso a esas acciones; distribución y teclas por definir |
| `hud` | Información del jugador, avisos y elementos visibles durante la partida | Integrar como vistas de UI; ninguna regla económica o policial dependerá de dibujar el HUD | Información necesaria por definir con la comunidad |
| `dermaskin` | Apariencia de controles | Tema y componentes internos de UI | No justifica un módulo recargable independiente en la propuesta inicial |
| `fadmin` | Permisos y herramientas generales de administración | Admin cubrirá configuración y reparación de LifeRP; integrar moderación existente cuando corresponda | No reconstruir una suite administrativa completa sin necesidad concreta |
| `fpp` | Protección de props, herramientas y acceso a entidades | Protection será responsable único de las reglas admitidas; elegir implementación propia o proveedor existente | Protección necesaria si se permite construcción; evitar dos autoridades simultáneas |
| `cppi` | Interfaz de compatibilidad para propiedad/protección | Adaptador de Protection, solo si las integraciones seleccionadas lo requieren | Interfaz externa, no sistema de juego independiente |
| `fspectate` | Espectador para moderación | Herramienta de Admin o integración con el administrador elegido | Evaluar necesidad y evitar duplicar un espectador ya disponible |
| `logging` | Registro y presentación de mensajes | Core registrará diagnósticos; Admin registrará acciones administrativas y los dominios sus operaciones | Trazabilidad requerida; formatos y canales compartidos |
| `language` | Traducciones, frases y descripciones de comandos | Componente de textos de Core, con español inicial | Separar textos del código no exige una extensión de gameplay propia |
| `voting` | Votaciones y preguntas con tiempo de respuesta | Componente reutilizable de Core solo cuando exista una mecánica que lo utilice; presentación en UI | No decidir por defecto profesiones o expulsiones mediante votación |
| `hungermod` | Hambre, comida, efectos y compra de alimentos | Si se adopta, estado en Players, alimentos en Inventory y compras en Economy | Gameplay pendiente; justificar antes de desarrollarlo |
| `medic` | Consulta que identifica si la profesión tiene atributo médico | Resolver como capacidad de Jobs; curación real en Players y el objeto/herramienta correspondiente | Una etiqueta de profesión no justifica inventar un módulo Health |
| `hitmenu` | Solicitudes, aceptación, pago y finalización de encargos | Evaluar un sistema de Contracts solo si se aprueba la mecánica; tendría estado y garantías propios | No requisito inicial; tampoco se considera descartado por el nombre |
| `hobo` | Sonidos asociados al personaje/profesión y a una herramienta | Si se desea ese comportamiento, expresarlo como acción de profesión o herramienta con validación y límites | No se ha decidido eliminar la profesión ni los sonidos; no justifican por sí solos un módulo exclusivo |
| `sleep` | Sueño/desmayo y representación mediante ragdoll | Si se adopta, máquina de estados de Players y reglas cruzadas con Inventory y Police | Gameplay pendiente por su costo en física y transiciones |
| `afk` | Inactividad y sus consecuencias sobre salario o profesión | Players detecta el estado; Economy y Jobs aplican las políticas elegidas | Evaluar consecuencias; detección y sanción no son la misma regla |
| `animations` | Gestos, acciones y su selección | Componente de acciones del jugador; UI presenta el selector | Conjunto de acciones pendiente; no crear Emotes como módulo solo por una lista |
| `deathpov` | Cámara visual asociada al ragdoll al morir | Vista de UI coordinada con el estado de Players | Evaluar presentación; no mezclar cámara con pérdida de objetos o respawn |
| `playerscale` | Escala del modelo y ajustes de colisión según profesión | Si hace falta, componente de Players, validado contra colisiones y combate | Necesidad sin demostrar; mantener fuera del alcance comprometido hasta definirla |
| `events` | Meteoritos, terremotos y propagación de fuego | Evaluar como una extensión de eventos ambientales únicamente si la comunidad la quiere | No es el bus técnico de eventos; no forma parte necesaria del núcleo |
| `tipjar` | Propinas de dinero del juego mediante una entidad y sus controles | Usar transferencias de Economy, definición de entidad soportada y vista de UI | Mecánica pendiente; no necesita su propio sistema de dinero |
| `darkrpmessages` | Obtiene y muestra mensajes de un origen remoto de DarkRP | Definir avisos propios de Mapping Latam en Config/UI si se necesitan | El origen externo no es una dependencia de LifeRP; finalidad y presentación por decidir |
| `passengermodcompat.lua` | Sincroniza propiedad, cierres y acciones sobre asientos de addons de vehículos | Adaptador junto al dominio propietario del vehículo, condicionado al addon elegido | Solo desarrollar para integraciones utilizadas y comprobadas |
| `workarounds` | Correcciones específicas del motor, mapas o addons | Evaluar cada corrección por causa, versión afectada y prueba; ubicarla con su integración o dominio | No importar una colección histórica ni retirar una protección necesaria sin comprobarla |

### 2.3 Evaluación fuera de la carpeta de módulos

| Área | Tratamiento propuesto |
| --- | --- |
| Arranque y cargadores | Core organizará el ciclo de vida de LifeRP; sin reproducir el orden o cargadores de DarkRP |
| Configuración | Config expondrá esquemas del dominio propietario; profesiones y objetos son registros configurables |
| Bibliotecas | Escoger capacidades necesarias y resolverlas de forma propia o con dependencias independientes evaluadas |
| Entidades | Cada entidad soportada tendrá propietario funcional: comercio, propiedad u objeto; no será automáticamente otro módulo |
| Armas y herramientas | Objetos, equipo y adaptadores de persistencia se agrupan en Inventory; las SWEPs conservan sus archivos y dependencias de ejecución |
| Materiales, sonidos y estilos | Solo contenido propio o dependencias permitidas; incluir recursos únicamente para funciones presentes |

El resultado es una selección de responsabilidades. No hay una obligación de tener equivalentes llamados F1, Hobo, Medic, Events o Workarounds en LifeRP.

### 2.4 Regla para conservar, agrupar, aplazar o descartar

Cada función se evaluará por utilidad para Mapping Latam, estado que posee, dependencias, costo de mantenimiento, impacto de un fallo y necesidades de activación/recarga. La evaluación debe distinguir:

- **Función necesaria y dominio propio:** conservar la responsabilidad con implementación nueva.
- **Función pequeña del mismo dominio:** integrarla como componente, acción o dato configurable.
- **Función que exige aislamiento operativo:** separarla aunque su código sea corto.
- **Función sin necesidad demostrada:** mantenerla fuera del alcance comprometido y registrar la decisión pendiente.
- **Función descartada por decisión de producto:** documentar el motivo y sus consecuencias; no confundirla con una exclusión provisional.

Ningún ejemplo del usuario se convertirá por sí solo en una orden de eliminación. Las recomendaciones de esta matriz permanecen identificadas como propuestas hasta que el alcance quede definido.

## 3. Desarrollo independiente y procedencia

La revisión de DarkRP se utilizará para describir comportamientos, dependencias y problemas. Las tareas de implementación de LifeRP se redactarán a partir de requisitos, invariantes y casos de uso, evitando trasladar las soluciones del código de referencia.

Proceso propuesto:

1. Registrar qué necesita hacer un jugador o administrador y cuál es el resultado esperado.
2. Definir los contratos, estados y datos de LifeRP de forma independiente.
3. Implementar en un repositorio nuevo, sin importar el historial ni archivos de DarkRP.
4. Revisar cada contribución para comprobar su procedencia y que no sea una copia renombrada.
5. Mantener un registro de dependencias, autores y licencias de cualquier componente externo admitido.

No se reutilizarán HUD, entidades, armas, bibliotecas vendorizadas, textos, materiales ni herramientas de DarkRP. Utilizar las API oficiales de Garry’s Mod es parte del desarrollo normal de un gamemode. Si se decide usar una biblioteca independiente que también aparezca en DarkRP, se evaluará desde su fuente original y se documentará por separado.

Esto establece un proceso de desarrollo independiente; no debe presentarse como una separación formal entre equipos que no existe. La licencia pública de LifeRP se elegirá antes de aceptar contribuciones. La elección de licencia no altera la prohibición interna de reutilizar código de DarkRP.

## 4. Arquitectura propuesta

Se propone un monolito modular en GLua, ejecutado dentro de Garry’s Mod. Los módulos compartirán infraestructura y se comunicarán por contratos definidos. El proyecto inicial no necesita servicios web, un backend externo ni módulos binarios propios para sus funciones esenciales.

La base del gamemode se evaluará en un prototipo: `sandbox` si se conservan construcción, herramientas, límites y undo; `base` si las necesidades reales justifican reconstruir esa superficie. La propuesta inicial es heredar las capacidades oficiales de Sandbox y restringirlas explícitamente. En ningún caso LifeRP derivará de DarkRP.

### 4.1 Criterio de modularidad

La propuesta anterior enumeraba 23 espacios de API como si cada responsabilidad debiera ser un módulo independiente. Esta revisión propone 13 dominios principales. La reducción es una consecuencia de agrupar responsabilidades cohesionadas, no una meta numérica ni una garantía de rendimiento.

Un módulo es una unidad con propietario de estado, dependencias y ciclo de vida propios. Puede contener archivos y componentes internos separados sin convertirlos en extensiones independientes. Una característica configurable tampoco requiere su propio módulo.

Agrupar no significa colocar todo el código en un archivo. El equipamiento, las definiciones y los adaptadores de armas seguirán separados internamente, con pruebas y contratos. Se ubican bajo Inventory porque comparten la identidad y ubicación del objeto, que deben conservarse durante una recarga.

### 4.2 Dominios principales propuestos

| API pública | Responsabilidades agrupadas | Justificación del límite |
| --- | --- | --- |
| `LifeRP.Core` | Arranque, ciclo de módulos, red común, diagnóstico, textos y utilidades comunes necesarias | Infraestructura estable; componentes internos delimitados, sin absorber reglas de gameplay |
| `LifeRP.Storage` | Repositorios, transacciones, esquema y migraciones | La durabilidad requiere un contrato estable independiente de menús y contenido |
| `LifeRP.Config` | Esquemas, registros configurables, borradores, publicación y revisiones | Unifica edición y activación; cada dominio define y aplica sus propias reglas |
| `LifeRP.Admin` | Capacidades, auditoría administrativa, acciones de mantenimiento y reparación | Una autoridad de permisos; las reparaciones se ejecutan mediante el dominio dueño del dato |
| `LifeRP.Players` | Identidad, sesión y estados del jugador; salud e inactividad que se adopten | Coordinación de muerte, conexión y respawn; no contiene el saldo ni duplica el inventario |
| `LifeRP.Inventory` | Definiciones de objetos, instancias, contenedores, equipamiento y adaptadores de armas | Una autoridad para identidad y ubicación; evita cambios inconexos de objeto y equipo |
| `LifeRP.Economy` | Cuentas, salarios, transferencias, ofertas, compras y ventas | Una operación de compra coordina cobro y entrega con Inventory |
| `LifeRP.Jobs` | Profesiones, capacidades, cupos y transiciones | Una profesión es un registro con reglas, no un módulo nuevo por profesión |
| `LifeRP.Properties` | Puertas, inmuebles y derechos de acceso persistentes | Propiedad de inmuebles tiene reglas de negocio distintas de usar herramientas sobre props |
| `LifeRP.Protection` | Propiedad de props, permisos de herramientas y adaptadores de protección | Debe poder diagnosticarse o integrarse sin sustituir el sistema de inmuebles |
| `LifeRP.Police` | Arrestos, búsquedas, órdenes y estados de autoridad elegidos | Su ciclo temporal y reglas de recuperación justifican separación de la profesión policial |
| `LifeRP.Chat` | Canales, comandos y destinatarios; sonidos solo si se adoptan | La política de comunicación del servidor no depende de recargar paneles de cliente |
| `LifeRP.UI` | HUD, tema, menús y vistas de ayuda, tiendas, profesiones y administración | Presentación compartida sin autoridad para decidir saldos, permisos ni inventario |

Police, Properties y otras funciones de rol conservan el alcance pendiente de la fase de requisitos. La tabla define dónde vivirían las responsabilidades si se adoptan; no obliga a implementar todo antes del piloto.

### 4.3 Agrupación de la propuesta anterior

| Espacios propuestos inicialmente | Destino en la propuesta revisada |
| --- | --- |
| Core, Modules, Net y Diagnostics | Core, con componentes internos y límites de acceso |
| Permissions, Admin y auditoría administrativa | Admin; los diarios económicos y de objetos permanecen en sus dominios |
| Catalog de objetos, Inventory, Equipment y Weapons | Inventory; Economy posee sus ofertas y precios comerciales |
| Economy y Commerce | Economy, coordinado con Inventory mediante transacciones y recuperación |
| Maps | Identidad de mapa común en Core; valores en Config; spawns en Players/Jobs, cárcel en Police y puertas en Properties |
| Ownership | Protection para props y herramientas; Properties para derechos sobre inmuebles |
| Menús F1/F4, HUD y tema | Vistas y componentes de UI, con accesos elegidos por la comunidad |
| Medic y reglas específicas de profesiones | Capacidades de Jobs y acciones del dominio correspondiente |
| Textos, votaciones y acciones compartidas | Componentes internos cuando exista una función que los necesite |

La configuración de una definición pertenece a Config como revisión, pero su significado pertenece al dominio. Por ejemplo: Config almacena y publica la definición; Inventory valida cómo se usa como objeto. Ningún módulo accede directamente a las tablas privadas de otro.

### 4.4 Separaciones que sí deben conservarse

- **UI y reglas del servidor:** reconstruir un menú no modifica objetos, permisos ni dinero.
- **Inventory y Economy:** propiedad del objeto y saldo tienen invariantes diferentes; la compra coordina ambos bajo una operación común.
- **Jobs y Police:** cambiar una profesión y finalizar un arresto no son el mismo estado.
- **Properties y Protection:** comprar un inmueble y permitir una herramienta sobre un prop no comparten todas las reglas ni integraciones.
- **Storage y sus consumidores:** cambiar un backend no debe obligar a rehacer cada sistema de juego.

Se reconsiderará una separación cuando una integración necesite aislamiento, otro esquema de datos, dependencias propias o una recarga independiente verificable. El tamaño de un archivo, por sí solo, no basta para crear o fusionar módulos.

### 4.5 Política de recarga por dominio

| Dominio | Condición de recarga |
| --- | --- |
| Core y Storage | Infraestructura protegida; actualizar durante mantenimiento si no puede garantizarse compatibilidad de callbacks, protocolo y datos |
| Config y Admin | Conservar revisión activa y autoridad; bloquear escrituras administrativas si no puede validarse el permiso |
| Players | Preservar sesiones y estados; ignorar callbacks de sesiones anteriores |
| Inventory y Economy | Detener operaciones coordinadas, resolver pendientes y mantener instancias equipadas válidas; un adaptador puede imponer límites adicionales |
| Jobs, Properties y Police | Conservar profesiones activas, derechos y arrestos; aplicar migraciones o transiciones explícitas |
| Protection | Mantener la protección o pausar las herramientas afectadas; nunca dejar un intervalo de acceso libre por recarga |
| Chat | Conservar políticas, límites y rutas sin duplicar manejadores |
| UI | Reconstruir paneles y suscripciones sin modificar el estado de negocio |

### 4.6 Reglas de API

Ejemplos propuestos de llamadas públicas, todavía sin implementación:

- `LifeRP.Config.Get(key)` y `LifeRP.Config.Publish(actor, draftId, expectedRevision)`.
- `LifeRP.Inventory.Move(actor, request)` y `LifeRP.Inventory.Equip(actor, itemId, requestId)`.
- `LifeRP.Inventory.GetDefinition(itemTypeId)`.
- `LifeRP.Inventory.RegisterWeaponAdapter(adapterId, contract)`; registro de código confiable, no formulario para ejecutar Lua.
- `LifeRP.Economy.Transfer(actor, request)` y `LifeRP.Economy.Purchase(actor, offerId, requestId)`.
- `LifeRP.Jobs.Assign(actor, playerId, jobId)`.
- `LifeRP.Admin.Can(actor, capability)`.
- `LifeRP.Core.ReloadModule(actor, moduleId)` y `LifeRP.Core.GetHealth(actor)`.

Todas las funciones respetan `LifeRP.<Modulo>.<Funcion>`. Los nombres propuestos anteriormente para espacios fusionados dejan de formar parte de la API candidata. El proyecto todavía está en planificación, por lo que no hay compatibilidad de implementación que mantener con esos ejemplos.

Cada contrato documentará realm, parámetros, autorización, resultado, errores y efectos persistentes. Las operaciones asíncronas usarán un mismo mecanismo de finalización y no mezclarán devoluciones inmediatas con promesas implícitas.

El cliente solicitará acciones. El servidor decidirá identidad, precio, permisos, estado y resultado. La existencia de una función pública no significa que pueda invocarse por red arbitrariamente. La capa de red expondrá acciones permitidas de forma explícita.

Se evitará ampliar `Player` o `Entity` con métodos de negocio como API principal. Las estructuras internas de módulos no serán tablas públicas mutables. Los identificadores serán estables y no dependerán del orden de carga, del nombre visible de una profesión ni del índice temporal de una entidad.

La fachada `LifeRP` y sus puntos públicos mantendrán referencias estables durante las recargas. Los despachadores resolverán la implementación activa, para que otro módulo no conserve accidentalmente una función obsoleta.

## 5. Configuración dentro del juego

La configuración tendrá un panel completo para el personal autorizado. Su almacenamiento persistente continuará siendo autoritativo en el servidor: hacerla accesible dentro del juego no requiere confiar en copias de los clientes.

Tres clases de datos tendrán responsabilidades diferentes:

| Clase | Ejemplos | Gestión |
| --- | --- | --- |
| Configuración operativa | Precios, salarios, profesiones, catálogos, restricciones y puertas | Panel dentro del juego, con revisiones persistentes |
| Estado de juego | Saldos, objetos, contenedores, equipamiento y operaciones | Servicios de negocio y herramientas de reparación |
| Arranque y secretos | Credenciales, rutas de instalación y parámetros del proceso | Administración del servidor; nunca replicados a clientes |

### 5.1 Panel administrativo mínimo

- Ajustes generales y reglas del servidor.
- Editor de profesiones, cupos, salarios y acceso.
- Editor de objetos, armas, tiendas y categorías.
- Editor de puertas, grupos y posiciones por mapa.
- Capacidades administrativas y delegación.
- Historial de cambios, diferencias y autor.
- Estado de módulos, errores y operaciones pendientes.
- Herramientas de recuperación con previsualización de sus efectos.
- Exportación e importación validada de configuración, sin código ejecutable.

Cada campo mostrará tipo, límites, descripción, valor por defecto y momento de aplicación. La primera versión puede usar Derma para evitar una dependencia adicional de navegador o recursos web.

### 5.2 Flujo de publicación

1. El administrador edita un borrador basado en una revisión conocida.
2. El servidor comprueba capacidades, tipos, rangos y referencias cruzadas.
3. El panel muestra qué cambia y a quién afecta.
4. La publicación verifica que otra persona no haya modificado la misma base.
5. El servidor guarda una nueva revisión y prepara su activación.
6. Los módulos afectados aplican la revisión de manera coordinada.
7. Se informa del resultado y se sincronizan las vistas necesarias.

La revisión guardada y la revisión activa se distinguirán. Si el proceso falla entre ambos pasos, el arranque podrá recuperar o cancelar la activación pendiente según un registro duradero. Una revisión inválida nunca sustituirá a la última configuración válida.

Revertir configuración creará una nueva revisión basada en valores anteriores. No deshará compras, salarios o transacciones que ya sucedieron: cualquier compensación económica será una acción independiente y auditada.

### 5.3 Reglas para cambios delicados

| Cambio | Comportamiento propuesto |
| --- | --- |
| Precio | Afecta a compras posteriores; una cotización antigua se vuelve a validar |
| Salario | Aplica desde el siguiente ciclo; no repaga ciclos anteriores |
| Cupo de profesión | Puede bloquear nuevos ingresos; se explicita qué pasa con ocupantes actuales |
| Eliminar profesión ocupada | Exige destino válido y transición programada |
| Desactivar objeto | Impide nuevas adquisiciones; conserva instancias existentes |
| Reducir capacidad | Admite exceso temporal con restricciones o traslada a recuperación; no borra objetos |
| Cambiar regla de muerte | Tiene versión y se aplica según una política de transición documentada |
| Cambiar permisos | Invalida decisiones y cachés; una ventana abierta no conserva autoridad |

## 6. Cambios sin reiniciar: alcance real

El objetivo es que las tareas normales se resuelvan con el servidor abierto. Se separarán cambios de datos, recargas de código y cambios de instalación o motor.

| Operación | Meta para LifeRP | Condición |
| --- | --- | --- |
| Editar salarios, precios o límites | Aplicación en caliente | Revisión validada |
| Añadir al catálogo un arma ya instalada | Aplicación en caliente | Clase y recursos disponibles, adaptador compatible |
| Cambiar tiendas, profesiones o categorías | Aplicación en caliente | Referencias y jugadores afectados resueltos |
| Desactivar una oferta rota | Inmediato para nuevas operaciones | Las operaciones iniciadas se completan o recuperan |
| Corregir un módulo propio preparado para recarga | Recarga controlada | Estado, dependencias y protocolo compatibles |
| Actualizar lógica de una SWEP propia | Según contrato de la SWEP | Puede requerir recrear instancias o esperar a desequipar |
| Añadir Lua de cliente que no estaba distribuido | Fuera de la garantía inicial de recarga | Requiere estrategia de entrega y prueba en clientes conectados |
| Instalar un addon de Workshop nuevo | Mantenimiento planificado como base | El montaje y la distribución no son equivalentes a editar un catálogo |
| Añadir modelos, materiales o sonidos nuevos | Fuera de la garantía general | Clientes conectados pueden necesitar descargar y reconectar |
| Cambiar mapa | Cambio de mapa | Interrumpe la sesión del mapa aunque el proceso siga abierto |
| Cambiar binarios, motor o ciertas bibliotecas nativas | Reinicio planificado | Fuera del ciclo de recarga de GLua |
| Corrupción general del runtime o fallo nativo | Recuperación del proceso | No existe garantía de reparación mediante Lua |

Garry’s Mod dispone de Auto Refresh, pero volver a ejecutar archivos no descarga automáticamente sus efectos anteriores. También existen límites en la recarga de contenido y SWEPs. LifeRP tendrá un contrato propio, probado en el entorno real de Mapping Latam.

No se prometerá instalar cualquier addon en cualquier momento sin reconexiones. Se podrá investigar montaje dinámico de contenido como una capacidad posterior y delimitada, sin convertirlo en requisito del núcleo inicial.

## 7. Ciclo de vida y recuperación de módulos

Cada módulo declarará identificador, versión, realms, dependencias, versiones de esquema, servicios públicos y política de recarga. El contrato propuesto contempla Validate, Init, Start, Quiesce, ExportState, ImportState, Stop y HealthCheck. Son etapas de diseño propias; sus firmas se concretarán en el prototipo.

Toda suscripción, hook, temporizador, comando, panel, ruta de red o callback que cree el módulo quedará registrado bajo su propietario. Los callbacks tardíos se asociarán también a una generación de módulo y sesión: una respuesta SQL antigua no podrá modificar un jugador que ya reconectó ni una implementación nueva.

Recarga controlada:

1. Verificar que el cambio puede recargarse y que no exige una migración incompatible.
2. Validar la nueva implementación antes de activarla, restringiendo sus efectos durante preparación.
3. Bloquear nuevas operaciones dependientes y esperar o cancelar con seguridad las que estén en curso.
4. Conservar estado de dominio y recursos recuperables.
5. Retirar los recursos de la generación anterior.
6. Activar la nueva implementación, importar estado y ejecutar comprobaciones.
7. Sincronizar el protocolo o las vistas de los clientes y reabrir operaciones.

Si falla, se reactiva la implementación previa solo cuando sus datos siguen siendo compatibles. De lo contrario, el módulo queda detenido con sus datos preservados y un diagnóstico concreto. Los módulos dependientes también deben respetar esa indisponibilidad.

La infraestructura de red mantendrá receptores y nombres estables, con despacho a rutas activas. No se generará un nombre de red por objeto o por recarga. Las migraciones destructivas y los efectos externos ya realizados no se revertirán fingiendo que basta con volver a cargar Lua.

Un capturador de errores puede contener una excepción y registrar contexto. No revierte automáticamente cambios parciales ni protege de un bucle infinito, un fallo nativo o un addon que modifica el mismo runtime. Para sistemas críticos, el error debe detener nuevas escrituras antes de continuar en un estado incierto.

## 8. Inventario integrado y persistente

El inventario se diseñará como un sistema de propiedad y movimiento de objetos. La interfaz será una vista de ese estado.

### 8.1 Modelo de datos

| Registro | Contenido principal |
| --- | --- |
| Definición | ID estable, nombre visible, categoría, masa/capacidad, reglas y versión de esquema |
| Instancia | ID único, definición, cantidad y metadatos permitidos |
| Contenedor | Propietario, tipo, capacidad, reglas y revisión |
| Ubicación | Una ubicación autoritativa por instancia: contenedor, equipo, mundo o tránsito |
| Operación | ID, actor, origen, destino, revisiones, estado y resultado |
| Vínculo con entidad | ID persistente del objeto y representación temporal en el mapa |

Los identificadores del jugador se almacenarán como cadenas; no se convertirán los SteamID64 a números de coma flotante. El sistema decidirá en la fase de requisitos si la propiedad corresponde a cuenta o personaje.

### 8.2 Invariantes obligatorios

1. Un objeto tiene una única ubicación autoritativa. Una transición puede tener representaciones temporales bloqueadas, pero nunca dos copias utilizables.
2. La cantidad y la capacidad se validan en el servidor, con límites explícitos.
3. Repetir la misma solicitud produce el mismo resultado, sin repetir sus efectos.
4. Ningún cliente decide la creación, el valor o la propiedad de un objeto.
5. El resultado se confirma al jugador después del compromiso persistente correspondiente.
6. Los errores de base de datos no se sustituyen por un guardado aparente en memoria.
7. Si falta una definición, el objeto se conserva para recuperación y no se elimina silenciosamente.
8. La muerte, el arresto, el cambio de profesión, la desconexión y el cleanup siguen reglas definidas y compatibles.

### 8.3 Operaciones iniciales

- Recoger y soltar objetos soportados.
- Mover entre contenedores autorizados.
- Dividir y apilar cantidades compatibles.
- Equipar, desequipar y consumir.
- Comprar y vender sin separar la entrega del movimiento económico.
- Transferir mediante un flujo validado; el intercambio simultáneo entre dos jugadores puede incorporarse después del piloto mínimo.
- Inspeccionar y reparar mediante capacidades administrativas específicas.

Peso, espacios, cuadrícula y apilado son decisiones de gameplay que se elegirán antes de diseñar la UI. Se propone una lista o espacios simples para el primer piloto, salvo necesidad explícita de una cuadrícula.

### 8.4 Persistencia y mundo físico

Los cambios puramente persistentes se ejecutarán en una transacción SQL con comprobación de revisión y restricciones de integridad. Se establecerá un orden fijo para reservar los contenedores afectados. Aunque Lua ejecute en un hilo, los callbacks asíncronos y la reentrada pueden producir operaciones superpuestas.

Una transacción SQL no incluye al motor de entidades. Para recoger, soltar o equipar se necesita un protocolo de transición:

1. Reservar el objeto y bloquear su representación actual para impedir otro uso.
2. Guardar una intención durable con el identificador de operación.
3. Crear o retirar la representación necesaria, con su vínculo al objeto.
4. Confirmar el estado final y hacer utilizable la representación válida.
5. Si falla, compensar o dejar la intención pendiente para una reconciliación idempotente.

El orden exacto se definirá por acción y se probará interrumpiendo cada paso. Al arrancar y tras un cleanup se reconciliarán operaciones pendientes y entidades conocidas. No se prometerá persistencia del objeto físico exacto si una política de mapa indica devolverlo a un contenedor de recuperación.

No se serializarán tablas arbitrarias de entidades, funciones, referencias de jugadores ni datos internos del duplicador para reconstruir cualquier addon. Cada categoría soportada tendrá un adaptador con campos permitidos, límites, versión, validación y pruebas.

### 8.5 Armas y munición

Se distinguirán objeto persistente, arma equipada, SWEP de ejecución y representación en el suelo. Son componentes y estados del dominio Inventory, no cuatro módulos con autoridades independientes. Una política única decidirá cuándo se transfiere la propiedad entre ellos.

El estado admitido podrá incluir cargador, munición y accesorios, dependiendo del adaptador. No se duplicará la misma reserva de munición entre la cuenta del jugador, su SWEP y el inventario. Se bloquearán rutas alternativas de pickup, drop, duplicador, herramientas y entrega por profesión que violen ese contrato.

Las armas entregadas por un trabajo llevarán procedencia y reglas distintas si no deben persistir ni venderse. Un arma de un framework externo se considerará soportada después de probar su adaptador. Aparecer en una lista de SWEPs no acredita compatibilidad.

### 8.6 Herramientas de reparación

El panel permitirá buscar una instancia, ver sus movimientos, inspeccionar su estado, detectar operaciones pendientes y ejecutar una reparación predefinida. Cada acción llevará actor, motivo y resultado. La compensación será identificable y no se ejecutará dos veces al reintentar.

No se resolverá una incidencia regenerando un objeto sin comprobar antes si su instancia original sigue disponible en otro contenedor o en el mundo.

## 9. Persistencia, economía y consistencia

Se propone SQLite integrado para el primer servidor, con una capa Storage propia y contratos que permitan añadir un adaptador MySQL/MariaDB si la carga o la operación lo justifican. La elección se confirmará mediante mediciones del hardware y la concurrencia esperados. Mantener SQLite no convierte sus consultas en asíncronas: deben ser pequeñas y medirse para evitar bloquear el tick.

Requisitos:

- Esquema versionado y migraciones repetibles y comprobables.
- Transacciones cortas, con resultado de cada consulta y rollback ante error.
- Dinero en unidades enteras, límites de saldo y comprobación de valores finitos.
- Consultas parametrizadas cuando la API/driver disponible lo permita; escape específico del backend cuando sea necesario.
- Restricciones únicas para propiedad, identificadores e idempotencia.
- Registro económico que permita explicar entradas y salidas de valor.
- Fuentes y sumideros identificables: salarios, compras, ventas, creación administrativa y mecánicas de producción.
- Persistencia de operaciones críticas antes de reconocer éxito; escrituras diferidas solo para datos que admitan pérdida acotada.
- Copias consistentes con la base activa, retención y restauraciones ensayadas. No copiar arbitrariamente un archivo abierto como única estrategia.
- Ante indisponibilidad de datos: bloquear operaciones económicas e inventario afectadas y mostrar estado claro; evitar un respaldo silencioso en memoria que luego sobrescriba datos.

Compra de referencia: validar oferta y revisión, comprobar requisitos, reservar destino, registrar cobro y entrega en una misma transacción cuando ambas sean datos, confirmar y actualizar las vistas. Cuando implique una entidad física, se añadirá la transición duradera descrita para el inventario.

## 10. Seguridad operativa y permisos

Las capacidades se asignarán por acción: editar catálogo, publicar reglas, asignar profesión, inspeccionar inventarios, compensar un objeto, cambiar permisos o recargar código. Tener acceso visual al panel no concederá todas esas capacidades.

Se propone un mecanismo inicial de autoridad raíz desde la consola del servidor y un conjunto de propietarios configurados de forma segura. A partir de ahí se delegarán capacidades. Si se conserva un addon de administración, habrá un adaptador y una autoridad definida, evitando jerarquías contradictorias.

Todas las solicitudes de red comprobarán tamaño, forma, tipos, límites, permisos, distancia, acceso y estado actual. También habrá límites de frecuencia por jugador y acción. El servidor reconstruirá la identidad del actor desde la conexión y no desde un ID elegido por el cliente.

La configuración importada será datos. El panel no incluirá ejecución arbitraria de Lua ni aceptará rutas de archivos, SQL o nombres de funciones libres como forma de extender el juego.

La recarga de código confiable pertenece a una capacidad de mantenimiento más restringida que la edición de precios. El sistema modular ayuda a gestionar errores de módulos propios; no es un sandbox de seguridad para addons maliciosos dentro del mismo proceso.

## 11. Red y sincronización

Se definirá un protocolo pequeño y versionado, con comandos explícitos y respuestas correlacionadas por solicitud. Se enviará un estado inicial y luego cambios de revisión; si el cliente pierde continuidad o tiene datos incompatibles, pedirá una resincronización acotada.

El inventario privado se enviará únicamente a su propietario y a inspectores autorizados. No se difundirá globalmente la configuración sensible, el historial de moderación o las existencias de todos los jugadores.

Los mensajes usarán esquemas acotados. Los catálogos grandes se paginarán; cualquier fragmentación tendrá límites de cantidad, bytes, tiempo y memoria tanto al enviar como al recibir. No se enviarán tablas arbitrarias ni paquetes gigantes como solución por defecto.

Un cambio de protocolo incompatible no puede publicarse como una recarga transparente. Se mantendrá compatibilidad temporal o se programará la reconexión/actualización correspondiente. Que el servidor haya activado una revisión no significa que todos los clientes ya la hayan aplicado.

## 12. Gameplay para Mapping Latam

Antes de seleccionar profesiones o mecánicas se documentará qué experiencia quiere la comunidad: nivel de seriedad, construcción, intensidad económica, duración de sesiones, cantidad de profesiones, confrontación y alcance de moderación.

Se diseñarán recorridos completos:

1. Entrar, entender las reglas, escoger profesión y empezar una actividad.
2. Ganar dinero, comprar, transportar, equipar y vender objetos.
3. Comprar o usar una propiedad, conceder acceso y construir dentro de límites.
4. Participar en actividades civiles y policiales con consecuencias comprensibles.
5. Morir, ser arrestado o desconectarse y conservar exactamente lo que dictan las reglas.
6. Administrar una incidencia, corregir una regla y comprobar el resultado sin cortar la sesión completa.

Cada mecánica se justificará por su función en esos recorridos. La matriz del apartado 2.2 distingue las funciones cuyo alcance sigue pendiente de las agrupaciones técnicas recomendadas; una función pendiente no se considera aprobada ni eliminada. Hambre, impresoras, contratos, vehículos, sueño o escalado no se incorporarán automáticamente por estar presentes en DarkRP.

Las reglas de muerte y arresto se decidirán antes de implementar inventario y equipo. También se definirá cómo cambian los permisos de propiedad y las herramientas al cambiar de profesión. El objetivo será eliminar ambigüedades que después se convierten en excepciones y parches.

## 13. Rendimiento y diagnóstico

Se medirá primero un servidor limpio y después el mismo escenario con cada módulo activado. El presupuesto de rendimiento se fijará para hardware, mapa, tasa de tick y población objetivo reales. No se anunciará una cantidad soportada de jugadores sin esa evidencia.

Métricas mínimas:

- Tiempo de tick, percentiles y picos, además de FPS del cliente.
- Tiempo y volumen de consultas y operaciones de inventario.
- Bytes de red por jugador, acción y módulo.
- Número de entidades, objetos físicos y restricciones.
- Memoria, actividad del recolector y crecimiento durante sesiones largas.
- Duración y tasa de error de recargas y publicaciones.
- Operaciones pendientes, conflictos y reintentos.

Medidas de diseño:

- Preferir eventos y colas acotadas frente a búsquedas globales cada tick.
- Indexar objetos y contenedores; mantener cachés con invalidación explícita.
- Distribuir trabajo no urgente sin retrasar indefinidamente operaciones críticas.
- Sincronizar solo a destinatarios relevantes.
- Establecer límites de entidades y física por jugador y por sistema.
- Reducir consultas y recalculados dentro del HUD y los menús.
- Medir las integraciones externas de forma separada.

El componente de diagnóstico de Core agrupará errores repetidos y mostrará módulo, versión, revisión de configuración y operación relacionada. Limitará el registro repetitivo para que un error no llene el disco. Las exportaciones de diagnóstico omitirán secretos y restringirán datos de jugadores.

## 14. Pruebas que deben demostrar la mejora

La lógica pura se probará fuera del motor cuando sea posible. Entidades, hooks, red, predicción y SWEPs se probarán dentro de Garry’s Mod. Los bots o clientes simulados ayudan a generar carga, pero no sustituyen a jugadores reales, recursos de cliente y física representativa.

| Caso | Resultado exigido |
| --- | --- |
| Dos jugadores recogen el mismo objeto | Solo uno obtiene su propiedad |
| Repetición de solicitud de compra | Un cobro y una entrega |
| Compra al cambiar el precio | Se valida una revisión coherente; no se usa un precio elegido por cliente |
| Caída entre persistencia y creación de entidad | Recuperación sin dos copias utilizables |
| Desconexión durante traslado | Destino o estado pendiente recuperable y único |
| Equipar y morir en el mismo intervalo | Se aplica una única transición según la política |
| Arresto durante una compra o intercambio | Se completa o cancela coherentemente, sin pérdida ambigua |
| Falta una definición tras actualizar | Objeto preservado para recuperación |
| Falla el adaptador de un arma | Operación contenida, objeto preservado y diagnóstico |
| Base de datos no disponible | Operación rechazada o pendiente de forma explícita; no éxito falso |
| Dos administradores publican sobre la misma revisión | Conflicto visible; no sobrescritura silenciosa |
| Administrador pierde permiso con el panel abierto | La siguiente acción se rechaza en el servidor |
| Recarga con operaciones activas | Espera, cancelación segura o rechazo de la recarga |
| Callback de una generación anterior | No modifica estado de la nueva generación |
| Cien recargas de un módulo | Sin acumulación de hooks, timers, rutas ni crecimiento sostenido atribuible a recursos retenidos |
| Cleanup o cambio de mapa | Reconciliación según política, sin duplicación |
| Restauración de respaldo | Configuración, cuentas y propiedad coherentes en un entorno separado |
| Solicitudes malformadas o de alta frecuencia | Rechazo acotado, sin cambio de datos |

No se afirmará que un sistema tiene cero bugs. La aceptación exigirá que estos casos se ejecuten, que los fallos no rompan sus invariantes y que la recuperación esté demostrada.

## 15. Plan por fases y condiciones de salida

Las semanas siguientes representan esfuerzo orientativo de un desarrollador con experiencia y dedicación completa, con administradores/jugadores disponibles para probar. No son un compromiso de fecha. Se revisarán después del prototipo y no incluyen crear packs completos de armas, modelos, mapas o una interfaz artística compleja.

| Fase | Trabajo | Entregables | Condición de salida | Esfuerzo orientativo |
| --- | --- | --- | --- | --- |
| F0. Requisitos y validación de referencia | Completar reglas, incidencias reproducibles, addons, hardware y mapa; resolver la matriz de funciones y sus dependencias | Especificación de Mapping Latam, matriz de funciones con decisiones y motivos, y registro de riesgos | Reglas críticas y alcance funcional definidos; límites entre módulos justificados | 1–2 semanas |
| F1. Prototipos de riesgo | Recarga con estado, sincronización, transacción y objeto mundo; probar base del gamemode | Prototipos propios y resultados reproducibles | Demostrar límites y escoger contratos antes del núcleo completo | 2–3 semanas |
| F2. Núcleo modular | Boot, límites de los dominios propuestos, componentes internos, dependencias, fachada estable y propiedad de recursos | Esqueleto ejecutable y módulo de ejemplo propio | Carga, descarga y recarga repetida sin recursos retenidos | 2–3 semanas |
| F3. Datos y permisos | Storage, esquema, migraciones, operaciones, capacidades y recuperación raíz | Persistencia y autorización funcionales | Fallos de escritura y restauración probados | 2–3 semanas |
| F4. Configuración y panel inicial | Formularios tipados, borradores, publicación, conflictos e historial | Administración de ajustes y catálogo dentro del juego | Editar y recuperar una configuración sin reiniciar | 2–4 semanas |
| F5. Inventario y economía | Identidad, contenedores, movimientos, equipo, dinero, compras y transiciones del mundo | Flujo completo con un objeto y un arma soportada | Pruebas de duplicación, caída, reconexión y muerte superadas | 4–7 semanas |
| F6. Piloto jugable | Trabajos mínimos, tiendas, HUD, chat, propiedad y protección necesarias | Sesión completa para un grupo de Mapping Latam | Jugar, administrar y corregir los escenarios principales | 3–5 semanas |
| F7. Sistemas RP completos | Policía, inmuebles, reglas adicionales, integraciones y edición por mapa | Funciones priorizadas de la versión 1 | Recorridos y transiciones cruzadas validados | 4–7 semanas |
| F8. Carga y operación | Medición, pruebas prolongadas, fallos inducidos, respaldos y manuales | Informe de capacidad y procedimientos | Cumplir los umbrales acordados en hardware real | 2–4 semanas |
| F9. Distribución pública | Empaquetado, documentación, ejemplos, revisión de procedencia y pruebas de instalación | Versión etiquetada y paquete candidato para Workshop | Instalación limpia y actualización ensayadas | 1–2 semanas |

La evaluación de alcance precede a la implementación de funciones opcionales. F0 registrará para cada una si se incorpora, agrupa, aplaza o descarta y por qué. F1 comprobará especialmente las fronteras Inventory–Economy y UI–servicios del servidor. F2 implementará unidades recargables con esos límites; no un módulo por cada fila del inventario de DarkRP.

Los rangos de esfuerzo se conservan como referencia de la versión previa. La agrupación de código no demuestra por sí sola un ahorro de tiempo. Al cerrar F0 deben recalcularse según las funcionalidades elegidas, la profundidad de sus reglas y las integraciones reales.

Orden de dependencia: F0 y F1 condicionan la arquitectura; F2 y F3 sostienen la configuración y los datos; F4 y F5 deben demostrar el valor operativo antes de ampliar F6 y F7. Las pruebas y la documentación se actualizan durante todas las fases; F8 concentra la validación con carga real.

La suma secuencial orientativa de F0–F6 es de 16–27 semanas para un piloto, y de F0–F9 es de 23–40 semanas para la primera versión ampliada. La disponibilidad real, experiencia del equipo e integraciones pueden modificar mucho estos rangos. Más desarrolladores no reducen linealmente los plazos por las dependencias entre sistemas.

### 15.1 Primer hito demostrable

Antes de implementar muchas profesiones, se debe demostrar este recorrido con dos jugadores y un administrador:

1. Registrar un arma ya instalada desde el panel.
2. Asignarle oferta, precio y permisos.
3. Comprarla, equiparla, guardarla, soltarla y recogerla.
4. Reconectar y verificar su estado.
5. Cambiar su precio con el servidor abierto.
6. Rechazar una edición inválida conservando la revisión anterior.
7. Provocar un error controlado en un módulo de interfaz o catálogo.
8. Corregir y recargar ese módulo sin perder objetos ni duplicar recursos.
9. Repetir solicitudes y comprobar un solo efecto persistente.

La infraestructura inicial de este recorrido corresponde a F1; la demostración integrada corresponde al cierre de F5. Este hito comprueba directamente los problemas planteados por Mapping Latam.

## 16. Alcance de versiones

| Entrega | Incluye |
| --- | --- |
| Piloto interno | Núcleo, permisos, persistencia, panel de configuración, catálogo, economía, inventario completo en sus operaciones admitidas, un conjunto pequeño de profesiones, UI funcional, protección necesaria y diagnóstico |
| Versión 1 para Mapping Latam | Reglas y sistemas RP priorizados, edición por mapa, integraciones elegidas, pruebas de carga y herramientas de operación |
| Publicación estable | Documentación, paquete limpio, ejemplos propios, API versionada e instalación comprobada |
| Ampliaciones | Intercambio avanzado, crafting, vehículos, nuevas mecánicas o montaje dinámico de contenido según demanda y capacidad de mantenimiento |

Un piloto acotado no debe significar un inventario improvisado: se limita la cantidad de contenido y mecánicas, manteniendo integridad y recuperación para todas las operaciones que sí se ofrecen.

## 17. Repositorio, extensiones y distribución

El repositorio contendrá el gamemode, pruebas, documentación, ejemplos propios y scripts de empaquetado. Los paquetes de Workshop incluirán solo contenido necesario para ejecutar la versión y respetarán las rutas admitidas por las herramientas oficiales.

Organización orientativa: gamemode en `gamemodes/liferp/`, módulos bajo su estructura interna, documentación en `docs/`, pruebas en `tests/` y empaquetado en `tools/`. Las rutas concretas se fijarán al cerrar el cargador.

Reglas para extensiones:

- Usar la API pública en lugar de editar el núcleo.
- Declarar versión de API y dependencias.
- Registrar sus recursos en el ciclo de vida de módulos.
- Publicar validaciones y migraciones de sus datos.
- Indicar si admiten recarga y qué limitaciones tienen.
- Probarse contra versiones concretas de LifeRP.

No se ofrecerá compatibilidad automática con addons que dependan de internals de DarkRP. Los componentes utilizados por Mapping Latam se reimplementarán o integrarán de forma específica. Una capa general que emule toda la API de DarkRP podría recrear precisamente la carga de mantenimiento que se quiere eliminar.

Cada release tendrá etiqueta, cambios, versión de API y esquema, migraciones y procedimiento de recuperación. El servidor de Mapping Latam usará una versión probada; la disponibilidad de una actualización pública no implica desplegarla inmediatamente en producción.

Publicar en GitHub y Workshop será una etapa de ejecución posterior al plan. Este trabajo no crea ni modifica repositorios ni publica paquetes.

## 18. Gobierno de Mapping Latam

El README y la guía de contribución explicarán que LifeRP está mantenido para Mapping Latam. Las solicitudes externas se valorarán por utilidad, consistencia y costo de mantenimiento. El proyecto no necesita convertirse en un framework universal para justificar su publicación.

Se recomienda distinguir errores de funciones soportadas, propuestas y necesidades específicas de terceros. Las contribuciones incluirán procedencia, pruebas apropiadas y documentación. La autoridad para aceptar cambios seguirá en el equipo responsable de la comunidad.

Se distribuirán valores por defecto propios y funcionales. Los datos personales, credenciales, registros administrativos y partidas de Mapping Latam no formarán parte del repositorio ni de Workshop. Los perfiles operativos específicos se mantendrán separados de las actualizaciones de código, sin que ello impida que el producto priorice a la comunidad.

## 19. Decisiones necesarias antes de cerrar F0

Estas decisiones no impiden usar el plan, pero sí condicionan implementación y calendario:

1. Nivel de rol y qué problemas de gameplay se quieren cambiar además de la administración.
2. Un personaje por cuenta o varios, y unidad de propiedad de dinero y objetos.
3. Jugadores simultáneos objetivo, hardware, sistema operativo, rama de GMod y mapa.
4. Addons y frameworks de armas que se conservarán, con versiones y dependencias.
5. Persistencia en muerte, arresto, desconexión, cleanup y cambio de mapa.
6. Tipo de inventario, capacidades y estado de munición/accesorios admitido.
7. Profundidad de profesiones, policía, propiedades, vehículos y actividades económicas.
8. Personal autorizado para editar reglas, publicar cambios, reparar datos y mantener código.
9. Datos que se importarán del servidor anterior y los que se reiniciarán.
10. Equipo, dedicación, orden de prioridades y licencia pública.
11. Decisión por función de la matriz del apartado 2.2, distinguiendo agrupación técnica, exclusión del piloto y descarte de producto.

Las reglas de negocio no deben quedar escondidas como decisiones accidentales del programador. Se documentarán y se representarán en el panel cuando deban ser configurables.

## 20. Criterios finales de aceptación

- Un administrador autorizado configura contenido admitido y corrige reglas dentro del juego.
- Los cambios operativos de datos no exigen reiniciar el proceso.
- Los módulos declarados recargables se actualizan sin perder su estado admitido ni acumular recursos.
- Las excepciones que sí necesitan reconexión, cambio de mapa o reinicio están identificadas antes de aplicar el cambio.
- Las operaciones de inventario y economía conservan sus invariantes ante reintentos, desconexiones y fallos inducidos.
- Hay herramientas para investigar y reparar una incidencia sin recurrir a editar tablas manualmente como procedimiento habitual.
- El rendimiento está medido en escenarios representativos de Mapping Latam.
- Se ha restaurado un respaldo y actualizado una versión en pruebas.
- El paquete se instala sin DarkRP y no contiene su código ni recursos.
- La API pública usa `LifeRP.<Modulo>.<Funcion>` y tiene contratos suficientes para crear extensiones propias.
- Cada módulo tiene una justificación de estado, dependencias y ciclo de vida; cada función opcional tiene un estado de alcance explícito.
- Los ejemplos aportados por la comunidad no se registran como decisiones de eliminación sin que esa sea la instrucción.

## Registro de revisión 1.1

- Se sustituye la correspondencia entre carpetas por una evaluación de las 32 carpetas de módulos, dos módulos sueltos y las áreas externas relevantes. Se corrige el conteo anterior de 33 carpetas.
- Se distinguen características, componentes internos, dominios y unidades de recarga.
- Se agrupan 23 espacios de API iniciales en una propuesta de 13 dominios, justificando tanto las fusiones como las separaciones conservadas.
- Se actualizan los ejemplos de API, responsabilidades, condiciones de recarga y entregables de F0–F2.
- F1 y hobo se evalúan como ejemplos del criterio general; no se registra su eliminación como decisión del usuario.
- Se mantienen el inventario persistente, la configuración dentro del juego y la implementación independiente de DarkRP como requisitos obligatorios.

## Fuentes y trazabilidad

La evidencia del repositorio se consultó mediante su árbol y archivos en la revisión fijada. Los siguientes enlaces permiten reproducirla. Las propuestas de LifeRP de este documento son decisiones de diseño, no capacidades ya implementadas.

- Repositorio de referencia: https://github.com/FPtje/DarkRP
- Revisión fijada: https://github.com/FPtje/DarkRP/commit/5abcf7abab9e489b2d882a55d95f84c206d9d05c
- Carga: https://github.com/FPtje/DarkRP/blob/5abcf7abab9e489b2d882a55d95f84c206d9d05c/gamemode/init.lua
- Modificaciones: https://github.com/FPtje/DarkRP/blob/5abcf7abab9e489b2d882a55d95f84c206d9d05c/gamemode/libraries/modificationloader.lua
- Catálogo: https://github.com/FPtje/DarkRP/blob/5abcf7abab9e489b2d882a55d95f84c206d9d05c/gamemode/modules/base/sh_createitems.lua
- Compras: https://github.com/FPtje/DarkRP/blob/5abcf7abab9e489b2d882a55d95f84c206d9d05c/gamemode/modules/base/sv_purchasing.lua
- Datos: https://github.com/FPtje/DarkRP/blob/5abcf7abab9e489b2d882a55d95f84c206d9d05c/gamemode/modules/base/sv_data.lua
- Dinero: https://github.com/FPtje/DarkRP/blob/5abcf7abab9e489b2d882a55d95f84c206d9d05c/gamemode/modules/money/sv_money.lua
- Bolsillo: https://github.com/FPtje/DarkRP/blob/5abcf7abab9e489b2d882a55d95f84c206d9d05c/entities/weapons/pocket/sv_init.lua
- Facepunch, Auto Refresh: https://wiki.facepunch.com/gmod/Auto_Refresh
- Facepunch, net: https://wiki.facepunch.com/gmod/Net_Library_Usage
- Facepunch, receptores de red: https://wiki.facepunch.com/gmod/net.Receive
- Facepunch, SQL: https://wiki.facepunch.com/gmod/sql
- Facepunch, contenido de Workshop: https://wiki.facepunch.com/gmod/resource.AddWorkshop
- Facepunch, montaje de GMA: https://wiki.facepunch.com/gmod/game.MountGMA
- Facepunch, creación de gamemodes: https://wiki.facepunch.com/gmod/Gamemode_Creation
- Facepunch, creación de addons: https://wiki.facepunch.com/gmod/Workshop_Addon_Creation
- Facepunch, Workshop en servidores dedicados: https://wiki.facepunch.com/gmod/Workshop_for_Dedicated_Servers

Fuentes específicas para la evaluación de funciones pequeñas y sus límites:

- Ayuda F1 y comandos: https://github.com/FPtje/DarkRP/blob/5abcf7abab9e489b2d882a55d95f84c206d9d05c/gamemode/modules/f1menu/cl_f1menu.lua
- Vista de ayuda y documentación: https://github.com/FPtje/DarkRP/blob/5abcf7abab9e489b2d882a55d95f84c206d9d05c/gamemode/modules/f1menu/cl_f1menupanel.lua
- Identificación de profesión médica: https://github.com/FPtje/DarkRP/blob/5abcf7abab9e489b2d882a55d95f84c206d9d05c/gamemode/modules/medic/sh_init.lua
- Sonidos de hobo: https://github.com/FPtje/DarkRP/blob/5abcf7abab9e489b2d882a55d95f84c206d9d05c/gamemode/modules/hobo/sv_hobo.lua
- Eventos ambientales: https://github.com/FPtje/DarkRP/blob/5abcf7abab9e489b2d882a55d95f84c206d9d05c/gamemode/modules/events/sv_events.lua
- Mensajes externos: https://github.com/FPtje/DarkRP/blob/5abcf7abab9e489b2d882a55d95f84c206d9d05c/gamemode/modules/darkrpmessages/cl_darkrpmessage.lua
