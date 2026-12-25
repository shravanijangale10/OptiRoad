import 'dart:convert';
import 'dart:typed_data';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import 'package:flutter/foundation.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;

  DatabaseHelper._init();

  DatabaseHelper.withDatabase(Database db) {
    _database = db;
  }

  static void setDatabaseForTesting(Database? db) {
    _database = db;
  }

  @visibleForTesting
  Future<void> onUpgradeForTesting(Database db, int oldVersion, int newVersion) async {
    await _onUpgrade(db, oldVersion, newVersion);
  }

  @visibleForTesting
  Future<void> createDBForTesting(Database db, int version) async {
    await _createDB(db, version);
  }

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('optiroad_cache.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);

    return await openDatabase(
      path,
      version: 3,
      onCreate: _createDB,
      onUpgrade: _onUpgrade,
    );
  }

  Future<void> _createDB(Database db, int version) async {
    await db.execute('''
      CREATE TABLE cached_routes (
        route_id TEXT PRIMARY KEY,
        data TEXT NOT NULL,
        cached_at TEXT NOT NULL,
        last_accessed_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE cached_safety (
        cache_key TEXT PRIMARY KEY,
        route_id TEXT NOT NULL,
        analysis_id TEXT NOT NULL,
        data TEXT NOT NULL,
        cached_at TEXT NOT NULL,
        source_status TEXT NOT NULL,
        fetched_at TEXT NOT NULL,
        expires_at TEXT NOT NULL,
        last_accessed_at TEXT NOT NULL,
        is_legacy INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('CREATE INDEX IF NOT EXISTS idx_safety_expires ON cached_safety(expires_at);');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_safety_lru ON cached_safety(last_accessed_at, cached_at, cache_key);');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_routes_lru ON cached_routes(last_accessed_at, cached_at, route_id);');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS app_session (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS cached_map_tiles (
        tile_key TEXT PRIMARY KEY,
        z INTEGER NOT NULL,
        x INTEGER NOT NULL,
        y INTEGER NOT NULL,
        bytes BLOB NOT NULL,
        cached_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS downloaded_routes (
        route_id TEXT PRIMARY KEY,
        origin_name TEXT NOT NULL,
        dest_name TEXT NOT NULL,
        overall_risk_level TEXT NOT NULL,
        total_distance_meters REAL NOT NULL,
        tile_count INTEGER NOT NULL DEFAULT 0,
        downloaded_at TEXT NOT NULL
      )
    ''');
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      // 1. Add schema v2 columns to cached_safety
      await db.execute('ALTER TABLE cached_safety ADD COLUMN fetched_at TEXT;');
      await db.execute('ALTER TABLE cached_safety ADD COLUMN expires_at TEXT;');
      await db.execute('ALTER TABLE cached_safety ADD COLUMN last_accessed_at TEXT;');
      await db.execute('ALTER TABLE cached_safety ADD COLUMN is_legacy INTEGER NOT NULL DEFAULT 0;');

      // 2. Add last_accessed_at to cached_routes
      await db.execute('ALTER TABLE cached_routes ADD COLUMN last_accessed_at TEXT;');

      // 3. Process existing safety records with 5-point trust evaluation
      final rows = await db.query('cached_safety');
      final nowUtc = DateTime.now().toUtc();
      final clockSkewBoundary = nowUtc.add(const Duration(minutes: 5));

      for (final row in rows) {
        final cacheKey = row['cache_key'] as String;
        final rawData = row['data'] as String;
        final cachedAtStr = row['cached_at'] as String;

        String derivedFetchedAt = cachedAtStr;
        String derivedExpiresAt = cachedAtStr; // default: 0h remaining TTL
        int isLegacy = 1;

        try {
          final json = jsonDecode(rawData) as Map<String, dynamic>;
          final freshness = json['data_freshness'] as Map<String, dynamic>?;
          if (freshness != null && freshness['fetched_at'] != null) {
            final fetchedAtStr = freshness['fetched_at'] as String;
            final parsedFetchedAt = DateTime.parse(fetchedAtStr).toUtc();

            // 5-Point Trust Gate:
            // - Parseable ISO-8601 UTC timestamp
            // - Not in future (> now + 5 min clock skew)
            // - Not uncalibrated epoch year (< 2020)
            if (parsedFetchedAt.isBefore(clockSkewBoundary) && parsedFetchedAt.year >= 2020) {
              derivedFetchedAt = parsedFetchedAt.toIso8601String();
              derivedExpiresAt = parsedFetchedAt.add(const Duration(hours: 72)).toIso8601String();
              isLegacy = 0;
            }
          }
        } catch (_) {
          // Unparseable JSON -> legacy expired
        }

        await db.update(
          'cached_safety',
          {
            'fetched_at': derivedFetchedAt,
            'expires_at': derivedExpiresAt,
            'last_accessed_at': cachedAtStr,
            'is_legacy': isLegacy,
          },
          where: 'cache_key = ?',
          whereArgs: [cacheKey],
        );
      }

      // Backfill cached_routes last_accessed_at
      await db.execute('UPDATE cached_routes SET last_accessed_at = cached_at WHERE last_accessed_at IS NULL;');

      // 4. Create performance indexes
      await db.execute('CREATE INDEX IF NOT EXISTS idx_safety_expires ON cached_safety(expires_at);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_safety_lru ON cached_safety(last_accessed_at, cached_at, cache_key);');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_routes_lru ON cached_routes(last_accessed_at, cached_at, route_id);');
    }
    if (oldVersion < 3) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS cached_map_tiles (
          tile_key TEXT PRIMARY KEY,
          z INTEGER NOT NULL,
          x INTEGER NOT NULL,
          y INTEGER NOT NULL,
          bytes BLOB NOT NULL,
          cached_at TEXT NOT NULL
        )
      ''');

      await db.execute('''
        CREATE TABLE IF NOT EXISTS downloaded_routes (
          route_id TEXT PRIMARY KEY,
          origin_name TEXT NOT NULL,
          dest_name TEXT NOT NULL,
          overall_risk_level TEXT NOT NULL,
          total_distance_meters REAL NOT NULL,
          tile_count INTEGER NOT NULL DEFAULT 0,
          downloaded_at TEXT NOT NULL
        )
      ''');
    }
  }

  // --- Route Cache Operations ---
  Future<void> saveCachedRoute(String routeId, Map<String, dynamic> data) async {
    final db = await database;
    final nowUtcStr = DateTime.now().toUtc().toIso8601String();
    await db.insert(
      'cached_routes',
      {
        'route_id': routeId,
        'data': jsonEncode(data),
        'cached_at': nowUtcStr,
        'last_accessed_at': nowUtcStr,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await pruneCacheIfExceeded(activeRouteId: routeId);
  }

  Future<Map<String, dynamic>?> getCachedRoute(String routeId) async {
    final db = await database;
    final results = await db.query(
      'cached_routes',
      where: 'route_id = ?',
      whereArgs: [routeId],
    );
    if (results.isNotEmpty) {
      final nowUtcStr = DateTime.now().toUtc().toIso8601String();
      await db.update(
        'cached_routes',
        {'last_accessed_at': nowUtcStr},
        where: 'route_id = ?',
        whereArgs: [routeId],
      );
      final raw = results.first['data'] as String;
      return jsonDecode(raw) as Map<String, dynamic>;
    }
    return null;
  }

  // --- Safety Cache Operations (Keyed by route_id + analysis_id) ---
  Future<void> saveCachedSafety({
    required String routeId,
    required String analysisId,
    required Map<String, dynamic> data,
    required String status,
  }) async {
    final db = await database;
    final key = '${routeId}_$analysisId';
    final nowUtc = DateTime.now().toUtc();
    final nowUtcStr = nowUtc.toIso8601String();

    String fetchedAtStr = nowUtcStr;
    String expiresAtStr = nowUtc.add(const Duration(hours: 72)).toIso8601String();
    int isLegacy = 0;

    // Extract authoritative fetched_at from data payload if available
    try {
      final freshness = data['data_freshness'] as Map<String, dynamic>?;
      if (freshness != null && freshness['fetched_at'] != null) {
        final parsed = DateTime.parse(freshness['fetched_at'] as String).toUtc();
        if (parsed.isBefore(nowUtc.add(const Duration(minutes: 5))) && parsed.year >= 2020) {
          fetchedAtStr = parsed.toIso8601String();
          expiresAtStr = parsed.add(const Duration(hours: 72)).toIso8601String();
        } else {
          isLegacy = 1;
          expiresAtStr = nowUtcStr;
        }
      }
    } catch (_) {
      isLegacy = 1;
      expiresAtStr = nowUtcStr;
    }

    await db.insert(
      'cached_safety',
      {
        'cache_key': key,
        'route_id': routeId,
        'analysis_id': analysisId,
        'data': jsonEncode(data),
        'cached_at': nowUtcStr,
        'source_status': status,
        'fetched_at': fetchedAtStr,
        'expires_at': expiresAtStr,
        'last_accessed_at': nowUtcStr,
        'is_legacy': isLegacy,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await pruneCacheIfExceeded(activeRouteId: routeId, activeCacheKey: key);
  }

  Future<Map<String, dynamic>?> getLatestCachedSafety(String routeId) async {
    final db = await database;
    final results = await db.query(
      'cached_safety',
      where: 'route_id = ?',
      whereArgs: [routeId],
      orderBy: 'cached_at DESC',
      limit: 1,
    );
    if (results.isNotEmpty) {
      final row = results.first;
      final cacheKey = row['cache_key'] as String;
      final raw = row['data'] as String;

      // Update last_accessed_at on read for LRU ordering (leaves fetched_at & cached_at untouched)
      final nowUtcStr = DateTime.now().toUtc().toIso8601String();
      await db.update(
        'cached_safety',
        {'last_accessed_at': nowUtcStr},
        where: 'cache_key = ?',
        whereArgs: [cacheKey],
      );

      try {
        final json = jsonDecode(raw) as Map<String, dynamic>;
        json['_cached_metadata'] = {
          'cache_key': cacheKey,
          'cached_at': row['cached_at'],
          'fetched_at': row['fetched_at'],
          'expires_at': row['expires_at'],
          'is_legacy': (row['is_legacy'] as int? ?? 0) == 1,
        };
        return json;
      } on FormatException {
        // Targeted single-row corrupt payload recovery
        await deleteCachedSafetyByKey(cacheKey);
        return null;
      }
    }
    return null;
  }

  Future<void> deleteCachedSafetyByKey(String cacheKey) async {
    final db = await database;
    await db.delete('cached_safety', where: 'cache_key = ?', whereArgs: [cacheKey]);
  }

  Future<void> deleteRoute(String routeId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('cached_routes', where: 'route_id = ?', whereArgs: [routeId]);
      await txn.delete('cached_safety', where: 'route_id = ?', whereArgs: [routeId]);
    });
  }

  Future<void> pruneCacheIfExceeded({String? activeRouteId, String? activeCacheKey}) async {
    final db = await database;
    await db.transaction((txn) async {
      // 1. Cap cached_safety: 49 if activeCacheKey protected, else 50
      final targetSafetyCap = activeCacheKey != null ? 49 : 50;
      final safetyCount = Sqflite.firstIntValue(
        await txn.rawQuery('SELECT COUNT(*) FROM cached_safety')
      ) ?? 0;

      if (safetyCount > targetSafetyCap) {
        final excessSafety = safetyCount - targetSafetyCap;
        final safetyWhere = activeCacheKey != null ? 'cache_key != ?' : null;
        final safetyWhereArgs = activeCacheKey != null ? [activeCacheKey] : null;

        final oldestSafety = await txn.query(
          'cached_safety',
          columns: ['cache_key'],
          where: safetyWhere,
          whereArgs: safetyWhereArgs,
          orderBy: 'last_accessed_at ASC, cached_at ASC, cache_key ASC',
          limit: excessSafety,
        );

        for (final s in oldestSafety) {
          final key = s['cache_key'] as String;
          await txn.delete('cached_safety', where: 'cache_key = ?', whereArgs: [key]);
        }
      }

      // 2. Cap cached_routes: 49 if activeRouteId protected, else 50
      final targetRouteCap = activeRouteId != null ? 49 : 50;
      final routeCount = Sqflite.firstIntValue(
        await txn.rawQuery('SELECT COUNT(*) FROM cached_routes')
      ) ?? 0;

      if (routeCount > targetRouteCap) {
        final excessRoutes = routeCount - targetRouteCap;
        final routeWhere = activeRouteId != null ? 'route_id != ?' : null;
        final routeWhereArgs = activeRouteId != null ? [activeRouteId] : null;

        final oldestRoutes = await txn.query(
          'cached_routes',
          columns: ['route_id'],
          where: routeWhere,
          whereArgs: routeWhereArgs,
          orderBy: 'last_accessed_at ASC, cached_at ASC, route_id ASC',
          limit: excessRoutes,
        );

        for (final r in oldestRoutes) {
          final rId = r['route_id'] as String;
          await txn.delete('cached_routes', where: 'route_id = ?', whereArgs: [rId]);
          await txn.delete('cached_safety', where: 'route_id = ?', whereArgs: [rId]);
        }
      }

      // 3. Atomic orphan purge
      await txn.rawDelete('''
        DELETE FROM cached_safety 
        WHERE route_id NOT IN (SELECT route_id FROM cached_routes)
      ''');
    });
  }

  Future<void> saveSessionValue(String key, String value) async {
    try {
      final db = await database;
      await db.execute('''
        CREATE TABLE IF NOT EXISTS app_session (
          key TEXT PRIMARY KEY,
          value TEXT NOT NULL
        )
      ''');
      await db.insert(
        'app_session',
        {'key': key, 'value': value},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {}
  }

  Future<String?> getSessionValue(String key) async {
    try {
      final db = await database;
      final res = await db.query(
        'app_session',
        where: 'key = ?',
        whereArgs: [key],
      );
      if (res.isNotEmpty) {
        return res.first['value'] as String?;
      }
    } catch (_) {}
    return null;
  }

  Future<void> deleteSessionValue(String key) async {
    try {
      final db = await database;
      await db.delete(
        'app_session',
        where: 'key = ?',
        whereArgs: [key],
      );
    } catch (_) {}
  }

  // --- Offline Map Tile Cache Operations ---
  Future<void> saveMapTile(int z, int x, int y, Uint8List bytes) async {
    try {
      final db = await database;
      final key = '${z}_${x}_$y';
      await db.insert(
        'cached_map_tiles',
        {
          'tile_key': key,
          'z': z,
          'x': x,
          'y': y,
          'bytes': bytes,
          'cached_at': DateTime.now().toUtc().toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {}
  }

  Future<Uint8List?> getMapTile(int z, int x, int y) async {
    try {
      final db = await database;
      final key = '${z}_${x}_$y';
      final rows = await db.query(
        'cached_map_tiles',
        columns: ['bytes'],
        where: 'tile_key = ?',
        whereArgs: [key],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        final raw = rows.first['bytes'];
        if (raw is Uint8List) return raw;
        if (raw is List<int>) return Uint8List.fromList(raw);
      }
    } catch (_) {}
    return null;
  }

  // --- Downloaded Offline Routes Operations ---
  Future<void> saveDownloadedRouteMetadata({
    required String routeId,
    required String originName,
    required String destName,
    required String overallRiskLevel,
    required double totalDistanceMeters,
    required int tileCount,
  }) async {
    final db = await database;
    await db.insert(
      'downloaded_routes',
      {
        'route_id': routeId,
        'origin_name': originName,
        'dest_name': destName,
        'overall_risk_level': overallRiskLevel,
        'total_distance_meters': totalDistanceMeters,
        'tile_count': tileCount,
        'downloaded_at': DateTime.now().toUtc().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Map<String, dynamic>>> getDownloadedRoutes() async {
    try {
      final db = await database;
      return await db.query(
        'downloaded_routes',
        orderBy: 'downloaded_at DESC',
      );
    } catch (_) {
      return [];
    }
  }

  Future<bool> isRouteDownloaded(String routeId) async {
    try {
      final db = await database;
      final rows = await db.query(
        'downloaded_routes',
        columns: ['route_id'],
        where: 'route_id = ?',
        whereArgs: [routeId],
        limit: 1,
      );
      return rows.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<void> deleteDownloadedRoute(String routeId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('downloaded_routes', where: 'route_id = ?', whereArgs: [routeId]);
      await txn.delete('cached_routes', where: 'route_id = ?', whereArgs: [routeId]);
      await txn.delete('cached_safety', where: 'route_id = ?', whereArgs: [routeId]);
    });
  }
}
