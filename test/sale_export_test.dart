import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bikrito/bills/sale_export.dart';
import 'package:bikrito/models/sale_record.dart';
import 'package:bikrito/models/shop_profile.dart';
import 'package:bikrito/screens/orders_screen.dart';
import 'package:bikrito/screens/sales_screen.dart';
import 'package:bikrito/widgets/sale_filters.dart';

String _t(String en, String _) => en;

SaleRecord _sale({
  int id = 1,
  String buyerName = 'Amina',
  String buyerAddress = 'Meherpur',
  String paymentMethod = 'cash',
  String? orderStatus,
  double total = 500,
  double deliveryCharge = 0,
  DateTime? createdAt,
}) => SaleRecord(
  id: id,
  items: const [SaleItem(name: 'Shirt', unitPrice: 250, quantity: 2)],
  subtotal: 500,
  discount: 0,
  total: total,
  paymentMethod: paymentMethod,
  createdAt: createdAt ?? DateTime(2026, 11, 26, 14, 30),
  buyerName: buyerName,
  buyerPhone: '01712345678',
  buyerAddress: buyerAddress,
  deliveryCharge: deliveryCharge,
  codDue: paymentMethod == 'cod' ? total : 0,
  orderStatus: orderStatus,
);

const _profile = ShopProfile(owner: 'Amina', shop: 'Amina Store', phone: '');

final _novemberRange = DateFilter.custom(
  DateTimeRange(start: DateTime(2026, 11), end: DateTime(2026, 11, 30)),
);

void main() {
  group('csv escaping', () {
    test('leaves plain values untouched', () {
      expect(csvCell('Shirt'), 'Shirt');
      expect(csvCell(500), '500');
      expect(csvCell(null), '');
    });

    test('quotes values containing a comma', () {
      expect(csvCell('Meherpur, Khulna'), '"Meherpur, Khulna"');
    });

    test('doubles embedded quotes', () {
      expect(csvCell('Rahim "Rafi" Ahmed'), '"Rahim ""Rafi"" Ahmed"');
    });

    test('quotes values containing a newline', () {
      expect(csvCell('Line 1\nLine 2'), '"Line 1\nLine 2"');
    });
  });

  group('sales csv', () {
    test('writes a header row and one row per sale', () {
      final csv = buildSalesCsv(sales: [_sale(), _sale(id: 2)], t: _t);
      final lines = csv.split('\n');
      expect(lines.length, 3);
      expect(lines.first, contains('Sale ID'));
      expect(lines[1], startsWith('1,2026-11-26 14:30,'));
    });

    test('keeps a comma inside a buyer address from shifting columns', () {
      final csv = buildSalesCsv(
        sales: [_sale(buyerAddress: 'Meherpur, Khulna')],
        t: _t,
      );
      expect(csv, contains('"Meherpur, Khulna"'));
    });

    test('includes the order status so returned sales are identifiable', () {
      final csv = buildSalesCsv(
        sales: [_sale(orderStatus: 'returned', paymentMethod: 'cod')],
        t: _t,
      );
      expect(csv, contains('Returned'));
    });

    test('lists items with their quantities', () {
      final csv = buildSalesCsv(sales: [_sale()], t: _t);
      expect(csv, contains('Shirt x2'));
    });
  });

  group('orders csv', () {
    test('writes order-specific headers', () {
      final csv = buildOrdersCsv(
        orders: [_sale(paymentMethod: 'cod')],
        t: _t,
      );
      expect(csv.split('\n').first, contains('Order ID'));
      expect(csv, contains('Pending'));
    });
  });

  group('export file', () {
    test('includes shop details, range, and record count', () {
      final csv = buildCsv(
        kind: ExportKind.sales,
        records: [_sale()],
        profile: _profile,
        filter: _novemberRange,
        generatedAt: DateTime(2026, 11, 30, 9, 5),
        t: _t,
      );
      expect(csv, contains('Amina Store'));
      expect(csv, contains('2026-11-30 09:05'));
      expect(csv, contains('01/11/2026'));
    });

    test('names the file after the kind and date span', () {
      final name = exportFileName(
        kind: ExportKind.orders,
        filter: _novemberRange,
        generatedAt: DateTime(2026, 11, 30),
      );
      expect(name, 'bikrito-orders-2026-11-01-to-2026-11-30-2026-11-30.csv');
    });

    test('uses an all-time marker when no range is set', () {
      final name = exportFileName(
        kind: ExportKind.sales,
        filter: DateFilter.all(),
        generatedAt: DateTime(2026, 11, 30),
      );
      expect(name, 'bikrito-sales-all-time-2026-11-30.csv');
    });
  });

  testWidgets('the sales report download button opens the range sheet', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SalesReportsScreen(
          sales: [_sale()],
          profile: _profile,
          bangla: false,
          t: _t,
          onNavigate: (_) {},
          onNewSale: () {},
          onEditSale: (sale) async => sale,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byTooltip('Download sales'), findsOneWidget);

    await tester.tap(find.byTooltip('Download sales'));
    await tester.pumpAndSettle();

    expect(find.text('Download data'), findsOneWidget);
    expect(find.text('This month'), findsOneWidget);
    expect(find.text('Custom date range…'), findsOneWidget);
  });

  testWidgets('the orders page download button opens the range sheet', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: OrdersScreen(
          orders: [_sale(paymentMethod: 'cod')],
          profile: _profile,
          bangla: false,
          t: _t,
          onNavigate: (_) {},
          onNewOrder: () async => null,
          onUpdateOrder: (order) async => order,
          onEditOrder: (order) async => order,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byTooltip('Download orders'), findsOneWidget);

    await tester.tap(find.byTooltip('Download orders'));
    await tester.pumpAndSettle();

    expect(find.text('Download data'), findsOneWidget);
  });
}
