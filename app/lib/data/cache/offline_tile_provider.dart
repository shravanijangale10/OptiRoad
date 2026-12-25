import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:app/data/cache/database_helper.dart';

/// TileProvider that reads OSM tiles from SQLite cache first, falling back to
/// network and persisting fetched tiles into SQLite for offline access.
class OfflineCachedTileProvider extends TileProvider {
  final DatabaseHelper databaseHelper;
  final http.Client? httpClient;

  OfflineCachedTileProvider({
    DatabaseHelper? databaseHelper,
    this.httpClient,
  }) : databaseHelper = databaseHelper ?? DatabaseHelper.instance;

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    return _SqliteCachedTileImage(
      coordinates: coordinates,
      url: getTileUrl(coordinates, options),
      databaseHelper: databaseHelper,
      httpClient: httpClient,
    );
  }

  /// Compute OSM tile (x, y) for a given lat/lng and zoom level.
  static math.Point<int> latLngToTile(double lat, double lng, int zoom) {
    final n = math.pow(2, zoom).toDouble();
    final x = ((lng + 180.0) / 360.0 * n).floor().clamp(0, n.toInt() - 1);
    final latRad = lat * math.pi / 180.0;
    final y = ((1.0 - math.log(math.tan(latRad) + 1.0 / math.cos(latRad)) / math.pi) / 2.0 * n)
        .floor()
        .clamp(0, n.toInt() - 1);
    return math.Point<int>(x, y);
  }

  /// Collect unique (z, x, y) tiles along a route polyline for zoom levels 10..13.
  static List<TileCoordinates> collectRouteTileCoordinates(
    List<LatLng> routeCoords, {
    int minZoom = 10,
    int maxZoom = 13,
    int maxTiles = 120,
  }) {
    if (routeCoords.isEmpty) return [];

    final seen = <String>{};
    final tiles = <TileCoordinates>[];

    // Sample up to 25 points evenly along the route
    final step = math.max(1, (routeCoords.length / 25).ceil());
    final sampled = <LatLng>[];
    for (int i = 0; i < routeCoords.length; i += step) {
      sampled.add(routeCoords[i]);
    }
    if (sampled.last != routeCoords.last) {
      sampled.add(routeCoords.last);
    }

    for (int z = minZoom; z <= maxZoom; z++) {
      for (final pt in sampled) {
        final t = latLngToTile(pt.latitude, pt.longitude, z);
        final key = '${z}_${t.x}_${t.y}';
        if (!seen.contains(key)) {
          seen.add(key);
          tiles.add(TileCoordinates(t.x, t.y, z));
          if (tiles.length >= maxTiles) return tiles;
        }
      }
    }
    return tiles;
  }

  /// Download and cache map tiles along a route into SQLite.
  /// Returns the number of tiles cached (including already-cached tiles).
  static Future<int> downloadRouteTiles(
    List<LatLng> routeCoords, {
    DatabaseHelper? databaseHelper,
    http.Client? client,
    void Function(int completed, int total)? onProgress,
  }) async {
    final db = databaseHelper ?? DatabaseHelper.instance;
    final httpCli = client ?? http.Client();
    final shouldCloseClient = client == null;

    final tiles = collectRouteTileCoordinates(routeCoords);
    int cachedCount = 0;

    try {
      for (int i = 0; i < tiles.length; i++) {
        final tile = tiles[i];
        final existing = await db.getMapTile(tile.z, tile.x, tile.y);
        if (existing != null && existing.isNotEmpty) {
          cachedCount++;
        } else {
          try {
            final uri = Uri.parse('https://tile.openstreetmap.org/${tile.z}/${tile.x}/${tile.y}.png');
            final resp = await httpCli.get(
              uri,
              headers: {'User-Agent': 'com.optiroad.app'},
            ).timeout(const Duration(seconds: 5));
            if (resp.statusCode == 200 && resp.bodyBytes.isNotEmpty) {
              await db.saveMapTile(tile.z, tile.x, tile.y, resp.bodyBytes);
              cachedCount++;
            }
          } catch (_) {
            // Skip failed tile gracefully without aborting download
          }
        }
        onProgress?.call(i + 1, tiles.length);
      }
    } finally {
      if (shouldCloseClient) {
        httpCli.close();
      }
    }

    return cachedCount;
  }
}

class _SqliteCachedTileImage extends ImageProvider<_SqliteCachedTileImage> {
  final TileCoordinates coordinates;
  final String url;
  final DatabaseHelper databaseHelper;
  final http.Client? httpClient;

  const _SqliteCachedTileImage({
    required this.coordinates,
    required this.url,
    required this.databaseHelper,
    this.httpClient,
  });

  @override
  Future<_SqliteCachedTileImage> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture<_SqliteCachedTileImage>(this);
  }

  @override
  ImageStreamCompleter loadImage(
    _SqliteCachedTileImage key,
    ImageDecoderCallback decode,
  ) {
    return MultiFrameImageStreamCompleter(
      codec: _loadAsync(key, decode),
      scale: 1.0,
      informationCollector: () => <DiagnosticsNode>[
        DiagnosticsProperty<ImageProvider>('Image provider', this),
        DiagnosticsProperty<TileCoordinates>('Tile', coordinates),
      ],
    );
  }

  Future<ui.Codec> _loadAsync(
    _SqliteCachedTileImage key,
    ImageDecoderCallback decode,
  ) async {
    // 1. Check SQLite cache first
    final cachedBytes = await databaseHelper.getMapTile(
      coordinates.z,
      coordinates.x,
      coordinates.y,
    );
    if (cachedBytes != null && cachedBytes.isNotEmpty) {
      final buffer = await ui.ImmutableBuffer.fromUint8List(cachedBytes);
      return decode(buffer);
    }

    // 2. Fallback to network and cache into SQLite
    final client = httpClient ?? http.Client();
    try {
      final response = await client
          .get(Uri.parse(url), headers: {'User-Agent': 'com.optiroad.app'})
          .timeout(const Duration(seconds: 8));
      if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
        await databaseHelper.saveMapTile(
          coordinates.z,
          coordinates.x,
          coordinates.y,
          response.bodyBytes,
        );
        final buffer = await ui.ImmutableBuffer.fromUint8List(response.bodyBytes);
        return decode(buffer);
      }
      throw Exception('HTTP ${response.statusCode} loading tile $url');
    } finally {
      if (httpClient == null) {
        client.close();
      }
    }
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _SqliteCachedTileImage &&
          other.coordinates == coordinates &&
          other.url == url;

  @override
  int get hashCode => Object.hash(coordinates, url);
}

