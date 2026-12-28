# ==========================================================================================================
# LifeRP / tools/backup.py
# Consistent SQLite snapshots and guarded offline restoration of GMod's entire sv.db.
# ==========================================================================================================

# ==========================================================================================================
# Imports
# ==========================================================================================================

import argparse
import csv
import os
import shutil
import sqlite3
import subprocess
import tempfile
from contextlib import closing
from datetime import datetime, timezone
from pathlib import Path
from uuid import uuid4

# ==========================================================================================================
# Constants
# ==========================================================================================================

# shortcut: schema version mirrors the current Storage migration; update it when a new migration is added.
SCHEMA_VERSION = 7
TABLES = {
    "liferp_accounts", "liferp_audit", "liferp_characters", "liferp_config_drafts",
    "liferp_config_revisions", "liferp_containers", "liferp_credit_accounts", "liferp_credit_ledger",
    "liferp_credit_owned", "liferp_items", "liferp_job_bans", "liferp_ledger",
    "liferp_meta", "liferp_operations", "liferp_police", "liferp_properties",
    "liferp_requests", "liferp_schema", "liferp_wanted", "liferp_warrants",
    "liferp_weapon_tweaks", "liferp_weapon_usage_hourly",
}

# ==========================================================================================================
# Helpers
# ==========================================================================================================

def unique_name(prefix):
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    return f"{prefix}-{stamp}-{uuid4().hex[:8]}.db"


def staged_path(folder):
    with tempfile.NamedTemporaryFile(dir=folder, suffix=".db", delete=False) as temporary:
        return Path(temporary.name)


def publish(stage, destination):
    # A hard link reserves the destination without ever overwriting a recovery point.
    os.link(stage, destination)
    stage.unlink()


def ensure_offline(game_dir):
    if any((game_dir / f"sv.db{suffix}").exists()
           for suffix in ("-wal", "-shm", "-journal")):
        raise RuntimeError("Unrecovered sv.db journal/WAL files exist; do not restore.")
    if os.name == "nt":
        result = subprocess.run(
            ["tasklist", "/FI", "IMAGENAME eq srcds.exe", "/FO", "CSV", "/NH"],
            capture_output=True, text=True, check=True,
        )
        running = any(row and row[0].lower() == "srcds.exe"
                      for row in csv.reader(result.stdout.splitlines()))
    elif shutil.which("pgrep"):
        result = subprocess.run(["pgrep", "-f", "srcds"], capture_output=True, text=True)
        running = result.returncode == 0 and bool(result.stdout.strip())
    else:
        running = False
    if running:
        raise RuntimeError("Stop all srcds processes before restoring sv.db.")


# ==========================================================================================================
# Operations
# ==========================================================================================================

def verify(snapshot):
    snapshot = Path(snapshot).resolve(strict=True)
    with closing(sqlite3.connect(f"{snapshot.as_uri()}?mode=ro", uri=True)) as database:
        if database.execute("PRAGMA integrity_check").fetchone() != ("ok",):
            raise ValueError("SQLite integrity check failed.")
        tables = {name for (name,) in database.execute(
            "SELECT name FROM sqlite_master WHERE type='table'"
        )}
        if not TABLES.issubset(tables):
            raise ValueError("LifeRP tables are missing from the snapshot.")
        versions = [row[0] for row in database.execute(
            "SELECT version FROM liferp_schema ORDER BY version"
        )]
        if versions != list(range(1, SCHEMA_VERSION + 1)):
            raise ValueError("LifeRP schema is missing, nonsequential or newer than this tool.")
    return snapshot


def backup(game_dir):
    game_dir = Path(game_dir).resolve(strict=True)
    source = game_dir / "sv.db"
    if not source.is_file():
        raise FileNotFoundError(source)
    backups = game_dir / "data" / "liferp_backups"
    backups.mkdir(parents=True, exist_ok=True)
    stage = staged_path(backups)
    destination = backups / unique_name("liferp")
    try:
        with closing(sqlite3.connect(f"{source.as_uri()}?mode=ro", uri=True, timeout=30)) as current:
            with closing(sqlite3.connect(stage)) as snapshot:
                current.backup(snapshot)
        verify(stage)
        publish(stage, destination)
    finally:
        stage.unlink(missing_ok=True)
    return destination


def restore(game_dir, snapshot, confirmed=False):
    if not confirmed:
        raise ValueError("Pass --confirm-restore to replace the entire sv.db.")
    game_dir = Path(game_dir).resolve(strict=True)
    source = verify(snapshot)
    target = game_dir / "sv.db"
    if source == target:
        raise ValueError("The snapshot cannot be the destination database.")
    ensure_offline(game_dir)

    backups = game_dir / "data" / "liferp_backups"
    backups.mkdir(parents=True, exist_ok=True)
    if target.exists():
        safety = backups / unique_name("pre-restore")
        copy = staged_path(backups)
        try:
            shutil.copy2(target, copy)
            publish(copy, safety)
        finally:
            copy.unlink(missing_ok=True)

    stage = staged_path(game_dir)
    try:
        shutil.copy2(source, stage)
        verify(stage)
        os.replace(stage, target)
    finally:
        stage.unlink(missing_ok=True)
    return target


# ==========================================================================================================
# Entry point
# ==========================================================================================================

def main():
    parser = argparse.ArgumentParser(description="LifeRP SQLite backup and offline restore")
    commands = parser.add_subparsers(dest="command", required=True)
    backup_command = commands.add_parser("backup")
    backup_command.add_argument("--game-dir", required=True, type=Path)
    verify_command = commands.add_parser("verify")
    verify_command.add_argument("--file", required=True, type=Path)
    restore_command = commands.add_parser("restore")
    restore_command.add_argument("--game-dir", required=True, type=Path)
    restore_command.add_argument("--file", required=True, type=Path)
    restore_command.add_argument("--confirm-restore", action="store_true")
    args = parser.parse_args()
    try:
        if args.command == "backup":
            result = backup(args.game_dir)
        elif args.command == "verify":
            result = verify(args.file)
        else:
            result = restore(args.game_dir, args.file, args.confirm_restore)
    except (OSError, sqlite3.Error, RuntimeError, ValueError) as error:
        parser.exit(1, f"LifeRP {args.command} failed: {error}\n")
    print(result)


if __name__ == "__main__":
    main()
