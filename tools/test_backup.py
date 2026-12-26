# ==========================================================================================================
# LifeRP / tools/test_backup.py
# Check snapshots, integrity/schema guards and offline restore using disposable SQLite files.
# ==========================================================================================================

# ==========================================================================================================
# Imports
# ==========================================================================================================

import re
import sqlite3
import tempfile
from contextlib import closing
from pathlib import Path

import backup

# ==========================================================================================================
# Checks
# ==========================================================================================================

storage = Path(__file__).resolve().parent.parent / "gamemodes/liferp/gamemode/server/storage.lua"
versions = [int(version) for version in re.findall(
    r"migrations\[(\d+)\] = function", storage.read_text(encoding="utf-8")
)]
assert versions == list(range(1, backup.SCHEMA_VERSION + 1))

with tempfile.TemporaryDirectory() as directory:
    game = Path(directory)
    database = game / "sv.db"
    with closing(sqlite3.connect(database)) as connection:
        connection.execute("PRAGMA journal_mode=WAL")
        for name in backup.TABLES:
            if name != "liferp_schema":
                connection.execute(f"CREATE TABLE {name} (value TEXT)")
        connection.execute("CREATE TABLE liferp_schema (version INTEGER)")
        connection.executemany("INSERT INTO liferp_schema VALUES (?)", [(1,), (2,)])
        connection.execute("INSERT INTO liferp_characters VALUES ('original')")
        connection.commit()

        snapshot = backup.backup(game)
        assert backup.verify(snapshot) == snapshot
        with closing(sqlite3.connect(snapshot)) as snapshot_connection:
            assert snapshot_connection.execute(
                "SELECT value FROM liferp_characters"
            ).fetchone() == ("original",)
        connection.execute("INSERT INTO liferp_characters VALUES ('after snapshot')")
        connection.commit()

    database.write_bytes(b"corrupt previous database")
    try:
        backup.restore(game, snapshot)
        raise AssertionError("Restore without confirmation was accepted.")
    except ValueError:
        pass

    journal = game / "sv.db-wal"
    journal.write_bytes(b"unfinished")
    try:
        backup.restore(game, snapshot, confirmed=True)
        raise AssertionError("Restore with a leftover journal was accepted.")
    except RuntimeError:
        pass
    journal.unlink()
    assert database.read_bytes() == b"corrupt previous database"

    assert backup.restore(game, snapshot, confirmed=True).samefile(database)
    assert backup.verify(database).samefile(database)
    with closing(sqlite3.connect(database)) as restored:
        assert restored.execute(
            "SELECT count(*) FROM liferp_characters"
        ).fetchone() == (1,)
    safety = list((game / "data" / "liferp_backups").glob("pre-restore-*.db"))
    assert len(safety) == 1
    assert safety[0].read_bytes() == b"corrupt previous database"

    with closing(sqlite3.connect(database)) as connection:
        connection.execute("INSERT INTO liferp_schema VALUES (3)")
        connection.commit()
    try:
        backup.verify(database)
        raise AssertionError("Future schema was accepted.")
    except ValueError:
        pass

print("SQLite snapshot, restore and safety checks passed.")
