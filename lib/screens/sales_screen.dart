import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../bills/whatsapp_bill.dart';
import '../bills/invoice_actions.dart';
import '../bills/sale_export.dart';
import '../bills/sales_report_pdf.dart';
import '../models/sale_record.dart';
import '../models/shop_product.dart';
import '../models/shop_profile.dart';
import '../widgets/bikrito_bottom_navigation.dart';
import '../widgets/sale_filters.dart';

const _saleRed = Color(0xFFD83B3B);
const _saleInk = Color(0xFF252525);
const _saleMuted = Color(0xFF858585);

class SalesScreen extends StatefulWidget {
  const SalesScreen({
    super.key,
    required this.products,
    required this.profile,
    required this.bangla,
    required this.t,
    required this.onSave,
    required this.onUpdate,
    required this.onNavigate,
    this.initialSale,
    this.saleCounts = const {},
  });

  final List<ShopProduct> products;
  final ShopProfile profile;
  final bool bangla;
  final String Function(String, String) t;
  final Future<SaleRecord> Function(SaleRecord) onSave;
  final Future<SaleRecord> Function(SaleRecord) onUpdate;
  final ValueChanged<int> onNavigate;
  final SaleRecord? initialSale;
  final Map<int, int> saleCounts;

  @override
  State<SalesScreen> createState() => _SalesScreenState();
}

class _SalesScreenState extends State<SalesScreen> {
  final _discountController = TextEditingController();
  final _buyerNameController = TextEditingController();
  final _buyerPhoneController = TextEditingController();
  final _buyerAddressController = TextEditingController();
  final _deliveryController = TextEditingController();
  final _advanceController = TextEditingController();
  final _searchController = TextEditingController();
  String _searchQuery = '';
  final Map<int, int> _quantities = {};
  final Map<int, double> _editUnitPrices = {};
  final Map<int, String> _editProductNames = {};
  final List<SaleItem> _archivedItems = [];
  String _paymentMethod = 'cash';
  bool _saving = false;
  bool _showAllProducts = false;

  String t(String en, String bn) => widget.t(en, bn);

  List<ShopProduct> get _selectedProducts => widget.products
      .where(
        (product) => product.id != null && (_quantities[product.id] ?? 0) > 0,
      )
      .toList();

  int _quantity(ShopProduct product) =>
      product.id == null ? 0 : (_quantities[product.id] ?? 0);

  List<ShopProduct> get _sortedProducts {
    final counts = widget.saleCounts;
    return List<ShopProduct>.from(widget.products)..sort((a, b) {
      final aCount = a.id == null ? 0 : (counts[a.id] ?? 0);
      final bCount = b.id == null ? 0 : (counts[b.id] ?? 0);
      if (aCount != bCount) return bCount.compareTo(aCount);
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
  }

  List<ShopProduct> get _filteredProducts {
    final query = _searchQuery.trim().toLowerCase();
    final sorted = _sortedProducts;
    if (query.isEmpty) return sorted;
    return sorted.where((p) => p.name.toLowerCase().contains(query)).toList();
  }

  List<ShopProduct> get _visibleProducts =>
      _showAllProducts ? _filteredProducts : _filteredProducts.take(4).toList();

  double get _subtotal => _selectedProducts.fold<double>(
    _archivedItems.fold<double>(0, (sum, item) => sum + item.lineTotal),
    (sum, product) => sum + _unitPrice(product) * _quantity(product),
  );

  double get _discount => double.tryParse(_discountController.text.trim()) ?? 0;
  double get _deliveryCharge =>
      double.tryParse(_deliveryController.text.trim()) ?? 0;
  double get _advancePaid =>
      double.tryParse(_advanceController.text.trim()) ?? 0;
  double get _total => (_subtotal + _deliveryCharge - _discount)
      .clamp(0, double.infinity)
      .toDouble();
  double get _codDue =>
      (_total - _advancePaid).clamp(0, double.infinity).toDouble();
  bool get _hasSelectedItems =>
      _selectedProducts.isNotEmpty || _archivedItems.isNotEmpty;
  bool get _isEditing => widget.initialSale != null;

  @override
  void initState() {
    super.initState();
    final sale = widget.initialSale;
    if (sale == null) return;

    _discountController.text = sale.discount.toString();
    _buyerNameController.text = sale.buyerName;
    _buyerPhoneController.text = sale.buyerPhone;
    _buyerAddressController.text = sale.buyerAddress;
    _deliveryController.text = sale.deliveryCharge.toString();
    _advanceController.text = sale.advancePaid.toString();
    _paymentMethod = sale.paymentMethod;

    final productsById = {
      for (final product in widget.products)
        if (product.id != null) product.id!: product,
    };
    for (final item in sale.items) {
      final productId = item.productId;
      if (productId != null && productsById.containsKey(productId)) {
        _quantities[productId] = item.quantity;
        _editUnitPrices[productId] = item.unitPrice;
        _editProductNames[productId] = item.name;
      } else {
        _archivedItems.add(item);
      }
    }
  }

  @override
  void dispose() {
    _discountController.dispose();
    _buyerNameController.dispose();
    _buyerPhoneController.dispose();
    _buyerAddressController.dispose();
    _deliveryController.dispose();
    _advanceController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  double _unitPrice(ShopProduct product) =>
      _editUnitPrices[product.id] ?? product.price;

  String _itemName(ShopProduct product) =>
      _editProductNames[product.id] ?? product.name;

  void _changeQuantity(ShopProduct product, int amount) {
    final id = product.id;
    if (id == null) return;
    final next = (_quantities[id] ?? 0) + amount;
    setState(() {
      if (next <= 0) {
        _quantities.remove(id);
        _editUnitPrices.remove(id);
        _editProductNames.remove(id);
      } else {
        _quantities[id] = next;
      }
    });
  }

  void _changeArchivedQuantity(int index, int amount) {
    setState(() {
      final item = _archivedItems[index];
      final quantity = item.quantity + amount;
      if (quantity <= 0) {
        _archivedItems.removeAt(index);
      } else {
        _archivedItems[index] = SaleItem(
          productId: item.productId,
          name: item.name,
          unitPrice: item.unitPrice,
          quantity: quantity,
        );
      }
    });
  }

  Future<void> _saveSale() async {
    if (!_hasSelectedItems ||
        _discount > _subtotal ||
        (_paymentMethod == 'cod' && _advancePaid > _total) ||
        _saving) {
      return;
    }
    setState(() => _saving = true);
    final items = [
      ..._selectedProducts.map(
        (product) => SaleItem(
          productId: product.id,
          name: _itemName(product),
          unitPrice: _unitPrice(product),
          quantity: _quantity(product),
        ),
      ),
      ..._archivedItems,
    ];
    final sale = SaleRecord(
      id: widget.initialSale?.id,
      items: items,
      subtotal: _subtotal,
      discount: _discount,
      total: _total,
      paymentMethod: _paymentMethod,
      createdAt: widget.initialSale?.createdAt ?? DateTime.now(),
      buyerName: _buyerNameController.text.trim(),
      buyerPhone: normaliseBdPhone(_buyerPhoneController.text),
      buyerAddress: _buyerAddressController.text.trim(),
      deliveryCharge: _deliveryCharge,
      advancePaid: _advancePaid,
      codDue: _paymentMethod == 'cod' ? _codDue : 0,
      orderStatus: widget.initialSale?.orderStatus,
    );
    try {
      final savedSale = _isEditing
          ? await widget.onUpdate(sale)
          : await widget.onSave(sale);
      if (!mounted) return;
      if (_isEditing) {
        Navigator.pop(context, savedSale);
        return;
      }
      await showInvoicePreview(
        context: context,
        profile: widget.profile,
        sale: savedSale,
        t: t,
      );
      if (!mounted) return;
      Navigator.pop(context);
    } catch (error, stackTrace) {
      debugPrint('Saving Bikrito sale failed: $error\n$stackTrace');
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${_isEditing ? t('Could not update sale', 'বিক্রি হালনাগাদ হয়নি') : t('Could not save sale', 'বিক্রি সংরক্ষণ হয়নি')}: $error',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.t;
    final invalidDiscount = _discount > _subtotal;
    final invalidAdvance = _paymentMethod == 'cod' && _advancePaid > _total;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isEditing
              ? t('Edit sale', 'বিক্রি সম্পাদনা')
              : t('New sale', 'নতুন বিক্রি'),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
      ),
      bottomNavigationBar: BikritoBottomBar(
        selectedIndex: -1,
        t: t,
        onNavigate: widget.onNavigate,
        showSaleButton: false,
      ),
      body: SafeArea(
        child: widget.products.isEmpty && !_isEditing
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.inventory_2_outlined,
                        color: _saleRed,
                        size: 48,
                      ),
                      const SizedBox(height: 14),
                      Text(
                        t('Add products first', 'আগে পণ্য যোগ করুন'),
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: _saleInk,
                        ),
                      ),
                      const SizedBox(height: 7),
                      Text(
                        t(
                          'Your product list is empty.',
                          'আপনার পণ্যের তালিকা খালি।',
                        ),
                        style: const TextStyle(color: _saleMuted),
                      ),
                    ],
                  ),
                ),
              )
            : Column(
                children: [
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                      children: [
                        _buildSearchBar(),
                        const SizedBox(height: 16),
                        _card(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _SectionTitle(
                                title: _searchQuery.trim().isNotEmpty
                                    ? t('Search results', 'অনুসন্ধানের ফলাফল')
                                    : t('Most sold', 'সবচে়ে বিক্রিত'),
                                subtitle: t(
                                  'Tap + to add products.',
                                  'পণ্য যোগ করতে + চাপুন।',
                                ),
                              ),
                              const SizedBox(height: 12),
                              if (_filteredProducts.isEmpty)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 16,
                                  ),
                                  child: Text(
                                    t(
                                      'No matching products',
                                      'কোনো পণ্য পাওয়া যায়নি',
                                    ),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: _saleMuted,
                                      fontSize: 12,
                                    ),
                                  ),
                                )
                              else ...[
                                ..._visibleProducts.map(_productTile),
                                if (!_showAllProducts &&
                                    _filteredProducts.length > 4)
                                  _seeAllButton(),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        if (_hasSelectedItems) ...[
                          _card(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      t('Sale items', 'বিক্রির পণ্য'),
                                      style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                        color: _saleInk,
                                      ),
                                    ),
                                    Text(
                                      '${_selectedProducts.length + _archivedItems.length} ${t('items', 'টি পণ্য')}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: _saleMuted,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                ..._selectedProducts.map(_saleItemTile),
                                ..._archivedItems.asMap().entries.map(
                                  (entry) => _archivedSaleItemTile(
                                    entry.key,
                                    entry.value,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],
                        _card(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _SectionTitle(
                                title: t('Buyer details', 'ক্রেতার তথ্য'),
                                subtitle: t(
                                  'Optional — used on the invoice.',
                                  'ঐচ্ছিক — ইনভয়েসে ব্যবহার হবে।',
                                ),
                              ),
                              const SizedBox(height: 12),
                              TextField(
                                key: const ValueKey('sale-buyer-name'),
                                controller: _buyerNameController,
                                textCapitalization: TextCapitalization.words,
                                decoration: InputDecoration(
                                  hintText: t('Buyer name', 'ক্রেতার নাম'),
                                  prefixIcon: const Icon(
                                    Icons.person_outline_rounded,
                                  ),
                                  filled: true,
                                  fillColor: const Color(0xFFFAF9F7),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(13),
                                    borderSide: const BorderSide(
                                      color: Color(0xFFECEAE7),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                              TextField(
                                key: const ValueKey('sale-buyer-phone'),
                                controller: _buyerPhoneController,
                                keyboardType: TextInputType.phone,
                                decoration: InputDecoration(
                                  hintText: t(
                                    'Buyer WhatsApp number (optional)',
                                    'ক্রেতার হোয়াটসঅ্যাপ নম্বর (ঐচ্ছিক)',
                                  ),
                                  prefixIcon: const Icon(Icons.chat_outlined),
                                  filled: true,
                                  fillColor: const Color(0xFFFAF9F7),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(13),
                                    borderSide: const BorderSide(
                                      color: Color(0xFFECEAE7),
                                    ),
                                  ),
                                ),
                              ),
                              if (_isEditing &&
                                  widget.initialSale?.paymentMethod ==
                                      'cod') ...[
                                const SizedBox(height: 10),
                                TextField(
                                  key: const ValueKey('sale-buyer-address'),
                                  controller: _buyerAddressController,
                                  textCapitalization:
                                      TextCapitalization.sentences,
                                  maxLines: 2,
                                  decoration: InputDecoration(
                                    hintText: t(
                                      'Buyer address',
                                      'ক্রেতার ঠিকানা',
                                    ),
                                    prefixIcon: const Icon(
                                      Icons.location_on_outlined,
                                    ),
                                    filled: true,
                                    fillColor: const Color(0xFFFAF9F7),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(13),
                                      borderSide: const BorderSide(
                                        color: Color(0xFFECEAE7),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                TextField(
                                  key: const ValueKey('sale-advance-paid'),
                                  controller: _advanceController,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                  inputFormatters: [
                                    FilteringTextInputFormatter.allow(
                                      RegExp(r'^\d*\.?\d{0,2}'),
                                    ),
                                  ],
                                  onChanged: (_) => setState(() {}),
                                  decoration: InputDecoration(
                                    hintText: t('Advance paid', 'আগাম পরিশোধ'),
                                    prefixText: '৳ ',
                                    errorText: invalidAdvance
                                        ? t('Exceeds total', 'মোটের বেশি')
                                        : null,
                                    filled: true,
                                    fillColor: const Color(0xFFFAF9F7),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(13),
                                      borderSide: const BorderSide(
                                        color: Color(0xFFECEAE7),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        _card(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _SectionTitle(
                                title: t('Payment method', 'পেমেন্ট পদ্ধতি'),
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  _paymentChip(
                                    'cash',
                                    t('Cash', 'নগদ'),
                                    Icons.payments_outlined,
                                  ),
                                  _paymentChip(
                                    'bkash',
                                    'bKash',
                                    Icons.account_balance_wallet_outlined,
                                  ),
                                  _paymentChip(
                                    'nagad',
                                    'Nagad',
                                    Icons.account_balance_wallet_outlined,
                                  ),
                                  _paymentChip(
                                    'bank',
                                    t('Bank', 'ব্যাংক'),
                                    Icons.account_balance_outlined,
                                  ),
                                  _paymentChip(
                                    'remaining',
                                    t('Remaining', 'বাকি'),
                                    Icons.hourglass_bottom_rounded,
                                  ),
                                  if (_isEditing &&
                                      widget.initialSale?.paymentMethod ==
                                          'cod')
                                    _paymentChip(
                                      'cod',
                                      'COD',
                                      Icons.local_shipping_outlined,
                                    ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              _SectionTitle(
                                title: t('Delivery charge', 'ডেলিভারি চার্জ'),
                                subtitle: t(
                                  'Added to the sale total.',
                                  'বিক্রয়ের মোটে যোগ হবে।',
                                ),
                              ),
                              const SizedBox(height: 10),
                              TextField(
                                key: const ValueKey('sale-delivery-charge'),
                                controller: _deliveryController,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                inputFormatters: [
                                  FilteringTextInputFormatter.allow(
                                    RegExp(r'^\d*\.?\d{0,2}'),
                                  ),
                                ],
                                onChanged: (_) => setState(() {}),
                                decoration: InputDecoration(
                                  prefixText: '৳  ',
                                  hintText: '0',
                                  filled: true,
                                  fillColor: const Color(0xFFFAF9F7),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(13),
                                    borderSide: const BorderSide(
                                      color: Color(0xFFECEAE7),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 16),
                              _SectionTitle(
                                title: t('Discount', 'ছাড়'),
                                subtitle: t(
                                  'Enter a fixed amount in taka.',
                                  'টাকায় ছাড়ের পরিমাণ লিখুন।',
                                ),
                              ),
                              const SizedBox(height: 10),
                              TextField(
                                key: const ValueKey('sale-discount'),
                                controller: _discountController,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                inputFormatters: [
                                  FilteringTextInputFormatter.allow(
                                    RegExp(r'^\d*\.?\d{0,2}'),
                                  ),
                                ],
                                onChanged: (_) => setState(() {}),
                                decoration: InputDecoration(
                                  prefixText: '৳  ',
                                  hintText: '0',
                                  errorText: invalidDiscount
                                      ? t(
                                          'Discount can’t exceed subtotal',
                                          'ছাড় উপমোটের বেশি হতে পারে না',
                                        )
                                      : null,
                                  filled: true,
                                  fillColor: const Color(0xFFFAF9F7),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(13),
                                    borderSide: const BorderSide(
                                      color: Color(0xFFECEAE7),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        _totalsCard(),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      border: Border(top: BorderSide(color: Color(0xFFECEAE7))),
                    ),
                    child: SafeArea(
                      top: false,
                      child: SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: FilledButton(
                          onPressed:
                              !_hasSelectedItems ||
                                  invalidDiscount ||
                                  invalidAdvance ||
                                  _saving
                              ? null
                              : _saveSale,
                          style: FilledButton.styleFrom(
                            backgroundColor: _saleRed,
                            disabledBackgroundColor: const Color(0xFFDDDDDD),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: _saving
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Text(
                                  '${_isEditing ? t('Save changes', 'পরিবর্তন সংরক্ষণ করুন') : t('Save sale', 'বিক্রি সংরক্ষণ করুন')}  ·  ৳${_formatMoney(_total)}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 15,
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _card({required Widget child}) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: const Color(0xFFECEAE7)),
    ),
    child: child,
  );

  Widget _thumb(ShopProduct product, {double size = 42}) {
    Widget child;
    if (product.imageData != null && product.imageData!.isNotEmpty) {
      child = Image.memory(base64Decode(product.imageData!), fit: BoxFit.cover);
    } else if (product.imagePath != null && product.imagePath!.isNotEmpty) {
      child = Image.file(File(product.imagePath!), fit: BoxFit.cover);
    } else {
      child = const Center(
        child: Icon(Icons.inventory_2_outlined, color: _saleRed, size: 20),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: size,
        height: size,
        color: const Color(0xFFFFEEEE),
        child: child,
      ),
    );
  }

  Widget _buildSearchBar() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: TextField(
      controller: _searchController,
      onChanged: (value) => setState(() => _searchQuery = value),
      decoration: InputDecoration(
        hintText: t('Search products…', 'পণ্য খুজুন…'),
        prefixIcon: const Icon(Icons.search_rounded),
        suffixIcon: _searchQuery.isNotEmpty
            ? IconButton(
                icon: const Icon(Icons.close_rounded, size: 20),
                onPressed: () {
                  _searchController.clear();
                  setState(() => _searchQuery = '');
                },
              )
            : null,
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFFECEAE7)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFFECEAE7)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: _saleRed),
        ),
      ),
    ),
  );

  Widget _seeAllButton() => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: InkWell(
      onTap: () => setState(() => _showAllProducts = true),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFFFFEEEE),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              t('See all', 'সব দেখুন'),
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: _saleRed,
              ),
            ),
            const SizedBox(width: 4),
            const Icon(
              Icons.keyboard_arrow_down_rounded,
              color: _saleRed,
              size: 18,
            ),
          ],
        ),
      ),
    ),
  );

  Widget _productTile(ShopProduct product) {
    final qty = _quantity(product);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFFF3F1EF))),
      ),
      child: Row(
        children: [
          _thumb(product),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _itemName(product),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: _saleInk,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '৳${_formatMoney(product.price)}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: _saleRed,
                  ),
                ),
              ],
            ),
          ),
          InkWell(
            onTap: () => _changeQuantity(product, 1),
            borderRadius: BorderRadius.circular(9),
            child: Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: qty > 0 ? const Color(0xFFFFEEEE) : _saleRed,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(
                qty > 0 ? Icons.check_rounded : Icons.add_rounded,
                size: 18,
                color: qty > 0 ? _saleRed : Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _saleItemTile(ShopProduct product) {
    final qty = _quantity(product);
    final unitPrice = _unitPrice(product);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFFF3F1EF))),
      ),
      child: Row(
        children: [
          _thumb(product, size: 38),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  product.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: _saleInk,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '৳${_formatMoney(unitPrice)} ${t('each', 'প্রতি')}',
                  style: const TextStyle(fontSize: 12, color: _saleMuted),
                ),
              ],
            ),
          ),
          _miniStep(
            '−',
            onTap: () => _changeQuantity(product, -1),
            radius: const BorderRadius.horizontal(left: Radius.circular(9)),
          ),
          Container(
            width: 34,
            height: 30,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border.symmetric(
                vertical: BorderSide(color: Color(0xFFECEAE7)),
              ),
            ),
            child: Text(
              '$qty',
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13,
                color: _saleInk,
              ),
            ),
          ),
          _miniStep(
            '+',
            onTap: () => _changeQuantity(product, 1),
            radius: const BorderRadius.horizontal(right: Radius.circular(9)),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 58,
            child: Text(
              '৳${_formatMoney(unitPrice * qty)}',
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: _saleRed,
              ),
            ),
          ),
          const SizedBox(width: 6),
          InkWell(
            onTap: () => _changeQuantity(product, -qty),
            borderRadius: BorderRadius.circular(8),
            child: Container(
              width: 26,
              height: 26,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFFFFEEEE),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.close_rounded, size: 16, color: _saleRed),
            ),
          ),
        ],
      ),
    );
  }

  Widget _archivedSaleItemTile(int index, SaleItem item) => Container(
    padding: const EdgeInsets.symmetric(vertical: 12),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: Color(0xFFF3F1EF))),
    ),
    child: Row(
      children: [
        const Icon(Icons.inventory_2_outlined, color: _saleMuted, size: 38),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: _saleInk,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '৳${_formatMoney(item.unitPrice)} ${t('each', 'প্রতি')}',
                style: const TextStyle(fontSize: 12, color: _saleMuted),
              ),
            ],
          ),
        ),
        _miniStep(
          '−',
          onTap: () => _changeArchivedQuantity(index, -1),
          radius: const BorderRadius.horizontal(left: Radius.circular(9)),
        ),
        Container(
          width: 34,
          height: 30,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border.symmetric(
              vertical: BorderSide(color: Color(0xFFECEAE7)),
            ),
          ),
          child: Text(
            '${item.quantity}',
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 13,
              color: _saleInk,
            ),
          ),
        ),
        _miniStep(
          '+',
          onTap: () => _changeArchivedQuantity(index, 1),
          radius: const BorderRadius.horizontal(right: Radius.circular(9)),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 58,
          child: Text(
            '৳${_formatMoney(item.lineTotal)}',
            textAlign: TextAlign.right,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: _saleRed,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _miniStep(
    String label, {
    required VoidCallback onTap,
    BorderRadius? radius,
  }) {
    return InkWell(
      onTap: onTap,
      child: Container(
        width: 30,
        height: 30,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: const Color(0xFFECEAE7)),
          borderRadius: radius,
        ),
        child: Text(
          label,
          style: const TextStyle(
            color: _saleRed,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _paymentChip(String value, String label, IconData icon) {
    final selected = _paymentMethod == value;
    return ChoiceChip(
      avatar: Icon(icon, size: 17, color: selected ? _saleRed : _saleMuted),
      label: Text(label),
      selected: selected,
      onSelected: (_) => setState(() {
        _paymentMethod = value;
        if (value != 'cod') _advanceController.text = '0';
      }),
      selectedColor: const Color(0xFFFFEEEE),
      backgroundColor: Colors.white,
      side: BorderSide(color: selected ? _saleRed : const Color(0xFFECEAE7)),
      labelStyle: TextStyle(
        color: selected ? _saleRed : _saleInk,
        fontWeight: FontWeight.w700,
        fontSize: 12,
      ),
      showCheckmark: false,
    );
  }

  Widget _totalsCard() => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(17),
      border: Border.all(color: const Color(0xFFECEAE7)),
    ),
    child: Column(
      children: [
        _TotalLine(label: t('Subtotal', 'উপমোট'), amount: _subtotal),
        if (_deliveryCharge > 0) ...[
          const SizedBox(height: 9),
          _TotalLine(
            label: t('Delivery charge', 'ডেলিভারি চার্জ'),
            amount: _deliveryCharge,
          ),
        ],
        const SizedBox(height: 9),
        _TotalLine(
          label: t('Discount', 'ছাড়'),
          amount: -_discount,
          isDiscount: true,
        ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Divider(height: 1),
        ),
        _TotalLine(
          label: t('Total', 'মোট'),
          amount: _total,
          isGrandTotal: true,
        ),
        if (_paymentMethod == 'cod') ...[
          const SizedBox(height: 10),
          _TotalLine(
            label: t('Advance paid', 'আগাম পরিশোধ'),
            amount: -_advancePaid,
            isDiscount: true,
          ),
          const SizedBox(height: 8),
          _TotalLine(
            label: t('COD due', 'COD বাকি'),
            amount: _codDue,
            isGrandTotal: true,
          ),
        ],
        if (_paymentMethod == 'remaining') ...[
          const SizedBox(height: 10),
          Row(
            children: [
              const Icon(Icons.info_outline_rounded, size: 16, color: _saleRed),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  t(
                    'This full amount will be recorded as remaining.',
                    'সম্পূর্ণ পরিমাণ বাকি হিসেবে সংরক্ষণ হবে।',
                  ),
                  style: const TextStyle(fontSize: 12, color: _saleMuted),
                ),
              ),
            ],
          ),
        ],
      ],
    ),
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, this.subtitle});
  final String title;
  final String? subtitle;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: const TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w800,
          color: _saleInk,
        ),
      ),
      if (subtitle != null) ...[
        const SizedBox(height: 3),
        Text(
          subtitle!,
          style: const TextStyle(fontSize: 12, color: _saleMuted),
        ),
      ],
    ],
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
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          label,
          style: TextStyle(
            fontSize: isGrandTotal ? 16 : 13,
            fontWeight: isGrandTotal ? FontWeight.w800 : FontWeight.w500,
            color: isGrandTotal ? _saleInk : _saleMuted,
          ),
        ),
      ),
      Text(
        '${amount < 0 ? '−' : ''}৳${_formatMoney(amount.abs())}',
        style: TextStyle(
          fontSize: isGrandTotal ? 18 : 14,
          fontWeight: FontWeight.w800,
          color: isDiscount
              ? const Color(0xFF22865A)
              : (isGrandTotal ? _saleRed : _saleInk),
        ),
      ),
    ],
  );
}

class SalesReportsScreen extends StatefulWidget {
  const SalesReportsScreen({
    super.key,
    required this.sales,
    required this.profile,
    required this.bangla,
    required this.t,
    required this.onNavigate,
    required this.onNewSale,
    required this.onEditSale,
  });
  final List<SaleRecord> sales;
  final ShopProfile profile;
  final bool bangla;
  final String Function(String, String) t;
  final ValueChanged<int> onNavigate;
  final VoidCallback onNewSale;
  final Future<SaleRecord?> Function(SaleRecord) onEditSale;

  @override
  State<SalesReportsScreen> createState() => _SalesReportsScreenState();
}

class _SalesReportsScreenState extends State<SalesReportsScreen> {
  late List<SaleRecord> _sales;
  final _searchController = TextEditingController();
  String _searchQuery = '';
  DateFilter _dateFilter = const DateFilter();

  @override
  void initState() {
    super.initState();
    _sales = List<SaleRecord>.from(widget.sales);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String t(String en, String bn) => widget.t(en, bn);

  /// Sales matching the current search text and date filter. Totals are
  /// computed from this list so they always describe what is on screen.
  List<SaleRecord> get _filteredSales =>
      applySaleFilters(_sales, query: _searchQuery, filter: _dateFilter);

  Future<void> _downloadSales() async {
    // Exports every sale, not just the filtered list, so the date range picked
    // in the sheet is the only thing that narrows the file.
    final filter = await showExportRangeSheet(context: context, t: t);
    if (!mounted || filter == null) return;

    final matching = _sales
        .where((sale) => filter.contains(sale.createdAt))
        .toList();
    if (matching.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            t(
              'No sales found for that date range.',
              'এই তারিখ পরিসরে কোনো বিক্রি নেই।',
            ),
          ),
        ),
      );
      return;
    }

    final generatedAt = DateTime.now();
    final filename = 'bikrito-sales-report-${pdfDateStamp(generatedAt)}.pdf';
    try {
      final bytes = await buildSalesReportPdf(
        profile: widget.profile,
        sales: matching,
        filter: filter,
        generatedAt: generatedAt,
        t: t,
      );
      if (bytes.isEmpty) {
        throw StateError('Generated PDF was empty');
      }
      await sharePdf(
        filename: filename,
        bytes: bytes,
        title: t('Bikrito sales report', 'বিক্রিতো বিক্রির রিপোর্ট'),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            t(
              'Sales report exported as $filename',
              'বিক্রির রিপোর্ট $filename নামে এক্সপোর্ট হয়েছে',
            ),
          ),
        ),
      );
    } catch (error, stackTrace) {
      debugPrint('Building Bikrito sales PDF failed: $error\n$stackTrace');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${t('Could not export the report', 'রিপোর্ট এক্সপোর্ট হয়নি')}: $error',
          ),
        ),
      );
    }
  }

  Future<void> _editSale(SaleRecord sale) async {
    final updatedSale = await widget.onEditSale(sale);
    if (!mounted || updatedSale == null) return;
    setState(() {
      final index = _sales.indexWhere((item) => item.id == updatedSale.id);
      if (index >= 0) _sales[index] = updatedSale;
    });
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredSales;
    final total = filtered.fold<double>(
      0,
      (sum, sale) => sum + sale.earnedRevenue,
    );
    final remaining = filtered
        .where((sale) => sale.paymentMethod == 'remaining')
        .fold<double>(0, (sum, sale) => sum + remainingSaleDue(sale));
    return Scaffold(
      appBar: AppBar(
        title: Text(
          t('Sales reports', 'বিক্রির রিপোর্ট'),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        actions: [
          IconButton(
            onPressed: _downloadSales,
            tooltip: t('Download sales', 'বিক্রি ডাউনলোড'),
            icon: const Icon(Icons.download_rounded),
          ),
          const SizedBox(width: 8),
        ],
      ),
      bottomNavigationBar: BikritoBottomBar(
        selectedIndex: 4,
        t: t,
        onNavigate: widget.onNavigate,
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      floatingActionButton: BikritoSaleButton(
        t: t,
        onPressed: widget.onNewSale,
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: SaleSearchFilterBar(
              controller: _searchController,
              filter: _dateFilter,
              t: t,
              onQueryChanged: (value) => setState(() => _searchQuery = value),
              onFilterChanged: (value) => setState(() => _dateFilter = value),
            ),
          ),
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.receipt_long_rounded,
                            size: 48,
                            color: _saleRed,
                          ),
                          const SizedBox(height: 14),
                          Text(
                            _sales.isEmpty
                                ? t('No sales yet', 'এখনও কোনো বিক্রি নেই')
                                : t(
                                    'No matching sales',
                                    'কোনো বিক্রি পাওয়া যায়নি',
                                  ),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: _saleInk,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            _sales.isEmpty
                                ? t(
                                    'Saved sales will appear here.',
                                    'সংরক্ষিত বিক্রি এখানে দেখা যাবে।',
                                  )
                                : t(
                                    'Try a different search or date range.',
                                    'অন্য কিছু খুঁজুন বা তারিখ বদলান।',
                                  ),
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: _saleMuted),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: _SummaryCard(
                              label: t('Sales total', 'মোট বিক্রি'),
                              value: total,
                              icon: Icons.trending_up_rounded,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _SummaryCard(
                              label: t('Remaining', 'বাকি'),
                              value: remaining,
                              icon: Icons.hourglass_bottom_rounded,
                              highlight: true,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),
                      Text(
                        filtered.length == _sales.length
                            ? t(
                                'All sales  ·  ${filtered.length}',
                                'সব বিক্রি  ·  ${filtered.length}',
                              )
                            : t(
                                'Sales  ·  ${filtered.length} of ${_sales.length}',
                                'বিক্রি  ·  ${_sales.length}-এর মধ্যে ${filtered.length}',
                              ),
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: _saleInk,
                        ),
                      ),
                      const SizedBox(height: 12),
                      ...filtered.map((sale) => _saleCard(context, sale)),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _saleCard(BuildContext context, SaleRecord sale) {
    final method = paymentLabel(sale.paymentMethod, t);
    return InkWell(
      onTap: () => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (_) => _SaleDetails(
          sale: sale,
          t: t,
          profile: widget.profile,
          onEditSale: _editSale,
        ),
      ),
      borderRadius: BorderRadius.circular(17),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(17),
          border: Border.all(color: const Color(0xFFECEAE7)),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: const Color(0xFFFFEEEE),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.receipt_long_rounded,
                color: _saleRed,
                size: 21,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${t('Sale', 'বিক্রি')} #${sale.id ?? ''}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: _saleInk,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${_saleDate(sale.createdAt)}  ·  ${sale.items.length} ${t('items', 'টি পণ্য')}',
                    style: const TextStyle(fontSize: 11, color: _saleMuted),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Text(
                        method,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: sale.paymentMethod == 'remaining'
                              ? _saleRed
                              : _saleMuted,
                        ),
                      ),
                      if (sale.orderState != 'received') ...[
                        const SizedBox(width: 7),
                        Text(
                          '· ${_saleOrderStateLabel(sale.orderState, t)}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: sale.isReturnedOrder ? _saleMuted : _saleRed,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            Text(
              '৳${_formatMoney(sale.total)}',
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: _saleRed,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class RemainingSalesScreen extends StatefulWidget {
  const RemainingSalesScreen({
    super.key,
    required this.sales,
    required this.profile,
    required this.t,
    required this.onNavigate,
    required this.onEditSale,
    required this.onSettleSale,
  });

  final List<SaleRecord> sales;
  final ShopProfile profile;
  final String Function(String, String) t;
  final ValueChanged<int> onNavigate;
  final Future<SaleRecord?> Function(SaleRecord) onEditSale;
  final Future<SaleRecord> Function(SaleRecord) onSettleSale;

  @override
  State<RemainingSalesScreen> createState() => _RemainingSalesScreenState();
}

class _RemainingSalesScreenState extends State<RemainingSalesScreen> {
  late List<SaleRecord> _sales;
  final Set<int> _settlingSaleIds = {};

  @override
  void initState() {
    super.initState();
    _sales = widget.sales
        .where((sale) => sale.paymentMethod == 'remaining')
        .toList();
  }

  String t(String en, String bn) => widget.t(en, bn);

  double get _totalRemaining =>
      _sales.fold<double>(0, (sum, sale) => sum + remainingSaleDue(sale));

  bool _hasWhatsAppNumber(SaleRecord sale) {
    final phone = normaliseBdPhone(sale.buyerPhone);
    return RegExp(r'^\d{8,15}$').hasMatch(phone);
  }

  bool _canSettleSale(SaleRecord sale) =>
      sale.id != null &&
      remainingSaleDue(sale) > 0 &&
      _hasWhatsAppNumber(sale) &&
      !_settlingSaleIds.contains(sale.id);

  Future<void> _remindOnWhatsApp(BuildContext context, SaleRecord sale) async {
    final phone = normaliseBdPhone(sale.buyerPhone);
    await openWhatsAppBill(
      context,
      phone: phone,
      billText: buildDueReminderText(profile: widget.profile, sale: sale),
      t: t,
    );
  }

  Future<void> _sendPaymentThankYou(
    BuildContext context,
    SaleRecord sale,
  ) async {
    final saleId = sale.id;
    if (saleId == null) return;
    setState(() => _settlingSaleIds.add(saleId));

    try {
      late final SaleRecord settledSale;
      try {
        settledSale = await widget.onSettleSale(sale);
      } on Exception {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                t(
                  'Could not record the cash payment. Please try again.',
                  'নগদ পেমেন্ট সংরক্ষণ করা যায়নি। আবার চেষ্টা করুন।',
                ),
              ),
            ),
          );
        }
        return;
      }

      if (!mounted) return;
      setState(() {
        _sales.removeWhere((item) => item.id == settledSale.id);
      });

      await openWhatsAppBill(
        context,
        phone: normaliseBdPhone(sale.buyerPhone),
        billText: buildRemainingPaymentThankYouText(
          profile: widget.profile,
          sale: sale,
        ),
        t: t,
      );
    } finally {
      if (mounted) setState(() => _settlingSaleIds.remove(saleId));
    }
  }

  Future<void> _editSale(SaleRecord sale) async {
    final updatedSale = await widget.onEditSale(sale);
    if (!mounted || updatedSale == null) return;
    setState(() {
      final index = _sales.indexWhere((item) => item.id == updatedSale.id);
      if (updatedSale.paymentMethod == 'remaining') {
        if (index >= 0) {
          _sales[index] = updatedSale;
        } else {
          _sales.insert(0, updatedSale);
        }
      } else if (index >= 0) {
        _sales.removeAt(index);
      }
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        t('Remaining payments', 'বাকি পাওনা'),
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
      ),
    ),
    bottomNavigationBar: BikritoBottomBar(
      selectedIndex: 3,
      t: t,
      onNavigate: widget.onNavigate,
      showSaleButton: false,
    ),
    body: _sales.isEmpty
        ? Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.check_circle_outline_rounded,
                  size: 48,
                  color: _saleRed,
                ),
                const SizedBox(height: 14),
                Text(
                  t('No remaining payments', 'কোনো বাকি পাওনা নেই'),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: _saleInk,
                  ),
                ),
              ],
            ),
          )
        : ListView(
            padding: const EdgeInsets.all(20),
            children: [
              _SummaryCard(
                label: t('Total remaining', 'মোট বাকি পাওনা'),
                value: _totalRemaining,
                icon: Icons.hourglass_bottom_rounded,
                highlight: true,
              ),
              const SizedBox(height: 20),
              Text(
                t(
                  'Unpaid sales  ·  ${_sales.length}',
                  'বাকি বিক্রি  ·  ${_sales.length}',
                ),
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: _saleInk,
                ),
              ),
              const SizedBox(height: 12),
              ..._sales.map((sale) => _remainingSaleCard(context, sale)),
            ],
          ),
  );

  Widget _remainingSaleCard(BuildContext context, SaleRecord sale) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(17),
      border: Border.all(color: const Color(0xFFECEAE7)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: () => showModalBottomSheet<void>(
            context: context,
            showDragHandle: true,
            isScrollControlled: true,
            builder: (_) => _SaleDetails(
              sale: sale,
              t: t,
              profile: widget.profile,
              onEditSale: _editSale,
            ),
          ),
          borderRadius: BorderRadius.circular(12),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: const Color(0xFFFFEEEE),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.hourglass_bottom_rounded,
                  color: _saleRed,
                  size: 21,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${t('Sale', 'বিক্রি')} #${sale.id ?? ''}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: _saleInk,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      sale.buyerName.trim().isEmpty
                          ? _saleDate(sale.createdAt)
                          : sale.buyerName.trim(),
                      style: const TextStyle(fontSize: 12, color: _saleMuted),
                    ),
                    if (sale.buyerPhone.trim().isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        sale.buyerPhone,
                        style: const TextStyle(fontSize: 11, color: _saleMuted),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '৳${_formatMoney(remainingSaleDue(sale))}',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: _saleRed,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _hasWhatsAppNumber(sale)
              ? () => _remindOnWhatsApp(context, sale)
              : null,
          icon: const Icon(Icons.chat_outlined, size: 18),
          label: Text(t('Remind on WhatsApp', 'হোয়াটসঅ্যাপে স্মরণ করান')),
          style: OutlinedButton.styleFrom(
            foregroundColor: const Color(0xFF168A4A),
            side: const BorderSide(color: Color(0xFF25A85A)),
          ),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _canSettleSale(sale)
              ? () => _sendPaymentThankYou(context, sale)
              : null,
          icon: _settlingSaleIds.contains(sale.id)
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.volunteer_activism_outlined, size: 18),
          label: Text(
            _settlingSaleIds.contains(sale.id)
                ? t('Recording payment...', 'পেমেন্ট সংরক্ষণ হচ্ছে...')
                : t(
                    'Mark paid & send thank-you',
                    'পেমেন্ট সম্পন্ন করে ধন্যবাদ পাঠান',
                  ),
          ),
          style: OutlinedButton.styleFrom(
            foregroundColor: const Color(0xFF168A4A),
            side: const BorderSide(color: Color(0xFF25A85A)),
          ),
        ),
        if (!_hasWhatsAppNumber(sale)) ...[
          const SizedBox(height: 5),
          Text(
            t(
              'Add a valid customer phone number to use WhatsApp actions.',
              'হোয়াটসঅ্যাপ ব্যবহার করতে সঠিক ক্রেতার ফোন নম্বর যোগ করুন।',
            ),
            style: const TextStyle(fontSize: 11, color: _saleMuted),
          ),
        ],
      ],
    ),
  );
}

class _SaleDetails extends StatelessWidget {
  const _SaleDetails({
    required this.sale,
    required this.t,
    required this.profile,
    required this.onEditSale,
  });
  final SaleRecord sale;
  final String Function(String, String) t;
  final ShopProfile profile;
  final Future<void> Function(SaleRecord) onEditSale;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(22, 8, 22, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${t('Sale', 'বিক্রি')} #${sale.id ?? ''}',
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: _saleInk,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _saleDate(sale.createdAt),
            style: const TextStyle(color: _saleMuted, fontSize: 12),
          ),
          const SizedBox(height: 16),
          ...sale.items.map(
            (item) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${item.name}  ×  ${item.quantity}',
                      style: const TextStyle(color: _saleInk),
                    ),
                  ),
                  Text(
                    '৳${_formatMoney(item.lineTotal)}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 24),
          _TotalLine(label: t('Subtotal', 'উপমোট'), amount: sale.subtotal),
          if (sale.deliveryCharge > 0)
            _TotalLine(
              label: t('Delivery charge', 'ডেলিভারি চার্জ'),
              amount: sale.deliveryCharge,
            ),
          const SizedBox(height: 8),
          _TotalLine(
            label: t('Discount', 'ছাড়'),
            amount: -sale.discount,
            isDiscount: true,
          ),
          const SizedBox(height: 8),
          _TotalLine(
            label: t('Total', 'মোট'),
            amount: sale.total,
            isGrandTotal: true,
          ),
          if (sale.advancePaid > 0) ...[
            const SizedBox(height: 8),
            _TotalLine(
              label: t('Advance paid', 'আগাম পেইড'),
              amount: -sale.advancePaid,
              isDiscount: true,
            ),
          ],
          if (sale.paymentMethod == 'cod' || sale.codDue > 0) ...[
            const SizedBox(height: 8),
            _TotalLine(
              label: t('COD Due', 'COD বাকি'),
              amount: sale.codDue,
              isGrandTotal: true,
            ),
          ],
          const SizedBox(height: 10),
          Text(
            '${t('Payment', 'পেমেন্ট')}: ${paymentLabel(sale.paymentMethod, t)}',
            style: const TextStyle(color: _saleMuted, fontSize: 13),
          ),
          if (sale.buyerName.trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              '${t('Buyer', 'ক্রেতা')}: ${sale.buyerName}',
              style: const TextStyle(color: _saleMuted, fontSize: 13),
            ),
          ],
          if (sale.buyerAddress.trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              '${t('Address', 'ঠিকানা')}: ${sale.buyerAddress}',
              style: const TextStyle(color: _saleMuted, fontSize: 13),
            ),
          ],
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 50,
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      Navigator.of(context).pop();
                      await onEditSale(sale);
                    },
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: Text(t('Edit sale', 'বিক্রি সম্পাদনা')),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _saleRed,
                      side: const BorderSide(color: _saleRed),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SizedBox(
                  height: 50,
                  child: FilledButton.icon(
                    onPressed: () => showInvoicePreview(
                      context: context,
                      profile: profile,
                      sale: sale,
                      t: t,
                    ),
                    icon: const Icon(Icons.receipt_long_rounded),
                    label: Text(t('Invoice', 'ইনভয়েস')),
                    style: FilledButton.styleFrom(backgroundColor: _saleRed),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.label,
    required this.value,
    required this.icon,
    this.highlight = false,
  });
  final String label;
  final double value;
  final IconData icon;
  final bool highlight;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(
      color: highlight ? const Color(0xFFFFEEEE) : Colors.white,
      borderRadius: BorderRadius.circular(17),
      border: Border.all(
        color: highlight ? const Color(0xFFF3D5D5) : const Color(0xFFECEAE7),
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 19, color: _saleRed),
        const SizedBox(height: 12),
        Text(label, style: const TextStyle(fontSize: 11, color: _saleMuted)),
        const SizedBox(height: 4),
        Text(
          '৳${_formatMoney(value)}',
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: _saleInk,
          ),
        ),
      ],
    ),
  );
}

String _saleDate(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}  ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';

String _saleOrderStateLabel(String state, String Function(String, String) t) =>
    switch (state) {
      'returned' => t('Returned', 'ফেরত'),
      'pending' => t('Pending', 'অপেক্ষমাণ'),
      _ => t('Received', 'গৃহীত'),
    };

String _formatMoney(double value) => value == value.roundToDouble()
    ? value.toStringAsFixed(0)
    : value.toStringAsFixed(2);
