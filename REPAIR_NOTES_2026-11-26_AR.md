# تقرير الإصلاح — PERFORMANCE SPORTIVE — 2026-11-26

## مصدر العمل
تم استعمال أحدث ملف ZIP كان متاحاً في مكتبة الملفات عند بدء هذه العملية:
`PERFORMANCE-SPORTIVE-UPDATED-SOURCE-2026-11-25.zip`

ملاحظة: ملف V3 المذكور في تقرير OpenCode لم يكن موجوداً ضمن الملفات المتاحة لي؛ لذلك هذه النسخة مبنية على أحدث ZIP متاح فعلياً، وليست ادعاءً بأنها V3.

## التعديلات
1. `src/lib/permissions.js`: وسّعت نطاق المؤسسات المرئية لصاحب المنصة المحدد حصراً ليجمع `institutionAccess` مع `knownInstitutionIds` الموثوقة القادمة من snapshot قاعدة البيانات، مع إزالة التكرار والقيم الفارغة.
2. `public/_headers`: سمحت بعرض الصور من نطاقات Supabase HTTPS (`https://*.supabase.co`) في `img-src` حتى يمكن تحميل شعار المؤسسة من روابط Supabase Storage الموقعة.
3. `public/_redirects`: أزلت الملف لتجنب تعارض Cloudflare Workers Assets مع SPA fallback المضبوط في `wrangler.jsonc`.
4. أضفت اختبار regression يثبت ظهور المؤسسات المعروفة لصاحب المنصة حتى عند عدم وجود explicit access rows.
5. صححت اختباراً ثابتاً قديماً كان يتوقع 3 وظائف Edge مع `verify_jwt=true` بينما يحتوي `supabase/config.toml` فعلياً على 4.

## نتائج التحقق المتاحة
- `npm run verify:static`: 44 ناجحاً، 0 فاشل، 1 متجاوز.
- `npm run test:supabase`: 244/244 ناجح.
- `npm test`: تعذر اعتباره ناجحاً بالكامل لأن تثبيت الحزم لم يكتمل بسبب انتهاء مهلة الاتصال؛ ظهرت أخطاء اعتماديات ناقصة مثل `jszip` و`@supabase/supabase-js`. كما أن التشغيل الجزئي أظهر نجاح اختبار regression الجديد.
- `npm run build`: لم يُنفذ بنجاح/لم يمكن التحقق منه بسبب تعذر تثبيت الاعتماديات.

## ما لم يتم
- لم يتم الاتصال بـ Supabase أو تغيير قاعدة البيانات أو SQL أو RLS أو Auth أو Storage.
- لم يتم النشر إلى Cloudflare أو تعديل GitHub أو تنفيذ push/commit.
- لم يتم اختبار تسجيل الدخول الحقيقي أو إرسال دعوة فعلية.

## الحالة
نسخة إصلاح مصدرية للمراجعة والاختبار المحلي، وليست READY FOR PRODUCTION ولا READY FOR PREVIEW حتى يكتمل `npm ci` ثم `npm test` و`npm run build` على جهاز متصل بالشبكة، وتُختبر القائمتان فعلياً بعد تسجيل الدخول.
