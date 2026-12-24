# LifeRP bot

Bot propio de GitHub para este proyecto: vive dentro de este mismo repo, en la carpeta `github/` (no entra al paquete del addon: `tools/package.ps1` solo copia `gamemodes/liferp/*.lua`). Corre 24/7 en un VPS (no en GitHub Actions) y usa solo OpenCode (`opencode run --standalone --auto`, el mismo patrón que ya probó el workflow del repo).

Flujo (ver el `PLAN.md` original): tu amigo abre un issue con sus palabras → el bot pregunta solo lo que falta de gameplay → responden en el hilo → `/bot implementa` → PR abierto → correcciones hablando, actualizando el mismo PR. Nunca mergea solo. Solo trabaja en issues/comentarios de OWNER/MEMBER/COLLABORATOR.

**Labels que mantiene el bot** en cada issue (los crea solo si no existen; el permiso Issues Read&write ya los cubre, no hay que crearlos a mano):

| Label | Cuándo |
|---|---|
| `bot:aclarando` | El bot hizo preguntas y espera respuestas (o quedó bloqueado pidiendo un dato) |
| `bot:listo` | La idea ya está clara, falta que alguien escriba `/bot implementa` |
| `bot:implementando` | El agente está corriendo (implementación o fixup) |
| `bot:pr-abierto` | Hay un PR del bot esperando revisión |

El estado `aclarando`/`listo` lo declara el propio agente en `.liferp-bot/status.md` durante el triage; el bot solo aplica el label, nunca toca labels puestos por humanos.

## Estructura

```
bot.py               Punto de entrada: arma config, cliente, runner y servidor
liferp_bot/
  config.py          Configuración (.env / variables de entorno)
  routing.py         Decisión pura webhook -> job (permisos, comandos, firma)
  github_app.py      GitHub App: JWT RS256, token de instalación, API REST
  task.py            Brief por job escrito a disco en el worktree (.liferp-bot/)
  runner.py          Worker único: git/worktrees, subproceso OpenCode, publicación del PR
  server.py          Servidor HTTP del webhook (/webhook, /healthz)
  store.py           SQLite: deliveries, historial de jobs y artefactos por job
.env.example         Variables a completar en el VPS
liferp-bot.service   Unidad systemd
```

Python stdlib + `cryptography` (firma RS256 del JWT de la GitHub App). Sin otros deps.

**Persistencia — todo vive en SQLite (`state.db`, junto a `bot.py`):**

| Tabla | Qué guarda |
|---|---|
| `deliveries` | Webhooks ya vistos (anti-reentrega de GitHub) |
| `jobs` | Cada job: tipo (triage/implement/fixup), issue, rama, estado (`queued/running/done/failed/blocked`), error, URL y número de PR, tiempos |
| `artifacts` | Por job: `task.md`, `issue.md`, `pr.md` (contexto enviado al agente) y `answer.md`/`blocked.md` (salida del agente) |

Un job se persiste antes de correr; si el bot se reinicia, los jobs `queued` se vuelven a encolar solos y los que estaban `running` quedan marcados `failed` (interrumpidos). Respaldar el bot = respaldar `state.db` junto con `.env`. El clon del repo vive en `repos/liferp` y cada issue usa un worktree en `worktrees/issue-N` sobre la rama `bot/issue-N`.

**Dónde vive el contexto:** en disco, dentro del worktree de cada job — nunca pegado en el prompt. Por job el bot escribe `.liferp-bot/task.md` (la tarea), `.liferp-bot/issue.md` (snapshot del hilo vía API) y, en fixups, `.liferp-bot/pr.md`. Invoca OpenCode con dos líneas («lee `.liferp-bot/task.md` y ejecútalo con tus herramientas») y el agente trabaja nativo en ese worktree: lee `AGENTS.md` y el código, edita archivos, corre los tests y, si necesita el hilo en vivo, usa `gh` con el `GH_TOKEN` del entorno. Al terminar, el bot borra `.liferp-bot/` antes de commitear: esos archivos jamás entran al PR. El contexto del repo nunca se copia a ningún prompt: es el propio worktree.

## Crear la GitHub App (una sola vez, ~5 min)

1. GitHub → tu perfil/organización → Settings → Developer settings → GitHub Apps → **New GitHub App**.
2. Nombre: `liferp-bot`. Homepage URL: la del repo.
3. Webhook: URL `https://TU-DOMINIO/webhook`, Webhook secret: inventá uno largo y guardalo (va en `.env`).
4. Permissions (Repository): **Issues: Read & write**, **Pull requests: Read & write**, **Contents: Read & write**. Metadata queda Read-only (automático).
5. Subscribe to events: **Issues**, **Issue comment**, **Pull request review comment**.
6. Create. En la página de la App: anotá el **App ID** y generá una **private key** (se descarga un `.pem`, solo una vez).
7. **Install App** → solo el repo `vicentefelipechile/liferp` → Install. El installation ID se puede descubrir solo (el bot lo busca si `GITHUB_APP_INSTALLATION_ID` está vacío).

Los comentarios y commits salen como `liferp-bot[bot]`, no como tu usuario.

## VPS (Linux)

Requisitos: Python 3.11+ (con `python3-venv`), git, `gh`, OpenCode instalado y autenticado, y HTTPS público hacia el bot. **No necesitas dominio propio**: un subdominio gratis (ej. DuckDNS: `tunombre.duckdns.org` apuntando a la IP del VPS + Caddy con HTTPS automático) sirve igual; también valen un dominio tuyo con reverse proxy o un túnel (Cloudflare Tunnel, Tailscale Funnel). Los túneles temporales tipo `trycloudflare/ngrok` gratis cambian de URL en cada reinicio: sirven para probar, pero cada vez toca actualizar la Webhook URL en los ajustes de la App.

```bash
sudo useradd -r -s /usr/sbin/nologin liferpbot   # el servicio corre como este usuario, jamás root
git clone <url-de-este-repo> /opt/liferp
sudo chown -R liferpbot:liferpbot /opt/liferp
sudo -u liferpbot bash -c 'cd /opt/liferp/github && python3 -m venv .venv && .venv/bin/pip install -r requirements.txt lupa'
curl -fsSL https://opencode.ai/install | bash   # deja `opencode` en el PATH
sudo apt install -y gh                          # el agente lee el hilo en vivo con gh
cp .env.example .env                             # App ID, ruta al .pem, secret, OPENCODE_API_KEY
chmod 600 .env *.pem
```

Si el `opencode` binario no queda en el PATH del usuario del servicio, poné `OPENCODE_BIN=/ruta/al/opencode` en `.env`.

El bot clona el repo otra vez dentro de `github/repos/liferp` para trabajar en worktrees por issue; todo eso está en el `.gitignore` de esta carpeta.

Reverse proxy hacia `127.0.0.1:8765` (el bot escucha solo en localhost). Ejemplo Caddy (una línea), igual de válido con dominio propio o con un subdominio DuckDNS apuntando al VPS:

```
tunombre.dominio { reverse_proxy 127.0.0.1:8765 }
# o: tunombre.duckdns.org { reverse_proxy 127.0.0.1:8765 }
```

**Cloudflare Tunnel** (alternativa al reverse proxy, tampoco necesita dominio propio para pruebas):

```bash
# instala cloudflared (este VPS es aarch64; en x86_64 usa cloudflared-linux-amd64.deb)
curl -fsSL https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-arm64.deb -o /tmp/cloudflared.deb
sudo dpkg -i /tmp/cloudflared.deb
# túnel rápido: imprime una URL https://<random>.trycloudflare.com
cloudflared tunnel --url http://127.0.0.1:8765
```

La Webhook URL queda `https://<random>.trycloudflare.com/webhook`. Ojo: esa URL **cambia en cada reinicio** del túnel (actualízala en los ajustes de la App cada vez). Para una URL estable: Zero Trust → Networks → Tunnels → Create tunnel (nombre `liferp-bot`, copia el token para el conector en el VPS) → Public Hostname `bot.<tu-dominio>` → HTTP `http://localhost:8765`. Eso sí requiere tener un dominio en Cloudflare.

Servicio:

```bash
sudo cp liferp-bot.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now liferp-bot
journalctl -u liferp-bot -f   # logs
curl localhost:8765/healthz   # debe responder "ok"
```

Probá el webhook real: en la página de la App → **Recent Deliveries** → el ping debería dar 200. Después abrí un issue de prueba con tu cuenta colaboradora: el bot debería responder con preguntas. Recién ahí borrá el workflow viejo `.github/workflows/opencode.yml` del repo de LifeRP si ya no lo vas a usar (no chocan: aquel usa `/opencode`, este usa `/bot` y responde solo al abrir el issue).

## Checklist de producción (todo lo que debes hacer una vez)

Nada de esto pasa solo; si falta un ítem, el bot no recibe eventos o falla en silencio:

1. **HTTPS público** (GitHub exige `https://` en webhooks): Caddy/nginx/Cloudflare Tunnel hacia `127.0.0.1:8765`, puerto 443 abierto. Sin dominio propio: subdominio gratis tipo DuckDNS (`tunombre.duckdns.org`) apuntando a la IP del VPS — Caddy saca el certificado solo. El bot escucha solo en `127.0.0.1` — nunca expongas el 8765 directo.
2. **GitHub App**: nombre `liferp-bot` (si usas otro nombre, poné `GITHUB_APP_SLUG=<ese>` en `.env`, o el email de los commits `noreply` queda mal), permisos Issues/PR/Contents Read&write, eventos **Issues**, **Issue comment**, **Pull request review comment**. Instalada solo en este repo.
3. **Private key (`.pem`)**: se descarga una sola vez en la vida. Guardala en el VPS con `chmod 600`, nunca en git ni en chats. Si la perdés, hay que generar otra en la App.
4. **Tu amigo debe ser COLLABORATOR** (write) del repo. Si no, el bot ignora sus issues y comentarios en silencio total: sin error ni respuesta.
5. **Usuario dedicado `liferpbot`** en el VPS (el agente ejecuta comandos con permisos aceptados, `--auto`): nunca correr el servicio como root.
6. **Paquetes del VPS**: Python 3.11+ con `python3-venv`, `git`, `gh`, OpenCode accesible por el usuario del servicio (o `OPENCODE_BIN`), y salida a internet (api.github.com, git, API del modelo).
7. **`OPENCODE_API_KEY` válida para el modelo configurado** (`opencode-go/muse-ember-1.1` por defecto): una key de tipo equivocado hace fallar cada job. Cada triage/implementación consume tokens (cuesta plata/cuota) y una implementación puede tomar hasta 45 min (`JOB_TIMEOUT_SECONDS`), un job a la vez: si hay cola, los demás esperan.
8. **`.env` completo** con `chmod 600` (App ID, ruta al `.pem`, webhook secret, key). Sin esto, el servicio ni arranca.
9. **Verificar**: `curl localhost:8765/healthz` → `ok`; ping del webhook 200 en Recent Deliveries de la App; issue de prueba con cuenta colaboradora → el bot pregunta; logs con `journalctl -u liferp-bot -f`.
10. **Disco y respaldo**: el bot clona el repo en `github/repos/liferp` y deja un worktree por issue en `github/worktrees/` (no se borran solos: limpiar los viejos). Respaldá `state.db` junto con `.env`: ahí viven historial, cola y dedupe; si se pierde, se pierde todo eso.
11. **Borrar el workflow viejo** `.github/workflows/opencode.yml` del repo de LifeRP cuando el bot esté verificado en vivo; si no, quedan dos sistemas (`/opencode` y `/bot`) gastando tokens en paralelo.

## Desarrollo local

Para probar webhooks contra tu máquina local, exponé el puerto con un túnel (ngrok/Cloudflare Tunnel) y apuntá la URL de webhook de la App ahí. El bot nunca responde a sus propios comentarios ni a gente fuera del repo.

## Límites v1

- Un solo job a la vez (cola FIFO): sobra para 2 personas.
- Tras un reinicio, los jobs en cola se recuperan desde SQLite; el que estaba corriendo queda marcado `failed` y no se reintenta solo (se puede reentregar el webhook desde Recent Deliveries).
- No toca el servidor de juego ni corre el gamemode: el agente solo ejecuta los checks sin motor (`tools/test*.py`), igual que el workflow actual.
