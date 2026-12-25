import 'dart:async';
import 'package:flutter/material.dart';
import 'package:app/data/datasources/api_remote_datasource.dart';

class LocationSearchController extends ChangeNotifier {
  final ApiRemoteDataSource remoteDataSource;

  LocationSearchController({ApiRemoteDataSource? remoteDataSource})
      : remoteDataSource = remoteDataSource ?? ApiRemoteDataSource();

  List<Map<String, dynamic>> results = [];
  bool isLoading = false;
  String? error;
  Timer? _debounce;
  int _activeRequestId = 0;
  String _lastQuery = '';

  String get lastQuery => _lastQuery;

  void onQueryChanged(String query) {
    _debounce?.cancel();
    final trimmed = query.trim();
    _lastQuery = trimmed;

    if (trimmed.length < 2) {
      _activeRequestId++;
      results = [];
      isLoading = false;
      error = null;
      notifyListeners();
      return;
    }

    // 400ms debounce
    _debounce = Timer(const Duration(milliseconds: 400), () {
      _executeSearch(trimmed);
    });
  }

  void retry() {
    if (_lastQuery.length >= 2) {
      _executeSearch(_lastQuery);
    }
  }

  Future<void> _executeSearch(String query) async {
    final requestId = ++_activeRequestId;
    isLoading = true;
    error = null;
    notifyListeners();

    try {
      final fetched = await remoteDataSource.searchLocations(query);
      // Discard stale or superseded responses
      if (requestId != _activeRequestId) return;

      results = fetched;
      if (results.isEmpty) {
        error = 'No locations found for "$query"';
      }
    } catch (e) {
      if (requestId != _activeRequestId) return;
      results = [];
      final errStr = e.toString();
      if (errStr.contains('504') || errStr.contains('timed out') || errStr.contains('Timeout')) {
        error = 'Location service timed out. Please tap retry.';
      } else {
        error = 'Search error: $errStr';
      }
    } finally {
      if (requestId == _activeRequestId) {
        isLoading = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }
}
