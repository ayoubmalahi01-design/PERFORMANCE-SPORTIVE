# PERFORMANCE SPORTIVE — دليل المشروع (نسخة تدقيق 2026-11-25)

واجهة عربية RTL لإدارة مؤسسة رياضية: التلاميذ، المتابعة، الحضور والغيابات، الاختبارات والنتائج، سجل الحصص، كراس المدرب الخاص، سجل التعديلات، والإعدادات.

## الحالة الحالية

- هذه نسخة عمل مستقلة داخل `PERFORMANCE-SPORTIVE-FULL-AUDIT-REPAIR`، مأخوذة من `PERFORMANCE-SPORTIVE-UPDATED-SOURCE-2026-11-25.zip`.
- الاختبارات المحلية والبناء الإنتاجي ناجحان: 151/151 اختباراً، 45/45 فحصاً ثابتاً، 244/244 فحص Supabase، وبناء Vite ناجح.
- التطبيق يعمل بوضع Supabase عند توفّر `VITE_SUPABASE_URL` و`VITE_SUPABASE_ANON_KEY` صالحين. في وضع العرض المحلي فقط يُستخدم `localStorage`، ويُعلَن ذلك صراحةً. لا تُكتب بيانات التطبيق محلياً في وضع Supabase.
- المشروع الحي `dnauaplmyccplqxfjzur` مسجل كمرقّى إلى Migration `0016`، لكن هذا التدقيق **لم يتصل به ولم يعد التحقق من RLS/Auth/Storage/Edge Functions**.
- لا يوجد `service_role` ولا أي سر في الواجهة أو الحزمة.
- لم يتم نشر Cloudflare ولا Push إلى GitHub.

## مرجع Supabase

- المرجع: `dnauaplmyccplqxfjzur`
- الرابط: `https://dnauaplmyccplqxfjzur.supabase.co`
- `.env.production` يحتوي على Publishable Key مخصص للواجهة، وليس Service Role. لا تُضف أي مفتاح سري إلى متغيرات `VITE_*`.

## التشغيل محلياً

```bash
npm ci
npm run dev
```

ثم افتح الرابط الذي يظهر في الطرفية. لبناء الإنتاج:

```bash
npm run build
npm run preview
```

## الأدوار الأربعة

| الدور | الصلاحية |
|---|---|
| `platform_owner` | صاحب المنصة الوحيد (`ayoubmalleh772@gmail.com`)؛ لوحة مستقلة وإدارة مؤسسات وحسابات ودعوات وتدقيق. الوصول إلى سجلات المؤسسة الخاصة صريح لكل مؤسسة. |
| `director` | إدارة المؤسسة والسنوات التكوينية وBARÈME والبرامج وإلغاء الاختبارات الرسمية. |
| `admin` | عمليات بيانات المؤسسة والإدخال الجماعي؛ قراءة فقط للسنوات التكوينية. |
| `coach` | قراءة بيانات المؤسسة، مع كتابة Hooper والحضور/الغياب والحصص، ودفتر خاص يملكه وحده. |

`manager` القديم يُطبَّع إلى `director`. الدور الداخلي `supervisor` يبقى Sentinel توافقياً في SQL فقط، ولا يُعرض كدور قابل للاختيار أو الدعوة.

## الدعوات والعضويات

- المصفوفة: Platform Owner → director/admin/coach؛ director → admin/coach؛ admin → coach؛ coach → لا يدعو أحداً.
- الرموز تُخزَّن كتجزئة SHA-256 فقط، مع صلاحية 7 أيام، وإعادة إرسال تُدوّر الرمز، وإلغاء، واستخدام لمرة واحدة.
- الإرسال يتم عبر Supabase Auth `inviteUserByEmail()` من Edge Function آمنة. لا يوجد SMTP خارجي مضاف من هذا المشروع.
- حالة العضوية: `pending` أو `active` أو `rejected`. العضو المعلَّق أو المرفوض لا يحصل على أي صلاحية (fail-closed).
- الموافقة أو الرفض من اختصاص Platform Owner وحده.

## الخصوصية والكراس الخاص

جدول `coach_notebook` خاص بصاحبه فقط. سياسات RLS الأربع تشترط:

```sql
owner_id = auth.uid()
and app_private.has_permission('notebook.write', institution_id)
```

لا المدير ولا الإدارة ولا Platform Owner يقرأ محتوى دفتر مدرب آخر. هذا مطبق في قاعدة البيانات وليس في الواجهة فقط.

## النتائج والاحتساب

- حالة النتيجة: `pending` / `performed` / `exempt` مع سجل حالات غير قابل للتعديل.
- النتائج المعلَّقة والمعفاة والمستبعدة لا تُحتسب كصفر ولا تدخل المقامات أو المتوسطات.
- النتيجة الخام والمعدل المحوّل منفصلان.
- إلغاء اختبار رسمي يحفظ النتائج التاريخية ونسخة BARÈME المرتبطة بها.

## القياسات وهوبر

- BMI: تصنيفات البالغين (18 سنة فأكثر) فقط؛ القاصر يحتفظ بالقيمة الرقمية بدون تصنيف.
- Hooper: أربعة مؤشرات من 1 إلى 7؛ التوصيفات المعتمدة فقط.
- إعادة التأهيل: بعد خمس غيابات متتالية يظهر تنبيه، ثم ينتهي بعد حصتين حضوريتين فعليتين مع بقاء السجل التاريخي.

## الاحتفاظ بالبيانات

- أرشفة السنوات والبرامج وإلغاء الاختبارات تحافظ على السجلات وسجل التدقيق.
- حذف الحساب النهائي Tombstone: يبقى UUID والمراجع التاريخية، ويُحظر Auth user، وتُزال PII من profile الحي.
- لا تُحذف بيانات المؤسسة أو الطالب أو النتائج نهائياً من الواجهة.

## هيكل المشروع

- `src/`: التطبيق والواجهات والمنطق المحلي.
- `public/`: أصول PWA والشعارات الرسمية.
- `supabase/migrations/`: الهجرات `0001–0016`.
- `supabase/functions/`: دوال Edge الآمنة.
- `supabase/patches/`: Patch تاريخية مستقلة عن ترقيم الهجرات.
- `reference/`: مراجع تاريخية للقراءة فقط.
- `scripts/verify-static.mjs`: فحص ثابت للقراءة فقط.
- `scripts/build-supabase-package.mjs`: إعادة توليد `MASTER_SETUP.sql` من الهجرات.
- `public/fonts/`: خطوط Cairo المستخدمة في تقارير PDF النصية.

## التحقق قبل النشر

```bash
npm ci
npm test
npm run verify:static
npm run test:supabase
npm run build
```

ثم يلزم:

- التحقق من `Exposed schemas` في Supabase: `public` و`app`.
- اختبار الدخول بحساب Platform Owner.
- اختبار RLS بمؤسستين منفصلتين.
- اختبار الدفتر الخاص بحسابي مدربين.
- اختبار الدعوات والبريد وEdge Functions.
- اختبار Desktop/Mobile/RTL/PWA.

## صاحب المنصة

الدور العام الوحيد هو `platform_owner`، ومربوط حصرياً بالحساب `ayoubmalleh772@gmail.com` ومعرّف الملف الشخصي `beb2a281-9927-4de3-a791-5d734efe84c4`. تفاصيل الترحيل في `PLATFORM_OWNER_RELEASE_NOTES_2026-11-25.md`، وحالة البناء في `FINAL_BUILD_STATUS.md`.

## مراجع الحالة الحالية

- `FULL_AUDIT_REPORT.md` — التدقيق الشامل.
- `REPAIRS_LOG.md` — الإصلاحات.
- `TEST_RESULTS.md` — نتائج الاختبارات.
- `REMAINING_ISSUES.md` — النواقص.
- `SUPABASE_PENDING_CHANGES.md` — تغييرات Supabase المقترحة.
- `FINAL_BUILD_STATUS.md` — حالة البناء والجاهزية.
