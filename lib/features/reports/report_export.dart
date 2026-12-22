// FACULTY EXPLANATION:
// "I turn the selected report into a file or a short summary that Android can share."
import 'dart:convert';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'report.dart';

// Convert a signed paise value into decimal text with two fractional digits.
String amountText(int paise) =>
    "${paise < 0 ? '-' : ''}${paise.abs() ~/ 100}.${(paise.abs() % 100).toString().padLeft(2, '0')}";

// Escape quotes and guard spreadsheet cells that could be interpreted as formulas.
String _csvCell(String s) {
  // Quoting alone does not stop spreadsheet formula interpretation.
  final unsafe = RegExp(r'^[\s\uFEFF]*[=+@-]|^[\t\r\n]').hasMatch(s);
  return '"${(unsafe ? "'$s" : s).replaceAll('"', '""')}"';
}

// Build a CSV with column headings and encode its rows as bytes.
Uint8List csvReport(FinanceReport report) {
  final csv = StringBuffer(
      '\uFEFFReport,Subject,Period,Section,Item,Date,Category,Payment source or method,Member,Amount INR\r\n');
  for (final line in report.lines) {
    final cells = [
      report.title,
      report.subject,
      report.period,
      line.section,
      line.label,
      line.date,
      line.category,
      line.payment,
      line.member
    ];
    csv.writeln(
        '${cells.map(_csvCell).join(',')},${amountText(line.amount)}\r');
  }
  return Uint8List.fromList(utf8.encode(csv.toString()));
}

// Load the bundled font and turn report sections into PDF bytes.
Future<Uint8List> pdfReport(FinanceReport report) async {
  final font =
      pw.Font.ttf(await rootBundle.load('assets/fonts/DejaVuSans.ttf'));
  final doc = pw.Document(title: report.title, author: 'SPENDLY');
  final forest = PdfColor.fromHex('#10251D'),
      green = PdfColor.fromHex('#187A54');
  // Each section is a spanning table, with a repeated header across pages.
  final sections = report.lines.map((l) => l.section).toSet();
  doc.addPage(pw.MultiPage(
      maxPages: 100000,
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(38),
      theme: pw.ThemeData.withFont(base: font, bold: font),
      header: (c) => pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 10),
          child: pw.Text('SPENDLY',
              style: pw.TextStyle(color: green, fontSize: 12))),
      footer: (c) => pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text('${c.pageNumber} / ${c.pagesCount}',
              style: const pw.TextStyle(fontSize: 9))),
      build: (_) => [
            pw.Text(report.title,
                style: pw.TextStyle(fontSize: 23, color: forest)),
            pw.Text('${report.subject}  |  ${report.period}'),
            for (final section in sections) ...[
              pw.SizedBox(height: 12),
              pw.TableHelper.fromTextArray(
                  headers: [
                    section,
                    'INR'
                  ],
                  data: [
                    for (final l in report.section(section))
                      [
                        [l.label, l.context]
                            .where((s) => s.isNotEmpty)
                            .join('\n'),
                        amountText(l.amount)
                      ]
                  ],
                  columnWidths: {
                    0: const pw.FlexColumnWidth(4),
                    1: const pw.FlexColumnWidth(1.5)
                  },
                  cellAlignments: {
                    1: pw.Alignment.centerRight
                  },
                  headerAlignments: {
                    0: pw.Alignment.centerLeft,
                    1: pw.Alignment.centerRight
                  },
                  cellStyle: const pw.TextStyle(fontSize: 10),
                  headerStyle:
                      const pw.TextStyle(color: PdfColors.white, fontSize: 11),
                  headerDecoration: pw.BoxDecoration(color: forest),
                  oddRowDecoration:
                      pw.BoxDecoration(color: PdfColor.fromHex('#F6F8F5')),
                  border: null)
            ]
          ]));
  return doc.save();
}

const _channel = MethodChannel('spendly/reports');
// Generate PDF or CSV bytes for a web download or the Android share sheet.
Future<void> exportReport(FinanceReport report, String format) async {
  final pdf = format == 'pdf';
  final bytes = pdf ? await pdfReport(report) : csvReport(report);
  final name = '${report.filename}.$format',
      mime = pdf ? 'application/pdf' : 'text/csv';
  if (kIsWeb) {
    await XFile.fromData(bytes, mimeType: mime, name: name).saveTo(name);
  } else {
    await _channel.invokeMethod<void>(
        'shareFile', {'name': name, 'mime': mime, 'bytes': bytes});
  }
}

// Prepare a short text summary for sharing through the native channel.
Future<void> shareSummary(FinanceReport report) async {
  final text = [
    report.subject,
    report.period,
    for (final line in report.section('Trip overview'))
      '${line.label}: INR ${amountText(line.amount)}'
  ].join('\n');
  if (kIsWeb) {
    await Clipboard.setData(ClipboardData(text: text));
  } else {
    await _channel.invokeMethod<void>('shareText', text);
  }
}
