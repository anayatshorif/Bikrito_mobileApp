import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bikrito/models/sale_record.dart';
import 'package:bikrito/models/shop_profile.dart';
import 'package:bikrito/models/shop_product.dart';
import 'package:bikrito/screens/order_screen.dart';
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
  buyerAddress: 'Meherpur',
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
      onEditOrder: (order) async => order,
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

    final receiveButton = find.widgetWithText(FilledButton, 'Received');
    await tester.ensureVisible(receiveButton);
    await tester.pumpAndSettle();
    await tester.tap(receiveButton);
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

    final returnButton = find.widgetWithText(OutlinedButton, 'Return');
    await tester.ensureVisible(returnButton);
    await tester.pumpAndSettle();
    await tester.tap(returnButton);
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

  testWidgets('editing an order keeps its id and can change the status', (
    tester,
  ) async {
    final order = _order(orderStatus: 'pending');
    SaleRecord? edited;

    await tester.pumpWidget(
      MaterialApp(
        home: OrderScreen(
          products: const [ShopProduct(id: 1, name: 'Shirt', price: 500)],
          profile: const ShopProfile(owner: 'Amina', shop: 'Store', phone: ''),
          bangla: false,
          t: (en, _) => en,
          onSave: (sale) async => sale,
          onUpdate: (sale) async {
            edited = sale;
            return sale;
          },
          onFindCustomer: (_) async => null,
          onNavigate: (_) {},
          initialOrder: order,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Edit order'), findsOneWidget);

    await tester.drag(find.byType(ListView).first, const Offset(0, -1200));
    await tester.pumpAndSettle();

    final statusCard = find.text('Order status');
    await tester.ensureVisible(statusCard);
    await tester.pumpAndSettle();
    expect(statusCard, findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Received'));
    await tester.pump();

    await tester.drag(find.byType(ListView).first, const Offset(0, -600));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Save changes'));
    await tester.pumpAndSettle();

    expect(edited, isNotNull);
    expect(edited!.id, order.id);
    expect(edited!.createdAt, order.createdAt);
    expect(edited!.orderState, 'received');
    expect(edited!.buyerName, 'Amina');
    expect(edited!.buyerAddress, 'Meherpur');
    expect(edited!.items.single.quantity, 2);
    expect(edited!.deliveryCharge, order.deliveryCharge);
  });
}
