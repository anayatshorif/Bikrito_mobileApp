import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:bikrito/database/bikrito_database.dart';
import 'package:bikrito/models/sale_record.dart';

/// Reproduces the v10 database that shipped without an `order_status` column.
/// The schema is already stamped at the current version, so sqflite never runs
/// `onUpgrade` and the CREATE TABLE IF NOT EXISTS inside the write path is a
/// no-op. Writes used to fail with "no column named order_status".
Future<Database> _openStaleSalesDatabase(String path) async {
  sqfliteFfiInit();
  final db = await databaseFactoryFfi.openDatabase(
    path,
    options: OpenDatabaseOptions(
      version: 11,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE sales (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            subtotal REAL NOT NULL,
            discount REAL NOT NULL DEFAULT 0,
            total REAL NOT NULL,
            payment_method TEXT NOT NULL,
            created_at INTEGER NOT NULL,
            buyer_name TEXT NOT NULL DEFAULT '',
            buyer_phone TEXT NOT NULL DEFAULT '',
            buyer_address TEXT NOT NULL DEFAULT '',
            delivery_charge REAL NOT NULL DEFAULT 0,
            advance_paid REAL NOT NULL DEFAULT 0,
            cod_due REAL NOT NULL DEFAULT 0
          )
        ''');
        await db.execute('''
          CREATE TABLE sale_items (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            sale_id INTEGER NOT NULL,
            product_id INTEGER,
            product_name TEXT NOT NULL,
            unit_price REAL NOT NULL,
            quantity INTEGER NOT NULL
          )
        ''');
      },
    ),
  );
  return db;
}

void main() {
  test('a stale sales table is repaired before writing an order', () async {
    final dir = await Directory.systemTemp.createTemp('bikrito_db_test');
    final path = p.join(dir.path, 'bikrito.db');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    final stale = await _openStaleSalesDatabase(path);
    final columnsBefore = await stale.rawQuery('PRAGMA table_info(sales)');
    expect(
      columnsBefore.any((row) => row['name'] == 'order_status'),
      isFalse,
      reason: 'the fixture must start without the column',
    );

    final sale = SaleRecord(
      items: const [
        SaleItem(productId: 1, name: 'Shirt', unitPrice: 500, quantity: 1),
      ],
      subtotal: 500,
      discount: 0,
      total: 500,
      paymentMethod: 'cod',
      createdAt: DateTime(2026, 11, 26),
      codDue: 500,
    );

    // Uses the real createSale path against the stale file.
    final db = BikritoDatabase.instance;
    await stale.close();
    await db.debugOpenAt(path);
    addTearDown(() async {
      await db.debugClose();
    });

    final id = await db.createSale(sale);
    expect(id, greaterThan(0));

    final saved = await db.getSales();
    expect(saved.single.orderState, 'pending');
  });
}
