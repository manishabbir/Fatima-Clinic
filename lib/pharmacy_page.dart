import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';

import 'offline/offline_pharmacy_store.dart';

class PharmacyPage extends StatefulWidget {
  final List<Map<String, dynamic>> prescriptions;

  const PharmacyPage({super.key, required this.prescriptions});

  @override
  State<PharmacyPage> createState() => _PharmacyPageState();
}

class _PharmacyPageState extends State<PharmacyPage> {
  int _selectedIndex = 0;

  static const double _twoPaneMinWidth = 900;

  // Inventory: drugName -> {stock: int, purchaseRate: double, saleRate: double}
  Map<String, Map<String, dynamic>> _inventory = {};

  // Cart: drugName -> {quantity: int, saleRate: double}
  final Map<String, Map<String, dynamic>> _cart = {};

  // Non-inventory fees: [{name: String, amount: double}]
  final List<Map<String, dynamic>> _fees = [];

  bool _isLoading = true;
  bool _isProcessingSale = false; // Prevents multiple invoice creation
  bool _isProcessingRefund = false;

  final TextEditingController _medicineSearchController =
      TextEditingController();
  final FocusNode _medicineSearchFocusNode = FocusNode();
  final TextEditingController _inventorySearchController =
      TextEditingController();

  DateTimeRange? _reportsRange;

  final CollectionReference _inventoryCollection = FirebaseFirestore.instance
      .collection('pharmacy_inventory');

  @override
  void initState() {
    super.initState();
    _loadInventoryFromFirestore();
  }

  @override
  void dispose() {
    _medicineSearchController.dispose();
    _medicineSearchFocusNode.dispose();
    _inventorySearchController.dispose();
    super.dispose();
  }

  DateTimeRange _effectiveReportsRange() {
    final now = DateTime.now();
    final range =
        _reportsRange ??
        DateTimeRange(start: DateTime(now.year, now.month, 1), end: now);

    final start = DateTime(
      range.start.year,
      range.start.month,
      range.start.day,
    );
    final end = DateTime(
      range.end.year,
      range.end.month,
      range.end.day,
      23,
      59,
      59,
      999,
    );
    return DateTimeRange(start: start, end: end);
  }

  Future<void> _pickReportsRange() async {
    final now = DateTime.now();
    final selected = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: _effectiveReportsRange(),
    );

    if (selected != null && mounted) {
      setState(() {
        _reportsRange = selected;
      });
    }
  }

  DateTime? _invoiceDateTimeFromData(Map<String, dynamic> data) {
    final ts = data['dateTime'];
    if (ts is Timestamp) return ts.toDate();

    final dateString = data['dateString']?.toString();
    final timeString = data['timeString']?.toString();
    if (dateString == null || dateString.trim().isEmpty) return null;

    try {
      if (timeString != null && timeString.trim().isNotEmpty) {
        return DateTime.parse('${dateString}T${timeString}');
      }
      return DateTime.parse(dateString);
    } catch (_) {
      return null;
    }
  }

  double _invoiceGrandTotal(Map<String, dynamic> data) {
    final net = data['netTotal'] ?? data['grandTotal'];
    if (net is num) return net.toDouble();

    final items = List<Map<String, dynamic>>.from(data['items'] ?? []);
    double sum = 0;
    for (final item in items) {
      final total = item['total'];
      if (total is num) {
        sum += total.toDouble();
        continue;
      }
      final qty = (item['quantity'] as num?)?.toDouble() ?? 0;
      final rate = (item['saleRate'] as num?)?.toDouble() ?? 0;
      sum += qty * rate;
    }
    return sum;
  }

  int _invoiceItemCount(Map<String, dynamic> data) {
    final items = List<Map<String, dynamic>>.from(data['items'] ?? []);
    int count = 0;
    for (final item in items) {
      count += (item['quantity'] as num?)?.toInt() ?? 0;
    }
    return count;
  }

  Future<void> _showInvoicePopup(QueryDocumentSnapshot doc) async {
    final data = doc.data() as Map<String, dynamic>;
    final typeRaw = data['type']?.toString().toLowerCase();
    final txnType = typeRaw == 'refund' ? 'Refund' : 'Sale';
    final dt = _invoiceDateTimeFromData(data);
    final items = List<Map<String, dynamic>>.from(data['items'] ?? []);
    final gross =
        (data['grossTotal'] as num?)?.toDouble() ?? _invoiceGrandTotal(data);
    final discount = (data['discount'] as num?)?.toDouble() ?? 0;
    final netTotal = _invoiceGrandTotal(data);

    // Load fees from saved invoice data
    final savedFees = List<Map<String, dynamic>>.from(data['fees'] ?? []);

    await showDialog<void>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text('$txnType Invoice'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (dt != null)
                    Text(
                      DateFormat('yyyy-MM-dd HH:mm').format(dt),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  const SizedBox(height: 12),
                  // Medication items
                  ...items.map((item) {
                    final name = item['drugName']?.toString() ?? 'Unknown';
                    final qty = (item['quantity'] as num?)?.toInt() ?? 0;
                    final rate = (item['saleRate'] as num?)?.toDouble() ?? 0;
                    final lineTotal =
                        (item['total'] as num?)?.toDouble() ?? (qty * rate);

                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(child: Text('$name × $qty @ Rs. $rate')),
                          Text('Rs. ${lineTotal.toStringAsFixed(2)}'),
                        ],
                      ),
                    );
                  }),
                  // Fee items from saved invoice
                  if (savedFees.isNotEmpty) ...[
                    const Padding(
                      padding: EdgeInsets.only(top: 8, bottom: 4),
                      child: Text(
                        'Fees:',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    ...savedFees.map((fee) {
                      final feeName = fee['name']?.toString() ?? 'Fee';
                      final feeAmt = (fee['amount'] as num?)?.toDouble() ?? 0;
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(child: Text('   Fee: $feeName')),
                            Text('Rs. ${feeAmt.toStringAsFixed(2)}'),
                          ],
                        ),
                      );
                    }),
                  ],
                  const Divider(),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Gross',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text('Rs. ${gross.toStringAsFixed(2)}'),
                    ],
                  ),
                  if (discount > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Discount',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            '-Rs. ${discount.toStringAsFixed(2)}',
                            style: const TextStyle(color: Colors.red),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 6),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Net Total',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Text(
                        'Rs. ${netTotal.toStringAsFixed(2)}',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Colors.teal,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _confirmAndDeleteInvoice(QueryDocumentSnapshot doc) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Receipt'),
        content: const Text(
          'Delete this invoice/receipt? This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      await FirebaseFirestore.instance
          .collection('pharmacy_invoices')
          .doc(doc.id)
          .delete();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Receipt deleted')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Failed to delete: $e')));
      }
    }
  }

  Future<void> _loadInventoryFromFirestore() async {
    try {
      // Load cached inventory first (works offline).
      final cached = await OfflinePharmacyStore.getCachedInventory();
      if (cached.isNotEmpty && mounted) {
        setState(() {
          _inventory = cached;
          _isLoading = false;
        });
      }

      final snapshot = await _inventoryCollection.get(
        const GetOptions(source: Source.serverAndCache),
      );
      final Map<String, Map<String, dynamic>> loadedInventory = {};

      for (var doc in snapshot.docs) {
        final data = doc.data() as Map<String, dynamic>;
        loadedInventory[doc.id] = {
          'stock': (data['stock'] as num).toInt(),
          'purchaseRate': (data['purchaseRate'] as num).toDouble(),
          'saleRate': (data['saleRate'] as num).toDouble(),
        };
      }

      // If no data on the server, initialize with defaults.
      // Important: don't write defaults when we're offline and only have cache.
      if (loadedInventory.isEmpty && !snapshot.metadata.isFromCache) {
        loadedInventory.addAll({
          'Paracetamol': {'stock': 200, 'purchaseRate': 3.0, 'saleRate': 5.0},
          'Amoxicillin': {'stock': 150, 'purchaseRate': 8.0, 'saleRate': 12.0},
          'Ibuprofen': {'stock': 180, 'purchaseRate': 5.5, 'saleRate': 8.0},
          'Metformin': {'stock': 300, 'purchaseRate': 10.0, 'saleRate': 15.0},
          'Aspirin': {'stock': 250, 'purchaseRate': 2.5, 'saleRate': 4.0},
          'Cetirizine': {'stock': 120, 'purchaseRate': 7.0, 'saleRate': 10.0},
          'Omeprazole': {'stock': 100, 'purchaseRate': 15.0, 'saleRate': 20.0},
          'Atorvastatin': {'stock': 80, 'purchaseRate': 25.0, 'saleRate': 35.0},
          'Losartan': {'stock': 90, 'purchaseRate': 18.0, 'saleRate': 25.0},
          'Vitamin C': {'stock': 400, 'purchaseRate': 2.0, 'saleRate': 3.0},
        });
        await _saveAllToFirestore(loadedInventory);
      }

      // Update local cache.
      await OfflinePharmacyStore.saveCachedInventory(loadedInventory);

      setState(() {
        _inventory = loadedInventory;
        _isLoading = false;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error loading inventory: $e')));
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _saveAllToFirestore(
    Map<String, Map<String, dynamic>> inventory,
  ) async {
    final batch = FirebaseFirestore.instance.batch();
    inventory.forEach((drugName, data) {
      final docRef = _inventoryCollection.doc(drugName);
      batch.set(docRef, {
        'stock': data['stock'],
        'purchaseRate': data['purchaseRate'],
        'saleRate': data['saleRate'],
      });
    });
    await batch.commit();
  }

  Future<void> _updateDrugInFirestore(String drugName) async {
    final data = _inventory[drugName];
    if (data == null) return;

    await _inventoryCollection.doc(drugName).set({
      'stock': data['stock'],
      'purchaseRate': data['purchaseRate'],
      'saleRate': data['saleRate'],
    });
  }

  double get _grandTotal {
    double total = 0;
    _cart.forEach((drugName, data) {
      total += data['quantity'] * data['saleRate'];
    });
    for (final fee in _fees) {
      total += (fee['amount'] as num).toDouble();
    }
    return total;
  }

  void _addToCart(String drugName, int quantity) {
    final inventoryData = _inventory[drugName];
    if (inventoryData == null) return;

    setState(() {
      if (_cart.containsKey(drugName)) {
        final currentQty = _cart[drugName]!['quantity'];
        final newQty = currentQty + quantity;
        if (newQty <= inventoryData['stock']) {
          _cart[drugName]!['quantity'] = newQty;
        }
      } else {
        if (quantity <= inventoryData['stock']) {
          _cart[drugName] = {
            'quantity': quantity,
            'saleRate': inventoryData['saleRate'],
          };
        }
      }
    });
  }

  void _removeFromCart(String drugName) {
    setState(() {
      _cart.remove(drugName);
    });
  }

  void _incrementCartItem(String drugName) {
    final inventoryData = _inventory[drugName];
    if (inventoryData == null) return;
    final maxStock = (inventoryData['stock'] as num?)?.toInt() ?? 0;
    setState(() {
      final current = (_cart[drugName]?['quantity'] as num?)?.toInt() ?? 0;
      if (current < maxStock) {
        _cart[drugName]!['quantity'] = current + 1;
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Only $maxStock available for $drugName')),
        );
      }
    });
  }

  void _decrementCartItem(String drugName) {
    setState(() {
      final current = (_cart[drugName]?['quantity'] as num?)?.toInt() ?? 0;
      if (current <= 1) {
        _cart.remove(drugName);
      } else {
        _cart[drugName]!['quantity'] = current - 1;
      }
    });
  }

  Future<void> _showQuantityDialog(String drugName) async {
    final inventoryData = _inventory[drugName];
    if (inventoryData == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Drug "$drugName" not found in inventory')),
      );
      return;
    }

    int availableStock = inventoryData['stock'];
    double saleRate = inventoryData['saleRate'];

    int? quantity = await showDialog<int>(
      context: context,
      builder: (context) {
        final controller = TextEditingController();
        return AlertDialog(
          title: Text('Add $drugName'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Available Stock: $availableStock'),
              Text('Sale Rate: Rs. $saleRate per unit'),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Quantity',
                  border: OutlineInputBorder(),
                ),
                autofocus: true,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () {
                final input = controller.text.trim();
                if (input.isEmpty) return;
                final qty = int.tryParse(input);
                if (qty == null || qty <= 0) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Enter a valid quantity')),
                  );
                  return;
                }
                if (qty > availableStock) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Only $availableStock available')),
                  );
                  return;
                }
                Navigator.pop(context, qty);
              },
              child: const Text('Add'),
            ),
          ],
        );
      },
    );

    if (quantity != null) {
      _addToCart(drugName, quantity);
    }
  }

  Future<void> _showAddFeeDialog() async {
    final nameCtrl = TextEditingController();
    final amountCtrl = TextEditingController();

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Fee'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Fee Name (e.g. Consultation)',
                border: OutlineInputBorder(),
              ),
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: amountCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Amount (Rs.)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final name = nameCtrl.text.trim();
              final amountText = amountCtrl.text.trim();
              if (name.isEmpty || amountText.isEmpty) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(content: Text('Fill both fields')),
                );
                return;
              }
              final amount = double.tryParse(amountText);
              if (amount == null || amount <= 0) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(content: Text('Enter a valid amount')),
                );
                return;
              }
              Navigator.pop(ctx, {'name': name, 'amount': amount});
            },
            child: const Text('Add Fee'),
          ),
        ],
      ),
    );

    if (result != null && mounted) {
      setState(() {
        _fees.add(result);
      });
    }
  }

  Future<void> _completeSale() async {
    if (_cart.isEmpty && _fees.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Cart is empty')));
      return;
    }

    // Prevent multiple clicks
    if (_isProcessingSale) {
      return;
    }

    setState(() {
      _isProcessingSale = true;
    });

    final now = DateTime.now();
    double grossTotal = 0;
    double cogs = 0;
    const double discount = 0;

    final items = _cart.entries.map((entry) {
      final drugName = entry.key;
      final cartData = entry.value;
      final qty = (cartData['quantity'] as num).toInt();
      final saleRate = (cartData['saleRate'] as num).toDouble();
      final inv = _inventory[drugName];
      final purchaseRate = (inv?['purchaseRate'] as num?)?.toDouble() ?? 0.0;

      final lineGross = qty * saleRate;
      final lineCogs = qty * purchaseRate;
      grossTotal += lineGross;
      cogs += lineCogs;

      return {
        'drugName': drugName,
        'quantity': qty,
        'saleRate': saleRate,
        'purchaseRate': purchaseRate,
        'total': lineGross,
        'cogs': lineCogs,
      };
    }).toList();

    // Include fees in gross total
    double feesTotal = 0;
    for (final fee in _fees) {
      feesTotal += (fee['amount'] as num).toDouble();
    }
    grossTotal += feesTotal;

    final netTotal = grossTotal - discount;

    final invoiceData = {
      'type': 'sale',
      'dateTime': Timestamp.fromDate(now),
      'dateString': DateFormat('yyyy-MM-dd').format(now),
      'timeString': DateFormat('HH:mm:ss').format(now),
      'items': items,
      'fees': _fees.map((f) => Map<String, dynamic>.from(f)).toList(),
      // New reporting fields
      'grossTotal': grossTotal,
      'discount': discount,
      'netTotal': netTotal,
      'cogs': cogs,
      // Backwards compatibility with existing code
      'grandTotal': netTotal,
    };

    try {
      // Save invoice and get the doc ID
      final invoiceRef = await FirebaseFirestore.instance
          .collection('pharmacy_invoices')
          .add(invoiceData);
      final saleId = invoiceRef.id;

      // Update stock safely (only for medication items, not fees)
      final batch = FirebaseFirestore.instance.batch();
      _cart.forEach((drugName, data) {
        final newStock = _inventory[drugName]!['stock'] - data['quantity'];
        _inventory[drugName]!['stock'] = newStock;

        final docRef = _inventoryCollection.doc(drugName);
        batch.set(docRef, {
          'stock': newStock,
          'purchaseRate': _inventory[drugName]!['purchaseRate'],
          'saleRate': _inventory[drugName]!['saleRate'],
        }, SetOptions(merge: true));
      });

      await batch.commit();

      // Auto-distribute to Trust Welfare
      await _distributeToTrustWelfare(
        saleId: saleId,
        feesTotal: feesTotal,
        netTotal: netTotal,
        cogs: cogs,
      );

      setState(() {
        _cart.clear();
        _fees.clear();
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Sale completed and saved successfully'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error saving sale: $e')));
      }
    } finally {
      if (mounted) {
        setState(() {
          _isProcessingSale = false;
        });
      }
    }
  }

  /// Auto-distribute to Trust Welfare when a sale is completed.
  /// Formula per sale:
  ///   Fees = sum of invoice fees
  ///   Medication Profit = (netTotal - fees) - cogs
  ///   Owner 1 Share = Medication Profit × 75%
  ///   Trust Pool = Fees + Owner 1 Share
  ///   Trust Amount = Trust Pool ÷ 5
  ///   Per Category = Trust Amount ÷ 8
  /// Deduplication: tracked via saleId in 'trust_auto_log' collection.
  Future<void> _distributeToTrustWelfare({
    required String saleId,
    required double feesTotal,
    required double netTotal,
    required double cogs,
  }) async {
    // Check if this sale was already processed (dedup)
    try {
      final existingLog = await FirebaseFirestore.instance
          .collection('trust_auto_log')
          .doc(saleId)
          .get();
      if (existingLog.exists) {
        return; // Already processed, skip
      }
    } catch (_) {
      // If offline, skip auto-distribution to avoid duplicates on retry
      return;
    }

    // Calculate trust amount
    final medicationProfit = (netTotal - feesTotal) - cogs;
    final owner1Share = medicationProfit * 0.75;
    final trustPool = feesTotal + owner1Share;
    final trustAmount = trustPool / 5;
    final perCategory = trustAmount / 8;

    if (trustAmount <= 0) return;

    try {
      // 1. Update trust_config balances
      final configDoc = await FirebaseFirestore.instance
          .collection('ledger_settings')
          .doc('trust_config')
          .get();

      List<double> currentBalances = List.filled(8, 0.0);
      if (configDoc.exists) {
        final data = configDoc.data()!;
        currentBalances = List<double>.from(
          (data['balances'] as List?)?.map((e) => (e as num).toDouble()) ??
              currentBalances,
        );
      }

      // Ensure we have 8 categories
      while (currentBalances.length < 8) {
        currentBalances.add(0.0);
      }

      for (int i = 0; i < 8; i++) {
        currentBalances[i] = currentBalances[i] + perCategory;
      }

      await FirebaseFirestore.instance
          .collection('ledger_settings')
          .doc('trust_config')
          .set({'balances': currentBalances}, SetOptions(merge: true));

      // 2. Log the auto-distribution
      await FirebaseFirestore.instance.collection('trust_ledger').add({
        'type': 'Credit',
        'amount': trustAmount,
        'description':
            'Auto from Sale #${saleId.substring(0, 6)} (Fees: $feesTotal + Owner1: ${owner1Share.toStringAsFixed(1)})',
        'date': Timestamp.now(),
        'saleId': saleId,
        'isAuto': true,
      });

      // 3. Mark sale as processed (dedup)
      await FirebaseFirestore.instance
          .collection('trust_auto_log')
          .doc(saleId)
          .set({
            'processedAt': FieldValue.serverTimestamp(),
            'trustAmount': trustAmount,
            'perCategory': perCategory,
          });

      // 4. Add remaining trust pool amount to Manual ledger as Income
      // Remaining = Trust Pool - Trust Amount = Trust Pool × 4/5
      final remainingAmount = trustPool - trustAmount;
      if (remainingAmount > 0) {
        final now = DateTime.now();
        await FirebaseFirestore.instance.collection('ledger').add({
          'description':
              'Pharmacy Revenue from Sale #${saleId.substring(0, 6)}',
          'amount': remainingAmount,
          'type': 'Income',
          'time': Timestamp.fromDate(now),
        });
      }
    } catch (e) {
      debugPrint("Error distributing to trust welfare: $e");
      // Non-blocking: don't fail the sale if trust distribution fails
    }
  }

  /// Reverse auto-distributions when a refund is processed.
  /// Refunds contain only medication items (no fees returned).
  /// Uses the same proportional formula but in reverse (negative values).
  Future<void> _reverseTrustAndLedger({
    required String refundId,
    required double netTotal,
    required double cogs,
  }) async {
    // Check if this refund was already processed (dedup)
    try {
      final existingLog = await FirebaseFirestore.instance
          .collection('trust_auto_log')
          .doc(refundId)
          .get();
      if (existingLog.exists) {
        return; // Already processed, skip
      }
    } catch (_) {
      return; // If offline, skip to avoid duplicates
    }

    // Calculate reversal amounts (refund values are positive but represent
    // the return of items, so we negate them for the formula)
    // Refunds have no fees: feesTotal = 0
    final medicationProfit =
        (netTotal - 0) -
        cogs; // netTotal and cogs are already positive for refund items
    // Invert: a refund means profit is reduced
    final reversedMedProfit = medicationProfit * -1;
    final owner1Share = reversedMedProfit * 0.75;
    // Fees are not refunded, so trustPool = 0 + owner1Share
    final reversedTrustPool = owner1Share; // fees = 0 for refunds
    final reversedTrustAmount = reversedTrustPool / 5;
    final reversedPerCategory = reversedTrustAmount / 8;
    // Remaining for manual ledger: reversedTrustPool - reversedTrustAmount (both negative)
    final reversedRemaining = reversedTrustPool - reversedTrustAmount;

    if (reversedTrustAmount >= 0)
      return; // Only process if there's a reversal (negative)

    try {
      // 1. Update trust_config balances (subtract from each category)
      final configDoc = await FirebaseFirestore.instance
          .collection('ledger_settings')
          .doc('trust_config')
          .get();

      List<double> currentBalances = List.filled(8, 0.0);
      if (configDoc.exists) {
        final data = configDoc.data()!;
        currentBalances = List<double>.from(
          (data['balances'] as List?)?.map((e) => (e as num).toDouble()) ??
              currentBalances,
        );
      }

      while (currentBalances.length < 8) {
        currentBalances.add(0.0);
      }

      // Subtract the reversal amount (reversedPerCategory is negative)
      for (int i = 0; i < 8; i++) {
        currentBalances[i] = currentBalances[i] + reversedPerCategory;
      }

      await FirebaseFirestore.instance
          .collection('ledger_settings')
          .doc('trust_config')
          .set({'balances': currentBalances}, SetOptions(merge: true));

      // 2. Log the reversal in trust_ledger as Debit
      if (reversedTrustAmount < 0) {
        await FirebaseFirestore.instance.collection('trust_ledger').add({
          'type': 'Debit',
          'amount': reversedTrustAmount.abs(),
          'description':
              'Auto Reversal from Refund #${refundId.substring(0, 6)}',
          'date': Timestamp.now(),
          'refundId': refundId,
          'isAuto': true,
        });
      }

      // 3. Mark refund as processed (dedup)
      await FirebaseFirestore.instance
          .collection('trust_auto_log')
          .doc(refundId)
          .set({
            'processedAt': FieldValue.serverTimestamp(),
            'isRefund': true,
            'reversedAmount': reversedTrustAmount.abs(),
          });

      // 4. Add reversal to Manual ledger as Expense
      if (reversedRemaining < 0) {
        final absRemaining = reversedRemaining.abs();
        if (absRemaining > 0) {
          final now = DateTime.now();
          await FirebaseFirestore.instance.collection('ledger').add({
            'description':
                'Pharmacy Refund Reversal from #${refundId.substring(0, 6)}',
            'amount': absRemaining,
            'type': 'Expense',
            'time': Timestamp.fromDate(now),
          });
        }
      }
    } catch (e) {
      debugPrint("Error reversing trust and ledger: $e");
      // Non-blocking: don't fail the refund if reversal fails
    }
  }

  Future<void> _refundCart() async {
    if (_cart.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Cart is empty')));
      return;
    }

    if (_isProcessingRefund || _isProcessingSale) {
      return;
    }

    setState(() {
      _isProcessingRefund = true;
    });

    final now = DateTime.now();
    double grossTotal = 0;
    double cogs = 0;
    const double discount = 0;

    final items = _cart.entries.map((entry) {
      final drugName = entry.key;
      final cartData = entry.value;
      final qty = (cartData['quantity'] as num).toInt();
      final saleRate = (cartData['saleRate'] as num).toDouble();
      final inv = _inventory[drugName];
      final purchaseRate = (inv?['purchaseRate'] as num?)?.toDouble() ?? 0.0;

      final lineGross = qty * saleRate;
      final lineCogs = qty * purchaseRate;
      grossTotal += lineGross;
      cogs += lineCogs;

      return {
        'drugName': drugName,
        'quantity': qty,
        'saleRate': saleRate,
        'purchaseRate': purchaseRate,
        'total': lineGross,
        'cogs': lineCogs,
      };
    }).toList();

    final netTotal = grossTotal - discount;

    final refundData = {
      'type': 'refund',
      'dateTime': Timestamp.fromDate(now),
      'dateString': DateFormat('yyyy-MM-dd').format(now),
      'timeString': DateFormat('HH:mm:ss').format(now),
      'items': items,
      'grossTotal': grossTotal,
      'discount': discount,
      'netTotal': netTotal,
      'cogs': cogs,
      'grandTotal': netTotal,
    };

    try {
      // Save refund transaction and get the doc ID
      final refundRef = await FirebaseFirestore.instance
          .collection('pharmacy_invoices')
          .add(refundData);
      final refundId = refundRef.id;

      // Reverse auto-distributions (trust welfare + ledger)
      // Refunds only contain medication items (no fees)
      await _reverseTrustAndLedger(
        refundId: refundId,
        netTotal: netTotal,
        cogs: cogs,
      );

      // Add items back into inventory
      final batch = FirebaseFirestore.instance.batch();
      _cart.forEach((drugName, data) {
        final inv = _inventory[drugName];
        if (inv == null) return;
        final newStock = (inv['stock'] as int) + (data['quantity'] as int);
        inv['stock'] = newStock;

        final docRef = _inventoryCollection.doc(drugName);
        batch.set(docRef, {
          'stock': newStock,
          'purchaseRate': inv['purchaseRate'],
          'saleRate': inv['saleRate'],
        }, SetOptions(merge: true));
      });

      await batch.commit();

      setState(() {
        _cart.clear();
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Refund processed and stock restored')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error processing refund: $e')));
      }
    } finally {
      if (mounted) {
        setState(() {
          _isProcessingRefund = false;
        });
      }
    }
  }

  Future<void> _showEditInventoryDialog({String? existingDrugName}) async {
    final isEdit = existingDrugName != null;
    final nameController = TextEditingController(text: existingDrugName ?? '');
    final stockController = TextEditingController(
      text: isEdit ? _inventory[existingDrugName]!['stock'].toString() : '0',
    );
    final purchaseController = TextEditingController(
      text: isEdit
          ? _inventory[existingDrugName]!['purchaseRate'].toString()
          : '0.0',
    );
    final saleController = TextEditingController(
      text: isEdit
          ? _inventory[existingDrugName]!['saleRate'].toString()
          : '0.0',
    );

    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(isEdit ? 'Edit Drug' : 'Add New Drug'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                decoration: const InputDecoration(
                  labelText: 'Drug Name',
                  border: OutlineInputBorder(),
                ),
                textCapitalization: TextCapitalization.words,
                enabled: !isEdit,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: stockController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Current Stock',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: purchaseController,
                keyboardType: TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Purchase Rate (Rs.)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: saleController,
                keyboardType: TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Sale Rate (Rs.)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () async {
              final name = nameController.text.trim();
              final stockText = stockController.text.trim();
              final purchaseText = purchaseController.text.trim();
              final saleText = saleController.text.trim();

              if (name.isEmpty ||
                  stockText.isEmpty ||
                  purchaseText.isEmpty ||
                  saleText.isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('All fields are required')),
                );
                return;
              }

              final stock = int.tryParse(stockText);
              final purchaseRate = double.tryParse(purchaseText);
              final saleRate = double.tryParse(saleText);

              if (stock == null ||
                  purchaseRate == null ||
                  saleRate == null ||
                  stock < 0 ||
                  purchaseRate < 0 ||
                  saleRate < 0) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Enter valid numbers')),
                );
                return;
              }

              if (!isEdit && _inventory.containsKey(name)) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Drug already exists')),
                );
                return;
              }

              setState(() {
                if (isEdit && name != existingDrugName) {
                  _inventory.remove(existingDrugName);
                }
                _inventory[name] = {
                  'stock': stock,
                  'purchaseRate': purchaseRate,
                  'saleRate': saleRate,
                };
              });

              await _updateDrugInFirestore(name);

              if (mounted) {
                Navigator.pop(context, true);
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (result == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isEdit ? 'Drug updated successfully' : 'Drug added successfully',
          ),
        ),
      );
    }
  }

  Future<void> _deleteDrug(String drugName) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Drug'),
        content: Text(
          'Are you sure you want to delete "$drugName"? This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      setState(() {
        _inventory.remove(drugName);
      });
      await _inventoryCollection.doc(drugName).delete();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Drug deleted permanently')),
        );
      }
    }
  }

  Widget _buildSaleTab() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final isTwoPane = constraints.maxWidth >= _twoPaneMinWidth;

        if (isTwoPane) {
          return Row(
            children: [
              Expanded(flex: 3, child: _buildPrescriptionPanel()),
              const VerticalDivider(width: 1),
              Expanded(flex: 2, child: _buildInvoicePanel()),
            ],
          );
        }

        return Column(
          children: [
            Expanded(child: _buildPrescriptionPanel()),
            SizedBox(height: 320, child: _buildInvoicePanel()),
          ],
        );
      },
    );
  }

  Widget _buildPrescriptionPanel() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Card(
        elevation: 2,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Prescription Medicines (view only)',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: widget.prescriptions.isEmpty
                    ? const Center(
                        child: Text(
                          'No medicines in prescription.',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      )
                    : ListView.separated(
                        itemCount: widget.prescriptions.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 6),
                        itemBuilder: (context, index) {
                          final drug = widget.prescriptions[index];
                          final drugName = drug['drugName'] ?? 'Unknown Drug';
                          final form = drug['form'] ?? 'Form';
                          final dosage = drug['dosage'] ?? 'Dosage';
                          final frequency = drug['frequency'] ?? 'Frequency';
                          final duration = drug['duration'] ?? 'Duration';
                          final notes = drug['notes'] ?? 'Notes';

                          final inventoryData = _inventory[drugName];
                          final saleRate = inventoryData?['saleRate'] ?? 0.0;
                          final stock = inventoryData?['stock'] ?? 0;

                          return Card(
                            elevation: 0,
                            color: Colors.grey[50],
                            margin: EdgeInsets.zero,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          drugName,
                                          style: const TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      if (inventoryData != null)
                                        Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.end,
                                          children: [
                                            Text(
                                              'Rs. $saleRate/unit',
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w500,
                                                color: Colors.green,
                                              ),
                                            ),
                                            Text(
                                              'Stock: $stock',
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: stock > 0
                                                    ? Colors.black54
                                                    : Colors.red,
                                              ),
                                            ),
                                          ],
                                        )
                                      else
                                        const Text(
                                          'Not in inventory',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: Colors.red,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    "$form • $dosage • $frequency • $duration",
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Colors.black87,
                                    ),
                                  ),
                                  if (notes.isNotEmpty && notes != 'Notes')
                                    Padding(
                                      padding: const EdgeInsets.only(top: 2),
                                      child: Text(
                                        notes,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: Colors.black54,
                                          fontStyle: FontStyle.italic,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInvoicePanel() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Card(
        elevation: 3,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Medication Invoice',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              _buildMedicationSearch(),
              const SizedBox(height: 12),
              Expanded(
                child: (_cart.isEmpty && _fees.isEmpty)
                    ? const Center(
                        child: Text(
                          'No items added yet.',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      )
                    : ListView(
                        children: [
                          // Medication items
                          ..._cart.entries.map((entry) {
                            final drugName = entry.key;
                            final qty = entry.value['quantity'];
                            final rate = entry.value['saleRate'];
                            final itemTotal = qty * rate;
                            return ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                drugName,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text('Rs. $rate/unit'),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    icon: const Icon(
                                      Icons.remove_circle_outline,
                                    ),
                                    tooltip: 'Decrease',
                                    onPressed: () =>
                                        _decrementCartItem(drugName),
                                  ),
                                  Text(
                                    '$qty',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.add_circle_outline),
                                    tooltip: 'Increase',
                                    onPressed: () =>
                                        _incrementCartItem(drugName),
                                  ),
                                  const SizedBox(width: 8),
                                  Text('Rs. ${itemTotal.toStringAsFixed(2)}'),
                                ],
                              ),
                            );
                          }),
                          // Fee items (no inventory deduction, unit=1)
                          ..._fees.asMap().entries.map((entry) {
                            final idx = entry.key;
                            final fee = entry.value;
                            return ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(
                                Icons.receipt,
                                color: Colors.deepPurple,
                                size: 20,
                              ),
                              title: Text(
                                'Fee: ${fee['name']}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: Colors.deepPurple,
                                ),
                              ),
                              subtitle: const Text('Unit: 1'),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Rs. ${(fee['amount'] as num).toDouble().toStringAsFixed(2)}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: Colors.deepPurple,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  IconButton(
                                    icon: const Icon(
                                      Icons.remove_circle_outline,
                                      color: Colors.red,
                                    ),
                                    tooltip: 'Remove fee',
                                    onPressed: () {
                                      setState(() {
                                        _fees.removeAt(idx);
                                      });
                                    },
                                  ),
                                ],
                              ),
                            );
                          }),
                          if (_fees.isNotEmpty) const Divider(),
                        ],
                      ),
              ),
              const Divider(),
              // Add Fee button
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _showAddFeeDialog,
                  icon: const Icon(
                    Icons.add_circle_outline,
                    color: Colors.deepPurple,
                  ),
                  label: const Text(
                    'Add Fee',
                    style: TextStyle(color: Colors.deepPurple),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Grand Total',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  Text(
                    'Rs. ${_grandTotal.toStringAsFixed(2)}',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Colors.teal,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed:
                      (_cart.isEmpty && _fees.isEmpty) ||
                          _isProcessingSale ||
                          _isProcessingRefund
                      ? null
                      : _completeSale,
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                  child: _isProcessingSale
                      ? const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                color: Colors.white,
                                strokeWidth: 2,
                              ),
                            ),
                            SizedBox(width: 12),
                            Text(
                              'Processing...',
                              style: TextStyle(
                                fontSize: 16,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        )
                      : const Text(
                          'Charge / Complete Sale',
                          style: TextStyle(fontSize: 16, color: Colors.white),
                        ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed:
                      _cart.isEmpty || _isProcessingSale || _isProcessingRefund
                      ? null
                      : _refundCart,
                  icon: _isProcessingRefund
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.undo),
                  label: Text(_isProcessingRefund ? 'Refunding...' : 'Refund'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.red,
                    side: const BorderSide(color: Colors.red),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMedicationSearch() {
    final options = _inventory.keys.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

    return RawAutocomplete<String>(
      textEditingController: _medicineSearchController,
      focusNode: _medicineSearchFocusNode,
      optionsBuilder: (TextEditingValue value) {
        final q = value.text.trim().toLowerCase();
        if (q.isEmpty) return const Iterable<String>.empty();
        return options.where((d) => d.toLowerCase().contains(q)).take(30);
      },
      onSelected: (drugName) {
        _medicineSearchController.clear();
        _medicineSearchFocusNode.unfocus();
        _showQuantityDialog(drugName);
        setState(() {});
      },
      fieldViewBuilder: (context, textController, focusNode, onFieldSubmitted) {
        return TextField(
          controller: textController,
          focusNode: focusNode,
          decoration: InputDecoration(
            hintText: 'Search medicine and add to invoice...',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: textController.text.trim().isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.clear),
                    onPressed: () {
                      textController.clear();
                      setState(() {});
                    },
                  ),
            border: const OutlineInputBorder(),
            isDense: true,
          ),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => onFieldSubmitted(),
        );
      },
      optionsViewBuilder: (context, onSelected, opts) {
        return Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 6,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 280, maxWidth: 520),
              child: ListView.builder(
                padding: EdgeInsets.zero,
                itemCount: opts.length,
                itemBuilder: (context, index) {
                  final name = opts.elementAt(index);
                  final inv = _inventory[name];
                  final stock = inv?['stock'] ?? 0;
                  final rate = inv?['saleRate'] ?? 0.0;
                  return ListTile(
                    dense: true,
                    title: Text(name),
                    subtitle: Text('Stock: $stock  •  Rs. $rate/unit'),
                    onTap: () => onSelected(name),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildInventoryTab() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final query = _inventorySearchController.text.trim().toLowerCase();
    final sortedDrugs =
        _inventory.entries
            .where((e) => e.key.toLowerCase().contains(query))
            .toList()
          ..sort((a, b) => a.key.compareTo(b.key));

    int totalUnits = 0;
    double totalPurchaseValue = 0;
    double totalSaleValue = 0;
    for (final entry in _inventory.entries) {
      final data = entry.value;
      final stock = (data['stock'] as num?)?.toInt() ?? 0;
      final purchaseRate = (data['purchaseRate'] as num?)?.toDouble() ?? 0;
      final saleRate = (data['saleRate'] as num?)?.toDouble() ?? 0;
      totalUnits += stock;
      totalPurchaseValue += stock * purchaseRate;
      totalSaleValue += stock * saleRate;
    }

    Widget metric({
      required String label,
      required String value,
      required Color color,
    }) {
      return SizedBox(
        width: 180,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
            const SizedBox(height: 4),
            Text(
              value,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Card(
            elevation: 2,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Wrap(
                spacing: 16,
                runSpacing: 12,
                children: [
                  metric(
                    label: 'Remaining Total Stock',
                    value: '$totalUnits units',
                    color: Colors.black87,
                  ),
                  metric(
                    label: 'Total Purchase Value',
                    value: 'Rs. ${totalPurchaseValue.toStringAsFixed(2)}',
                    color: Colors.deepOrange,
                  ),
                  metric(
                    label: 'Total Sale Value',
                    value: 'Rs. ${totalSaleValue.toStringAsFixed(2)}',
                    color: Colors.teal,
                  ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _inventorySearchController,
                decoration: InputDecoration(
                  labelText: 'Search Inventory',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _inventorySearchController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () {
                            _inventorySearchController.clear();
                            setState(() {});
                          },
                        )
                      : null,
                  border: const OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 10),
              ElevatedButton.icon(
                onPressed: () => _showEditInventoryDialog(),
                icon: const Icon(Icons.add),
                label: const Text('Add New Drug'),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: sortedDrugs.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final entry = sortedDrugs[index];
              final drugName = entry.key;
              final data = entry.value;
              final stock = data['stock'] as int;
              final purchaseRate = data['purchaseRate'] as double;
              final saleRate = data['saleRate'] as double;

              return Card(
                child: ListTile(
                  isThreeLine: true,
                  title: Text(
                    drugName,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Purchase Rate: Rs. $purchaseRate'),
                      Text('Sale Rate: Rs. $saleRate'),
                      Text(
                        'Stock: $stock',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: stock > 20
                              ? Colors.green
                              : (stock > 0 ? Colors.orange : Colors.red),
                        ),
                      ),
                    ],
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.edit, size: 20),
                        onPressed: () => _showEditInventoryDialog(
                          existingDrugName: drugName,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.delete,
                          size: 20,
                          color: Colors.red,
                        ),
                        onPressed: () => _deleteDrug(drugName),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildReportsTab() {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('pharmacy_invoices')
          .orderBy('dateTime', descending: true)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError)
          return Center(child: Text('Error: ${snapshot.error}'));

        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        final allDocs = snapshot.data!.docs
            .whereType<QueryDocumentSnapshot>()
            .toList();
        if (allDocs.isEmpty) {
          return const Center(child: Text('No sales recorded yet.'));
        }

        final range = _effectiveReportsRange();
        final filtered = <QueryDocumentSnapshot>[];
        for (final doc in allDocs) {
          final data = doc.data() as Map<String, dynamic>;
          final dt = _invoiceDateTimeFromData(data);
          if (dt == null) continue;
          if (dt.isBefore(range.start) || dt.isAfter(range.end)) continue;
          filtered.add(doc);
        }

        double grossSales = 0;
        double refunds = 0;
        double discounts = 0;
        double cogsSales = 0;
        double cogsRefunds = 0;
        int receiptCount = filtered.length;
        int totalItems = 0;

        // byItem holds NET values (sales - refunds)
        final byItem = <String, Map<String, num>>{};

        // daily net for chart (sales net - refunds)
        final dailyNet = <String, double>{};

        for (final doc in filtered) {
          final data = doc.data() as Map<String, dynamic>;
          final dt = _invoiceDateTimeFromData(data);
          if (dt == null) continue;

          final typeRaw = data['type']?.toString().toLowerCase();
          final isRefund = typeRaw == 'refund';
          final sign = isRefund ? -1.0 : 1.0;

          final gross =
              (data['grossTotal'] as num?)?.toDouble() ??
              _invoiceGrandTotal(data);
          final discount = (data['discount'] as num?)?.toDouble() ?? 0.0;
          final net =
              (data['netTotal'] as num?)?.toDouble() ?? (gross - discount);

          // COGS: prefer top-level, then sum of items, then approximate from current inventory
          double cogs = (data['cogs'] as num?)?.toDouble() ?? 0.0;
          if (cogs == 0.0) {
            final items = List<Map<String, dynamic>>.from(data['items'] ?? []);
            for (final item in items) {
              final name = item['drugName']?.toString();
              final qty = (item['quantity'] as num?)?.toDouble() ?? 0;
              final pr =
                  (item['purchaseRate'] as num?)?.toDouble() ??
                  ((_inventory[name]?['purchaseRate'] as num?)?.toDouble() ??
                      0.0);
              cogs += qty * pr;
            }
          }

          totalItems += _invoiceItemCount(data);

          if (isRefund) {
            refunds += net;
            cogsRefunds += cogs;
          } else {
            grossSales += gross;
            discounts += discount;
            cogsSales += cogs;
          }

          // daily key
          final dayKey = DateFormat(
            'yyyy-MM-dd',
          ).format(DateTime(dt.year, dt.month, dt.day));
          dailyNet[dayKey] = (dailyNet[dayKey] ?? 0) + (sign * net);

          final items = List<Map<String, dynamic>>.from(data['items'] ?? []);
          for (final item in items) {
            final name = item['drugName']?.toString().trim();
            if (name == null || name.isEmpty) continue;

            final qty = (item['quantity'] as num?)?.toDouble() ?? 0;
            final lineGross =
                (item['total'] as num?)?.toDouble() ??
                (((item['saleRate'] as num?)?.toDouble() ?? 0) * qty);

            final current = byItem[name] ?? {'qty': 0, 'total': 0};
            byItem[name] = {
              'qty': (current['qty'] ?? 0) + (sign * qty),
              'total': (current['total'] ?? 0) + (sign * lineGross),
            };
          }
        }

        final netSales = grossSales - discounts - refunds;
        final netCogs = cogsSales - cogsRefunds;
        final grossProfit = netSales - netCogs;

        final byItemList = byItem.entries.toList()
          ..sort(
            (a, b) => (b.value['total'] ?? 0).compareTo(a.value['total'] ?? 0),
          );

        final rangeLabel =
            '${DateFormat('yyyy-MM-dd').format(range.start)} → ${DateFormat('yyyy-MM-dd').format(range.end)}';

        Widget buildChart() {
          // show last up to 14 days in range
          final daysInRange = range.end.difference(range.start).inDays + 1;
          final bars = daysInRange > 14 ? 14 : daysInRange;
          final startDay = DateTime(
            range.end.year,
            range.end.month,
            range.end.day,
          ).subtract(Duration(days: bars - 1));

          final keys = <String>[];
          final values = <double>[];
          double maxAbs = 0;
          for (int i = 0; i < bars; i++) {
            final day = startDay.add(Duration(days: i));
            final key = DateFormat('yyyy-MM-dd').format(day);
            keys.add(key);
            final v = dailyNet[key] ?? 0;
            values.add(v);
            final abs = v.abs();
            if (abs > maxAbs) maxAbs = abs;
          }
          if (maxAbs <= 0) maxAbs = 1;

          return Card(
            elevation: 2,
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                gradient: LinearGradient(
                  colors: [
                    Colors.teal.withOpacity(0.08),
                    Colors.teal.withOpacity(0.02),
                  ],
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Net Sales (last days)',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 140,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: List.generate(bars, (i) {
                        final v = values[i];
                        final h = (v.abs() / maxAbs) * 110;
                        final isNeg = v < 0;
                        final label = keys[i].substring(8, 10);
                        return Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                Expanded(
                                  child: Align(
                                    alignment: Alignment.bottomCenter,
                                    child: Container(
                                      height: h,
                                      decoration: BoxDecoration(
                                        color: isNeg
                                            ? Colors.red[400]
                                            : Theme.of(
                                                context,
                                              ).colorScheme.primary,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  label,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: Colors.black54,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        return DefaultTabController(
          length: 3,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Period: $rangeLabel',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: _pickReportsRange,
                      icon: const Icon(Icons.date_range),
                      label: const Text('Pick dates'),
                    ),
                  ],
                ),
              ),
              const TabBar(
                tabs: [
                  Tab(text: 'Summary'),
                  Tab(text: 'By Item'),
                  Tab(text: 'Receipts'),
                ],
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        buildChart(),
                        const SizedBox(height: 12),
                        Card(
                          child: ListTile(
                            title: const Text('Gross Sales'),
                            trailing: Text(
                              'Rs. ${grossSales.toStringAsFixed(2)}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Colors.teal,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Card(
                          child: ListTile(
                            title: const Text('Refunds'),
                            trailing: Text(
                              'Rs. ${refunds.toStringAsFixed(2)}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Colors.red,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Card(
                          child: ListTile(
                            title: const Text('Discounts'),
                            trailing: Text(
                              'Rs. ${discounts.toStringAsFixed(2)}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Colors.orange,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Card(
                          child: ListTile(
                            title: const Text('Net Sales'),
                            trailing: Text(
                              'Rs. ${netSales.toStringAsFixed(2)}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Colors.teal,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Card(
                          child: ListTile(
                            title: const Text('Gross Profit'),
                            trailing: Text(
                              'Rs. ${grossProfit.toStringAsFixed(2)}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Card(
                          child: ListTile(
                            title: const Text('Receipts'),
                            trailing: Text(
                              '$receiptCount',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Card(
                          child: ListTile(
                            title: const Text('Items Sold (qty total)'),
                            trailing: Text(
                              '$totalItems',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        if (filtered.isEmpty)
                          const Center(
                            child: Text('No receipts in selected period.'),
                          ),
                      ],
                    ),
                    byItemList.isEmpty
                        ? const Center(
                            child: Text('No items in selected period.'),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.all(16),
                            itemCount: byItemList.length,
                            separatorBuilder: (_, __) =>
                                const Divider(height: 1),
                            itemBuilder: (context, index) {
                              final entry = byItemList[index];
                              final name = entry.key;
                              final qty = (entry.value['qty'] ?? 0).toDouble();
                              final total = (entry.value['total'] ?? 0)
                                  .toDouble();
                              return ListTile(
                                title: Text(
                                  name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                subtitle: Text(
                                  'Qty: ${qty.toStringAsFixed(0)}',
                                ),
                                trailing: Text(
                                  'Rs. ${total.toStringAsFixed(2)}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: Colors.teal,
                                  ),
                                ),
                              );
                            },
                          ),
                    filtered.isEmpty
                        ? const Center(
                            child: Text('No receipts in selected period.'),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.all(16),
                            itemCount: filtered.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 12),
                            itemBuilder: (context, index) {
                              final doc = filtered[index];
                              final data = doc.data() as Map<String, dynamic>;
                              final typeRaw = data['type']
                                  ?.toString()
                                  .toLowerCase();
                              final isRefund = typeRaw == 'refund';
                              final dt = _invoiceDateTimeFromData(data);
                              final total = _invoiceGrandTotal(data);
                              final subtitle = dt == null
                                  ? 'Receipt'
                                  : DateFormat('yyyy-MM-dd HH:mm').format(dt);

                              return Card(
                                elevation: 2,
                                child: ListTile(
                                  title: Text(
                                    isRefund
                                        ? '-Rs. ${total.toStringAsFixed(2)} (Refund)'
                                        : 'Rs. ${total.toStringAsFixed(2)} (Sale)',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      color: isRefund ? Colors.red : null,
                                    ),
                                  ),
                                  subtitle: Text(subtitle),
                                  onTap: () => _showInvoicePopup(doc),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        tooltip: 'View',
                                        icon: const Icon(Icons.visibility),
                                        onPressed: () => _showInvoicePopup(doc),
                                      ),
                                      IconButton(
                                        tooltip: 'Delete',
                                        icon: const Icon(
                                          Icons.delete,
                                          color: Colors.red,
                                        ),
                                        onPressed: () =>
                                            _confirmAndDeleteInvoice(doc),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ],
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
    final List<Widget> tabs = [
      _buildSaleTab(),
      _buildInventoryTab(),
      _buildReportsTab(),
    ];

    return Scaffold(
      appBar: AppBar(title: const Text("Pharmacy")),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : tabs[_selectedIndex],
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _selectedIndex,
        onTap: (index) => setState(() => _selectedIndex = index),
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.receipt_long),
            label: 'Sale',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.inventory_2),
            label: 'Inventory',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.assessment),
            label: 'Reports',
          ),
        ],
      ),
    );
  }
}
