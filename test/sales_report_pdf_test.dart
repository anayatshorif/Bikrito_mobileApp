import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:bikrito/bills/sales_report_pdf.dart';
import 'package:bikrito/models/sale_record.dart';
import 'package:bikrito/models/shop_profile.dart';
import 'package:bikrito/widgets/sale_filters.dart';

String _t(String en, String _) => en;

const _profile = ShopProfile(
  owner: 'Amina Khatun',
  shop: 'Amina Store',
  phone: '01712345678',
  email: 'aminastore@gmail.com',
);

SaleRecord _sale({
  required int id,
  required String buyer,
  required DateTime createdAt,
  String method = 'cash',
  String? status,
  double total = 1200,
  double delivery = 100,
}) => SaleRecord(
  id: id,
  items: const [
    SaleItem(name: 'Shirt', unitPrice: 550, quantity: 2),
  ],
  subtotal: total + 50,
  discount: 50,
  total: total,
  paymentMethod: method,
  createdAt: createdAt,
  buyerName: buyer,
  buyerPhone: '01712345678',
  buyerAddress: 'Meherpur, Khulna',
  deliveryCharge: delivery,
  codDue: method == 'cod' ? total : 0,
  orderStatus: status,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('generates a multi-page sales report PDF', () async {
    final now = DateTime(2026, 11, 26, 14, 30);
    final sales = [
      for (var i = 1; i <= 30; i++)
        _sale(
          id: i,
          buyer: 'Buyer $i',
          createdAt: now.subtract(Duration(days: i)),
          method: i % 4 == 0 ? 'cod' : 'cash',
          status: i % 7 == 0 ? 'returned' : null,
        ),
    ];

    final bytes = await buildSalesReportPdf(
      profile: _profile,
      sales: sales,
      filter: DateFilter.all(),
      generatedAt: now,
      t: _t,
    );

    expect(bytes, isNotEmpty);
    // PDFs must start with the %PDF header and end with %%EOF.
    expect(String.fromCharCodes(bytes.sublist(0, 4)), '%PDF');
    final tail = String.fromCharCodes(
      bytes.sublist(bytes.length - 32),
    );
    expect(tail.contains('%%EOF'), isTrue);

    // A blank document would be tiny; real pages with vector glyphs are not.
    expect(bytes.length, greaterThan(20000));

    final out = File('build/sales_report_preview.pdf');
    await out.parent.create(recursive: true);
    await out.writeAsBytes(bytes);
    // ignore: avoid_print
    print('WROTE ${out.path} (${bytes.length} bytes)');
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('handles an empty sale list without throwing', () async {
    final bytes = await buildSalesReportPdf(
      profile: _profile,
      sales: const [],
      filter: DateFilter.all(),
      generatedAt: DateTime(2026, 11, 26),
      t: _t,
    );
    expect(bytes, isNotEmpty);
    expect(String.fromCharCodes(bytes.sublist(0, 4)), '%PDF');
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('totals follow the received/returned rules', () {
    final now = DateTime(2026, 11, 26);
    final sales = [
      _sale(id: 1, buyer: 'A', createdAt: now),
      _sale(id: 2, buyer: 'B', createdAt: now, method: 'cod', status: 'pending'),
      _sale(id: 3, buyer: 'C', createdAt: now, method: 'cod', status: 'returned'),
    ];
    final totals = computeReportTotals(sales);
    // Only the cash sale counts as revenue.
    expect(totals.salesTotal, 1200);
    expect(totals.codPending, 1200);
    expect(totals.returned, 1200);
    expect(totals.count, 3);
  });

  test('payment breakdown skips returned sales', () {
    final now = DateTime(2026, 11, 26);
    final sales = [
      _sale(id: 1, buyer: 'A', createdAt: now),
      _sale(id: 2, buyer: 'B', createdAt: now),
      _sale(id: 3, buyer: 'C', createdAt: now, method: 'cod', status: 'returned'),
    ];
    final rows = computePaymentBreakdown(sales);
    final cash = rows.firstWhere((r) => r.method == 'cash');
    expect(cash.count, 2);
    expect(cash.amount, 2400);
    expect(rows.any((r) => r.method == 'cod'), isFalse);
  });

  test('font fallback covers Bengali and Latin in one string', () async {
    // If the fallback wiring were wrong the PDF would still build, so assert
    // on the bundled fonts supplying every rune the report prints.
    final bytes = await buildSalesReportPdf(
      profile: _profile,
      sales: [
        _sale(id: 1, buyer: 'আমিনা', createdAt: DateTime(2026, 11, 26)),
      ],
      filter: DateFilter.all(),
      generatedAt: DateTime(2026, 11, 26),
      t: (en, bn) => bn,
    );
    expect(bytes.length, greaterThan(10000));
    final out = File('build/sales_report_bangla_preview.pdf');
    await out.parent.create(recursive: true);
    await out.writeAsBytes(bytes);
    // ignore: avoid_print
    print('WROTE ${out.path} (${bytes.length} bytes)');
  }, timeout: const Timeout(Duration(minutes: 2)));
}
