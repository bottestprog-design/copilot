import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Local SQLite database. Schema upgrades are additive: existing user rows are
/// never cleared as part of an app update.
class AppDatabase {
  AppDatabase._(this.db, this.path);

  final Database db;
  final String path;
  static AppDatabase? _instance;

  static Future<void> prepareSmokeTestCopy(String smokeSupportPath) async {
    final sourceSupport = await getApplicationSupportDirectory();
    final sourceDirectory = Directory(
      p.join(sourceSupport.path, 'RafiqStrength', 'databases'),
    );
    final targetDirectory = Directory(
      p.join(smokeSupportPath, 'RafiqStrength', 'databases'),
    );
    await targetDirectory.create(recursive: true);

    final sourceDatabase = File(p.join(sourceDirectory.path, 'rafiq_strength.sqlite3'));
    if (!await sourceDatabase.exists()) return;

    // The installer only runs this while the application is closed. Copy the
    // database and its WAL sidecars so the migration test sees a consistent copy.
    for (final suffix in ['', '-wal', '-shm']) {
      final source = File('${sourceDatabase.path}$suffix');
      if (await source.exists()) {
        await source.copy(p.join(targetDirectory.path, 'rafiq_strength.sqlite3$suffix'));
      }
    }
  }

  static Future<AppDatabase> open({String? supportDirectoryOverride}) async {
    if (_instance != null) return _instance!;

    sqfliteFfiInit();
    final supportPath = supportDirectoryOverride ?? (await getApplicationSupportDirectory()).path;
    final directory = Directory(p.join(supportPath, 'RafiqStrength', 'databases'));
    await directory.create(recursive: true);
    final dbPath = p.join(directory.path, 'rafiq_strength.sqlite3');

    // Before changing an existing database schema, checkpoint and create a
    // verified copy. If this preflight fails, startup stops without migration.
    await _backupBeforeUpgrade(dbPath, supportPath);

    final database = await databaseFactoryFfi.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 6,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
          await db.execute('PRAGMA busy_timeout = 5000');
        },
        onCreate: (db, version) async => _createSchema(db),
        onUpgrade: (db, oldVersion, newVersion) async {
          // Keep all upgrades additive so previously recorded sessions survive.
          // _createSchema ensures required legacy columns before creating indexes.
          await _createSchema(db);
        },
        onOpen: (db) async {
          await db.execute('PRAGMA journal_mode = WAL');
          await db.execute('PRAGMA synchronous = NORMAL');
        },
      ),
    );

    _instance = AppDatabase._(database, dbPath);
    return _instance!;
  }

  static Future<void> _backupBeforeUpgrade(String dbPath, String supportPath) async {
    final source = File(dbPath);
    if (!await source.exists()) return;

    Database? prior;
    try {
      prior = await databaseFactoryFfi.openDatabase(dbPath);
      final versionRows = await prior.rawQuery('PRAGMA user_version');
      final currentVersion = (versionRows.first.values.first as num).toInt();
      if (currentVersion > 6) {
        throw StateError(
          'قاعدة البيانات أحدث من هذا الإصدار (schema $currentVersion). لم يتم تعديلها.',
        );
      }

      // Check the database even when the schema is already current. A damaged
      // local file must stop startup before any application writes occur.
      final integrityRows = await prior.rawQuery('PRAGMA integrity_check');
      final isHealthy = integrityRows.isNotEmpty &&
          integrityRows.every((row) => row.values.first.toString() == 'ok');
      if (!isHealthy) {
        throw StateError(
          'فشل فحص سلامة قاعدة البيانات؛ أوقفنا التشغيل/الترقية لحماية البيانات.',
        );
      }
      if (currentVersion == 6) return;

      final checkpointRows = await prior.rawQuery('PRAGMA wal_checkpoint(FULL)');
      if (checkpointRows.isEmpty) {
        throw StateError('تعذر التحقق من تفريغ سجل WAL؛ لم تبدأ الترقية.');
      }
      final busy = (checkpointRows.first['busy'] as num?)?.toInt() ?? 1;
      final logFrames = (checkpointRows.first['log'] as num?)?.toInt() ?? -1;
      final checkpointedFrames = (checkpointRows.first['checkpointed'] as num?)?.toInt() ?? -1;
      if (busy != 0 || (logFrames >= 0 && checkpointedFrames >= 0 && logFrames != checkpointedFrames)) {
        throw StateError(
          'قاعدة البيانات مستخدمة أو أن سجل WAL لم يفرغ بالكامل. أغلق النسخة الأخرى ثم أعد المحاولة.',
        );
      }
      await prior.close();
      prior = null;

      final backupDirectory = Directory(
        p.join(supportPath, 'RafiqStrength', 'pre_upgrade_backups'),
      );
      await backupDirectory.create(recursive: true);
      final stamp = DateTime.now().toIso8601String().replaceAll(':', '-').replaceAll('.', '-');
      final fileName = 'before_schema_upgrade_$stamp.sqlite3';
      final finalPath = p.join(backupDirectory.path, fileName);
      final stagingPath = '$finalPath.tmp';
      final stagingFile = File(stagingPath);

      try {
        await source.copy(stagingPath);
        final digest = await sha256.bind(stagingFile.openRead()).first;

        Database? verification;
        try {
          verification = await databaseFactoryFfi.openDatabase(
            stagingPath,
            options: OpenDatabaseOptions(readOnly: true),
          );
          final copiedIntegrity = await verification.rawQuery('PRAGMA integrity_check');
          final copiedHealthy = copiedIntegrity.isNotEmpty &&
              copiedIntegrity.every((row) => row.values.first.toString() == 'ok');
          if (!copiedHealthy) {
            throw StateError('النسخة الاحتياطية المؤقتة لم تجتز فحص SQLite.');
          }
        } finally {
          await verification?.close();
        }

        await stagingFile.rename(finalPath);
        await File('$finalPath.sha256').writeAsString(
          '${digest.toString()}  $fileName${Platform.lineTerminator}',
          flush: true,
        );
      } catch (_) {
        if (await stagingFile.exists()) await stagingFile.delete();
        rethrow;
      }
    } finally {
      await prior?.close();
    }
  }

  static Future<void> _ensureColumn(
    DatabaseExecutor db,
    String table,
    String column,
    String definition,
  ) async {
    final rows = await db.rawQuery('PRAGMA table_info($table)');
    final exists = rows.any((row) => row['name'] == column);
    if (!exists) {
      await db.execute('ALTER TABLE $table ADD COLUMN $column $definition');
    }
  }

  static Future<void> _createSchema(DatabaseExecutor db) async {
    final statements = <String>[
      '''CREATE TABLE IF NOT EXISTS user_profile (
        id TEXT PRIMARY KEY, display_name TEXT, created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )''',
      '''CREATE TABLE IF NOT EXISTS regions (
        id TEXT PRIMARY KEY, name_ar TEXT NOT NULL, name_en TEXT,
        review_status TEXT NOT NULL DEFAULT 'needs_review', sort_order INTEGER NOT NULL DEFAULT 0
      )''',
      '''CREATE TABLE IF NOT EXISTS muscle_groups (
        id TEXT PRIMARY KEY, region_id TEXT REFERENCES regions(id) ON DELETE SET NULL,
        name_ar TEXT NOT NULL, name_en TEXT, review_status TEXT NOT NULL DEFAULT 'needs_review',
        sort_order INTEGER NOT NULL DEFAULT 0
      )''',
      '''CREATE TABLE IF NOT EXISTS muscles (
        id TEXT PRIMARY KEY, group_id TEXT REFERENCES muscle_groups(id) ON DELETE SET NULL,
        name_ar TEXT NOT NULL, name_en TEXT, review_status TEXT NOT NULL DEFAULT 'needs_review',
        sort_order INTEGER NOT NULL DEFAULT 0
      )''',
      '''CREATE TABLE IF NOT EXISTS exercise_sources (
        id TEXT PRIMARY KEY, source_name TEXT NOT NULL, source_url TEXT,
        licence TEXT, source_version TEXT, downloaded_at TEXT, source_hash TEXT,
        attribution TEXT, notes TEXT
      )''',
      '''CREATE TABLE IF NOT EXISTS exercises (
        id TEXT PRIMARY KEY, family_id TEXT, source_id TEXT REFERENCES exercise_sources(id) ON DELETE SET NULL,
        source_exercise_id TEXT, name_ar TEXT NOT NULL, name_en TEXT, aliases_json TEXT,
        primary_muscle_id TEXT REFERENCES muscles(id) ON DELETE SET NULL,
        primary_focus_id TEXT, equipment_json TEXT, movement_pattern TEXT,
        difficulty TEXT, description_ar TEXT, instructions_json TEXT,
        breathing_ar TEXT, common_errors_json TEXT, stop_signs_json TEXT,
        review_status TEXT NOT NULL DEFAULT 'candidate', created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )''',
      '''CREATE TABLE IF NOT EXISTS exercise_muscles (
        id TEXT PRIMARY KEY, exercise_id TEXT NOT NULL REFERENCES exercises(id) ON DELETE CASCADE,
        muscle_id TEXT NOT NULL REFERENCES muscles(id) ON DELETE CASCADE,
        role TEXT NOT NULL CHECK(role IN ('primary','secondary','stabilizer')),
        side TEXT NOT NULL DEFAULT 'both', UNIQUE(exercise_id, muscle_id, role, side)
      )''',
      '''CREATE TABLE IF NOT EXISTS exercise_media (
        id TEXT PRIMARY KEY, exercise_id TEXT NOT NULL REFERENCES exercises(id) ON DELETE CASCADE,
        media_type TEXT NOT NULL, relative_path TEXT NOT NULL, sha256 TEXT,
        licence TEXT, creator TEXT, attribution TEXT, review_status TEXT NOT NULL DEFAULT 'needs_review',
        is_true_loop INTEGER NOT NULL DEFAULT 0, notes TEXT
      )''',
      '''CREATE TABLE IF NOT EXISTS workout_plans (
        id TEXT PRIMARY KEY, title TEXT NOT NULL, description TEXT NOT NULL DEFAULT '',
        status TEXT NOT NULL DEFAULT 'draft', is_active INTEGER NOT NULL DEFAULT 0,
        sort_order INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL, updated_at TEXT NOT NULL
      )''',
      '''CREATE TABLE IF NOT EXISTS workout_days (
        id TEXT PRIMARY KEY, plan_id TEXT NOT NULL REFERENCES workout_plans(id) ON DELETE CASCADE,
        title TEXT NOT NULL, notes TEXT NOT NULL DEFAULT '', day_order INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL
      )''',
      '''CREATE TABLE IF NOT EXISTS plan_exercises (
        id TEXT PRIMARY KEY, day_id TEXT NOT NULL REFERENCES workout_days(id) ON DELETE CASCADE,
        exercise_id TEXT REFERENCES exercises(id) ON DELETE SET NULL,
        exercise_name_snapshot TEXT NOT NULL, exercise_name_en_snapshot TEXT NOT NULL DEFAULT '',
        equipment_snapshot TEXT NOT NULL DEFAULT '', notes TEXT NOT NULL DEFAULT '',
        sort_order INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL
      )''',
      '''CREATE TABLE IF NOT EXISTS planned_sets (
        id TEXT PRIMARY KEY, plan_exercise_id TEXT NOT NULL REFERENCES plan_exercises(id) ON DELETE CASCADE,
        set_order INTEGER NOT NULL DEFAULT 0, target_reps TEXT,
        target_weight_kg REAL, target_seconds INTEGER, rest_seconds INTEGER NOT NULL DEFAULT 60,
        notes TEXT NOT NULL DEFAULT ''
      )''',
      '''CREATE TABLE IF NOT EXISTS workout_sessions (
        id TEXT PRIMARY KEY, plan_id TEXT REFERENCES workout_plans(id) ON DELETE SET NULL,
        day_id TEXT REFERENCES workout_days(id) ON DELETE SET NULL,
        plan_title_snapshot TEXT NOT NULL DEFAULT '', day_title_snapshot TEXT NOT NULL DEFAULT '',
        status TEXT NOT NULL DEFAULT 'in_progress', started_at TEXT NOT NULL,
        completed_at TEXT, notes TEXT NOT NULL DEFAULT '',
        rest_remaining_seconds INTEGER NOT NULL DEFAULT 0, rest_deadline_at TEXT,
        rest_is_running INTEGER NOT NULL DEFAULT 0
      )''',
      '''CREATE TABLE IF NOT EXISTS session_exercises (
        id TEXT PRIMARY KEY, session_id TEXT NOT NULL REFERENCES workout_sessions(id) ON DELETE CASCADE,
        exercise_id TEXT REFERENCES exercises(id) ON DELETE SET NULL,
        exercise_name_snapshot TEXT NOT NULL, exercise_name_en_snapshot TEXT NOT NULL DEFAULT '',
        sort_order INTEGER NOT NULL DEFAULT 0, notes TEXT NOT NULL DEFAULT ''
      )''',
      '''CREATE TABLE IF NOT EXISTS session_sets (
        id TEXT PRIMARY KEY, session_exercise_id TEXT NOT NULL REFERENCES session_exercises(id) ON DELETE CASCADE,
        set_order INTEGER NOT NULL DEFAULT 0, target_reps_snapshot TEXT,
        target_weight_snapshot REAL, target_seconds_snapshot INTEGER,
        rest_seconds_snapshot INTEGER NOT NULL DEFAULT 60,
        actual_reps INTEGER, actual_weight_kg REAL, actual_seconds INTEGER,
        completed INTEGER NOT NULL DEFAULT 0, recorded_at TEXT, notes TEXT NOT NULL DEFAULT ''
      )''',
      '''CREATE TABLE IF NOT EXISTS day_tasks (
        id TEXT PRIMARY KEY, title TEXT NOT NULL, details TEXT NOT NULL DEFAULT '',
        due_date TEXT, status TEXT NOT NULL DEFAULT 'open', sort_order INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL, updated_at TEXT NOT NULL
      )''',
      '''CREATE TABLE IF NOT EXISTS habits (
        id TEXT PRIMARY KEY, title TEXT NOT NULL, details TEXT NOT NULL DEFAULT '',
        is_active INTEGER NOT NULL DEFAULT 1, created_at TEXT NOT NULL
      )''',
      '''CREATE TABLE IF NOT EXISTS habit_entries (
        id TEXT PRIMARY KEY, habit_id TEXT NOT NULL REFERENCES habits(id) ON DELETE CASCADE,
        entry_date TEXT NOT NULL, status TEXT NOT NULL, notes TEXT NOT NULL DEFAULT '',
        UNIQUE(habit_id, entry_date)
      )''',
      '''CREATE TABLE IF NOT EXISTS journal_entries (
        id TEXT PRIMARY KEY, entry_date TEXT NOT NULL, title TEXT NOT NULL DEFAULT '',
        body TEXT NOT NULL DEFAULT '', created_at TEXT NOT NULL, updated_at TEXT NOT NULL
      )''',
      '''CREATE TABLE IF NOT EXISTS focus_sessions (
        id TEXT PRIMARY KEY, title TEXT NOT NULL DEFAULT '', started_at TEXT NOT NULL,
        ended_at TEXT, duration_seconds INTEGER NOT NULL DEFAULT 0, notes TEXT NOT NULL DEFAULT ''
      )''',
      '''CREATE TABLE IF NOT EXISTS sleep_logs (
        id TEXT PRIMARY KEY, recorded_at TEXT NOT NULL, sleep_at TEXT, wake_at TEXT,
        night_wakings INTEGER, nap_minutes INTEGER, energy_label TEXT,
        notes TEXT NOT NULL DEFAULT ''
      )''',
      '''CREATE TABLE IF NOT EXISTS energy_logs (
        id TEXT PRIMARY KEY, recorded_at TEXT NOT NULL, energy_label TEXT NOT NULL,
        notes TEXT NOT NULL DEFAULT ''
      )''',
      '''CREATE TABLE IF NOT EXISTS nutrition_logs (
        id TEXT PRIMARY KEY, recorded_at TEXT NOT NULL, meal_label TEXT NOT NULL DEFAULT '',
        details TEXT NOT NULL DEFAULT '', notes TEXT NOT NULL DEFAULT ''
      )''',
      '''CREATE TABLE IF NOT EXISTS body_measurements (
        id TEXT PRIMARY KEY, measured_at TEXT NOT NULL, measurement_key TEXT NOT NULL,
        value REAL NOT NULL, unit TEXT NOT NULL, notes TEXT NOT NULL DEFAULT ''
      )''',
      '''CREATE TABLE IF NOT EXISTS monthly_reviews (
        id TEXT PRIMARY KEY, month_key TEXT NOT NULL UNIQUE, notes TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL, updated_at TEXT NOT NULL
      )''',
      '''CREATE TABLE IF NOT EXISTS app_settings (
        setting_key TEXT PRIMARY KEY, setting_value TEXT NOT NULL, updated_at TEXT NOT NULL
      )''',
      '''CREATE TABLE IF NOT EXISTS backup_records (
        id TEXT PRIMARY KEY, file_path TEXT NOT NULL, created_at TEXT NOT NULL,
        size_bytes INTEGER NOT NULL, sha256 TEXT, status TEXT NOT NULL DEFAULT 'created', notes TEXT NOT NULL DEFAULT ''
      )''',
      '''CREATE TABLE IF NOT EXISTS export_records (
        id TEXT PRIMARY KEY, file_path TEXT NOT NULL, export_type TEXT NOT NULL,
        created_at TEXT NOT NULL, notes TEXT NOT NULL DEFAULT ''
      )''',
    ];

    // Create tables first. Existing legacy tables are left in place.
    for (final statement in statements) {
      await db.execute(statement);
    }

    // Repair/extend app-owned columns before creating indexes that depend on
    // them. All ALTERs are additive and use safe defaults for existing rows.
    await _ensureColumn(db, 'workout_plans', 'description', "TEXT NOT NULL DEFAULT ''");
    await _ensureColumn(db, 'workout_plans', 'status', "TEXT NOT NULL DEFAULT 'draft'");
    await _ensureColumn(db, 'workout_plans', 'is_active', 'INTEGER NOT NULL DEFAULT 0');
    await _ensureColumn(db, 'workout_plans', 'sort_order', 'INTEGER NOT NULL DEFAULT 0');
    await _ensureColumn(db, 'workout_plans', 'created_at', "TEXT NOT NULL DEFAULT ''");
    await _ensureColumn(db, 'workout_plans', 'updated_at', "TEXT NOT NULL DEFAULT ''");

    await _ensureColumn(db, 'workout_days', 'notes', "TEXT NOT NULL DEFAULT ''");
    await _ensureColumn(db, 'workout_days', 'day_order', 'INTEGER NOT NULL DEFAULT 0');
    await _ensureColumn(db, 'workout_days', 'created_at', "TEXT NOT NULL DEFAULT ''");

    await _ensureColumn(db, 'plan_exercises', 'exercise_name_snapshot', "TEXT NOT NULL DEFAULT ''");
    await _ensureColumn(db, 'plan_exercises', 'exercise_name_en_snapshot', "TEXT NOT NULL DEFAULT ''");
    await _ensureColumn(db, 'plan_exercises', 'equipment_snapshot', "TEXT NOT NULL DEFAULT ''");
    await _ensureColumn(db, 'plan_exercises', 'notes', "TEXT NOT NULL DEFAULT ''");
    await _ensureColumn(db, 'plan_exercises', 'sort_order', 'INTEGER NOT NULL DEFAULT 0');
    await _ensureColumn(db, 'plan_exercises', 'created_at', "TEXT NOT NULL DEFAULT ''");

    await _ensureColumn(db, 'planned_sets', 'set_order', 'INTEGER NOT NULL DEFAULT 0');
    await _ensureColumn(db, 'planned_sets', 'target_reps', 'TEXT');
    await _ensureColumn(db, 'planned_sets', 'target_weight_kg', 'REAL');
    await _ensureColumn(db, 'planned_sets', 'target_seconds', 'INTEGER');
    await _ensureColumn(db, 'planned_sets', 'rest_seconds', 'INTEGER NOT NULL DEFAULT 60');
    await _ensureColumn(db, 'planned_sets', 'notes', "TEXT NOT NULL DEFAULT ''");

    await _ensureColumn(db, 'workout_sessions', 'plan_title_snapshot', "TEXT NOT NULL DEFAULT ''");
    await _ensureColumn(db, 'workout_sessions', 'day_title_snapshot', "TEXT NOT NULL DEFAULT ''");
    await _ensureColumn(db, 'workout_sessions', 'status', "TEXT NOT NULL DEFAULT 'in_progress'");
    await _ensureColumn(db, 'workout_sessions', 'started_at', "TEXT NOT NULL DEFAULT ''");
    await _ensureColumn(db, 'workout_sessions', 'completed_at', 'TEXT');
    await _ensureColumn(db, 'workout_sessions', 'notes', "TEXT NOT NULL DEFAULT ''");
    await _ensureColumn(db, 'workout_sessions', 'rest_remaining_seconds', 'INTEGER NOT NULL DEFAULT 0');
    await _ensureColumn(db, 'workout_sessions', 'rest_deadline_at', 'TEXT');
    await _ensureColumn(db, 'workout_sessions', 'rest_is_running', 'INTEGER NOT NULL DEFAULT 0');

    await _ensureColumn(db, 'session_exercises', 'exercise_name_snapshot', "TEXT NOT NULL DEFAULT ''");
    await _ensureColumn(db, 'session_exercises', 'exercise_name_en_snapshot', "TEXT NOT NULL DEFAULT ''");
    await _ensureColumn(db, 'session_exercises', 'sort_order', 'INTEGER NOT NULL DEFAULT 0');
    await _ensureColumn(db, 'session_exercises', 'notes', "TEXT NOT NULL DEFAULT ''");

    await _ensureColumn(db, 'session_sets', 'target_reps_snapshot', 'TEXT');
    await _ensureColumn(db, 'session_sets', 'target_weight_snapshot', 'REAL');
    await _ensureColumn(db, 'session_sets', 'target_seconds_snapshot', 'INTEGER');
    await _ensureColumn(db, 'session_sets', 'rest_seconds_snapshot', 'INTEGER NOT NULL DEFAULT 60');
    await _ensureColumn(db, 'session_sets', 'actual_reps', 'INTEGER');
    await _ensureColumn(db, 'session_sets', 'actual_weight_kg', 'REAL');
    await _ensureColumn(db, 'session_sets', 'actual_seconds', 'INTEGER');
    await _ensureColumn(db, 'session_sets', 'completed', 'INTEGER NOT NULL DEFAULT 0');
    await _ensureColumn(db, 'session_sets', 'recorded_at', 'TEXT');
    await _ensureColumn(db, 'session_sets', 'notes', "TEXT NOT NULL DEFAULT ''");

    await _ensureColumn(db, 'exercises', 'review_status', "TEXT NOT NULL DEFAULT 'candidate'");
    await _ensureColumn(db, 'exercises', 'name_ar', "TEXT NOT NULL DEFAULT ''");
    await _ensureColumn(db, 'body_measurements', 'measured_at', "TEXT NOT NULL DEFAULT ''");

    // Indexes are created only after the columns above have been verified.
    final indexes = <String>[
      'CREATE INDEX IF NOT EXISTS idx_workout_days_plan_order ON workout_days(plan_id, day_order)',
      'CREATE INDEX IF NOT EXISTS idx_plan_exercises_day_order ON plan_exercises(day_id, sort_order)',
      'CREATE INDEX IF NOT EXISTS idx_planned_sets_exercise_order ON planned_sets(plan_exercise_id, set_order)',
      'CREATE INDEX IF NOT EXISTS idx_sessions_started ON workout_sessions(started_at DESC)',
      'CREATE INDEX IF NOT EXISTS idx_exercises_review ON exercises(review_status, name_ar)',
      'CREATE INDEX IF NOT EXISTS idx_measurements_date ON body_measurements(measured_at DESC)',
    ];
    for (final statement in indexes) {
      await db.execute(statement);
    }
  }

  Future<List<String>> integrityCheck() async {
    final rows = await db.rawQuery('PRAGMA integrity_check');
    return rows.map((row) => row.values.first.toString()).toList();
  }

  Future<void> checkpoint() async {
    await db.rawQuery('PRAGMA wal_checkpoint(FULL)');
  }

  Future<void> close() async {
    await db.close();
    _instance = null;
  }
}
