"""Job runner: single worker, git worktrees, OpenCode subprocess, PR publish.

Sequential on purpose: one clone on the VPS, no git races, plenty for two
people. Every job is persisted in SQLite before it runs (including its
task/context artifacts and the agent's answer/blocked output), and queued
jobs survive a bot restart. The `.liferp-bot/` dir in the worktree is only
the agent's working copy — removed before committing, never part of a PR.
"""

import os
import shutil
import subprocess
import threading
import traceback
from datetime import datetime
from pathlib import Path
from queue import Queue

from .routing import (
    BRANCH_PREFIX,
    LABEL_ACLARANDO,
    LABEL_IMPLEMENTANDO,
    LABEL_LISTO,
    LABEL_PR_ABIERTO,
    should_post,
    with_footer,
)
from .task import RUN_PROMPT, TASK_DIR, build_artifacts, write_task


def log(*args) -> None:
    print(f"[{datetime.now().strftime('%H:%M:%S')}]", *args, flush=True)


class Runner:
    def __init__(self, cfg, app, store) -> None:
        self.cfg = cfg
        self.app = app
        self.store = store
        self.queue: Queue = Queue()
        for job in self.store.recover():  # queued jobs from before a restart
            log("requeued job", job["id"], job["kind"], "issue", job["issue"])
            self.queue.put(job)
        threading.Thread(target=self._loop, daemon=True, name="bot-worker").start()

    def enqueue(self, job: dict) -> None:
        job = dict(job, id=self.store.create_job(job["kind"], job["issue"]))
        self.queue.put(job)

    def set_labels(self, number: int, add=(), remove=()) -> None:
        """Best-effort label update: a label failure never fails the job."""
        try:
            for name in remove:
                self.app.remove_label(number, name)
            if add:
                self.app.add_labels(number, list(add))
        except Exception as e:
            log("label update failed", number, repr(e))

    def enqueue_task(self, job: dict) -> None:
        """Write artifacts to disk + SQLite, then run the agent on them."""
        artifacts = build_artifacts(
            job.pop("mode"),
            job["issue"],
            job.pop("issue_text"),
            pr_text=job.pop("pr_text", None),
            pr_number=job.pop("pr_number", None),
        )
        self.store.save_artifacts(job["id"], artifacts)
        write_task(job["cwd"], artifacts)

    # -- worker loop --------------------------------------------------------
    def _loop(self) -> None:
        while True:
            job = self.queue.get()
            self.store.start_job(job["id"])
            try:
                result = self.handle(job)
                self.store.finish_job(
                    job["id"],
                    result.get("status", "done"),
                    error=result.get("error"),
                    pr_url=result.get("pr_url"),
                    pr_number=result.get("pr_number"),
                )
            except Exception as e:  # never swallow: tell the issue, keep working
                log("job failed", job, repr(e))
                traceback.print_exc()
                self.store.finish_job(job["id"], "failed", error=str(e))
                self.set_labels(job["issue"], add=[LABEL_ACLARANDO], remove=[LABEL_IMPLEMENTANDO])
                try:
                    self.app.post_comment(
                        job["issue"],
                        f"No pude completar esto: {e}\n"
                        "Reintentá en unos minutos o avisá a un admin del repo.",
                    )
                except Exception:
                    log("could not post error comment either")
            finally:
                self.queue.task_done()

    def handle(self, job: dict) -> dict:
        number = job["issue"]
        if job["kind"] == "fixup":
            # job["issue"] is the PR number here; the branch (and the original
            # issue number encoded in it) come from the PR itself.
            return self.handle_fixup(job, number)
        branch = f"{BRANCH_PREFIX}{number}"
        existing_pr = self.app.find_open_pr(branch)
        if job["kind"] == "triage" and not existing_pr:
            return self.handle_triage(job, number)
        # First implementation, or a plain issue comment once a PR exists.
        return self.handle_implement(job, number, branch, existing_pr)

    def handle_fixup(self, job: dict, pr_number: int) -> dict:
        pr = self.app.api("GET", f"/repos/{self.cfg.repo}/pulls/{pr_number}")
        branch = (pr.get("head") or {}).get("ref", "")
        if not branch.startswith(BRANCH_PREFIX):
            log("fixup on non-bot PR, ignoring", pr_number)
            return {"status": "failed", "error": "fixup on non-bot PR"}
        try:
            issue_number = int(branch.rsplit("-", 1)[1])
        except (IndexError, ValueError):
            return {"status": "failed", "error": f"cannot parse issue from branch {branch}"}
        return self.handle_implement(job, issue_number, branch, pr)

    def save_agent_output(self, job: dict, cwd, name: str) -> str:
        text = self.read_task_artifact(cwd, name)
        if text:
            self.store.save_artifacts(job["id"], {name: text})
        return text

    # -- git ------------------------------------------------------------------
    def git(self, args, cwd, check: bool = True) -> subprocess.CompletedProcess:
        r = subprocess.run(
            ["git", *args], cwd=cwd, capture_output=True, text=True,
            encoding="utf-8", errors="replace", timeout=300,
        )
        if check and r.returncode != 0:
            raise RuntimeError(f"git {' '.join(args[:2])} failed: {r.stderr.strip()[:300]}")
        return r

    def authed_url(self) -> str:
        return f"https://x-access-token:{self.app.token()}@github.com/{self.cfg.repo}.git"

    def ensure_clone(self) -> None:
        clone = self.cfg.clone_dir
        if (clone / ".git").exists():
            self.git(
                ["fetch", self.authed_url(), "+refs/heads/*:refs/remotes/origin/*"],
                cwd=clone,
            )
            # Triage runs on this clone: always leave it fresh on main.
            self.git(["checkout", "main"], cwd=clone, check=False)
            self.git(["reset", "--hard", "origin/main"], cwd=clone, check=False)
            self.git(["clean", "-fd"], cwd=clone, check=False)
            return
        clone.parent.mkdir(parents=True, exist_ok=True)
        self.git(["clone", self.authed_url(), str(clone)], cwd=clone.parent)
        # Keep the installation token out of the stored remote URL.
        self.git(
            ["remote", "set-url", "origin", f"https://github.com/{self.cfg.repo}.git"],
            cwd=clone,
        )

    def prepare_worktree(self, number: int, branch: str, existing_pr):
        self.ensure_clone()
        path = self.cfg.work_dir / f"issue-{number}"
        path.parent.mkdir(parents=True, exist_ok=True)
        if (path / ".git").exists():
            self.git(
                ["fetch", self.authed_url(), "+refs/heads/*:refs/remotes/origin/*"],
                cwd=path,
            )
            self.git(["checkout", branch], cwd=path)
            target = f"origin/{branch}" if existing_pr else "origin/main"
            self.git(["reset", "--hard", target], cwd=path)
            return path
        if existing_pr:
            self.git(["worktree", "add", str(path), f"origin/{branch}"], cwd=self.cfg.clone_dir)
        else:
            self.git(
                ["worktree", "add", "-B", branch, str(path), "origin/main"],
                cwd=self.cfg.clone_dir,
            )
        return path

    # -- OpenCode ---------------------------------------------------------------
    def run_opencode(self, cwd) -> None:
        env = dict(os.environ)
        env["GH_TOKEN"] = self.app.token()
        env["GIT_TERMINAL_PROMPT"] = "0"
        binary = shutil.which(self.cfg.opencode_bin) or self.cfg.opencode_bin
        r = subprocess.run(
            [binary, "run", "--standalone", "--auto",
             "--model", self.cfg.model, RUN_PROMPT],
            cwd=cwd,
            env=env,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=self.cfg.job_timeout,
        )
        if r.returncode != 0:
            log("opencode stderr tail:", r.stderr[-500:])
            raise RuntimeError("OpenCode terminó con error (revisar el log del bot en el VPS)")

    @staticmethod
    def read_task_artifact(cwd, name: str) -> str:
        p = Path(cwd) / TASK_DIR / name
        return p.read_text(encoding="utf-8").strip() if p.exists() else ""

    @staticmethod
    def remove_task_dir(cwd) -> None:
        shutil.rmtree(Path(cwd) / TASK_DIR, ignore_errors=True)

    # -- flows ------------------------------------------------------------------
    def handle_triage(self, job: dict, number: int) -> dict:
        log("triage", number)
        self.ensure_clone()
        self.enqueue_task({
            **job, "mode": "triage", "cwd": self.cfg.clone_dir,
            "issue_text": self.app.get_issue_thread(number),
        })
        self.run_opencode(cwd=self.cfg.clone_dir)
        answer = self.save_agent_output(job, self.cfg.clone_dir, "answer.md")
        status = self.save_agent_output(job, self.cfg.clone_dir, "status.md").strip().lower()
        self.remove_task_dir(self.cfg.clone_dir)
        # Triage is read-only by instruction; undo anything stray on the bot clone.
        self.git(["checkout", "--", "."], cwd=self.cfg.clone_dir, check=False)
        self.git(["clean", "-fd"], cwd=self.cfg.clone_dir, check=False)
        if should_post(answer) and status != "no-reply":
            self.app.post_comment(number, with_footer(answer))
            if status == "listo":
                self.set_labels(number, add=[LABEL_LISTO], remove=[LABEL_ACLARANDO])
            else:
                self.set_labels(number, add=[LABEL_ACLARANDO], remove=[LABEL_LISTO])
        return {"status": "done"}

    def handle_implement(self, job: dict, number: int, branch: str, existing_pr) -> dict:
        log("fixup" if existing_pr else "implement", number)
        self.set_labels(number, add=[LABEL_IMPLEMENTANDO],
                        remove=[LABEL_ACLARANDO, LABEL_LISTO])
        worktree = self.prepare_worktree(number, branch, existing_pr)
        task_job = {**job, "mode": "implement", "cwd": worktree,
                    "issue_text": self.app.get_issue_thread(number)}
        if existing_pr:
            _, pr_text = self.app.get_pr_thread(existing_pr["number"])
            task_job.update(pr_text=pr_text, pr_number=existing_pr["number"])
        else:
            self.app.post_comment(
                number, "Recibido. Estoy trabajando en esto y te aviso acá con el PR."
            )
        self.enqueue_task(task_job)

        self.run_opencode(cwd=worktree)

        blocked = self.save_agent_output(job, worktree, "blocked.md")
        self.remove_task_dir(worktree)
        if blocked:
            self.app.post_comment(number, blocked)
            self.set_labels(number, add=[LABEL_ACLARANDO], remove=[LABEL_IMPLEMENTANDO])
            return {"status": "blocked"}
        if not self.git(["status", "--porcelain"], cwd=worktree).stdout.strip():
            self.app.post_comment(
                number,
                "No pude generar cambios para esto. ¿Podés dar más detalle en el hilo?",
            )
            self.set_labels(number, add=[LABEL_ACLARANDO], remove=[LABEL_IMPLEMENTANDO])
            return {"status": "failed", "error": "agent produced no changes"}

        email = f"{self.cfg.app_id}+{self.cfg.app_slug}[bot]@users.noreply.github.com"
        self.git(["config", "user.name", f"{self.cfg.app_slug}[bot]"], cwd=worktree)
        self.git(["config", "user.email", email], cwd=worktree)
        self.git(["add", "-A"], cwd=worktree)
        verb = "Update" if existing_pr else "Implement"
        self.git(["commit", "-m", f"{verb} #{number} (via LifeRP bot)"], cwd=worktree)
        self.git(["push", self.authed_url(), f"{branch}:{branch}"], cwd=worktree)

        if existing_pr:
            self.app.post_comment(
                number, f"Cambios actualizados en el PR: {existing_pr['html_url']}"
            )
            self.set_labels(number, add=[LABEL_PR_ABIERTO], remove=[LABEL_IMPLEMENTANDO])
            return {"status": "done", "pr_url": existing_pr["html_url"],
                    "pr_number": existing_pr["number"]}
        issue = self.app.api("GET", f"/repos/{self.cfg.repo}/issues/{number}")
        url, pr_number = self.app.create_pr(
            number, issue.get("title") or f"Issue #{number}", branch
        )
        self.app.post_comment(
            number, f"PR abierto: {url}\nRevisalo y mergealo cuando esté bien."
        )
        self.set_labels(number, add=[LABEL_PR_ABIERTO], remove=[LABEL_IMPLEMENTANDO])
        return {"status": "done", "pr_url": url, "pr_number": pr_number}
