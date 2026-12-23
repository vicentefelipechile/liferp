# AGENTS.md — Cómo se programa LifeRP

Reglas para cualquier cambio de código en este proyecto. Se aplican a todo el gamemode, sin excepciones por carpeta.

**Lectura obligatoria antes de tocar código:** §8.1. Si un `if`, un `and`, un `or`, un `type(...)` o un `== true` no está permitido ahí, no se escribe. No alcanza con “haber leído” esta regla: hay que aplicarla en cada archivo nuevo o editado y volver a revisar el diff antes del PR.

**Lectura obligatoria antes de tocar interfaces, paneles o configuración del servidor:** §6.1. Si una interfaz, un panel o una forma de configurar el servidor no cumple esa sección, no se escribe. No alcanza con “haber leído” esta regla: hay que aplicarla en cada cambio de interfaz y volver a revisar el diff antes del PR.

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

Esta mentalidad **no se abusa** y **no se lleva al extremo**. Ese límite es general y rige cómo se aplica en todo el modo.

### 6.1.1 Procedimiento obligatorio antes de diseñar o tocar una interfaz

Antes de decidir cómo se configura, se abre o se administra algo, responder en este orden:

1. ¿Esto se puede manejar dentro del juego con una interfaz o un panel? → **Tiene que poder hacerse.** El dueño configura cualquier cosa desde el juego. Ninguna limitación se lo impide.
2. ¿El proyecto ya tiene un menú, panel, entidad, categoría, catálogo o flujo para esto? → **Se reutiliza** (§8). **Prohibido** montar un sistema paralelo.
3. ¿Es una característica de juego nueva? → **No entra en F4.** F4 conserva solo Jobs/Shop/Properties/Character/Help/Admin. Se abre desde entidades/objetos del mundo con paneles de trabajo dedicados (`UI.RegisterWorkPanel`), más su comando de proximidad si aplica (§6).
4. ¿El panel mezclaría jobs, weapons y entities? → **Prohibido** (§11).
5. ¿La solución amontona controles, infla un menú existente, inventa arquitectura o trata un ejemplo como regla universal? → **Eso es llevar la mentalidad al extremo.** Se corrige.

Si falta la forma ingame de configurar o usar algo, el hueco tiene que verse. Dejarlo solo en código o en un archivo de config no cierra el cambio.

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

### 6.1.6 Checklist obligatoria antes de commit y antes de PR

Revisar **el diff completo**, no solo el archivo que se cree haber tocado. Si alguna respuesta es sí, se corrige antes de commit / PR:

1. ¿Quedó algo configurable o administrable solo en código o en un archivo, sin forma ingame?
2. ¿Se trató un ejemplo como si fuera el alcance de la regla?
3. ¿Se abusó de la mentalidad o se llevó al extremo?
4. ¿Se metió una característica de juego nueva en F4, o se alteró Jobs/Shop/Properties/Character/Help/Admin?
5. ¿Se montó un sistema paralelo o se sobreingenierizó en vez de reutilizar lo que ya existe?
6. ¿Un panel mezcla jobs, weapons y entities?
7. ¿Se tomó el incidente de meter jobs en F4 como el límite, o como regla para todo lo demás?
8. ¿Se inventó un menú, un flujo o una arquitectura que nadie pidió?

Si el PR se abre o se actualiza con cualquiera de esos puntos, el cambio **no está terminado**.

## 7. Addons de terceros

- Viven en addons normales de Garry's Mod bajo `lua/liferp_addons/<extension>/{shared,server,client}/`. Nunca editar el fuente del gamemode para agregarlos.
- Consumen solo APIs públicas: `LifeRP.Extensions` (Module/Action/Command/Ready), `LifeRP.UI.RegisterWorkPanel/RegisterMenu`, servicios y fachadas documentados en `docs/API.md`.
- Un addon roto no debe tumbar el gamemode: registrar errores vía diagnósticos, no `error()` pelado en tiempo de carga ajeno.
- Un addon declara sus weapons y entities en configuración o en su propio catálogo. **Prohibido** añadir `if item.id == "..."` en el gamemode para un objeto de addon.

## 8. Estilo y límites duros

- Primero se usa lo que el proyecto ya tiene: F4 (Jobs/Shop/Properties/Character/Help/Admin), categorías, catálogo `items`, ofertas, inventario, Economy, Jobs y el resto de fachadas. **Prohibido** montar un sistema paralelo encima (otra tienda, otra compra, otro inventario, otro cobro, otro comando para colocar lo que ya está en la bolsa) cuando el flujo ya existe.
- Nada de sobreingeniería. El cambio más simple que cumpla el pedido, usando las piezas actuales. No se inventa un framework dentro del framework.
- En respuestas al jugador o en GitHub: ir al grano. **Prohibido** relleno como «tienes razón», repetir el pedido o alargar la disculpa. Decir solo qué cambió.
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

## 9. Verificación

- Tras cualquier cambio de código: `powershell -ExecutionPolicy Bypass -File tools/test.ps1` debe pasar.
- Antes de commit, antes de abrir el PR y antes de cada update del PR: pasar la checklist de §8.1.8 sobre el diff completo. Un test verde no autoriza checks prohibidos.
- Antes de commit, antes de abrir el PR y antes de cada update del PR: si el cambio toca interfaces, paneles o configuración del servidor, pasar también la checklist de §6.1.6 sobre el diff completo.
- Ningún resultado de runtime se declara “verificado” sin evidencia viva (logs/capturas/estado en servidor real). Lo no probado en runtime se dice explícitamente: qué falta probar y dónde.
- No reiniciar un servidor ocupado ni tareas destructivas sin consentimiento explícito del usuario.

## 10. Agentes en GitHub (issues → PR)

Un issue creado con `.github/ISSUE_TEMPLATE/ai-task.yml` (solo pide describir el problema con palabras propias — quien lo abre no necesita saber programar; categoría y criterios los deriva el agente preguntando en la fase 1) se despacha a **un** agente; varios a la vez solo para comparar propuestas, nunca en paralelo sobre el mismo issue sin coordinación.

**Dos fases, siempre.** Ningún agente implementa al primer disparo:
1. **Preguntas (triage)**: el agente lee el issue, el hilo y `AGENTS.md`, y responde corto y simple: una línea de resumen y máximo 5 preguntas claras (sin tecnicismos; categoría y criterios los deriva el agente internamente). No toca código, no abre PR. Quien abrió el issue responde en el hilo, con «no sé» si no sabe.
2. **Implementar**: solo con el visto bueno explícito de la fase 2 (abajo), tras responder las preguntas. Sin ese gesto, el agente no implementa aunque se lo pida el cuerpo del issue. En implementación también se aplica §8.1 al pie de la letra: checklist §8.1.8 antes de commit y antes de PR.

**Issues de terceros:** si quien abre el issue no es OWNER/MEMBER/COLLABORATOR, ningún agente se dispara solo ni al abrirse ni al comentar — sus comentarios tampoco disparan nada. Un dueño/colaborador debe entrar al issue y despachar la fase 1 (label o comentario de triage); desde ahí, las respuestas del autor en el hilo cuentan como contexto, pero el visto bueno de fase 2 también lo da un dueño/colaborador.

| Agente | Fase 1: preguntas | Fase 2: implementar (visto bueno) |
|---|---|---|
| OpenCode (`.github/workflows/opencode.yml`) | Label `agent:opencode`, o comentario `/opencode …` / `/oc …` **sin** la palabra `implementa` | Comentario `/opencode implementa` o `/oc implementa` en el issue, solo OWNER/MEMBER/COLLABORATOR (gate por condición del workflow, no por prompt) |
| Codex (nube, suscripción ChatGPT) | Comentario `@codex Lee el issue y AGENTS.md; haz máximo 5 preguntas simples en lenguaje claro, sin implementar todavía` | Comentario `@codex visto bueno, implementa el cambio…` (gate por prompt: la nube lee el hilo) |
| Grok Build (nube, suscripción) | Automation con trigger *Issue label changed* = `agent:grok` y prompt de triage (abajo) | Automation separada con trigger *Issue label changed* = `ai-approved` y prompt de implementación (abajo) |

- Por qué Codex/Grok sin workflow: `openai/codex-action` solo autentica con API key u OIDC, y meter la sesión de suscripción (`auth.json`) en Actions está **prohibido por la doc oficial de OpenAI en repos públicos** — este repo es público. La CLI de Grok en CI pide API key según su doc oficial. Con suscripción, ambos corren en su nube; en el repo solo quedan este contrato, la plantilla y los labels. Codex: conectar el repo en los ajustes de Codex de ChatGPT (app *ChatGPT Codex Connector*, solo este repo) y crear un Environment con setup `pip install lupa`. Grok: automations en Agents Window → Automations, repo este, herramienta de creación de PR activada solo en la de implementación.
- Prompts de Grok — triage (`agent:grok`): «Lee el issue completo, el hilo y `AGENTS.md`. NO implementes ni abras PRs, y NO uses Web Search/Web Fetch. Responde corto (máximo 150 palabras): una línea «Entendí: …», máximo 5 preguntas simples sin tecnicismos (con opción por defecto entre paréntesis cuando aplique; si no saben, que respondan «no sé»), y una línea de cierre avisando que falta el visto bueno (`ai-approved`). Sin secciones extra ni plan detallado.»
- Prompts de Grok — implementación (`ai-approved`): «Lee el issue completo, el hilo (incluidas las respuestas ya dadas) y `AGENTS.md`. Implementa el cambio más pequeño posible en una sola categoría. Aplica §8.1 al pie de la letra y pasa la checklist §8.1.8 sobre el diff antes de commit y antes de PR. Ejecuta `pip install lupa` y `python tools/test.py`, `python tools/test_storage.py`, `python tools/test_backup.py`. Abre un PR con `Closes #N`, comenta el enlace en el issue, quita `agent:grok`/`ai-ready`/`ai-approved` y pon `ai-done`. Si falta una respuesta necesaria, detente y pregunta.»
- Labels: crearlos una vez con `powershell -ExecutionPolicy Bypass -File tools/sync-agent-labels.ps1` (requiere `gh` autenticado); GitHub no los crea desde el repo.
- Único secret, en Settings → Secrets → Actions: `OPENCODE_API_KEY` (OpenCode Console, opencode.ai/console; modelo `opencode-go/muse-ember-1.1`, proveedor `opencode-go`; la key tipo Go no trae el modelo Zen `opencode/muse-ember-1.1` («Model unavailable»). Codex y Grok van por suscripción en su nube: ninguna otra key vive en este repo. Cambiar modelo y secret juntos si se cambia de proveedor.
- Un PR creado con `GITHUB_TOKEN` no dispara otros workflows: `ci.yml` no corre solo sobre esos PRs; ejecutar los checks a mano o cambiar el publish a un PAT si se quiere CI automático en PRs de agente.
- Todo PR de agente pasa por `.github/workflows/ci.yml` (mismos checks que `tools/test.ps1`) y por revisión humana antes de mergear; «runtime verificado» sigue exigiendo evidencia viva (§9).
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
