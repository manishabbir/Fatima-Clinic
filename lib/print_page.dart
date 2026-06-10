import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:printing/printing.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'pharmacy_page.dart';

class PrintPage extends StatefulWidget {
  final Map<String, dynamic> patientData;
  final String patientId;
  const PrintPage({
    Key? key,
    required this.patientData,
    required this.patientId,
  }) : super(key: key);

  @override
  State<PrintPage> createState() => _PrintPageState();
}

class _PrintPageState extends State<PrintPage> {
  static const _defaultHospitalName = "FATIMA CLINIC";
  static const _defaultDoctorName = "Dr Mirza Imran Shabbir";
  static const _defaultQualification = "MBBS, SMLE (Medicine), RMP.";
  static const _defaultClinicAddress =
      "Street 20 Main Road Nisar Colony Near Rana Gulzari Estate Agency. PHONE:03008932525";
  static const _defaultFooterText =
      "This is a computer-generated prescription - Not valid for medico-legal purposes - Thank you for trusting us!";
  static const _defaultHospitalFontSize = 20.0;
  static const _defaultDoctorFontSize = 28.0;
  static const _defaultQualFontSize = 15.0;
  static const _defaultAddressFontSize = 12.0;
  static const _defaultPatientInfoFontSize = 9.0;
  static const _defaultPatientIdFontSize = 9.0;
  static const _defaultSectionHeadingSize = 12.0;
  static const _defaultSectionTextSize = 9.0;

  String hospitalName = _defaultHospitalName;
  String doctorName = _defaultDoctorName;
  String qualification = _defaultQualification;
  String clinicAddress = _defaultClinicAddress;
  String footerText = _defaultFooterText;

  double hospitalFontSize = _defaultHospitalFontSize;
  double doctorNameFontSize = _defaultDoctorFontSize;
  double qualFontSize = _defaultQualFontSize;
  double addressFontSize = _defaultAddressFontSize;
  double patientInfoFontSize = _defaultPatientInfoFontSize;
  double patientIdFontSize = _defaultPatientIdFontSize;
  double sectionHeadingSize = _defaultSectionHeadingSize;
  double sectionTextSize = _defaultSectionTextSize;

  late SharedPreferences prefs;
  bool isLoading = true;
  late final List<Map<String, dynamic>> _prescriptionsForPrint;
  static const _printJobName = 'Prescription';

  List<Map<String, dynamic>> get _currentPrescriptions {
    return _prescriptionsForPrint;
  }

  List<Map<String, dynamic>> _normalizePrescriptions(dynamic raw) {
    dynamic normalized = raw;
    if (normalized is String && normalized.trim().isNotEmpty) {
      try {
        normalized = jsonDecode(normalized);
      } catch (_) {
        normalized = null;
      }
    }

    Iterable items;
    if (normalized is List) {
      items = normalized;
    } else if (normalized is Iterable) {
      items = normalized;
    } else if (normalized is Map) {
      items = normalized.values;
    } else {
      items = const [];
    }

    return items
        .whereType<Map>()
        .map((m) => m.map((k, v) => MapEntry(k.toString(), v)))
        .map((m) => Map<String, dynamic>.from(m))
        .map((m) {
          if (m['drugName'] == null && m['name'] != null) {
            m['drugName'] = m['name'];
          }
          return m;
        })
        .toList();
  }

  @override
  void initState() {
    super.initState();
    _prescriptionsForPrint = _normalizePrescriptions(
      widget.patientData['prescriptions'],
    );
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    prefs = await SharedPreferences.getInstance();
    setState(() {
      hospitalName = prefs.getString('hospitalName') ?? "CITY HOSPITAL";
      doctorName = prefs.getString('doctorName') ?? "Dr. Ahmed Khan";
      qualification =
          prefs.getString('qualification') ?? "MBBS, FCPS (Medicine)";
      clinicAddress =
          prefs.getString('clinicAddress') ??
          "123 Health Street, Medical City, Phone: +92 300 1234567";
      footerText =
          prefs.getString('footerText') ??
          "This is a computer-generated prescription - Not valid for medico-legal purposes - Thank you for trusting us!";

      hospitalFontSize = prefs.getDouble('hospitalFontSize') ?? 28;
      doctorNameFontSize = prefs.getDouble('doctorNameFontSize') ?? 22;
      qualFontSize = prefs.getDouble('qualFontSize') ?? 15;
      addressFontSize = prefs.getDouble('addressFontSize') ?? 12;
      patientInfoFontSize = prefs.getDouble('patientInfoFontSize') ?? 13;
      patientIdFontSize = prefs.getDouble('patientIdFontSize') ?? 13;
      sectionHeadingSize = prefs.getDouble('sectionHeadingSize') ?? 14;
      sectionTextSize = prefs.getDouble('sectionTextSize') ?? 11;

      isLoading = false;
    });
  }

  Future<void> _saveSettings() async {
    await prefs.setString('hospitalName', hospitalName);
    await prefs.setString('doctorName', doctorName);
    await prefs.setString('qualification', qualification);
    await prefs.setString('clinicAddress', clinicAddress);
    await prefs.setString('footerText', footerText);
    await prefs.setDouble('hospitalFontSize', hospitalFontSize);
    await prefs.setDouble('doctorNameFontSize', doctorNameFontSize);
    await prefs.setDouble('qualFontSize', qualFontSize);
    await prefs.setDouble('addressFontSize', addressFontSize);
    await prefs.setDouble('patientInfoFontSize', patientInfoFontSize);
    await prefs.setDouble('patientIdFontSize', patientIdFontSize);
    await prefs.setDouble('sectionHeadingSize', sectionHeadingSize);
    await prefs.setDouble('sectionTextSize', sectionTextSize);

    try {
      await FirebaseFirestore.instance
          .collection('prescription_settings')
          .doc('default')
          .set({
            'hospitalName': hospitalName,
            'doctorName': doctorName,
            'qualification': qualification,
            'clinicAddress': clinicAddress,
            'footerText': footerText,
            'hospitalFontSize': hospitalFontSize,
            'doctorNameFontSize': doctorNameFontSize,
            'qualFontSize': qualFontSize,
            'addressFontSize': addressFontSize,
            'patientInfoFontSize': patientInfoFontSize,
            'patientIdFontSize': patientIdFontSize,
            'sectionHeadingSize': sectionHeadingSize,
            'sectionTextSize': sectionTextSize,
            'updatedAt': FieldValue.serverTimestamp(),
          });
    } catch (e) {
      debugPrint("Firestore save failed: $e");
    }

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text("Settings Saved & Applied!")));
  }

  void _showSettingsDialog() {
    String tempHospital = hospitalName;
    String tempDoctor = doctorName;
    String tempQual = qualification;
    String tempAddress = clinicAddress;
    String tempFooterText = footerText;

    double tempHospitalFS = hospitalFontSize;
    double tempDoctorFS = doctorNameFontSize;
    double tempQualFS = qualFontSize;
    double tempAddressFS = addressFontSize;
    double tempPatientInfoFS = patientInfoFontSize;
    double tempPatientIdFS = patientIdFontSize;
    double tempSectionHeadingFS = sectionHeadingSize;
    double tempSectionTextFS = sectionTextSize;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, dialogSetState) => AlertDialog(
          title: const Text(
            "Prescription Settings",
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildTextField("Hospital Name", tempHospital, (v) {
                    tempHospital = v;
                    hospitalName = v;
                    setState(() {});
                  }),
                  _buildTextField("Doctor Name", tempDoctor, (v) {
                    tempDoctor = v;
                    doctorName = v;
                    setState(() {});
                  }),
                  _buildTextField("Qualification", tempQual, (v) {
                    tempQual = v;
                    qualification = v;
                    setState(() {});
                  }),
                  _buildTextField("Clinic Address", tempAddress, (v) {
                    tempAddress = v;
                    clinicAddress = v;
                    setState(() {});
                  }, maxLines: 2),
                  _buildTextField("Footer Text", tempFooterText, (v) {
                    tempFooterText = v;
                    footerText = v;
                    setState(() {});
                  }, maxLines: 2),
                  const Divider(height: 30),
                  const Text(
                    "Font Sizes",
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  _buildSlider("Hospital Name", tempHospitalFS, 20, 40, (v) {
                    dialogSetState(() => tempHospitalFS = v);
                    hospitalFontSize = v;
                    setState(() {});
                  }),
                  _buildSlider("Doctor Name", tempDoctorFS, 16, 32, (v) {
                    dialogSetState(() => tempDoctorFS = v);
                    doctorNameFontSize = v;
                    setState(() {});
                  }),
                  _buildSlider("Qualification", tempQualFS, 10, 22, (v) {
                    dialogSetState(() => tempQualFS = v);
                    qualFontSize = v;
                    setState(() {});
                  }),
                  _buildSlider("Address", tempAddressFS, 8, 16, (v) {
                    dialogSetState(() => tempAddressFS = v);
                    addressFontSize = v;
                    setState(() {});
                  }),
                  _buildSlider("Patient Info Text", tempPatientInfoFS, 10, 18, (
                    v,
                  ) {
                    dialogSetState(() => tempPatientInfoFS = v);
                    patientInfoFontSize = v;
                    setState(() {});
                  }),
                  _buildSlider("Patient ID Text", tempPatientIdFS, 10, 18, (v) {
                    dialogSetState(() => tempPatientIdFS = v);
                    patientIdFontSize = v;
                    setState(() {});
                  }),
                  _buildSlider(
                    "Section Headings",
                    tempSectionHeadingFS,
                    12,
                    20,
                    (v) {
                      dialogSetState(() => tempSectionHeadingFS = v);
                      sectionHeadingSize = v;
                      setState(() {});
                    },
                  ),
                  _buildSlider("Section Body Text", tempSectionTextFS, 8, 16, (
                    v,
                  ) {
                    dialogSetState(() => tempSectionTextFS = v);
                    sectionTextSize = v;
                    setState(() {});
                  }),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                dialogSetState(() {
                  tempHospital = _defaultHospitalName;
                  tempDoctor = _defaultDoctorName;
                  tempQual = _defaultQualification;
                  tempAddress = _defaultClinicAddress;
                  tempFooterText = _defaultFooterText;
                  tempHospitalFS = _defaultHospitalFontSize;
                  tempDoctorFS = _defaultDoctorFontSize;
                  tempQualFS = _defaultQualFontSize;
                  tempAddressFS = _defaultAddressFontSize;
                  tempPatientInfoFS = _defaultPatientInfoFontSize;
                  tempPatientIdFS = _defaultPatientIdFontSize;
                  tempSectionHeadingFS = _defaultSectionHeadingSize;
                  tempSectionTextFS = _defaultSectionTextSize;
                });
                hospitalName = _defaultHospitalName;
                doctorName = _defaultDoctorName;
                qualification = _defaultQualification;
                clinicAddress = _defaultClinicAddress;
                footerText = _defaultFooterText;
                hospitalFontSize = _defaultHospitalFontSize;
                doctorNameFontSize = _defaultDoctorFontSize;
                qualFontSize = _defaultQualFontSize;
                addressFontSize = _defaultAddressFontSize;
                patientInfoFontSize = _defaultPatientInfoFontSize;
                patientIdFontSize = _defaultPatientIdFontSize;
                sectionHeadingSize = _defaultSectionHeadingSize;
                sectionTextSize = _defaultSectionTextSize;
                setState(() {});
              },
              child: const Text("Reset to Default"),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text("Cancel"),
            ),
            ElevatedButton(
              onPressed: () {
                _saveSettings();
                Navigator.pop(ctx);
              },
              child: const Text(
                "Save Permanently",
                style: TextStyle(color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTextField(
    String label,
    String value,
    Function(String) onChanged, {
    int maxLines = 1,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: TextField(
        controller: TextEditingController(text: value)
          ..selection = TextSelection.fromPosition(
            TextPosition(offset: value.length),
          ),
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
        maxLines: maxLines,
        onChanged: onChanged,
      ),
    );
  }

  Widget _buildSlider(
    String label,
    double value,
    double min,
    double max,
    Function(double) onChanged,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          SizedBox(
            width: 180,
            child: Text(label, style: const TextStyle(fontSize: 13)),
          ),
          Expanded(
            child: Slider(
              value: value,
              min: min,
              max: max,
              divisions: 30,
              label: value.toStringAsFixed(1),
              activeColor: Colors.teal[700],
              onChanged: onChanged,
            ),
          ),
          SizedBox(
            width: 50,
            child: Text(
              value.toStringAsFixed(1),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  Future<Uint8List> _generatePdf(PdfPageFormat format) async {
    return _generatePdfWithFollowup(format, includeFollowup: true);
  }

  Future<Uint8List> _generatePdfWithFollowup(
    PdfPageFormat format, {
    required bool includeFollowup,
  }) async {
    final pdf = pw.Document();
    // Load fonts from local assets
    final font = pw.Font.ttf(
      await rootBundle.load("assets/fonts/Roboto-Regular.ttf"),
    );
    final bold = pw.Font.ttf(
      await rootBundle.load("assets/fonts/Roboto-Bold.ttf"),
    );
    final italic = pw.Font.ttf(
      await rootBundle.load("assets/fonts/Roboto-Italic.ttf"),
    );

    pw.Font? urduFont;
    try {
      urduFont = pw.Font.ttf(
        await rootBundle.load("assets/fonts/NotoNaskhArabic-Regular.ttf"),
      );
    } catch (e) {
      debugPrint("Urdu font not found: $e");
    }
    final urduFallback = urduFont == null ? const <pw.Font>[] : [urduFont];
    final theme = pw.ThemeData.withFont(
      base: font,
      bold: bold,
      italic: italic,
      fontFallback: urduFallback,
    );

    String dateStr = DateTime.now().toString().substring(0, 16);

    final prescriptions = _currentPrescriptions;
    final leftPatientInfoSize = (patientInfoFontSize - 1)
        .clamp(10, 16)
        .toDouble();
    final leftSectionTextSize = (sectionTextSize - 1).clamp(8, 14).toDouble();
    final leftHeadingSize = (sectionHeadingSize - 1).clamp(10, 16).toDouble();

    pdf.addPage(
      pw.Page(
        theme: theme,
        pageFormat: format,
        margin: const pw.EdgeInsets.all(40),
        build: (_) => pw.Stack(
          children: [
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Center(
                  child: pw.Column(
                    children: [
                      pw.Text(
                        hospitalName,
                        style: pw.TextStyle(
                          font: bold,
                          fontSize: hospitalFontSize,
                        ),
                      ),
                      pw.Text(
                        doctorName,
                        style: pw.TextStyle(
                          font: bold,
                          fontSize: doctorNameFontSize,
                        ),
                      ),
                      pw.Text(
                        qualification,
                        style: pw.TextStyle(
                          font: italic,
                          fontSize: qualFontSize,
                        ),
                      ),
                      pw.SizedBox(height: 10),
                      pw.Text(
                        clinicAddress,
                        style: pw.TextStyle(fontSize: addressFontSize),
                      ),
                    ],
                  ),
                ),
                pw.Divider(thickness: 2, height: 40),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          "Patient: ${widget.patientData['name'] ?? 'N/A'}",
                          style: pw.TextStyle(
                            font: bold,
                            fontSize: leftPatientInfoSize,
                          ),
                        ),
                        pw.Text(
                          "Phone: ${widget.patientData['phone'] ?? 'N/A'}",
                          style: pw.TextStyle(fontSize: leftPatientInfoSize),
                        ),
                        pw.Text(
                          "Age: ${widget.patientData['age'] ?? 'N/A'}  Gender: ${widget.patientData['gender'] ?? 'N/A'}",
                          style: pw.TextStyle(fontSize: leftPatientInfoSize),
                        ),
                        pw.Text(
                          "Date: $dateStr",
                          style: pw.TextStyle(fontSize: leftPatientInfoSize),
                        ),
                      ],
                    ),
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.end,
                      children: [
                        pw.Text(
                          "Patient ID: ${widget.patientId.substring(0, 10).toUpperCase()}",
                          style: pw.TextStyle(
                            font: bold,
                            fontSize: patientIdFontSize,
                          ),
                        ),
                        pw.Text(
                          urduFont != null
                              ? "نوٹ: اگر کسی دوا سے الرجی ہو تو فوری طور پر قریبی کلینک سے رابطہ کریں۔"
                              : "NOTE: For any drug allergy, contact the nearest clinic immediately.",
                          textDirection: urduFont != null
                              ? pw.TextDirection.rtl
                              : pw.TextDirection.ltr,
                          style: pw.TextStyle(
                            font: urduFont ?? italic,
                            fontSize: patientIdFontSize - 2,
                            fontFallback: urduFallback,
                          ),
                        ),
                        if (widget.patientData['nextVisitDateFormatted'] !=
                            null)
                          pw.Directionality(
                            textDirection: pw.TextDirection.rtl,
                            child: pw.Row(
                              mainAxisSize: pw.MainAxisSize.min,
                              children: [
                                pw.Text(
                                  "اگلی ملاقات کی تاریخ:",
                                  style: pw.TextStyle(
                                    font: urduFont ?? italic,
                                    fontSize: patientIdFontSize - 2,
                                    fontWeight: pw.FontWeight.bold,
                                    fontFallback: urduFallback,
                                  ),
                                ),
                                pw.Padding(
                                  padding: const pw.EdgeInsets.symmetric(
                                    horizontal: 4,
                                  ),
                                  child: pw.Text(
                                    "${widget.patientData['nextVisitDateFormatted']}",
                                    textDirection: pw.TextDirection.ltr,
                                    style: pw.TextStyle(
                                      font: bold,
                                      fontSize: patientIdFontSize - 2,
                                      fontWeight: pw.FontWeight.bold,
                                    ),
                                  ),
                                ),
                                pw.Text(
                                  "ضرور تشریف لائیں",
                                  style: pw.TextStyle(
                                    font: urduFont ?? italic,
                                    fontSize: patientIdFontSize - 2,
                                    fontWeight: pw.FontWeight.bold,
                                    fontFallback: urduFallback,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
                pw.SizedBox(height: 25),
                pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.SizedBox(
                      width: 140,
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          _section("VITALS", bold),
                          _txt(
                            "BP: ${widget.patientData['bloodPressure'] ?? '-'}",
                            font,
                            leftSectionTextSize,
                          ),
                          _txt(
                            "Pulse: ${widget.patientData['pulse'] ?? '-'} bpm",
                            font,
                            leftSectionTextSize,
                          ),
                          _txt(
                            "Temp: ${widget.patientData['temperature'] ?? '-'} C",
                            font,
                            leftSectionTextSize,
                          ),
                          _txt(
                            "SpO2: ${widget.patientData['spo2'] ?? '-'} %",
                            font,
                            leftSectionTextSize,
                          ),
                          _txt(
                            "BS: ${widget.patientData['bloodSugar'] ?? '-'} mg/dL",
                            font,
                            leftSectionTextSize,
                          ),
                          _txt(
                            "Weight: ${widget.patientData['weight'] ?? '-'} kg",
                            font,
                            leftSectionTextSize,
                          ),
                          _txt(
                            "Height: ${widget.patientData['height'] ?? '-'} cm",
                            font,
                            leftSectionTextSize,
                          ),
                          _txt(
                            "BMI: ${(widget.patientData['bmi'] as num?)?.toStringAsFixed(1) ?? '-'}",
                            bold,
                            leftHeadingSize,
                          ),
                          pw.SizedBox(height: 8),
                          _section("SYMPTOMS", bold),
                          pw.Text(
                            widget.patientData['symptoms'] ?? '-',
                            style: pw.TextStyle(
                              font: font,
                              fontSize: leftSectionTextSize,
                            ),
                          ),
                          pw.SizedBox(height: 8),
                          _section("CLINICAL SIGNS", bold),
                          pw.Text(
                            widget.patientData['signs'] ?? '-',
                            style: pw.TextStyle(
                              font: font,
                              fontSize: leftSectionTextSize,
                            ),
                          ),
                          pw.SizedBox(height: 8),
                          _section("EXAMINATION", bold),
                          pw.Text(
                            widget.patientData['examination'] ?? '-',
                            style: pw.TextStyle(
                              font: font,
                              fontSize: leftSectionTextSize,
                            ),
                          ),
                          pw.SizedBox(height: 8),
                          _section("DIAGNOSIS", bold),
                          pw.Text(
                            widget.patientData['diagnosis'] ?? '-',
                            style: pw.TextStyle(
                              font: font,
                              fontSize: leftHeadingSize,
                            ),
                          ),
                        ],
                      ),
                    ),
                    pw.SizedBox(width: 30),
                    pw.Expanded(
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          if (includeFollowup)
                            pw.Align(
                              alignment: pw.Alignment.centerRight,
                              child: pw.Directionality(
                                textDirection: pw.TextDirection.rtl,
                                child: pw.Text(
                                  "اس نسخے کے ساتھ آپ 2 دن کے اندر مفت دوبارہ چیک اپ کروا سکتے ہیں۔",
                                  style: pw.TextStyle(
                                    font: urduFont ?? bold,
                                    fontSize: 13,
                                    color: PdfColors.black,
                                  ),
                                ),
                              ),
                            ),
                          pw.SizedBox(height: 15),
                          _section("PRESCRIPTION", bold, underline: true),
                          pw.SizedBox(height: 8),
                          if (prescriptions.isNotEmpty)
                            pw.Column(
                              children: [
                                _rxHeaderRow(bold),
                                pw.SizedBox(height: 2),
                                ...prescriptions.asMap().entries.map((entry) {
                                  return _rxRow(
                                    entry.key + 1,
                                    entry.value,
                                    entry.key.isEven,
                                    font,
                                    bold,
                                  );
                                }).toList(),
                              ],
                            )
                          else
                            pw.Text(
                              "No medications prescribed.",
                              style: pw.TextStyle(
                                font: font,
                                fontSize: sectionTextSize,
                              ),
                            ),
                          pw.SizedBox(height: 20),
                          if ((widget.patientData['adviceTests'] ?? '')
                              .toString()
                              .trim()
                              .isNotEmpty) ...[
                            _section("ADVICE / RECOMMENDED TESTS", bold),
                            pw.Text(
                              widget.patientData['adviceTests'],
                              style: pw.TextStyle(
                                font: font,
                                fontSize: sectionTextSize,
                              ),
                            ),
                          ],
                          if ((widget.patientData['extraMedicalNotes'] ?? '')
                              .toString()
                              .trim()
                              .isNotEmpty) ...[
                            pw.SizedBox(height: 15),
                            _section("DIETARY & MEDICAL INSTRUCTIONS", bold),
                            pw.Text(
                              widget.patientData['extraMedicalNotes'],
                              style: pw.TextStyle(
                                font: font,
                                fontSize: sectionTextSize,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                pw.SizedBox(height: 100),
              ],
            ),
            pw.Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: pw.Column(
                children: [
                  pw.Align(
                    alignment: pw.Alignment.centerRight,
                    child: pw.Padding(
                      padding: const pw.EdgeInsets.only(right: 0),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.end,
                        children: [
                          pw.Container(
                            width: 250,
                            height: 1,
                            color: PdfColors.blue900,
                          ),
                          pw.SizedBox(height: 8),
                          pw.Text(
                            "(Doctor's Signature)",
                            style: pw.TextStyle(
                              font: italic,
                              fontSize: 14,
                              color: PdfColors.blue900,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  pw.SizedBox(height: 10),
                  pw.Divider(thickness: 1),
                  pw.SizedBox(height: 15),
                  pw.Center(
                    child: pw.Text(
                      footerText,
                      style: pw.TextStyle(
                        font: italic,
                        fontSize: 9,
                        color: PdfColors.black,
                      ),
                      textAlign: pw.TextAlign.center,
                    ),
                  ),
                  pw.SizedBox(height: 10),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    return pdf.save();
  }

  Future<bool?> _confirmFollowupPrint(BuildContext context) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Include follow-up line?"),
        content: const Text(
          "Do you want to print the Urdu follow-up line on the prescription?",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, null),
            child: const Text("Cancel"),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text("No"),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text("Yes"),
          ),
        ],
      ),
    );
  }

  Future<void> _handlePrintAction(
    BuildContext context,
    LayoutCallback build,
    PdfPageFormat pageFormat,
  ) async {
    final includeFollowup = await _confirmFollowupPrint(context);
    if (includeFollowup == null) return;
    try {
      await Printing.layoutPdf(
        onLayout: (format) =>
            _generatePdfWithFollowup(format, includeFollowup: includeFollowup),
        name: _printJobName,
        format: pageFormat,
      );
    } catch (e) {
      debugPrint("Print failed: $e");
    }
  }

  pw.Widget _txt(String text, pw.Font? font, [double size = 11]) => pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 4),
    child: pw.Text(
      text,
      style: pw.TextStyle(font: font, fontSize: size.clamp(8, 20)),
    ),
  );

  pw.Widget _section(String title, pw.Font font, {bool underline = false}) =>
      pw.Container(
        margin: const pw.EdgeInsets.only(top: 15, bottom: 8),
        decoration: underline
            ? const pw.BoxDecoration(
                border: pw.Border(bottom: pw.BorderSide(width: 1.8)),
              )
            : null,
        child: pw.Text(
          title,
          style: pw.TextStyle(
            font: font,
            fontSize: sectionHeadingSize,
            fontWeight: pw.FontWeight.bold,
          ),
        ),
      );

  pw.Widget _rxHeaderRow(pw.Font bold) => pw.Row(
    children: [
      _rxCellBox(
        "No",
        bold,
        flex: 2,
        bg: PdfColors.teal700,
        color: PdfColors.white,
      ),
      _rxCellBox(
        "Drug",
        bold,
        flex: 7,
        bg: PdfColors.teal700,
        color: PdfColors.white,
        align: pw.TextAlign.left,
      ),
      _rxCellBox(
        "Form",
        bold,
        flex: 4,
        bg: PdfColors.teal700,
        color: PdfColors.white,
      ),
      _rxCellBox(
        "Dose",
        bold,
        flex: 4,
        bg: PdfColors.teal700,
        color: PdfColors.white,
      ),
      _rxCellBox(
        "Freq",
        bold,
        flex: 4,
        bg: PdfColors.teal700,
        color: PdfColors.white,
      ),
      _rxCellBox(
        "Days",
        bold,
        flex: 3,
        bg: PdfColors.teal700,
        color: PdfColors.white,
      ),
      _rxCellBox(
        "Notes",
        bold,
        flex: 6,
        bg: PdfColors.teal700,
        color: PdfColors.white,
        align: pw.TextAlign.left,
      ),
    ],
  );

  pw.Widget _rxRow(
    int index,
    Map<String, dynamic> drug,
    bool isEven,
    pw.Font font,
    pw.Font bold,
  ) => pw.Row(
    children: [
      _rxCellBox(
        index.toString(),
        font,
        flex: 2,
        bg: isEven ? PdfColors.white : PdfColors.grey100,
      ),
      _rxCellBox(
        drug['drugName'] ?? '-',
        bold,
        flex: 7,
        bg: isEven ? PdfColors.white : PdfColors.grey100,
        align: pw.TextAlign.left,
      ),
      _rxCellBox(
        drug['form'] ?? 'Tab',
        font,
        flex: 4,
        bg: isEven ? PdfColors.white : PdfColors.grey100,
      ),
      _rxCellBox(
        drug['dosage'] ?? '-',
        font,
        flex: 4,
        bg: isEven ? PdfColors.white : PdfColors.grey100,
      ),
      _rxCellBox(
        drug['frequency'] ?? '-',
        font,
        flex: 4,
        bg: isEven ? PdfColors.white : PdfColors.grey100,
      ),
      _rxCellBox(
        drug['duration'] ?? '-',
        font,
        flex: 3,
        bg: isEven ? PdfColors.white : PdfColors.grey100,
      ),
      _rxCellBox(
        drug['notes'] ?? '-',
        font,
        flex: 6,
        bg: isEven ? PdfColors.white : PdfColors.grey100,
        align: pw.TextAlign.left,
      ),
    ],
  );

  pw.Widget _rxCellBox(
    dynamic text,
    pw.Font? font, {
    bool bold = false,
    int flex = 1,
    PdfColor bg = PdfColors.white,
    PdfColor color = PdfColors.black,
    pw.TextAlign align = pw.TextAlign.center,
  }) => pw.Expanded(
    flex: flex,
    child: pw.Container(
      decoration: pw.BoxDecoration(
        color: bg,
        border: pw.Border.all(color: PdfColors.black, width: 0.5),
      ),
      padding: const pw.EdgeInsets.symmetric(vertical: 4, horizontal: 4),
      alignment: align == pw.TextAlign.left
          ? pw.Alignment.centerLeft
          : pw.Alignment.center,
      child: pw.Text(
        text == null || text.toString().isEmpty ? '-' : text.toString(),
        style: pw.TextStyle(
          font: font,
          fontSize: sectionTextSize - 0.5,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
          color: color,
        ),
        textAlign: align,
        maxLines: 3,
      ),
    ),
  );

  pw.Widget _cell(
    String text,
    pw.Font? font, {
    pw.TextAlign align = pw.TextAlign.center,
  }) => pw.Container(
    padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 4),
    alignment: align == pw.TextAlign.left
        ? pw.Alignment.centerLeft
        : pw.Alignment.center,
    child: pw.Text(
      text.isEmpty ? '-' : text,
      style: pw.TextStyle(font: font, fontSize: sectionTextSize - 0.5),
    ),
  );

  pw.Widget _noWrapCell(String text, pw.Font? font, {bool bold = false}) =>
      pw.Container(
        padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        alignment: pw.Alignment.center,
        child: pw.FittedBox(
          fit: pw.BoxFit.scaleDown,
          child: pw.Text(
            text.isEmpty ? '-' : text,
            style: pw.TextStyle(
              font: font,
              fontSize: sectionTextSize - 0.5,
              fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
            ),
            maxLines: 1,
          ),
        ),
      );

  pw.Widget _drugNameCell(String text, pw.Font? font) => pw.Container(
    padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 4),
    alignment: pw.Alignment.centerLeft,
    child: pw.Text(
      ' ${text.isEmpty ? '-' : text}',
      style: pw.TextStyle(
        font: font,
        fontSize: sectionTextSize + 0.5,
        fontWeight: pw.FontWeight.bold,
        color: PdfColors.black,
      ),
      maxLines: 2,
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (isLoading)
      return const Scaffold(body: Center(child: CircularProgressIndicator()));

    return Scaffold(
      appBar: AppBar(
        title: const Text("Prescription Preview"),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: "Customize Prescription Template",
            onPressed: _showSettingsDialog,
          ),
        ],
      ),
      body: PdfPreview(
        build: _generatePdf,
        allowPrinting: false,
        actions: [
          PdfPreviewAction(
            icon: const Icon(Icons.print),
            onPressed: _handlePrintAction,
          ),
        ],
        canChangeOrientation: false,
        canChangePageFormat: false,
        canDebug: false,
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => PharmacyPage(prescriptions: _currentPrescriptions),
          ),
        ),
        child: const Icon(Icons.local_pharmacy),
      ),
    );
  }
}
