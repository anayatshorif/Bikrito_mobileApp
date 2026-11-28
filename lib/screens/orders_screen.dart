import 'package:flutter/material.dart';

import '../bills/invoice_actions.dart';
import '../bills/sale_export.dart';
import '../models/sale_record.dart';
import '../models/shop_profile.dart';
import '../orders/courier_details.dart';
import '../widgets/bikrito_bottom_navigation.dart';
import '../widgets/sale_filters.dart';
import '../bills/whatsapp_bill.dart' show paymentLabel;

const _ordersRed = Color(0xFFD83B3B);
const _ordersInk = Color(0xFF252525);
const _ordersMuted = Color(0xFF858585);
const _ordersGreen = Color(0xFF22865A);

class OrdersScreen extends StatefulWidget {
  const OrdersScreen({
    super.key,
    required this.orders,
    required this.profile,
    required this.bangla,
    required this.t,
    required this.onNavigate,
    required this.onNewOrder,
    required this.onUpdateOrder,
    required this.onEditOrder,
  });

  final List<SaleRecord> orders;
  final ShopProfile profile;
  final bool bangla;
  final String Function(String, String) t;
  final ValueChanged<int> onNavigate;
  final Future<SaleRecord?> Function() onNewOrder;
  final Future<SaleRecord> Function(SaleRecord) onUpdateOrder;

  /// Opens the order editor and returns the saved order, if any.
  final Future<SaleRecord?> Function(SaleRecord) onEditOrder;

  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  late List<SaleRecord> _orders;
  final Set<int> _updatingIds = {};
  final _searchController = TextEditingController();
  String _searchQuery = '';
  DateFilter _dateFilter = const DateFilter();

  @override
  void initState() {
    super.initState();
    _orders = List<SaleRecord>.from(widget.orders);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String t(String en, String bn) => widget.t(en, bn);

  /// Orders matching the current search text and date filter, before the
  /// per-tab status split.
  List<SaleRecord> get _filteredOrders =>
      applySaleFilters(_orders, query: _searchQuery, filter: _dateFilter);

  List<SaleRecord> _withState(String state) =>
      _filteredOrders.where((order) => order.orderState == state).toList();

  Future<void> _downloadOrders() async {
    // Export every order regardless of the on-screen search, so a stray
    // search term cannot silently narrow a download.
    await exportRecords(
      context: context,
      kind: ExportKind.orders,
      records: _orders,
      profile: widget.profile,
      t: t,
    );
  }

  Future<void> _createOrder() async {
    final order = await widget.onNewOrder();
    if (!mounted || order == null) return;
    setState(() => _orders = [order, ..._orders]);
  }

  Future<void> _editOrder(SaleRecord order) async {
    final updated = await widget.onEditOrder(order);
    if (!mounted || updated == null) return;
    setState(() {
      final index = _orders.indexWhere((item) => item.id == updated.id);
      if (index >= 0) _orders[index] = updated;
    });
  }

  Future<void> _setOrderState(SaleRecord order, String status) async {
    final id = order.id;
    if (id == null || _updatingIds.contains(id)) return;
    setState(() => _updatingIds.add(id));
    try {
      final updated = await widget.onUpdateOrder(order.withOrderStatus(status));
      if (!mounted) return;
      setState(() {
        final index = _orders.indexWhere((item) => item.id == updated.id);
        if (index >= 0) _orders[index] = updated;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            status == 'received'
                ? t('Order marked as received.', 'অর্ডার গৃহীত হয়েছে।')
                : t('Order marked as returned.', 'অর্ডার ফেরত হয়েছে।'),
          ),
        ),
      );
    } catch (error, stackTrace) {
      debugPrint('Updating Bikrito order failed: $error\n$stackTrace');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${t('Could not update order', 'অর্ডার হালনাগাদ হয়নি')}: $error',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _updatingIds.remove(id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final pending = _withState('pending');
    final received = _withState('received');
    final returned = _withState('returned');
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            t('Orders', 'অর্ডার'),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          actions: [
            IconButton(
              onPressed: _downloadOrders,
              tooltip: t('Download orders', 'অর্ডার ডাউনলোড'),
              icon: const Icon(Icons.download_rounded),
            ),
            const SizedBox(width: 8),
          ],
          bottom: TabBar(
            labelColor: _ordersRed,
            unselectedLabelColor: _ordersMuted,
            indicatorColor: _ordersRed,
            labelStyle: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
            ),
            tabs: [
              Tab(text: '${t('Pending', 'অপেক্ষমাণ')} (${pending.length})'),
              Tab(text: '${t('Received', 'গৃহীত')} (${received.length})'),
              Tab(text: '${t('Returned', 'ফেরত')} (${returned.length})'),
            ],
          ),
        ),
        bottomNavigationBar: BikritoBottomBar(
          selectedIndex: 2,
          t: t,
          onNavigate: widget.onNavigate,
          showSaleButton: false,
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: SaleSearchFilterBar(
                controller: _searchController,
                filter: _dateFilter,
                t: t,
                hintText: t(
                  'Search orders by buyer, phone, or item',
                  'ক্রেতা, ফোন বা পণ্য দিয়ে অর্ডার খুঁজুন',
                ),
                onQueryChanged: (value) => setState(() => _searchQuery = value),
                onFilterChanged: (value) => setState(() => _dateFilter = value),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
              child: SizedBox(
                width: double.infinity,
                height: 50,
                child: FilledButton.icon(
                  onPressed: _createOrder,
                  icon: const Icon(Icons.add_shopping_cart_rounded),
                  label: Text(t('E-Commerce order', 'ই-কমার্স অর্ডার')),
                  style: FilledButton.styleFrom(backgroundColor: _ordersRed),
                ),
              ),
            ),
            Expanded(
              child: TabBarView(
                children: [
                  _ordersTab(
                    orders: pending,
                    emptyLabel: _searchQuery.trim().isEmpty
                        ? t('No pending orders', 'কোনো অপেক্ষমাণ অর্ডার নেই')
                        : t('No matching orders', 'কোনো অর্ডার পাওয়া যায়নি'),
                    showActions: true,
                  ),
                  _ordersTab(
                    orders: received,
                    emptyLabel: _searchQuery.trim().isEmpty
                        ? t('No received orders', 'কোনো গৃহীত অর্ডার নেই')
                        : t('No matching orders', 'কোনো অর্ডার পাওয়া যায়নি'),
                  ),
                  _ordersTab(
                    orders: returned,
                    emptyLabel: _searchQuery.trim().isEmpty
                        ? t('No returned orders', 'কোনো ফেরত অর্ডার নেই')
                        : t('No matching orders', 'কোনো অর্ডার পাওয়া যায়নি'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _ordersTab({
    required List<SaleRecord> orders,
    required String emptyLabel,
    bool showActions = false,
  }) {
    if (orders.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.local_shipping_outlined,
                size: 48,
                color: _ordersRed,
              ),
              const SizedBox(height: 14),
              Text(
                emptyLabel,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: _ordersInk,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        _summaryCard(orders),
        const SizedBox(height: 20),
        ...orders.map(
          (order) => _orderCard(context, order, showActions: showActions),
        ),
      ],
    );
  }

  Widget _summaryCard(List<SaleRecord> orders) => Container(
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(
      color: const Color(0xFFFFEEEE),
      borderRadius: BorderRadius.circular(17),
      border: Border.all(color: const Color(0xFFF3D5D5)),
    ),
    child: Row(
      children: [
        const Icon(Icons.local_shipping_outlined, color: _ordersRed, size: 21),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                t('Total COD amount', 'মোট COD পরিমাণ'),
                style: const TextStyle(fontSize: 11, color: _ordersMuted),
              ),
              const SizedBox(height: 4),
              Text(
                '৳${_money(orders.fold<double>(0, (sum, o) => sum + o.codDue))}',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: _ordersInk,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _orderCard(
    BuildContext context,
    SaleRecord order, {
    bool showActions = false,
  }) {
    final busy = order.id != null && _updatingIds.contains(order.id);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: const Color(0xFFECEAE7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => _showOrderDetails(context, order),
            borderRadius: BorderRadius.circular(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFEEEE),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.shopping_bag_outlined,
                        color: _ordersRed,
                        size: 21,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${t('Order', 'অর্ডার')} #${order.id ?? ''}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              color: _ordersInk,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${_orderDate(order.createdAt)}  ·  ${order.items.length} ${t('items', 'টি পণ্য')}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: _ordersMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _StatusBadge(state: order.orderState, t: t),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text(
                      '৳${_money(order.codDue)}',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: _ordersRed,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      order.orderState == 'pending'
                          ? t('to collect', 'আদায়যোগ্য')
                          : order.orderState == 'received'
                          ? t('collected', 'আদায় হয়েছে')
                          : t('not collected', 'আদায় হয়নি'),
                      style: const TextStyle(fontSize: 11, color: _ordersMuted),
                    ),
                  ],
                ),
                if (order.buyerName.trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    '${t('Buyer', 'ক্রেতা')}: ${order.buyerName.trim()}',
                    style: const TextStyle(fontSize: 12, color: _ordersMuted),
                  ),
                ],
                if (order.buyerPhone.trim().isNotEmpty)
                  Text(
                    '${t('Phone', 'ফোন')}: ${order.buyerPhone.trim()}',
                    style: const TextStyle(fontSize: 12, color: _ordersMuted),
                  ),
                if (order.buyerAddress.trim().isNotEmpty)
                  Text(
                    '${t('Address', 'ঠিকানা')}: ${order.buyerAddress.trim()}',
                    style: const TextStyle(fontSize: 12, color: _ordersMuted),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (showActions)
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: busy
                        ? null
                        : () => _setOrderState(order, 'received'),
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: Text(
                      t('Received', 'গৃহীত'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: _ordersGreen,
                      minimumSize: const Size.fromHeight(44),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: busy
                        ? null
                        : () => _setOrderState(order, 'returned'),
                    icon: const Icon(Icons.undo_rounded, size: 18),
                    label: Text(
                      t('Return', 'ফেরত'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _ordersRed,
                      side: const BorderSide(color: _ordersRed),
                      minimumSize: const Size.fromHeight(44),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          if (showActions) const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: busy ? null : () => _editOrder(order),
                  icon: const Icon(Icons.edit_outlined, size: 17),
                  label: Text(
                    t('Edit', 'সম্পাদনা'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _ordersMuted,
                    side: const BorderSide(color: Color(0xFFE3E0DD)),
                    minimumSize: const Size.fromHeight(44),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => copyCourierDetails(
                    context: context,
                    name: order.buyerName,
                    phone: order.buyerPhone,
                    address: order.buyerAddress,
                    codAmount: order.codDue,
                    t: t,
                  ),
                  icon: const Icon(Icons.copy_rounded, size: 17),
                  label: Text(
                    t('Copy for Courier', 'কুরিয়ারের জন্য কপি'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _ordersMuted,
                    side: const BorderSide(color: Color(0xFFE3E0DD)),
                    minimumSize: const Size.fromHeight(44),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showOrderDetails(BuildContext context, SaleRecord order) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) =>
          _OrderDetailsBottomSheet(order: order, profile: widget.profile, t: t),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.state, required this.t});
  final String state;
  final String Function(String, String) t;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (state) {
      'received' => (t('Received', 'গৃহীত'), _ordersGreen),
      'returned' => (t('Returned', 'ফেরত'), _ordersMuted),
      _ => (t('Pending', 'অপেক্ষমাণ'), _ordersRed),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }
}

class _OrderDetailsBottomSheet extends StatelessWidget {
  const _OrderDetailsBottomSheet({
    required this.order,
    required this.profile,
    required this.t,
  });

  final SaleRecord order;
  final ShopProfile profile;
  final String Function(String, String) t;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(22, 8, 22, 24),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${t('Order', 'অর্ডার')} #${order.id ?? ''}',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: _ordersInk,
                    ),
                  ),
                ),
                _StatusBadge(state: order.orderState, t: t),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              _orderDate(order.createdAt),
              style: const TextStyle(color: _ordersMuted, fontSize: 12),
            ),
            const SizedBox(height: 16),
            ...order.items.map(
              (item) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${item.name}  ×  ${item.quantity}',
                        style: const TextStyle(color: _ordersInk),
                      ),
                    ),
                    Text(
                      '৳${_money(item.lineTotal)}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
            ),
            const Divider(height: 24),
            _TotalLine(label: t('Subtotal', 'উপমোট'), amount: order.subtotal),
            if (order.deliveryCharge > 0)
              _TotalLine(
                label: t('Delivery charge', 'ডেলিভারি চার্জ'),
                amount: order.deliveryCharge,
              ),
            if (order.discount > 0)
              _TotalLine(
                label: t('Discount', 'ছাড়'),
                amount: -order.discount,
                isDiscount: true,
              ),
            const SizedBox(height: 8),
            _TotalLine(label: t('Total', 'মোট'), amount: order.total),
            if (order.advancePaid > 0)
              _TotalLine(
                label: t('Advance paid', 'আগাম পেইড'),
                amount: -order.advancePaid,
                isDiscount: true,
              ),
            const SizedBox(height: 8),
            _TotalLine(
              label: t('COD Due', 'COD বাকি'),
              amount: order.codDue,
              isGrandTotal: true,
            ),
            const SizedBox(height: 10),
            Text(
              '${t('Payment', 'পেমেন্ট')}: ${paymentLabel(order.paymentMethod, t)}',
              style: const TextStyle(color: _ordersMuted, fontSize: 13),
            ),
            if (order.buyerName.trim().isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                '${t('Buyer', 'ক্রেতা')}: ${order.buyerName}',
                style: const TextStyle(color: _ordersMuted, fontSize: 13),
              ),
            ],
            if (order.buyerAddress.trim().isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                '${t('Address', 'ঠিকানা')}: ${order.buyerAddress}',
                style: const TextStyle(color: _ordersMuted, fontSize: 13),
              ),
            ],
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: FilledButton.icon(
                onPressed: () => showInvoicePreview(
                  context: context,
                  profile: profile,
                  sale: order,
                  t: t,
                ),
                icon: const Icon(Icons.receipt_long_rounded),
                label: Text(t('Invoice', 'ইনভয়েস')),
                style: FilledButton.styleFrom(backgroundColor: _ordersRed),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _TotalLine extends StatelessWidget {
  const _TotalLine({
    required this.label,
    required this.amount,
    this.isDiscount = false,
    this.isGrandTotal = false,
  });
  final String label;
  final double amount;
  final bool isDiscount, isGrandTotal;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: isGrandTotal ? 15 : 13,
              fontWeight: isGrandTotal ? FontWeight.w800 : FontWeight.w500,
              color: isGrandTotal ? _ordersInk : _ordersMuted,
            ),
          ),
        ),
        Text(
          '${amount < 0 ? '−' : ''}৳${_money(amount.abs())}',
          style: TextStyle(
            fontSize: isGrandTotal ? 17 : 13,
            fontWeight: FontWeight.w800,
            color: isDiscount
                ? _ordersGreen
                : (isGrandTotal ? _ordersRed : _ordersInk),
          ),
        ),
      ],
    ),
  );
}

String _money(double value) => value == value.roundToDouble()
    ? value.toStringAsFixed(0)
    : value.toStringAsFixed(2);

String _orderDate(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}  '
    '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
