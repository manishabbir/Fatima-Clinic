import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import 'new_patient_page.dart';
import 'patient_history_page.dart';
import 'daily_ledger_page.dart';
import '../asset_pdf_preview_page.dart';

import '../pharmacy_page.dart';

import '../offline/offline_patient_store.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _selectedIndex = 0;

  // Patients tab state
  final TextEditingController _searchController = TextEditingController();
  List<Map<String, dynamic>> allPatients = [];
  List<Map<String, dynamic>> filteredPatients = [];
  bool _isLoading = true;
  bool _isRefreshing = false;

  @override
  void initState() {
    super.initState();
    _loadPatients(showFullScreenLoading: true);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadPatients({required bool showFullScreenLoading}) async {
    if (showFullScreenLoading) {
      setState(() {
        _isLoading = true;
      });
    } else {
      setState(() {
        _isRefreshing = true;
      });
    }
    try {
      // 1) Load cached patients first so the UI works fully offline.
      final cachedPatients = await OfflinePatientStore.getCachedPatients();
      if (cachedPatients.isNotEmpty && mounted) {
        final cachedUi = cachedPatients.map((p) {
          final tsMillis = (p['timestampMillis'] as num?)?.toInt();
          return {
            'id': p['id'],
            'name': p['name']?.toString().trim() ?? 'Unknown',
            'phone': p['phone']?.toString().trim() ?? '',
            'age': p['age'],
            'gender': p['gender'],
            'timestamp': tsMillis != null
                ? DateTime.fromMillisecondsSinceEpoch(tsMillis)
                : null,
            'isPending': p['isPending'] == true,
          };
        }).toList();

        setState(() {
          allPatients = cachedUi;
          filteredPatients = cachedUi;
          _isLoading = false;
        });
      } else if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }

      // 2) Try to sync any locally-created patients.
      await OfflinePatientStore.syncPendingPatients();

      // 3) Refresh from Firestore (server when possible, cache otherwise).
      final snapshot = await FirebaseFirestore.instance
          .collection('patients')
          .orderBy('timestamp', descending: true)
          .get(const GetOptions(source: Source.serverAndCache));

      final List<Map<String, dynamic>> loaded = snapshot.docs.map((doc) {
        final data = doc.data();
        final timestamp = data['timestamp'] as Timestamp?;
        final tsMillis = timestamp?.toDate().millisecondsSinceEpoch;
        return {
          'id': doc.id,
          'name': data['name']?.toString().trim() ?? 'Unknown',
          'phone': data['phone']?.toString().trim() ?? '',
          'age': data['age'],
          'gender': data['gender'],
          'timestamp': timestamp?.toDate(),
          'isPending': false,
          'timestampMillis': tsMillis,
        };
      }).toList();

      // Persist the latest list for offline mode.
      // Merge onto any existing cached records (so we don't lose full-visit fields).
      final existing = await OfflinePatientStore.getCachedPatients();
      final byId = <String, Map<String, dynamic>>{};
      for (final p in existing) {
        final id = p['id']?.toString();
        if (id != null && id.isNotEmpty)
          byId[id] = Map<String, dynamic>.from(p);
      }
      for (final p in loaded) {
        final id = p['id']?.toString();
        if (id == null || id.isEmpty) continue;
        final merged = Map<String, dynamic>.from(byId[id] ?? {});
        merged
          ..['id'] = id
          ..['name'] = p['name']
          ..['phone'] = p['phone']
          ..['age'] = p['age']
          ..['gender'] = p['gender']
          ..['timestampMillis'] = p['timestampMillis']
          ..['isPending'] = false;
        byId[id] = merged;
      }
      final mergedList = byId.values.toList();
      mergedList.sort((a, b) {
        final at = (a['timestampMillis'] as num?)?.toInt() ?? 0;
        final bt = (b['timestampMillis'] as num?)?.toInt() ?? 0;
        return bt.compareTo(at);
      });
      await OfflinePatientStore.replaceCachedPatients(mergedList);

      setState(() {
        allPatients = loaded;
        filteredPatients = loaded;
        _isLoading = false;
        _isRefreshing = false;
      });
    } catch (e) {
      debugPrint("Error loading patients: $e");
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text("Error loading patients: $e")));
      }
      setState(() {
        _isLoading = false;
        _isRefreshing = false;
      });
    }
  }

  Widget _buildPatientList() {
    if (_isLoading && allPatients.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(12),
        children: const [
          SizedBox(height: 140),
          Center(child: CircularProgressIndicator()),
        ],
      );
    }

    if (filteredPatients.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(12),
        children: const [
          SizedBox(height: 140),
          Center(child: Text("No patients found")),
        ],
      );
    }

    // Group patients by date
    final groupedItems = <dynamic>[];
    String? lastDateKey;

    for (final patient in filteredPatients) {
      final ts = patient['timestamp'] as DateTime?;
      final dateKey = ts != null
          ? "${ts.year}-${ts.month}-${ts.day}"
          : "unknown";

      if (dateKey != lastDateKey) {
        groupedItems.add(ts); // Header marker (DateTime? or null)
        lastDateKey = dateKey;
      }
      groupedItems.add(patient);
    }

    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(12),
      itemCount: groupedItems.length,
      itemBuilder: (context, index) {
        final item = groupedItems[index];

        if (item is Map<String, dynamic>) {
          final patient = item;
          return Card(
            elevation: 0,
            margin: const EdgeInsets.symmetric(vertical: 4),
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: Theme.of(context).colorScheme.primary,
                foregroundColor: Theme.of(context).colorScheme.onPrimary,
                child: Text(
                  patient['name']?[0].toUpperCase() ?? "?",
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              title: Text(
                patient['name'] ?? "Unknown",
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(patient['phone'] ?? "No phone"),
              trailing: const Icon(Icons.more_vert),
              onTap: () => _showPatientOptions(patient),
            ),
          );
        } else {
          // It's a header
          final date = item as DateTime?;
          String label = "Unknown Date";
          if (date != null) {
            final now = DateTime.now();
            final today = DateTime(now.year, now.month, now.day);
            final yesterday = today.subtract(const Duration(days: 1));
            final d = DateTime(date.year, date.month, date.day);

            if (d == today) {
              label = "Today";
            } else if (d == yesterday) {
              label = "Yesterday";
            } else {
              label = DateFormat('EEE, dd MMM yyyy').format(date);
            }
          }

          return Padding(
            padding: const EdgeInsets.fromLTRB(8, 20, 8, 8),
            child: Text(
              label,
              style: TextStyle(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.bold,
                fontSize: 16,
              ),
            ),
          );
        }
      },
    );
  }

  void _filterPatients(String query) {
    final lowerQuery = query.toLowerCase();
    setState(() {
      filteredPatients = allPatients.where((patient) {
        final name = (patient['name'] as String?)?.toLowerCase() ?? '';
        final phone = (patient['phone'] as String?)?.toLowerCase() ?? '';
        return name.contains(lowerQuery) || phone.contains(lowerQuery);
      }).toList();
    });
  }

  void _showPatientOptions(Map<String, dynamic> patient) {
    // Use the root navigator or a context that survives configuration changes
    final BuildContext modalContext = context;

    showModalBottomSheet(
      context: modalContext,
      isScrollControlled: true, // recommended when using SafeArea + Column
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (bottomSheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Icon(
                  Icons.person_add_alt_1,
                  color: Theme.of(context).colorScheme.primary,
                ),
                title: const Text(
                  "New Treatment",
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: const Text(
                  "Start fresh visit (only patient info pre-filled)",
                ),
                onTap: () async {
                  Navigator.of(
                    bottomSheetContext,
                  ).pop(); // ← use bottomSheetContext here

                  // Small delay to make sure bottom sheet is fully closed before pushing new page
                  await Future.delayed(const Duration(milliseconds: 100));

                  if (!mounted) return; // ← VERY IMPORTANT

                  Navigator.of(context)
                      .push(
                        MaterialPageRoute(
                          builder: (_) => NewPatientPage(
                            patientInfo: {
                              'name': patient['name'],
                              'phone': patient['phone'],
                              'age': patient['age']?.toString() ?? '',
                              'gender': patient['gender'],
                            },
                            mode: 'new_treatment',
                          ),
                        ),
                      )
                      .then((_) => _loadPatients(showFullScreenLoading: false));
                },
              ),
              ListTile(
                leading: const Icon(Icons.history, color: Colors.blue),
                title: const Text(
                  "Old Treatment",
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: const Text(
                  "Continue last visit (all fields pre-filled)",
                ),
                onTap: () async {
                  Navigator.of(bottomSheetContext).pop();

                  if (!mounted) return;

                  final fullData = await _fetchFullPatientData(patient['id']);
                  if (fullData != null && mounted) {
                    Navigator.of(context)
                        .push(
                          MaterialPageRoute(
                            builder: (_) => NewPatientPage(
                              patientInfo: fullData,
                              mode: 'old_treatment',
                            ),
                          ),
                        )
                        .then(
                          (_) => _loadPatients(showFullScreenLoading: false),
                        );
                  }
                },
              ),
              ListTile(
                leading: const Icon(Icons.folder_open, color: Colors.purple),
                title: const Text(
                  "Patient History",
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: const Text("View all previous visits"),
                onTap: () {
                  Navigator.of(bottomSheetContext).pop();
                  if (!mounted) return;

                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => PatientHistoryPage(
                        patientName: patient['name'],
                        patientPhone: patient['phone'],
                      ),
                    ),
                  );
                },
              ),
              const Divider(),
              TextButton(
                onPressed: () => Navigator.of(bottomSheetContext).pop(),
                child: const Text(
                  "Cancel",
                  style: TextStyle(color: Colors.grey),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _openAssetPreview({
    required String title,
    required String assetPath,
    bool onlyFirstPage = false,
    double rasterDpi = 96,
  }) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AssetPdfPreviewPage(
          title: title,
          assetPath: assetPath,
          onlyFirstPage: onlyFirstPage,
          rasterDpi: rasterDpi,
        ),
      ),
    );
  }

  void _showPrintOptions() {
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

  Future<Map<String, dynamic>?> _fetchFullPatientData(String docId) async {
    try {
      // Try local cache first (works offline).
      final cached = await OfflinePatientStore.getCachedPatientById(docId);
      if (cached != null) {
        final data = Map<String, dynamic>.from(cached);
        final tsMillis = (data['timestampMillis'] as num?)?.toInt();
        if (tsMillis != null) {
          data['timestamp'] = Timestamp.fromMillisecondsSinceEpoch(tsMillis);
        }
        data.remove('timestampMillis');
        return data;
      }

      final doc = await FirebaseFirestore.instance
          .collection('patients')
          .doc(docId)
          .get(const GetOptions(source: Source.serverAndCache));
      if (doc.exists) {
        final data = doc.data()!;
        data['id'] = doc.id;

        // Cache the full record for offline access.
        final ts = data['timestamp'] as Timestamp?;
        final cacheData = Map<String, dynamic>.from(data);
        cacheData
          ..remove('timestamp')
          ..remove('serverTimestamp')
          ..['timestampMillis'] = ts?.toDate().millisecondsSinceEpoch
          ..['isPending'] = false;
        await OfflinePatientStore.upsertCachedPatient(cacheData);

        return data;
      }
    } catch (e) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text("Error loading patient data: $e")));
    }
    return null;
  }

  void _onTabSelected(int index) {
    setState(() {
      _selectedIndex = index;
    });
    // If Print tab is selected, show the print options bottom sheet
    if (index == 3) {
      _showPrintOptions();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: _selectedIndex == 0
          ? AppBar(
              title: const Text('Abdullah'),
              centerTitle: true,
              actions: [
                IconButton(
                  icon: const Icon(Icons.print),
                  tooltip: "Print forms",
                  onPressed: _showPrintOptions,
                ),
                if (_isRefreshing)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    ),
                  )
                else
                  IconButton(
                    icon: const Icon(Icons.refresh),
                    onPressed: _isLoading
                        ? null
                        : () => _loadPatients(showFullScreenLoading: false),
                  ),
              ],
            )
          : _selectedIndex == 1
          ? AppBar(title: const Text('Pharmacy'))
          : _selectedIndex == 2
          ? AppBar(title: const Text('Daily Ledger'))
          : null,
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
                // Tab 0: Patients
                _buildPatientsTab(),
                // Tab 1: Pharmacy
                const PharmacyPage(
                  key: ValueKey('pharmacy_inline'),
                  prescriptions: [],
                ),
                // Tab 2: Daily Ledger
                const DailyLedgerPage(key: ValueKey('ledger_inline')),
                // Tab 3: Print (placeholder - triggered via bottom sheet)
                _buildPrintPlaceholder(),
              ],
            ),
          ),
        ],
      ),
      floatingActionButton: _selectedIndex == 0
          ? FloatingActionButton(
              onPressed: () async {
                final result = await Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const NewPatientPage()),
                );
                if (result == true) _loadPatients(showFullScreenLoading: false);
              },
              child: const Icon(Icons.person_add),
            )
          : _selectedIndex == 3
          ? FloatingActionButton(
              onPressed: () => _openAssetPreview(
                title: "Blood Sugar",
                assetPath: "assets/blood_sugar.pdf",
              ),
              child: const Icon(Icons.add),
            )
          : null,
    );
  }

  Widget _buildPatientsTab() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: TextField(
            controller: _searchController,
            onChanged: _filterPatients,
            decoration: InputDecoration(
              hintText: "Search by name or phone...",
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _searchController.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        _searchController.clear();
                        _filterPatients('');
                      },
                    )
                  : null,
            ),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => _loadPatients(showFullScreenLoading: false),
            child: _buildPatientList(),
          ),
        ),
      ],
    );
  }

  Widget _buildPrintPlaceholder() {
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
            onPressed: _showPrintOptions,
            icon: const Icon(Icons.menu),
            label: const Text('Choose Form'),
          ),
        ],
      ),
    );
  }
}
