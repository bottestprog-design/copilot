import 'dart:math';

class WorkoutPlan {
  const WorkoutPlan({
    required this.id,
    required this.title,
    required this.description,
    required this.createdAt,
    required this.updatedAt,
    required this.isActive,
    required this.status,
  });

  final String id;
  final String title;
  final String description;
  final String createdAt;
  final String updatedAt;
  final bool isActive;
  final String status;

  factory WorkoutPlan.fromMap(Map<String, Object?> map) => WorkoutPlan(
        id: map['id'] as String,
        title: (map['title'] as String?) ?? '',
        description: (map['description'] as String?) ?? '',
        createdAt: (map['created_at'] as String?) ?? '',
        updatedAt: (map['updated_at'] as String?) ?? '',
        isActive: (map['is_active'] as int? ?? 0) == 1,
        status: (map['status'] as String?) ?? 'draft',
      );
}

class PlanSet {
  const PlanSet({
    required this.id,
    required this.exerciseId,
    required this.order,
    this.targetReps,
    this.targetWeightKg,
    this.targetSeconds,
    required this.restSeconds,
    this.notes = '',
  });

  final String id;
  final String exerciseId;
  final int order;
  final String? targetReps;
  final double? targetWeightKg;
  final int? targetSeconds;
  final int restSeconds;
  final String notes;

  factory PlanSet.fromMap(Map<String, Object?> map) => PlanSet(
        id: map['id'] as String,
        exerciseId: map['plan_exercise_id'] as String,
        order: map['set_order'] as int? ?? 0,
        targetReps: map['target_reps'] as String?,
        targetWeightKg: (map['target_weight_kg'] as num?)?.toDouble(),
        targetSeconds: map['target_seconds'] as int?,
        restSeconds: map['rest_seconds'] as int? ?? 60,
        notes: map['notes'] as String? ?? '',
      );
}

class PlanExercise {
  const PlanExercise({
    required this.id,
    required this.dayId,
    required this.exerciseNameAr,
    required this.exerciseNameEn,
    required this.equipment,
    required this.notes,
    required this.order,
    required this.sets,
  });

  final String id;
  final String dayId;
  final String exerciseNameAr;
  final String exerciseNameEn;
  final String equipment;
  final String notes;
  final int order;
  final List<PlanSet> sets;

  factory PlanExercise.fromMap(
    Map<String, Object?> map, {
    List<PlanSet> sets = const [],
  }) =>
      PlanExercise(
        id: map['id'] as String,
        dayId: map['day_id'] as String,
        exerciseNameAr: map['exercise_name_snapshot'] as String? ?? '',
        exerciseNameEn: map['exercise_name_en_snapshot'] as String? ?? '',
        equipment: map['equipment_snapshot'] as String? ?? '',
        notes: map['notes'] as String? ?? '',
        order: map['sort_order'] as int? ?? 0,
        sets: sets,
      );
}

class PlanDay {
  const PlanDay({
    required this.id,
    required this.planId,
    required this.title,
    required this.notes,
    required this.order,
    required this.exercises,
  });

  final String id;
  final String planId;
  final String title;
  final String notes;
  final int order;
  final List<PlanExercise> exercises;

  factory PlanDay.fromMap(
    Map<String, Object?> map, {
    List<PlanExercise> exercises = const [],
  }) =>
      PlanDay(
        id: map['id'] as String,
        planId: map['plan_id'] as String,
        title: map['title'] as String? ?? '',
        notes: map['notes'] as String? ?? '',
        order: map['day_order'] as int? ?? 0,
        exercises: exercises,
      );
}

class WorkoutPlanDetail {
  const WorkoutPlanDetail({required this.plan, required this.days});
  final WorkoutPlan plan;
  final List<PlanDay> days;
}

// Random RFC 4122 version-4 identifiers avoid clock-based collisions when
// records are created rapidly, after sleep/resume, or when the system clock changes.
final Random _localIdRandom = Random.secure();

String newLocalId() {
  final bytes = List<int>.generate(16, (_) => _localIdRandom.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((value) => value.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20, 32)}';
}

String localTimestamp([DateTime? dateTime]) {
  // Normalize UTC inputs as well as local DateTimes before appending the local
  // offset. toIso8601String() already appends 'Z' to UTC values, which must not
  // be followed by a second offset suffix.
  final local = (dateTime ?? DateTime.now()).toLocal();
  final offset = local.timeZoneOffset;
  final sign = offset.isNegative ? '-' : '+';
  final absolute = offset.abs();
  final hours = absolute.inHours.toString().padLeft(2, '0');
  final minutes = (absolute.inMinutes % 60).toString().padLeft(2, '0');
  return '${local.toIso8601String()}$sign$hours:$minutes';
}
