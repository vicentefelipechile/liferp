"""SQLite store: webhook deliveries, job history and per-job artifacts.

Everything the bot receives, generates and decides is persisted here:
deliveries (anti-redelivery), jobs (kind/issue/status/error/PR link, across
restarts) and artifacts (task.md, issue.md/pr.md snapshots, answer.md,
blocked.md written by the agent for that job).
"""

import sqlite3
import threading
import time

SCHEMA = """
CREATE TABLE IF NOT EXISTS deliveries(
  id TEXT PRIMARY KEY,
  seen_at INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS jobs(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  kind TEXT NOT NULL,
  issue_number INTEGER NOT NULL,
  pr_number INTEGER,
  branch TEXT,
  status TEXT NOT NULL,
  error TEXT,
  pr_url TEXT,
  created_at INTEGER NOT NULL,
  started_at INTEGER,
  finished_at INTEGER
);
CREATE TABLE IF NOT EXISTS artifacts(
  job_id INTEGER NOT NULL REFERENCES jobs(id),
  name TEXT NOT NULL,
  content TEXT NOT NULL,
  PRIMARY KEY(job_id, name)
);
"""


class Store:
    def __init__(self, path) -> None:
        self.db = sqlite3.connect(path, check_same_thread=False)
        self.lock = threading.Lock()
        with self.lock:
            self.db.executescript(SCHEMA)
            self.db.commit()

    def close(self) -> None:
        with self.lock:
            self.db.close()

    # -- deliveries ---------------------------------------------------------
    def seen_or_mark(self, delivery_id) -> bool:
        """True if this delivery was already handled (GitHub redelivery)."""
        if not delivery_id:
            return False
        with self.lock:
            cur = self.db.execute(
                "INSERT OR IGNORE INTO deliveries VALUES(?, ?)",
                (delivery_id, int(time.time())),
            )
            self.db.commit()
            return cur.rowcount == 0

    # -- jobs -----------------------------------------------------------------
    def create_job(self, kind: str, issue_number: int) -> int:
        with self.lock:
            cur = self.db.execute(
                "INSERT INTO jobs(kind, issue_number, branch, status, created_at)"
                " VALUES(?, ?, ?, 'queued', ?)",
                (kind, issue_number, f"bot/issue-{issue_number}", int(time.time())),
            )
            self.db.commit()
            return int(cur.lastrowid)

    def start_job(self, job_id: int) -> None:
        with self.lock:
            self.db.execute(
                "UPDATE jobs SET status='running', started_at=? WHERE id=?",
                (int(time.time()), job_id),
            )
            self.db.commit()

    def finish_job(self, job_id: int, status: str, error=None, pr_url=None, pr_number=None) -> None:
        with self.lock:
            self.db.execute(
                "UPDATE jobs SET status=?, error=?, pr_url=?, pr_number=?, finished_at=?"
                " WHERE id=?",
                (status, error, pr_url, pr_number, int(time.time()), job_id),
            )
            self.db.commit()

    def recover(self):
        """After a restart: requeue never-started jobs, fail interrupted ones.

        Returns queued jobs as dicts ready to enqueue with their existing id.
        """
        with self.lock:
            self.db.execute(
                "UPDATE jobs SET status='failed', error='interrupted by bot restart',"
                " finished_at=? WHERE status='running'",
                (int(time.time()),),
            )
            self.db.commit()
            rows = self.db.execute(
                "SELECT id, kind, issue_number FROM jobs WHERE status='queued' ORDER BY id"
            ).fetchall()
        return [{"id": r[0], "kind": r[1], "issue": r[2]} for r in rows]

    # -- artifacts ------------------------------------------------------------
    def save_artifacts(self, job_id: int, artifacts: dict) -> None:
        with self.lock:
            self.db.executemany(
                "INSERT OR REPLACE INTO artifacts(job_id, name, content) VALUES(?, ?, ?)",
                [(job_id, name, content) for name, content in artifacts.items()],
            )
            self.db.commit()

    def get_artifacts(self, job_id: int) -> dict:
        with self.lock:
            rows = self.db.execute(
                "SELECT name, content FROM artifacts WHERE job_id=?", (job_id,)
            ).fetchall()
        return dict(rows)
