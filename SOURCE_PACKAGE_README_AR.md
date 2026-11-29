# حزمة مصدر PERFORMANCE SPORTIVE المحدّثة — 25 نوفمبر 2026

هذه الحزمة مبنية على آخر نسخة مصدر متاحة في ملف ZIP السابق، مع مزامنة التغييرات التالية:

1. تحديث Supabase بإضافة migration `0016_platform_owner_account_lifecycle`.
2. نشر `invitation-email` v5 وإضافة `account-management` v1.
3. تحديث الواجهة لإتاحة اختيار المؤسسة والدخول إليها من لوحة صاحب المنصة.
4. إضافة تعليق الحساب وإعادة تفعيله والحذف النهائي الآمن على شكل tombstone يحافظ على المعرفات والسجلات التاريخية.
5. تحديث وثائق Supabase واختبارات التحقق الثابتة.

## مهم قبل النشر

- هذه حزمة مصدر مستقلة للتدقيق. تم تثبيت الاعتماديات وبناء `dist/` محلياً بنجاح، لكن `dist/` ليس نشراً إنتاجياً معتمداً.
- لا تعِد تشغيل `supabase/MASTER_SETUP.sql` على قاعدة Supabase الحالية.
- Migration `0016` مسجلة كمطبّقة على المشروع الحالي؛ لا تطبقها مرة ثانية يدوياً. هذا التدقيق لم يتصل بـ Supabase ولم يعد التحقق.
- Edge Functions المسجلة: `invitation-email` v5، `account-management` v1، `invitation-expiry` v2، `membership-decision` v2.
- لم يتم نشر Cloudflare أو دفع تغييرات إلى GitHub ضمن هذه العملية.

## التحقق المحلي بعد تنزيل الحزمة

```bash
npm ci
npm test
npm run verify:static
npm run test:supabase
npm run build
```

نتائج التدقيق المحلي (25 نوفمبر 2026):

- `npm ci`: PASS — 57 حزمة، 0 ثغرات.
- `npm test`: PASS — 151/151.
- `npm run verify:static`: PASS — 45/45.
- `npm run test:supabase`: PASS — 244/244.
- `npm run build`: PASS — 2,391 وحدة، 23 ملفاً في `dist/`.

بعد ذلك، اختبر تسجيل الدخول واختيار المؤسسة والدعوات وتعليق/إعادة تفعيل الحساب على حسابات اختبارية قبل أي نشر إنتاجي.
