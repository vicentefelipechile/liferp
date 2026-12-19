"""Configuration from the environment (plus an optional .env next to bot.py)."""

import os
import sys
from pathlib import Path

BOT_DIR = Path(__file__).resolve().parent.parent


def load_dotenv(path: Path) -> None:
    if not path.exists():
        return
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, _, value = line.partition("=")
        os.environ.setdefault(key.strip(), value.strip().strip('"').strip("'"))


class Config:
    def __init__(self) -> None:
        load_dotenv(BOT_DIR / ".env")
        self.app_id = os.environ.get("GITHUB_APP_ID", "")
        self.private_key_path = os.environ.get("GITHUB_APP_PRIVATE_KEY_PATH", "")
        self.webhook_secret = os.environ.get("GITHUB_WEBHOOK_SECRET", "")
        inst = os.environ.get("GITHUB_APP_INSTALLATION_ID", "")
        self.installation_id = int(inst) if inst.isdigit() else None
        self.app_slug = os.environ.get("GITHUB_APP_SLUG", "liferp-bot")
        self.repo = os.environ.get("GITHUB_REPO", "vicentefelipechile/liferp")
        self.host = os.environ.get("BOT_HOST", "127.0.0.1")
        self.port = int(os.environ.get("BOT_PORT", "8765"))
        self.model = os.environ.get("OPENCODE_MODEL", "opencode-go/muse-ember-1.1")
        self.opencode_bin = os.environ.get("OPENCODE_BIN", "opencode")
        self.job_timeout = int(os.environ.get("JOB_TIMEOUT_SECONDS", "2700"))
        self.state_db = Path(os.environ.get("BOT_STATE_DB", BOT_DIR / "state.db"))
        self.clone_dir = Path(os.environ.get("BOT_REPO_DIR", BOT_DIR / "repos" / "liferp"))
        self.work_dir = Path(os.environ.get("BOT_WORK_DIR", BOT_DIR / "worktrees"))

    def validate(self) -> None:
        missing = []
        if not self.app_id:
            missing.append("GITHUB_APP_ID")
        if not self.private_key_path or not Path(self.private_key_path).exists():
            missing.append("GITHUB_APP_PRIVATE_KEY_PATH (file must exist)")
        if not self.webhook_secret:
            missing.append("GITHUB_WEBHOOK_SECRET")
        if missing:
            sys.exit("Missing config: " + ", ".join(missing) + " (see .env.example)")
