import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../core/widgets/async_view.dart';
import '../../learning/domain/models.dart';
import '../data/cv_repository.dart';
import '../domain/cv_pdf.dart';

/// Fonts that can write more than Western European letters (names in Arabic, accents...). They are fetched once;
/// without a connection the PDF falls back to the built-in font.
Future<pw.ThemeData?> _fonts(bool serif) async {
  try {
    return pw.ThemeData.withFont(
      base: serif ? await PdfGoogleFonts.notoSerifRegular() : await PdfGoogleFonts.notoSansRegular(),
      bold: serif ? await PdfGoogleFonts.notoSerifBold() : await PdfGoogleFonts.notoSansBold(),
      italic: serif ? await PdfGoogleFonts.notoSerifItalic() : await PdfGoogleFonts.notoSansItalic(),
      fontFallback: [await PdfGoogleFonts.notoNaskhArabicRegular()],
    );
  } catch (_) {
    return null;
  }
}

/// The CV as a PDF, with share, save and print.
class CvPreviewScreen extends ConsumerWidget {
  const CvPreviewScreen({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cv = ref.watch(cvProvider(id));
    return Scaffold(
      appBar: AppBar(title: const Text('PDF preview')),
      body: AsyncView<Json>(
        value: cv,
        onRetry: () => ref.invalidate(cvProvider(id)),
        builder: (data) {
          final template = data['template'] as String? ?? 'clean';
          final fileName = '${(data['cv'] as Json)['name']}.pdf'.replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ');
          return PdfPreview(
            pdfFileName: fileName,
            canDebug: false,
            canChangeOrientation: false,
            build: (format) async =>
                buildCvPdf(data['cv'] as Json, template, theme: await _fonts(template == 'classic'), format: format),
          );
        },
      ),
    );
  }
}
