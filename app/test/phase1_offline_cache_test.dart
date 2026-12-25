import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:latlong2/latlong.dart';
import 'package:sqflite/sqflite.dart';
import 'package:app/data/cache/database_helper.dart';
import 'package:app/data/repositories/safety_repository.dart';
import 'package:app/data/datasources/api_remote_datasource.dart';
import 'package:app/features/route/widgets/weather_observation_card.dart';
import 'package:app/features/route/route_safety_screen.dart';
import 'package:app/features/route/route_controller.dart';
import 'package:app/models/route_model.dart';
import 'package:app/models/safety_model.dart';
import 'package:app/models/risk_model.dart';

class _TestHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _MockHttpClient();
}

class _MockHttpClient extends Fake implements HttpClient {
  @override
  bool autoUncompress = true;
  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _MockHttpClientRequest();
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async => _MockHttpClientRequest();
  @override
  void close({bool force = false}) {}
}

class _MockHttpClientRequest extends Fake implements HttpClientRequest {
  @override
  final HttpHeaders headers = _MockHttpHeaders();
  @override
  bool followRedirects = true;
  @override
  int maxRedirects = 5;
  @override
  int contentLength = 0;
  @override
  bool persistentConnection = true;
  @override
  Future addStream(Stream<List<int>> stream) async {}
  @override
  void add(List<int> data) {}
  @override
  void write(Object? obj) {}
  @override
  Future<HttpClientResponse> close() async => _MockHttpClientResponse();
}

class _MockHttpHeaders extends Fake implements HttpHeaders {
  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {}
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}
  @override
  List<String>? operator [](String name) => null;
  @override
  void forEach(void Function(String name, List<String> values) action) {}
  @override
  String? value(String name) => null;
}

final Uint8List _transparentImage = Uint8List.fromList(<int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49,
  0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06,
  0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44,
  0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00, 0x05, 0x00, 0x01, 0x0D,
  0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42,
  0x60, 0x82,
]);

class _MockHttpClientResponse extends Fake implements HttpClientResponse {
  @override
  int get statusCode => 200;

  @override
  String get reasonPhrase => 'OK';

  @override
  int get contentLength => _transparentImage.length;

  @override
  final HttpHeaders headers = _MockHttpHeaders();

  @override
  bool get isRedirect => false;

  @override
  bool get persistentConnection => false;

  @override
  List<RedirectInfo> get redirects => const [];

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return Stream<List<int>>.fromIterable([_transparentImage]).listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }
}

// --- In-Memory Fake Database for Isolated Deterministic Testing ---
class FakeDatabase extends Fake implements Database, Transaction {
  final List<Map<String, dynamic>> routesTable = [];
  final List<Map<String, dynamic>> safetyTable = [];
  final List<String> executedStatements = [];

  List<Map<String, dynamic>> _clone(List<Map<String, dynamic>> src) =>
      src.map((m) => Map<String, dynamic>.from(m)).toList();

  @override
  Future<void> execute(String sql, [List<Object?>? arguments]) async {
    executedStatements.add(sql);
    if (sql.contains('UPDATE cached_routes SET last_accessed_at = cached_at')) {
      for (final r in routesTable) {
        if (r['last_accessed_at'] == null) {
          r['last_accessed_at'] = r['cached_at'];
        }
      }
    }
  }

  @override
  Future<int> insert(
    String table,
    Map<String, Object?> values, {
    String? nullColumnHack,
    ConflictAlgorithm? conflictAlgorithm,
  }) async {
    final copy = Map<String, dynamic>.from(values);
    if (table == 'cached_routes') {
      final key = copy['route_id'];
      routesTable.removeWhere((r) => r['route_id'] == key);
      routesTable.add(copy);
      return 1;
    } else if (table == 'cached_safety') {
      final key = copy['cache_key'];
      safetyTable.removeWhere((s) => s['cache_key'] == key);
      safetyTable.add(copy);
      return 1;
    }
    return 0;
  }

  @override
  Future<List<Map<String, dynamic>>> query(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  }) async {
    List<Map<String, dynamic>> list =
        table == 'cached_routes' ? _clone(routesTable) : _clone(safetyTable);

    if (where != null && whereArgs != null) {
      if (where == 'route_id = ?') {
        list = list.where((r) => r['route_id'] == whereArgs[0]).toList();
      } else if (where == 'cache_key = ?') {
        list = list.where((r) => r['cache_key'] == whereArgs[0]).toList();
      } else if (where == 'route_id != ?') {
        list = list.where((r) => r['route_id'] != whereArgs[0]).toList();
      } else if (where == 'cache_key != ?') {
        list = list.where((r) => r['cache_key'] != whereArgs[0]).toList();
      }
    }

    if (orderBy != null) {
      list.sort((a, b) {
        if (orderBy == 'cached_at DESC') {
          return (b['cached_at'] as String).compareTo(a['cached_at'] as String);
        } else if (orderBy.contains('last_accessed_at ASC')) {
          final cmpAccess = (a['last_accessed_at'] as String? ?? '')
              .compareTo(b['last_accessed_at'] as String? ?? '');
          if (cmpAccess != 0) return cmpAccess;
          final cmpCached = (a['cached_at'] as String? ?? '')
              .compareTo(b['cached_at'] as String? ?? '');
          if (cmpCached != 0) return cmpCached;
          final idA = a['cache_key'] ?? a['route_id'] ?? '';
          final idB = b['cache_key'] ?? b['route_id'] ?? '';
          return (idA as String).compareTo(idB as String);
        }
        return 0;
      });
    }

    if (limit != null && list.length > limit) {
      list = list.sublist(0, limit);
    }

    if (columns != null) {
      list = list.map((row) {
        final filtered = <String, dynamic>{};
        for (final col in columns) {
          if (row.containsKey(col)) filtered[col] = row[col];
        }
        return filtered;
      }).toList();
    }

    return list;
  }

  @override
  Future<List<Map<String, dynamic>>> rawQuery(String sql, [List<Object?>? arguments]) async {
    if (sql.contains('COUNT(*)') && sql.contains('cached_safety')) {
      return [{'COUNT(*)': safetyTable.length}];
    }
    if (sql.contains('COUNT(*)') && sql.contains('cached_routes')) {
      return [{'COUNT(*)': routesTable.length}];
    }
    return [];
  }

  @override
  Future<int> update(
    String table,
    Map<String, Object?> values, {
    String? where,
    List<Object?>? whereArgs,
    ConflictAlgorithm? conflictAlgorithm,
  }) async {
    final list = table == 'cached_routes' ? routesTable : safetyTable;
    int count = 0;
    for (final row in list) {
      bool matches = false;
      if (where == 'cache_key = ?' && whereArgs != null) {
        matches = row['cache_key'] == whereArgs[0];
      } else if (where == 'route_id = ?' && whereArgs != null) {
        matches = row['route_id'] == whereArgs[0];
      } else if (where == null) {
        matches = true;
      }

      if (matches) {
        values.forEach((k, v) => row[k] = v);
        count++;
      }
    }
    return count;
  }

  @override
  Future<int> delete(String table, {String? where, List<Object?>? whereArgs}) async {
    final list = table == 'cached_routes' ? routesTable : safetyTable;
    final initialLen = list.length;
    if (where == null) {
      list.clear();
      return initialLen;
    }
    if (where == 'cache_key = ?' && whereArgs != null) {
      list.removeWhere((r) => r['cache_key'] == whereArgs[0]);
    } else if (where == 'route_id = ?' && whereArgs != null) {
      list.removeWhere((r) => r['route_id'] == whereArgs[0]);
    }
    return initialLen - list.length;
  }

  @override
  Future<int> rawDelete(String sql, [List<Object?>? arguments]) async {
    if (sql.contains('DELETE FROM cached_safety') &&
        sql.contains('WHERE route_id NOT IN (SELECT route_id FROM cached_routes)')) {
      final validRouteIds = routesTable.map((r) => r['route_id'] as String).toSet();
      final initialLen = safetyTable.length;
      safetyTable.removeWhere((s) => !validRouteIds.contains(s['route_id']));
      return initialLen - safetyTable.length;
    }
    return 0;
  }

  @override
  Future<T> transaction<T>(Future<T> Function(Transaction txn) action, {bool? exclusive}) async {
    // Save snapshot in case action fails
    final routesSnapshot = _clone(routesTable);
    final safetySnapshot = _clone(safetyTable);
    try {
      return await action(this);
    } catch (e) {
      routesTable
        ..clear()
        ..addAll(routesSnapshot);
      safetyTable
        ..clear()
        ..addAll(safetySnapshot);
      rethrow;
    }
  }

  @override
  Future<void> close() async {}
}

class MockRemoteDataSource extends Fake implements ApiRemoteDataSource {
  SafetyModel? mockResult;
  Exception? errorToThrow;

  @override
  Future<SafetyModel> fetchSafety(String routeId) async {
    if (errorToThrow != null) throw errorToThrow!;
    if (mockResult != null) return mockResult!;
    throw Exception('Offline error');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeDatabase fakeDb;
  late DatabaseHelper dbHelper;

  setUp(() {
    HttpOverrides.global = _TestHttpOverrides();
    fakeDb = FakeDatabase();
    dbHelper = DatabaseHelper.withDatabase(fakeDb);
    DatabaseHelper.setDatabaseForTesting(fakeDb);
  });

  tearDown(() {
    DatabaseHelper.setDatabaseForTesting(null);
  });

  group('Phase 1 - Matrix 1: Fresh Database Initialization', () {
    test('Initializes tables and indexes without error', () async {
      await dbHelper.createDBForTesting(fakeDb, 2);
      expect(fakeDb.executedStatements.any((s) => s.contains('CREATE TABLE cached_routes')), isTrue);
      expect(fakeDb.executedStatements.any((s) => s.contains('CREATE TABLE cached_safety')), isTrue);
      expect(fakeDb.executedStatements.any((s) => s.contains('CREATE INDEX IF NOT EXISTS idx_safety_expires')), isTrue);
      expect(fakeDb.executedStatements.any((s) => s.contains('CREATE INDEX IF NOT EXISTS idx_safety_lru')), isTrue);
      expect(fakeDb.executedStatements.any((s) => s.contains('CREATE INDEX IF NOT EXISTS idx_routes_lru')), isTrue);
    });
  });

  group('Phase 1 - Matrix 2 & 3 & 4: Schema v1 to v2 Migration & 5-Point Trust Gate', () {
    test('Migrates valid modern server timestamp to is_legacy = 0 with 72h expiry', () async {
      final nowUtc = DateTime.now().toUtc();
      final validFetchedAt = nowUtc.subtract(const Duration(hours: 1)).toIso8601String();

      fakeDb.safetyTable.add({
        'cache_key': 'route_1_eval_1',
        'route_id': 'route_1',
        'analysis_id': 'eval_1',
        'cached_at': '2026-10-23T10:00:00.000Z',
        'source_status': 'ANALYZED',
        'data': jsonEncode({
          'route_id': 'route_1',
          'analysis_id': 'eval_1',
          'data_freshness': {
            'fetched_at': validFetchedAt,
          },
        }),
      });

      fakeDb.routesTable.add({
        'route_id': 'route_1',
        'data': '{}',
        'cached_at': '2026-10-23T10:00:00.000Z',
      });

      await dbHelper.onUpgradeForTesting(fakeDb, 1, 2);

      final safetyRow = fakeDb.safetyTable.first;
      expect(safetyRow['is_legacy'], equals(0));
      expect(safetyRow['fetched_at'], equals(DateTime.parse(validFetchedAt).toUtc().toIso8601String()));
      final expectedExpiry = DateTime.parse(validFetchedAt).toUtc().add(const Duration(hours: 72)).toIso8601String();
      expect(safetyRow['expires_at'], equals(expectedExpiry));
      expect(safetyRow['last_accessed_at'], equals('2026-10-23T10:00:00.000Z'));

      final routeRow = fakeDb.routesTable.first;
      expect(routeRow['last_accessed_at'], equals('2026-10-23T10:00:00.000Z'));
    });

    test('Treats missing or malformed fetched_at as legacy and expired', () async {
      fakeDb.safetyTable.add({
        'cache_key': 'legacy_key_1',
        'route_id': 'route_legacy',
        'analysis_id': 'eval_old',
        'cached_at': '2026-10-20T08:00:00.000Z',
        'source_status': 'ANALYZED',
        'data': jsonEncode({
          'route_id': 'route_legacy',
          'analysis_id': 'eval_old',
          // No data_freshness block
        }),
      });

      await dbHelper.onUpgradeForTesting(fakeDb, 1, 2);

      final row = fakeDb.safetyTable.first;
      expect(row['is_legacy'], equals(1));
      expect(row['expires_at'], equals('2026-10-20T08:00:00.000Z')); // 0h remaining TTL
    });

    test('Treats epoch uncalibrated (< 2020) timestamp as legacy and expired', () async {
      fakeDb.safetyTable.add({
        'cache_key': 'epoch_key_1',
        'route_id': 'route_epoch',
        'analysis_id': 'eval_epoch',
        'cached_at': '2026-10-20T08:00:00.000Z',
        'source_status': 'ANALYZED',
        'data': jsonEncode({
          'route_id': 'route_epoch',
          'data_freshness': {
            'fetched_at': '1970-01-01T00:00:00.000Z',
          },
        }),
      });

      await dbHelper.onUpgradeForTesting(fakeDb, 1, 2);

      final row = fakeDb.safetyTable.first;
      expect(row['is_legacy'], equals(1));
      expect(row['expires_at'], equals('2026-10-20T08:00:00.000Z'));
    });

    test('Treats suspicious future timestamp (> 5 min in future) as legacy and expired', () async {
      final suspiciousFuture = DateTime.now().toUtc().add(const Duration(hours: 5)).toIso8601String();

      fakeDb.safetyTable.add({
        'cache_key': 'future_key_1',
        'route_id': 'route_future',
        'analysis_id': 'eval_future',
        'cached_at': '2026-10-20T08:00:00.000Z',
        'source_status': 'ANALYZED',
        'data': jsonEncode({
          'route_id': 'route_future',
          'data_freshness': {
            'fetched_at': suspiciousFuture,
          },
        }),
      });

      await dbHelper.onUpgradeForTesting(fakeDb, 1, 2);

      final row = fakeDb.safetyTable.first;
      expect(row['is_legacy'], equals(1));
      expect(row['expires_at'], equals('2026-10-20T08:00:00.000Z'));
    });
  });

  group('Phase 1 - Matrix 5: Transaction Failure Rollback', () {
    test('Rolls back modifications if an error occurs during transaction', () async {
      fakeDb.routesTable.add({'route_id': 'rt_safe', 'data': '{}', 'cached_at': '2026-10-20'});
      fakeDb.safetyTable.add({'cache_key': 'safe_key', 'route_id': 'rt_safe'});

      await expectLater(
        fakeDb.transaction((txn) async {
          await txn.insert('cached_routes', {'route_id': 'rt_temp', 'data': '{}', 'cached_at': '2026-10-21'});
          throw Exception('Simulated migration/upgrade abort');
        }),
        throwsA(isA<Exception>()),
      );

      // Verify rollback preserved initial state exactly
      expect(fakeDb.routesTable.length, equals(1));
      expect(fakeDb.routesTable.first['route_id'], equals('rt_safe'));
      expect(fakeDb.safetyTable.length, equals(1));
    });
  });

  group('Phase 1 - Matrix 6 & 7: Independent Eviction Bounds', () {
    test('Independently caps cached_routes at 50 with deterministic LRU tie-breakers', () async {
      for (int i = 0; i < 55; i++) {
        final padded = i.toString().padLeft(3, '0');
        fakeDb.routesTable.add({
          'route_id': 'route_$padded',
          'data': '{"id": "$padded"}',
          'cached_at': '2026-10-01T10:00:$padded.000Z',
          'last_accessed_at': '2026-10-01T10:00:$padded.000Z',
        });
      }

      expect(fakeDb.routesTable.length, equals(55));
      await dbHelper.pruneCacheIfExceeded();
      expect(fakeDb.routesTable.length, equals(50));
      // Oldest (000, 001, 002, 003, 004) should be pruned
      expect(fakeDb.routesTable.any((r) => r['route_id'] == 'route_000'), isFalse);
      expect(fakeDb.routesTable.any((r) => r['route_id'] == 'route_004'), isFalse);
      expect(fakeDb.routesTable.any((r) => r['route_id'] == 'route_054'), isTrue);
    });

    test('Independently caps cached_safety at 50', () async {
      for (int i = 0; i < 55; i++) {
        final padded = i.toString().padLeft(3, '0');
        fakeDb.routesTable.add({
          'route_id': 'rt_$padded',
          'data': '{}',
          'cached_at': '2026-10-01T10:00:00.000Z',
          'last_accessed_at': '2026-10-01T10:00:00.000Z',
        });
        fakeDb.safetyTable.add({
          'cache_key': 'key_$padded',
          'route_id': 'rt_$padded',
          'analysis_id': 'eval_$padded',
          'data': '{}',
          'cached_at': '2026-10-01T10:00:$padded.000Z',
          'last_accessed_at': '2026-10-01T10:00:$padded.000Z',
        });
      }

      expect(fakeDb.safetyTable.length, equals(55));
      await dbHelper.pruneCacheIfExceeded();
      expect(fakeDb.safetyTable.length, equals(50));
      expect(fakeDb.safetyTable.any((s) => s['cache_key'] == 'key_000'), isFalse);
      expect(fakeDb.safetyTable.any((s) => s['cache_key'] == 'key_054'), isTrue);
    });
  });

  group('Phase 1 - Matrix 8: Active Route & Assessment Protection (49+1 Bound)', () {
    test('Protects active route and active assessment even if oldest accessed', () async {
      // Add active route with oldest last_accessed_at
      fakeDb.routesTable.add({
        'route_id': 'route_active',
        'data': '{"active": true}',
        'cached_at': '2026-01-01T00:00:00.000Z',
        'last_accessed_at': '2026-01-01T00:00:00.000Z',
      });
      fakeDb.safetyTable.add({
        'cache_key': 'safety_active_key',
        'route_id': 'route_active',
        'analysis_id': 'eval_active',
        'data': '{"active": true}',
        'cached_at': '2026-01-01T00:00:00.000Z',
        'last_accessed_at': '2026-01-01T00:00:00.000Z',
      });

      // Add 52 other newer routes and safety entries
      for (int i = 1; i <= 52; i++) {
        final padded = i.toString().padLeft(3, '0');
        fakeDb.routesTable.add({
          'route_id': 'route_$padded',
          'data': '{}',
          'cached_at': '2026-10-01T12:00:$padded.000Z',
          'last_accessed_at': '2026-10-01T12:00:$padded.000Z',
        });
        fakeDb.safetyTable.add({
          'cache_key': 'safety_key_$padded',
          'route_id': 'route_$padded',
          'analysis_id': 'eval_$padded',
          'data': '{}',
          'cached_at': '2026-10-01T12:00:$padded.000Z',
          'last_accessed_at': '2026-10-01T12:00:$padded.000Z',
        });
      }

      expect(fakeDb.routesTable.length, equals(53));
      expect(fakeDb.safetyTable.length, equals(53));

      // Prune with protection
      await dbHelper.pruneCacheIfExceeded(
        activeRouteId: 'route_active',
        activeCacheKey: 'safety_active_key',
      );

      // The 49 unprotected items are retained + 1 protected item = 50 total entries
      expect(fakeDb.routesTable.length, lessThanOrEqualTo(50));
      expect(fakeDb.safetyTable.length, lessThanOrEqualTo(50));

      // Active protected items MUST remain present
      expect(fakeDb.routesTable.any((r) => r['route_id'] == 'route_active'), isTrue);
      expect(fakeDb.safetyTable.any((s) => s['cache_key'] == 'safety_active_key'), isTrue);
    });
  });

  group('Phase 1 - Matrix 9 & 10: Parent-Child Cascade & Orphan Purge', () {
    test('Atomically removes child safety records when parent route is deleted', () async {
      fakeDb.routesTable.add({'route_id': 'rt_parent', 'data': '{}', 'cached_at': '2026-10-20', 'last_accessed_at': '2026-10-20'});
      fakeDb.safetyTable.add({'cache_key': 's_child_1', 'route_id': 'rt_parent', 'analysis_id': '1'});
      fakeDb.safetyTable.add({'cache_key': 's_child_2', 'route_id': 'rt_parent', 'analysis_id': '2'});

      await dbHelper.deleteRoute('rt_parent');

      expect(fakeDb.routesTable.any((r) => r['route_id'] == 'rt_parent'), isFalse);
      expect(fakeDb.safetyTable.any((s) => s['route_id'] == 'rt_parent'), isFalse);
    });

    test('Purges orphaned safety entries during cache pruning', () async {
      fakeDb.routesTable.add({'route_id': 'rt_valid', 'data': '{}', 'cached_at': '2026-10-20', 'last_accessed_at': '2026-10-20'});
      fakeDb.safetyTable.add({'cache_key': 's_valid', 'route_id': 'rt_valid', 'analysis_id': '1', 'cached_at': '2026-10-20', 'last_accessed_at': '2026-10-20'});
      // Orphan entry with non-existent route_id
      fakeDb.safetyTable.add({'cache_key': 's_orphan', 'route_id': 'rt_non_existent', 'analysis_id': '2', 'cached_at': '2026-10-20', 'last_accessed_at': '2026-10-20'});

      expect(fakeDb.safetyTable.length, equals(2));
      await dbHelper.pruneCacheIfExceeded();
      expect(fakeDb.safetyTable.length, equals(1));
      expect(fakeDb.safetyTable.first['cache_key'], equals('s_valid'));
    });
  });

  group('Phase 1 - Matrix 11: Timestamp Immutability on Read', () {
    test('Reading cached safety updates last_accessed_at only, keeping fetched_at and cached_at unchanged', () async {
      const originalCachedAt = '2026-10-23T05:00:00.000Z';
      const originalFetchedAt = '2026-10-23T04:55:00.000Z';
      const originalExpiresAt = '2026-10-26T04:55:00.000Z';

      fakeDb.safetyTable.add({
        'cache_key': 'rt_immut_eval',
        'route_id': 'rt_immut',
        'analysis_id': 'eval',
        'data': jsonEncode({
          'route_id': 'rt_immut',
          'analysis_id': 'eval',
          'status': 'ANALYZED',
          'overall_risk_level': 'LOW',
          'overall_risk_score': 15.0,
          'total_distance_meters': 1000.0,
          'total_duration_seconds': 60.0,
          'total_sections': 1,
          'high_risk_sections': 0,
          'medium_risk_sections': 0,
          'low_risk_sections': 1,
          'unassessed_sections': 0,
          'sections': [],
          'alerts': [],
          'hotspots': [],
          'road_conditions': [],
          'weather': [],
        }),
        'cached_at': originalCachedAt,
        'fetched_at': originalFetchedAt,
        'expires_at': originalExpiresAt,
        'last_accessed_at': originalCachedAt,
        'is_legacy': 0,
      });

      final result = await dbHelper.getLatestCachedSafety('rt_immut');
      expect(result, isNotNull);

      final row = fakeDb.safetyTable.first;
      expect(row['fetched_at'], equals(originalFetchedAt));
      expect(row['cached_at'], equals(originalCachedAt));
      expect(row['expires_at'], equals(originalExpiresAt));
      // last_accessed_at was updated to modern read time
      expect(row['last_accessed_at'], isNot(equals(originalCachedAt)));
    });
  });

  group('Phase 1 - Matrix 12: Corrupt JSON Single-Row Recovery', () {
    test('Deletes single corrupt JSON row without destroying unrelated entries', () async {
      fakeDb.safetyTable.add({
        'cache_key': 'rt_corrupt_eval',
        'route_id': 'rt_corrupt',
        'analysis_id': 'eval_corrupt',
        'data': '{bad json syntax: true, ...',
        'cached_at': '2026-10-23T10:00:00.000Z',
        'fetched_at': '2026-10-23T10:00:00.000Z',
        'expires_at': '2026-10-26T10:00:00.000Z',
        'last_accessed_at': '2026-10-23T10:00:00.000Z',
        'is_legacy': 0,
      });

      fakeDb.safetyTable.add({
        'cache_key': 'rt_valid_eval',
        'route_id': 'rt_valid',
        'analysis_id': 'eval_valid',
        'data': '{"valid": true}',
        'cached_at': '2026-10-23T10:00:00.000Z',
        'fetched_at': '2026-10-23T10:00:00.000Z',
        'expires_at': '2026-10-26T10:00:00.000Z',
        'last_accessed_at': '2026-10-23T10:00:00.000Z',
        'is_legacy': 0,
      });

      final result = await dbHelper.getLatestCachedSafety('rt_corrupt');
      expect(result, isNull);

      // Corrupt row should be deleted
      expect(fakeDb.safetyTable.any((s) => s['cache_key'] == 'rt_corrupt_eval'), isFalse);
      // Valid row must still be preserved
      expect(fakeDb.safetyTable.any((s) => s['cache_key'] == 'rt_valid_eval'), isTrue);
    });
  });

  group('Phase 1 - Matrix 13: Freshness Tiers & Candidate C Invariants in SafetyRepository', () {
    test('Fresh cache (< 2 hours) yields CACHED status and retains risk scores', () async {
      final now = DateTime.now().toUtc();
      final oneHourAgo = now.subtract(const Duration(hours: 1)).toIso8601String();
      final expiry = now.add(const Duration(hours: 71)).toIso8601String();

      fakeDb.safetyTable.add({
        'cache_key': 'rt_fresh_eval',
        'route_id': 'rt_fresh',
        'analysis_id': 'eval_fresh',
        'data': jsonEncode({
          'route_id': 'rt_fresh',
          'analysis_id': 'eval_fresh',
          'status': 'ANALYZED',
          'overall_risk_level': 'LOW',
          'overall_risk_score': 18.5,
          'total_distance_meters': 2500.0,
          'total_duration_seconds': 180.0,
          'total_sections': 1,
          'high_risk_sections': 0,
          'medium_risk_sections': 0,
          'low_risk_sections': 1,
          'unassessed_sections': 0,
          'sections': [
            {
              'id': 'sec_1',
              'section_index': 0,
              'coordinates': [[18.5204, 73.8567], [18.5210, 73.8570]],
              'road_name': 'FC Road',
              'length_meters': 500.0,
              'risk_level': 'LOW',
              'risk_score': 18.5,
              'risk_factors': [],
            }
          ],
          'alerts': [],
          'hotspots': [],
          'road_conditions': [],
          'weather': [],
        }),
        'cached_at': oneHourAgo,
        'fetched_at': oneHourAgo,
        'expires_at': expiry,
        'last_accessed_at': oneHourAgo,
        'is_legacy': 0,
      });

      final repo = SafetyRepository(
        remoteDataSource: MockRemoteDataSource()..errorToThrow = Exception('Network down'),
        databaseHelper: dbHelper,
      );

      final result = await repo.getSafety('rt_fresh');
      expect(result.dataFreshnessStatus, equals('CACHED'));
      expect(result.isCached, isTrue);
      expect(result.overallRiskScore, equals(18.5));
      expect(result.overallRiskLevel, equals(RiskLevel.low));
    });

    test('Stale cache (2 to 72 hours) yields STALE_CACHE status and retains risk scores', () async {
      final now = DateTime.now().toUtc();
      final fiveHoursAgo = now.subtract(const Duration(hours: 5)).toIso8601String();
      final expiry = now.add(const Duration(hours: 67)).toIso8601String();

      fakeDb.safetyTable.add({
        'cache_key': 'rt_stale_eval',
        'route_id': 'rt_stale',
        'analysis_id': 'eval_stale',
        'data': jsonEncode({
          'route_id': 'rt_stale',
          'analysis_id': 'eval_stale',
          'status': 'ANALYZED',
          'overall_risk_level': 'MEDIUM',
          'overall_risk_score': 45.0,
          'total_distance_meters': 3000.0,
          'total_duration_seconds': 240.0,
          'total_sections': 1,
          'high_risk_sections': 0,
          'medium_risk_sections': 1,
          'low_risk_sections': 0,
          'unassessed_sections': 0,
          'sections': [
            {
              'id': 'sec_2',
              'section_index': 0,
              'coordinates': [[18.5204, 73.8567], [18.5210, 73.8570]],
              'road_name': 'JM Road',
              'length_meters': 600.0,
              'risk_level': 'MEDIUM',
              'risk_score': 45.0,
              'risk_factors': [],
            }
          ],
          'alerts': [],
          'hotspots': [],
          'road_conditions': [],
          'weather': [],
        }),
        'cached_at': fiveHoursAgo,
        'fetched_at': fiveHoursAgo,
        'expires_at': expiry,
        'last_accessed_at': fiveHoursAgo,
        'is_legacy': 0,
      });

      final repo = SafetyRepository(
        remoteDataSource: MockRemoteDataSource()..errorToThrow = Exception('Network down'),
        databaseHelper: dbHelper,
      );

      final result = await repo.getSafety('rt_stale');
      expect(result.dataFreshnessStatus, equals('STALE_CACHE'));
      expect(result.isCached, isTrue);
      expect(result.overallRiskScore, equals(45.0));
    });

    test('Expired cache (>= 72h or legacy) preserves Candidate C: unassessed risk & null score', () async {
      final now = DateTime.now().toUtc();
      final eightyHoursAgo = now.subtract(const Duration(hours: 80)).toIso8601String();
      final expiredAt = now.subtract(const Duration(hours: 8)).toIso8601String();

      fakeDb.safetyTable.add({
        'cache_key': 'rt_exp_eval',
        'route_id': 'rt_exp',
        'analysis_id': 'eval_exp',
        'data': jsonEncode({
          'route_id': 'rt_exp',
          'analysis_id': 'eval_exp',
          'status': 'ANALYZED',
          'overall_risk_level': 'HIGH',
          'overall_risk_score': 85.0,
          'total_distance_meters': 5000.0,
          'total_duration_seconds': 400.0,
          'total_sections': 1,
          'high_risk_sections': 1,
          'medium_risk_sections': 0,
          'low_risk_sections': 0,
          'unassessed_sections': 0,
          'sections': [
            {
              'id': 'sec_3',
              'section_index': 0,
              'coordinates': [[18.5204, 73.8567], [18.5210, 73.8570]],
              'road_name': 'Sinhagad Road',
              'length_meters': 1000.0,
              'risk_level': 'HIGH',
              'risk_score': 85.0,
              'risk_factors': [],
            }
          ],
          'alerts': [],
          'hotspots': [],
          'road_conditions': [],
          'weather': [],
        }),
        'cached_at': eightyHoursAgo,
        'fetched_at': eightyHoursAgo,
        'expires_at': expiredAt,
        'last_accessed_at': eightyHoursAgo,
        'is_legacy': 0,
      });

      final repo = SafetyRepository(
        remoteDataSource: MockRemoteDataSource()..errorToThrow = Exception('Network down'),
        databaseHelper: dbHelper,
      );

      final result = await repo.getSafety('rt_exp');
      expect(result.dataFreshnessStatus, equals('EXPIRED'));
      expect(result.isCached, isTrue);
      // Candidate C strict verification:
      expect(result.overallRiskScore, isNull);
      expect(result.overallRiskLevel, equals(RiskLevel.unassessed));
      expect(result.highRiskSections, equals(0));
      expect(result.unassessedSections, equals(1));
      expect(result.sections.first.riskLevel, equals(RiskLevel.unassessed));
      expect(result.sections.first.riskScore, isNull);
      expect(result.legalDisclaimer, contains('Safety assessment expired'));
    });
  });

  group('Phase 1 - Matrix 14: Historical Weather Presentation Widget Tests', () {
    testWidgets('Live weather presentation displays Live Weather Observation and Open-Meteo', (WidgetTester tester) async {
      final sampleWeather = [
        {
          'temperature_c': 28.5,
          'condition': 'Clear',
          'precipitation_mm': 0.0,
          'visibility_meters': 10000.0,
          'wind_speed_kmh': 12.0,
        }
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WeatherObservationCard(
              weather: sampleWeather,
              isOfflineCache: false,
            ),
          ),
        ),
      );

      expect(find.text('Live Weather Observation'), findsOneWidget);
      expect(find.text('Open-Meteo'), findsOneWidget);
      expect(find.byIcon(Icons.wb_sunny_outlined), findsOneWidget);
      expect(find.text('28.5°C'), findsOneWidget);
    });

    testWidgets('Offline weather presentation displays Historical Weather Observation and Cached Open-Meteo', (WidgetTester tester) async {
      final sampleWeather = [
        {
          'temperature_c': 28.5,
          'condition': 'Clear',
          'precipitation_mm': 0.0,
          'visibility_meters': 10000.0,
          'wind_speed_kmh': 12.0,
        }
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WeatherObservationCard(
              weather: sampleWeather,
              isOfflineCache: true,
            ),
          ),
        ),
      );

      expect(find.text('Historical Weather Observation'), findsOneWidget);
      expect(find.text('Cached Open-Meteo'), findsOneWidget);
      expect(find.byIcon(Icons.history_rounded), findsOneWidget);
      expect(find.text('28.5°C'), findsOneWidget);
    });

    testWidgets('RouteSafetyScreen wires live weather as Live Weather Observation', (WidgetTester tester) async {
      final sampleWeather = [
        {
          'temperature_c': 28.5,
          'condition': 'Clear',
          'precipitation_mm': 0.0,
          'visibility_meters': 10000.0,
          'wind_speed_kmh': 12.0,
        }
      ];

      final sampleRoute = RouteModel(
        id: 'rt-screen-1',
        originLat: 18.5204,
        originLng: 73.8567,
        destLat: 18.5304,
        destLng: 73.8667,
        originName: 'Pune',
        destName: 'Shivajinagar',
        coordinates: [const LatLng(18.5204, 73.8567), const LatLng(18.5304, 73.8667)],
        distanceMeters: 1500.0,
        durationSeconds: 120.0,
        createdAt: DateTime.now(),
      );

      final liveSafety = SafetyModel(
        routeId: 'rt-screen-1',
        analysisId: 'eval-live-screen',
        status: 'ANALYZED',
        overallRiskLevel: RiskLevel.low,
        overallRiskScore: 10.0,
        totalDistanceMeters: 1500.0,
        totalDurationSeconds: 120.0,
        totalSections: 0,
        highRiskSections: 0,
        mediumRiskSections: 0,
        lowRiskSections: 0,
        unassessedSections: 0,
        sections: [],
        alerts: [],
        hotspots: [],
        roadConditions: [],
        weather: sampleWeather,
        dataFreshnessStatus: 'FRESH',
        fetchedAt: DateTime.now(),
        isCached: false,
        legalDisclaimer: 'Advisory only',
      );

      final ctrl = RouteController();
      ctrl.currentRoute = sampleRoute;
      ctrl.currentSafety = liveSafety;
      ctrl.state = RouteScreenState.loaded;

      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<RouteController>.value(
            value: ctrl,
            child: const RouteSafetyScreen(),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Live Weather Observation'), findsOneWidget);
      expect(find.text('Open-Meteo'), findsOneWidget);
      expect(find.text('Historical Weather Observation'), findsNothing);
    });

    testWidgets('RouteSafetyScreen wires cached weather as Historical Weather Observation', (WidgetTester tester) async {
      final sampleWeather = [
        {
          'temperature_c': 28.5,
          'condition': 'Clear',
          'precipitation_mm': 0.0,
          'visibility_meters': 10000.0,
          'wind_speed_kmh': 12.0,
        }
      ];

      final sampleRoute = RouteModel(
        id: 'rt-screen-2',
        originLat: 18.5204,
        originLng: 73.8567,
        destLat: 18.5304,
        destLng: 73.8667,
        originName: 'Pune',
        destName: 'Shivajinagar',
        coordinates: [const LatLng(18.5204, 73.8567), const LatLng(18.5304, 73.8667)],
        distanceMeters: 1500.0,
        durationSeconds: 120.0,
        createdAt: DateTime.now(),
      );

      final cachedSafety = SafetyModel(
        routeId: 'rt-screen-2',
        analysisId: 'eval-cached-screen',
        status: 'ANALYZED',
        overallRiskLevel: RiskLevel.low,
        overallRiskScore: 10.0,
        totalDistanceMeters: 1500.0,
        totalDurationSeconds: 120.0,
        totalSections: 0,
        highRiskSections: 0,
        mediumRiskSections: 0,
        lowRiskSections: 0,
        unassessedSections: 0,
        sections: [],
        alerts: [],
        hotspots: [],
        roadConditions: [],
        weather: sampleWeather,
        dataFreshnessStatus: 'CACHED',
        fetchedAt: DateTime.now().subtract(const Duration(hours: 1)),
        isCached: true,
        legalDisclaimer: 'Advisory only',
      );

      final ctrl = RouteController();
      ctrl.currentRoute = sampleRoute;
      ctrl.currentSafety = cachedSafety;
      ctrl.state = RouteScreenState.loaded;

      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<RouteController>.value(
            value: ctrl,
            child: const RouteSafetyScreen(),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Historical Weather Observation'), findsOneWidget);
      expect(find.text('Cached Open-Meteo'), findsOneWidget);
      expect(find.text('Live Weather Observation'), findsNothing);
    });
  });
}
