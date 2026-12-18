# Saltado — ejemplo de addon

Addon de prueba de la API pública de LifeRP. Añade el job **Saltado** (id `saltado`) cuya única función es saltar alto (`JumpPower` 650 en vez del 200 por defecto).

## Piezas

- `miaddon.lua` — implementación completa. Registra un módulo vía `LifeRP.Extensions.Module`, publica el job en la configuración activa con el flujo público `Config.SaveDraft` + `Config.Publish` (solo si el job no existe), y sincroniza el `JumpPower` de cada jugador según su job actual (`Players.GetCharacter`) con `GetJumpPower`/`SetJumpPower`.
- `lua/liferp_addons/saltado/server.lua` (fuera de esta carpeta) — puente de una línea: el loader de LifeRP descubre `lua/liferp_addons/`, así que incluye este archivo. Si mueves `miaddon.lua` a `lua/liferp_addons/saltado/server/miaddon.lua`, el puente ya no hace falta.

## Probarlo

1. Arranca el servidor. En consola del servidor, `liferp_health` debe listar el módulo `Saltado` en `running` y la revisión de configuración debe subir una vez (el job se publica en el primer arranque).
2. En el juego, abre F4 → Jobs: **Saltado** aparece en la lista.
3. Asigna el job Saltado a tu personaje (slot libre, `max = 0`).
4. Salta: debes saltar mucho más alto. Cambia a otro job y el salto vuelve a la normalidad en menos de un segundo (sincronización por timer), y al reaparecer se mantiene.
5. Reinicia el servidor: no se publica otra revisión (registro idempotente) y el job sigue ahí porque quedó en la configuración activa.
