import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import 'new_patient_page.dart';
import 'patient_history_page.dart';
import '../offline/offline_patient_store.dart';

class HomePatientsTab extends StatefulWidget {
  const HomePatientsTab({super.key});

  @override
  State<HomePatientsTab> createState() => _HomePatientsTabState();
}

class _HomePatientsTabState extends State<HomePatientsTab> {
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

      await OfflinePatientStore.syncPendingPatients();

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

    final groupedItems = <dynamic>[];
    String? lastDateKey;

    for (final patient in filteredPatients) {
      final ts = patient['timestamp'] as DateTime?;
      final dateKey = ts != null
          ? "${ts.year}-${ts.month}-${ts.day}"
          : "unknown";

      if (dateKey != lastDateKey) {
        groupedItems.add(ts);
        lastDateKey = dateKey;
      }
      groupedItems.add(patient);
    }

    // Compute numbering: oldest visible patient = 1, newest = N
    final patientNumbers = <String, int>{};
    int num = filteredPatients.length;
    for (final patient in filteredPatients) {
      final id = patient['id']?.toString() ?? '';
      patientNumbers[id] = num;
      num--;
    }

    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(12),
      itemCount: groupedItems.length,
      itemBuilder: (context, index) {
        final item = groupedItems[index];

        if (item is Map<String, dynamic>) {
          final patient = item;
          final patientNum = patientNumbers[patient['id']?.toString()] ?? 0;
          return Card(
            elevation: 0,
            margin: const EdgeInsets.symmetric(vertical: 4),
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: Theme.of(context).colorScheme.primary,
                foregroundColor: Theme.of(context).colorScheme.onPrimary,
                child: Text(
                  '$patientNum',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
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
    final BuildContext modalContext = context;

    showModalBottomSheet(
      context: modalContext,
      isScrollControlled: true,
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
                  Navigator.of(bottomSheetContext).pop();
                  await Future.delayed(const Duration(milliseconds: 100));
                  if (!mounted) return;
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Abdullah'),
        centerTitle: true,
        actions: [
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
      ),
      body: Column(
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
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () async {
          final result = await Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const NewPatientPage()),
          );
          if (result == true) _loadPatients(showFullScreenLoading: false);
        },
        child: const Icon(Icons.person_add),
      ),
    );
  }
}
