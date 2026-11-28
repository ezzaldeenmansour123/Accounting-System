// اختبارات القبول — المرحلة 3: شاشتا المصروفات والتقارير والثيم (Worker D).
// اختبارات واجهات headless بلا جهاز: تُضخ الشاشتان بخدمة في الذاكرة
// داخل MaterialApp بثيم التطبيق، ويُتحقق من بنائهما وعناوينهما.
// لا تُستدعى أي طباعة أو تصدير فعلي هنا.

import 'package:accounting/core/accounting_service.dart';
import 'package:accounting/core/database.dart';
import 'package:accounting/core/permissions.dart';
import 'package:accounting/core/theme.dart';
import 'package:accounting/screens/expenses_screen.dart';
import 'package:accounting/screens/reports_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<({AppDatabase db, AccountingService service})> openService() async {
  final AppDatabase db = AppDatabase();
  await db.open(path: ':memory:');
  return (db: db, service: AccountingService(db));
}

/// يمنح التحميل غير المتزامن وقتاً حقيقياً ثم يضخ حتى يختفي مؤشر
/// التحميل (بحد أقصى 5 إطارات). لا نستخدم pumpAndSettle: مؤشر
/// التحميل الدائري يحرك إطارات بلا توقف أثناء التحميل. ولا نضخ في
/// حلقة طويلة: كل pump بطيء جداً على هذه الآلة (ثوانٍ للإطار).
Future<void> settleLoad(WidgetTester tester) async {
  await tester.runAsync(() async {
    await Future<void>.delayed(const Duration(milliseconds: 500));
  });
  for (int i = 0; i < 5; i++) {
    await tester.pump();
    if (find.byType(CircularProgressIndicator).evaluate().isEmpty) {
      return;
    }
  }
  fail('screen still loading after 5 pumps');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
  });

  late AppDatabase db;
  late AccountingService service;

  setUp(() async {
    final opened = await openService();
    db = opened.db;
    service = opened.service;
    // جلسة مدير حتى يظهر زر «مصروف جديد» (يتطلب expenses.manage).
    appSession.login(const AppUser(id: 1, name: 'admin', role: 'admin'));
  });

  tearDown(() async {
    appSession.logout();
    await db.close();
  });

  test('AppTheme builds a ThemeData with the agricultural palette', () {
    final ThemeData theme = AppTheme.light();
    expect(theme.colorScheme.primary, AppColors.primary);
    expect(theme.colorScheme.primary, const Color(0xFF1B4332));
    expect(theme.colorScheme.secondary, AppColors.primaryLight);
    expect(theme.colorScheme.tertiary, AppColors.gold);
    expect(theme.scaffoldBackgroundColor, AppColors.ivory);
    expect(theme.scaffoldBackgroundColor, const Color(0xFFFAF6EF));
    expect(AppColors.primary, isNot(AppColors.gold));
    expect(AppColors.danger, const Color(0xFFB91C1C));
    expect(AppColors.success, const Color(0xFF15803D));
    expect(AppColors.surface, const Color(0xFFFFFFFF));
    expect(AppColors.ink, const Color(0xFF1F2937));
    expect(AppSpacing.page, 16.0);
    expect(AppSpacing.radius, 12.0);
  });

  testWidgets('expenses screen builds and shows its heading and add button',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: ExpensesScreen(service: service),
      ),
    );
    await settleLoad(tester);
    expect(find.text('المصروفات'), findsOneWidget);
    expect(find.text('مصروف جديد'), findsOneWidget);
    // حقل الفئة (قائمة «كل الفئات» نفسها لا تُبنى في الشجرة إلا
    // عند فتح القائمة المنسدلة، فلا يُبحث عن نصها هنا).
    expect(find.text('الفئة'), findsOneWidget);
    expect(
      find.text('لا توجد مصروفات في النطاق المختار'),
      findsOneWidget,
    );
  });

  testWidgets('expenses screen shows a recorded expense',
      (WidgetTester tester) async {
    // البذر داخل runAsync: انتظار عملية قاعدة بيانات حقيقية قبل
    // أي pump يعلّق جسم الاختبار (الساعة الوهمية لا تتقدم بدونه).
    await tester.runAsync(() async {
      await service.recordExpense(
        category: 'إيجار',
        amountMinor: 10000,
        currency: 'SAR',
        exchangeRate: 1.0,
      );
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: ExpensesScreen(service: service),
      ),
    );
    await settleLoad(tester);
    expect(find.text('المصروفات'), findsOneWidget);
    expect(find.text('إيجار'), findsWidgets);
  });

  testWidgets('reports screen builds and shows all four report sections',
      (WidgetTester tester) async {
    // سطح أطول حتى تُبنى كل أقسام القائمة الكسولة دفعة واحدة.
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: ReportsScreen(service: service),
      ),
    );
    await settleLoad(tester);
    expect(find.text('التقارير'), findsOneWidget);
    expect(find.text('قائمة الأرباح والخسائر'), findsOneWidget);
    expect(find.textContaining('الميزانية'), findsOneWidget);
    expect(find.text('التدفق النقدي'), findsOneWidget);
    expect(find.text('ميزان المراجعة'), findsOneWidget);
    expect(find.text('تصدير الفواتير Excel'), findsOneWidget);
    // صفوف قائمة الدخل ظاهرة بقيمها الصفرية على قاعدة فارغة.
    expect(find.text('صافي الربح'), findsOneWidget);
    expect(find.text('فواتير البيع Excel'), findsOneWidget);
    expect(find.text('فواتير الشراء Excel'), findsOneWidget);
  });
}
