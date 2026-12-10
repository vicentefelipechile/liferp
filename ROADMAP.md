# LifeRP — Roadmap completo

Fecha: 6 de diciembre de 2026. Versión del proyecto: `0.1.0` (piloto).

Leyenda:

- `[x]` Implementado y presente en el repositorio. Puede seguir necesitando pruebas dentro de GMod.
- `[ ]` Pendiente, roto o todavía no validado en el servidor real.
- Las pruebas en vivo se marcan aparte para no confundir “código escrito” con “flujo comprobado”.

### Avance del cierre del piloto — 6 de diciembre

- Sandbox explícito, arranque idempotente, F4 corregido a `gm_showspare2`, protección de layouts Derma y captura de posiciones implementados.
- `srcds` comprobado en `rp_chile`, sin jugadores: 11 módulos activos, herramientas registradas, creación de armas nativas, modelos válidos en revisión 2 y física de `liferp_item`.
- Cien recargas de Jobs, limpieza de recursos, reinclusión del bootstrap y rollback provocado comprobados dentro de GMod.
- Backup consistente de `sv.db` implementado; restauración y verificaciones automatizadas en SQLite aislado.
- Continuación: arranque bloqueado ante fallos de persistencia, transacciones SQL comprobadas, límite global de objetos, recuperación de excedentes al morir, drag-and-drop y confirmaciones administrativas implementados. UI validada por simulación; interacción real pendiente.
- Interfaz corregida tras rechazo del dashboard: pestañas nativas, filas compactas, paneles rectos y fijos, superficies grises, texto acotado y cajas desplazables. Pruebas con mocks a 800x600, 1280x720 y 1920x1080; aceptación visual real pendiente (`docs/UI.md`).
- **El piloto todavía no se declara cerrado:** faltan clientes reales, posiciones elegidas por un administrador, pruebas de gameplay/UI y arranque de un servidor restaurado. Véase `docs/PILOT.md`.
- El árbol actual incluye pruebas de sintaxis Lua 5.1, transporte de chat aislado y backup/restauración SQLite en un directorio temporal, además de empaquetado GMA local. Las otras baterías antiguas mencionadas en la documentación no están incluidas en `tools/test.ps1` ni se han vuelto a ejecutar en este árbol.

---

## 0. Estado actual del servidor local

- [x] Servidor dedicado `srcds` instalado en `C:\steamcmd\gmodserver`.
- [x] Gamemode `LifeRP` cargado sobre la base `sandbox`.
- [x] Estructura correcta `gamemodes/liferp/gamemode/` y entidades en `gamemodes/liferp/entities/`.
- [x] Game server token configurado; el servidor reporta `secure`.
- [x] CAMI instalado en servidor y cliente.
- [x] LifeRP registra sus privilegios en CAMI (`cami=true`).
- [x] Mapa `rp_chile` instalado en servidor y cliente.
- [x] Repositorio enlazado al servidor mediante junction para desarrollo en vivo.
- [x] Addon de desarrollo `liferp_dev` con `state.json`.
- [x] RCON local con autodetección de IP.
- [x] Lectura de `console.log`.
- [x] Selección/creación de personaje comprobada en vivo.
- [x] Salario acreditado en vivo (saldo 540 observado).
- [x] Corrección de carga de módulos compartidos en cliente.
- [x] Corrección de `util.AddNetworkString` en servidor.
- [ ] Menú principal/F4 estable (error `DScrollPanel` NULL Panel).
- [ ] Tienda comprando y entregando objetos en vivo.
- [ ] Inventario abriendo y moviendo objetos en vivo.
- [x] Inicio del piloto definido sin armas gratuitas: saldo inicial configurable y crowbar de tienda por 200; kit de objetos configurable pendiente.
- [x] Contenido base de armas nativas elegido y su creación comprobada en servidor; equipamiento con cliente pendiente.
- [x] Herramientas Sandbox (`gmod_tool`, physgun) cargadas; entrega/control con jugadores pendiente.
- [ ] Panel de administración probado en vivo.
- [ ] Posiciones `spawn`, `jail` y `release` de `rp_chile` configuradas.
- [ ] Admin mod CAMI instalado o política de grupos persistente definida.
- [ ] Servidor con autoreinicio/servicio, no ventana manual de consola.

---

## 1. F0 — Requisitos y decisiones de producto

- [x] Base técnica elegida: `sandbox` restringido.
- [x] Inventario elegido: cuadrícula.
- [x] Muerte elegida: soltar inventario al morir.
- [x] Arresto elegido: confiscar inventario.
- [x] Personajes elegidos: varios por cuenta.
- [x] Idioma de gameplay elegido: inglés.
- [x] Permisos delegados a CAMI.
- [x] Licencia inicial elegida: MIT.
- [x] Propiedad de puertas asignada a cuenta; pago desde personaje activo.
- [ ] Documento formal de reglas de rol de Mapping Latam.
- [ ] Nivel de seriedad, confrontación y moderación definido.
- [ ] Número objetivo de jugadores simultáneos.
- [ ] Hardware, sistema operativo y rama de GMod fijados.
- [ ] Tasa de tick y mapa(s) objetivo fijados.
- [ ] Lista definitiva de addons/frameworks de armas.
- [ ] Persistencia exacta en muerte, arresto, desconexión, cleanup y cambio de mapa firmada.
- [ ] Decisión de munición, cargadores y accesorios.
- [ ] Profundidad de trabajos, policía, propiedades y vehículos definida.
- [ ] Personal autorizado para editar reglas, publicar, reparar y recargar.
- [ ] Datos que se importarán del servidor anterior definidos.
- [ ] Registro de dependencias, autores y licencias finalizado.
- [ ] Matriz de funciones del plan marcada como incorporar/agrupar/aplazar/descartar.
- [ ] Aprobación de la comunidad sobre el alcance del piloto.
- [ ] Confirmación de que Loretta será solo validador o también generador.

---

## 2. F1 — Prototipos de riesgo

- [x] Prototipo de cuadrícula pura (`shared/grid.lua`).
- [x] Pruebas puras de cuadrícula, utilidades y validación de configuración.
- [x] Simulación de arranque del servidor con SQLite real.
- [x] Simulación de flujo compra → inventario → equipar → soltar → recoger.
- [x] Simulación de carga de módulos servidor.
- [x] Simulación de carga de módulos cliente.
- [x] Validación de sintaxis GLua con Loretta.
- [x] Prototipo de recarga de módulo dentro de GMod, en servidor vacío.
- [ ] Prototipo de red con dos clientes reales.
- [x] Prototipo de entidad de mundo servidor y física dentro de GMod; presentación cliente pendiente.
- [ ] Prototipo de caída entre operación durable y entidad real.
- [x] Prueba de recarga cien veces de Jobs sin acumulación de recursos; timers antiguos eliminados en GMod.
- [ ] Prueba de CAMI con un admin mod asíncrono real.
- [ ] Prueba de base Sandbox y contenido de armas/herramientas.
- [x] Backup real y restauración SQLite aislada comprobados, con integridad y conteos de las 14 tablas; arranque de servidor restaurado pendiente.

---

## 3. F2 — Núcleo modular

- [x] Namespace público `LifeRP.<Module>.<Function>`.
- [x] Constructor declarativo `LifeRP.Core.Module`.
- [x] Registro de módulos con dependencias.
- [x] Orden de arranque por dependencias.
- [x] Ciclo `init`, `start`, `quiesce`, `stop`, `exportState`, `importState`, `health`.
- [x] Recursos registrados por módulo.
- [x] Limpieza de hooks, timers, acciones, comandos y push.
- [x] Fachada estable por módulo.
- [x] API de recarga controlada.
- [x] Diagnóstico agrupado y limitado.
- [x] Comandos de consola `liferp_health`, `liferp_modules`, `liferp_reload`, `liferp_privileges`.
- [x] Protocolo de red versionado.
- [x] Fragmentación de paquetes con límites.
- [x] Compresión de payloads.
- [x] Solicitud/respuesta correlacionada.
- [x] Acciones diferidas para CAMI asíncrono.
- [x] Rate limiting por jugador y acción.
- [x] Notificaciones y pushes dirigidos.
- [x] Arranque del servidor retrasado a `Initialize`/fallback.
- [x] Hacer idempotente la reinclusión completa del gamemode en el mismo proceso, conservando servicios; no equivale a hot reload.
- [ ] Handshake de protocolo al conectar cliente.
- [ ] Resincronización forzada si el cliente pierde continuidad.
- [ ] Recarga de módulos cliente sin descargar Lua nueva.
- [x] Notificar a la UI para reconstruir menú/inventario tras recarga; comprobación visual pendiente.
- [x] Prueba de recarga real y rollback provocado dentro de GMod, sin jugadores.
- [ ] Exportación de diagnóstico sin secretos.
- [ ] Persistencia de estado de salud entre reinicios.
- [x] Política de arranque bloqueado si fallan servicios esenciales: rechazo de conexiones/acciones y fallback Sandbox; diagnóstico por consola.
- [ ] Integración de errores de cliente con el log del servidor.

---

## 4. F3 — Persistencia y permisos

- [x] SQLite integrado.
- [x] Migraciones secuenciales.
- [x] Tabla de esquema.
- [x] Transacciones con rollback.
- [x] Tablas de personajes, cuentas, contenedores, objetos.
- [x] Tabla de solicitudes idempotentes.
- [x] Tabla de operaciones durables.
- [x] Ledger económico.
- [x] Audit administrativo.
- [x] Tabla de configuración, borradores y revisiones.
- [x] Tabla de propiedades y policía.
- [x] Manejo de DDL de GMod que devuelve `nil` sin error.
- [x] Limpieza de solicitudes/operaciones antiguas.
- [x] CAMI registrado en servidor y cliente.
- [x] Privilegios LifeRP registrados.
- [x] Fallback a grupos de GMod si CAMI no existe.
- [x] Actor de consola para operaciones administrativas.
- [x] Revalidación de permisos en cada acción.
- [ ] Admin mod CAMI instalado y configurado.
- [ ] Persistencia de grupos/privilegios en producción vía CAMI o `users.cfg`.
- [x] Pruebas automatizadas de base no disponible, migración fallida y bloqueo limpio; inyección de fallo al arrancar GMod real pendiente.
- [ ] Backup automático probado.
- [x] Restauración de backup real probada en directorio SQLite separado; arranque de GMod restaurado pendiente.
- [ ] Retención de ledger/auditoría definida.
- [ ] Adaptador MySQL/MariaDB.
- [x] Rechazar esquemas futuros e historiales no secuenciales sin sembrar datos nuevos; pruebas SQLite automatizadas.
- [ ] Pruebas de concurrencia con operaciones superpuestas.
- [ ] Herramienta de importación de datos del servidor anterior.
- [ ] Rotación de secretos y credenciales documentada.

---

## 5. F4 — Configuración y panel administrativo

- [x] Esquema tipado de configuración.
- [x] Valores por defecto.
- [x] Límites y rangos.
- [x] Validación de referencias entre catálogos.
- [x] Borradores persistentes.
- [x] Publicación con revisión esperada.
- [x] Detección de conflicto entre administradores.
- [x] Revisión pendiente/activa.
- [x] Historial de revisiones.
- [x] Revertir creando revisión nueva.
- [x] Importar/exportar JSON validado.
- [x] Auditoría de publicación y reversión.
- [x] Panel Derma base.
- [x] Pestaña de ajustes simples.
- [x] Pestaña de catálogos.
- [x] Pestaña de historial.
- [x] Pestaña de módulos y diagnósticos.
- [x] Pestaña de auditoría.
- [x] Herramientas de mantenimiento.
- [x] Ajuste de economía desde mantenimiento.
- [x] Liberación policial desde mantenimiento.
- [x] Liberación de propiedades desde mantenimiento.
- [x] Registro de cambios al guardar borrador.
- [x] Añadir padres explícitos y protección de layouts de `DScrollPanel` tras retirar hijos; regresión simulada pasa, validación visual pendiente.
- [ ] Probar el panel completo dentro de GMod.
- [x] Formularios tipados para añadir, editar y eliminar trabajos, con color y capacidades.
- [x] Formularios tipados para objetos, con opciones de equipo y uso.
- [x] Formularios de ofertas con selector de objeto y precio/cantidad.
- [x] Formulario de precios de puertas por mapa con captura de la puerta observada; visualización espacial de todas las puertas pendiente.
- [ ] Editor visual de grupos de puertas.
- [x] Botón “usar mi posición actual” para spawn/cárcel/liberación, con coordenadas observadas por servidor y publicación por borrador.
- [ ] Validación inline por campo.
- [ ] Diferencias visuales campo a campo antes de publicar.
- [ ] Vista de comparación entre revisiones.
- [ ] Paginación de catálogos grandes.
- [ ] Previsualización de reparaciones antes de ejecutarlas.
- [x] Confirmación explícita para operaciones administrativas con payload congelado; cancelación y cierre probados por simulación.
- [ ] Gestión de permisos desde el panel (delegada a CAMI).
- [ ] Migraciones de esquema de configuración.
- [ ] Localización del panel si se decide.
- [ ] Prueba de publicación fallida y recuperación al arrancar.

---

## 6. F5 — Inventario y economía

- [x] Definiciones de objetos.
- [x] Instancias persistentes.
- [x] Contenedores de mochila y confiscado.
- [x] Ubicación autoritativa única.
- [x] Cuadrícula con ancho/alto.
- [x] Rotación al colocar.
- [x] Mover objetos.
- [x] Apilar.
- [x] Dividir cantidades.
- [x] Equipar.
- [x] Desequipar.
- [x] Usar objetos curativos.
- [x] Soltar al mundo.
- [x] Recoger del mundo.
- [x] Entidad `liferp_item` para representación de mundo.
- [x] Operaciones durables de mundo.
- [x] Reconciliación de operaciones pendientes.
- [x] Reconciliación de cleanup/mapa.
- [x] Recuperación por cambio de mapa.
- [x] Confiscación al arrestar.
- [x] Devolución al liberar.
- [x] Caída de inventario al morir.
- [x] Persistencia al desconectarse.
- [x] Registro de armas por adaptador.
- [x] Bloqueo de drop/pickup de armas vinculadas.
- [x] Sincronización de equipamiento al spawn.
- [x] Cuenta por personaje.
- [x] Saldo inicial.
- [x] Transferencias atómicas.
- [x] Compras atómicas.
- [x] Ventas.
- [x] Salarios por ciclo.
- [x] Ledger de entradas/salidas.
- [x] Idempotencia de compra/venta/transferencia.
- [x] Límite de saldo.
- [x] Rechazo de operaciones con inventario lleno.
- [x] Definiciones faltantes preservan instancias.
- [x] UI de inventario en cuadrícula.
- [x] Equipo separado de la cuadrícula.
- [x] Aviso de confiscado y recuperación.
- [ ] Probar la UI de inventario en vivo.
- [ ] Probar la tienda en vivo.
- [x] Elegir contenido nativo y arranque sin armas gratuitas: saldo inicial y compra de crowbar, sin framework externo.
- [x] Reconocer clases nativas además de SWEPs y comprobar creación de `weapon_pistol`/`weapon_crowbar` en GMod; equipar con cliente pendiente.
- [ ] Persistencia de munición.
- [ ] Persistencia de cargadores/accesorios.
- [ ] Intercambio de objetos entre jugadores.
- [ ] UI de banco/transferencias.
- [x] Drag-and-drop nativo en la cuadrícula mediante `inventory.move`; rechazo autoritativo probado, ratón real pendiente.
- [ ] Iconos y modelos válidos para todos los objetos.
- [ ] Prueba de duplicación con dos jugadores.
- [ ] Prueba de muerte con inventario grande.
- [ ] Prueba de arresto durante compra.
- [ ] Prueba de equipar y morir en el mismo intervalo.
- [ ] Prueba de desconexión durante traslado.
- [ ] Prueba de caída entre persistencia y entidad.
- [ ] Prueba de falta de definición tras actualizar.
- [ ] Prueba de fallo de adaptador de arma.
- [ ] Prueba de bolsa llena sin débito.
- [ ] Prueba de reducción de capacidad con overflow.
- [ ] Prueba de cambio de mapa con objetos en mundo.
- [ ] Prueba de recuperación manual desde el panel.
- [ ] Bloqueo total de rutas alternativas de pickup/drop.
- [x] Límite global configurable de `liferp_item` (256 por defecto); drops manuales intactos, excedentes de muerte a recuperación y reconciliación acotada.
- [ ] Kit inicial configurable.
- [ ] Decisión sobre armas por trabajo.

---

## 7. F6 — Piloto jugable

- [x] Entrada al servidor.
- [x] Creación de personaje.
- [x] Selección de personaje.
- [x] HUD básico.
- [x] Salario acreditado.
- [x] Chat IC/OOC/ME.
- [ ] Menú F4 estable.
- [ ] Menú F1 estable.
- [ ] Cambio de trabajo en vivo.
- [ ] Compra en tienda en vivo.
- [ ] Equipar arma comprada en vivo.
- [ ] Mover objeto en la cuadrícula en vivo.
- [ ] Usar objeto en vivo.
- [ ] Soltar y recoger en vivo.
- [ ] Morir y soltar inventario en vivo.
- [ ] Arrestar, confiscar y liberar en vivo.
- [ ] Comprar puerta y controlar acceso en vivo.
- [ ] Construir props y probar protección en vivo.
- [ ] Panel administrativo en vivo.
- [x] Publicar una revisión de configuración en vivo desde consola (revisión 2, modelo de medkit); panel pendiente.
- [ ] Revertir una revisión en vivo.
- [x] Recargar Jobs en vivo, sin jugadores.
- [ ] Reconectar y conservar personaje/dinero/objetos.
- [ ] Prueba con dos jugadores.
- [ ] Configurar posiciones de `rp_chile`.
- [ ] Corregir errores encontrados en la primera sesión.
- [ ] Cerrar el primer hito demostrable del plan.

---

## 8. F7 — Sistemas RP

### Trabajos

- [x] Registro de trabajos.
- [x] Salario.
- [x] Cupos.
- [x] Asignación propia.
- [x] Asignación administrativa por API/CAMI.
- [x] Capacidades de trabajo (`police.arrest`, `players.heal`, `sandbox.build`).
- [ ] Whitelist por jugador/personaje.
- [ ] Loadouts por trabajo.
- [ ] Herramientas por trabajo.
- [ ] Spawn por trabajo.
- [ ] Acceso a puertas por trabajo.
- [ ] Efectos al cambiar de trabajo.
- [ ] Historial de cambios de trabajo.
- [ ] Validación de eliminación de trabajo ocupado (existe y se prueba en simulación, falta prueba en vivo).

### Policía

- [x] Arresto.
- [x] Liberación.
- [x] Confiscación.
- [x] Cárcel.
- [x] Expiración automática.
- [x] Persistencia de arresto al reconectar.
- [x] Restricción de zona de cárcel.
- [ ] Registro de antecedentes.
- [ ] Búsqueda de inventario.
- [ ] Órdenes de registro.
- [ ] Multas.
- [ ] Licencias.
- [ ] Lista de sospechosos/wanted.
- [ ] Taquilla policial compartida.
- [ ] Evidencias.
- [ ] Liberación por fianza.
- [ ] Fugas de cárcel.
- [ ] UI policial.

### Propiedades

- [x] Compra de puertas.
- [x] Propiedad persistente por mapa.
- [x] Bloqueo/desbloqueo.
- [x] Lista de acceso por cuenta.
- [x] Concesión/revocación por comando.
- [x] Precio por defecto.
- [x] Overrides por mapa/puerta.
- [x] Límite de puertas por cuenta.
- [x] Límite de accesos.
- [x] Lista de propiedades.
- [ ] Grupos de puertas.
- [ ] Alquiler.
- [ ] Venta de propiedades.
- [ ] Hipotecas.
- [ ] Garajes.
- [ ] Vehículos.
- [ ] Editor visual de puertas.
- [ ] UI de gestión de acceso.
- [ ] Botones/ascensores/portones.
- [ ] Limpieza al borrar cuenta.
- [ ] Transferencia de propiedad.

### Protección

- [x] Propiedad runtime de props.
- [x] Límite de props por personaje.
- [x] Bloqueo de herramientas.
- [x] Bloqueo de physgun.
- [x] Bloqueo de gravity gun.
- [x] Bloqueo de daño.
- [x] Bypass administrativo CAMI.
- [x] Limpieza de props propios.
- [ ] Persistencia de propiedad de props.
- [ ] Adaptador CPPI.
- [ ] Permisos por herramienta.
- [ ] Cobertura de undo/duplicator.
- [ ] Políticas de cleanup y recuperación.
- [ ] Herramientas administrativas de props.
- [ ] Pruebas con props de otros jugadores.

### Chat y UI

- [x] Canal IC.
- [x] Canal OOC.
- [x] Canal `/me`.
- [x] Comandos con registro modular.
- [x] Rate limit.
- [x] Ayuda por comandos.
- [x] HUD.
- [x] Menú principal con pestañas nativas y filas buscables de trabajos/tienda.
- [x] Menú de personajes.
- [x] Menú de inventario.
- [x] Menú de administración.
- [ ] Corregir scroll/layout NULL Panel.
- [x] Drag-and-drop de inventario implementado y probado con mock; interacción en cliente pendiente.
- [x] Confirmaciones de acciones administrativas implementadas y probadas con mock; interacción en cliente pendiente.
- [x] Tema compartido, formularios y diálogos nativos, miniaturas de objetos e inspector con acciones contextuales.
- [x] Ventanas acotadas a pantalla y distribución de inventario apilada en pantallas estrechas; pruebas de layout por simulación.
- [x] Menús fijos sin arrastre ni redimensionado; etiquetas sin crecimiento automático y textos largos encapsulados.
- [x] Chat IC y `/me` local por radio configurable, OOC global; transporte y destinatarios probados aisladamente, cliente real pendiente.
- [ ] Radio.
- [ ] Mensajes privados.
- [ ] Canal administrativo.
- [ ] Sonidos de chat.
- [ ] Indicador de escritura.
- [ ] Historial de notificaciones.
- [ ] Accesibilidad y escalado.
- [ ] Selector de acciones/emotes.
- [ ] Cámara de muerte.
- [ ] F1/F4 configurables por Mapping Latam.

### Jugadores

- [x] Varios personajes por cuenta.
- [x] Selección de personaje.
- [x] Creación de personaje.
- [x] Cambio de personaje.
- [x] Muerte y respawn.
- [x] Drop al morir.
- [x] Desconexión conserva inventario.
- [x] Detección de inactividad.
- [x] Curación básica.
- [ ] Borrado seguro de personaje.
- [ ] Modelos/apariencia por personaje.
- [ ] Whitelist/ característica por personaje.
- [ ] Sueño/desmayo con ragdoll.
- [ ] Escalado de jugador.
- [ ] Espectador.
- [ ] Consecuencias AFK configurables.
- [ ] Reglas completas de muerte/arresto/desconexión.
- [ ] Migración de personajes existentes.

### Mecánicas adicionales del plan

- [ ] Hambre/sed.
- [ ] Comida y consumibles completos.
- [ ] Vehículos.
- [ ] Llaves de vehículo.
- [ ] Compatibilidad de pasajeros.
- [ ] Crafting.
- [ ] Contratos/encargos.
- [ ] Propinas.
- [ ] Eventos ambientales (meteoritos, terremotos, fuego).
- [ ] Animaciones/emotes.
- [ ] Objetos de trabajo.
- [ ] Sonidos de personaje/profesión.
- [ ] Mensajes externos de Mapping Latam.
- [ ] Trabajos médicos completos.
- [ ] Contrabando/actividades económicas.
- [ ] Monte dinámico de contenido Workshop.
- [ ] SWEPs propias con contrato de recarga.

---

## 9. F8 — Rendimiento, diagnóstico y operación

- [ ] Medir servidor limpio sin módulos.
- [ ] Medir cada módulo activado.
- [ ] Medir tick time y percentiles.
- [ ] Medir FPS del cliente.
- [ ] Medir tiempo y volumen de consultas SQLite.
- [ ] Medir red por jugador/acción/módulo.
- [ ] Medir entidades, props y objetos de mundo.
- [ ] Medir memoria y recolector en sesiones largas.
- [ ] Medir duración y tasa de error de recargas.
- [ ] Medir operaciones pendientes/conflictos.
- [ ] Fijar presupuesto de rendimiento con hardware real.
- [ ] Prueba de carga con bots/clientes simulados.
- [ ] Prueba de carga con jugadores reales.
- [ ] Backup automático.
- [x] Restauración SQLite de backup real ensayada en directorio aislado; arranque de servidor restaurado pendiente.
- [ ] Inyección de fallo de base de datos.
- [ ] Inyección de fallo de adaptador de arma.
- [ ] Inyección de pérdida de red.
- [ ] Inyección de cleanup/cambio de mapa.
- [ ] Recuperación tras crash.
- [ ] Sesión prolongada de varias horas.
- [ ] Rotación de logs.
- [ ] Exportación de diagnóstico.
- [ ] Redacción de secretos.
- [ ] Alertas/monitorización.
- [ ] Servicio de Windows/autoreinicio.
- [ ] Firewall y RCON restringidos.
- [ ] Documento de capacidad del servidor.

---

## 10. F9 — Distribución y release

- [x] Script de empaquetado GMA probado localmente con lista blanca de archivos; instalación limpia y publicación pendientes.
- [ ] Instalación limpia desde cero.
- [ ] Actualización desde versión anterior.
- [ ] Paquete Workshop.
- [ ] Colección Workshop limpia sin DarkRP.
- [ ] Licencia y créditos de `rp_chile`.
- [ ] Instrucciones de CAMI.
- [ ] Decisión de admin mod.
- [ ] Etiqueta de versión.
- [ ] Notas de API y esquema.
- [ ] Migraciones documentadas.
- [ ] Procedimiento de recuperación.
- [ ] Ejemplos propios.
- [ ] Repositorio público configurado.
- [ ] Workshop publicado.
- [ ] Verificación de que el paquete no contiene secretos.
- [ ] Revisión de procedencia.
- [ ] LICENSE incluida.
- [ ] Dependencias externas registradas.
- [ ] Prueba de instalación en servidor limpio.
- [ ] Prueba de actualización en servidor con datos.

---

## 11. Seguridad operativa

- [x] Cliente solo solicita acciones.
- [x] Identidad reconstruida desde la conexión.
- [x] Validación de payloads.
- [x] Límites de tamaño y profundidad.
- [x] Rate limiting.
- [x] Idempotencia por solicitud.
- [x] Precios y permisos decididos en servidor.
- [x] Inventario privado dirigido solo al dueño.
- [x] Comprobación de CAMI en acciones administrativas.
- [x] Token y contraseña RCON fuera de Git.
- [ ] Revisión de inyección SQL con casos maliciosos.
- [ ] Revisión de inyección/abuso en chat y Derma.
- [ ] Revisión de seguridad del admin mod.
- [ ] Prueba de panel abierto con permiso revocado.
- [ ] Firewall/RCON documentado.
- [ ] Rotación del token de servidor.
- [ ] Rotación de contraseña RCON.
- [ ] Límite de conexiones/acciones por IP.
- [ ] Protección contra spam de entidades.
- [ ] Redacción de secretos en diagnósticos.
- [ ] Integridad del audit log.
- [ ] Política de divulgación de vulnerabilidades.

---

## 12. Pruebas

- [x] Pruebas puras de cuadrícula.
- [x] Pruebas puras de utilidades.
- [x] Pruebas puras de validación de configuración.
- [x] Pruebas de arranque del servidor con SQLite real.
- [x] Pruebas de flujo inventario/economía fuera de GMod.
- [x] Pruebas de carga de módulos servidor.
- [x] Pruebas de carga de módulos cliente.
- [x] Validación Loretta de 31 archivos, sin errores ni advertencias.
- [ ] Prueba real de dos jugadores recogiendo el mismo objeto.
- [ ] Prueba real de compra repetida.
- [ ] Prueba real de precio cambiado durante compra.
- [ ] Prueba real de caída entre persistencia y entidad.
- [ ] Prueba real de desconexión durante traslado.
- [ ] Prueba real de equipar/morir.
- [ ] Prueba real de arresto durante compra.
- [ ] Prueba real de falta de definición.
- [ ] Prueba real de fallo de adaptador de arma.
- [ ] Prueba real de base de datos no disponible.
- [ ] Prueba real de dos administradores publicando.
- [ ] Prueba real de permiso revocado con panel abierto.
- [ ] Prueba real de recarga con operaciones activas.
- [ ] Prueba real de callback de generación anterior.
- [x] Prueba real de cien recargas de Jobs en servidor vacío.
- [ ] Prueba real de cleanup/cambio de mapa.
- [ ] Prueba real de restauración de backup.
- [ ] Prueba real de solicitudes malformadas y alta frecuencia.
- [ ] Prueba Derma de todos los paneles.
- [ ] Prueba de entidad `liferp_item` cliente/servidor.
- [ ] Prueba de mapa `rp_chile` con contenido.
- [ ] Prueba de posiciones de spawn/cárcel/liberación.
- [ ] Prueba de armas y munición.
- [ ] Prueba de rendimiento con carga.

---

## 13. Documentación

- [x] README.
- [x] Arquitectura.
- [x] API.
- [x] Configuración.
- [x] Inventario.
- [x] Operaciones.
- [x] Decisiones de alcance.
- [x] Procedencia.
- [x] Loretta.
- [x] Servidor de desarrollo.
- [x] Contribución.
- [x] Changelog.
- [ ] Manual de usuario final de Mapping Latam.
- [ ] Runbook administrativo.
- [ ] Guía de configuración de posiciones por mapa con capturas.
- [ ] Registro final de dependencias/licencias.
- [ ] Documentación en español si la comunidad la quiere.
- [ ] Ejemplos de extensión.
- [ ] Ejemplos de adaptadores de armas.
- [x] Guía y herramientas de backup/restauración SQLite validadas; certificación de un servidor restaurado pendiente.
- [ ] Informe de rendimiento.
- [ ] Lista de bugs conocidos y limitaciones.
- [ ] Política de seguridad.
- [ ] Notas de release por versión.
- [ ] Guía de despliegue en producción.

---

## 14. Deuda técnica y cambios probables

- [x] Hacer idempotente la reinclusión completa del gamemode en el mismo proceso; cambios de núcleo requieren reinicio.
- [ ] Añadir handshake/resincronización de protocolo.
- [x] Reemplazar editores JSON de catálogos por formularios tipados y presentar auditoría/inspección como información legible.
- [x] Ajustes compactos, modos Simple/Avanzado con presets definidos por esquema y valores personalizados conservados.
- [x] Categorías expandibles de ajustes y módulos con estado persistente en cliente.
- [x] Añadir captura de posiciones observadas por el servidor desde el panel.
- [ ] Añadir previsualización de diferencias de configuración.
- [ ] Añadir previsualización de reparaciones de inventario.
- [x] Añadir herramientas CLI de backup consistente, verificación y restauración offline.
- [ ] Añadir servicio de servidor con autoreinicio.
- [x] Añadir límite global de objetos de inventario; un límite global de otros tipos de entidad sigue pendiente.
- [ ] Añadir exportación de diagnóstico.
- [x] Añadir comprobación reproducible de recarga/rollback real en addon de desarrollo (`liferp_pilot_check.lua`).
- [ ] Añadir pruebas de UI automatizadas o manuales documentadas.
- [x] Añadir compatibilidad con armas nativas del piloto; gameplay y munición pendientes.
- [ ] Añadir admin mod CAMI o persistencia de grupos.
- [ ] Revisar licencia/distribución de `rp_chile`.
- [ ] Revisar todos los errores de la primera sesión.
- [ ] Confirmar que Loretta no es un generador C# si no se desea.
- [ ] Documentar el flujo de actualización sin reinicio y sus límites reales.

---

## 15. Bloqueos actuales que impiden el piloto

- [ ] Menú principal/F4 con `DScrollPanel` NULL Panel.
- [x] Herramientas Sandbox registradas (`gmod_tool`, physgun); falta probar entrega/protección con jugadores.
- [x] Armas nativas disponibles y creadas en servidor; falta equipamiento con cliente.
- [x] Modelos de catálogo validados en servidor; medkit corregido mediante revisión 2.
- [ ] Posiciones de `rp_chile` sin configurar.
- [ ] Panel administrativo sin probar.
- [ ] Sin admin mod CAMI instalado.
- [ ] Falta arrancar un servidor restaurado; backup real y restauración SQLite aislada ya comprobados.
- [ ] Sin pruebas de duplicación/muerte/arresto en GMod.
- [ ] El mapa y contenido externo no forman parte del paquete reproducible.
- [ ] El servidor depende de una ventana de consola manual.

---

## 16. Orden inmediato recomendado

- [x] Aplicar protección de `DScrollPanel` y prueba simulada; confirmar resultado dentro del cliente.
- [ ] Probar F4, F1, tienda e inventario en vivo.
- [x] Definir contenido base nativo y arranque mediante saldo/tienda, sin armas gratuitas.
- [ ] Configurar `spawn`, `jail` y `release` de `rp_chile`.
- [ ] Probar tienda → inventario → equipar → soltar → recoger.
- [ ] Probar muerte → drop → respawn.
- [ ] Probar arresto → confiscación → liberación.
- [ ] Probar panel administrativo y publicación de configuración.
- [ ] Probar reconexión y persistencia.
- [x] Implementar backup/restauración de SQLite con verificación y copia previa.
- [x] Probar recarga/rollback de Jobs en GMod sin jugadores; con operaciones/clientes pendientes.
- [ ] Cerrar el primer hito demostrable del plan.
