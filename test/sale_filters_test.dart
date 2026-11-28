import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bikrito/models/sale_record.dart';
import 'package:bikrito/models/shop_profile.dart';
import 'package:bikrito/screens/orders_screen.dart';
import 'package:bikrito/screens/sales_screen.dart';
import 'package:bikrito/widgets/sale_filters.dart';

SaleRecord _sale({
  int id = 1,
  String buyerName = '',
  String buyerPhone = '',
  String itemName = 'Shirt',
  String paymentMethod = 'cash',
  required DateTime createdAt,
}) => SaleRecord(
  id: id,
  items: [SaleItem(name: itemName, unitPrice: 500, quantity: 1)],
  subtotal: 500,
  discount: 0,
  total: 500,
  paymentMethod: paymentMethod,
  createdAt: createdAt,
  buyerName: buyerName,
  buyerPhone: buyerPhone,
  codDue: paymentMethod == 'cod' ? 500 : 0,
);

void main() {
  final today = DateTime.now();
  final eightDaysAgo = today.subtract(const Duration(days: 8));

  group('search matching', () {
    test('matches buyer name and item name case-insensitively', () {
      final sale = _sale(buyerName: 'Amina Rahman', createdAt: today);
      expect(saleMatchesQuery(sale, 'amina'), isTrue);
      expect(saleMatchesQuery(sale, 'SHIRT'), isTrue);
      expect(saleMatchesQuery(sale, 'nobody'), isFalse);
      expect(saleMatchesQuery(sale, '   '), isTrue);
    });

    test('matches the sale id and phone number', () {
      final sale = _sale(id: 42, buyerPhone: '8801712345678', createdAt: today);
      expect(saleMatchesQuery(sale, '42'), isTrue);
      expect(saleMatchesQuery(sale, '017123'), isTrue);
    });
  });

  group('date filter', () {
    test('the default filter keeps every sale', () {
      final filter = DateFilter.all();
      expect(filter.isActive, isFalse);
      expect(filter.contains(eightDaysAgo), isTrue);
      expect(filter.contains(today), isTrue);
    });

    test('today excludes older sales', () {
      final filter = DateFilter.today();
      expect(filter.contains(today), isTrue);
      expect(filter.contains(eightDaysAgo), isFalse);
    });

    test('last 7 days keeps a sale from 6 days ago but not 8', () {
      final filter = DateFilter.last7Days();
      final sixDaysAgo = today.subtract(const Duration(days: 6));
      expect(filter.contains(sixDaysAgo), isTrue);
      expect(filter.contains(eightDaysAgo), isFalse);
    });

    test('a custom range includes its final day to the end of the day', () {
      final day = DateTime(2026, 11, 26);
      final filter = DateFilter.custom(DateTimeRange(start: day, end: day));
      expect(filter.contains(DateTime(2026, 11, 26, 23, 59)), isTrue);
      expect(filter.contains(DateTime(2026, 11, 27, 0, 1)), isFalse);
    });
  });

  group('combined filtering', () {
    test('applies the query and the date range together', () {
      final sales = [
        _sale(id: 1, buyerName: 'Amina', createdAt: today),
        _sale(id: 2, buyerName: 'Amina', createdAt: eightDaysAgo),
        _sale(id: 3, buyerName: 'Karim', createdAt: today),
      ];
      final result = applySaleFilters(
        sales,
        query: 'amina',
        filter: DateFilter.today(),
      );
      expect(result.map((sale) => sale.id), [1]);
    });
  });

  testWidgets('orders page narrows the list as you search', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: OrdersScreen(
          orders: [
            SaleRecord(
              id: 1,
              items: const [],
              subtotal: 500,
              discount: 0,
              total: 500,
              paymentMethod: 'cod',
              createdAt: today,
              buyerName: 'Amina',
              buyerPhone: '01712345678',
              buyerAddress: 'Meherpur',
              codDue: 500,
            ),
            SaleRecord(
              id: 2,
              items: const [],
              subtotal: 500,
              discount: 0,
              total: 500,
              paymentMethod: 'cod',
              createdAt: today,
              buyerName: 'Karim',
              buyerPhone: '01799999999',
              buyerAddress: 'Dhaka',
              codDue: 500,
            ),
          ],
          profile: const ShopProfile(owner: 'Amina', shop: 'Store', phone: ''),
          bangla: false,
          t: (en, _) => en,
          onNavigate: (_) {},
          onNewOrder: () async => null,
          onUpdateOrder: (order) async => order,
          onEditOrder: (order) async => order,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Pending (2)'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('sale-search-field')),
      'karim',
    );
    await tester.pumpAndSettle();

    // The tab count is the reliable signal: only Karim's order survives.
    expect(find.text('Pending (1)'), findsOneWidget);
    expect(find.text('Order #1'), findsNothing);
    await tester.ensureVisible(find.text('Order #2'));
    expect(find.text('Order #2'), findsOneWidget);
  });

  testWidgets('the date filter chip applies a preset and can be reset', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SalesReportsScreen(
          sales: [
            _sale(id: 1, buyerName: 'Amina', createdAt: today),
            _sale(id: 2, buyerName: 'Karim', createdAt: eightDaysAgo),
          ],
          profile: const ShopProfile(owner: 'Amina', shop: 'Store', phone: ''),
          bangla: false,
          t: (en, _) => en,
          onNavigate: (_) {},
          onNewSale: () {},
          onEditSale: (sale) async => sale,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('sale-filter-chip')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();

    expect(find.text('Sales  ·  1 of 2'), findsOneWidget);
    expect(find.text('Sale #2'), findsNothing);

    // The inline filter button shows the active preset instead of "Filter".
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('sale-filter-chip')),
        matching: find.text('Today'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('sale-filter-chip')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All time'));
    await tester.pumpAndSettle();

    expect(find.text('All sales  ·  2'), findsOneWidget);
    expect(find.text('Sale #2'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('sale-filter-chip')),
        matching: find.text('Filter'),
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'the inline filter button fits beside the search on a narrow phone',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: SalesReportsScreen(
            sales: [_sale(id: 1, buyerName: 'Amina', createdAt: today)],
            profile: const ShopProfile(
              owner: 'Amina',
              shop: 'Store',
              phone: '',
            ),
            bangla: false,
            t: (en, _) => en,
            onNavigate: (_) {},
            onNewSale: () {},
            onEditSale: (sale) async => sale,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final searchRect = tester.getRect(
        find.byKey(const ValueKey('sale-search-field')),
      );
      final filterRect = tester.getRect(
        find.byKey(const ValueKey('sale-filter-chip')),
      );

      expect(filterRect.left, greaterThan(searchRect.right));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('sales report totals follow the active search', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SalesReportsScreen(
          sales: [
            _sale(id: 1, buyerName: 'Amina', createdAt: today),
            _sale(id: 2, buyerName: 'Karim', createdAt: today),
          ],
          profile: const ShopProfile(owner: 'Amina', shop: 'Store', phone: ''),
          bangla: false,
          t: (en, _) => en,
          onNavigate: (_) {},
          onNewSale: () {},
          onEditSale: (sale) async => sale,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('All sales  ·  2'), findsOneWidget);
    expect(find.text('Sale #1'), findsOneWidget);
    expect(find.text('Sale #2'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('sale-search-field')),
      'karim',
    );
    await tester.pumpAndSettle();

    expect(find.text('Sales  ·  1 of 2'), findsOneWidget);
    expect(find.text('Sale #1'), findsNothing);
    expect(find.text('Sale #2'), findsOneWidget);
  });
}
