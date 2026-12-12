# المرحلة 1 — النواة — تقرير التنفيذ
التاريخ: 2026-11-27 — Asia/Aden
الحالة: **مبنية بالكامل ككود (8,145 سطر Dart + سقالات Android/Windows/CI) — لم تُتحقق آلياً بعد.**
لا يوجد Flutter/Dart SDK على هذه الآلة إطلاقاً، فلم يُشغَّل `flutter analyze`
ولا `flutter test` ولا أي بناء محلياً. التحقق الآلي الكامل ينتظر أول تشغيل
لسير عمل GitHub Actions (أو آلة فيها Flutter). كل ما دون ذلك في هذا التقرير
موثّق بصراحة: ما نُفّذ فعلاً، وما لم يُنفَّذ.

## القرارات المعتمدة التي بُني عليها (لا إعادة سؤال)
- تجارة عامة لأي نشاط (بتروليات، مبيدات/سموم، أسمدة، غذائية، أي تجارة)؛
  الفئات والوحدات حرة يعرّفها المستخدم؛ الصلاحية اختيارية لكل صنف.
- قاعدة كود Flutter واحدة: Windows Desktop + Android. عربي RTL، أوفلاين
  إجباري (SQLite محلي، بلا إنترنت، بلا سيرفر، بلا إعلانات، بلا حسابات).
- فرع واحد، مستودعات كثيرة (N مستودع داخل الفرع)، تحويل بين المستودعات
  بسند موثق + مصاريف نقل.
- العملة الأساسية **SAR** (قابلة للتغيير من الإعدادات)، مع YER + USD
  بأسعار صرف مؤرخة. أسعار الصرف الأولية المزروعة (USD 3.75، YER 0.0099)
  قيم افتراضية يجب التحقق منها في الإعدادات — وليست أسعار سوق موثقة.
- لا بيانات وهمية، لا أزرار وهمية، لا حذف لفاتورة معتمدة (مرتجع فقط).

## ما تم بناؤه — الملفات

المشروع: `~/workspace/accounting-system/app/` (66 ملفاً، عدا ملفات البناء).

### النواة والنماذج والاختبارات (وكيل النواة)
| الملف | الأسطر | المحتوى |
|---|---|---|
| `lib/models/models.dart` | 561 | نماذج البيانات (toMap/fromMap) |
| `lib/core/money.dart` | 65 | مبالغ بوحدات صغرى صحيحة + تنسيق عربي |
| `lib/core/database.dart` | 316 | مخطط SQLite v1 + البذرة (فرع، مستودع، عملات، إعدادات) |
| `lib/core/accounting_service.dart` | 1,621 | كل منطق المحاسبة (معاملات، FEFO، أرصدة محسوبة) |
| `lib/core/backup.dart` | 82 | تصدير/استيراد عبر VACUUM INTO + تحقق من الملف |
| `test/accounting_service_test.dart` | 580 | اختبارات القبول (a)–(j) |
| `test/currency_test.dart` | 128 | تنسيق المال + تحويل العملات |

### الواجهات (وكيل الواجهات)
| الملف | الأسطر | المحتوى |
|---|---|---|
| `lib/main.dart` | 194 | تهيئة FFI + DB + تنقل تكيفي (NavigationRail ≥900px / BottomNav) |
| `lib/screens/home_screen.dart` | 225 | مبيعات/تحصيلات اليوم، الصندوق، نواقص، قرب انتهاء |
| `lib/screens/items_screen.dart` | 604 | الأصناف + التفاصيل (وحدات، دفعات، مخزون/مستودع) |
| `lib/screens/sales_screen.dart` | 212 | فواتير البيع + مرتجع |
| `lib/screens/purchase_screen.dart` | 211 | فواتير الشراء + مرتجع |
| `lib/screens/customers_screen.dart` | 518 | عملاء + كشف حساب + دفعات |
| `lib/screens/suppliers_screen.dart` | 501 | موردون + كشف حساب + دفعات |
| `lib/screens/stock_screen.dart` | 294 | مخزون/مستودع + نواقص + قرب انتهاء + إضافة مستودع |
| `lib/screens/transfers_screen.dart` | 298 | تحويلات بين المستودعات |
| `lib/screens/settings_screen.dart` | 443 | الشركة، العملة الأساسية، أسعار الصرف، نسخ احتياطي، حول |
| `lib/widgets/invoice_form.dart` | 827 | نموذج فاتورة مشترك (بيع/شراء) |
| `lib/widgets/return_dialog.dart` | 234 | حوار مرتجع مشترك |
| `lib/widgets/money_text.dart` | 25 | عرض مبلغ منسق |
| `lib/widgets/empty_state.dart` | 44 | «لا توجد بيانات بعد» |
| `lib/widgets/amount_field.dart` | 71 | حقل مبلغ → وحدات صغرى |
| `lib/widgets/data_helpers.dart` | 91 | قرّاء دفاعيون لصفوف الخدمة |

### السقالات (المنسق)
- `pubspec.yaml` — sqflite + sqflite_common_ffi + sqlite3_flutter_libs +
  path/path_provider/shared_preferences/file_picker ^10.3.3.
- `android/` — منسوخ من سقالة SUNNATI ومكيّف: `com.accounting.trade`،
  بلا إذن INTERNET، توقيع عبر key.properties أو بناء غير موقّع يُوقَّع
  مرة واحدة بـ apksigner (نفس نمط SUNNATI).
- `windows/` — runner كامل من قالب Flutter القياسي (CMake + Win32)،
  اسم التطبيق «النظام المحاسبي»، أيقونة مولّدة `resources/app_icon.ico`.
- `.github/workflows/build.yml` — analyze + test + بناء Windows +
  بناء APK (arm64) + توقيع apksigner + تحقق من المحتويات.
- `tools/make-debug-keystore.sh` + `tools/make-icon.py` — توليد المفتاح
  المستقر والأيقونات.
- `README.md` — تشغيل/بناء/نطاق المرحلة وما خارجها.
- أيقونات مولّدة (petrol teal #0F5257 + أعمدة دفتر بيضاء): كل
  `mipmap-*/ic_launcher*.png` وأيقونة Windows.

## مخطط قاعدة البيانات (الإصدار 1)
25 جدولاً + VIEW واحد + 3 فهارس:
`settings`, `branches`, `warehouses`, `users`, `roles`, `currencies`,
`exchange_rates`, `items`, `item_units`, `item_batches`, `stock_moves`,
`customers`, `suppliers`, `sales_invoices`, `sales_lines`, `sales_returns`,
`sales_return_lines`, `purchase_invoices`, `purchase_lines`,
`purchase_returns`, `purchase_return_lines`, `payments`, `transfers`,
`expenses`, `audit_log` — و`stock_levels` **VIEW** (لا جدول) حتى لا ينحرف
المخزون أبداً عن حركات المخزون. الفهارس: `stock_moves(item, warehouse)`،
`sales_lines(invoice)`، `purchase_lines(invoice)`.
البذرة: فرع «الفرع الرئيسي»، مستودع «المستودع الرئيسي»، مستخدم admin،
عملات SAR (أساس) / YER / USD، إعداد `rates_verified='0'`.

## تغطية اختبارات القبول (من PHASE1_PLAN)
كلها اختبارات حقيقية بـ `expect` على قاعدة `:memory:` في
`test/accounting_service_test.dart` (14 حالة `test(`) و`test/currency_test.dart` (7):

| القبول | اسم الحالة |
|---|---|
| (a) صنف بوحدتين + دفعة صلاحية → رصيد صحيح | `(a) item with two units and expiry batch has correct stock` (كرتون=20، رصيد 200) |
| (b) بيع آجل 10 كراتين → مخزون −200، رصيد عميل +18,000 | `(b) credit sale of 10 cartons decreases stock and raises balance` |
| (c) شراء → مخزون +100، رصيد مورد +7,500 | `(c) purchase invoice increases stock and supplier balance` |
| (d) مرتجع بيع → مخزون +40، رصيد عميل −3,600 | `(d) sales return restores stock and decreases customer balance` |
| (e) تحصيل → رصيد عميل −5,000، صندوق +5,000 (+todayTotals) | `(e) collection payment decreases balance and increases cash` |
| (f) نسخة احتياطية → استيراد في قاعدة جديدة يعيد نفس الأرصدة | `(f) backup round-trip restores identical balances and stock` |
| (g) تحويل بين مستودعين → 70/30، نفس التكلفة والصلاحية، مصروف نقل 500 | `(g) transfer moves stock between warehouses with same cost` |
| (h) FEFO يستهلك الأقرب انتهاءً أولاً | `(h) FEFO consumes the earliest-expiry batch first` |
| (i) نقص مخزون → StateError + تراجع كامل؛ تجاوز حد الائتمان يُبلَّغ ولا يُرمى | `(i) insufficient stock throws; credit limit exceeded is flagged` |
| (j) مرتجع شراء → مخزون 100→80، رصيد مورد 7,500→6,000 | `(j) purchase return reduces stock and supplier balance` |
| إضافي | عميل نقدي يدفع كامل الإجمالي، مرتجع فوق المباع مرفوض، نواقص/قرب انتهاء، البذرة، تنسيق Money، تحويل دولار (10,000×3.75=37,500) |

## ما نُفّذ فعلاً (تحقق حقيقي) وما لم يُنفَّذ

**نُفّذ فعلاً (بأدوات هذه الآلة):**
- تنفيذ كل جمل DDL الـ29 من `database.dart` في SQLite حقيقي (Python
  sqlite3): كل الجداول + VIEW + الفهارس نجحت، والبذرة موجودة.
- فحص توازن الأقواس في كل ملفات `lib/` و`test/` (سليم).
- مطابقة متقاطعة بين الواجهات والخدمة: كل الطرق المستخدمة موجودة
  بالتوقيعات نفسها (فواتير، مرتجعات، دفعات، تحويلات، كشوفات، أسعار
  صرف، نسخ احتياطي)؛ لا TODO ولا `print` في الكود.
- قراءة منطق FEFO والبيع: ترتيب الصرف (الأقرب انتهاءً ثم بلا تاريخ)،
  والتحقق من المخزون/الخصم/الدفع داخل المعاملة.

**لم يُنفَّذ (لا SDK هنا — بصراحة):**
- `flutter analyze` — لم يُشغَّل.
- `flutter test` (21 حالة) — لم يُشغَّل؛ النتائج المتوقعة **غير مثبتة**.
- `flutter build windows` / `flutter build apk` — لم يُشغَّلا.
- اختبار على جهاز حقيقي — لم يحدث.
- أول تحقق آلي لهذه الأشياء الأربعة سيكون أول تشغيل لسير عمل
  `.github/workflows/build.yml` بعد رفع المشروع إلى GitHub.

## إصلاحان أُجريا أثناء التحقق (قبل التسليم)
1. **خلل حقيقي — أندرويد كان سيتعطل عند أول فتح لقاعدة البيانات:**
   `AppDatabase` يفتح DB بـ `databaseFactoryFfi` على كل المنصات، لكن
   `sqlite3_flutter_libs` لم يكن في `pubspec.yaml` — والـFFI على أندرويد
   يحتاج مكتبة sqlite3 الأصلية التي توفرها هذه الحزمة. أُضيفت
   (`^0.5.24`، نفس تثبيت SUNNATI/Tilawa).
2. **فجوة صغيرة — سطور الفاتورة للمرتجع:** أُضيفت إلى الخدمة
   `listSalesInvoiceLines` و`listPurchaseInvoiceLines` (مع اسم الصنف).
   واجهة المرتجع الحالية ما زالت تدخل السطور يدوياً (والخدمة تتحقق أن
   الكمية لا تتجاوز المباع) — التعبئة المسبقة منها متابعة صغيرة لاحقة.

## متابعات صغيرة معروفة (لا توقف المرحلة 1)
- قوائم الفواتير تعرض الطرف «عميل #id» / «مورد #id» (بلا اسم) — تحتاج
  JOIN بالاسم في `listSalesInvoices` / `listPurchaseInvoices`.
- تعبئة المرتجع مسبقاً من سطور الفاتورة (الطريقتان الجديدتان أعلاه جاهزتان).
- `recordExpense` موجود في الخدمة لكن لا شاشة مصروفات في المرحلة 1
  (تكلفة نقل التحويل تُسجل تلقائياً من الخدمة نفسها).
- أسعار الصرف الأولية افتراضية ويجب تأكيدها في الإعدادات.

## ما يبقى للمرحلتين 2 و3 (لم يُبنَ — خارج النطاق عمداً)
- المرحلة 2: صندوق/بنوك، شيكات، أعمار ديون، صلاحيات مستخدمين كاملة.
- المرحلة 3: تقارير مالية كاملة (أرباح وخسائر، ميزانية)، طباعة PDF،
  تصدير Excel.
- التوقيع النهائي للإصدار (مفتاح إصدار حقيقي من الأسرار) — بناءات الدفع
  الحالية بمفتاح debug مستقر (اختبار فقط، لا توزع كإصدار عام).

## الخطوة التالية الموصى بها
رفع `app/` إلى مستودع GitHub جديد (أو الموجود إن حدده المستخدم)، ومراقبة
أول تشغيل لـ CI: يجب أن يمر `flutter analyze` و`flutter test` (21 حالة)
وينتج Windows + APK، ثم اختبار التثبيت على جهازه (S22 Ultra) وعلى
Windows، وتأكيد أسعار الصرف في الإعدادات قبل أي فاتورة حقيقية.
