# نموذج البيانات

| المجموعة | الجداول | المسؤولية |
|---|---|---|
| ملف المستخدم | `user_profile` | إعدادات محلية اختيارية فقط دون بيانات افتراضية |
| التشريح | `regions`, `muscle_groups`, `muscles`, `exercise_muscles` | تصنيف هرمي وأدوار العضلات |
| المكتبة والمصادر | `exercises`, `exercise_sources`, `exercise_media` | التمرين ومصدره ووسائطه وحالة المراجعة |
| الخطط | `workout_plans`, `workout_days`, `plan_exercises`, `planned_sets` | التصميم المستهدف للتمرين |
| الجلسات | `workout_sessions`, `session_exercises`, `session_sets` | المنفذ فعليًا مع Snapshot تاريخي |
| اليوم والتنظيم | `day_tasks`, `habits`, `habit_entries`, `journal_entries`, `focus_sessions` | مهام وعادات ومذكرات ومؤقت تركيز |
| السجلات المساندة | `sleep_logs`, `energy_logs`, `nutrition_logs`, `body_measurements`, `monthly_reviews` | إدخال اختياري يدوي |
| التشغيل المحلي | `app_settings`, `backup_records`, `export_records` | الإعداد والنسخ وسجل التصدير |

## الفصل بين المخطط والمنفذ

- الهدف المخطط يخزن في `planned_sets`.
- ما نُفذ يخزن في `session_sets`.
- `session_exercises.exercise_name_snapshot` و`workout_sessions.*_snapshot` يحفظان الاسم وقت الجلسة.
- حذف خطة يحذف أيامها وعناصرها المخططة، لكنه لا يحذف جلسات سابقة؛ مراجعها تصبح null مع بقاء Snapshot.
- القياسات اختيارية ولا تفرض على المستخدم.

## أمان العلاقات

- حذف يوم أو حركة من الخطة يحذف المكونات التابعة للخطة فقط.
- حذف تمرين من قاموس المكتبة لا يغير اسم Snapshot المخزن في الجلسة.
- كل علاقة حذف موضحة صراحة بـ `ON DELETE`.
- الزمن يسجل كسلسلة ISO-8601 محلية مع offset الذي يوفره النظام.
