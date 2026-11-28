import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf_text_shaper/pdf_text_shaper.dart';

import '../models/sale_record.dart';
import '../models/shop_profile.dart';
import '../widgets/sale_filters.dart';

const _red = PdfColor.fromInt(0xFFD83B3B);
const _ink = PdfColor.fromInt(0xFF252525);
const _muted = PdfColor.fromInt(0xFF858585);
const _line = PdfColor.fromInt(0xFFECEAE7);
const _green = PdfColor.fromInt(0xFF22865A);
const _canvas = PdfColor.fromInt(0xFFFAF9F7);
const _redSoft = PdfColor.fromInt(0xFFFFEEEE);
const _redLine = PdfColor.fromInt(0xFFF3D5D5);

/// Totals used by the report. Pending COD is not revenue until received, and
/// returned sales earn nothing, matching the app's on-screen figures.
class ReportTotals {
  const ReportTotals({
    required this.salesTotal,
    required this.remaining,
    required this.codPending,
    required this.returned,
    required this.subtotal,
    required this.discount,
    required this.delivery,
    required this.count,
  });

  final double salesTotal;
  final double remaining;
  final double codPending;
  final double returned;
  final double subtotal;
  final double discount;
  final double delivery;
  final int count;
}

/// Payment-method breakdown for the closing summary page.
class PaymentBreakdown {
  const PaymentBreakdown({
    required this.method,
    required this.count,
    required this.amount,
  });

  final String method;
  final int count;
  final double amount;
}

ReportTotals computeReportTotals(List<SaleRecord> sales) {
  double earned = 0, remaining = 0, codPending = 0, returned = 0;
  double subtotal = 0, discount = 0, delivery = 0;
  for (final sale in sales) {
    earned += sale.earnedRevenue;
    if (sale.paymentMethod == 'remaining') {
      remaining += (sale.total - sale.advancePaid).clamp(0, double.infinity);
    }
    if (sale.isPendingOrder) codPending += sale.codDue;
    if (sale.isReturnedOrder) returned += sale.total;
    subtotal += sale.subtotal;
    discount += sale.discount;
    delivery += sale.deliveryCharge;
  }
  return ReportTotals(
    salesTotal: earned,
    remaining: remaining,
    codPending: codPending,
    returned: returned,
    subtotal: subtotal,
    discount: discount,
    delivery: delivery,
    count: sales.length,
  );
}

List<PaymentBreakdown> computePaymentBreakdown(List<SaleRecord> sales) {
  const order = ['cash', 'bkash', 'nagad', 'bank', 'remaining', 'cod'];
  final counts = <String, int>{};
  final amounts = <String, double>{};
  for (final sale in sales) {
    if (sale.isReturnedOrder) continue;
    counts.update(sale.paymentMethod, (v) => v + 1, ifAbsent: () => 1);
    amounts.update(
      sale.paymentMethod,
      (v) => v + sale.earnedRevenue,
      ifAbsent: () => sale.earnedRevenue,
    );
  }
  return [
    for (final method in order)
      if (counts.containsKey(method))
        PaymentBreakdown(
          method: method,
          count: counts[method]!,
          amount: amounts[method]!,
        ),
  ];
}

/// Adds thousands separators so a report reads like a shop ledger, not a raw
/// number: 24000 becomes 24,000.
String _money(double value) {
  final negative = value < 0;
  final fixed = value.abs() == value.abs().roundToDouble()
      ? value.abs().toStringAsFixed(0)
      : value.abs().toStringAsFixed(2);
  final parts = fixed.split('.');
  final digits = parts.first;
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  final grouped = parts.length > 1
      ? '$buffer.${parts[1]}'
      : buffer.toString();
  return negative ? '-$grouped' : grouped;
}

String _taka(double value) => '৳${_money(value)}';

String _shortDate(DateTime d) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${d.day.toString().padLeft(2, '0')} ${months[d.month - 1]} ${d.year}';
}

String _time(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

String _statusLabel(SaleRecord sale) => switch (sale.orderState) {
  'returned' => 'Returned',
  'pending' => 'Pending',
  _ => 'Received',
};

String _methodLabel(String method) => switch (method) {
  'bkash' => 'bKash',
  'nagad' => 'Nagad',
  'bank' => 'Bank',
  'remaining' => 'Remaining',
  'cod' => 'COD',
  _ => 'Cash',
};

/// Loads the bundled fonts.
///
/// Noto Sans Bengali has no Latin glyphs at all — no ASCII digits, letters, or
/// punctuation — so Latin text is primary and Bengali is the fallback. Every
/// style must carry both, or half the report renders blank.
class ReportFonts {
  ReportFonts._(this.latin, this.latinBold, this.bengali, this.bengaliBold);

  final ShapedFont latin;
  final ShapedFont latinBold;
  final ShapedFont bengali;
  final ShapedFont bengaliBold;

  static Future<ReportFonts> load() async {
    Future<ShapedFont> loadAsset(String path, String name) async {
      final data = await rootBundle.load(path);
      return ShapedFont.fromBytes(Uint8List.sublistView(data), name: name);
    }

    return ReportFonts._(
      await loadAsset('assets/fonts/NotoSans-Regular.ttf', 'NotoSans'),
      await loadAsset('assets/fonts/NotoSans-Bold.ttf', 'NotoSansBold'),
      await loadAsset(
        'assets/fonts/NotoSansBengali-Regular.ttf',
        'NotoSansBengali',
      ),
      await loadAsset(
        'assets/fonts/NotoSansBengali-Bold.ttf',
        'NotoSansBengaliBold',
      ),
    );
  }

  void dispose() {
    latin.dispose();
    latinBold.dispose();
    bengali.dispose();
    bengaliBold.dispose();
  }
}

class _PdfType {
  const _PdfType(this.fonts);

  final ReportFonts fonts;

  /// Latin is primary so ASCII digits and punctuation always resolve; Bengali
  /// is the fallback for Bangla runs within the same string.
  ShapedTextStyle _style(
    ShapedFont primary,
    ShapedFont bengaliFallback,
    double size,
    PdfColor color, {
    double? lineHeight,
  }) => ShapedTextStyle(
    font: primary,
    fallbackFonts: [bengaliFallback],
    fontSize: size,
    color: color,
    lineHeight: lineHeight,
    preserveUnicodeText: false,
  );

  ShapedTextStyle get body => _style(fonts.latin, fonts.bengali, 9, _ink);

  ShapedTextStyle get small => _style(fonts.latin, fonts.bengali, 7.5, _muted);

  ShapedTextStyle get label => _style(
    fonts.latin,
    fonts.bengali,
    6.5,
    _muted,
    lineHeight: 1.2,
  );

  ShapedTextStyle get bold =>
      _style(fonts.latinBold, fonts.bengaliBold, 9, _ink);

  ShapedTextStyle get title => _style(
    fonts.latinBold,
    fonts.bengaliBold,
    18,
    PdfColors.white,
    lineHeight: 1.15,
  );

  ShapedTextStyle get kicker => _style(
    fonts.latinBold,
    fonts.bengaliBold,
    6.5,
    const PdfColor.fromInt(0xFFFFD9D9),
  );

  ShapedTextStyle get onRed => _style(
    fonts.latin,
    fonts.bengali,
    7.5,
    const PdfColor.fromInt(0xFFFFE4E4),
    lineHeight: 1.4,
  );

  ShapedTextStyle get amount =>
      _style(fonts.latinBold, fonts.bengaliBold, 9, _ink);

  ShapedTextStyle get grand =>
      _style(fonts.latinBold, fonts.bengaliBold, 15, _red);

  ShapedTextStyle cardValue() =>
      _style(fonts.latinBold, fonts.bengaliBold, 12, _ink);
}

/// Builds the A4 sales report PDF: first page with summary cards and the sale
/// table, continued pages for long lists, then a payment breakdown page.
Future<Uint8List> buildSalesReportPdf({
  required ShopProfile profile,
  required List<SaleRecord> sales,
  required DateFilter filter,
  required DateTime generatedAt,
  required String Function(String, String) t,
}) async {
  final fonts = await ReportFonts.load();
  try {
    return await _build(
      profile: profile,
      sales: sales,
      filter: filter,
      generatedAt: generatedAt,
      t: t,
      fonts: fonts,
    );
  } finally {
    fonts.dispose();
  }
}

Future<Uint8List> _build({
  required ShopProfile profile,
  required List<SaleRecord> sales,
  required DateFilter filter,
  required DateTime generatedAt,
  required String Function(String, String) t,
  required ReportFonts fonts,
}) async {
  // `MultiPage` decides on its own how many physical pages a table needs, so
  // "Page X of Y" cannot be known up front. Compose once to learn the real
  // count, then compose again with the correct total. Only the footer text
  // changes, so the page count is stable between passes.
  final probe = _compose(
    profile: profile,
    sales: sales,
    filter: filter,
    generatedAt: generatedAt,
    t: t,
    fonts: fonts,
    totalPages: null,
  );
  final probeBytes = await probe.save();
  final pageCount = probe.document.pdfPageList.pages.length;
  if (pageCount <= 1) return probeBytes;

  final finalDoc = _compose(
    profile: profile,
    sales: sales,
    filter: filter,
    generatedAt: generatedAt,
    t: t,
    fonts: fonts,
    totalPages: pageCount,
  );
  return finalDoc.save();
}

pw.Document _compose({
  required ShopProfile profile,
  required List<SaleRecord> sales,
  required DateFilter filter,
  required DateTime generatedAt,
  required String Function(String, String) t,
  required ReportFonts fonts,
  required int? totalPages,
}) {
  final doc = pw.Document(
    title: t('Sales report', 'বিক্রির রিপোর্ট'),
    author: profile.shop,
  );
  final ty = _PdfType(fonts);
  final totals = computeReportTotals(sales);
  final breakdown = computePaymentBreakdown(sales);
  final reportNo =
      '#SR-${generatedAt.millisecondsSinceEpoch.toString().substring(7)}';

  final rangeLabel = filter.range == null
      ? t('All time', 'সব সময়')
      : '${_shortDate(filter.range!.start)} – ${_shortDate(filter.range!.end)}';

  // Split rows across pages so a very long report breaks predictably instead
  // of relying on table pagination alone.
  const perPage = 14;
  final chunks = <List<SaleRecord>>[];
  for (var i = 0; i < sales.length; i += perPage) {
    chunks.add(sales.sublist(i, (i + perPage).clamp(0, sales.length)));
  }
  if (chunks.isEmpty) chunks.add(const []);

  for (var index = 0; index < chunks.length; index++) {
    final isFirst = index == 0;
    final chunk = chunks[index];
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(14, 0, 14, 0),
        header: (context) => _headerBand(
          ty: ty,
          profile: profile,
          reportNo: reportNo,
          subtitle: isFirst
              ? null
              : '$rangeLabel · ${t('continued', 'চলমান')}',
        ),
        footer: (context) => _footer(
          ty: ty,
          t: t,
          pageNumber: context.pageNumber,
          totalPages: totalPages,
        ),
        build: (context) => [
          if (isFirst) ...[
            _metaStrip(
              ty: ty,
              t: t,
              rangeLabel: rangeLabel,
              generatedAt: generatedAt,
              count: sales.length,
            ),
            pw.SizedBox(height: 16),
            _summaryCards(ty: ty, t: t, totals: totals),
            pw.SizedBox(height: 16),
          ] else
            pw.SizedBox(height: 14),
          if (chunk.isEmpty)
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 30),
              child: pw.Center(
                child: ShapedText(
                  t(
                    'No sales recorded for this date range.',
                    'এই তারিখ পরিসরে কোনো বিক্রি নেই।',
                  ),
                  style: ty.body.copyWith(color: _muted, fontSize: 10),
                ),
              ),
            )
          else
            _salesTable(
              ty: ty,
              t: t,
              sales: chunk,
              startIndex: index * perPage,
            ),
          if (index == chunks.length - 1)
            _netTotals(ty: ty, t: t, totals: totals),
        ],
      ),
    );
  }

  if (sales.isNotEmpty) {
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(14, 0, 14, 0),
        header: (context) => _headerBand(
          ty: ty,
          profile: profile,
          reportNo: reportNo,
          subtitle: '$rangeLabel · ${t('summary', 'সারসংক্ষেপ')}',
        ),
        footer: (context) => _footer(
          ty: ty,
          t: t,
          pageNumber: context.pageNumber,
          totalPages: totalPages,
        ),
        build: (context) => [
          pw.SizedBox(height: 16),
          _summaryCards(ty: ty, t: t, totals: totals),
          pw.SizedBox(height: 18),
          _breakdownTable(ty: ty, t: t, rows: breakdown, totals: totals),
        ],
      ),
    );
  }

  return doc;
}

pw.Widget _headerBand({
  required _PdfType ty,
  required ShopProfile profile,
  required String reportNo,
  String? subtitle,
}) => pw.Container(
  padding: const pw.EdgeInsets.fromLTRB(14, 14, 14, 11),
  color: _red,
  child: pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Container(
        width: 30,
        height: 30,
        decoration: pw.BoxDecoration(
          color: PdfColors.white,
          borderRadius: pw.BorderRadius.circular(7),
        ),
        alignment: pw.Alignment.center,
        child: pw.Text(
          'B',
          style: pw.TextStyle(
            fontSize: 16,
            fontWeight: pw.FontWeight.bold,
            color: _red,
          ),
        ),
      ),
      pw.SizedBox(width: 10),
      pw.Expanded(
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            ShapedText(
              profile.shop.trim().isEmpty ? 'Bikrito' : profile.shop.trim(),
              style: ty.title,
            ),
            pw.SizedBox(height: 3),
            ShapedText(
              subtitle ??
                  [
                    profile.owner,
                    profile.phone,
                    profile.email,
                  ].where((p) => p.trim().isNotEmpty).join(' · '),
              style: ty.onRed,
            ),
          ],
        ),
      ),
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.end,
        children: [
          ShapedText('SALES REPORT', style: ty.kicker),
          pw.SizedBox(height: 4),
          ShapedText(
            reportNo,
            style: ty.bold.copyWith(color: PdfColors.white, fontSize: 10),
          ),
        ],
      ),
    ],
  ),
);

pw.Widget _metaStrip({
  required _PdfType ty,
  required String Function(String, String) t,
  required String rangeLabel,
  required DateTime generatedAt,
  required int count,
}) => pw.Container(
  decoration: const pw.BoxDecoration(
    color: _canvas,
    border: pw.Border(bottom: pw.BorderSide(color: _line, width: 1)),
  ),
  child: pw.Row(
    children: [
      _metaCell(ty, t('Date range', 'তারিখ পরিসর'), rangeLabel),
      _metaCell(
        ty,
        t('Generated', 'তৈরি'),
        '${_shortDate(generatedAt)}, ${_time(generatedAt)}',
      ),
      _metaCell(ty, t('Records', 'রেকর্ড'), '$count ${t('sales', 'বিক্রি')}'),
    ],
  ),
);

pw.Widget _metaCell(_PdfType ty, String label, String value) => pw.Expanded(
  child: pw.Container(
    padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 8),
    decoration: const pw.BoxDecoration(
      border: pw.Border(right: pw.BorderSide(color: _line, width: 0.7)),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        ShapedText(label.toUpperCase(), style: ty.label),
        pw.SizedBox(height: 2),
        ShapedText(value, style: ty.bold),
      ],
    ),
  ),
);

pw.Widget _summaryCards({
  required _PdfType ty,
  required String Function(String, String) t,
  required ReportTotals totals,
}) => pw.Row(
  children: [
    _summaryCard(ty, t('Sales total', 'মোট বিক্রি'), _taka(totals.salesTotal)),
    pw.SizedBox(width: 6),
    _summaryCard(
      ty,
      t('Remaining', 'বাকি'),
      _taka(totals.remaining),
      accent: true,
    ),
    pw.SizedBox(width: 6),
    _summaryCard(
      ty,
      t('COD pending', 'COD অপেক্ষমাণ'),
      _taka(totals.codPending),
    ),
    pw.SizedBox(width: 6),
    _summaryCard(ty, t('Returned', 'ফেরত'), _taka(totals.returned)),
  ],
);

pw.Widget _summaryCard(
  _PdfType ty,
  String label,
  String value, {
  bool accent = false,
}) => pw.Expanded(
  child: pw.Container(
    padding: const pw.EdgeInsets.fromLTRB(8, 7, 8, 8),
    decoration: pw.BoxDecoration(
      color: accent ? _redSoft : PdfColors.white,
      border: pw.Border.all(color: accent ? _redLine : _line, width: 0.8),
      borderRadius: pw.BorderRadius.circular(6),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        ShapedText(label.toUpperCase(), style: ty.label),
        pw.SizedBox(height: 3),
        ShapedText(
          value,
          style: ty.cardValue().copyWith(color: accent ? _red : _ink),
        ),
      ],
    ),
  ),
);

pw.Widget _salesTable({
  required _PdfType ty,
  required String Function(String, String) t,
  required List<SaleRecord> sales,
  required int startIndex,
}) => pw.Table(
  columnWidths: const {
    0: pw.FixedColumnWidth(38),
    1: pw.FixedColumnWidth(52),
    2: pw.FlexColumnWidth(2.4),
    3: pw.FlexColumnWidth(1.7),
    4: pw.FixedColumnWidth(42),
    5: pw.FixedColumnWidth(52),
    6: pw.FixedColumnWidth(52),
  },
  children: [
    pw.TableRow(
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: _ink, width: 1.2)),
      ),
      children: [
        _th(ty, t('Sale', 'বিক্রি')),
        _th(ty, t('Date', 'তারিখ')),
        _th(ty, t('Buyer', 'ক্রেতা')),
        _th(ty, t('Items', 'পণ্য')),
        _th(ty, t('Method', 'পদ্ধতি')),
        _th(ty, t('Status', 'স্ট্যাটাস')),
        _th(ty, t('Amount', 'পরিমাণ'), alignRight: true),
      ],
    ),
    for (var i = 0; i < sales.length; i++)
      _saleRow(ty, sales[i], startIndex + i + 1),
  ],
);

pw.TableRow _saleRow(_PdfType ty, SaleRecord sale, int sequence) {
  final items = sale.items
      .map((item) => '${item.name} × ${item.quantity}')
      .join('\n');
  final buyer = sale.buyerName.trim().isEmpty ? '—' : sale.buyerName.trim();
  final contact = [
    sale.buyerPhone.trim(),
    sale.buyerAddress.trim(),
  ].where((p) => p.isNotEmpty).join(' · ');
  final status = _statusLabel(sale);
  final statusColor = switch (sale.orderState) {
    'returned' => _muted,
    'pending' => _red,
    _ => _green,
  };
  final statusBg = switch (sale.orderState) {
    'returned' => const PdfColor.fromInt(0xFFF0F0F0),
    'pending' => _redSoft,
    _ => const PdfColor.fromInt(0xFFE6F3EC),
  };

  return pw.TableRow(
    decoration: pw.BoxDecoration(
      color: sequence.isEven ? _canvas : PdfColors.white,
      border: const pw.Border(bottom: pw.BorderSide(color: _line, width: 0.6)),
    ),
    children: [
      _cell(ty, '#${sale.id ?? sequence}'),
      _cell(ty, '${_shortDate(sale.createdAt)}\n${_time(sale.createdAt)}'),
      _cell(ty, buyer, sub: contact.isEmpty ? null : contact),
      _cell(ty, items),
      _cell(ty, _methodLabel(sale.paymentMethod)),
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
        child: pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          decoration: pw.BoxDecoration(
            color: statusBg,
            borderRadius: pw.BorderRadius.circular(6),
          ),
          child: ShapedText(
            status,
            style: ty.small.copyWith(color: statusColor, fontSize: 6.5),
            maxLines: 1,
          ),
        ),
      ),
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
        child: ShapedText(
          _taka(sale.total),
          style: ty.amount.copyWith(align: ShapedTextAlign.end),
        ),
      ),
    ],
  );
}

pw.Widget _th(_PdfType ty, String text, {bool alignRight = false}) =>
    pw.Padding(
      padding: const pw.EdgeInsets.fromLTRB(4, 0, 4, 4),
      child: ShapedText(
        text.toUpperCase(),
        style: ty.label.copyWith(
          font: ty.fonts.latinBold,
          fallbackFonts: [ty.fonts.bengaliBold],
          color: _ink,
          align: alignRight ? ShapedTextAlign.end : ShapedTextAlign.start,
        ),
      ),
    );

pw.Widget _cell(_PdfType ty, String text, {String? sub}) => pw.Padding(
  padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
  child: pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      ShapedText(text, style: ty.body),
      if (sub != null) ...[
        pw.SizedBox(height: 1),
        ShapedText(sub, style: ty.small),
      ],
    ],
  ),
);

pw.Widget _netTotals({
  required _PdfType ty,
  required String Function(String, String) t,
  required ReportTotals totals,
}) => pw.Container(
  margin: const pw.EdgeInsets.only(top: 10, left: 170),
  child: pw.Column(
    children: [
      _totalRow(ty, t('Subtotal', 'উপমোট'), _taka(totals.subtotal)),
      if (totals.discount > 0)
        _totalRow(
          ty,
          t('Discount', 'ছাড়'),
          '−${_taka(totals.discount)}',
          color: _green,
        ),
      if (totals.delivery > 0)
        _totalRow(
          ty,
          t('Delivery charges', 'ডেলিভারি চার্জ'),
          _taka(totals.delivery),
        ),
      if (totals.returned > 0)
        _totalRow(
          ty,
          t('Returned', 'ফেরত'),
          '−${_taka(totals.returned)}',
          color: _green,
        ),
      pw.Container(
        margin: const pw.EdgeInsets.only(top: 4),
        padding: const pw.EdgeInsets.only(top: 6),
        decoration: const pw.BoxDecoration(
          border: pw.Border(top: pw.BorderSide(color: _ink, width: 1.4)),
        ),
        child: pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            ShapedText(
              t('NET SALES', 'নেট বিক্রি'),
              style: ty.label.copyWith(
                font: ty.fonts.latinBold,
                fallbackFonts: [ty.fonts.bengaliBold],
                color: _ink,
              ),
            ),
            ShapedText(_taka(totals.salesTotal), style: ty.grand),
          ],
        ),
      ),
    ],
  ),
);

pw.Widget _totalRow(
  _PdfType ty,
  String label,
  String value, {
  PdfColor color = _ink,
}) => pw.Padding(
  padding: const pw.EdgeInsets.symmetric(vertical: 2),
  child: pw.Row(
    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
    children: [
      ShapedText(label, style: ty.small.copyWith(color: _muted)),
      ShapedText(value, style: ty.amount.copyWith(color: color)),
    ],
  ),
);

pw.Widget _breakdownTable({
  required _PdfType ty,
  required String Function(String, String) t,
  required List<PaymentBreakdown> rows,
  required ReportTotals totals,
}) => pw.Table(
  columnWidths: const {
    0: pw.FlexColumnWidth(3),
    1: pw.FixedColumnWidth(70),
    2: pw.FixedColumnWidth(90),
  },
  children: [
    pw.TableRow(
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: _ink, width: 1.2)),
      ),
      children: [
        _th(ty, t('Breakdown', 'বিভাজন')),
        _th(ty, t('Count', 'সংখ্যা'), alignRight: true),
        _th(ty, t('Amount', 'পরিমাণ'), alignRight: true),
      ],
    ),
    for (var i = 0; i < rows.length; i++)
      pw.TableRow(
        decoration: pw.BoxDecoration(
          color: i.isEven ? _canvas : PdfColors.white,
          border: const pw.Border(
            bottom: pw.BorderSide(color: _line, width: 0.6),
          ),
        ),
        children: [
          _cell(ty, _methodLabel(rows[i].method)),
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
            child: ShapedText(
              '${rows[i].count}',
              style: ty.body.copyWith(align: ShapedTextAlign.end),
            ),
          ),
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
            child: ShapedText(
              _taka(rows[i].amount),
              style: ty.amount.copyWith(align: ShapedTextAlign.end),
            ),
          ),
        ],
      ),
    if (totals.returned > 0)
      pw.TableRow(
        decoration: const pw.BoxDecoration(
          color: PdfColors.white,
          border: pw.Border(bottom: pw.BorderSide(color: _line, width: 0.6)),
        ),
        children: [
          _cell(ty, t('Returned', 'ফেরত')),
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
            child: ShapedText(
              '—',
              style: ty.body.copyWith(align: ShapedTextAlign.end),
            ),
          ),
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
            child: ShapedText(
              '−${_taka(totals.returned)}',
              style: ty.amount.copyWith(
                color: _green,
                align: ShapedTextAlign.end,
              ),
            ),
          ),
        ],
      ),
  ],
);

pw.Widget _footer({
  required _PdfType ty,
  required String Function(String, String) t,
  required int pageNumber,
  required int? totalPages,
}) => pw.Container(
  margin: const pw.EdgeInsets.only(top: 8),
  padding: const pw.EdgeInsets.only(top: 8),
  decoration: const pw.BoxDecoration(
    border: pw.Border(top: pw.BorderSide(color: _line, width: 0.8)),
  ),
  child: pw.Row(
    children: [
      pw.Container(
        width: 16,
        height: 16,
        decoration: pw.BoxDecoration(
          color: _redSoft,
          borderRadius: pw.BorderRadius.circular(4),
        ),
        alignment: pw.Alignment.center,
        child: pw.Text(
          'B',
          style: pw.TextStyle(
            fontSize: 9,
            fontWeight: pw.FontWeight.bold,
            color: _red,
          ),
        ),
      ),
      pw.SizedBox(width: 6),
      pw.Expanded(
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            ShapedText(
              t('Report by Bikrito', 'বিক্রিতো দিয়ে রিপোর্ট'),
              style: ty.label.copyWith(
                font: ty.fonts.latinBold,
                fallbackFonts: [ty.fonts.bengaliBold],
                color: _red,
              ),
            ),
            ShapedText(
              t(
                'Free offline billing for your shop',
                'আপনার দোকানের জন্য ফ্রি অফলাইন বিলিং',
              ),
              style: ty.label,
            ),
          ],
        ),
      ),
      ShapedText(
        totalPages == null
            ? 'Page $pageNumber'
            : 'Page $pageNumber of $totalPages',
        style: ty.label.copyWith(
          font: ty.fonts.latinBold,
          fallbackFonts: [ty.fonts.bengaliBold],
        ),
      ),
    ],
  ),
);
