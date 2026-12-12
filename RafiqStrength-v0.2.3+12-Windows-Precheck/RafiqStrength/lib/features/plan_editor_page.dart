import 'package:flutter/material.dart';

import '../app/theme/rafiq_colors.dart';
import '../data/workout_repository.dart';
import '../models/workout_models.dart';
import 'session_page.dart';

class PlanEditorPage extends StatefulWidget {
  const PlanEditorPage({super.key, required this.repository, required this.planId});
  final WorkoutRepository repository;
  final String planId;

  @override
  State<PlanEditorPage> createState() => _PlanEditorPageState();
}

class _PlanEditorPageState extends State<PlanEditorPage> {
  WorkoutPlanDetail? _detail;
  bool _loading = true;
  String? _selectedDayId;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final detail = await widget.repository.getPlanDetail(widget.planId);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _loading = false;
        _error = detail == null ? 'لم يتم العثور على الجدول.' : null;
        if (detail != null && !detail.days.any((day) => day.id == _selectedDayId)) {
          _selectedDayId = detail.days.isEmpty ? null : detail.days.first.id;
        }
      });
    } catch (error) {
      if (mounted) setState(() { _loading = false; _error = error.toString(); });
    }
  }

  PlanDay? get _selectedDay {
    final days = _detail?.days ?? const <PlanDay>[];
    for (final day in days) {
      if (day.id == _selectedDayId) return day;
    }
    return null;
  }

  Future<void> _editPlan() async {
    final plan = _detail?.plan;
    if (plan == null) return;
    final title = TextEditingController(text: plan.title);
    final description = TextEditingController(text: plan.description);
    try {
      final ok = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: const Text('تعديل بيانات الجدول'),
        content: SizedBox(width: 430, child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: title, decoration: const InputDecoration(labelText: 'اسم الجدول')),
          const SizedBox(height: 12), TextField(controller: description, maxLines: 3, decoration: const InputDecoration(labelText: 'الوصف')),
        ])),
        actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('حفظ'))],
      ));
      if (ok != true || !mounted) return;
      if (title.text.trim().isEmpty) {
        _showMessage('اسم الجدول مطلوب.');
      } else {
        await widget.repository.updatePlan(id: plan.id, title: title.text, description: description.text);
        await _load();
      }
    } finally {
      title.dispose();
      description.dispose();
    }
  }

  Future<void> _addDay() async {
    final controller = TextEditingController(text: 'اليوم ${(_detail?.days.length ?? 0) + 1}');
    try {
      final title = await showDialog<String>(context: context, builder: (context) => AlertDialog(
        title: const Text('إضافة يوم تدريب'),
        content: TextField(controller: controller, autofocus: true, decoration: const InputDecoration(labelText: 'اسم اليوم')),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: const Text('إضافة'))],
      ));
      if (!mounted || title == null || title.trim().isEmpty) return;
      _selectedDayId = await widget.repository.addDay(widget.planId, title);
      await _load();
    } finally {
      controller.dispose();
    }
  }

  Future<void> _editDay(PlanDay day) async {
    final title = TextEditingController(text: day.title);
    final notes = TextEditingController(text: day.notes);
    try {
      final ok = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: const Text('تعديل اليوم'),
        content: SizedBox(width: 430, child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: title, decoration: const InputDecoration(labelText: 'اسم اليوم')),
          const SizedBox(height: 12), TextField(controller: notes, maxLines: 3, decoration: const InputDecoration(labelText: 'ملاحظات اليوم')),
        ])),
        actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('حفظ'))],
      ));
      if (ok == true && mounted) {
        if (title.text.trim().isEmpty) {
          _showMessage('اسم اليوم مطلوب.');
        } else {
          await widget.repository.updateDay(dayId: day.id, title: title.text, notes: notes.text);
        }
      }
    } finally {
      title.dispose();
      notes.dispose();
    }
    if (mounted) await _load();
  }

  Future<void> _removeDay(PlanDay day) async {
    final ok = await _confirm('حذف اليوم؟', 'سيُحذف اليوم وحركاته من الجدول. الجلسات التي سُجلت سابقًا تبقى محفوظة.');
    if (ok != true) return;
    await widget.repository.deleteDay(day.id);
    if (_selectedDayId == day.id) _selectedDayId = null;
    await _load();
  }

  Future<void> _moveDay(PlanDay day, int delta) async {
    await widget.repository.moveDay(widget.planId, day.id, delta);
    await _load();
  }

  Future<void> _addExercise() async {
    final day = _selectedDay;
    if (day == null) return;
    final result = await showDialog<_ExerciseInput>(context: context, builder: (context) => const _ExerciseDialog());
    if (!mounted || result == null) return;
    await widget.repository.addPlanExercise(
      dayId: day.id, nameAr: result.nameAr, nameEn: result.nameEn,
      equipment: result.equipment, notes: result.notes,
      setCount: result.setCount, targetReps: result.targetReps,
      restSeconds: result.restSeconds, targetSeconds: result.targetSeconds,
    );
    await _load();
  }

  Future<void> _editExercise(PlanExercise exercise) async {
    final nameAr = TextEditingController(text: exercise.exerciseNameAr);
    final nameEn = TextEditingController(text: exercise.exerciseNameEn);
    final equipment = TextEditingController(text: exercise.equipment);
    final notes = TextEditingController(text: exercise.notes);
    try {
      final ok = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: const Text('تعديل الحركة داخل الخطة'),
        content: SizedBox(width: 440, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: nameAr, decoration: const InputDecoration(labelText: 'الاسم بالعربية')),
          const SizedBox(height: 10), TextField(controller: nameEn, decoration: const InputDecoration(labelText: 'الاسم بالإنجليزية')),
          const SizedBox(height: 10), TextField(controller: equipment, decoration: const InputDecoration(labelText: 'المعدات')),
          const SizedBox(height: 10), TextField(controller: notes, maxLines: 3, decoration: const InputDecoration(labelText: 'ملاحظات')),
        ]))),
        actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('حفظ'))],
      ));
      if (ok == true && mounted) {
        if (nameAr.text.trim().isEmpty) {
          _showMessage('اسم الحركة بالعربية مطلوب.');
        } else {
          await widget.repository.updatePlanExercise(exerciseId: exercise.id, nameAr: nameAr.text,
            nameEn: nameEn.text, equipment: equipment.text, notes: notes.text);
        }
      }
    } finally {
      nameAr.dispose();
      nameEn.dispose();
      equipment.dispose();
      notes.dispose();
    }
    if (mounted) await _load();
  }

  Future<void> _editSet(PlanSet set) async {
    final reps = TextEditingController(text: set.targetReps ?? '');
    final weight = TextEditingController(text: set.targetWeightKg?.toString() ?? '');
    final seconds = TextEditingController(text: set.targetSeconds?.toString() ?? '');
    final rest = TextEditingController(text: set.restSeconds.toString());
    try {
      final ok = await showDialog<bool>(context: context, builder: (context) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: Text('تعديل المجموعة ${set.order}'),
          content: SizedBox(width: 400, child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: reps, enabled: seconds.text.trim().isEmpty,
              decoration: const InputDecoration(labelText: 'التكرارات المستهدفة (مثال: 8–12)')),
            const SizedBox(height: 10),
            TextField(controller: weight, keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'الوزن المستهدف بالكيلو (اختياري)')),
            const SizedBox(height: 10),
            TextField(controller: seconds, keyboardType: TextInputType.number,
              onChanged: (_) => refresh(() {}),
              decoration: const InputDecoration(labelText: 'المدة بالثواني للحركة الثابتة (اختياري)')),
            const SizedBox(height: 10),
            TextField(controller: rest, keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'الراحة بعد المجموعة بالثواني')),
          ])),
          actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('حفظ'))],
        ),
      ));
      if (ok == true && mounted) {
        final parsedWeight = weight.text.trim().isEmpty ? null : double.tryParse(weight.text.trim());
        final parsedSeconds = seconds.text.trim().isEmpty ? null : int.tryParse(seconds.text.trim());
        final parsedRest = int.tryParse(rest.text.trim());
        if ((weight.text.trim().isNotEmpty && (parsedWeight == null || !parsedWeight.isFinite || parsedWeight < 0 || parsedWeight > 1000)) ||
            (seconds.text.trim().isNotEmpty && (parsedSeconds == null || parsedSeconds < 1 || parsedSeconds > 86400)) ||
            (parsedSeconds == null && reps.text.trim().isEmpty) ||
            parsedRest == null || parsedRest < 0 || parsedRest > 3600) {
          _showMessage('أدخل تكرارات أو مدة ثبات، وتأكد من صحة الوزن والمدة والراحة.');
        } else {
          await widget.repository.updateSet(PlanSet(
            id: set.id, exerciseId: set.exerciseId, order: set.order,
            targetReps: parsedSeconds == null && reps.text.trim().isNotEmpty ? reps.text.trim() : null,
            targetWeightKg: parsedWeight, targetSeconds: parsedSeconds,
            restSeconds: parsedRest, notes: set.notes,
          ));
        }
      }
    } finally {
      reps.dispose();
      weight.dispose();
      seconds.dispose();
      rest.dispose();
    }
    if (mounted) await _load();
  }

  Future<void> _startSession(PlanDay day) async {
    if (day.exercises.isEmpty) {
      _showMessage('أضف حركة واحدة على الأقل إلى هذا اليوم قبل بدء الجلسة.');
      return;
    }
    final sessionId = await widget.repository.startSession(widget.planId, day.id);
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SessionPage(repository: widget.repository, sessionId: sessionId)));
    if (mounted) await _load();
  }

  Future<bool?> _confirm(String title, String message) => showDialog<bool>(context: context, builder: (context) => AlertDialog(
    title: Text(title), content: Text(message),
    actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
      FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('تأكيد'))],
  ));

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final detail = _detail;
    return Scaffold(
      backgroundColor: RafiqColors.bg,
      appBar: AppBar(
        backgroundColor: Colors.white,
        title: Text(detail?.plan.title ?? 'محرر الجدول', style: const TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          if (detail != null) IconButton(tooltip: 'تعديل بيانات الجدول', onPressed: _editPlan, icon: const Icon(Icons.edit_outlined)),
          if (detail != null && !detail.plan.isActive)
            TextButton.icon(onPressed: () async { await widget.repository.activatePlan(widget.planId); await _load(); },
              icon: const Icon(Icons.check_circle_outline), label: const Text('تعيين كنشط')),
          const SizedBox(width: 10),
        ],
      ),
      body: _loading ? const Center(child: CircularProgressIndicator()) : _error != null
          ? Center(child: Text(_error!))
          : Padding(
              padding: const EdgeInsets.all(22),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  const Expanded(child: Text('أيام الجدول', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
                  OutlinedButton.icon(onPressed: _addDay, icon: const Icon(Icons.add), label: const Text('إضافة يوم')),
                ]),
                const SizedBox(height: 10),
                if (detail!.days.isEmpty)
                  const _PanelMessage(message: 'لم تضف أيامًا بعد. ابدأ بإضافة يوم تدريب، ثم أضف الحركات والمجموعات.' )
                else
                  SizedBox(height: 54, child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: detail.days.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (context, index) {
                      final day = detail.days[index];
                      return ChoiceChip(
                        label: Text(day.title), selected: day.id == _selectedDayId,
                        onSelected: (_) => setState(() => _selectedDayId = day.id),
                      );
                    },
                  )),
                const SizedBox(height: 12),
                Expanded(child: _selectedDay == null
                    ? const SizedBox.shrink()
                    : _buildDayContent(_selectedDay!)),
              ]),
            ),
    );
  }

  Widget _buildDayContent(PlanDay day) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Card(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10), child: Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(day.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          if (day.notes.isNotEmpty) Text(day.notes, style: const TextStyle(color: RafiqColors.muted, fontSize: 12)),
        ])),
        IconButton(tooltip: 'رفع اليوم', onPressed: day.order == 0 ? null : () => _moveDay(day, -1), icon: const Icon(Icons.keyboard_arrow_up)),
        IconButton(tooltip: 'خفض اليوم', onPressed: day.order >= (_detail!.days.length - 1) ? null : () => _moveDay(day, 1), icon: const Icon(Icons.keyboard_arrow_down)),
        IconButton(tooltip: 'تعديل اليوم', onPressed: () => _editDay(day), icon: const Icon(Icons.edit_outlined)),
        IconButton(tooltip: 'حذف اليوم', onPressed: () => _removeDay(day), icon: const Icon(Icons.delete_outline, color: Colors.redAccent)),
      ]))),
      const SizedBox(height: 10),
      Row(children: [
        const Expanded(child: Text('الحركات والمجموعات', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
        OutlinedButton.icon(onPressed: _addExercise, icon: const Icon(Icons.add), label: const Text('إضافة حركة')),
        const SizedBox(width: 8),
        FilledButton.icon(onPressed: () => _startSession(day), icon: const Icon(Icons.play_arrow), label: const Text('ابدأ الجلسة')),
      ]),
      const SizedBox(height: 10),
      Expanded(child: day.exercises.isEmpty
          ? const _PanelMessage(message: 'لا توجد حركات في هذا اليوم. أضف الحركة يدويًا إلى هذه الخطة. الإدخال اليدوي لا يعني اعتمادها في مكتبة التمارين.')
          : ListView.separated(
              itemCount: day.exercises.length,
              separatorBuilder: (_, __) => const SizedBox(height: 9),
              itemBuilder: (context, index) => _ExerciseCard(
                exercise: day.exercises[index], isFirst: index == 0, isLast: index == day.exercises.length - 1,
                onEdit: () => _editExercise(day.exercises[index]),
                onMoveUp: () => widget.repository.movePlanExercise(day.id, day.exercises[index].id, -1).then((_) => _load()),
                onMoveDown: () => widget.repository.movePlanExercise(day.id, day.exercises[index].id, 1).then((_) => _load()),
                onDelete: () async { final yes = await _confirm('حذف الحركة من اليوم؟', 'لن يتغير أي سجل جلسة سابق.'); if (yes == true) { await widget.repository.deletePlanExercise(day.exercises[index].id); await _load(); } },
                onEditSet: _editSet,
                onDeleteSet: (set) async { await widget.repository.deleteSet(set.id); await _load(); },
                onAddSet: () async {
                  final sets = day.exercises[index].sets;
                  final template = sets.isEmpty ? null : sets.last;
                  await widget.repository.addSet(
                    day.exercises[index].id,
                    targetReps: template?.targetReps ?? (template == null ? '8–12' : null),
                    targetSeconds: template?.targetSeconds,
                    restSeconds: template?.restSeconds ?? 60,
                  );
                  await _load();
                },
              ),
            )),
    ]);
  }
}

class _ExerciseCard extends StatelessWidget {
  const _ExerciseCard({
    required this.exercise, required this.isFirst, required this.isLast,
    required this.onEdit, required this.onMoveUp, required this.onMoveDown,
    required this.onDelete, required this.onEditSet, required this.onDeleteSet,
    required this.onAddSet,
  });
  final PlanExercise exercise;
  final bool isFirst, isLast;
  final VoidCallback onEdit, onMoveUp, onMoveDown, onDelete, onAddSet;
  final ValueChanged<PlanSet> onEditSet, onDeleteSet;

  @override
  Widget build(BuildContext context) => Card(child: Padding(padding: const EdgeInsets.all(15), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Row(children: [
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(exercise.exerciseNameAr, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
        if (exercise.exerciseNameEn.isNotEmpty || exercise.equipment.isNotEmpty)
          Text([exercise.exerciseNameEn, exercise.equipment].where((v) => v.isNotEmpty).join(' • '), style: const TextStyle(color: RafiqColors.muted, fontSize: 11)),
      ])),
      IconButton(tooltip: 'رفع الحركة', onPressed: isFirst ? null : onMoveUp, icon: const Icon(Icons.keyboard_arrow_up)),
      IconButton(tooltip: 'خفض الحركة', onPressed: isLast ? null : onMoveDown, icon: const Icon(Icons.keyboard_arrow_down)),
      IconButton(tooltip: 'تعديل الحركة', onPressed: onEdit, icon: const Icon(Icons.edit_outlined)),
      IconButton(tooltip: 'حذف الحركة', onPressed: onDelete, icon: const Icon(Icons.delete_outline, color: Colors.redAccent)),
    ]),
    if (exercise.notes.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(exercise.notes, style: const TextStyle(color: RafiqColors.muted, fontSize: 12))),
    const SizedBox(height: 8),
    Row(children: [const Expanded(child: Text('المجموعات المستهدفة', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12))),
      TextButton.icon(onPressed: onAddSet, icon: const Icon(Icons.add, size: 16), label: const Text('مجموعة'))]),
    if (exercise.sets.isEmpty) const Text('لم تُضف مجموعات لهذه الحركة.', style: TextStyle(color: RafiqColors.muted, fontSize: 12)),
    for (final set in exercise.sets) Container(
      margin: const EdgeInsets.only(top: 5), padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(color: const Color(0xFFF5F8FD), borderRadius: BorderRadius.circular(9)),
      child: Row(children: [
        Text('مجموعة ${set.order}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
        const SizedBox(width: 13),
        Expanded(child: Text(_setSummary(set), style: const TextStyle(color: RafiqColors.muted, fontSize: 11))),
        IconButton(visualDensity: VisualDensity.compact, tooltip: 'تعديل', onPressed: () => onEditSet(set), icon: const Icon(Icons.edit, size: 16)),
        IconButton(visualDensity: VisualDensity.compact, tooltip: 'حذف المجموعة', onPressed: () => onDeleteSet(set), icon: const Icon(Icons.close, size: 16)),
      ]),
    ),
  ])));

  String _setSummary(PlanSet set) {
    final parts = <String>[];
    if (set.targetReps != null && set.targetReps!.isNotEmpty) parts.add('${set.targetReps} تكرار');
    if (set.targetSeconds != null) parts.add('${set.targetSeconds} ثانية');
    if (set.targetWeightKg != null) parts.add('${set.targetWeightKg} كجم');
    parts.add('راحة ${set.restSeconds} ث');
    return parts.join(' • ');
  }
}

class _ExerciseInput {
  const _ExerciseInput({required this.nameAr, required this.nameEn, required this.equipment,
    required this.notes, required this.setCount, required this.targetReps, required this.restSeconds, this.targetSeconds});
  final String nameAr, nameEn, equipment, notes, targetReps;
  final int setCount, restSeconds;
  final int? targetSeconds;
}

class _ExerciseDialog extends StatefulWidget {
  const _ExerciseDialog();
  @override
  State<_ExerciseDialog> createState() => _ExerciseDialogState();
}

class _ExerciseDialogState extends State<_ExerciseDialog> {
  final _nameAr = TextEditingController();
  final _nameEn = TextEditingController();
  final _equipment = TextEditingController();
  final _notes = TextEditingController();
  final _sets = TextEditingController(text: '3');
  final _reps = TextEditingController(text: '8–12');
  final _rest = TextEditingController(text: '60');
  final _seconds = TextEditingController();
  String? _error;

  @override
  void dispose() { _nameAr.dispose(); _nameEn.dispose(); _equipment.dispose(); _notes.dispose(); _sets.dispose(); _reps.dispose(); _rest.dispose(); _seconds.dispose(); super.dispose(); }

  void _submit() {
    final sets = int.tryParse(_sets.text.trim());
    final rest = int.tryParse(_rest.text.trim());
    final seconds = _seconds.text.trim().isEmpty ? null : int.tryParse(_seconds.text.trim());
    if (_nameAr.text.trim().isEmpty || sets == null || sets < 1 || sets > 20 || rest == null || rest < 0 || rest > 3600 || (_seconds.text.trim().isNotEmpty && (seconds == null || seconds < 1 || seconds > 86400)) || (seconds == null && _reps.text.trim().isEmpty)) {
      setState(() => _error = 'أدخل اسم الحركة، وحدد التكرارات أو مدة الثبات، وعدد المجموعات والراحة بشكل صحيح.');
      return;
    }
    Navigator.pop(context, _ExerciseInput(nameAr: _nameAr.text, nameEn: _nameEn.text,
      equipment: _equipment.text, notes: _notes.text, setCount: sets,
      targetReps: seconds == null ? _reps.text : '', restSeconds: rest, targetSeconds: seconds));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('إضافة حركة إلى اليوم'),
    content: SizedBox(width: 480, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      const Text('هذا إدخال خاص بالخطة فقط، ولا يضيف الحركة إلى المكتبة المعتمدة.', style: TextStyle(color: RafiqColors.muted, fontSize: 12)),
      const SizedBox(height: 10),
      TextField(controller: _nameAr, autofocus: true, decoration: const InputDecoration(labelText: 'اسم الحركة بالعربية *')),
      const SizedBox(height: 9), TextField(controller: _nameEn, decoration: const InputDecoration(labelText: 'الاسم بالإنجليزية')),
      const SizedBox(height: 9), TextField(controller: _equipment, decoration: const InputDecoration(labelText: 'المعدات')),
      const SizedBox(height: 9), TextField(controller: _notes, maxLines: 2, decoration: const InputDecoration(labelText: 'ملاحظات')),
      const Divider(height: 24),
      Row(children: [Expanded(child: TextField(controller: _sets, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'عدد المجموعات'))), const SizedBox(width: 9), Expanded(child: TextField(controller: _reps, enabled: _seconds.text.trim().isEmpty, decoration: const InputDecoration(labelText: 'التكرارات (للحركات المتكررة)')))]),
      const SizedBox(height: 9),
      Row(children: [Expanded(child: TextField(controller: _rest, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'الراحة (ثانية)'))), const SizedBox(width: 9), Expanded(child: TextField(controller: _seconds, keyboardType: TextInputType.number, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'مدة الثبات بالثواني (اختياري)')))]),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: const TextStyle(color: Colors.red))),
    ]))),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')), FilledButton(onPressed: _submit, child: const Text('إضافة الحركة'))],
  );
}

class _PanelMessage extends StatelessWidget {
  const _PanelMessage({required this.message});
  final String message;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(color: Colors.white, border: Border.all(color: RafiqColors.line), borderRadius: BorderRadius.circular(13)),
    child: Text(message, textAlign: TextAlign.center, style: const TextStyle(color: RafiqColors.muted, height: 1.7)),
  );
}
