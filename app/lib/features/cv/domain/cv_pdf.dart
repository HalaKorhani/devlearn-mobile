import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../learning/domain/models.dart';

const _plum = PdfColor.fromInt(0xFF832161);
const _violet = PdfColor.fromInt(0xFF3D2645);

String _s(Object? v) => v is String ? v.trim() : '';
List<String> _strings(Object? v) => [for (final x in v as List? ?? const []) if (_s(x).isNotEmpty) _s(x)];
List<Json> _maps(Object? v) => [for (final x in v as List? ?? const []) x as Json];

/// Builds the A4 PDF of a CV with the same sections and template differences as the website's paper.
/// Empty sections and empty contact details are left out, so a half-filled CV still looks finished.
Future<Uint8List> buildCvPdf(Json cv, String template, {pw.ThemeData? theme, PdfPageFormat format = PdfPageFormat.a4}) {
  final p = cv['person'] as Json;
  final fullName = [_s(p['firstName']), _s(p['lastName'])].where((x) => x.isNotEmpty).join(' ');
  final contact = [_s(p['email']), _s(p['phone']), _s(p['location']), ..._s(p['links']).split('·').map((x) => x.trim())]
      .where((x) => x.isNotEmpty)
      .toList();
  final skills = _strings(cv['skills']);
  final languages = _strings(cv['languages']);
  final sidebar = template == 'sidebar';
  final accent = template == 'accent';
  final classic = template == 'classic';
  final heading = classic ? PdfColors.black : (accent ? _plum : _violet);

  const body = pw.TextStyle(fontSize: 10, lineSpacing: 2);
  const muted = pw.TextStyle(fontSize: 9, color: PdfColors.grey700);
  final bold = pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold);

  List<pw.Widget> section(String title, List<pw.Widget> children) => [
        pw.SizedBox(height: 10),
        pw.Text(title.toUpperCase(), style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: heading)),
        pw.Container(height: 0.6, color: accent ? _plum : PdfColors.grey400, margin: const pw.EdgeInsets.only(top: 2, bottom: 5)),
        ...children,
      ];

  /// One line: the main thing on the left, details on the right (or below when they are long).
  pw.Widget head(String left, String right, {pw.TextStyle? style}) => right.length > 45
      ? pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Text(left, style: style ?? bold),
          pw.Text(right, style: muted),
        ])
      : pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Expanded(child: pw.Text(left, style: style ?? bold)),
          pw.SizedBox(width: 8),
          pw.Text(right, style: muted),
        ]);

  final italic = pw.TextStyle(fontSize: 10, fontStyle: pw.FontStyle.italic);
  String join(Iterable<String> parts) => parts.where((x) => x.isNotEmpty).join(' · ');

  final experiences = _maps(cv['experiences']).where((e) => _s(e['title']).isNotEmpty).toList();
  final educations = _maps(cv['educations']).where((e) => _s(e['degree']).isNotEmpty).toList();
  final projects = _maps(cv['projects']).where((e) => _s(e['name']).isNotEmpty).toList();

  final main = <pw.Widget>[
    if (_s(cv['summary']).isNotEmpty) ...section('Summary', [pw.Text(_s(cv['summary']), style: body)]),
    if (experiences.isNotEmpty)
      ...section('Experience', [
        for (final e in experiences) ...[
          if (classic) ...[
            head(_s(e['company']).isEmpty ? _s(e['title']) : _s(e['company']), _s(e['period'])),
            if (_s(e['company']).isNotEmpty) head(_s(e['title']), _s(e['location']), style: italic),
          ] else
            head(_s(e['title']), join([_s(e['company']), _s(e['location']), _s(e['period'])])),
          for (final b in _strings(e['bullets'])) pw.Bullet(text: b, style: body, bulletSize: 3),
          pw.SizedBox(height: 5),
        ],
      ]),
    if (educations.isNotEmpty)
      ...section('Education', [
        for (final e in educations) ...[
          if (classic) ...[
            head(_s(e['school']).isEmpty ? _s(e['degree']) : _s(e['school']), _s(e['period'])),
            if (_s(e['school']).isNotEmpty)
              head(_s(e['degree']), _s(e['gpa']).isEmpty ? '' : 'GPA ${_s(e['gpa'])}', style: italic),
          ] else
            head(_s(e['degree']),
                join([_s(e['school']), _s(e['period']), if (_s(e['gpa']).isNotEmpty) 'GPA ${_s(e['gpa'])}'])),
          pw.SizedBox(height: 3),
        ],
      ]),
    if (projects.isNotEmpty)
      ...section('Projects', [
        for (final e in projects) ...[
          head(_s(e['name']), join(_strings(e['tech']))),
          if (_s(e['description']).isNotEmpty) pw.Text(_s(e['description']), style: body),
          pw.SizedBox(height: 4),
        ],
      ]),
  ];

  final header = <pw.Widget>[
    if (accent) pw.Container(height: 6, color: _plum, margin: const pw.EdgeInsets.only(bottom: 10)),
    pw.Text(fullName.isEmpty ? _s(cv['name']) : fullName,
        style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold, color: heading)),
    if (_s(p['jobTitle']).isNotEmpty) pw.Text(_s(p['jobTitle']), style: const pw.TextStyle(fontSize: 12)),
    if (!sidebar && contact.isNotEmpty) pw.Text(contact.join('  |  '), style: muted),
  ];

  final document = pw.Document(title: _s(cv['name']), theme: theme);
  document.addPage(pw.MultiPage(
    pageFormat: format,
    margin: const pw.EdgeInsets.all(36),
    build: (_) => [
      ...header,
      if (sidebar)
        pw.Partitions(children: [
          pw.Partition(
            width: 150,
            child: pw.Padding(
              padding: const pw.EdgeInsets.only(right: 14),
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                if (contact.isNotEmpty) ...section('Contact', [for (final c in contact) pw.Text(c, style: body)]),
                if (skills.isNotEmpty) ...section('Skills', [for (final x in skills) pw.Text(x, style: body)]),
                if (languages.isNotEmpty) ...section('Languages', [for (final x in languages) pw.Text(x, style: body)]),
              ]),
            ),
          ),
          pw.Partition(
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: main),
          ),
        ])
      else ...[
        ...main,
        if (skills.isNotEmpty) ...section('Skills', [pw.Text(skills.join(', '), style: body)]),
        if (languages.isNotEmpty) ...section('Languages', [pw.Text(languages.join(' · '), style: body)]),
      ],
    ],
  ));
  return document.save();
}
