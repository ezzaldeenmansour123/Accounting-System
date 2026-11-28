import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'core/accounting_service.dart';
import 'core/database.dart';
import 'core/permissions.dart';
import 'core/theme.dart';
import 'screens/aging_screen.dart';
import 'screens/cash_screen.dart';
import 'screens/cheques_screen.dart';
import 'screens/collections_screen.dart';
import 'screens/customers_screen.dart';
import 'screens/expenses_screen.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'screens/purchase_screen.dart';
import 'screens/reports_screen.dart';
import 'screens/sales_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/stock_screen.dart';
import 'screens/suppliers_screen.dart';
import 'screens/transfers_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }
  final database = AppDatabase();
  await database.open();
  final service = AccountingService(database);
  runApp(AccountingApp(database: database, service: service));
}

class AccountingApp extends StatefulWidget {
  const AccountingApp({
    super.key,
    required this.database,
    required this.service,
  });

  final AppDatabase database;
  final AccountingService service;

  @override
  State<AccountingApp> createState() => _AccountingAppState();
}

class _AccountingAppState extends State<AccountingApp> {
  late AccountingService _service;
  bool _loggedIn = false;

  @override
  void initState() {
    super.initState();
    _service = widget.service;
  }

  void _rebuildService() {
    setState(() {
      _service = AccountingService(widget.database);
      // A backup restore may replace users/PINs, so force a fresh login.
      appSession.logout();
      _loggedIn = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'النظام المحاسبي',
      locale: const Locale('ar'),
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      supportedLocales: const [Locale('ar')],
      theme: AppTheme.light(),
      home: _loggedIn
          ? HomeShell(
              service: _service,
              database: widget.database,
              onDatabaseChanged: _rebuildService,
            )
          : LoginScreen(
              service: _service,
              onLoggedIn: () {
                setState(() {
                  _loggedIn = true;
                });
              },
            ),
    );
  }
}

class _Tab {
  const _Tab({required this.label, required this.icon});

  final String label;
  final IconData icon;
}

const List<_Tab> _tabs = [
  _Tab(label: 'الرئيسية', icon: Icons.home_outlined),
  _Tab(label: 'المبيعات', icon: Icons.point_of_sale_outlined),
  _Tab(label: 'المشتريات', icon: Icons.shopping_cart_outlined),
  _Tab(label: 'المخزون', icon: Icons.inventory_2_outlined),
  _Tab(label: 'العملاء', icon: Icons.people_outlined),
  _Tab(label: 'الموردون', icon: Icons.store_outlined),
  _Tab(label: 'التحويلات', icon: Icons.swap_horiz),
  _Tab(label: 'الصندوق', icon: Icons.account_balance_wallet_outlined),
  _Tab(label: 'الشيكات', icon: Icons.receipt_long_outlined),
  _Tab(label: 'التحصيل', icon: Icons.payments_outlined),
  _Tab(label: 'الأعمار', icon: Icons.schedule_outlined),
  _Tab(label: 'المصروفات', icon: Icons.receipt_outlined),
  _Tab(label: 'التقارير', icon: Icons.bar_chart_outlined),
  _Tab(label: 'الإعدادات', icon: Icons.settings_outlined),
];

/// One navigation entry: tab + screen + the permission that gates it
/// (null = always visible).
typedef _NavEntry = ({_Tab tab, Widget screen, String? permission});

/// Adaptive home shell: a navigation rail on wide screens
/// (>= 900 px) and a bottom navigation bar on narrow screens.
/// Only the tabs the logged-in user may see are built, so tab and
/// screen indices always stay in sync.
class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.service,
    required this.database,
    required this.onDatabaseChanged,
  });

  final AccountingService service;
  final AppDatabase database;
  final VoidCallback onDatabaseChanged;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  List<_NavEntry> get _allEntries => [
        (
          tab: _tabs[0],
          screen: HomeScreen(service: widget.service),
          permission: null,
        ),
        (
          tab: _tabs[1],
          screen: SalesScreen(service: widget.service),
          permission: 'sales.view',
        ),
        (
          tab: _tabs[2],
          screen: PurchaseScreen(service: widget.service),
          permission: 'purchases.view',
        ),
        (
          tab: _tabs[3],
          screen: StockScreen(service: widget.service),
          permission: 'stock.view',
        ),
        (
          tab: _tabs[4],
          screen: CustomersScreen(service: widget.service),
          permission: 'customers.view',
        ),
        (
          tab: _tabs[5],
          screen: SuppliersScreen(service: widget.service),
          permission: 'suppliers.view',
        ),
        (
          tab: _tabs[6],
          screen: TransfersScreen(service: widget.service),
          permission: 'stock.transfer',
        ),
        (
          tab: _tabs[7],
          screen: CashScreen(service: widget.service),
          permission: 'cash.view',
        ),
        (
          tab: _tabs[8],
          screen: ChequesScreen(service: widget.service),
          permission: 'cheques.view',
        ),
        (
          tab: _tabs[9],
          screen: CollectionsScreen(service: widget.service),
          permission: 'collections.view',
        ),
        (
          tab: _tabs[10],
          screen: AgingScreen(service: widget.service),
          permission: 'aging.view',
        ),
        (
          tab: _tabs[11],
          screen: ExpensesScreen(service: widget.service),
          permission: 'expenses.view',
        ),
        (
          tab: _tabs[12],
          screen: ReportsScreen(service: widget.service),
          permission: 'reports.view',
        ),
        (
          tab: _tabs[13],
          screen: SettingsScreen(
            service: widget.service,
            database: widget.database,
            onDatabaseChanged: widget.onDatabaseChanged,
          ),
          permission: 'settings.manage',
        ),
      ];

  List<_NavEntry> get _visible => _allEntries
      .where(
        (entry) =>
            entry.permission == null ||
            appSession.can(entry.permission!),
      )
      .toList();

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    final index = _index.clamp(0, visible.length - 1);
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 900) {
          return Scaffold(
            body: Row(
              children: [
                NavigationRail(
                  selectedIndex: index,
                  onDestinationSelected: (selected) {
                    setState(() {
                      _index = selected;
                    });
                  },
                  labelType: NavigationRailLabelType.all,
                  destinations: visible
                      .map(
                        (entry) => NavigationRailDestination(
                          icon: Icon(entry.tab.icon),
                          label: Text(entry.tab.label),
                        ),
                      )
                      .toList(),
                ),
                const VerticalDivider(width: 1),
                Expanded(child: visible[index].screen),
              ],
            ),
          );
        }
        return Scaffold(
          body: visible[index].screen,
          bottomNavigationBar: BottomNavigationBar(
            type: BottomNavigationBarType.fixed,
            currentIndex: index,
            selectedFontSize: 11,
            unselectedFontSize: 10,
            onTap: (selected) {
              setState(() {
                _index = selected;
              });
            },
            items: visible
                .map(
                  (entry) => BottomNavigationBarItem(
                    icon: Icon(entry.tab.icon),
                    label: entry.tab.label,
                  ),
                )
                .toList(),
          ),
        );
      },
    );
  }
}
