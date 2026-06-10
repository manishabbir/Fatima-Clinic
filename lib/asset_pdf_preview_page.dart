import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

class AssetPdfPreviewPage extends StatelessWidget {
  final String title;
  final String assetPath;
  final bool onlyFirstPage;
  final double rasterDpi;

  static final Map<String, Future<Uint8List>> _cachedBuilds = {};

  const AssetPdfPreviewPage({
    super.key,
    required this.title,
    required this.assetPath,
    this.onlyFirstPage = false,
    this.rasterDpi = 200,
  });

  Future<Uint8List> _buildPdf(PdfPageFormat format) async {
    final cacheKey = "$assetPath|$onlyFirstPage|$rasterDpi";
    final cached = _cachedBuilds[cacheKey];
    if (cached != null) return cached;
    final future = _buildPdfInternal();
    _cachedBuilds[cacheKey] = future;
    return future;
  }

  Future<Uint8List> _buildPdfInternal() async {
    final data = await rootBundle.load(assetPath);
    final bytes = data.buffer.asUint8List();
    if (!onlyFirstPage) return bytes;
    return _buildSinglePage(bytes);
  }

  Future<Uint8List> _buildSinglePage(Uint8List sourceBytes) async {
    final doc = pw.Document();

    await for (final page in Printing.raster(
      sourceBytes,
      pages: const [0],
      dpi: rasterDpi,
    )) {
      final image = pw.MemoryImage(await page.toPng());
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat(
            page.width.toDouble(),
            page.height.toDouble(),
          ),
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.FullPage(
            ignoreMargins: true,
            child: pw.Image(image, fit: pw.BoxFit.fill),
          ),
        ),
      );
      break;
    }

    return doc.save();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        centerTitle: true,
      ),
      body: PdfPreview(
        build: _buildPdf,
        canChangeOrientation: false,
        canChangePageFormat: false,
        canDebug: false,
      ),
    );
  }
}
