import 'package:flutter/material.dart';

import '../models/sale_record.dart';

const _filterRed = Color(0xFFD83B3B);
const _filterInk = Color(0xFF252525);
const _filterMuted = Color(0xFF858585);

/// Quick date ranges offered by the filter sheet.
enum DateFilterPreset { all, today, last7Days, thisMonth, custom }

/// A resolved date filter. Presets are measured against the moment the filter
/// was chosen so a screen does not jump while it stays open.
@immutable
class DateFilter {
  const DateFilter({this.preset = DateFilterPreset.all, this.range});

  final DateFilterPreset preset;
  final DateTimeRange? range;

  bool get isActive => preset != DateFilterPreset.all;

  static DateFilter all() => const DateFilter();

  static DateFilter today() => DateFilter(
    preset: DateFilterPreset.today,
    range: _dayRange(DateTime.now()),
  );

  static DateFilter last7Days() {
    final now = DateTime.now();
    final start = DateTime(
      now.year,
      now.month,
      now.day,
    ).subtract(const Duration(days: 6));
    return DateFilter(
      preset: DateFilterPreset.last7Days,
      range: DateTimeRange(start: start, end: _endOfDay(now)),
    );
  }

  static DateFilter thisMonth() {
    final now = DateTime.now();
    return DateFilter(
      preset: DateFilterPreset.thisMonth,
      range: DateTimeRange(
        start: DateTime(now.year, now.month),
        end: _endOfDay(now),
      ),
    );
  }

  static DateFilter custom(DateTimeRange range) => DateFilter(
    preset: DateFilterPreset.custom,
    range: DateTimeRange(
      start: DateTime(range.start.year, range.start.month, range.start.day),
      end: _endOfDay(range.end),
    ),
  );

  bool contains(DateTime date) {
    final range = this.range;
    if (range == null) return true;
    return !date.isBefore(range.start) && !date.isAfter(range.end);
  }

  String label(String Function(String, String) t) => switch (preset) {
    DateFilterPreset.today => t('Today', 'আজ'),
    DateFilterPreset.last7Days => t('Last 7 days', 'গত ৭ দিন'),
    DateFilterPreset.thisMonth => t('This month', 'এই মাস'),
    DateFilterPreset.custom => _customLabel(),
    DateFilterPreset.all => t('All time', 'সব সময়'),
  };

  String _customLabel() {
    final range = this.range;
    if (range == null) return '';
    return '${_shortDate(range.start)} – ${_shortDate(range.end)}';
  }

  @override
  bool operator ==(Object other) =>
      other is DateFilter &&
      other.preset == preset &&
      other.range?.start == range?.start &&
      other.range?.end == range?.end;

  @override
  int get hashCode => Object.hash(preset, range?.start, range?.end);
}

DateTimeRange _dayRange(DateTime day) => DateTimeRange(
  start: DateTime(day.year, day.month, day.day),
  end: _endOfDay(day),
);

DateTime _endOfDay(DateTime day) =>
    DateTime(day.year, day.month, day.day, 23, 59, 59, 999);

String _shortDate(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/'
    '${date.month.toString().padLeft(2, '0')}/${date.year}';

/// Free-text match across the fields a shopkeeper would actually search by.
bool saleMatchesQuery(SaleRecord sale, String query) {
  final needle = query.trim().toLowerCase();
  if (needle.isEmpty) return true;
  if ((sale.id?.toString() ?? '').contains(needle)) return true;
  if (sale.buyerName.toLowerCase().contains(needle)) return true;
  if (sale.buyerPhone.toLowerCase().contains(needle)) return true;
  if (sale.buyerAddress.toLowerCase().contains(needle)) return true;
  if (sale.paymentMethod.toLowerCase().contains(needle)) return true;
  return sale.items.any((item) => item.name.toLowerCase().contains(needle));
}

List<SaleRecord> applySaleFilters(
  List<SaleRecord> sales, {
  String query = '',
  DateFilter filter = const DateFilter(),
}) => sales
    .where(
      (sale) =>
          saleMatchesQuery(sale, query) && filter.contains(sale.createdAt),
    )
    .toList();

/// Search box plus a date-range chip. Owned by the parent so filtering stays
/// in sync with whatever list that screen is showing.
class SaleSearchFilterBar extends StatelessWidget {
  const SaleSearchFilterBar({
    super.key,
    required this.controller,
    required this.filter,
    required this.onQueryChanged,
    required this.onFilterChanged,
    required this.t,
    this.hintText,
  });

  final TextEditingController controller;
  final DateFilter filter;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<DateFilter> onFilterChanged;
  final String Function(String, String) t;
  final String? hintText;

  Future<void> _pickFilter(BuildContext context) async {
    final choice = await showModalBottomSheet<DateFilter>(
      context: context,
      showDragHandle: true,
      builder: (_) => _DateFilterSheet(current: filter, t: t),
    );
    if (choice != null) onFilterChanged(choice);
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      TextField(
        key: const ValueKey('sale-search-field'),
        controller: controller,
        onChanged: onQueryChanged,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText:
              hintText ??
              t('Search by name, phone, or item', 'নাম, ফোন বা পণ্য খুঁজুন'),
          prefixIcon: const Icon(Icons.search_rounded),
          suffixIcon: controller.text.isEmpty
              ? null
              : IconButton(
                  icon: const Icon(Icons.close_rounded, size: 20),
                  tooltip: t('Clear search', 'অনুসন্ধান মুছুন'),
                  onPressed: () {
                    controller.clear();
                    onQueryChanged('');
                  },
                ),
          filled: true,
          fillColor: Colors.white,
          contentPadding: const EdgeInsets.symmetric(vertical: 4),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(13),
            borderSide: const BorderSide(color: Color(0xFFECEAE7)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(13),
            borderSide: const BorderSide(color: Color(0xFFECEAE7)),
          ),
        ),
      ),
      const SizedBox(height: 10),
      Row(
        children: [
          Expanded(
            child: ActionChip(
              key: const ValueKey('sale-filter-chip'),
              avatar: Icon(
                Icons.calendar_month_rounded,
                size: 18,
                color: filter.isActive ? _filterRed : _filterMuted,
              ),
              label: Text(
                filter.label(t),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: filter.isActive ? _filterRed : _filterInk,
                ),
              ),
              onPressed: () => _pickFilter(context),
              backgroundColor: filter.isActive
                  ? const Color(0xFFFFEEEE)
                  : Colors.white,
              side: BorderSide(
                color: filter.isActive ? _filterRed : const Color(0xFFECEAE7),
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
            ),
          ),
          if (filter.isActive) ...[
            const SizedBox(width: 8),
            TextButton(
              onPressed: () => onFilterChanged(DateFilter.all()),
              style: TextButton.styleFrom(foregroundColor: _filterRed),
              child: Text(
                t('Reset', 'রিসেট'),
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ],
      ),
    ],
  );
}

class _DateFilterSheet extends StatelessWidget {
  const _DateFilterSheet({required this.current, required this.t});

  final DateFilter current;
  final String Function(String, String) t;

  Future<void> _pickCustom(BuildContext context) async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: current.range,
      helpText: t('Pick a date range', 'তারিখের পরিসর বাছুন'),
    );
    if (picked == null || !context.mounted) return;
    Navigator.pop(context, DateFilter.custom(picked));
  }

  @override
  Widget build(BuildContext context) {
    final options = <(String, DateFilter)>[
      (t('All time', 'সব সময়'), DateFilter.all()),
      (t('Today', 'আজ'), DateFilter.today()),
      (t('Last 7 days', 'গত ৭ দিন'), DateFilter.last7Days()),
      (t('This month', 'এই মাস'), DateFilter.thisMonth()),
    ];
    final customRange = current.preset == DateFilterPreset.custom
        ? current
        : null;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              t('Filter by date', 'তারিখ অনুযায়ী ফিল্টার'),
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: _filterInk,
              ),
            ),
            const SizedBox(height: 12),
            ...options.map(
              (option) => _sheetTile(
                context,
                label: option.$1,
                selected: current == option.$2,
                onTap: () => Navigator.pop(context, option.$2),
              ),
            ),
            _sheetTile(
              context,
              label: t('Custom range…', 'কাস্টম পরিসর…'),
              selected: customRange != null,
              trailing: customRange == null
                  ? null
                  : Text(
                      customRange.label(t),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: _filterRed,
                      ),
                    ),
              onTap: () => _pickCustom(context),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sheetTile(
    BuildContext context, {
    required String label,
    required bool selected,
    required VoidCallback onTap,
    Widget? trailing,
  }) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(
      label,
      style: TextStyle(
        fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
        color: selected ? _filterRed : _filterInk,
      ),
    ),
    trailing:
        trailing ??
        (selected
            ? const Icon(Icons.check_rounded, color: _filterRed, size: 20)
            : null),
    onTap: onTap,
  );
}
