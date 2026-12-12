import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'app/theme/rafiq_colors.dart';
import 'data/app_database.dart';
import 'data/workout_repository.dart';
import 'features/app_shell.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  String? smokeSupportPath;
  final smokeIndex = args.indexOf('--smoke-test');
  if (smokeIndex >= 0) {
    if (smokeIndex + 1 >= args.length || args[smokeIndex + 1].trim().isEmpty) {
      stderr.writeln('Missing smoke-test data directory argument.');
      exitCode = 2;
      return;
    }
    smokeSupportPath = args[smokeIndex + 1];
    try {
      await AppDatabase.prepareSmokeTestCopy(smokeSupportPath);
      final database = await AppDatabase.open(supportDirectoryOverride: smokeSupportPath);
      await database.db.rawQuery('SELECT 1');
      stdout.writeln('RAFIQ_SMOKE_DATABASE_OK');
    } catch (error, stack) {
      stderr.writeln('RAFIQ_SMOKE_DATABASE_FAILED: $error');
      stderr.writeln(stack);
      exitCode = 1;
      return;
    }
  }
  runApp(RafiqBootstrap(supportDirectoryOverride: smokeSupportPath));
}

class RafiqBootstrap extends StatefulWidget {
  const RafiqBootstrap({super.key, this.supportDirectoryOverride});
  final String? supportDirectoryOverride;

  @override
  State<RafiqBootstrap> createState() => _RafiqBootstrapState();
}

class _RafiqBootstrapState extends State<RafiqBootstrap> {
  late Future<AppDatabase> _opening;

  @override
  void initState() {
    super.initState();
    _opening = AppDatabase.open(supportDirectoryOverride: widget.supportDirectoryOverride);
  }

  void _retry() {
    setState(() => _opening = AppDatabase.open(supportDirectoryOverride: widget.supportDirectoryOverride));
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'رفيق القوة',
      debugShowCheckedModeBanner: false,
      theme: buildRafiqTheme(),
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: FutureBuilder<AppDatabase>(
          future: _opening,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            }
            if (snapshot.hasError || !snapshot.hasData) {
              return _StartupError(
                message: snapshot.error?.toString() ?? 'تعذر فتح قاعدة البيانات المحلية.',
                onRetry: _retry,
              );
            }
            final repository = WorkoutRepository(snapshot.data!.db);
            return RafiqAppShell(repository: repository);
          },
        ),
      ),
    );
  }
}

class _StartupError extends StatelessWidget {
  const _StartupError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.storage_outlined, size: 38, color: RafiqColors.blue),
                  const SizedBox(height: 12),
                  const Text(
                    'تعذر فتح بيانات رفيق القوة',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'لم يتم حذف أو استبدال أي ملف. تحقق من صلاحية مجلد بيانات المستخدم ثم أعد المحاولة.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: RafiqColors.muted, height: 1.6),
                  ),
                  const SizedBox(height: 10),
                  SelectableText(message, textAlign: TextAlign.left),
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh),
                    label: const Text('إعادة المحاولة'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
