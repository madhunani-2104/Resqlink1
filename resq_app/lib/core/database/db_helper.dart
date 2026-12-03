import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

import 'tables.dart';
import '../utils/logger.dart';

class DBHelper {
  static final DBHelper instance = DBHelper._init();
  static Database? _database;

  DBHelper._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('resq_offline.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    if (kIsWeb) {
      databaseFactory = databaseFactoryFfiWeb;
    } else if (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }

    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);
    return await openDatabase(
      path,
      version: 4,
      onCreate: _createDB,
      onUpgrade: _upgradeDB,
    );
  }

  Future<void> _upgradeDB(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await db.execute(
        'ALTER TABLE ${Tables.tableSosAlerts} ADD COLUMN riskLevel TEXT',
      );
      await db.execute(
        'ALTER TABLE ${Tables.tableSosAlerts} ADD COLUMN riskScore REAL',
      );
      await db.execute(
        'ALTER TABLE ${Tables.tableSosAlerts} ADD COLUMN riskReason TEXT',
      );
      await db.execute(
        'ALTER TABLE ${Tables.tableSosAlerts} ADD COLUMN riskPredictedAt TEXT',
      );
    }
    if (oldVersion < 3) {
      await db.execute(
        'ALTER TABLE ${Tables.tableSosAlerts} ADD COLUMN locationAvailable INTEGER DEFAULT 1',
      );
    }
    if (oldVersion < 4) {
      await db.execute('''
        CREATE TABLE sos_alerts_v4 (
          sosId TEXT PRIMARY KEY,
          userId TEXT NOT NULL,
          userName TEXT NOT NULL,
          userPhone TEXT NOT NULL,
          latitude REAL,
          longitude REAL,
          locationAvailable INTEGER NOT NULL DEFAULT 0,
          batteryLevel INTEGER DEFAULT 100,
          severity TEXT NOT NULL,
          riskLevel TEXT,
          riskScore REAL,
          riskReason TEXT,
          riskPredictedAt TEXT,
          status TEXT NOT NULL,
          notes TEXT,
          isMeshRelayed INTEGER DEFAULT 0,
          relayHops INTEGER DEFAULT 0,
          createdAt TEXT NOT NULL,
          isSynced INTEGER DEFAULT 0
        )
      ''');
      await db.execute('''
        INSERT INTO sos_alerts_v4 (
          sosId, userId, userName, userPhone, latitude, longitude,
          locationAvailable, batteryLevel, severity, riskLevel, riskScore,
          riskReason, riskPredictedAt, status, notes, isMeshRelayed,
          relayHops, createdAt, isSynced
        )
        SELECT
          sosId, userId, userName, userPhone,
          CASE WHEN locationAvailable = 1
            AND latitude BETWEEN -90 AND 90
            AND longitude BETWEEN -180 AND 180
            AND NOT (latitude = 0 AND longitude = 0)
            THEN latitude ELSE NULL END,
          CASE WHEN locationAvailable = 1
            AND latitude BETWEEN -90 AND 90
            AND longitude BETWEEN -180 AND 180
            AND NOT (latitude = 0 AND longitude = 0)
            THEN longitude ELSE NULL END,
          CASE WHEN locationAvailable = 1
            AND latitude BETWEEN -90 AND 90
            AND longitude BETWEEN -180 AND 180
            AND NOT (latitude = 0 AND longitude = 0)
            THEN 1 ELSE 0 END,
          batteryLevel, severity, riskLevel, riskScore, riskReason,
          riskPredictedAt, status, notes, isMeshRelayed, relayHops,
          createdAt, isSynced
        FROM ${Tables.tableSosAlerts}
      ''');
      await db.execute('DROP TABLE ${Tables.tableSosAlerts}');
      await db.execute(
        'ALTER TABLE sos_alerts_v4 RENAME TO ${Tables.tableSosAlerts}',
      );
    }
  }

  Future<void> _createDB(Database db, int version) async {
    AppLogger.info('Creating SQLite Database Tables...', 'DBHelper');
    await db.execute(Tables.createTableMessages);
    await db.execute(Tables.createTableSosAlerts);
    await db.execute(Tables.createTableSyncQueue);
    await db.execute(Tables.createTableSafeZones);
    await db.execute(Tables.createTableShelters);
  }

  // Insert or Replace Message
  Future<int> insertMessage(Map<String, dynamic> row) async {
    final db = await instance.database;
    return await db.insert(
      Tables.tableMessages,
      row,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // Get all offline messages
  Future<List<Map<String, dynamic>>> getMessages() async {
    final db = await instance.database;
    return await db.query(Tables.tableMessages, orderBy: 'timestampSent ASC');
  }

  // Insert SOS Alert
  Future<int> insertSosAlert(Map<String, dynamic> row) async {
    final db = await instance.database;
    const columns = {
      'sosId',
      'userId',
      'userName',
      'userPhone',
      'latitude',
      'longitude',
      'locationAvailable',
      'batteryLevel',
      'severity',
      'riskLevel',
      'riskScore',
      'riskReason',
      'riskPredictedAt',
      'status',
      'notes',
      'isMeshRelayed',
      'relayHops',
      'createdAt',
    };
    return await db.insert(
      Tables.tableSosAlerts,
      Map<String, dynamic>.fromEntries(
        row.entries.where((entry) => columns.contains(entry.key)),
      ),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // Get SOS Alerts
  Future<List<Map<String, dynamic>>> getSosAlerts() async {
    final db = await instance.database;
    return await db.query(Tables.tableSosAlerts, orderBy: 'createdAt DESC');
  }

  // Add item to offline sync queue
  Future<int> addToSyncQueue(String dataType, String payload) async {
    final db = await instance.database;
    return await db.insert(Tables.tableSyncQueue, {
      'dataType': dataType,
      'payload': payload,
      'createdAt': DateTime.now().toIso8601String(),
      'retryCount': 0,
    });
  }

  // Get all pending sync queue items
  Future<List<Map<String, dynamic>>> getSyncQueue() async {
    final db = await instance.database;
    return await db.query(Tables.tableSyncQueue, orderBy: 'id ASC');
  }

  // Remove item from sync queue after successful sync
  Future<int> deleteSyncQueueItem(int id) async {
    final db = await instance.database;
    return await db.delete(
      Tables.tableSyncQueue,
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // Clear all database tables (Reset Data)
  Future<void> clearAllData() async {
    final db = await instance.database;
    await db.delete(Tables.tableMessages);
    await db.delete(Tables.tableSosAlerts);
    await db.delete(Tables.tableSyncQueue);
    await db.delete(Tables.tableSafeZones);
    await db.delete(Tables.tableShelters);
  }

  Future<void> close() async {
    final db = await instance.database;
    db.close();
  }
}
