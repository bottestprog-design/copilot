import 'dart:async';

import 'package:flutter/material.dart';

import '../app/theme/rafiq_colors.dart';
import '../data/workout_repository.dart';
import '../models/workout_models.dart';

class SessionPage extends StatefulWidget {
  const SessionPage({super.key, required this.repository, required this.sessionId});
  final WorkoutRepository repository;
  final String sessionId;

  @override
  State<SessionPage> createState() => _SessionPageState();
}

class _SessionPageState extends State<SessionPage> {
  Map<String, Object?>? _session;
  List<_SessionExercise> _exercises = [];
  bool _loading = true;
  String? _loadError;
  Timer? _clock;
  Timer? _restClock;
  int _elapsedSeconds = 0;
  int _restRemaining = 0;
  bool _restRunning = false;
  DateTime? _activeRestDeadline;

  bool get _completed => _session?['status'] == 'completed';

  @override
  void initState() {
    super.initState();
    _load();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) => _updateElapsed());
  }

  @override
  void dispose() {
    _clock?.cancel();
    _restClock?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final sessionRows = await widget.repository.db.query(
        'workout_sessions', where: 'id = ?', whereArgs: [widget.sessionId], limit: 1,
      );
      if (sessionRows.isEmpty) {
        if (mounted) setState(() {
          _loading = false;
          _session = null;
          _loadError = null;
        });
        return;
      }
      final session = sessionRows.first;
      final exerciseRows = await widget.repository.db.query(
        'session_exercises', where: 'session_id = ?', whereArgs: [widget.sessionId],
        orderBy: 'sort_order ASC',
      );
      final exercises = <_SessionExercise>[];
      for (final exercise in exerciseRows) {
        final setRows = await widget.repository.db.query(
          'session_sets', where: 'session_exercise_id = ?', whereArgs: [exercise['id']],
          orderBy: 'set_order ASC',
        );
        exercises.add(_SessionExercise(exercise: exercise, sets: setRows));
      }
      if (!mounted) return;
      setState(() {
        _session = session;
        _exercises = exercises;
        _loading = false;
        _loadError = null;
      });
      if (_completed) {
        _clock?.cancel();
        _restClock?.cancel();
        _activeRestDeadline = null;
        _restRunning = false;
        _restRemaining = 0;
        await widget.repository.clearRestTimerState(widget.sessionId);
      } else {
        await _restoreRestTimer(session);
      }
      _updateElapsed();
    } catch (error) {
      if (mounted) setState(() {
        _loading = false;
        _loadError = error.toString();
      });
    }
  }

  void _updateElapsed() {
    final started = _session?['started_at'];
    if (started is String) {
      final startDate = DateTime.tryParse(started);
      final completedText = _session?['completed_at'];
      final endDate = completedText is String ? DateTime.tryParse(completedText) : DateTime.now();
      if (startDate != null && endDate != null && mounted) {
        setState(() => _elapsedSeconds = endDate.difference(startDate).inSeconds.clamp(0, 999999).toInt());
      }
    }
  }

  String _formatTime(int seconds) {
    final hours = seconds ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;
    final secs = seconds % 60;
    return hours > 0
        ? '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}'
        : '${minutes.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
  }

  Future<void> _editSet(Map<String, Object?> set) async {
    if (_completed) return;
    final reps = TextEditingController(text: set['actual_reps']?.toString() ?? '');
    final weight = TextEditingController(text: set['actual_weight_kg']?.toString() ?? '');
    final seconds = TextEditingController(text: set['actual_seconds']?.toString() ?? '');
    final notes = TextEditingController(text: set['notes'] as String? ?? '');
    String? error;
    try {
      final result = await showDialog<_SetLogInput>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, refresh) => AlertDialog(
            title: Text('تسجيل المجموعة ${set['set_order']}'),
            content: SizedBox(
              width: 420,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(controller: reps, keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'التكرارات المنفذة')),
                const SizedBox(height: 9),
                TextField(controller: weight,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'الوزن الفعلي بالكيلو (اختياري)')),
                const SizedBox(height: 9),
                TextField(controller: seconds, keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'المدة الفعلية بالثواني (اختياري)')),
                const SizedBox(height: 9),
                TextField(controller: notes, maxLines: 2,
                  decoration: const InputDecoration(labelText: 'ملاحظة')),
                if (error != null) Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(error!, style: const TextStyle(color: Colors.red)),
                ),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
              FilledButton(onPressed: () {
                final parsedReps = reps.text.trim().isEmpty ? null : int.tryParse(reps.text.trim());
                final parsedWeight = weight.text.trim().isEmpty ? null : double.tryParse(weight.text.trim());
                final parsedSeconds = seconds.text.trim().isEmpty ? null : int.tryParse(seconds.text.trim());
                final invalidReps = reps.text.trim().isNotEmpty &&
                    (parsedReps == null || parsedReps < 0 || parsedReps > 10000);
                final invalidWeight = weight.text.trim().isNotEmpty &&
                    (parsedWeight == null || !parsedWeight.isFinite || parsedWeight < 0 || parsedWeight > 1000);
                final invalidSeconds = seconds.text.trim().isNotEmpty &&
                    (parsedSeconds == null || parsedSeconds < 0 || parsedSeconds > 86400);
                final emptyLog = reps.text.trim().isEmpty && weight.text.trim().isEmpty &&
                    seconds.text.trim().isEmpty && notes.text.trim().isEmpty;
                if (invalidReps || invalidWeight || invalidSeconds || emptyLog) {
                  refresh(() => error = 'أدخل قيمة منفذة أو ملاحظة، وتأكد أن الأرقام ضمن الحدود المسموحة.');
                  return;
                }
                Navigator.pop(context, _SetLogInput(
                  reps: parsedReps, weight: parsedWeight, seconds: parsedSeconds,
                  notes: notes.text.trim(),
                ));
              }, child: const Text('حفظ')),
            ],
          ),
        ),
      );
      if (result == null || !mounted) return;

      await widget.repository.db.update('session_sets', {
        'actual_reps': result.reps,
        'actual_weight_kg': result.weight,
        'actual_seconds': result.seconds,
        'completed': 1,
        'recorded_at': localTimestamp(),
        'notes': result.notes,
      }, where: 'id = ?', whereArgs: [set['id']]);

      if (!mounted) return;
      final rest = (set['rest_seconds_snapshot'] as int?) ?? 60;
      if (rest > 0) await _startRest(rest);
      await _load();
    } finally {
      reps.dispose();
      weight.dispose();
      seconds.dispose();
      notes.dispose();
    }
  }

  int _secondsUntil(DateTime deadline) {
    final milliseconds = deadline.difference(DateTime.now()).inMilliseconds;
    return milliseconds <= 0 ? 0 : (milliseconds / 1000).ceil().clamp(0, 86400).toInt();
  }

  Future<void> _restoreRestTimer(Map<String, Object?> session) async {
    final savedSeconds = (session['rest_remaining_seconds'] as int? ?? 0).clamp(0, 86400).toInt();
    final running = (session['rest_is_running'] as int? ?? 0) == 1;
    final deadlineText = session['rest_deadline_at'] as String?;
    final deadline = deadlineText == null ? null : DateTime.tryParse(deadlineText);

    if (running && deadline != null) {
      final remaining = _secondsUntil(deadline);
      if (remaining > 0) {
        if (mounted) setState(() { _restRemaining = remaining; _restRunning = true; });
        _armRestClock(deadline);
        return;
      }
      await widget.repository.clearRestTimerState(widget.sessionId);
      if (mounted) setState(() { _restRemaining = 0; _restRunning = false; });
      return;
    }

    // A malformed saved deadline is treated as a paused timer rather than
    // silently starting a new countdown. The remaining seconds are preserved.
    if (mounted) setState(() {
      _restRemaining = savedSeconds;
      _restRunning = false;
    });
    if (running) {
      await widget.repository.saveRestTimerState(
        sessionId: widget.sessionId, remainingSeconds: savedSeconds, running: false,
      );
    }
  }

  void _armRestClock(DateTime deadline) {
    _restClock?.cancel();
    _activeRestDeadline = deadline;
    _restClock = Timer.periodic(const Duration(seconds: 1), (timer) {
      final remaining = _secondsUntil(deadline);
      if (remaining <= 0) {
        timer.cancel();
        _activeRestDeadline = null;
        if (mounted) setState(() { _restRemaining = 0; _restRunning = false; });
        unawaited(widget.repository.clearRestTimerState(widget.sessionId).catchError((_) {}));
      } else if (mounted) {
        setState(() => _restRemaining = remaining);
      }
    });
  }

  Future<void> _startRest(int seconds) async {
    if (!mounted || _completed || seconds <= 0) return;
    final safeSeconds = seconds.clamp(1, 86400).toInt();
    final deadline = DateTime.now().add(Duration(seconds: safeSeconds));
    _restClock?.cancel();
    if (mounted) setState(() { _restRemaining = safeSeconds; _restRunning = true; });
    await widget.repository.saveRestTimerState(
      sessionId: widget.sessionId, remainingSeconds: safeSeconds, running: true,
      deadlineAt: localTimestamp(deadline),
    );
    if (mounted) _armRestClock(deadline);
  }

  Future<void> _toggleRest() async {
    if (!mounted || _completed || _restRemaining <= 0) return;
    if (_restRunning) {
      final remaining = _activeRestDeadline == null ? _restRemaining : _secondsUntil(_activeRestDeadline!);
      _restClock?.cancel();
      _activeRestDeadline = null;
      if (mounted) setState(() { _restRemaining = remaining; _restRunning = false; });
      await widget.repository.saveRestTimerState(
        sessionId: widget.sessionId, remainingSeconds: remaining, running: false,
      );
    } else {
      final deadline = DateTime.now().add(Duration(seconds: _restRemaining));
      if (mounted) setState(() => _restRunning = true);
      await widget.repository.saveRestTimerState(
        sessionId: widget.sessionId, remainingSeconds: _restRemaining, running: true,
        deadlineAt: localTimestamp(deadline),
      );
      if (mounted) _armRestClock(deadline);
    }
  }

  Future<void> _addRestTime() async {
    if (!mounted || _completed || _restRemaining <= 0) return;
    if (_restRunning && _activeRestDeadline != null) {
      final deadline = _activeRestDeadline!.add(const Duration(seconds: 15));
      final remaining = _secondsUntil(deadline);
      setState(() => _restRemaining = remaining);
      await widget.repository.saveRestTimerState(
        sessionId: widget.sessionId, remainingSeconds: remaining, running: true,
        deadlineAt: localTimestamp(deadline),
      );
      if (mounted) _armRestClock(deadline);
    } else {
      final remaining = (_restRemaining + 15).clamp(1, 86400).toInt();
      setState(() => _restRemaining = remaining);
      await widget.repository.saveRestTimerState(
        sessionId: widget.sessionId, remainingSeconds: remaining, running: false,
      );
    }
  }

  Future<void> _skipRest() async {
    if (!mounted) return;
    _restClock?.cancel();
    _activeRestDeadline = null;
    setState(() { _restRemaining = 0; _restRunning = false; });
    await widget.repository.clearRestTimerState(widget.sessionId);
  }

  Future<void> _finishSession() async {
    final allSets = _exercises.expand((exercise) => exercise.sets).toList();
    final notDone = allSets.where((set) => (set['completed'] as int? ?? 0) == 0).length;
    final choice = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('إنهاء الجلسة؟'),
      content: Text(notDone == 0
          ? 'تم تسجيل كل المجموعات الموجودة في هذه الجلسة.'
          : 'هناك $notDone مجموعة لم تُسجّل بعد. يمكنك إنهاء الجلسة مع بقاء هذه المجموعات غير مكتملة.'),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('العودة')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('إنهاء وحفظ'))],
    ));
    if (!mounted || choice != true) return;
    await widget.repository.db.update('workout_sessions', {
      'status': 'completed', 'completed_at': localTimestamp(),
      'rest_remaining_seconds': 0, 'rest_deadline_at': null, 'rest_is_running': 0,
    }, where: 'id = ?', whereArgs: [widget.sessionId]);
    _restClock?.cancel();
    _activeRestDeadline = null;
    _clock?.cancel();
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    return Scaffold(
      appBar: AppBar(
        title: Text(session == null ? 'جلسة التمرين' : '${session['plan_title_snapshot']} — ${session['day_title_snapshot']}'),
        backgroundColor: Colors.white,
      ),
      body: _loading ? const Center(child: CircularProgressIndicator()) : _loadError != null
          ? Center(child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.error_outline, color: Colors.redAccent, size: 32),
                const SizedBox(height: 10),
                const Text('تعذر تحميل تفاصيل الجلسة.'),
                const SizedBox(height: 8),
                SelectableText(_loadError!, textAlign: TextAlign.center),
                const SizedBox(height: 12),
                FilledButton.icon(onPressed: () {
                  setState(() { _loading = true; _loadError = null; });
                  _load();
                }, icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة')),
              ]),
            )) : session == null
          ? const Center(child: Text('الجلسة غير موجودة.'))
          : Padding(
              padding: const EdgeInsets.all(22),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Card(child: Padding(padding: const EdgeInsets.all(16), child: Row(children: [
                  const Icon(Icons.timer_outlined, color: RafiqColors.blue, size: 26),
                  const SizedBox(width: 10),
                  const Text('وقت الجلسة', style: TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(width: 10),
                  Text(_formatTime(_elapsedSeconds), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 21)),
                  const Spacer(),
                  Text(_completed ? 'مكتملة' : 'قيد التنفيذ', style: TextStyle(color: _completed ? Colors.green : RafiqColors.blue, fontWeight: FontWeight.w700)),
                ]))),
                if (_restRemaining > 0) ...[
                  const SizedBox(height: 10),
                  Card(child: Padding(padding: const EdgeInsets.all(14), child: Row(children: [
                    const Icon(Icons.hourglass_bottom, color: RafiqColors.blue), const SizedBox(width: 10),
                    const Text('الراحة', style: TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(width: 10),
                    Text(_formatTime(_restRemaining), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                    const Spacer(),
                    IconButton(tooltip: _restRunning ? 'إيقاف مؤقت' : 'متابعة', onPressed: _toggleRest, icon: Icon(_restRunning ? Icons.pause : Icons.play_arrow)),
                    TextButton(onPressed: _addRestTime, child: const Text('+15 ث')),
                    TextButton(onPressed: _skipRest, child: const Text('تخطي')),
                  ]))),
                ],
                const SizedBox(height: 12),
                Expanded(child: ListView.separated(
                  itemCount: _exercises.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final exercise = _exercises[index];
                    return Card(child: Padding(padding: const EdgeInsets.all(15), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text(exercise.exercise['exercise_name_snapshot'] as String? ?? 'حركة', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                      if (exercise.sets.isEmpty) const Padding(padding: EdgeInsets.only(top: 8), child: Text('لا توجد مجموعات محفوظة لهذه الحركة.', style: TextStyle(color: RafiqColors.muted))),
                      for (final set in exercise.sets) _SessionSetRow(
                        set: set,
                        onTap: () => _editSet(set),
                        readOnly: _completed,
                      ),
                    ])));
                  },
                )),
                if (!_completed) Align(alignment: AlignmentDirectional.centerEnd, child: FilledButton.icon(
                  onPressed: _finishSession, icon: const Icon(Icons.flag_outlined), label: const Text('إنهاء الجلسة'),
                )),
              ]),
            ),
    );
  }
}

class _SessionExercise {
  const _SessionExercise({required this.exercise, required this.sets});
  final Map<String, Object?> exercise;
  final List<Map<String, Object?>> sets;
}

class _SessionSetRow extends StatelessWidget {
  const _SessionSetRow({required this.set, required this.onTap, required this.readOnly});
  final Map<String, Object?> set;
  final VoidCallback onTap;
  final bool readOnly;
  @override
  Widget build(BuildContext context) {
    final done = (set['completed'] as int? ?? 0) == 1;
    final target = <String>[];
    if (set['target_reps_snapshot'] != null) target.add('${set['target_reps_snapshot']} تكرار');
    if (set['target_weight_snapshot'] != null) target.add('${set['target_weight_snapshot']} كجم');
    if (set['target_seconds_snapshot'] != null) target.add('${set['target_seconds_snapshot']} ث');
    final actual = <String>[];
    if (set['actual_reps'] != null) actual.add('${set['actual_reps']} تكرار');
    if (set['actual_weight_kg'] != null) actual.add('${set['actual_weight_kg']} كجم');
    if (set['actual_seconds'] != null) actual.add('${set['actual_seconds']} ث');
    return Container(
      margin: const EdgeInsets.only(top: 7),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(color: done ? const Color(0xFFEAF6EF) : const Color(0xFFF5F8FD), borderRadius: BorderRadius.circular(9)),
      child: Row(children: [
        Icon(done ? Icons.check_circle : Icons.radio_button_unchecked, color: done ? Colors.green : RafiqColors.muted, size: 19),
        const SizedBox(width: 9),
        Text('مجموعة ${set['set_order']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
        const SizedBox(width: 10),
        Expanded(child: Text(actual.isNotEmpty ? 'المنفذ: ${actual.join(' • ')}' : 'المستهدف: ${target.isEmpty ? 'غير محدد' : target.join(' • ')}', style: const TextStyle(color: RafiqColors.muted, fontSize: 11))),
        TextButton(onPressed: readOnly ? null : onTap, child: Text(done ? 'تعديل' : 'تسجيل')),
      ]),
    );
  }
}

class _SetLogInput {
  const _SetLogInput({this.reps, this.weight, this.seconds, required this.notes});
  final int? reps;
  final double? weight;
  final int? seconds;
  final String notes;
}
