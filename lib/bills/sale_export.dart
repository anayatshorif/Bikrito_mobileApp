import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/sale_record.dart';
import '../models/shop_profile.dart';
import '../widgets/sale_filters.dart';

/// What a downloaded export contains.
enum ExportKind { sales, orders }

/// Escapes a value for CSV: doubles embedded quotes, and quotes anything that
/// contains a comma, quote, or newline so a comma in a name cannot shift fields.
String csvCell(Object? value) {
  final text = (value ?? '').toString();
  if (!text.contains(RegExp(r'[",\n\r]'))) return text;
  return '"${text.replaceAll('"', '""')}"';
}

String _csvRow(List<Object?> cells) => cells.map(csvCell).join(',');

String _dateTime(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-'
    '${value.month.toString().padLeft(2, '0')}-'
    '${value.day.toString().padLeft(2, '0')} '
    '${value.hour.toString().padLeft(2, '0')}:'
    '${value.minute.toString().padLeft(2, '0')}';

String _date(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-'
    '${value.month.toString().padLeft(2, '0')}-'
    '${value.day.toString().padLeft(2, '0')}';

String _statusLabel(String state) => switch (state) {
  'received' => 'Received',
  'returned' => 'Returned',
  _ => 'Pending',
};

String buildSalesCsv({
  required List<SaleRecord> sales,
  required String Function(String, String) t,
}) {
  final rows = <String>[
    _csvRow([
      t('Sale ID', 'বিক্রি নং'),
      t('Date', 'তারিখ'),
      t('Buyer', 'ক্রেতা'),
      t('Phone', 'ফোন'),
      t('Address', 'ঠিকানা'),
      t('Payment method', 'পেমেন্ট পদ্ধতি'),
      t('Status', 'স্ট্যাটাস'),
      t('Subtotal', 'উপমোট'),
      t('Discount', 'ছাড়'),
      t('Delivery charge', 'ডেলিভারি চার্জ'),
      t('Total', 'মোট'),
      t('Advance paid', 'আগাম পেইড'),
      t('COD due', 'COD বাকি'),
      t('Items', 'পণ্য'),
    ]),
  ];
  for (final sale in sales) {
    rows.add(
      _csvRow([
        sale.id ?? '',
        _dateTime(sale.createdAt),
        sale.buyerName,
        sale.buyerPhone,
        sale.buyerAddress,
        sale.paymentMethod,
        _statusLabel(sale.orderState),
        sale.subtotal.toStringAsFixed(2),
        sale.discount.toStringAsFixed(2),
        sale.deliveryCharge.toStringAsFixed(2),
        sale.total.toStringAsFixed(2),
        sale.advancePaid.toStringAsFixed(2),
        sale.codDue.toStringAsFixed(2),
        sale.items.map((item) => '${item.name} x${item.quantity}').join('; '),
      ]),
    );
  }
  return rows.join('\n');
}

String buildOrdersCsv({
  required List<SaleRecord> orders,
  required String Function(String, String) t,
}) {
  final rows = <String>[
    _csvRow([
      t('Order ID', 'অর্ডার নং'),
      t('Date', 'তারিখ'),
      t('Status', 'স্ট্যাটাস'),
      t('Buyer', 'ক্রেতা'),
      t('Phone', 'ফোন'),
      t('Address', 'ঠিকানা'),
      t('Items', 'পণ্য'),
      t('Subtotal', 'উপমোট'),
      t('Delivery charge', 'ডেলিভারি চার্জ'),
      t('Discount', 'ছাড়'),
      t('Total', 'মোট'),
      t('Advance paid', 'আগাম পেইড'),
      t('COD due', 'COD বাকি'),
    ]),
  ];
  for (final order in orders) {
    rows.add(
      _csvRow([
        order.id ?? '',
        _dateTime(order.createdAt),
        _statusLabel(order.orderState),
        order.buyerName,
        order.buyerPhone,
        order.buyerAddress,
        order.items.map((item) => '${item.name} x${item.quantity}').join('; '),
        order.subtotal.toStringAsFixed(2),
        order.deliveryCharge.toStringAsFixed(2),
        order.discount.toStringAsFixed(2),
        order.total.toStringAsFixed(2),
        order.advancePaid.toStringAsFixed(2),
        order.codDue.toStringAsFixed(2),
      ]),
    );
  }
  return rows.join('\n');
}

/// Builds a filename like `bikrito-sales-2026-11-01-to-2026-11-30.csv`, so a
/// downloaded file says what it holds without opening it.
String exportFileName({
  required ExportKind kind,
  required DateFilter filter,
  required DateTime generatedAt,
}) {
  final prefix = kind == ExportKind.sales ? 'sales' : 'orders';
  final range = filter.range;
  final span = range == null
      ? 'all-time'
      : '${_date(range.start)}-to-${_date(range.end)}';
  return 'bikrito-$prefix-$span-${_date(generatedAt)}.csv';
}

/// A small header block so a spreadsheet still identifies the shop after the
/// column headers scroll away.
String buildCsv({
  required ExportKind kind,
  required List<SaleRecord> records,
  required ShopProfile profile,
  required DateFilter filter,
  required DateTime generatedAt,
  required String Function(String, String) t,
}) {
  final body = kind == ExportKind.sales
      ? buildSalesCsv(sales: records, t: t)
      : buildOrdersCsv(orders: records, t: t);

  final header = <String>[
    _csvRow([profile.shop.trim().isEmpty ? 'Bikrito' : profile.shop.trim()]),
    if (profile.owner.trim().isNotEmpty) _csvRow([profile.owner.trim()]),
    if (profile.phone.trim().isNotEmpty) _csvRow([profile.phone.trim()]),
    _csvRow([t('Exported', 'এক্সপোর্ট'), _dateTime(generatedAt)]),
    _csvRow([t('Date range', 'তারিখ পরিসর'), filter.label(t)]),
    _csvRow([t('Records', 'রেকর্ড'), records.length]),
    '',
  ];
  return '${header.join('\n')}\n$body\n';
}

/// Writes [content] to a temp file and opens the platform share sheet, which is
/// where a user picks "Save to Files" or a spreadsheet app.
Future<void> shareCsv({
  required String filename,
  required String content,
  required String title,
}) async {
  final dir = await getTemporaryDirectory();
  final file = File(p.join(dir.path, filename));
  await file.writeAsString(content);
  await Share.shareXFiles([XFile(file.path)], subject: title);
}

/// Writes PDF [bytes] to a temp file and opens the platform share sheet.
Future<void> sharePdf({
  required String filename,
  required List<int> bytes,
  required String title,
}) async {
  final dir = await getTemporaryDirectory();
  final file = File(p.join(dir.path, filename));
  await file.writeAsBytes(bytes, flush: true);
  await Share.shareXFiles(
    [XFile(file.path, mimeType: 'application/pdf')],
    subject: title,
  );
}

/// Shows only the range picker, for callers that build their own export.
Future<DateFilter?> showExportRangeSheet({
  required BuildContext context,
  required String Function(String, String) t,
}) => showModalBottomSheet<DateFilter>(
  context: context,
  showDragHandle: true,
  builder: (_) => _ExportRangeSheet(t: t),
);

/// `2026-11-30` — safe in filenames and sorts correctly.
String pdfDateStamp(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-'
    '${value.month.toString().padLeft(2, '0')}-'
    '${value.day.toString().padLeft(2, '0')}';

/// Asks for a date range, then shares a CSV of the matching records.
///
/// Returns the filter that was used, or null if the user cancelled. The snack
/// bar confirms the download so the user knows the file left the app.
Future<DateFilter?> exportRecords({
  required BuildContext context,
  required ExportKind kind,
  required List<SaleRecord> records,
  required ShopProfile profile,
  required String Function(String, String) t,
}) async {
  final filter = await showModalBottomSheet<DateFilter>(
    context: context,
    showDragHandle: true,
    builder: (_) => _ExportRangeSheet(t: t),
  );
  if (filter == null || !context.mounted) return null;

  final matching = records
      .where((record) => filter.contains(record.createdAt))
      .toList();
  if (matching.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          t(
            'No records found for that date range.',
            'এই তারিখ পরিসরে কোনো রেকর্ড নেই।',
          ),
        ),
      ),
    );
    return filter;
  }

  final generatedAt = DateTime.now();
  final filename = exportFileName(
    kind: kind,
    filter: filter,
    generatedAt: generatedAt,
  );
  final content = buildCsv(
    kind: kind,
    records: matching,
    profile: profile,
    filter: filter,
    generatedAt: generatedAt,
    t: t,
  );

  try {
    await shareCsv(
      filename: filename,
      content: content,
      title: kind == ExportKind.sales
          ? t('Bikrito sales', 'বিক্রিতো বিক্রি')
          : t('Bikrito orders', 'বিক্রিতো অর্ডার'),
    );
    if (!context.mounted) return filter;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          t(
            '${matching.length} record(s) exported as $filename',
            '${matching.length}টি রেকর্ড $filename নামে এক্সপোর্ট হয়েছে',
          ),
        ),
      ),
    );
  } catch (error, stackTrace) {
    debugPrint('Exporting Bikrito records failed: $error\n$stackTrace');
    if (!context.mounted) return filter;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '${t('Could not export data', 'ডেটা এক্সপোর্ট হয়নি')}: $error',
        ),
      ),
    );
  }
  return filter;
}

class _ExportRangeSheet extends StatelessWidget {
  const _ExportRangeSheet({required this.t});

  final String Function(String, String) t;

  Future<void> _pickCustom(BuildContext context) async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 1, 12, 31),
      helpText: t(
        'Choose a date range to download',
        'ডাউনলোডের তারিখ পরিসর বাছুন',
      ),
    );
    if (picked == null || !context.mounted) return;
    Navigator.pop(context, DateFilter.custom(picked));
  }

  @override
  Widget build(BuildContext context) {
    final options = <(String, DateFilter)>[
      (t('Today', 'আজ'), DateFilter.today()),
      (t('This month', 'এই মাস'), DateFilter.thisMonth()),
      (t('Last 7 days', 'গত ৭ দিন'), DateFilter.last7Days()),
      (t('All time', 'সব সময়'), DateFilter.all()),
    ];
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              t('Download data', 'ডেটা ডাউনলোড'),
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: Color(0xFF252525),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              t(
                'Exports a CSV you can open in Excel or Google Sheets.',
                'CSV ফাইল তৈরি হবে, যা Excel বা Google Sheets-এ খোলা যাবে।',
              ),
              style: const TextStyle(fontSize: 12, color: Color(0xFF858585)),
            ),
            const SizedBox(height: 12),
            ...options.map(
              (option) => ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  option.$1,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                onTap: () => Navigator.pop(context, option.$2),
              ),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                t('Custom date range…', 'কাস্টম তারিখ পরিসর…'),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              onTap: () => _pickCustom(context),
            ),
          ],
        ),
      ),
    );
  }
}
