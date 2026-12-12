import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:rafiq_strength/data/workout_repository.dart';
import 'package:rafiq_strength/models/workout_models.dart';

Future<Database> _testDatabase() async {
  sqfliteFfiInit();
  return databaseFactoryFfi.openDatabase(
    inMemoryDatabasePath,
    options: OpenDatabaseOptions(
      version: 1,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        await db.execute('''CREATE TABLE workout_plans (
          id TEXT PRIMARY KEY, title TEXT NOT NULL, description TEXT NOT NULL DEFAULT '',
          status TEXT NOT NULL DEFAULT 'draft', is_active INTEGER NOT NULL DEFAULT 0,
          sort_order INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL, updated_at TEXT NOT NULL
        )''');
        await db.execute('''CREATE TABLE workout_days (
          id TEXT PRIMARY KEY, plan_id TEXT NOT NULL REFERENCES workout_plans(id) ON DELETE CASCADE,
          title TEXT NOT NULL, notes TEXT NOT NULL DEFAULT '', day_order INTEGER NOT NULL DEFAULT 0,
          created_at TEXT NOT NULL
        )''');
        await db.execute('''CREATE TABLE plan_exercises (
          id TEXT PRIMARY KEY, day_id TEXT NOT NULL REFERENCES workout_days(id) ON DELETE CASCADE,
          exercise_id TEXT, exercise_name_snapshot TEXT NOT NULL,
          exercise_name_en_snapshot TEXT NOT NULL DEFAULT '', equipment_snapshot TEXT NOT NULL DEFAULT '',
          notes TEXT NOT NULL DEFAULT '', sort_order INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL
        )''');
        await db.execute('''CREATE TABLE planned_sets (
          id TEXT PRIMARY KEY, plan_exercise_id TEXT NOT NULL REFERENCES plan_exercises(id) ON DELETE CASCADE,
          set_order INTEGER NOT NULL DEFAULT 0, target_reps TEXT, target_weight_kg REAL,
          target_seconds INTEGER, rest_seconds INTEGER NOT NULL DEFAULT 60, notes TEXT NOT NULL DEFAULT ''
        )''');
        await db.execute('''CREATE TABLE workout_sessions (
          id TEXT PRIMARY KEY, plan_id TEXT REFERENCES workout_plans(id) ON DELETE SET NULL,
          day_id TEXT REFERENCES workout_days(id) ON DELETE SET NULL,
          plan_title_snapshot TEXT NOT NULL DEFAULT '', day_title_snapshot TEXT NOT NULL DEFAULT '',
          status TEXT NOT NULL DEFAULT 'in_progress', started_at TEXT NOT NULL,
          completed_at TEXT, notes TEXT NOT NULL DEFAULT '',
          rest_remaining_seconds INTEGER NOT NULL DEFAULT 0, rest_deadline_at TEXT,
          rest_is_running INTEGER NOT NULL DEFAULT 0
        )''');
        await db.execute('''CREATE TABLE session_exercises (
          id TEXT PRIMARY KEY, session_id TEXT NOT NULL REFERENCES workout_sessions(id) ON DELETE CASCADE,
          exercise_id TEXT, exercise_name_snapshot TEXT NOT NULL,
          exercise_name_en_snapshot TEXT NOT NULL DEFAULT '', sort_order INTEGER NOT NULL DEFAULT 0,
          notes TEXT NOT NULL DEFAULT ''
        )''');
        await db.execute('''CREATE TABLE session_sets (
          id TEXT PRIMARY KEY, session_exercise_id TEXT NOT NULL REFERENCES session_exercises(id) ON DELETE CASCADE,
          set_order INTEGER NOT NULL DEFAULT 0, target_reps_snapshot TEXT, target_weight_snapshot REAL,
          target_seconds_snapshot INTEGER, rest_seconds_snapshot INTEGER NOT NULL DEFAULT 60,
          actual_reps INTEGER, actual_weight_kg REAL, actual_seconds INTEGER,
          completed INTEGER NOT NULL DEFAULT 0, recorded_at TEXT, notes TEXT NOT NULL DEFAULT ''
        )''');
    }),
  );
}

void main() {
  late Database db;
  late WorkoutRepository repository;

  setUp(() async {
    db = await _testDatabase();
    repository = WorkoutRepository(db);
  });

  tearDown(() async => db.close());

  test('local row IDs stay unique during rapid nested inserts', () {
    final ids = List.generate(2000, (_) => newLocalId());
    expect(ids.toSet(), hasLength(ids.length));
    expect(ids.every((id) => RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$').hasMatch(id)), isTrue);
  });

  test('timestamps include the local UTC offset and can be parsed', () {
    final timestamp = localTimestamp();
    final fromUtc = localTimestamp(DateTime.utc(2026, 12, 12, 12));
    expect(timestamp, matches(RegExp(r'[+-]\d{2}:\d{2}$')));
    expect(fromUtc, matches(RegExp(r'[+-]\d{2}:\d{2}$')));
    expect(DateTime.tryParse(timestamp), isNotNull);
    expect(DateTime.tryParse(fromUtc), isNotNull);
    expect(DateTime.parse(fromUtc).isAtSameMomentAs(DateTime.utc(2026, 12, 12, 12)), isTrue);
  });

  test('creates a plan with days, exercises and target sets', () async {
    final planId = await repository.createPlan(title: 'جدول تجريبي');
    final dayId = await repository.addDay(planId, 'اليوم الأول');
    final exerciseId = await repository.addPlanExercise(
      dayId: dayId, nameAr: 'ضغط أرضي', setCount: 3, targetReps: '8–10', restSeconds: 75,
    );
    final detail = await repository.getPlanDetail(planId);
    expect(detail, isNotNull);
    final savedDetail = detail!;
    expect(savedDetail.days, hasLength(1));
    expect(savedDetail.days.first.exercises, hasLength(1));
    expect(savedDetail.days.first.exercises.first.id, exerciseId);
    expect(savedDetail.days.first.exercises.first.sets, hasLength(3));
    expect(savedDetail.days.first.exercises.first.sets.first.restSeconds, 75);
  });

  test('timed holds store duration without a default repetition target', () async {
    final planId = await repository.createPlan(title: 'خطة الثبات');
    final dayId = await repository.addDay(planId, 'اليوم الأول');
    await repository.addPlanExercise(
      dayId: dayId,
      nameAr: 'بلانك',
      setCount: 2,
      targetReps: '',
      targetSeconds: 30,
    );
    final detail = await repository.getPlanDetail(planId);
    final sets = detail!.days.single.exercises.single.sets;
    expect(sets, hasLength(2));
    expect(sets.every((set) => set.targetSeconds == 30), isTrue);
    expect(sets.every((set) => set.targetReps == null), isTrue);
  });

  test('adding a set to a timed hold preserves duration and rest, not reps', () async {
    final planId = await repository.createPlan(title: 'خطة الثبات');
    final dayId = await repository.addDay(planId, 'اليوم الأول');
    final exerciseId = await repository.addPlanExercise(
      dayId: dayId,
      nameAr: 'بلانك',
      setCount: 1,
      targetReps: '',
      targetSeconds: 45,
      restSeconds: 90,
    );
    await repository.addSet(
      exerciseId,
      targetReps: null,
      targetSeconds: 45,
      restSeconds: 90,
    );
    final detail = await repository.getPlanDetail(planId);
    final sets = detail!.days.single.exercises.single.sets;
    expect(sets, hasLength(2));
    expect(sets.every((set) => set.targetSeconds == 45), isTrue);
    expect(sets.every((set) => set.targetReps == null), isTrue);
    expect(sets.every((set) => set.restSeconds == 90), isTrue);
    final sessionId = await repository.startSession(planId, dayId);
    final sessionExercises = await db.query('session_exercises', where: 'session_id = ?', whereArgs: [sessionId]);
    final snapshots = await db.query('session_sets', where: 'session_exercise_id = ?', whereArgs: [sessionExercises.single['id']]);
    expect(snapshots, hasLength(2));
    expect(snapshots.every((set) => set['target_seconds_snapshot'] == 45), isTrue);
    expect(snapshots.every((set) => set['target_reps_snapshot'] == null), isTrue);
  });

  test('day reordering persists a contiguous order', () async {
    final planId = await repository.createPlan(title: 'خطة الترتيب');
    await repository.addDay(planId, 'أ');
    final second = await repository.addDay(planId, 'ب');
    await repository.addDay(planId, 'ج');
    await repository.moveDay(planId, second, 1);
    final detail = await repository.getPlanDetail(planId);
    expect(detail!.days.map((day) => day.title).toList(), ['أ', 'ج', 'ب']);
    expect(detail.days.map((day) => day.order).toList(), [0, 1, 2]);
  });

  test('activating a plan leaves exactly one active plan', () async {
    final first = await repository.createPlan(title: 'الأولى');
    final second = await repository.createPlan(title: 'الثانية');
    await repository.activatePlan(first);
    await repository.activatePlan(second);
    final plans = await repository.listPlans();
    expect(plans.where((plan) => plan.isActive).map((p) => p.id), [second]);
  });

  test('activating a missing plan does not clear the current active plan', () async {
    final existing = await repository.createPlan(title: 'الخطة النشطة');
    await repository.activatePlan(existing);
    await expectLater(repository.activatePlan('missing-plan'), throwsStateError);
    final plans = await repository.listPlans();
    expect(plans.singleWhere((plan) => plan.id == existing).isActive, isTrue);
  });

  test('duplicating a plan copies its structure but not active status', () async {
    final original = await repository.createPlan(title: 'أصل');
    final day = await repository.addDay(original, 'اليوم أ');
    await repository.addPlanExercise(dayId: day, nameAr: 'قرفصاء', setCount: 2);
    final copy = await repository.duplicatePlan(original);
    final copiedDetail = await repository.getPlanDetail(copy);
    expect(copiedDetail, isNotNull);
    final savedCopy = copiedDetail!;
    expect(savedCopy.plan.title, 'أصل - نسخة');
    expect(savedCopy.plan.isActive, isFalse);
    expect(savedCopy.days, hasLength(1));
    expect(savedCopy.days.first.exercises.first.sets, hasLength(2));
  });

  test('session snapshot survives later plan deletion', () async {
    final plan = await repository.createPlan(title: 'خطة تحفظ السجل');
    final day = await repository.addDay(plan, 'اليوم');
    final exerciseId = await repository.addPlanExercise(dayId: day, nameAr: 'جسر الأرداف', setCount: 1);
    final session = await repository.startSession(plan, day);
    await repository.updatePlanExercise(
      exerciseId: exerciseId, nameAr: 'اسم معدل بعد الجلسة', nameEn: '', equipment: '', notes: '',
    );
    await repository.deletePlan(plan);
    final rows = await db.query('workout_sessions', where: 'id = ?', whereArgs: [session]);
    expect(rows, hasLength(1));
    expect(rows.first['plan_id'], isNull);
    expect(rows.first['plan_title_snapshot'], 'خطة تحفظ السجل');
    final exercises = await db.query('session_exercises', where: 'session_id = ?', whereArgs: [session]);
    expect(exercises.first['exercise_name_snapshot'], 'جسر الأرداف');
    final sets = await db.query('session_sets', where: 'session_exercise_id = ?', whereArgs: [exercises.first['id']]);
    expect(sets, hasLength(1));
  });

  test('rest timer state survives app-session reloads', () async {
    final now = DateTime.now();
    final deadline = now.add(const Duration(seconds: 75));
    await db.insert('workout_sessions', {
      'id': 'session-rest', 'status': 'in_progress',
      'started_at': localTimestamp(now), 'plan_title_snapshot': 'خطة',
      'day_title_snapshot': 'اليوم',
    });

    await repository.saveRestTimerState(
      sessionId: 'session-rest', remainingSeconds: 75, running: true,
      deadlineAt: localTimestamp(deadline),
    );
    var rows = await db.query('workout_sessions', where: 'id = ?', whereArgs: ['session-rest']);
    expect(rows.single['rest_is_running'], 1);
    expect(DateTime.tryParse(rows.single['rest_deadline_at'] as String), isNotNull);

    await repository.saveRestTimerState(
      sessionId: 'session-rest', remainingSeconds: 42, running: false,
    );
    rows = await db.query('workout_sessions', where: 'id = ?', whereArgs: ['session-rest']);
    expect(rows.single['rest_remaining_seconds'], 42);
    expect(rows.single['rest_is_running'], 0);
    expect(rows.single['rest_deadline_at'], isNull);

    await repository.clearRestTimerState('session-rest');
    rows = await db.query('workout_sessions', where: 'id = ?', whereArgs: ['session-rest']);
    expect(rows.single['rest_remaining_seconds'], 0);
  });

}
