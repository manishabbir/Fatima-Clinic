import 'package:flutter/material.dart';
import '../screens/daily_ledger_page.dart';
import '../asset_pdf_preview_page.dart';
import '../pharmacy_page.dart';
import '../screens/home_patients_tab.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _selectedIndex = 0;

  // Per-tab navigator keys to preserve page stacks
  final List<GlobalKey<NavigatorState>> _navigatorKeys = [
    GlobalKey<NavigatorState>(), // Patients
    GlobalKey<NavigatorState>(), // Pharmacy
    GlobalKey<NavigatorState>(), // Ledger
    GlobalKey<NavigatorState>(), // Print
  ];

  void _onTabSelected(int index) {
    if (index == _selectedIndex) {
      // Pop to root of current tab on double-tap
      _navigatorKeys[index].currentState?.popUntil((route) => route.isFirst);
      return;
    }
    setState(() {
      _selectedIndex = index;
    });
    if (index == 3) {
      // Print tab - show bottom sheet after a frame
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _showPrintOptions(context);
      });
    }
  }

  // Navigate within the active tab (preserves NavigationRail)
  Future<T?> push<T extends Object?>(Widget page) {
    return _navigatorKeys[_selectedIndex].currentState!.push<T>(
      MaterialPageRoute(builder: (_) => page),
    );
  }

  // Pop within the active tab
  void pop([dynamic result]) {
    _navigatorKeys[_selectedIndex].currentState!.pop(result);
  }

  void _openAssetPreview({
    required String title,
    required String assetPath,
    bool onlyFirstPage = false,
    double rasterDpi = 96,
  }) {
    push(
      AssetPdfPreviewPage(
        title: title,
        assetPath: assetPath,
        onlyFirstPage: onlyFirstPage,
        rasterDpi: rasterDpi,
      ),
    );
  }

  void _showPrintOptions(BuildContext context) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (bottomSheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.water_drop_outlined),
                title: const Text("Blood Sugar"),
                subtitle: const Text("Preview & print"),
                onTap: () {
                  Navigator.of(bottomSheetContext).pop();
                  _openAssetPreview(
                    title: "Blood Sugar",
                    assetPath: "assets/blood_sugar.pdf",
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.favorite_border),
                title: const Text("Blood Pressure"),
                subtitle: const Text("Preview & print (page 1 only)"),
                onTap: () {
                  Navigator.of(bottomSheetContext).pop();
                  _openAssetPreview(
                    title: "Blood Pressure",
                    assetPath: "assets/blood_pressure_log_A4_bold.pdf",
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.restaurant_menu),
                title: const Text("Stomach"),
                subtitle: const Text("Preview & print"),
                onTap: () {
                  Navigator.of(bottomSheetContext).pop();
                  _openAssetPreview(
                    title: "Stomach",
                    assetPath: "assets/stomach.pdf",
                  );
                },
              ),
              ListTile(
                leading: const Icon(Icons.hearing),
                title: const Text("Ear"),
                subtitle: const Text("Preview & print"),
                onTap: () {
                  Navigator.of(bottomSheetContext).pop();
                  _openAssetPreview(title: "Ear", assetPath: "assets/ear.pdf");
                },
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            selectedIndex: _selectedIndex,
            onDestinationSelected: _onTabSelected,
            labelType: NavigationRailLabelType.all,
            backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
            leading: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.medication,
                    color: Theme.of(context).colorScheme.primary,
                    size: 28,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Clinic',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ],
              ),
            ),
            destinations: const [
              NavigationRailDestination(
                icon: Icon(Icons.people_outline),
                selectedIcon: Icon(Icons.people),
                label: Text('Patients'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.local_pharmacy_outlined),
                selectedIcon: Icon(Icons.local_pharmacy),
                label: Text('Pharmacy'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.account_balance_wallet_outlined),
                selectedIcon: Icon(Icons.account_balance_wallet),
                label: Text('Ledger'),
              ),
              NavigationRailDestination(
                icon: Icon(Icons.print_outlined),
                selectedIcon: Icon(Icons.print),
                label: Text('Print'),
              ),
            ],
          ),
          const VerticalDivider(width: 1, thickness: 1),
          Expanded(
            child: IndexedStack(
              index: _selectedIndex,
              children: [
                // Tab 0: Patients - uses Navigator so sub-pages preserve rail
                Navigator(
                  key: _navigatorKeys[0],
                  onGenerateRoute: (settings) {
                    return MaterialPageRoute(
                      builder: (_) => const HomePatientsTab(),
                    );
                  },
                ),
                // Tab 1: Pharmacy
                Navigator(
                  key: _navigatorKeys[1],
                  onGenerateRoute: (settings) {
                    return MaterialPageRoute(
                      builder: (_) => const PharmacyPage(
                        key: ValueKey('pharmacy_inline'),
                        prescriptions: [],
                      ),
                    );
                  },
                ),
                // Tab 2: Daily Ledger
                Navigator(
                  key: _navigatorKeys[2],
                  onGenerateRoute: (settings) {
                    return MaterialPageRoute(
                      builder: (_) =>
                          const DailyLedgerPage(key: ValueKey('ledger_inline')),
                    );
                  },
                ),
                // Tab 3: Print placeholder
                Navigator(
                  key: _navigatorKeys[3],
                  onGenerateRoute: (settings) {
                    return MaterialPageRoute(
                      builder: (_) => _buildPrintPlaceholder(context),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPrintPlaceholder(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.print,
            size: 64,
            color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.4),
          ),
          const SizedBox(height: 16),
          Text(
            'Select a form to print',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: Theme.of(
                context,
              ).colorScheme.onSurface.withValues(alpha: 0.6),
            ),
          ),
          const SizedBox(height: 24),
          ElevatedButton.icon(
            onPressed: () {
              final scaffold = Navigator.of(
                context,
              ).context.findAncestorStateOfType<ScaffoldState>();
              if (scaffold != null) {
                _showPrintOptions(scaffold.context);
              }
            },
            icon: const Icon(Icons.menu),
            label: const Text('Choose Form'),
          ),
        ],
      ),
    );
  }
}
