import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'core/accounting_service.dart';
import 'core/database.dart';
import 'screens/customers_screen.dart';
import 'screens/home_screen.dart';
import 'screens/purchase_screen.dart';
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

  @override
  void initState() {
    super.initState();
    _service = widget.service;
  }

  void _rebuildService() {
    setState(() {
      _service = AccountingService(widget.database);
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
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
      ),
      home: HomeShell(
        service: _service,
        database: widget.database,
        onDatabaseChanged: _rebuildService,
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
  _Tab(label: 'الإعدادات', icon: Icons.settings_outlined),
];

/// Adaptive home shell: a navigation rail on wide screens
/// (>= 900 px) and a bottom navigation bar on narrow screens.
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

  List<Widget> get _screens => [
        HomeScreen(service: widget.service),
        SalesScreen(service: widget.service),
        PurchaseScreen(service: widget.service),
        StockScreen(service: widget.service),
        CustomersScreen(service: widget.service),
        SuppliersScreen(service: widget.service),
        TransfersScreen(service: widget.service),
        SettingsScreen(
          service: widget.service,
          database: widget.database,
          onDatabaseChanged: widget.onDatabaseChanged,
        ),
      ];

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 900) {
          return Scaffold(
            body: Row(
              children: [
                NavigationRail(
                  selectedIndex: _index,
                  onDestinationSelected: (index) {
                    setState(() {
                      _index = index;
                    });
                  },
                  labelType: NavigationRailLabelType.all,
                  destinations: _tabs
                      .map(
                        (tab) => NavigationRailDestination(
                          icon: Icon(tab.icon),
                          label: Text(tab.label),
                        ),
                      )
                      .toList(),
                ),
                const VerticalDivider(width: 1),
                Expanded(child: _screens[_index]),
              ],
            ),
          );
        }
        return Scaffold(
          body: _screens[_index],
          bottomNavigationBar: BottomNavigationBar(
            type: BottomNavigationBarType.fixed,
            currentIndex: _index,
            selectedFontSize: 11,
            unselectedFontSize: 10,
            onTap: (index) {
              setState(() {
                _index = index;
              });
            },
            items: _tabs
                .map(
                  (tab) => BottomNavigationBarItem(
                    icon: Icon(tab.icon),
                    label: tab.label,
                  ),
                )
                .toList(),
          ),
        );
      },
    );
  }
}
