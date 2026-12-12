import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../models/workout_models.dart';

class WorkoutRepository {
  WorkoutRepository(this.db);
  final Database db;

  Future<List<WorkoutPlan>> listPlans() async {
    final rows = await db.query(
      'workout_plans',
      orderBy: 'is_active DESC, updated_at DESC, sort_order ASC, title COLLATE NOCASE',
    );
    return rows.map(WorkoutPlan.fromMap).toList();
  }

  Future<WorkoutPlanDetail?> getPlanDetail(String planId) async {
    final planRows = await db.query(
      'workout_plans', where: 'id = ?', whereArgs: [planId], limit: 1,
    );
    if (planRows.isEmpty) return null;
    final dayRows = await db.query(
      'workout_days', where: 'plan_id = ?', whereArgs: [planId],
      orderBy: 'day_order ASC, created_at ASC',
    );
    final days = <PlanDay>[];
    for (final dayRow in dayRows) {
      final dayId = dayRow['id'] as String;
      final exerciseRows = await db.query(
        'plan_exercises', where: 'day_id = ?', whereArgs: [dayId],
        orderBy: 'sort_order ASC, created_at ASC',
      );
      final exercises = <PlanExercise>[];
      for (final exerciseRow in exerciseRows) {
        final exerciseId = exerciseRow['id'] as String;
        final setRows = await db.query(
          'planned_sets', where: 'plan_exercise_id = ?', whereArgs: [exerciseId],
          orderBy: 'set_order ASC',
        );
        final sets = setRows.map(PlanSet.fromMap).toList();
        exercises.add(PlanExercise.fromMap(exerciseRow, sets: sets));
      }
      days.add(PlanDay.fromMap(dayRow, exercises: exercises));
    }
    return WorkoutPlanDetail(plan: WorkoutPlan.fromMap(planRows.first), days: days);
  }

  Future<String> createPlan({required String title, String description = ''}) async {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) throw ArgumentError('اسم الخطة مطلوب.');
    final id = newLocalId();
    final now = localTimestamp();
    final current = await db.rawQuery('SELECT COALESCE(MAX(sort_order), -1) + 1 AS n FROM workout_plans');
    await db.insert('workout_plans', {
      'id': id,
      'title': cleanTitle,
      'description': description.trim(),
      'status': 'draft',
      'is_active': 0,
      'sort_order': current.first['n'] as int? ?? 0,
      'created_at': now,
      'updated_at': now,
    });
    return id;
  }

  Future<void> updatePlan({
    required String id,
    required String title,
    required String description,
  }) async {
    if (title.trim().isEmpty) throw ArgumentError('اسم الخطة مطلوب.');
    await db.update('workout_plans', {
      'title': title.trim(),
      'description': description.trim(),
      'updated_at': localTimestamp(),
    }, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> activatePlan(String planId) async {
    await db.transaction((txn) async {
      final target = await txn.query(
        'workout_plans', columns: ['id'], where: 'id = ?', whereArgs: [planId], limit: 1,
      );
      if (target.isEmpty) {
        throw StateError('الخطة المطلوب تفعيلها غير موجودة؛ لم يتغير الجدول النشط.');
      }
      await txn.update(
        'workout_plans',
        {'is_active': 0, 'status': 'draft'},
        where: 'is_active = 1',
      );
      await txn.update('workout_plans', {
        'is_active': 1,
        'status': 'active',
        'updated_at': localTimestamp(),
      }, where: 'id = ?', whereArgs: [planId]);
    });
  }

  Future<void> deletePlan(String planId) async {
    // Sessions retain their own name/sets snapshots; their plan reference is SET NULL.
    await db.delete('workout_plans', where: 'id = ?', whereArgs: [planId]);
  }

  Future<String> duplicatePlan(String sourcePlanId) async {
    return db.transaction((txn) async {
      final sourceRows = await txn.query(
        'workout_plans', where: 'id = ?', whereArgs: [sourcePlanId], limit: 1,
      );
      if (sourceRows.isEmpty) throw StateError('الخطة الأصلية غير موجودة.');
      final source = sourceRows.first;
      final newPlanId = newLocalId();
      final now = localTimestamp();
      await txn.insert('workout_plans', {
        'id': newPlanId,
        'title': '${source['title']} - نسخة',
        'description': source['description'] ?? '',
        'status': 'draft',
        'is_active': 0,
        'sort_order': source['sort_order'] ?? 0,
        'created_at': now,
        'updated_at': now,
      });
      final sourceDays = await txn.query(
        'workout_days', where: 'plan_id = ?', whereArgs: [sourcePlanId],
        orderBy: 'day_order ASC',
      );
      for (final day in sourceDays) {
        final newDayId = newLocalId();
        await txn.insert('workout_days', {
          'id': newDayId,
          'plan_id': newPlanId,
          'title': day['title'],
          'notes': day['notes'] ?? '',
          'day_order': day['day_order'] ?? 0,
          'created_at': now,
        });
        final sourceExercises = await txn.query(
          'plan_exercises', where: 'day_id = ?', whereArgs: [day['id']],
          orderBy: 'sort_order ASC',
        );
        for (final exercise in sourceExercises) {
          final newExerciseId = newLocalId();
          await txn.insert('plan_exercises', {
            'id': newExerciseId,
            'day_id': newDayId,
            'exercise_id': exercise['exercise_id'],
            'exercise_name_snapshot': exercise['exercise_name_snapshot'],
            'exercise_name_en_snapshot': exercise['exercise_name_en_snapshot'] ?? '',
            'equipment_snapshot': exercise['equipment_snapshot'] ?? '',
            'notes': exercise['notes'] ?? '',
            'sort_order': exercise['sort_order'] ?? 0,
            'created_at': now,
          });
          final sourceSets = await txn.query(
            'planned_sets', where: 'plan_exercise_id = ?', whereArgs: [exercise['id']],
            orderBy: 'set_order ASC',
          );
          for (final set in sourceSets) {
            await txn.insert('planned_sets', {
              'id': newLocalId(),
              'plan_exercise_id': newExerciseId,
              'set_order': set['set_order'] ?? 0,
              'target_reps': set['target_reps'],
              'target_weight_kg': set['target_weight_kg'],
              'target_seconds': set['target_seconds'],
              'rest_seconds': set['rest_seconds'] ?? 60,
              'notes': set['notes'] ?? '',
            });
          }
        }
      }
      return newPlanId;
    });
  }

  Future<String> addDay(String planId, String title) async {
    if (title.trim().isEmpty) throw ArgumentError('اسم اليوم مطلوب.');
    final id = newLocalId();
    final rows = await db.rawQuery(
      'SELECT COALESCE(MAX(day_order), -1) + 1 AS n FROM workout_days WHERE plan_id = ?',
      [planId],
    );
    await db.insert('workout_days', {
      'id': id, 'plan_id': planId, 'title': title.trim(), 'notes': '',
      'day_order': rows.first['n'] as int? ?? 0, 'created_at': localTimestamp(),
    });
    await _touchPlan(planId);
    return id;
  }

  Future<void> updateDay({required String dayId, required String title, required String notes}) async {
    if (title.trim().isEmpty) throw ArgumentError('اسم اليوم مطلوب.');
    await db.update('workout_days', {'title': title.trim(), 'notes': notes.trim()},
        where: 'id = ?', whereArgs: [dayId]);
    await _touchPlanForDay(dayId);
  }

  Future<void> deleteDay(String dayId) async {
    final rows = await db.query(
      'workout_days', columns: ['plan_id'], where: 'id = ?', whereArgs: [dayId], limit: 1,
    );
    await db.delete('workout_days', where: 'id = ?', whereArgs: [dayId]);
    if (rows.isNotEmpty) await _touchPlan(rows.first['plan_id'] as String);
  }

  Future<void> moveDay(String planId, String dayId, int delta) async {
    await db.transaction((txn) async {
      final rows = await txn.query('workout_days', where: 'plan_id = ?', whereArgs: [planId], orderBy: 'day_order ASC');
      final index = rows.indexWhere((r) => r['id'] == dayId);
      final target = index + delta;
      if (index < 0 || target < 0 || target >= rows.length) return;
      final reordered = [...rows];
      final item = reordered.removeAt(index);
      reordered.insert(target, item);
      for (var i = 0; i < reordered.length; i++) {
        await txn.update('workout_days', {'day_order': i}, where: 'id = ?', whereArgs: [reordered[i]['id']]);
      }
      await txn.update('workout_plans', {'updated_at': localTimestamp()}, where: 'id = ?', whereArgs: [planId]);
    });
  }

  Future<String> addPlanExercise({
    required String dayId,
    required String nameAr,
    String nameEn = '',
    String equipment = '',
    String notes = '',
    int setCount = 3,
    String targetReps = '8–12',
    int restSeconds = 60,
    int? targetSeconds,
  }) async {
    if (nameAr.trim().isEmpty) throw ArgumentError('اسم التمرين مطلوب.');
    if (setCount < 1 || setCount > 20) throw ArgumentError('عدد المجموعات يجب أن يكون بين 1 و20.');
    if (restSeconds < 0 || restSeconds > 3600) throw ArgumentError('مدة الراحة غير صالحة.');
    if (targetSeconds != null && (targetSeconds < 1 || targetSeconds > 86400)) {
      throw ArgumentError('مدة الثبات المستهدفة غير صالحة.');
    }
    if (targetSeconds == null && targetReps.trim().isEmpty) {
      throw ArgumentError('أدخل عدد التكرارات أو مدة الثبات.');
    }
    final id = newLocalId();
    final rows = await db.rawQuery(
      'SELECT COALESCE(MAX(sort_order), -1) + 1 AS n FROM plan_exercises WHERE day_id = ?', [dayId],
    );
    await db.transaction((txn) async {
      await txn.insert('plan_exercises', {
        'id': id,
        'day_id': dayId,
        'exercise_id': null,
        'exercise_name_snapshot': nameAr.trim(),
        'exercise_name_en_snapshot': nameEn.trim(),
        'equipment_snapshot': equipment.trim(),
        'notes': notes.trim(),
        'sort_order': rows.first['n'] as int? ?? 0,
        'created_at': localTimestamp(),
      });
      for (var i = 0; i < setCount; i++) {
        await txn.insert('planned_sets', {
          'id': newLocalId(), 'plan_exercise_id': id, 'set_order': i + 1,
          'target_reps': targetSeconds != null || targetReps.trim().isEmpty ? null : targetReps.trim(),
          'target_weight_kg': null, 'target_seconds': targetSeconds,
          'rest_seconds': restSeconds, 'notes': '',
        });
      }
    });
    await _touchPlanForDay(dayId);
    return id;
  }

  Future<void> updatePlanExercise({
    required String exerciseId,
    required String nameAr,
    required String nameEn,
    required String equipment,
    required String notes,
  }) async {
    if (nameAr.trim().isEmpty) throw ArgumentError('اسم التمرين مطلوب.');
    await db.update('plan_exercises', {
      'exercise_name_snapshot': nameAr.trim(),
      'exercise_name_en_snapshot': nameEn.trim(),
      'equipment_snapshot': equipment.trim(),
      'notes': notes.trim(),
    }, where: 'id = ?', whereArgs: [exerciseId]);
    await _touchPlanForExercise(exerciseId);
  }

  Future<void> deletePlanExercise(String exerciseId) async {
    final rows = await db.query(
      'plan_exercises', columns: ['day_id'], where: 'id = ?', whereArgs: [exerciseId], limit: 1,
    );
    await db.delete('plan_exercises', where: 'id = ?', whereArgs: [exerciseId]);
    if (rows.isNotEmpty) await _touchPlanForDay(rows.first['day_id'] as String);
  }

  Future<void> movePlanExercise(String dayId, String exerciseId, int delta) async {
    await db.transaction((txn) async {
      final rows = await txn.query('plan_exercises', where: 'day_id = ?', whereArgs: [dayId], orderBy: 'sort_order ASC');
      final index = rows.indexWhere((r) => r['id'] == exerciseId);
      final target = index + delta;
      if (index < 0 || target < 0 || target >= rows.length) return;
      final reordered = [...rows];
      final item = reordered.removeAt(index);
      reordered.insert(target, item);
      for (var i = 0; i < reordered.length; i++) {
        await txn.update('plan_exercises', {'sort_order': i}, where: 'id = ?', whereArgs: [reordered[i]['id']]);
      }
      final dayRows = await txn.query('workout_days', columns: ['plan_id'], where: 'id = ?', whereArgs: [dayId], limit: 1);
      if (dayRows.isNotEmpty) {
        await txn.update('workout_plans', {'updated_at': localTimestamp()}, where: 'id = ?', whereArgs: [dayRows.first['plan_id']]);
      }
    });
  }

  Future<String> addSet(
    String exerciseId, {
    String? targetReps = '8–12',
    int? targetSeconds,
    int restSeconds = 60,
  }) async {
    if (restSeconds < 0 || restSeconds > 3600) throw ArgumentError('مدة الراحة غير صالحة.');
    if (targetSeconds != null && (targetSeconds < 1 || targetSeconds > 86400)) {
      throw ArgumentError('مدة الثبات المستهدفة غير صالحة.');
    }
    final cleanReps = targetReps?.trim();
    if (targetSeconds == null && (cleanReps == null || cleanReps.isEmpty)) {
      throw ArgumentError('أدخل عدد التكرارات أو مدة الثبات.');
    }
    final id = newLocalId();
    final rows = await db.rawQuery(
      'SELECT COALESCE(MAX(set_order), 0) + 1 AS n FROM planned_sets WHERE plan_exercise_id = ?', [exerciseId],
    );
    await db.insert('planned_sets', {
      'id': id, 'plan_exercise_id': exerciseId, 'set_order': rows.first['n'] as int? ?? 1,
      'target_reps': targetSeconds == null ? cleanReps : null,
      'target_weight_kg': null, 'target_seconds': targetSeconds,
      'rest_seconds': restSeconds, 'notes': '',
    });
    await _touchPlanForExercise(exerciseId);
    return id;
  }

  Future<void> updateSet(PlanSet set) async {
    if (set.restSeconds < 0 || set.restSeconds > 3600) throw ArgumentError('مدة الراحة غير صالحة.');
    if (set.targetWeightKg != null &&
        (!set.targetWeightKg!.isFinite || set.targetWeightKg! < 0 || set.targetWeightKg! > 1000)) {
      throw ArgumentError('الوزن المستهدف غير صالح.');
    }
    if (set.targetSeconds != null && (set.targetSeconds! < 1 || set.targetSeconds! > 86400)) {
      throw ArgumentError('مدة الثبات المستهدفة غير صالحة.');
    }
    if (set.targetSeconds == null && (set.targetReps == null || set.targetReps!.trim().isEmpty)) {
      throw ArgumentError('يجب أن تحتوي المجموعة على هدف تكرارات أو مدة ثبات.');
    }
    await db.update('planned_sets', {
      'target_reps': set.targetSeconds != null ? null : set.targetReps?.trim(),
      'target_weight_kg': set.targetWeightKg,
      'target_seconds': set.targetSeconds,
      'rest_seconds': set.restSeconds,
      'notes': set.notes,
    }, where: 'id = ?', whereArgs: [set.id]);
    await _touchPlanForExercise(set.exerciseId);
  }

  Future<void> deleteSet(String setId) async {
    final rows = await db.query(
      'planned_sets', columns: ['plan_exercise_id'], where: 'id = ?', whereArgs: [setId], limit: 1,
    );
    await db.delete('planned_sets', where: 'id = ?', whereArgs: [setId]);
    if (rows.isNotEmpty) await _touchPlanForExercise(rows.first['plan_exercise_id'] as String);
  }

  Future<String> startSession(String planId, String dayId) async {
    return db.transaction((txn) async {
      final planRows = await txn.query('workout_plans', where: 'id = ?', whereArgs: [planId], limit: 1);
      final dayRows = await txn.query('workout_days', where: 'id = ? AND plan_id = ?', whereArgs: [dayId, planId], limit: 1);
      if (planRows.isEmpty || dayRows.isEmpty) throw StateError('الخطة أو اليوم غير موجود.');
      final sessionId = newLocalId();
      await txn.insert('workout_sessions', {
        'id': sessionId, 'plan_id': planId, 'day_id': dayId,
        'plan_title_snapshot': planRows.first['title'],
        'day_title_snapshot': dayRows.first['title'],
        'status': 'in_progress', 'started_at': localTimestamp(),
        'completed_at': null, 'notes': '',
        'rest_remaining_seconds': 0, 'rest_deadline_at': null, 'rest_is_running': 0,
      });
      final exerciseRows = await txn.query('plan_exercises', where: 'day_id = ?', whereArgs: [dayId], orderBy: 'sort_order ASC');
      for (final exercise in exerciseRows) {
        final sessionExerciseId = newLocalId();
        await txn.insert('session_exercises', {
          'id': sessionExerciseId, 'session_id': sessionId,
          'exercise_id': exercise['exercise_id'],
          'exercise_name_snapshot': exercise['exercise_name_snapshot'],
          'exercise_name_en_snapshot': exercise['exercise_name_en_snapshot'] ?? '',
          'sort_order': exercise['sort_order'] ?? 0, 'notes': exercise['notes'] ?? '',
        });
        final setRows = await txn.query('planned_sets', where: 'plan_exercise_id = ?', whereArgs: [exercise['id']], orderBy: 'set_order ASC');
        for (final set in setRows) {
          await txn.insert('session_sets', {
            'id': newLocalId(), 'session_exercise_id': sessionExerciseId,
            'set_order': set['set_order'] ?? 0,
            'target_reps_snapshot': set['target_reps'],
            'target_weight_snapshot': set['target_weight_kg'],
            'target_seconds_snapshot': set['target_seconds'],
            'rest_seconds_snapshot': set['rest_seconds'] ?? 60,
            'actual_reps': null, 'actual_weight_kg': null, 'actual_seconds': null,
            'completed': 0, 'recorded_at': null, 'notes': '',
          });
        }
      }
      return sessionId;
    });
  }

  Future<void> saveRestTimerState({
    required String sessionId,
    required int remainingSeconds,
    required bool running,
    String? deadlineAt,
  }) async {
    if (remainingSeconds < 0 || remainingSeconds > 86400) {
      throw ArgumentError('مدة الراحة المحفوظة خارج النطاق المسموح.');
    }
    if (running && (deadlineAt == null || DateTime.tryParse(deadlineAt) == null)) {
      throw ArgumentError('يجب حفظ موعد انتهاء صحيح لمؤقت الراحة الجاري.');
    }
    final changed = await db.update('workout_sessions', {
      'rest_remaining_seconds': remainingSeconds,
      'rest_deadline_at': running ? deadlineAt : null,
      'rest_is_running': running ? 1 : 0,
    }, where: 'id = ? AND status = ?', whereArgs: [sessionId, 'in_progress']);
    if (changed != 1) {
      throw StateError('لم يتم حفظ مؤقت الراحة؛ الجلسة غير موجودة أو لم تعد قيد التنفيذ.');
    }
  }

  Future<void> clearRestTimerState(String sessionId) async {
    await db.update('workout_sessions', {
      'rest_remaining_seconds': 0,
      'rest_deadline_at': null,
      'rest_is_running': 0,
    }, where: 'id = ?', whereArgs: [sessionId]);
  }

  Future<void> _touchPlan(String planId) async {
    await db.update('workout_plans', {'updated_at': localTimestamp()}, where: 'id = ?', whereArgs: [planId]);
  }

  Future<void> _touchPlanForDay(String dayId) async {
    final rows = await db.query('workout_days', columns: ['plan_id'], where: 'id = ?', whereArgs: [dayId], limit: 1);
    if (rows.isNotEmpty) await _touchPlan(rows.first['plan_id'] as String);
  }

  Future<void> _touchPlanForExercise(String exerciseId) async {
    final rows = await db.query(
      'plan_exercises', columns: ['day_id'], where: 'id = ?', whereArgs: [exerciseId], limit: 1,
    );
    if (rows.isNotEmpty) await _touchPlanForDay(rows.first['day_id'] as String);
  }
}
