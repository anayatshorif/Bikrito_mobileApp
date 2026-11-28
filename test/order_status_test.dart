import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bikrito/models/sale_record.dart';
import 'package:bikrito/models/shop_profile.dart';
import 'package:bikrito/screens/orders_screen.dart';

SaleRecord _order({
  int id = 5,
  String? orderStatus,
  double total = 1000,
  double codDue = 800,
}) => SaleRecord(
  id: id,
  items: const [
    SaleItem(productId: 1, name: 'Shirt', unitPrice: 500, quantity: 2),
  ],
  subtotal: 1000,
  discount: 0,
  total: total,
  paymentMethod: 'cod',
  createdAt: DateTime(2026, 11, 26),
  buyerName: 'Amina',
  buyerPhone: '01712345678',
  codDue: codDue,
  orderStatus: orderStatus,
);

Future<void> _pumpOrders(
  WidgetTester tester, {
  required List<SaleRecord> orders,
  required Future<SaleRecord> Function(SaleRecord) onUpdateOrder,
}) => tester.pumpWidget(
  MaterialApp(
    home: OrdersScreen(
      orders: orders,
      profile: const ShopProfile(owner: 'Amina', shop: 'Store', phone: ''),
      bangla: false,
      t: (en, _) => en,
      onNavigate: (_) {},
      onNewOrder: () async => null,
      onUpdateOrder: onUpdateOrder,
    ),
  ),
);

void main() {
  group('order status accounting', () {
    test('pending COD earns nothing and reports its due as outstanding', () {
      final order = _order(orderStatus: 'pending');
      expect(order.earnedRevenue, 0);
      expect(order.outstandingDue, 800);
      expect(order.isPendingOrder, isTrue);
    });

    test('received COD counts toward revenue and owes nothing', () {
      final order = _order(orderStatus: 'received');
      expect(order.earnedRevenue, 1000);
      expect(order.outstandingDue, 0);
    });

    test('returned COD earns nothing and owes nothing', () {
      final order = _order(orderStatus: 'returned');
      expect(order.earnedRevenue, 0);
      expect(order.outstandingDue, 0);
      expect(order.isReturnedOrder, isTrue);
    });

    test('a COD sale without an explicit status defaults to pending', () {
      expect(_order().orderState, 'pending');
    });
  });

  testWidgets('pending order moves to the received tab and updates revenue', (
    tester,
  ) async {
    final order = _order(orderStatus: 'pending');
    SaleRecord? saved;

    await _pumpOrders(
      tester,
      orders: [order],
      onUpdateOrder: (updated) async {
        saved = updated;
        return updated;
      },
    );

    expect(find.text('Pending (1)'), findsOneWidget);
    expect(find.text('Received (0)'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Received'));
    await tester.pumpAndSettle();

    expect(saved?.orderState, 'received');
    expect(find.text('Pending (0)'), findsOneWidget);
    expect(find.text('Received (1)'), findsOneWidget);
  });

  testWidgets('returning an order files it under the returned tab', (
    tester,
  ) async {
    final order = _order(orderStatus: 'pending');
    SaleRecord? saved;

    await _pumpOrders(
      tester,
      orders: [order],
      onUpdateOrder: (updated) async {
        saved = updated;
        return updated;
      },
    );

    await tester.tap(find.widgetWithText(OutlinedButton, 'Return'));
    await tester.pumpAndSettle();

    expect(saved?.orderState, 'returned');
    expect(find.text('Returned (1)'), findsOneWidget);
    expect(find.text('Pending (0)'), findsOneWidget);
  });

  testWidgets('received and returned orders show no action buttons', (
    tester,
  ) async {
    await _pumpOrders(
      tester,
      orders: [_order(id: 1, orderStatus: 'received')],
      onUpdateOrder: (updated) async => updated,
    );

    expect(find.widgetWithText(FilledButton, 'Received'), findsNothing);
    expect(find.widgetWithText(OutlinedButton, 'Return'), findsNothing);
  });
}
