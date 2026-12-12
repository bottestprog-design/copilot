from __future__ import annotations

import re
import sqlite3
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
source = (ROOT / "lib/data/app_database.dart").read_text(encoding="utf-8")
# Mirror the production sequence: create tables, apply additive legacy columns,
# and only then create indexes that rely on those columns.
table_statements = re.findall(r"'''(.*?)'''", source, flags=re.S)
index_statements = re.findall(
    r"^\s*'(CREATE INDEX IF NOT EXISTS [^']+)'[,]?\s*$", source, flags=re.M | re.I
)
if not table_statements or not index_statements:
    print("Required SQLite table/index statements were not found in app_database.dart")
    sys.exit(1)


def ensure_legacy_columns(conn: sqlite3.Connection) -> None:
    for table, column, definition in (
        ("workout_plans", "description", "TEXT NOT NULL DEFAULT ''"),
        ("workout_plans", "status", "TEXT NOT NULL DEFAULT 'draft'"),
        ("workout_plans", "is_active", "INTEGER NOT NULL DEFAULT 0"),
        ("workout_plans", "sort_order", "INTEGER NOT NULL DEFAULT 0"),
        ("workout_plans", "created_at", "TEXT NOT NULL DEFAULT ''"),
        ("workout_plans", "updated_at", "TEXT NOT NULL DEFAULT ''"),
        ("workout_days", "notes", "TEXT NOT NULL DEFAULT ''"),
        ("workout_days", "day_order", "INTEGER NOT NULL DEFAULT 0"),
        ("workout_days", "created_at", "TEXT NOT NULL DEFAULT ''"),
        ("plan_exercises", "exercise_name_snapshot", "TEXT NOT NULL DEFAULT ''"),
        ("plan_exercises", "exercise_name_en_snapshot", "TEXT NOT NULL DEFAULT ''"),
        ("plan_exercises", "equipment_snapshot", "TEXT NOT NULL DEFAULT ''"),
        ("plan_exercises", "notes", "TEXT NOT NULL DEFAULT ''"),
        ("plan_exercises", "sort_order", "INTEGER NOT NULL DEFAULT 0"),
        ("plan_exercises", "created_at", "TEXT NOT NULL DEFAULT ''"),
        ("planned_sets", "set_order", "INTEGER NOT NULL DEFAULT 0"),
        ("planned_sets", "target_reps", "TEXT"),
        ("planned_sets", "target_weight_kg", "REAL"),
        ("planned_sets", "target_seconds", "INTEGER"),
        ("planned_sets", "rest_seconds", "INTEGER NOT NULL DEFAULT 60"),
        ("planned_sets", "notes", "TEXT NOT NULL DEFAULT ''"),
        ("workout_sessions", "plan_title_snapshot", "TEXT NOT NULL DEFAULT ''"),
        ("workout_sessions", "day_title_snapshot", "TEXT NOT NULL DEFAULT ''"),
        ("workout_sessions", "status", "TEXT NOT NULL DEFAULT 'in_progress'"),
        ("workout_sessions", "started_at", "TEXT NOT NULL DEFAULT ''"),
        ("workout_sessions", "completed_at", "TEXT"),
        ("workout_sessions", "notes", "TEXT NOT NULL DEFAULT ''"),
        ("workout_sessions", "rest_remaining_seconds", "INTEGER NOT NULL DEFAULT 0"),
        ("workout_sessions", "rest_deadline_at", "TEXT"),
        ("workout_sessions", "rest_is_running", "INTEGER NOT NULL DEFAULT 0"),
        ("session_exercises", "exercise_name_snapshot", "TEXT NOT NULL DEFAULT ''"),
        ("session_exercises", "exercise_name_en_snapshot", "TEXT NOT NULL DEFAULT ''"),
        ("session_exercises", "sort_order", "INTEGER NOT NULL DEFAULT 0"),
        ("session_exercises", "notes", "TEXT NOT NULL DEFAULT ''"),
        ("session_sets", "target_reps_snapshot", "TEXT"),
        ("session_sets", "target_weight_snapshot", "REAL"),
        ("session_sets", "target_seconds_snapshot", "INTEGER"),
        ("session_sets", "rest_seconds_snapshot", "INTEGER NOT NULL DEFAULT 60"),
        ("session_sets", "actual_reps", "INTEGER"),
        ("session_sets", "actual_weight_kg", "REAL"),
        ("session_sets", "actual_seconds", "INTEGER"),
        ("session_sets", "completed", "INTEGER NOT NULL DEFAULT 0"),
        ("session_sets", "recorded_at", "TEXT"),
        ("session_sets", "notes", "TEXT NOT NULL DEFAULT ''"),
        ("exercises", "review_status", "TEXT NOT NULL DEFAULT 'candidate'"),
        ("exercises", "name_ar", "TEXT NOT NULL DEFAULT ''"),
        ("body_measurements", "measured_at", "TEXT NOT NULL DEFAULT ''"),
    ):
        columns = {row[1] for row in conn.execute(f"PRAGMA table_info({table})")}
        if column not in columns:
            conn.execute(f"ALTER TABLE {table} ADD COLUMN {column} {definition}")


def apply_schema(conn: sqlite3.Connection) -> None:
    for statement in table_statements:
        conn.execute(statement)
    ensure_legacy_columns(conn)
    for statement in index_statements:
        conn.execute(statement)


def run_fresh_schema() -> None:
    conn = sqlite3.connect(":memory:")
    conn.execute("PRAGMA foreign_keys = ON")
    try:
        apply_schema(conn)
        conn.commit()
        integrity = conn.execute("PRAGMA integrity_check").fetchone()[0]
        if integrity != "ok":
            raise RuntimeError(f"integrity_check returned {integrity}")

        conn.execute("INSERT INTO workout_plans(id,title,created_at,updated_at) VALUES(?,?,?,?)", ("p1", "خطة اختبار", "2026-12-12", "2026-12-12"))
        conn.execute("INSERT INTO workout_days(id,plan_id,title,created_at) VALUES(?,?,?,?)", ("d1", "p1", "اليوم الأول", "2026-12-12"))
        conn.execute("INSERT INTO plan_exercises(id,day_id,exercise_name_snapshot,created_at) VALUES(?,?,?,?)", ("e1", "d1", "حركة اختبار", "2026-12-12"))
        conn.execute("INSERT INTO planned_sets(id,plan_exercise_id,set_order,target_reps) VALUES(?,?,?,?)", ("s1", "e1", 1, "8–10"))
        conn.execute("INSERT INTO workout_sessions(id,plan_id,day_id,plan_title_snapshot,day_title_snapshot,started_at) VALUES(?,?,?,?,?,?)", ("w1", "p1", "d1", "خطة اختبار", "اليوم الأول", "2026-12-12"))
        conn.execute("INSERT INTO session_exercises(id,session_id,exercise_name_snapshot) VALUES(?,?,?)", ("se1", "w1", "حركة اختبار"))
        conn.execute("UPDATE workout_sessions SET rest_remaining_seconds=73, rest_deadline_at='2026-12-12T12:00:00+04:00', rest_is_running=1 WHERE id='w1'")
        conn.execute("INSERT INTO session_sets(id,session_exercise_id,set_order,target_reps_snapshot) VALUES(?,?,?,?)", ("ss1", "se1", 1, "8–10"))
        conn.execute("DELETE FROM workout_plans WHERE id='p1'")
        session = conn.execute("SELECT plan_id, plan_title_snapshot, rest_remaining_seconds, rest_is_running FROM workout_sessions WHERE id='w1'").fetchone()
        if session != (None, "خطة اختبار", 73, 1):
            raise RuntimeError(f"Session snapshot did not survive plan deletion: {session!r}")
        if conn.execute("SELECT COUNT(*) FROM session_sets WHERE id='ss1'").fetchone()[0] != 1:
            raise RuntimeError("Session set was lost after deleting the plan")
        if conn.execute("PRAGMA foreign_key_check").fetchall():
            raise RuntimeError("Foreign key check failed")
    finally:
        conn.close()


def run_additive_migration_smoke() -> None:
    conn = sqlite3.connect(":memory:")
    conn.execute("PRAGMA foreign_keys = ON")
    try:
        # Existing partial tables deliberately omit columns used by current indexes.
        conn.execute("CREATE TABLE workout_plans(id TEXT PRIMARY KEY, title TEXT NOT NULL, created_at TEXT NOT NULL, updated_at TEXT NOT NULL)")
        conn.execute("INSERT INTO workout_plans VALUES('legacy-plan','جدول قديم','2026-12-01','2026-12-01')")
        conn.execute("CREATE TABLE workout_days(id TEXT PRIMARY KEY, plan_id TEXT, title TEXT, created_at TEXT)")
        conn.execute("CREATE TABLE plan_exercises(id TEXT PRIMARY KEY, day_id TEXT, exercise_name_snapshot TEXT)")
        conn.execute("CREATE TABLE planned_sets(id TEXT PRIMARY KEY, plan_exercise_id TEXT)")
        conn.execute("CREATE TABLE workout_sessions(id TEXT PRIMARY KEY, started_at TEXT)")
        conn.execute("CREATE TABLE exercises(id TEXT PRIMARY KEY, name_ar TEXT)")
        conn.execute("CREATE TABLE body_measurements(id TEXT PRIMARY KEY)")
        conn.execute("CREATE TABLE session_exercises(id TEXT PRIMARY KEY, session_id TEXT NOT NULL)")
        conn.execute("CREATE TABLE session_sets(id TEXT PRIMARY KEY, session_exercise_id TEXT NOT NULL, set_order INTEGER NOT NULL)")
        conn.execute("INSERT INTO session_sets VALUES('legacy-set','legacy-session-exercise',1)")

        apply_schema(conn)

        old_plan = conn.execute("SELECT id, title, description, is_active FROM workout_plans WHERE id='legacy-plan'").fetchone()
        old_set = conn.execute("SELECT id, set_order, rest_seconds_snapshot, target_seconds_snapshot, completed FROM session_sets WHERE id='legacy-set'").fetchone()
        if old_plan != ("legacy-plan", "جدول قديم", "", 0):
            raise RuntimeError(f"Existing plan record changed during additive migration: {old_plan!r}")
        if old_set != ("legacy-set", 1, 60, None, 0):
            raise RuntimeError(f"Existing session-set record changed during additive migration: {old_set!r}")
        if conn.execute("PRAGMA integrity_check").fetchone()[0] != "ok":
            raise RuntimeError("Integrity check failed after additive migration")
        if conn.execute("SELECT COUNT(*) FROM sqlite_master WHERE type='index' AND name='idx_workout_days_plan_order'").fetchone()[0] != 1:
            raise RuntimeError("Index creation did not follow successful additive column repair")
        session_columns = {row[1] for row in conn.execute("PRAGMA table_info(workout_sessions)")}
        if not {"plan_title_snapshot", "day_title_snapshot", "status", "started_at", "completed_at", "notes", "rest_remaining_seconds", "rest_deadline_at", "rest_is_running"}.issubset(session_columns):
            raise RuntimeError("Legacy workout_sessions table is missing columns required by the app")
    finally:
        conn.close()


try:
    run_fresh_schema()
    run_additive_migration_smoke()
except Exception as exc:
    print(f"SCHEMA SMOKE TEST: FAIL - {exc}")
    sys.exit(1)

print(f"SQLite schema statements executed: {len(table_statements) + len(index_statements)}")
print("Additive legacy columns checked before dependent indexes: 47")
print("SQLite integrity_check: ok")
print("Session snapshot after plan deletion: preserved")
print("Additive legacy migration: existing rows preserved")
print("Foreign key check: ok")
print("SCHEMA SMOKE TEST: PASS")
