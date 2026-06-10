import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import '../print_page.dart';
import 'new_patient_page.dart';
import '../ui/components/vital_chip.dart';
import '../offline/offline_patient_store.dart';

class PatientHistoryPage extends StatefulWidget {
  final String patientName;
  final String patientPhone;

  const PatientHistoryPage({
    super.key,
    required this.patientName,
    required this.patientPhone,
  });

  @override
  State<PatientHistoryPage> createState() => _PatientHistoryPageState();
}

class _PatientHistoryPageState extends State<PatientHistoryPage> {
  List<Map<String, dynamic>> _allVisits = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadVisits();
  }

  Future<void> _loadVisits() async {
    setState(() => _isLoading = true);
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('patients')
          .where('name', isEqualTo: widget.patientName.trim())
          .where('phone', isEqualTo: widget.patientPhone.trim())
          .orderBy('timestamp', descending: true)
          .get(const GetOptions(source: Source.serverAndCache));

      final List<Map<String, dynamic>> loaded = [];
      for (var doc in snapshot.docs) {
        final data = doc.data();
        data['id'] = doc.id;
        loaded.add(Map<String, dynamic>.from(data));
      }

      if (loaded.isEmpty) {
        final cached = await OfflinePatientStore.getCachedPatients();
        final filtered = cached.where((p) {
          final name = (p['name'] ?? '').toString().trim();
          final phone = (p['phone'] ?? '').toString().trim();
          return name == widget.patientName.trim() &&
              phone == widget.patientPhone.trim();
        }).toList();
        filtered.sort((a, b) {
          final at = (a['timestampMillis'] as num?)?.toInt() ?? 0;
          final bt = (b['timestampMillis'] as num?)?.toInt() ?? 0;
          return bt.compareTo(at);
        });
        for (var v in filtered) {
          final tsMillis = (v['timestampMillis'] as num?)?.toInt();
          if (tsMillis != null) {
            v['timestamp'] = Timestamp.fromMillisecondsSinceEpoch(tsMillis);
          }
          loaded.add(Map<String, dynamic>.from(v));
        }
      }

      if (mounted) {
        setState(() {
          _allVisits = loaded;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint("Error loading visits: $e");
      try {
        final cached = await OfflinePatientStore.getCachedPatients();
        final filtered = cached.where((p) {
          final name = (p['name'] ?? '').toString().trim();
          final phone = (p['phone'] ?? '').toString().trim();
          return name == widget.patientName.trim() &&
              phone == widget.patientPhone.trim();
        }).toList();
        filtered.sort((a, b) {
          final at = (a['timestampMillis'] as num?)?.toInt() ?? 0;
          final bt = (b['timestampMillis'] as num?)?.toInt() ?? 0;
          return bt.compareTo(at);
        });
        if (mounted) {
          setState(() {
            _allVisits = filtered
                .map((v) => Map<String, dynamic>.from(v))
                .toList();
            _isLoading = false;
          });
        }
      } catch (_) {
        if (mounted) setState(() => _isLoading = false);
      }
    }
  }

  DateTime? _getVisitDate(Map<String, dynamic> visit) {
    final ts = visit['timestamp'];
    if (ts is Timestamp) return ts.toDate();
    final tsMillis = visit['timestampMillis'] as num?;
    if (tsMillis != null) {
      return DateTime.fromMillisecondsSinceEpoch(tsMillis.toInt());
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.patientName} — History'),
        actions: [
          Text(
            '${_allVisits.length} visit(s)',
            style: TextStyle(color: Colors.grey[600], fontSize: 13),
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _allVisits.isEmpty
          ? const Center(
              child: Text(
                'No visit records found',
                style: TextStyle(fontSize: 16, color: Colors.grey),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              itemCount: _allVisits.length,
              itemBuilder: (context, index) {
                final v = _allVisits[index];
                final date = _getVisitDate(v);
                final isLast = index == _allVisits.length - 1;
                final diag = v['diagnosis']?.toString().trim() ?? '';
                final symptoms = v['symptoms']?.toString().trim() ?? '';
                final advice = v['adviceTests']?.toString().trim() ?? '';
                final signs = v['signs']?.toString().trim() ?? '';
                final examination = v['examination']?.toString().trim() ?? '';
                final extraNotes =
                    v['extraMedicalNotes']?.toString().trim() ?? '';
                final prescriptions = List<Map<String, dynamic>>.from(
                  v['prescriptions'] ?? [],
                );
                final bp = v['bloodPressure']?.toString() ?? '';
                final pulse = v['pulse'];
                final temp = v['temperature'];
                final bs = v['bloodSugar'];
                final spo2 = v['spo2'];
                final weight = v['weight'];
                final height = v['height'];
                final bmi = v['bmi'];

                return IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Timeline line + dot (40px wide)
                      SizedBox(
                        width: 40,
                        child: Column(
                          children: [
                            Container(
                              width: 14,
                              height: 14,
                              decoration: BoxDecoration(
                                color: Theme.of(context).colorScheme.primary,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white,
                                  width: 2,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Theme.of(context).colorScheme.primary
                                        .withValues(alpha: 0.3),
                                    blurRadius: 4,
                                  ),
                                ],
                              ),
                            ),
                            if (!isLast)
                              Expanded(
                                child: Container(
                                  width: 2,
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.primary.withValues(alpha: 0.2),
                                ),
                              ),
                          ],
                        ),
                      ),
                      // Visit content card
                      Expanded(
                        child: Card(
                          margin: const EdgeInsets.only(bottom: 16),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // Header: Date + Action buttons
                                Row(
                                  children: [
                                    Icon(
                                      Icons.calendar_today,
                                      size: 14,
                                      color: Colors.grey[600],
                                    ),
                                    const SizedBox(width: 4),
                                    Expanded(
                                      child: Text(
                                        date != null
                                            ? DateFormat(
                                                'EEEE, dd MMM yyyy – hh:mm a',
                                              ).format(date)
                                            : 'Unknown date',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.grey[700],
                                        ),
                                      ),
                                    ),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        _smallIcon(
                                          Icons.edit_note,
                                          Colors.teal,
                                          'Continue',
                                          () => _continueVisit(v),
                                        ),
                                        _smallIcon(
                                          Icons.print,
                                          Theme.of(context).colorScheme.primary,
                                          'Print',
                                          () => _printVisit(v),
                                        ),
                                        _smallIcon(
                                          Icons.delete,
                                          Colors.red,
                                          'Delete',
                                          () => _deleteVisit(
                                            v['id']?.toString() ?? '',
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),

                                // Vitals chips row
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: _buildVitalChips(
                                    bp,
                                    pulse,
                                    temp,
                                    bs,
                                    spo2,
                                  ),
                                ),

                                // Weight/Height/BMI
                                if (weight != null ||
                                    height != null ||
                                    bmi != null) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    [
                                      if (weight != null) '⚖️ ${weight}kg',
                                      if (height != null) '📏 ${height}cm',
                                      if (bmi != null)
                                        'BMI ${(bmi as num).toStringAsFixed(1)}',
                                    ].join('  •  '),
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Colors.grey[700],
                                    ),
                                  ),
                                ],

                                // Diagnosis badge
                                if (diag.isNotEmpty) ...[
                                  const SizedBox(height: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.red.withValues(alpha: 0.08),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                        color: Colors.red.withValues(
                                          alpha: 0.2,
                                        ),
                                      ),
                                    ),
                                    child: Text(
                                      '🩺 $diag',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 13,
                                        color: Colors.red,
                                      ),
                                    ),
                                  ),
                                ],

                                // Symptoms
                                if (symptoms.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    '🤕 $symptoms',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Colors.grey[700],
                                    ),
                                  ),
                                ],

                                // Signs
                                if (signs.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    '🩻 $signs',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Colors.grey[600],
                                    ),
                                  ),
                                ],

                                // Examination
                                if (examination.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    '🔬 $examination',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Colors.grey[600],
                                    ),
                                  ),
                                ],

                                // Advice / Tests
                                if (advice.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    '📋 $advice',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Colors.grey[600],
                                    ),
                                  ),
                                ],

                                // Extra Notes
                                if (extraNotes.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    '📝 $extraNotes',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Colors.grey[600],
                                    ),
                                  ),
                                ],

                                // Prescriptions
                                if (prescriptions.isNotEmpty) ...[
                                  const SizedBox(height: 8),
                                  const Divider(height: 1),
                                  const SizedBox(height: 6),
                                  ...prescriptions.map((p) {
                                    return Padding(
                                      padding: const EdgeInsets.only(bottom: 4),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          const Icon(
                                            Icons.medication,
                                            size: 14,
                                            color: Colors.teal,
                                          ),
                                          const SizedBox(width: 4),
                                          Expanded(
                                            child: RichText(
                                              text: TextSpan(
                                                style: const TextStyle(
                                                  color: Colors.black87,
                                                  fontSize: 12,
                                                ),
                                                children: [
                                                  TextSpan(
                                                    text:
                                                        '${p['drugName'] ?? ''}',
                                                    style: const TextStyle(
                                                      fontWeight:
                                                          FontWeight.bold,
                                                    ),
                                                  ),
                                                  if (p['form']
                                                          ?.toString()
                                                          .isNotEmpty ==
                                                      true)
                                                    TextSpan(
                                                      text: ' (${p['form']})',
                                                    ),
                                                  TextSpan(
                                                    text:
                                                        ' • ${p['dosage'] ?? ''} • ${p['frequency'] ?? ''} • ${p['duration'] ?? ''}',
                                                  ),
                                                  if (p['notes']
                                                          ?.toString()
                                                          .trim()
                                                          .isNotEmpty ==
                                                      true)
                                                    TextSpan(
                                                      text: ' → ${p['notes']}',
                                                      style: const TextStyle(
                                                        fontStyle:
                                                            FontStyle.italic,
                                                        color: Colors.grey,
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  }),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }

  List<Widget> _buildVitalChips(
    String bp,
    dynamic pulse,
    dynamic temp,
    dynamic bs,
    dynamic spo2,
  ) {
    final chips = <Widget>[];
    if (bp.isNotEmpty) chips.add(VitalChip.bp(value: bp));
    if (pulse != null) {
      chips.add(
        VitalChip.pulse(value: pulse is int ? pulse : (pulse as num).toInt()),
      );
    }
    if (temp != null) {
      chips.add(
        VitalChip.temp(value: temp is double ? temp : (temp as num).toDouble()),
      );
    }
    if (bs != null) {
      chips.add(
        VitalChip.bloodSugar(value: bs is double ? bs : (bs as num).toDouble()),
      );
    }
    if (spo2 != null) {
      chips.add(
        VitalChip.spo2(value: spo2 is int ? spo2 : (spo2 as num).toInt()),
      );
    }
    return chips;
  }

  Widget _smallIcon(
    IconData icon,
    Color color,
    String tooltip,
    VoidCallback onTap,
  ) {
    return IconButton(
      icon: Icon(icon, size: 18, color: color),
      tooltip: tooltip,
      onPressed: onTap,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      padding: EdgeInsets.zero,
    );
  }

  void _continueVisit(Map<String, dynamic> visit) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => NewPatientPage(
          patientInfo: Map<String, dynamic>.from(visit),
          mode: 'old_treatment',
        ),
      ),
    );
  }

  void _printVisit(Map<String, dynamic> visit) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PrintPage(
          patientData: visit,
          patientId: visit['id']?.toString() ?? '',
        ),
      ),
    );
  }

  Future<void> _deleteVisit(String docId) async {
    if (docId.isEmpty) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Visit'),
        content: const Text(
          'Are you sure you want to delete this visit record? This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirm == true) {
      try {
        await FirebaseFirestore.instance
            .collection('patients')
            .doc(docId)
            .delete();
        await OfflinePatientStore.deleteCachedPatient(docId);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Visit deleted successfully')),
          );
          _loadVisits();
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('Error deleting visit: $e')));
        }
      }
    }
  }
}
