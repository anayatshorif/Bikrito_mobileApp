class SaleItem {
  const SaleItem({
    this.productId,
    required this.name,
    required this.unitPrice,
    required this.quantity,
  });

  final int? productId;
  final String name;
  final double unitPrice;
  final int quantity;

  double get lineTotal => unitPrice * quantity;
}

class SaleRecord {
  const SaleRecord({
    this.id,
    required this.items,
    required this.subtotal,
    required this.discount,
    required this.total,
    required this.paymentMethod,
    required this.createdAt,
    this.buyerName = '',
    this.buyerPhone = '',
    this.buyerAddress = '',
    this.deliveryCharge = 0,
    this.advancePaid = 0,
    this.codDue = 0,
    this.orderStatus,
  });

  final int? id;
  final List<SaleItem> items;
  final double subtotal;
  final double discount;
  final double total;
  final String paymentMethod;
  final DateTime createdAt;
  final String buyerName;
  final String buyerPhone;
  final String buyerAddress;
  final double deliveryCharge;
  final double advancePaid;
  final double codDue;

  /// Delivery state for cash-on-delivery orders: `pending`, `received`, or
  /// `returned`. Null means "derive from the payment method".
  final String? orderStatus;

  /// COD orders start as pending; every other payment method is paid up front.
  String get orderState =>
      orderStatus ?? (paymentMethod == 'cod' ? 'pending' : 'received');

  bool get isPendingOrder => orderState == 'pending';
  bool get isReceivedOrder => orderState == 'received';
  bool get isReturnedOrder => orderState == 'returned';

  /// Money actually earned: pending and returned deliveries earn nothing.
  /// Pending COD already shows up in the outstanding COD balance instead.
  double get earnedRevenue => isPendingOrder || isReturnedOrder ? 0 : total;

  /// Money still owed on a pending cash-on-delivery order.
  double get outstandingDue => isPendingOrder ? codDue : 0;

  SaleRecord withId(int saleId) => SaleRecord(
    id: saleId,
    items: items,
    subtotal: subtotal,
    discount: discount,
    total: total,
    paymentMethod: paymentMethod,
    createdAt: createdAt,
    buyerName: buyerName,
    buyerPhone: buyerPhone,
    buyerAddress: buyerAddress,
    deliveryCharge: deliveryCharge,
    advancePaid: advancePaid,
    codDue: codDue,
    orderStatus: orderStatus,
  );

  SaleRecord withOrderStatus(String status) => SaleRecord(
    id: id,
    items: items,
    subtotal: subtotal,
    discount: discount,
    total: total,
    paymentMethod: paymentMethod,
    createdAt: createdAt,
    buyerName: buyerName,
    buyerPhone: buyerPhone,
    buyerAddress: buyerAddress,
    deliveryCharge: deliveryCharge,
    advancePaid: advancePaid,
    codDue: codDue,
    orderStatus: status,
  );
}
