# SPORT PERFORMANCE — ملخص عربي (نسخة تدقيق 2026-11-25)

الإصدار: نسخة تدقيق محلي — وليست نظاماً إنتاجياً معتمداً.

## مرجع Supabase

- المرجع: `dnauaplmyccplqxfjzur`
- الرابط: `https://dnauaplmyccplqxfjzur.supabase.co`
- `.env.production` يحتوي على Publishable Key عام للواجهة، وليس Service Role. لا تضع أي مفتاح سري في `VITE_*`.

## الحالة الفعلية

- هذه نسخة عمل مستقلة داخل `PERFORMANCE-SPORTIVE-FULL-AUDIT-REPAIR`، مأخوذة من `PERFORMANCE-SPORTIVE-UPDATED-SOURCE-2026-11-25.zip`.
- التطبيق يعمل بطبقة Supabase الحقيقية عند توفّر إعداد صالح؛ وإلا يعمل في وضع عرض محلي صريح باستخدام `localStorage`. لا تُكتب بيانات التطبيق محلياً في وضع Supabase.
- نتائج التحقق المحلي: `npm ci` ناجح، 151/151 اختباراً، 45/45 فحصاً ثابتاً، 244/244 فحص Supabase، وبناء Vite ناجح.
- المشروع الحي مسجل كمرقّى إلى Migration `0016`، لكن هذا التدقيق **لم يتصل به ولم يعد التحقق من Auth أو RLS أو Storage أو Edge Functions**.
- لم يتم نشر Cloudflare ولا Push إلى GitHub.

## الأدوار الأربعة

- `platform_owner`: صاحب المنصة الوحيد عبر `ayoubmalleh772@gmail.com`، وله لوحة مستقلة وإدارة المنصة؛ الوصول إلى بيانات المؤسسة الخاصة يبقى صريحاً لكل مؤسسة.
- `director`: إدارة المؤسسة والسنوات والبرامج وإلغاء الاختبارات.
- `admin`: عمليات البيانات والإدخال الجماعي، وقراءة فقط للسنوات.
- `coach`: قراءة بيانات المؤسسة، مع كتابة Hooper والحضور/الغياب والحصص، ودفتر خاص يملكه وحده.
- `manager` قيمة تاريخية تُطبَّع إلى `director` ولا تُعرض كدور.

## الدعوات والعضوية

- المصفوفة: Platform Owner → director/admin/coach؛ director → admin/coach؛ admin → coach؛ coach لا يدعو أحداً.
- رموز الدعوة تُخزَّن كتجزئة SHA-256، مع صلاحية 7 أيام وإعادة إرسال تُدوّر الرمز وإلغاء واستخدام لمرة واحدة.
- الإرسال عبر Supabase Auth `inviteUserByEmail()` من Edge Function آمنة. لا يوجد SMTP خارجي مضاف من هذا المشروع.
- العضوية `pending` أو `active` أو `rejected`؛ المعلَّقة والمرفوضة بلا صلاحيات إطلاقاً (fail-closed).
- الموافقة/الرفض من اختصاص Platform Owner وحده.

## الخصوصية والنتائج والقياسات

- جدول `coach_notebook` خاص بصاحبه فقط. سياسات RLS تشترط `owner_id = auth.uid()` و`notebook.write`. لا المدير ولا Platform Owner يقرأ دفتر مدرب آخر.
- حالة النتيجة `pending` / `performed` / `exempt` مع سجل حالات؛ المعلَّقة والمعفاة والمستبعدة لا تدخل المتوسطات أو المقامات.
- النتيجة الخام والمعدل المحوّل منفصلان.
- BMI: تصنيف للبالغين من 18 سنة فأكثر فقط؛ القاصر بلا تصنيف.
- Hooper: المستويات المعتمدة فقط من 1 إلى 7.
- تنبيه `إعادة التأهيل` يظهر بعد خمس غيابات متتالية وينتهي بعد حصتين حضوريتين فعليتين مع حفظ السجل.

## الاحتفاظ والحذف

- أرشفة البرامج والسنوات وإلغاء الاختبارات تحفظ السجلات والتدقيق.
- حذف الحساب النهائي Tombstone: يبقى UUID والمراجع التاريخية، ويُحظر Auth user، وتُزال PII من profile الحي.
- لا تُحذف بيانات المؤسسة أو الطالب أو النتائج نهائياً من الواجهة.

## التحقق قبل النشر

```bash
npm ci
npm test
npm run verify:static
npm run test:supabase
npm run build
```

ثم يلزم التحقق من `Exposed schemas` (`public`, `app`)، ودخول Platform Owner، وRLS بمؤسستين، ودفتر مدربين، والدعوات، وDesktop/Mobile/RTL/PWA.

## صاحب المنصة

الدور العام الوحيد هو `platform_owner`، ومخصص حصرياً للحساب `ayoubmalleh772@gmail.com` ومعرّف الملف الشخصي `beb2a281-9927-4de3-a791-5d734efe84c4`. بقيت قيمة `supervisor` في قاعدة البيانات كآلية توافق داخلية لدوال SQL/RLS القديمة فقط، ولا يمكن إسنادها لأي حساب.

## مراجع الحالة الحالية

- `FULL_AUDIT_REPORT.md`
- `REPAIRS_LOG.md`
- `TEST_RESULTS.md`
- `REMAINING_ISSUES.md`
- `SUPABASE_PENDING_CHANGES.md`
- `FINAL_BUILD_STATUS.md`
