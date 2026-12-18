# AGENTS.md — Cómo se programa LifeRP

Reglas para cualquier cambio de código en este proyecto. Se aplican a todo el gamemode, sin excepciones por carpeta.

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
- UI: **ninguna característica de juego nueva en F4**. F4 conserva solo Jobs/Shop/Properties/Character/Help/Admin. Todo lo demás se abre desde entidades/objetos del mundo (terminales, estaciones, puntos) con paneles de trabajo dedicados (`UI.RegisterWorkPanel`), más su comando de proximidad si aplica.

## 7. Addons de terceros

- Viven en addons normales de Garry's Mod bajo `lua/liferp_addons/<extension>/{shared,server,client}/`. Nunca editar el fuente del gamemode para agregarlos.
- Consumen solo APIs públicas: `LifeRP.Extensions` (Module/Action/Command/Ready), `LifeRP.UI.RegisterWorkPanel/RegisterMenu`, servicios y fachadas documentados en `docs/API.md`.
- Un addon roto no debe tumbar el gamemode: registrar errores vía diagnósticos, no `error()` pelado en tiempo de carga ajeno.

## 8. Estilo y límites duros

- Sin prefijos numéricos en nombres de archivo, sin listas de forwards, sin archivos `context`/`api`, sin variables/funciones globales sueltas, sin imports no usados, sin código muerto comentado.
- Funciones chicas y de un solo propósito; retornos tempranos en errores; anidación mínima.
- Un cambio = una categoría como máximo por paso (migración categoría por categoría). No mezclar refactor de estructura con cambios de comportamiento en el mismo paso salvo que el comportamiento sea el objeto del cambio.
- Los módulos antiguos de un solo archivo (`LifeRP.Core.Module(id, spec)`) siguen funcionando vía traducción interna de Core; al migrar una categoría se reemplaza ese estilo por handles en todos sus archivos, sin dejar estilos mezclados dentro de la misma categoría.

## 9. Verificación

- Tras cualquier cambio de código: `powershell -ExecutionPolicy Bypass -File tools/test.ps1` debe pasar.
- Ningún resultado de runtime se declara “verificado” sin evidencia viva (logs/capturas/estado en servidor real). Lo no probado en runtime se dice explícitamente: qué falta probar y dónde.
- No reiniciar un servidor ocupado ni tareas destructivas sin consentimiento explícito del usuario.
