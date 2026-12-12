# الأصول الأصلية ومصادرها

المجلد المرجعي في المستودع:

`رفيق_القوة_GDD_مدقق_ومحدث_v0.7/RafiqStrength_GDD_v0.7`

- [معرض الأصول الأصلي](https://github.com/bottestprog-design/import/blob/main/%D8%B1%D9%81%D9%8A%D9%82_%D8%A7%D9%84%D9%82%D9%88%D8%A9_GDD_%D9%85%D8%AF%D9%82%D9%82_%D9%88%D9%85%D8%AD%D8%AF%D8%AB_v0.7/RafiqStrength_GDD_v0.7/ASSET_GALLERY.html)
- [قرار أصول الحركة والشخصية](https://github.com/bottestprog-design/import/blob/main/%D8%B1%D9%81%D9%8A%D9%82_%D8%A7%D9%84%D9%82%D9%88%D8%A9_GDD_%D9%85%D8%AF%D9%82%D9%82_%D9%88%D9%85%D8%AD%D8%AF%D8%AB_v0.7/RafiqStrength_GDD_v0.7/ANIMATION_ASSET_DECISION_AR.md)
- [جذر المستودع](https://github.com/bottestprog-design/import)

## أصول v0.3 الأولية

توجد رسومات `wall_pushup.png`, `floor_pushup.png`, `knee_pushup.png`, `bodyweight_squat.png`, `glute_bridge.png`, `dead_bug.png` وأيقونة `rafiq.ico`. كل هذه الأصول موصوفة في المعرض بأنها أولية وتحتاج مراجعة تقنية الحركة؛ لا تعرض كوسائط معتمدة تلقائيًا.

## أصول مفاهيمية مولدة

توجد خريطة تشريحية مفاهيمية، لوحات تمارين، ولوحات UI. لا تستخدم خريطة العضلات قبل تدقيق التشريح والـmapping. صور الواجهات تصورات وليست شاشات منفذة، وأرقامها افتراضية.

## الاستعادة

`tool/restore_original_assets.ps1` يستعيد الأصول المحددة داخل مجلد `assets/reference` في المشروع. يتحقق من Git blob SHA-1، لا يعيد ضغط أو يعدل أي صورة، ولا يستبدل ملفًا موجودًا إذا كانت بصمته مختلفة. هذه البصمات هي Git blob SHA-1 وليست SHA-256 للملف الخام.
