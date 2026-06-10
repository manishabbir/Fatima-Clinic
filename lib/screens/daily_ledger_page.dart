import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import '../offline/offline_ledger_store.dart';

class DailyLedgerPage extends StatefulWidget {
  const DailyLedgerPage({super.key});

  @override
  State<DailyLedgerPage> createState() => _DailyLedgerPageState();
}

class _DailyLedgerPageState extends State<DailyLedgerPage> {
  List<Map<String, dynamic>> _transactions = [];
  final TextEditingController _descriptionController = TextEditingController();
  final TextEditingController _amountController = TextEditingController();
  String _type = 'Income';
  DateTimeRange _selectedDateRange = DateTimeRange(
    start: DateTime.now(),
    end: DateTime.now(),
  );
  double _pharmacySales = 0.0;
  double _pharmacyCOGS = 0.0;
  double _pharmacyFees = 0.0;
  bool _loadingPharmacy = false;
  static const double _owner1Percent = 75.0;
  static const double _owner2Percent = 25.0;
  List<String> _trustCategoryNames = List.generate(
    8,
    (i) => "Category ${i + 1}",
  );
  List<double> _trustBalances = List.filled(8, 0.0);
  bool _loadingTrust = true;
  double _stockFundBalance = 0.0;
  double _shareholderTotalLiability = 0.0;
  double _owner2TotalLiability = 0.0;
  bool _loadingGlobalTotals = true;

  List<Map<String, dynamic>> get _filteredTransactions =>
      _transactions.where((t) => _isInRange(t['time'])).toList();
  double get _totalIncome => _filteredTransactions
      .where((t) => t['type'] == 'Income')
      .fold(0.0, (sum, t) => sum + (t['amount'] as double));
  double get _totalExpense => _filteredTransactions
      .where((t) => t['type'] == 'Expense')
      .fold(0.0, (sum, t) => sum + (t['amount'] as double));
  double get _manualBalance => _totalIncome - _totalExpense;

  @override
  void initState() {
    super.initState();
    _loadTransactions();
    _loadGlobalTotals();
    _loadPharmacyData();
    _loadTrustData();
  }

  Future<void> _loadGlobalTotals() async {
    if (!mounted) return;
    setState(() => _loadingGlobalTotals = true);
    try {
      final invoices = await FirebaseFirestore.instance
          .collection('pharmacy_invoices')
          .get();
      double totalCOGS = 0.0;
      for (var doc in invoices.docs) {
        final data = doc.data();
        final isRefund = (data['type']?.toString().toLowerCase()) == 'refund';
        final cost = (data['cogs'] as num?)?.toDouble() ?? 0.0;
        if (isRefund) {
          totalCOGS -= cost;
        } else {
          totalCOGS += cost;
        }
      }
      final stockLedger = await FirebaseFirestore.instance
          .collection('stock_ledger')
          .get();
      double totalStockSpent = 0.0;
      for (var doc in stockLedger.docs) {
        totalStockSpent += (doc.data()['amount'] as num?)?.toDouble() ?? 0.0;
      }
      setState(() {
        _stockFundBalance = totalCOGS - totalStockSpent;
      });
      final shLedger = await FirebaseFirestore.instance
          .collection('shareholder_ledger')
          .get();
      double totalHistoricalMedicationProfit = 0.0;
      for (var doc in invoices.docs) {
        final data = doc.data();
        final isRefund = (data['type']?.toString().toLowerCase()) == 'refund';
        final net = (data['netTotal'] as num?)?.toDouble() ?? 0.0;
        final cost = (data['cogs'] as num?)?.toDouble() ?? 0.0;
        final fees = List<Map<String, dynamic>>.from(data['fees'] ?? []);
        double invoiceFees = 0;
        for (final fee in fees) {
          invoiceFees += (fee['amount'] as num?)?.toDouble() ?? 0;
        }
        final medProfit = (net - invoiceFees) - cost;
        if (isRefund) {
          totalHistoricalMedicationProfit -= medProfit;
        } else {
          totalHistoricalMedicationProfit += medProfit;
        }
      }
      double owner1ManualAdj = 0.0, owner2ManualAdj = 0.0;
      for (var doc in shLedger.docs) {
        final data = doc.data();
        final name = data['shareholderName']?.toString() ?? '';
        final amt = (data['amount'] as num?)?.toDouble() ?? 0.0;
        final sign = data['type'] == 'Credit' ? 1.0 : -1.0;
        if (name == 'Owner 1') {
          owner1ManualAdj += amt * sign;
        } else if (name == 'Owner 2') {
          owner2ManualAdj += amt * sign;
        }
      }
      _shareholderTotalLiability =
          totalHistoricalMedicationProfit * 0.75 + owner1ManualAdj;
      _owner2TotalLiability =
          totalHistoricalMedicationProfit * 0.25 + owner2ManualAdj;
    } catch (e) {
      debugPrint("Error: $e");
    } finally {
      if (mounted) setState(() => _loadingGlobalTotals = false);
    }
  }

  bool _isInRange(DateTime? date) {
    if (date == null) return false;
    final start = DateTime(
      _selectedDateRange.start.year,
      _selectedDateRange.start.month,
      _selectedDateRange.start.day,
    );
    final end = DateTime(
      _selectedDateRange.end.year,
      _selectedDateRange.end.month,
      _selectedDateRange.end.day,
      23,
      59,
      59,
      999,
    );
    return date.isAfter(start.subtract(const Duration(milliseconds: 1))) &&
        date.isBefore(end);
  }

  Future<void> _pickDateRange() async {
    final picked = await showDateRangePicker(
      context: context,
      initialDateRange: _selectedDateRange,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null && mounted) {
      setState(() {
        _selectedDateRange = picked;
      });
      _loadPharmacyData();
    }
  }

  Future<void> _loadPharmacyData() async {
    setState(() {
      _loadingPharmacy = true;
    });
    final startOfDay = DateTime(
      _selectedDateRange.start.year,
      _selectedDateRange.start.month,
      _selectedDateRange.start.day,
    );
    final endOfDay = DateTime(
      _selectedDateRange.end.year,
      _selectedDateRange.end.month,
      _selectedDateRange.end.day,
      23,
      59,
      59,
    );
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('pharmacy_invoices')
          .where(
            'dateTime',
            isGreaterThanOrEqualTo: Timestamp.fromDate(startOfDay),
          )
          .where('dateTime', isLessThanOrEqualTo: Timestamp.fromDate(endOfDay))
          .get();
      double sales = 0, cogs = 0, feesTotal = 0;
      for (var doc in snapshot.docs) {
        final data = doc.data();
        final isRefund = (data['type']?.toString().toLowerCase()) == 'refund';
        final net = (data['netTotal'] as num?)?.toDouble() ?? 0.0;
        final cost = (data['cogs'] as num?)?.toDouble() ?? 0.0;
        final fees = List<Map<String, dynamic>>.from(data['fees'] ?? []);
        double invoiceFees = 0;
        for (final fee in fees) {
          invoiceFees += (fee['amount'] as num?)?.toDouble() ?? 0;
        }
        if (isRefund) {
          sales -= net;
          cogs -= cost;
          feesTotal -= invoiceFees;
        } else {
          sales += net;
          cogs += cost;
          feesTotal += invoiceFees;
        }
      }
      if (mounted) {
        setState(() {
          _pharmacySales = sales;
          _pharmacyCOGS = cogs;
          _pharmacyFees = feesTotal;
          _loadingPharmacy = false;
        });
      }
    } catch (e) {
      debugPrint("Error: $e");
      if (mounted)
        setState(() {
          _loadingPharmacy = false;
        });
    }
  }

  Future<void> _loadTrustData() async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('ledger_settings')
          .doc('trust_config')
          .get();
      if (doc.exists) {
        final data = doc.data()!;
        setState(() {
          _trustCategoryNames = List<String>.from(
            data['names'] ?? _trustCategoryNames,
          );
          _trustBalances = List<double>.from(
            (data['balances'] as List?)?.map((e) => (e as num).toDouble()) ??
                _trustBalances,
          );
          _loadingTrust = false;
        });
      } else {
        setState(() {
          _loadingTrust = false;
        });
      }
    } catch (e) {
      debugPrint("Error: $e");
      if (mounted)
        setState(() {
          _loadingTrust = false;
        });
    }
  }

  Future<void> _updateTrustConfig() async {
    await FirebaseFirestore.instance
        .collection('ledger_settings')
        .doc('trust_config')
        .set({
          'names': _trustCategoryNames,
          'balances': _trustBalances,
        }, SetOptions(merge: true));
  }

  Future<void> _distributeTrustFund(double amount) async {
    if (amount <= 0) return;
    final perCat = amount / 8;
    setState(() {
      for (int i = 0; i < 8; i++) {
        _trustBalances[i] += perCat;
      }
    });
    await _updateTrustConfig();
    await FirebaseFirestore.instance.collection('trust_ledger').add({
      'type': 'Credit',
      'amount': amount,
      'description': 'Daily Top-up Distribution',
      'date': Timestamp.now(),
    });
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            "Added Rs. $amount (Rs. ${perCat.toStringAsFixed(1)} per category)",
          ),
        ),
      );
    }
  }

  Future<void> _spendTrustFund(int index, double amount, String desc) async {
    if (amount <= 0) return;
    if (_trustBalances[index] < amount) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Insufficient balance in this category!")),
      );
      return;
    }
    setState(() {
      _trustBalances[index] -= amount;
    });
    await _updateTrustConfig();
    await FirebaseFirestore.instance.collection('trust_ledger').add({
      'type': 'Debit',
      'categoryIndex': index,
      'categoryName': _trustCategoryNames[index],
      'amount': amount,
      'description': desc,
      'date': Timestamp.now(),
    });
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Expense recorded successfully")),
      );
    }
  }

  Future<void> _renameTrustCategory(int index, String newName) async {
    setState(() {
      _trustCategoryNames[index] = newName;
    });
    await _updateTrustConfig();
  }

  void _showStockHistory() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Stock Reserve History"),
        content: SizedBox(
          width: double.maxFinite,
          child: StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance
                .collection('stock_ledger')
                .orderBy('date', descending: true)
                .snapshots(),
            builder: (context, snapshot) {
              if (snapshot.hasError) return Text("Error: ${snapshot.error}");
              if (!snapshot.hasData) return const LinearProgressIndicator();
              final docs = snapshot.data!.docs;
              if (docs.isEmpty) return const Text("No history found.");
              return ListView.builder(
                shrinkWrap: true,
                itemCount: docs.length,
                itemBuilder: (context, index) {
                  final data = docs[index].data() as Map<String, dynamic>;
                  final date = (data['date'] as Timestamp?)?.toDate();
                  return ListTile(
                    dense: true,
                    leading: const Icon(
                      Icons.shopping_bag,
                      color: Colors.orange,
                    ),
                    title: Text(data['description'] ?? 'Purchase'),
                    subtitle: Text(
                      date == null
                          ? ''
                          : DateFormat('dd MMM yyyy').format(date),
                    ),
                    trailing: Text(
                      "-${(data['amount'] as num).toDouble().toStringAsFixed(0)}",
                      style: const TextStyle(
                        color: Colors.red,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("Close"),
          ),
        ],
      ),
    );
  }

  void _showTrustHistory() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Trust Welfare History"),
        content: SizedBox(
          width: double.maxFinite,
          child: StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance
                .collection('trust_ledger')
                .orderBy('date', descending: true)
                .snapshots(),
            builder: (context, snapshot) {
              if (snapshot.hasError) return Text("Error: ${snapshot.error}");
              if (!snapshot.hasData) return const LinearProgressIndicator();
              final docs = snapshot.data!.docs;
              if (docs.isEmpty) return const Text("No history found.");
              return ListView.builder(
                shrinkWrap: true,
                itemCount: docs.length,
                itemBuilder: (context, index) {
                  final data = docs[index].data() as Map<String, dynamic>;
                  final date = (data['date'] as Timestamp?)?.toDate();
                  final isCredit = data['type'] == 'Credit';
                  return ListTile(
                    dense: true,
                    leading: Icon(
                      isCredit ? Icons.arrow_downward : Icons.arrow_upward,
                      color: isCredit ? Colors.green : Colors.red,
                    ),
                    title: Text(data['description'] ?? ''),
                    subtitle: Text(
                      date == null
                          ? ''
                          : DateFormat('dd MMM yyyy').format(date),
                    ),
                    trailing: Text(
                      "${isCredit ? '+' : '-'}${(data['amount'] as num).toDouble().toStringAsFixed(0)}",
                      style: TextStyle(
                        color: isCredit ? Colors.green : Colors.red,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("Close"),
          ),
        ],
      ),
    );
  }

  Future<void> _loadTransactions() async {
    final cached = await OfflineLedgerStore.getCachedTransactions();
    if (mounted) {
      setState(() {
        _transactions = cached.map((t) {
          final ms = (t['timeMillis'] as num?)?.toInt() ?? 0;
          return {...t, 'time': DateTime.fromMillisecondsSinceEpoch(ms)};
        }).toList();
      });
    }
    await OfflineLedgerStore.syncPendingTransactions();
    FirebaseFirestore.instance
        .collection('ledger')
        .orderBy('time', descending: true)
        .snapshots()
        .listen((snapshot) async {
          final docs = snapshot.docs;
          final List<Map<String, dynamic>> loaded = [];
          for (var doc in docs) {
            final data = doc.data();
            final ts = (data['time'] as Timestamp?)?.toDate() ?? DateTime.now();
            loaded.add({
              'id': doc.id,
              'description': data['description'] ?? '',
              'amount': (data['amount'] as num?)?.toDouble() ?? 0.0,
              'type': data['type'] ?? 'Income',
              'time': ts,
              'timeMillis': ts.millisecondsSinceEpoch,
            });
          }
          if (mounted) {
            setState(() {
              _transactions = loaded;
            });
          }
        });
  }

  void _addTransaction() async {
    final desc = _descriptionController.text.trim();
    final amountText = _amountController.text.trim();
    if (desc.isEmpty || amountText.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Please enter description and amount")),
      );
      return;
    }
    final amount = double.tryParse(amountText);
    if (amount == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text("Invalid amount")));
      return;
    }
    final id = OfflineLedgerStore.generateId();
    final now = DateTime(
      _selectedDateRange.start.year,
      _selectedDateRange.start.month,
      _selectedDateRange.start.day,
      DateTime.now().hour,
      DateTime.now().minute,
    );
    final txnMap = {
      'id': id,
      'description': desc,
      'amount': amount,
      'type': _type,
      'time': now,
      'timeMillis': now.millisecondsSinceEpoch,
    };
    setState(() {
      _transactions.insert(0, txnMap);
      _descriptionController.clear();
      _amountController.clear();
    });
    Navigator.pop(context);
    final cacheMap = Map<String, dynamic>.from(txnMap);
    cacheMap.remove('time');
    cacheMap['isPending'] = true;
    await OfflineLedgerStore.upsertTransaction(cacheMap);
    await OfflineLedgerStore.enqueuePendingTransaction(cacheMap);
    try {
      await FirebaseFirestore.instance.collection('ledger').doc(id).set({
        'description': txnMap['description'],
        'amount': txnMap['amount'],
        'type': txnMap['type'],
        'time': Timestamp.fromDate(now),
      });
      await OfflineLedgerStore.removePendingTransaction(id);
    } catch (e) {}
  }

  void _deleteTransaction(String id) async {
    setState(() {
      _transactions.removeWhere((t) => t['id'] == id);
    });
    await OfflineLedgerStore.deleteTransaction(id);
    try {
      await FirebaseFirestore.instance.collection('ledger').doc(id).delete();
    } catch (e) {}
  }

  void _showAddDialog() {
    _descriptionController.clear();
    _amountController.clear();
    _type = 'Income';
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text("Add Transaction"),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: RadioListTile<String>(
                      title: const Text("Income"),
                      value: "Income",
                      groupValue: _type,
                      onChanged: (v) => setDialogState(() {
                        _type = v!;
                      }),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  Expanded(
                    child: RadioListTile<String>(
                      title: const Text("Expense"),
                      value: "Expense",
                      groupValue: _type,
                      onChanged: (v) => setDialogState(() {
                        _type = v!;
                      }),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ],
              ),
              TextField(
                controller: _descriptionController,
                decoration: const InputDecoration(labelText: "Description"),
                textCapitalization: TextCapitalization.sentences,
              ),
              TextField(
                controller: _amountController,
                decoration: const InputDecoration(labelText: "Amount"),
                keyboardType: TextInputType.number,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text("Cancel"),
            ),
            ElevatedButton(
              onPressed: _addTransaction,
              child: const Text("Add"),
            ),
          ],
        ),
      ),
    );
  }

  void _showStockSpendDialog() {
    final amtCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Purchase Stock (Deduct)"),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              "Available Reserve: Rs. ${_stockFundBalance.toStringAsFixed(0)}",
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: amtCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: "Amount",
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: descCtrl,
              decoration: const InputDecoration(
                labelText: "Supplier / Description",
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("Cancel"),
          ),
          ElevatedButton(
            onPressed: () =>
                _processStockSpend(ctx, amtCtrl.text, descCtrl.text),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            child: const Text("Deduct"),
          ),
        ],
      ),
    );
  }

  Future<void> _processStockSpend(
    BuildContext ctx,
    String amountStr,
    String desc,
  ) async {
    final amount = double.tryParse(amountStr);
    if (amount == null || amount <= 0) return;
    await FirebaseFirestore.instance.collection('stock_ledger').add({
      'amount': amount,
      'description': desc,
      'date': FieldValue.serverTimestamp(),
    });
    if (mounted) {
      Navigator.pop(ctx);
      _loadGlobalTotals();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text("Stock purchase recorded")));
    }
  }

  @override
  Widget build(BuildContext context) {
    final medicationProfit = (_pharmacySales - _pharmacyFees) - _pharmacyCOGS;
    final owner1Amount = medicationProfit * (_owner1Percent / 100);
    final owner2Amount = medicationProfit * (_owner2Percent / 100);
    final isSingleDay = _selectedDateRange.duration.inDays == 0;
    final dateLabel = isSingleDay
        ? DateFormat('dd MMM yyyy').format(_selectedDateRange.start)
        : "${DateFormat('dd MMM').format(_selectedDateRange.start)} - ${DateFormat('dd MMM yyyy').format(_selectedDateRange.end)}";

    return Scaffold(
      appBar: AppBar(
        title: const Text("Daily Ledger"),
        actions: [
          TextButton.icon(
            onPressed: _pickDateRange,
            icon: const Icon(Icons.calendar_today, color: Colors.white),
            label: Text(
              dateLabel,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _showAddDialog,
        child: const Icon(Icons.add),
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            // SECTION 0: GRAND TOTALS
            Card(
              margin: const EdgeInsets.all(12),
              color: Colors.indigo.shade50,
              elevation: 4,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: _loadingGlobalTotals
                    ? const Center(child: CircularProgressIndicator())
                    : Column(
                        children: [
                          const Text(
                            "Grand Totals & Reserves",
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: Colors.indigo,
                            ),
                          ),
                          const Divider(),
                          IntrinsicHeight(
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceAround,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  child: _buildTotalItem(
                                    "Stock Reserve",
                                    _stockFundBalance,
                                    Colors.blue.shade800,
                                    onTap: _showStockSpendDialog,
                                    isActionable: true,
                                    onHistory: _showStockHistory,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _buildTotalItem(
                                    "Trust Welfare",
                                    _trustBalances.fold(0, (p, c) => p + c),
                                    Colors.teal.shade800,
                                    onHistory: _showTrustHistory,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _buildTotalItem(
                                    "Owner 1 (75%)",
                                    _shareholderTotalLiability,
                                    Colors.purple.shade800,
                                    onTap: () =>
                                        _showOwnerLedger('Owner 1', 75.0),
                                    isActionable: true,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _buildTotalItem(
                                    "Owner 2 (25%)",
                                    _owner2TotalLiability,
                                    Colors.deepOrange.shade800,
                                    onTap: () =>
                                        _showOwnerLedger('Owner 2', 25.0),
                                    isActionable: true,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          const Text("Grand Total Asset/Liability"),
                          Text(
                            "Rs. ${(_stockFundBalance + _trustBalances.fold(0, (p, c) => p + c) + _shareholderTotalLiability + _owner2TotalLiability).toStringAsFixed(0)}",
                            style: const TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.bold,
                              color: Colors.indigo,
                            ),
                          ),
                        ],
                      ),
              ),
            ),
            // SECTION 1: PHARMACY DATA
            Card(
              margin: const EdgeInsets.all(12),
              elevation: 3,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Flexible(
                          child: Text(
                            "1. Pharmacy Calculation",
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        TextButton.icon(
                          onPressed: _pickDateRange,
                          icon: const Icon(Icons.date_range, size: 18),
                          label: Text(
                            isSingleDay ? "Single Day" : "Date Range",
                            style: const TextStyle(fontSize: 12),
                          ),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                        ),
                      ],
                    ),
                    const Divider(),
                    if (_loadingPharmacy)
                      const Center(child: CircularProgressIndicator())
                    else
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          _buildSummaryItem(
                            "Total Sales",
                            _pharmacySales,
                            Colors.blue,
                          ),
                          _buildSummaryItem(
                            "COGS (Purchase)",
                            _pharmacyCOGS,
                            Colors.orange,
                          ),
                          _buildSummaryItem(
                            "Medication Profit",
                            medicationProfit,
                            Colors.green,
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
            // SECTION 2: PROFIT DIVISION
            Card(
              margin: const EdgeInsets.symmetric(horizontal: 12),
              elevation: 3,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Flexible(
                          child: Text(
                            "2. Profit Division (Fixed Shares)",
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const Divider(),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          "Owner 1 (75%)",
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        Text(
                          "Rs. ${owner1Amount.toStringAsFixed(0)}",
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            color: Colors.teal,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          "Owner 2 (25%)",
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        Text(
                          "Rs. ${owner2Amount.toStringAsFixed(0)}",
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            color: Colors.teal,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.teal.shade50,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        "Medication Profit (after fees): Rs. ${medicationProfit.toStringAsFixed(0)}",
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          color: Colors.teal,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // SECTION 3: TRUST WELFARE
            Card(
              margin: const EdgeInsets.all(12),
              elevation: 3,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      "3. Trust Welfare",
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const Divider(),
                    if (_loadingTrust)
                      const Center(child: CircularProgressIndicator())
                    else
                      Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: ElevatedButton.icon(
                                  onPressed: () => _showDistributeDialog(),
                                  icon: const Icon(Icons.add_circle_outline),
                                  label: const Text("Add Daily Fund"),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.teal,
                                    foregroundColor: Colors.white,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              OutlinedButton.icon(
                                onPressed: () => _showEditCategoriesDialog(),
                                icon: const Icon(Icons.edit),
                                label: const Text("Edit Categories"),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          GridView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 4,
                                  childAspectRatio: 0.75,
                                  crossAxisSpacing: 8,
                                  mainAxisSpacing: 8,
                                ),
                            itemCount: 8,
                            itemBuilder: (context, index) {
                              final balance = _trustBalances[index];
                              return Card(
                                color: Colors.teal.shade50,
                                elevation: 2,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: InkWell(
                                  onTap: () => _showSpendDialog(index),
                                  borderRadius: BorderRadius.circular(8),
                                  child: Padding(
                                    padding: const EdgeInsets.all(8.0),
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Text(
                                          _trustCategoryNames[index],
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 11,
                                          ),
                                          textAlign: TextAlign.center,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          "Rs. ${balance.toStringAsFixed(0)}",
                                          style: TextStyle(
                                            color: balance > 0
                                                ? Colors.teal.shade800
                                                : Colors.grey,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.white,
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                            border: Border.all(
                                              color: Colors.teal.shade200,
                                            ),
                                          ),
                                          child: const Text(
                                            "Spend",
                                            style: TextStyle(
                                              fontSize: 10,
                                              color: Colors.teal,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
            // SECTION 4: MANUAL LEDGER
            Card(
              margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    const Text(
                      "Manual Expenses / Income",
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _buildSummaryItem("Income", _totalIncome, Colors.green),
                        _buildSummaryItem("Expense", _totalExpense, Colors.red),
                        _buildSummaryItem(
                          "Balance",
                          _manualBalance,
                          _manualBalance >= 0 ? Colors.teal : Colors.red,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _filteredTransactions.length,
              itemBuilder: (context, index) {
                final t = _filteredTransactions[index];
                final isIncome = t['type'] == 'Income';
                return ListTile(
                  leading: CircleAvatar(
                    backgroundColor: isIncome
                        ? Colors.green[100]
                        : Colors.red[100],
                    child: Icon(
                      isIncome ? Icons.arrow_downward : Icons.arrow_upward,
                      color: isIncome ? Colors.green : Colors.red,
                    ),
                  ),
                  title: Text(t['description']),
                  subtitle: Text(DateFormat('hh:mm a').format(t['time'])),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        "${isIncome ? '+' : '-'}${t['amount'].toStringAsFixed(0)}",
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          color: isIncome ? Colors.green : Colors.red,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete, color: Colors.grey),
                        onPressed: () =>
                            _deleteTransaction(t['id']?.toString() ?? ''),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTotalItem(
    String label,
    double amount,
    Color color, {
    VoidCallback? onTap,
    bool isActionable = false,
    VoidCallback? onHistory,
  }) {
    return InkWell(
      onTap: onTap ?? onHistory,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        decoration: (isActionable || onHistory != null)
            ? BoxDecoration(
                border: Border.all(color: color.withOpacity(0.3)),
                borderRadius: BorderRadius.circular(8),
                color: Colors.white.withOpacity(0.5),
              )
            : null,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              children: [
                Text(
                  label,
                  style: TextStyle(fontSize: 12, color: Colors.grey[700]),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 4),
                Text(
                  amount.toStringAsFixed(0),
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
                if (isActionable)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.remove_circle_outline,
                          size: 14,
                          color: color,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          "Use Fund",
                          style: TextStyle(fontSize: 10, color: color),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            if (onHistory != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: GestureDetector(
                  onTap: onHistory,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.history, size: 14, color: Colors.grey),
                      const SizedBox(width: 4),
                      const Text(
                        "History",
                        style: TextStyle(fontSize: 10, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryItem(String label, double amount, Color color) {
    return Column(
      children: [
        Text(label, style: const TextStyle(fontSize: 12)),
        const SizedBox(height: 4),
        Text(
          amount.toStringAsFixed(0),
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
      ],
    );
  }

  void _showDistributeDialog() {
    final ctrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Add Daily Trust Fund"),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text("Amount will be distributed equally into 8 categories."),
            const SizedBox(height: 10),
            TextField(
              controller: ctrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: "Amount",
                border: OutlineInputBorder(),
              ),
              autofocus: true,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("Cancel"),
          ),
          ElevatedButton(
            onPressed: () {
              final val = double.tryParse(ctrl.text);
              if (val != null) {
                _distributeTrustFund(val);
                Navigator.pop(ctx);
              }
            },
            child: const Text("Distribute"),
          ),
        ],
      ),
    );
  }

  void _showSpendDialog(int index) {
    final amtCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text("Spend from ${_trustCategoryNames[index]}"),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              "Current Balance: Rs. ${_trustBalances[index].toStringAsFixed(0)}",
            ),
            const SizedBox(height: 10),
            TextField(
              controller: amtCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: "Amount",
                border: OutlineInputBorder(),
              ),
              autofocus: true,
            ),
            const SizedBox(height: 10),
            TextField(
              controller: descCtrl,
              decoration: const InputDecoration(
                labelText: "Description / Reason",
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("Cancel"),
          ),
          ElevatedButton(
            onPressed: () {
              final val = double.tryParse(amtCtrl.text);
              if (val != null) {
                _spendTrustFund(index, val, descCtrl.text);
                Navigator.pop(ctx);
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            child: const Text("Spend"),
          ),
        ],
      ),
    );
  }

  void _showEditCategoriesDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Rename Categories"),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: 8,
            itemBuilder: (context, index) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: TextFormField(
                  initialValue: _trustCategoryNames[index],
                  decoration: InputDecoration(
                    labelText: "Category ${index + 1}",
                    isDense: true,
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (val) => _renameTrustCategory(index, val),
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("Done"),
          ),
        ],
      ),
    );
  }

  void _showOwnerLedger(String ownerName, double percent) {
    showDialog(
      context: context,
      builder: (context) =>
          ShareholderLedgerDialog(ownerName: ownerName, percent: percent),
    );
  }
}

class ShareholderLedgerDialog extends StatefulWidget {
  final String ownerName;
  final double percent;
  const ShareholderLedgerDialog({
    super.key,
    required this.ownerName,
    required this.percent,
  });

  @override
  State<ShareholderLedgerDialog> createState() =>
      _ShareholderLedgerDialogState();
}

class _ShareholderLedgerDialogState extends State<ShareholderLedgerDialog> {
  final TextEditingController _amountCtrl = TextEditingController();
  final TextEditingController _descCtrl = TextEditingController();
  String _type = 'Credit';
  double _ownerProfitShare = 0.0;
  bool _loadingShare = true;

  @override
  void initState() {
    super.initState();
    _calculateOwnerShare();
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _calculateOwnerShare() async {
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('pharmacy_invoices')
          .get();
      double totalMedicationProfit = 0.0;
      for (var doc in snapshot.docs) {
        final data = doc.data();
        final isRefund = (data['type']?.toString().toLowerCase()) == 'refund';
        final net = (data['netTotal'] as num?)?.toDouble() ?? 0.0;
        final cost = (data['cogs'] as num?)?.toDouble() ?? 0.0;
        final fees = List<Map<String, dynamic>>.from(data['fees'] ?? []);
        double invoiceFees = 0;
        for (final fee in fees) {
          invoiceFees += (fee['amount'] as num?)?.toDouble() ?? 0;
        }
        final medProfit = (net - invoiceFees) - cost;
        if (isRefund) {
          totalMedicationProfit -= medProfit;
        } else {
          totalMedicationProfit += medProfit;
        }
      }
      _ownerProfitShare = totalMedicationProfit * (widget.percent / 100);
      if (mounted) setState(() => _loadingShare = false);
    } catch (e) {
      debugPrint("Error: $e");
      if (mounted) setState(() => _loadingShare = false);
    }
  }

  Future<void> _addTransaction() async {
    final amount = double.tryParse(_amountCtrl.text);
    if (amount == null || amount <= 0) return;
    await FirebaseFirestore.instance.collection('shareholder_ledger').add({
      'shareholderName': widget.ownerName,
      'amount': amount,
      'type': _type,
      'description': _descCtrl.text.trim(),
      'date': FieldValue.serverTimestamp(),
    });
    _amountCtrl.clear();
    _descCtrl.clear();
    if (mounted) Navigator.pop(context);
  }

  Future<void> _deleteTransaction(String docId) async {
    await FirebaseFirestore.instance
        .collection('shareholder_ledger')
        .doc(docId)
        .delete();
  }

  void _showAddDialog() {
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setSt) => AlertDialog(
          title: Text("Add Entry for ${widget.ownerName}"),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: RadioListTile<String>(
                      title: const Text("Add (Credit)"),
                      value: "Credit",
                      groupValue: _type,
                      onChanged: (v) => setSt(() {
                        _type = v!;
                      }),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  Expanded(
                    child: RadioListTile<String>(
                      title: const Text("Withdraw (Debit)"),
                      value: "Debit",
                      groupValue: _type,
                      onChanged: (v) => setSt(() {
                        _type = v!;
                      }),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ],
              ),
              TextField(
                controller: _amountCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: "Amount"),
              ),
              TextField(
                controller: _descCtrl,
                decoration: const InputDecoration(labelText: "Description"),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text("Cancel"),
            ),
            ElevatedButton(
              onPressed: _addTransaction,
              child: const Text("Save"),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text("${widget.ownerName}'s Ledger"),
      content: SizedBox(
        width: double.maxFinite,
        child: StreamBuilder<QuerySnapshot>(
          stream: FirebaseFirestore.instance
              .collection('shareholder_ledger')
              .where('shareholderName', isEqualTo: widget.ownerName)
              .snapshots(),
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(child: Text("Error: ${snapshot.error}"));
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final docs = List<QueryDocumentSnapshot>.from(snapshot.data!.docs);
            docs.sort((a, b) {
              final tA = (a['date'] as Timestamp?)?.toDate() ?? DateTime.now();
              final tB = (b['date'] as Timestamp?)?.toDate() ?? DateTime.now();
              return tB.compareTo(tA);
            });
            double manualBalance = 0;
            for (var doc in docs) {
              final data = doc.data() as Map<String, dynamic>;
              final amt = (data['amount'] as num).toDouble();
              if (data['type'] == 'Credit')
                manualBalance += amt;
              else
                manualBalance -= amt;
            }
            final totalBalance = _ownerProfitShare + manualBalance;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_loadingShare)
                  const Padding(
                    padding: EdgeInsets.all(8.0),
                    child: LinearProgressIndicator(),
                  )
                else
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.purple.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text("Profit Share (${widget.percent.toInt()}%):"),
                            Text(
                              "Rs. ${_ownerProfitShare.toStringAsFixed(0)}",
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text("Manual Adjustments:"),
                            Text(
                              "Rs. ${manualBalance.toStringAsFixed(0)}",
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: manualBalance >= 0
                                    ? Colors.green
                                    : Colors.red,
                              ),
                            ),
                          ],
                        ),
                        const Divider(),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              "Total Balance:",
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                            Text(
                              "Rs. ${totalBalance.toStringAsFixed(0)}",
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 18,
                                color: totalBalance >= 0
                                    ? Colors.purple
                                    : Colors.red,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 10),
                const Text(
                  "Manual Transactions",
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
                const Divider(height: 10),
                Expanded(
                  child: docs.isEmpty
                      ? const Center(child: Text("No manual adjustments yet"))
                      : ListView.builder(
                          shrinkWrap: true,
                          itemCount: docs.length,
                          itemBuilder: (context, index) {
                            final doc = docs[index];
                            final data = doc.data() as Map<String, dynamic>;
                            final isCredit = data['type'] == 'Credit';
                            final date = (data['date'] as Timestamp?)?.toDate();
                            return ListTile(
                              dense: true,
                              leading: Icon(
                                isCredit
                                    ? Icons.arrow_downward
                                    : Icons.arrow_upward,
                                color: isCredit ? Colors.green : Colors.red,
                              ),
                              title: Text(data['description'] ?? ''),
                              subtitle: Text(
                                date != null
                                    ? DateFormat('dd MMM yyyy').format(date)
                                    : '',
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    "${isCredit ? '+' : '-'}Rs. ${data['amount']}",
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: isCredit
                                          ? Colors.green
                                          : Colors.red,
                                    ),
                                  ),
                                  IconButton(
                                    icon: const Icon(
                                      Icons.delete,
                                      size: 18,
                                      color: Colors.grey,
                                    ),
                                    onPressed: () => _deleteTransaction(doc.id),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text("Close"),
        ),
        ElevatedButton(
          onPressed: _showAddDialog,
          child: const Text("Add Transaction"),
        ),
      ],
    );
  }
}
