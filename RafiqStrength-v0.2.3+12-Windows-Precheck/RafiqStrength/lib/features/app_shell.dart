import 'dart:io';

import 'package:crypto/crypto.dart';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../app/theme/rafiq_colors.dart';
import '../data/workout_repository.dart';
import '../models/workout_models.dart';
import 'plan_editor_page.dart';
import 'session_page.dart';

class RafiqAppShell extends StatefulWidget {
  const RafiqAppShell({super.key, required this.repository});
  final WorkoutRepository repository;

  @override
  State<RafiqAppShell> createState() => _RafiqAppShellState();
}

class _RafiqAppShellState extends State<RafiqAppShell> {
  String _selected = 'home';

  static const _destinations = <_Destination>[
    _Destination('home', 'الرئيسية', Icons.home_outlined),
    _Destination('plans', 'جداول التمرين', Icons.view_week_outlined),
    _Destination('library', 'مكتبة التمارين', Icons.fitness_center),
    _Destination('sessions', 'جلسات التمرين', Icons.timer_outlined),
    _Destination('anatomy', 'خريطة العضلات', Icons.accessibility_new),
    _Destination('records', 'السجلات الشخصية', Icons.article_outlined),
    _Destination('backup', 'النسخ الاحتياطي', Icons.backup_outlined),
    _Destination('settings', 'الإعدادات', Icons.settings_outlined),
  ];

  String get _title => _destinations.firstWhere((item) => item.id == _selected).title;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final sidebarWidth = constraints.maxWidth < 1080 ? 205.0 : 248.0;
            return Row(
              textDirection: TextDirection.ltr,
              children: [
                SizedBox(
                  width: sidebarWidth,
                  child: _Sidebar(
                    selected: _selected,
                    destinations: _destinations,
                    onSelect: (value) => setState(() => _selected = value),
                  ),
                ),
                Expanded(
                  child: Directionality(
                    textDirection: TextDirection.rtl,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _PageHeader(title: _title),
                        Expanded(child: _buildPage()),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildPage() {
    switch (_selected) {
      case 'home':
        return _HomePage(repository: widget.repository, onOpenPlans: () => setState(() => _selected = 'plans'));
      case 'plans':
        return _PlansPage(repository: widget.repository);
      case 'library':
        return _LibraryPage(repository: widget.repository);
      case 'sessions':
        return _SessionsPage(repository: widget.repository);
      case 'anatomy':
        return const _HonestPlaceholder(
          title: 'خريطة العضلات',
          message: 'تظل الخريطة غير مفعّلة حتى تكتمل مراجعة الرسم التشريحي وربط المناطق بمعرّفات عضلية صحيحة. لم نلوّن أو نعتمد الرسم المفاهيمي على أنه مرجع تشريحي.',
        );
      case 'records':
        return const _HonestPlaceholder(
          title: 'السجلات الشخصية',
          message: 'تظهر السجلات التي تدخلها يدويًا فقط. لا توجد درجات أو نسب تقدم أو أحكام آلية على الأداء البدني.',
        );
      case 'backup':
        return _BackupPage(repository: widget.repository);
      case 'settings':
        return const _HonestPlaceholder(
          title: 'الإعدادات',
          message: 'الإعدادات المحلية الأساسية قيد الاستكمال. قاعدة البيانات تحفظ داخل مجلد بيانات التطبيق، ولا ترسل بياناتك إلى أي خدمة خارجية.',
        );
      default:
        return const SizedBox.shrink();
    }
  }
}

class _Destination {
  const _Destination(this.id, this.title, this.icon);
  final String id;
  final String title;
  final IconData icon;
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.selected, required this.destinations, required this.onSelect});
  final String selected;
  final List<_Destination> destinations;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: RafiqColors.navy,
      padding: const EdgeInsets.fromLTRB(12, 20, 12, 14),
      child: Column(
        children: [
          Row(
            textDirection: TextDirection.rtl,
            children: [
              Container(
                width: 38, height: 38,
                decoration: BoxDecoration(color: RafiqColors.blue, borderRadius: BorderRadius.circular(11)),
                child: const Icon(Icons.fitness_center, color: Colors.white),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text('رفيق القوة', textAlign: TextAlign.right,
                    style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
              ),
            ],
          ),
          const SizedBox(height: 30),
          for (final item in destinations) ...[
            _NavigationItem(
              destination: item,
              active: selected == item.id,
              onTap: () => onSelect(item.id),
            ),
            const SizedBox(height: 5),
          ],
          const Spacer(),
          const Divider(color: Color(0x334B6689)),
          const Text('محلي • دون حساب أو مزامنة',
              textAlign: TextAlign.center,
              style: TextStyle(color: Color(0xFFAEBBD0), fontSize: 10)),
        ],
      ),
    );
  }
}

class _NavigationItem extends StatelessWidget {
  const _NavigationItem({required this.destination, required this.active, required this.onTap});
  final _Destination destination;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active ? const Color(0xFF24476F) : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 11),
          child: Row(
            textDirection: TextDirection.rtl,
            children: [
              Icon(destination.icon, size: 19, color: active ? Colors.white : const Color(0xFFB5C2D6)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(destination.title, textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 12.5, color: active ? Colors.white : const Color(0xFFD4DDEC),
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PageHeader extends StatelessWidget {
  const _PageHeader({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 72,
      padding: const EdgeInsets.symmetric(horizontal: 26),
      decoration: const BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(color: RafiqColors.line))),
      child: Row(
        children: [
          Text(title, style: const TextStyle(color: RafiqColors.ink, fontSize: 20, fontWeight: FontWeight.w800)),
          const Spacer(),
          const Icon(Icons.storage_outlined, size: 16, color: RafiqColors.muted),
          const SizedBox(width: 6),
          const Text('حفظ محلي', style: TextStyle(color: RafiqColors.muted, fontSize: 12)),
        ],
      ),
    );
  }
}

class _PageBody extends StatelessWidget {
  const _PageBody({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(24),
        child: Align(alignment: Alignment.topCenter, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1160), child: child)),
      );
}

class _HomePage extends StatelessWidget {
  const _HomePage({required this.repository, required this.onOpenPlans});
  final WorkoutRepository repository;
  final VoidCallback onOpenPlans;

  @override
  Widget build(BuildContext context) {
    return _PageBody(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 9),
          const Text('مساحة تنظيم تدريبك', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: RafiqColors.ink)),
          const SizedBox(height: 6),
          const Text('أنشئ جدولك، رتّب أيامه، ثم سجّل ما نفذته داخل كل جلسة.', style: TextStyle(color: RafiqColors.muted)),
          const SizedBox(height: 22),
          Card(child: Padding(
            padding: const EdgeInsets.all(22),
            child: Row(
              children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: const [
                  Text('ابدأ من جدول التمرين', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  SizedBox(height: 6),
                  Text('خطط لأيامك وحركاتك ومجموعاتك المستهدفة دون ملء بيانات افتراضية.', style: TextStyle(color: RafiqColors.muted)),
                ])),
                const SizedBox(width: 16),
                FilledButton.icon(onPressed: onOpenPlans, icon: const Icon(Icons.arrow_back), label: const Text('فتح الجداول')),
              ],
            ),
          )),
          const SizedBox(height: 18),
          const Text('خططك المحفوظة', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          FutureBuilder<List<WorkoutPlan>>(
            future: repository.listPlans(),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) return const LinearProgressIndicator();
              final plans = snapshot.data ?? const <WorkoutPlan>[];
              if (plans.isEmpty) return const _EmptyPanel(message: 'لا توجد خطة محفوظة بعد. ابدأ بإنشاء جدولك الأول.');
              return Column(children: plans.take(4).map((plan) => ListTile(
                tileColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: RafiqColors.line)),
                leading: Icon(plan.isActive ? Icons.check_circle : Icons.calendar_today, color: plan.isActive ? RafiqColors.blue : RafiqColors.muted),
                title: Text(plan.title), subtitle: Text(plan.isActive ? 'الخطة النشطة' : 'خطة محفوظة'),
                trailing: const Icon(Icons.chevron_left),
                onTap: onOpenPlans,
              )).toList());
            },
          ),
        ],
      ),
    );
  }
}

class _PlansPage extends StatefulWidget {
  const _PlansPage({required this.repository});
  final WorkoutRepository repository;
  @override
  State<_PlansPage> createState() => _PlansPageState();
}

class _PlansPageState extends State<_PlansPage> {
  late Future<List<WorkoutPlan>> _future;
  @override
  void initState() { super.initState(); _reload(); }
  void _reload() => _future = widget.repository.listPlans();

  Future<void> _createPlan() async {
    final title = TextEditingController();
    final description = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('إنشاء جدول جديد'),
      content: SizedBox(width: 420, child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: title, autofocus: true, decoration: const InputDecoration(labelText: 'اسم الجدول')),
        const SizedBox(height: 12),
        TextField(controller: description, maxLines: 3, decoration: const InputDecoration(labelText: 'وصف اختياري')),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('إنشاء'))],
    ));
    try {
      if (ok == true) {
        if (title.text.trim().isEmpty) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('اسم الجدول مطلوب.')),
            );
          }
        } else {
          final id = await widget.repository.createPlan(
            title: title.text, description: description.text,
          );
          if (!mounted) return;
          await _openEditor(id);
        }
      }
    } finally {
      title.dispose();
      description.dispose();
    }
    if (mounted) setState(_reload);
  }

  Future<void> _openEditor(String id) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PlanEditorPage(repository: widget.repository, planId: id)));
    if (mounted) setState(_reload);
  }

  Future<void> _planMenu(WorkoutPlan plan, String action) async {
    if (action == 'active') await widget.repository.activatePlan(plan.id);
    if (action == 'duplicate') await widget.repository.duplicatePlan(plan.id);
    if (action == 'delete') {
      final confirm = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: const Text('حذف الجدول؟'),
        content: const Text('سيُحذف تصميم الجدول وأيامه فقط. تبقى الجلسات السابقة محفوظة بأسماء التمارين كما سُجلت وقتها.'),
        actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('حذف'))],
      ));
      if (confirm == true) await widget.repository.deletePlan(plan.id);
    }
    if (mounted) setState(_reload);
  }

  @override
  Widget build(BuildContext context) {
    return _PageBody(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('جداول التدريب', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
        SizedBox(height: 5), Text('كل جدول يحتفظ بأيامه وترتيب حركاته ومجموعاته المستهدفة.', style: TextStyle(color: RafiqColors.muted)),
      ])), FilledButton.icon(onPressed: _createPlan, icon: const Icon(Icons.add), label: const Text('جدول جديد'))]),
      const SizedBox(height: 18),
      Expanded(child: FutureBuilder<List<WorkoutPlan>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
          if (snapshot.hasError) return _EmptyPanel(message: 'تعذر تحميل الجداول: ${snapshot.error}');
          final plans = snapshot.data ?? const <WorkoutPlan>[];
          if (plans.isEmpty) return const _EmptyPanel(message: 'لا توجد جداول بعد. اضغط «جدول جديد» لإنشاء أول خطة.');
          return ListView.separated(
            itemCount: plans.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final plan = plans[index];
              return Card(child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                leading: CircleAvatar(backgroundColor: const Color(0xFFEAF1FC), child: Icon(plan.isActive ? Icons.check : Icons.calendar_month, color: RafiqColors.blue)),
                title: Row(children: [Flexible(child: Text(plan.title, style: const TextStyle(fontWeight: FontWeight.w800))), if (plan.isActive) ...[const SizedBox(width: 9), const _StatusTag(text: 'نشط')]]),
                subtitle: Text(plan.description.isEmpty ? 'لا يوجد وصف' : plan.description, maxLines: 2, overflow: TextOverflow.ellipsis),
                trailing: PopupMenuButton<String>(
                  onSelected: (value) => _planMenu(plan, value),
                  itemBuilder: (_) => [
                    if (!plan.isActive) const PopupMenuItem(value: 'active', child: Text('تعيين كجدول نشط')),
                    const PopupMenuItem(value: 'duplicate', child: Text('نسخ الجدول')),
                    const PopupMenuItem(value: 'delete', child: Text('حذف الجدول')),
                  ],
                ),
                onTap: () => _openEditor(plan.id),
              ));
            },
          );
        },
      )),
    ]));
  }
}

class _LibraryPage extends StatefulWidget {
  const _LibraryPage({required this.repository});
  final WorkoutRepository repository;
  @override
  State<_LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<_LibraryPage> {
  final _search = TextEditingController();
  Future<List<Map<String, Object?>>> _load() => widget.repository.db.query(
    'exercises', where: "review_status = 'approved_library' AND (name_ar LIKE ? OR name_en LIKE ?)",
    whereArgs: ['%${_search.text.trim()}%', '%${_search.text.trim()}%'], orderBy: 'name_ar COLLATE NOCASE',
  );
  @override
  void dispose() { _search.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => _PageBody(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    const Text('التمارين المعتمدة فقط تظهر هنا', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
    const SizedBox(height: 6),
    const Text('لا نعرض سجلات المرشحين أو الرسومات المفاهيمية كأنها تعليمات تمارين معتمدة.', style: TextStyle(color: RafiqColors.muted)),
    const SizedBox(height: 14),
    TextField(controller: _search, onChanged: (_) => setState(() {}), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'ابحث باسم التمرين')),
    const SizedBox(height: 14),
    Expanded(child: FutureBuilder<List<Map<String, Object?>>>(future: _load(), builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
      final rows = snapshot.data ?? const <Map<String, Object?>>[];
      if (rows.isEmpty) return const _EmptyPanel(message: 'لا توجد تمارين معتمدة في قاعدة البيانات حاليًا. لن نملأ المكتبة بأسماء أو تعليمات غير مراجعة لمجرد زيادة العدد.');
      return ListView.separated(itemCount: rows.length, separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (context, index) => Card(child: ListTile(title: Text(rows[index]['name_ar'] as String), subtitle: Text(rows[index]['name_en'] as String? ?? ''))));
    })),
  ]));
}

class _SessionsPage extends StatefulWidget {
  const _SessionsPage({required this.repository});
  final WorkoutRepository repository;
  @override
  State<_SessionsPage> createState() => _SessionsPageState();
}

class _SessionsPageState extends State<_SessionsPage> {
  late Future<List<Map<String, Object?>>> _future;
  @override
  void initState() { super.initState(); _reload(); }
  void _reload() => _future = widget.repository.db.query('workout_sessions', orderBy: 'started_at DESC');
  @override
  Widget build(BuildContext context) => _PageBody(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    const Text('سجل الجلسات', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
    const SizedBox(height: 5),
    const Text('يعرض ما تم تسجيله يدويًا فقط، دون درجات أو أحكام على أدائك.', style: TextStyle(color: RafiqColors.muted)),
    const SizedBox(height: 14),
    Expanded(child: FutureBuilder<List<Map<String, Object?>>>(future: _future, builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
      final rows = snapshot.data ?? const <Map<String, Object?>>[];
      if (rows.isEmpty) return const _EmptyPanel(message: 'لا توجد جلسات محفوظة بعد. يمكنك بدء جلسة من داخل محرر أحد أيام الجدول.');
      return ListView.separated(itemCount: rows.length, separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final row = rows[index];
          final completed = row['status'] == 'completed';
          return Card(child: ListTile(
            leading: Icon(completed ? Icons.check_circle_outline : Icons.play_circle_outline, color: RafiqColors.blue),
            title: Text('${row['plan_title_snapshot']} — ${row['day_title_snapshot']}'),
            subtitle: Text('${row['started_at']}  •  ${completed ? 'مكتملة' : 'قيد التنفيذ'}'),
            onTap: () async {
              await Navigator.of(context).push<void>(MaterialPageRoute<void>(
                builder: (_) => SessionPage(
                  repository: widget.repository,
                  sessionId: row['id'] as String,
                ),
              ));
              if (mounted) setState(_reload);
            },
          ));
        });
    })),
  ]));
}

class _BackupPage extends StatefulWidget {
  const _BackupPage({required this.repository});
  final WorkoutRepository repository;
  @override
  State<_BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<_BackupPage> {
  String? _message;
  bool _busy = false;
  Future<void> _makeBackup() async {
    setState(() { _busy = true; _message = null; });
    try {
      final result = await widget.repository.db.rawQuery('PRAGMA integrity_check');
      if (result.isEmpty || !result.every((row) => row.values.first.toString() == 'ok')) {
        throw StateError('فشل فحص سلامة قاعدة البيانات؛ لم يتم إنشاء نسخة.');
      }
      final checkpointRows = await widget.repository.db.rawQuery('PRAGMA wal_checkpoint(FULL)');
      if (checkpointRows.isEmpty ||
          ((checkpointRows.first['busy'] as num?)?.toInt() ?? 1) != 0) {
        throw StateError('تعذر تفريغ سجل WAL بالكامل؛ لم يتم نسخ قاعدة غير مكتملة.');
      }
      final logFrames = (checkpointRows.first['log'] as num?)?.toInt() ?? -1;
      final checkpointedFrames = (checkpointRows.first['checkpointed'] as num?)?.toInt() ?? -1;
      if (logFrames >= 0 && checkpointedFrames >= 0 && logFrames != checkpointedFrames) {
        throw StateError('لم تكتمل كتابة سجل WAL إلى ملف قاعدة البيانات؛ أعد المحاولة.');
      }
      final dbPathRows = await widget.repository.db.rawQuery('PRAGMA database_list');
      final sourcePath = dbPathRows.firstWhere((r) => r['name'] == 'main')['file'] as String;
      final source = File(sourcePath);
      final support = await getApplicationSupportDirectory();
      final backupDir = Directory('${support.path}${Platform.pathSeparator}RafiqStrength${Platform.pathSeparator}backups');
      await backupDir.create(recursive: true);
      final name = 'rafiq_backup_${DateTime.now().toIso8601String().replaceAll(':', '-').replaceAll('.', '-')}.sqlite3';
      final destination = File('${backupDir.path}${Platform.pathSeparator}$name');
      final temporary = File('${destination.path}.tmp');
      try {
        await source.copy(temporary.path);
        final backupHash = await sha256.bind(temporary.openRead()).first;
        Database? verification;
        try {
          verification = await databaseFactoryFfi.openDatabase(
            temporary.path,
            options: OpenDatabaseOptions(readOnly: true),
          );
          final backupCheck = await verification.rawQuery('PRAGMA integrity_check');
          final backupHealthy = backupCheck.isNotEmpty &&
              backupCheck.every((row) => row.values.first.toString() == 'ok');
          if (!backupHealthy) {
            throw StateError('النسخة المؤقتة لم تجتز فحص سلامة SQLite.');
          }
        } finally {
          await verification?.close();
        }
        await temporary.rename(destination.path);
        await File('${destination.path}.sha256').writeAsString(
          '${backupHash.toString()}  $name${Platform.lineTerminator}',
          flush: true,
        );
        await widget.repository.db.insert('backup_records', {
          'id': newLocalId(), 'file_path': destination.path, 'created_at': localTimestamp(),
          'size_bytes': await destination.length(), 'sha256': backupHash.toString(), 'status': 'verified_created',
          'notes': 'نسخة محلية اجتازت integrity_check وحُفظت مع SHA-256.',
        });
      } catch (_) {
        if (await temporary.exists()) await temporary.delete();
        rethrow;
      }
      _message = 'تم إنشاء نسخة محلية والتحقق منها: ${destination.path}';
    } catch (error) {
      _message = 'تعذر إنشاء النسخة: $error';
    }
    if (mounted) setState(() => _busy = false);
  }
  @override
  Widget build(BuildContext context) => _PageBody(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    const Text('النسخ الاحتياطي', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
    const SizedBox(height: 7),
    const Text('تنشأ النسخة بعد فحص SQLite وتفريغ سجل WAL. لا تُفعّل الاستعادة حتى يكتمل اختبار staging والتحقق.', style: TextStyle(color: RafiqColors.muted)),
    const SizedBox(height: 16),
    Card(child: Padding(padding: const EdgeInsets.all(20), child: Row(children: [
      const Icon(Icons.verified_user_outlined, size: 30, color: RafiqColors.blue), const SizedBox(width: 14),
      const Expanded(child: Text('نسخة احتياطية لقاعدة البيانات الحالية فقط. لا تحذف أو تستبدل البيانات الحالية.', style: TextStyle(fontWeight: FontWeight.w600))),
      FilledButton.icon(onPressed: _busy ? null : _makeBackup, icon: const Icon(Icons.save_alt), label: Text(_busy ? 'جارٍ الفحص…' : 'نسخ احتياطي الآن')),
    ]))),
    if (_message != null) ...[const SizedBox(height: 12), SelectableText(_message!, style: const TextStyle(color: RafiqColors.ink))],
  ]));
}

class _HonestPlaceholder extends StatelessWidget {
  const _HonestPlaceholder({required this.title, required this.message});
  final String title;
  final String message;
  @override
  Widget build(BuildContext context) => _PageBody(child: Card(child: Padding(padding: const EdgeInsets.all(22), child: Column(
    crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 19)),
      const SizedBox(height: 10), Text(message, style: const TextStyle(color: RafiqColors.muted, height: 1.7)),
    ],
  ))));
}

class _EmptyPanel extends StatelessWidget {
  const _EmptyPanel({required this.message});
  final String message;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(color: Colors.white, border: Border.all(color: RafiqColors.line), borderRadius: BorderRadius.circular(14)),
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      const Icon(Icons.inbox_outlined, color: RafiqColors.muted, size: 30), const SizedBox(height: 10),
      Text(message, textAlign: TextAlign.center, style: const TextStyle(color: RafiqColors.muted, height: 1.7)),
    ]),
  );
}

class _StatusTag extends StatelessWidget {
  const _StatusTag({required this.text});
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(color: const Color(0xFFEAF1FC), borderRadius: BorderRadius.circular(20)),
    child: Text(text, style: const TextStyle(color: RafiqColors.blue, fontSize: 11, fontWeight: FontWeight.w700)),
  );
}
