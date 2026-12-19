"""Pure webhook routing: payload in, job out. No I/O, no side effects."""

import hashlib
import hmac
import re

TRUSTED_ASSOC = {"OWNER", "MEMBER", "COLLABORATOR"}
IMPLEMENTA_RE = re.compile(r"/bot\s+implementa", re.I)
BRANCH_PREFIX = "bot/issue-"
FOOTER = (
    "\n---\n"
    "Comandos:\n"
    "- Comenta en este issue para seguir aclarando\n"
    "- Cuando esté listo: `/bot implementa`\n"
)
NO_REPLY = "no-reply"

# Labels the bot maintains on each issue (created on the fly if missing).
LABEL_ACLARANDO = "bot:aclarando"
LABEL_LISTO = "bot:listo"
LABEL_IMPLEMENTANDO = "bot:implementando"
LABEL_PR_ABIERTO = "bot:pr-abierto"
BOT_LABELS = {
    LABEL_ACLARANDO: ("FBCA04", "El bot espera respuestas en este issue"),
    LABEL_LISTO: ("0E8A16", "Listo para implementar con /bot implementa"),
    LABEL_IMPLEMENTANDO: ("1D76DB", "El bot esta trabajando en este issue"),
    LABEL_PR_ABIERTO: ("5319E7", "Hay un PR del bot esperando revision"),
}


def is_bot_sender(payload: dict) -> bool:
    sender = payload.get("sender") or {}
    return sender.get("type") == "Bot" or str(sender.get("login", "")).endswith("[bot]")


def decide(event: str, payload: dict, repo: str):
    """Return a job dict (kind/issue) or None when the event needs no work.

    Permission gate: only OWNER/MEMBER/COLLABORATOR associations act.
    """
    if is_bot_sender(payload):
        return None

    if event == "issues" and payload.get("action") == "opened":
        issue = payload.get("issue") or {}
        if issue.get("author_association") in TRUSTED_ASSOC:
            return {"kind": "triage", "issue": issue["number"]}
        return None

    if event == "issue_comment" and payload.get("action") == "created":
        comment = payload.get("comment") or {}
        issue = payload.get("issue") or {}
        if comment.get("author_association") not in TRUSTED_ASSOC:
            return None
        if issue.get("pull_request"):
            return {"kind": "fixup", "issue": issue["number"]}
        if IMPLEMENTA_RE.search(comment.get("body") or ""):
            return {"kind": "implement", "issue": issue["number"]}
        return {"kind": "triage", "issue": issue["number"]}

    if event == "pull_request_review_comment" and payload.get("action") == "created":
        comment = payload.get("comment") or {}
        pr = payload.get("pull_request") or {}
        if comment.get("author_association") not in TRUSTED_ASSOC:
            return None
        head = pr.get("head") or {}
        if (head.get("repo") or {}).get("full_name") != repo:
            return None
        if not str(head.get("ref", "")).startswith(BRANCH_PREFIX):
            return None
        return {"kind": "fixup", "issue": pr["number"]}

    return None


def verify_signature(secret: str, body: bytes, header) -> bool:
    if not header or not header.startswith("sha256="):
        return False
    expected = "sha256=" + hmac.new(secret.encode(), body, hashlib.sha256).hexdigest()
    return hmac.compare_digest(expected, header)


def with_footer(text: str) -> str:
    if "Cuando esté listo" in text:
        return text
    return text.rstrip() + "\n" + FOOTER


def should_post(text: str) -> bool:
    text = (text or "").strip()
    return bool(text) and text.lower() != NO_REPLY
