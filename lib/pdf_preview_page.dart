// lib/pdf_preview_page.dart
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:pdf/pdf.dart';
import 'dart:typed_data';

class PdfPreviewPage extends StatelessWidget {
  final Future<Uint8List> Function(PdfPageFormat) buildPdf;
  final List<String> drugList; // List of drug names from current prescription

  const PdfPreviewPage({
    super.key,
    required this.buildPdf,
    required this.drugList,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("PDF Preview"),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
      ),
      body: PdfPreview(
        build: buildPdf,
        allowPrinting: true,
        allowSharing: true,
        initialPageFormat: PdfPageFormat.a4,
        pdfFileName: 'prescription.pdf',
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => PharmacyPage(drugList: drugList),
            ),
          );
        },
        backgroundColor: Colors.teal,
        tooltip: 'Go to Pharmacy',
        child: const Icon(Icons.local_pharmacy),
      ),
    );
  }
}

class PharmacyPage extends StatelessWidget {
  final List<String> drugList;

  const PharmacyPage({super.key, required this.drugList});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Pharmacy Page'),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
      ),
      body: drugList.isEmpty
          ? const Center(
              child: Text(
                'No drugs listed in the current prescription.',
                style: TextStyle(fontSize: 18),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(8.0),
              itemCount: drugList.length,
              itemBuilder: (context, index) {
                final drug = drugList[index];
                return Card(
                  margin: const EdgeInsets.symmetric(vertical: 8.0),
                  child: ListTile(
                    leading: const Icon(Icons.medication, color: Colors.teal),
                    title: Text(
                      drug,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: const Text('Tap to search availability or order'),
                    trailing: const Icon(Icons.arrow_forward_ios),
                    onTap: () {
                      // Placeholder: You can integrate pharmacy search API here
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Searching for "$drug" in pharmacies...')),
                      );
                    },
                  ),
                );
              },
            ),
      floatingActionButton: drugList.isNotEmpty
          ? FloatingActionButton(
              onPressed: () {
                // Optional: Action for the entire prescription list
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Finding pharmacy that stocks all prescribed drugs...')),
                );
              },
              backgroundColor: Colors.teal,
              tooltip: 'Find Pharmacy for All Drugs',
              child: const Icon(Icons.search),
            )
          : null,
    );
  }
}