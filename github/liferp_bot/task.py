"""Per-job task briefs written to disk inside the worktree.

Nothing is stuffed into the opencode prompt: the runner writes
`.liferp-bot/{task.md, issue.md, pr.md}` into the job's worktree and invokes
OpenCode with a two-line pointer. The agent then works natively in that
worktree — reads AGENTS.md and the code, edits files, runs commands/tests.
`.liferp-bot/` is deleted by the runner before committing, never lands in a PR.
"""

from pathlib import Path

TASK_DIR = ".liferp-bot"
RUN_PROMPT = (
    "Lee .liferp-bot/task.md y ejecútalo completo usando tus herramientas "
    "(leer archivos, editar, ejecutar comandos). Ese archivo es tu única tarea."
)

TASK_TRIAGE = """# Tarea del bot — triage (solo preguntas)

Eres el bot de desarrollo de LifeRP. Ejecuta esta tarea con tus herramientas, sin preguntar nada por chat.

1. Lee `AGENTS.md` completo (el contrato de código) y explora el código relevante
   para saber qué comportamiento falta definir. Nunca preguntes nada técnico
   (nada de categorías, hooks, schemas ni archivos): escribe para un jugador.
2. Lee el snapshot del issue en `.liferp-bot/issue.md`. Si necesitas el hilo en
   vivo y actualizado, ejecuta `gh issue view __ISSUE__ --comments`
   (tu entorno ya trae `GH_TOKEN`).
3. PROHIBIDO usar Web Search o Web Fetch. No modifiques ningún archivo del repo.
4. Escribe tu respuesta en `.liferp-bot/answer.md` con EXACTAMENTE uno de estos casos:
   - Todavía falta algo de gameplay: primera línea `Entendí: <una línea con lo
     pedido, en lenguaje simple>`, luego máximo 5 preguntas cortas y simples sobre el
     comportamiento en el juego (qué pasa si muere, si se puede en varios sitios,
     mínimos, valores configurables, alcance del primer cambio). Si hay opción por
     defecto razonable, agrégala entre paréntesis. Máximo 150 palabras, sin secciones extra.
   - Ya está claro: una sola línea diciendo que ya está claro y que puede escribir
     `/bot implementa`.
   - El último comentario no necesita respuesta (ej. solo «ok» o «gracias» y ya
     estaba claro): escribe solo la palabra `no-reply`.
   Además escribe `.liferp-bot/status.md` con una sola palabra según el caso:
   `aclarando` (caso 1), `listo` (caso 2) o `no-reply` (caso 3). El bot usa ese
   archivo para poner el label del issue y decidir si responde.
"""

TASK_IMPLEMENT = """# Tarea del bot — implementación

Eres el bot de desarrollo de LifeRP. Ejecuta esta tarea con tus herramientas:
explora el repo, edita archivos y ejecuta los checks vos mismo.

1. Lee `AGENTS.md` entero (síguelo tal cual) y el snapshot del issue en
   `.liferp-bot/issue.md`__PR_SNAPSHOT__. Para el hilo en vivo y actualizado,
   ejecuta `gh issue view __ISSUE__ --comments` (tu entorno ya trae `GH_TOKEN`).
__MODE_NOTE__
3. Haz el cambio más pequeño posible en una sola categoría, editando los archivos
   directamente en este worktree.
   Si el cambio toca interfaz, aplica AGENTS.md §6.1, §6.1.16 y §9.1.
   Un endpoint, un botón en código o los tests en verde no cierran un cambio de interfaz.
   Si no hay cliente del juego, no declares la interfaz verificada.
4. Antes de terminar ejecuta, sin motor de juego: `pip install lupa` si falta, luego
   `python3 tools/test.py`, `python3 tools/test_storage.py` y
   `python3 tools/test_backup.py`. Si alguno falla, arréglalo antes de terminar.
5. NO hagas commits, pushes ni abras PRs: el bot publica los cambios del worktree.
6. PROHIBIDO usar Web Search o Web Fetch.
7. Si al releer el hilo falta una respuesta necesaria, no cambies nada y escribe
   el problema en lenguaje simple en `.liferp-bot/blocked.md` (sin tecnicismos).
"""

FRESH_NOTE = """2. Es la primera implementación: el comentario `/bot implementa` de un
   colaborador es el visto bueno y las preguntas de triage ya fueron respondidas.
"""

FIXUP_NOTE = """2. Ya hay un PR abierto con cambios previos y estás sobre esa rama: aplica SOLO
   el cambio pedido en el último comentario, sin rehacer el trabajo anterior.
   El contexto del PR está en `.liferp-bot/pr.md`; en vivo:
   `gh pr view __PR__ --comments`.
"""


def build_artifacts(mode: str, issue_number: int, issue_text: str, pr_text=None, pr_number=None) -> dict:
    """Build the per-job files as {name: content} (persisted in SQLite too)."""
    artifacts = {"issue.md": issue_text}
    if pr_text is not None:
        artifacts["pr.md"] = pr_text
    if mode == "triage":
        artifacts["task.md"] = TASK_TRIAGE.replace("__ISSUE__", str(issue_number))
    else:
        text = TASK_IMPLEMENT.replace("__ISSUE__", str(issue_number))
        text = text.replace("__PR_SNAPSHOT__", " y el del PR en `.liferp-bot/pr.md`" if pr_text else "")
        note = FIXUP_NOTE.replace("__PR__", str(pr_number or "")) if pr_text else FRESH_NOTE
        artifacts["task.md"] = text.replace("__MODE_NOTE__\n", note)
    return artifacts


def write_task(base_dir, artifacts: dict) -> Path:
    """Write the artifacts as .liferp-bot/* under base_dir. Returns the dir."""
    task_dir = Path(base_dir) / TASK_DIR
    task_dir.mkdir(parents=True, exist_ok=True)
    for name, content in artifacts.items():
        (task_dir / name).write_text(content, encoding="utf-8")
    return task_dir
