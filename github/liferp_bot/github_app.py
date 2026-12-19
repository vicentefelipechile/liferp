"""GitHub App client: RS256 JWT -> cached installation token -> REST API."""

import base64
import json
import threading
import time
import urllib.error
import urllib.request
from datetime import datetime, timezone
from pathlib import Path
from urllib.parse import quote

from .routing import BOT_LABELS


def _b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def app_jwt(app_id: str, private_key_path: str) -> str:
    from cryptography.hazmat.primitives import hashes, serialization
    from cryptography.hazmat.primitives.asymmetric import padding

    now = int(time.time())
    header = _b64url(json.dumps({"alg": "RS256", "typ": "JWT"}).encode())
    payload = _b64url(json.dumps({"iat": now, "exp": now + 540, "iss": str(app_id)}).encode())
    signing = f"{header}.{payload}"
    key = serialization.load_pem_private_key(Path(private_key_path).read_bytes(), None)
    sig = key.sign(signing.encode(), padding.PKCS1v15(), hashes.SHA256())
    return f"{signing}.{_b64url(sig)}"


def _parse_github_time(text: str) -> float:
    dt = datetime.strptime(text, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc)
    return dt.timestamp()


def format_thread(main: dict, comments, reviews=None) -> str:
    """Render an issue/PR plus its comments as plain text for the prompt."""
    body = (main.get("body") or "").strip()[:6000]
    author = (main.get("user") or {}).get("login", "?")
    lines = [f"# {main.get('title', '')}", f"@{author}: {body}", "", "Hilo:"]
    for c in comments or []:
        who = (c.get("user") or {}).get("login", "?")
        lines.append(f"\n@{who}: {(c.get('body') or '').strip()[:4000]}")
    for c in reviews or []:
        who = (c.get("user") or {}).get("login", "?")
        lines.append(f"\n[review {c.get('path', '')}] @{who}: {(c.get('body') or '').strip()[:4000]}")
    return "\n".join(lines)[:60000]


class AppClient:
    def __init__(self, cfg) -> None:
        self.cfg = cfg
        self._token = None
        self._token_exp = 0.0
        self._lock = threading.Lock()
        self._labels_seen = set()

    # -- HTTP -------------------------------------------------------------
    def _request(self, method: str, path: str, body=None, token=None):
        data = json.dumps(body).encode() if body is not None else None
        req = urllib.request.Request(
            f"https://api.github.com{path}",
            data=data,
            method=method,
            headers={
                "Authorization": f"Bearer {token}",
                "Accept": "application/vnd.github+json",
                "X-GitHub-Api-Version": "2022-11-28",
                "Content-Type": "application/json",
            },
        )
        try:
            with urllib.request.urlopen(req, timeout=60) as resp:
                raw = resp.read().decode()
                return json.loads(raw) if raw else None
        except urllib.error.HTTPError as e:
            raise RuntimeError(f"GitHub {method} {path} -> {e.code}: {e.read().decode()[:300]}")

    # -- installation token -------------------------------------------------
    def _jwt(self) -> str:
        return app_jwt(self.cfg.app_id, self.cfg.private_key_path)

    def _find_installation(self, jwt: str) -> int:
        for inst in self._request("GET", "/app/installations?per_page=100", token=jwt):
            repos = self._request(
                "GET", f"/app/installations/{inst['id']}/repositories?per_page=100", token=jwt
            )
            if any(r["full_name"] == self.cfg.repo for r in repos.get("repositories", [])):
                return int(inst["id"])
        raise RuntimeError(f"App not installed on {self.cfg.repo}")

    def token(self) -> str:
        with self._lock:
            if self._token and self._token_exp > time.time() + 60:
                return self._token
            jwt = self._jwt()
            if not self.cfg.installation_id:
                self.cfg.installation_id = self._find_installation(jwt)
            res = self._request(
                "POST",
                f"/app/installations/{self.cfg.installation_id}/access_tokens",
                {},
                token=jwt,
            )
            self._token = res["token"]
            self._token_exp = _parse_github_time(res["expires_at"])
            return self._token

    # -- API used by the runner ----------------------------------------------
    def api(self, method: str, path: str, body=None):
        return self._request(method, path, body, token=self.token())

    def post_comment(self, number: int, body: str) -> None:
        self.api("POST", f"/repos/{self.cfg.repo}/issues/{number}/comments", {"body": body})

    # -- labels (Issues write permission covers them) -------------------------
    def ensure_label(self, name: str) -> None:
        if name in self._labels_seen:
            return
        color, description = BOT_LABELS[name]
        try:
            self.api("GET", f"/repos/{self.cfg.repo}/labels/{quote(name)}")
        except RuntimeError as e:
            if "404" not in str(e):
                raise
            self.api("POST", f"/repos/{self.cfg.repo}/labels",
                     {"name": name, "color": color, "description": description})
        self._labels_seen.add(name)

    def add_labels(self, number: int, names) -> None:
        names = list(names)
        if not names:
            return
        for name in names:
            self.ensure_label(name)
        self.api("POST", f"/repos/{self.cfg.repo}/issues/{number}/labels", {"labels": names})

    def remove_label(self, number: int, name: str) -> None:
        try:
            self.api("DELETE", f"/repos/{self.cfg.repo}/issues/{number}/labels/{quote(name)}")
        except RuntimeError as e:
            if "404" not in str(e):
                raise

    def get_issue_thread(self, number: int) -> str:
        issue = self.api("GET", f"/repos/{self.cfg.repo}/issues/{number}")
        comments = self.api(
            "GET", f"/repos/{self.cfg.repo}/issues/{number}/comments?per_page=100"
        )
        return format_thread(issue, comments)

    def get_pr_thread(self, number: int):
        pr = self.api("GET", f"/repos/{self.cfg.repo}/pulls/{number}")
        comments = self.api(
            "GET", f"/repos/{self.cfg.repo}/issues/{number}/comments?per_page=100"
        )
        reviews = self.api(
            "GET", f"/repos/{self.cfg.repo}/pulls/{number}/comments?per_page=100"
        )
        return pr, format_thread(pr, comments, reviews)

    def find_open_pr(self, branch: str):
        owner = self.cfg.repo.split("/")[0]
        prs = self.api("GET", f"/repos/{self.cfg.repo}/pulls?state=open&head={owner}:{branch}")
        return prs[0] if prs else None

    def create_pr(self, number: int, title: str, branch: str):
        """Create the PR. Returns (html_url, pr_number)."""
        pr = self.api(
            "POST",
            f"/repos/{self.cfg.repo}/pulls",
            {
                "title": title[:100],
                "head": branch,
                "base": "main",
                "body": f"Implementa #{number} vía el bot de LifeRP (OpenCode en VPS).\n\nCloses #{number}",
            },
        )
        return pr["html_url"], pr["number"]
