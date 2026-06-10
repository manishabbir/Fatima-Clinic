import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import '../print_page.dart';

import '../offline/offline_patient_store.dart';
import '../offline/offline_drug_store.dart';

class NewPatientPage extends StatefulWidget {
  final Map<String, dynamic>? patientInfo;
  final String mode; // 'new', 'new_treatment', 'old_treatment'
  const NewPatientPage({super.key, this.patientInfo, this.mode = 'new'});

  @override
  State<NewPatientPage> createState() => _NewPatientPageState();
}

class _NewPatientPageState extends State<NewPatientPage> {
  final _formKey = GlobalKey<FormState>();
  final ScrollController _scrollController = ScrollController();

  // Patient Info Controllers
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _ageController = TextEditingController();

  // Vitals Controllers
  final TextEditingController _tempController = TextEditingController();
  final TextEditingController _pulseController = TextEditingController();
  final TextEditingController _spo2Controller = TextEditingController();
  final TextEditingController _sugarController = TextEditingController();
  final TextEditingController _bpController = TextEditingController();
  final TextEditingController _weightController = TextEditingController();
  final TextEditingController _heightController = TextEditingController();

  // Clinical Notes Controllers
  final TextEditingController _symptomsController = TextEditingController();
  final TextEditingController _signsController = TextEditingController();
  final TextEditingController _examinationController = TextEditingController();
  final TextEditingController _diagnosisController = TextEditingController();
  final TextEditingController _extraNotesController = TextEditingController();
  final TextEditingController _adviceTestsController = TextEditingController();

  String _gender = 'Male';
  double _bmi = 0.0;

  final List<String> genderOptions = ['Male', 'Female', 'Other'];
  final List<String> drugForms = [
    'Tablet',
    'Capsule',
    'Syrup',
    'Dropper',
    'Injection',
    'Cream',
    'Ointment',
    'Gel',
    'Inhaler',
    'Suppository',
    'Patch',
    'Powder',
    'Suspension',
    'Other',
  ];

  // Current prescription drugs
  List<Map<String, dynamic>> _prescriptions = [];
  int _prescriptionCounter = 0;

  // Full historical drug list
  List<Map<String, dynamic>> _drugHistory = [];

  bool _isSaving = false;

  String? _trimOrNull(String value) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  @override
  void initState() {
    super.initState();
    _loadDrugHistory();
    if (widget.patientInfo != null) {
      final info = widget.patientInfo!;
      _nameController.text = info['name']?.toString() ?? '';
      _phoneController.text = info['phone']?.toString() ?? '';
      _ageController.text = info['age']?.toString() ?? '';
      _gender = info['gender'] ?? 'Male';

      if (widget.mode == 'old_treatment') {
        _tempController.text = info['temperature']?.toString() ?? '';
        _pulseController.text = info['pulse']?.toString() ?? '';
        _spo2Controller.text = info['spo2']?.toString() ?? '';
        _sugarController.text = info['bloodSugar']?.toString() ?? '';
        _bpController.text = info['bloodPressure']?.toString() ?? '';
        _weightController.text = info['weight']?.toString() ?? '';
        _heightController.text = info['height']?.toString() ?? '';
        _bmi = (info['bmi'] as num?)?.toDouble() ?? 0.0;
        _symptomsController.text = info['symptoms']?.toString() ?? '';
        _signsController.text = info['signs']?.toString() ?? '';
        _examinationController.text = info['examination']?.toString() ?? '';
        _diagnosisController.text = info['diagnosis']?.toString() ?? '';
        _extraNotesController.text =
            info['extraMedicalNotes']?.toString() ?? '';
        _adviceTestsController.text = info['adviceTests']?.toString() ?? '';

        final List prescriptions = info['prescriptions'] ?? [];
        for (var p in prescriptions) {
          _addPrescription(
            name: p['drugName'] ?? '',
            form: p['form'] ?? 'Tablet',
            dosage: p['dosage'] ?? '',
            frequency: p['frequency'] ?? '',
            duration: p['duration'] ?? '',
            notes: p['notes'] ?? '',
          );
        }
      }
      _calculateBMI();
    }
  }

  Future<void> _loadDrugHistory() async {
    try {
      // Load cached drugs first (works offline).
      final cached = await OfflineDrugStore.getCachedDrugs();
      if (cached.isNotEmpty && mounted) {
        setState(() {
          _drugHistory = cached
              .map(
                (d) => {
                  'id': d['id'] ?? '',
                  'name': d['drugName'] ?? '',
                  'form': d['form'] ?? 'Tablet',
                  'dosage': d['dosage'] ?? '',
                  'frequency': d['frequency'] ?? '',
                  'duration': d['duration'] ?? '',
                  'notes': d['notes'] ?? '',
                  'lastUsed': d['lastUsedMillis'],
                },
              )
              .where((d) => (d['name']?.toString().trim().isNotEmpty ?? false))
              .toList();
        });
      }

      final snapshot = await FirebaseFirestore.instance
          .collection('drugs')
          .orderBy('lastUsed', descending: true)
          .get(const GetOptions(source: Source.serverAndCache));

      final List<Map<String, dynamic>> loadedDrugs = [];
      for (var doc in snapshot.docs) {
        final data = doc.data();
        final drugName = data['drugName']?.toString().trim() ?? '';
        if (drugName.isEmpty) continue;

        loadedDrugs.add({
          'id': doc.id,
          'name': drugName,
          'form': data['form'] ?? 'Tablet',
          'dosage': data['dosage'] ?? '',
          'frequency': data['frequency'] ?? '',
          'duration': data['duration'] ?? '',
          'notes': data['notes'] ?? '',
          'lastUsed': data['lastUsed'],
        });
      }

      // Persist cache (use JSON-friendly format).
      await OfflineDrugStore.replaceCachedDrugs(
        loadedDrugs
            .map(
              (d) => {
                'id': d['id'],
                'drugName': d['name'],
                'form': d['form'],
                'dosage': d['dosage'],
                'frequency': d['frequency'],
                'duration': d['duration'],
                'notes': d['notes'],
                'lastUsedMillis': DateTime.now().millisecondsSinceEpoch,
              },
            )
            .toList(),
      );

      setState(() {
        _drugHistory = loadedDrugs;
      });
    } catch (e) {
      debugPrint("Error loading drugs: $e");
    }
  }

  Future<void> _saveDrugToHistory(Map<String, dynamic> drug) async {
    final drugName = drug['drugName'].toString().trim();
    if (drugName.isEmpty) return;

    // Always cache locally so autocomplete keeps working offline.
    await OfflineDrugStore.upsertDrug(
      drugName: drugName,
      drug: {
        'drugName': drugName,
        'form': drug['form'],
        'dosage': drug['dosage'],
        'frequency': drug['frequency'],
        'duration': drug['duration'],
        'notes': drug['notes'],
      },
    );

    try {
      await FirebaseFirestore.instance.collection('drugs').add({
        'drugName': drugName,
        'form': drug['form'],
        'dosage': drug['dosage'],
        'frequency': drug['frequency'],
        'duration': drug['duration'],
        'notes': drug['notes'],
        // Use a client timestamp so ordering works even when offline.
        'lastUsed': Timestamp.now(),
        // Keep a server timestamp too (useful if you later want canonical ordering).
        'lastUsedServer': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      // Offline or write failed: don't block the patient save flow.
      debugPrint('Drug history save skipped (offline?): $e');
    }
  }

  void _calculateBMI() {
    final weight = double.tryParse(_weightController.text) ?? 0;
    final heightCm = double.tryParse(_heightController.text) ?? 0;
    if (weight > 0 && heightCm > 0) {
      final heightM = heightCm / 100;
      setState(() => _bmi = weight / (heightM * heightM));
    } else {
      setState(() => _bmi = 0.0);
    }
  }

  void _addPrescription({
    String name = '',
    String form = 'Tablet',
    String dosage = '',
    String frequency = '',
    String duration = '',
    String notes = '',
  }) {
    final id = _prescriptionCounter++;
    final nameController = TextEditingController(text: name);
    final dosageController = TextEditingController(text: dosage);
    final frequencyController = TextEditingController(text: frequency);
    final durationController = TextEditingController(text: duration);
    final notesController = TextEditingController(text: notes);
    final focusNode = FocusNode();

    setState(() {
      _prescriptions.add({
        'id': id,
        'name': nameController,
        'form': form,
        'dosage': dosageController,
        'frequency': frequencyController,
        'duration': durationController,
        'notes': notesController,
        'focusNode': focusNode,
      });
    });

    // Scroll to bottom to show the new drug field
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _removePrescription(int index) {
    setState(() {
      final removed = _prescriptions.removeAt(index);
      removed['name']?.dispose();
      removed['dosage']?.dispose();
      removed['frequency']?.dispose();
      removed['duration']?.dispose();
      removed['notes']?.dispose();
      removed['focusNode']?.dispose();
    });
  }

  void _onDrugSelected(
    Map<String, dynamic> selectedDrug,
    Map<String, dynamic> prescription,
  ) {
    prescription['name'].text = selectedDrug['name'];
    prescription['form'] = selectedDrug['form'];
    prescription['dosage'].text = selectedDrug['dosage'];
    prescription['frequency'].text = selectedDrug['frequency'];
    prescription['duration'].text = selectedDrug['duration'];
    prescription['notes'].text = selectedDrug['notes'];
    setState(() {});
  }

  Future<void> _savePatient() async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;

    final dialogResult = await _showNextVisitDialog();
    if (dialogResult == null) return; // User cancelled
    final DateTime? nextVisitDate = dialogResult['date'];

    setState(() => _isSaving = true);

    try {
      if (nextVisitDate != null) {
        final now = DateTime.now();
        final diffDays = nextVisitDate.difference(now).inDays;
        final days = diffDays < 0 ? 1 : diffDays + 1;
        for (var p in _prescriptions) {
          final controller = p['duration'];
          if (controller is TextEditingController &&
              controller.text.trim().isEmpty) {
            controller.text = "$days days";
          }
        }
      }

      List<Map<String, dynamic>> prescriptionList = [];
      for (var p in _prescriptions) {
        final drugName = p['name'].text.trim();
        if (drugName.isEmpty) continue; // Skip empty drugs

        final drugData = <String, dynamic>{
          'drugName': drugName,
          'form': p['form'],
          'dosage': _trimOrNull(p['dosage'].text),
          'frequency': _trimOrNull(p['frequency'].text),
          'duration': _trimOrNull(p['duration'].text),
          'notes': _trimOrNull(p['notes'].text),
        };

        prescriptionList.add(drugData);
        // Don't await network work here — it can hang when offline.
        _saveDrugToHistory(drugData);
      }

      final patientId = OfflinePatientStore.generateId();
      final now = DateTime.now();

      final patientData = {
        'id': patientId,
        "name": _trimOrNull(_nameController.text),
        "phone": _trimOrNull(_phoneController.text),
        "age": _ageController.text.isEmpty
            ? null
            : int.tryParse(_ageController.text),
        "gender": _gender,
        "temperature": _tempController.text.isEmpty
            ? null
            : double.tryParse(_tempController.text),
        "pulse": _pulseController.text.isEmpty
            ? null
            : int.tryParse(_pulseController.text),
        "spo2": _spo2Controller.text.isEmpty
            ? null
            : int.tryParse(_spo2Controller.text),
        "bloodSugar": _sugarController.text.isEmpty
            ? null
            : double.tryParse(_sugarController.text),
        "bloodPressure": _bpController.text.trim().isEmpty
            ? null
            : _bpController.text.trim(),
        "weight": _weightController.text.isEmpty
            ? null
            : double.tryParse(_weightController.text),
        "height": _heightController.text.isEmpty
            ? null
            : double.tryParse(_heightController.text),
        "bmi": _bmi > 0 ? _bmi : null,
        "symptoms": _trimOrNull(_symptomsController.text),
        "signs": _trimOrNull(_signsController.text),
        "examination": _trimOrNull(_examinationController.text),
        "diagnosis": _trimOrNull(_diagnosisController.text),
        "extraMedicalNotes": _trimOrNull(_extraNotesController.text),
        "adviceTests": _trimOrNull(_adviceTestsController.text),
        "nextVisitDate": nextVisitDate != null
            ? Timestamp.fromDate(nextVisitDate)
            : null,
        "prescriptions":
            prescriptionList.map((d) => Map<String, dynamic>.from(d)).toList(),
        // Client timestamp ensures ordering works offline.
        "timestamp": Timestamp.fromDate(now),
        // Server timestamp preserves canonical time when online.
        "serverTimestamp": FieldValue.serverTimestamp(),
      };

      // Cache + enqueue for offline mode.
      final cacheRecord = Map<String, dynamic>.from(patientData);
      cacheRecord
        ..remove('timestamp')
        ..remove('serverTimestamp')
        ..remove('nextVisitDate')
        ..['timestampMillis'] = now.millisecondsSinceEpoch
        ..['nextVisitDateMillis'] = nextVisitDate?.millisecondsSinceEpoch
        ..['isPending'] = true;
      await OfflinePatientStore.upsertCachedPatient(cacheRecord);
      await OfflinePatientStore.enqueuePendingPatient(cacheRecord);

      // Navigate immediately after local save (works offline).
      if (mounted) {
        setState(() => _isSaving = false);

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("Patient saved successfully!"),
            backgroundColor: Colors.green,
          ),
        );

        final patientDataForPrint = Map<String, dynamic>.from(patientData)
          ..remove('serverTimestamp')
          ..['prescriptions'] = prescriptionList
              .map((d) => Map<String, dynamic>.from(d))
              .toList();

        if (nextVisitDate != null) {
          final dateStr = DateFormat('dd MMM yyyy').format(nextVisitDate);
          patientDataForPrint['nextVisitDateFormatted'] = dateStr;
        }

        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => PrintPage(
              patientData: patientDataForPrint,
              patientId: patientId,
            ),
          ),
        );
      }

      // Try Firestore write in the background.
      FirebaseFirestore.instance
          .collection('patients')
          .doc(patientId)
          .set(patientData, SetOptions(merge: true))
          .then((_) async {
            await OfflinePatientStore.removePendingPatient(patientId);
            await OfflinePatientStore.upsertCachedPatient({
              ...cacheRecord,
              'isPending': false,
            });
          })
          .catchError((_) {
            // Still offline (or write failed) — keep pending.
          });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Error: $e"), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<Map<String, dynamic>?> _showNextVisitDialog() async {
    DateTime? selectedDate;
    return showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              title: const Text("Schedule Next Visit"),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text("Would you like to schedule a follow-up visit?"),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: DateTime.now().add(
                                const Duration(days: 7),
                              ),
                              firstDate: DateTime.now(),
                              lastDate: DateTime.now().add(
                                const Duration(days: 365),
                              ),
                            );
                            if (picked != null) {
                              setState(() => selectedDate = picked);
                            }
                          },
                          child: Text(
                            selectedDate == null
                                ? "Select Date"
                                : DateFormat(
                                    'dd MMM yyyy',
                                  ).format(selectedDate!),
                          ),
                        ),
                      ),
                      if (selectedDate != null)
                        IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () => setState(() => selectedDate = null),
                        ),
                    ],
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, null),
                  child: const Text("Cancel"),
                ),
                ElevatedButton(
                  onPressed: () {
                    Navigator.pop(context, {
                      'save': true,
                      'date': selectedDate,
                    });
                  },
                  child: const Text("Save & Continue"),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _nameController.dispose();
    _phoneController.dispose();
    _ageController.dispose();
    _tempController.dispose();
    _pulseController.dispose();
    _spo2Controller.dispose();
    _sugarController.dispose();
    _bpController.dispose();
    _weightController.dispose();
    _heightController.dispose();
    _symptomsController.dispose();
    _signsController.dispose();
    _examinationController.dispose();
    _diagnosisController.dispose();
    _extraNotesController.dispose();
    _adviceTestsController.dispose();

    for (var p in _prescriptions) {
      p['name'].dispose();
      p['dosage'].dispose();
      p['frequency'].dispose();
      p['duration'].dispose();
      p['notes'].dispose();
      p['focusNode']?.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;

    return Scaffold(
      appBar: AppBar(title: const Text('New Patient'), centerTitle: true),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _addPrescription(),
        icon: const Icon(Icons.add),
        label: const Text("Add Drug"),
      ),
      body: SingleChildScrollView(
        controller: _scrollController,
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                "Patient Information",
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: primary,
                ),
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: "Patient Name *",
                  isDense: true,
                ),
                validator: (v) => v!.trim().isEmpty ? "Required" : null,
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _phoneController,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: "Phone Number *",
                  isDense: true,
                ),
                validator: (v) => v!.trim().isEmpty ? "Required" : null,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _ageController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: "Age",
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _gender,
                      decoration: const InputDecoration(
                        labelText: "Gender",
                        isDense: true,
                      ),
                      items: genderOptions
                          .map(
                            (g) => DropdownMenuItem(value: g, child: Text(g)),
                          )
                          .toList(),
                      onChanged: (val) => setState(() => _gender = val!),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                "Patient Vitals",
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: primary,
                ),
              ),
              const SizedBox(height: 8),
              GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: MediaQuery.of(context).size.width > 600 ? 4 : 2,
                childAspectRatio: 3.5,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
                children: [
                  TextFormField(
                    controller: _tempController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: "Temp (°C)",
                      isDense: true,
                    ),
                  ),
                  TextFormField(
                    controller: _pulseController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: "Pulse (bpm)",
                      isDense: true,
                    ),
                  ),
                  TextFormField(
                    controller: _spo2Controller,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: "SpO2 (%)",
                      isDense: true,
                    ),
                  ),
                  TextFormField(
                    controller: _sugarController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: "Sugar (mg/dL)",
                      isDense: true,
                    ),
                  ),
                  TextFormField(
                    controller: _bpController,
                    decoration: const InputDecoration(
                      labelText: "BP (e.g. 120/80)",
                      isDense: true,
                    ),
                  ),
                  TextFormField(
                    controller: _weightController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: (_) => _calculateBMI(),
                    decoration: const InputDecoration(
                      labelText: "Weight (kg)",
                      isDense: true,
                    ),
                  ),
                  TextFormField(
                    controller: _heightController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: (_) => _calculateBMI(),
                    decoration: const InputDecoration(
                      labelText: "Height (cm)",
                      isDense: true,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Card(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 8,
                    horizontal: 12,
                  ),
                  child: Center(
                    child: Text(
                      "BMI: ${_bmi.toStringAsFixed(1)}",
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: _bmi > 25 ? Colors.red : Colors.green,
                        fontSize: 16,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                "Clinical Notes",
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: primary,
                ),
              ),
              const SizedBox(height: 8),
              _buildMultilineField(_symptomsController, "Symptoms"),
              _buildMultilineField(_signsController, "Signs"),
              _buildMultilineField(
                _examinationController,
                "Examination Findings",
              ),
              _buildMultilineField(_diagnosisController, "Diagnosis"),
              _buildMultilineField(
                _extraNotesController,
                "Extra Medical Notes",
              ),
              _buildMultilineField(
                _adviceTestsController,
                "Advice / Investigations",
              ),
              const SizedBox(height: 16),
              Text(
                "Drug Treatment",
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: primary,
                ),
              ),
              const SizedBox(height: 8),

              // Fixed Prescription List
              ..._prescriptions.asMap().entries.map((entry) {
                int idx = entry.key;
                var p = entry.value;

                return Card(
                  key: ValueKey(p['id']),
                  margin: const EdgeInsets.only(bottom: 8),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: RawAutocomplete<Map<String, dynamic>>(
                                textEditingController: p['name'],
                                focusNode: p['focusNode'],
                                optionsBuilder:
                                    (TextEditingValue textEditingValue) {
                                      if (textEditingValue.text
                                          .trim()
                                          .isEmpty) {
                                        return const Iterable<
                                          Map<String, dynamic>
                                        >.empty();
                                      }
                                      final query = textEditingValue.text
                                          .toLowerCase();
                                      return _drugHistory.where(
                                        (drug) => drug['name']
                                            .toString()
                                            .toLowerCase()
                                            .contains(query),
                                      );
                                    },
                                displayStringForOption: (option) =>
                                    option['name'],
                                fieldViewBuilder:
                                    (
                                      context,
                                      textEditingController,
                                      focusNode,
                                      onFieldSubmitted,
                                    ) {
                                      return TextFormField(
                                        controller: textEditingController,
                                        focusNode: focusNode,
                                        decoration: const InputDecoration(
                                          labelText: "Drug Name",
                                          hintText:
                                              "Type to search previous drugs...",
                                          isDense: true,
                                        ),
                                      );
                                    },
                                onSelected: (selected) =>
                                    _onDrugSelected(selected, p),
                                optionsViewBuilder:
                                    (context, onSelected, options) => Align(
                                      alignment: Alignment.topLeft,
                                      child: Material(
                                        elevation: 8,
                                        borderRadius: BorderRadius.circular(8),
                                        child: ConstrainedBox(
                                          constraints: const BoxConstraints(
                                            maxHeight: 400,
                                          ),
                                          child: ListView.builder(
                                            padding: EdgeInsets.zero,
                                            shrinkWrap: true,
                                            itemCount: options.length,
                                            itemBuilder: (context, index) {
                                              final drug = options.elementAt(
                                                index,
                                              );
                                              final subtitle =
                                                  [
                                                        drug['form'],
                                                        drug['dosage'],
                                                        drug['frequency'],
                                                        drug['duration'],
                                                        drug['notes'].isNotEmpty
                                                            ? drug['notes']
                                                            : null,
                                                      ]
                                                      .where(
                                                        (e) =>
                                                            e != null &&
                                                            e
                                                                .toString()
                                                                .trim()
                                                                .isNotEmpty,
                                                      )
                                                      .join(' • ');

                                              return ListTile(
                                                leading: const Icon(
                                                  Icons.medication,
                                                  color: Colors.teal,
                                                ),
                                                title: Text(
                                                  drug['name'],
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                ),
                                                subtitle: Text(
                                                  subtitle.isEmpty
                                                      ? "No details"
                                                      : subtitle,
                                                  style: const TextStyle(
                                                    fontSize: 12,
                                                  ),
                                                  maxLines: 3,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                                onTap: () => onSelected(drug),
                                              );
                                            },
                                          ),
                                        ),
                                      ),
                                    ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 2,
                              child: DropdownButtonFormField<String>(
                                value: p['form'],
                                isExpanded: true,
                                items: drugForms
                                    .map(
                                      (f) => DropdownMenuItem(
                                        value: f,
                                        child: Text(
                                          f,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontSize: 13),
                                        ),
                                      ),
                                    )
                                    .toList(),
                                onChanged: (val) =>
                                    setState(() => p['form'] = val!),
                                decoration: const InputDecoration(
                                  labelText: "Form",
                                  isDense: true,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: p['dosage'],
                                decoration: const InputDecoration(
                                  labelText: "Dosage (e.g. 500mg)",
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextFormField(
                                controller: p['frequency'],
                                decoration: const InputDecoration(
                                  labelText: "Frequency (e.g. 1-0-1)",
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextFormField(
                                controller: p['duration'],
                                decoration: const InputDecoration(
                                  labelText: "Duration (e.g. 5 days)",
                                  isDense: true,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        TextFormField(
                          controller: p['notes'],
                          maxLines: 2,
                          decoration: const InputDecoration(
                            labelText: "Notes (optional)",
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            onPressed: () => _removePrescription(idx),
                            icon: const Icon(Icons.delete, color: Colors.red),
                            label: const Text(
                              "Remove",
                              style: TextStyle(color: Colors.red),
                            ),
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),

              const SizedBox(height: 40),
              SizedBox(
                width: double.infinity,
                height: 55,
                child: ElevatedButton(
                  onPressed: _isSaving ? null : _savePatient,
                  child: _isSaving
                      ? const CircularProgressIndicator(color: Colors.white)
                      : const Text(
                          "SAVE PATIENT",
                          style: TextStyle(fontSize: 18),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMultilineField(TextEditingController controller, String label) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextFormField(
        controller: controller,
        decoration: InputDecoration(
          labelText: label,
          alignLabelWithHint: true,
          isDense: true,
        ),
        maxLines: 3,
        textInputAction: TextInputAction.newline,
      ),
    );
  }
}
