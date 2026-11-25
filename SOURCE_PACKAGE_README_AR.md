# حزمة مصدر PERFORMANCE SPORTIVE المحدّثة — 25 نوفمبر 2026

هذه الحزمة مبنية على آخر نسخة مصدر متاحة في ملف ZIP السابق، مع مزامنة التغييرات التالية:

1. تحديث Supabase بإضافة migration `0016_platform_owner_account_lifecycle`.
2. نشر `invitation-email` v5 وإضافة `account-management` v1.
3. تحديث الواجهة لإتاحة اختيار المؤسسة والدخول إليها من لوحة صاحب المنصة.
4. إضافة تعليق الحساب وإعادة تفعيله والحذف النهائي الآمن على شكل tombstone يحافظ على المعرفات والسجلات التاريخية.
5. تحديث وثائق Supabase واختبارات التحقق الثابتة.

## مهم قبل النشر

- هذه حزمة مصدر، وليست نسخة إنتاج مبنية؛ لم يُنشأ `dist/` لأن تثبيت npm انتهى بمهلة اتصال بمستودع الحزم.
- لا تعِد تشغيل `supabase/MASTER_SETUP.sql` على قاعدة Supabase الحالية.
- Migration `0016` مطبّقة بالفعل على المشروع الحالي؛ لا تطبقها مرة ثانية يدوياً.
- Edge Functions المنشورة حالياً: `invitation-email` v5، `account-management` v1، `invitation-expiry` v2، `membership-decision` v2.
- لم يتم نشر Cloudflare أو دفع تغييرات إلى GitHub ضمن هذه العملية.

## التحقق المحلي بعد تنزيل الحزمة

```bash
npm ci
npm test
npm run verify:static
npm run test:supabase
npm run build
```

بعد نجاح ذلك، اختبر تسجيل الدخول واختيار المؤسسة والدعوات وتعليق/إعادة تفعيل الحساب على حسابات اختبارية قبل أي نشر إنتاجي.
