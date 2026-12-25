import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:app/core/config/backend_config.dart';
import 'package:app/core/constants/api_constants.dart';
import 'package:app/models/route_model.dart';
import 'package:app/models/safety_model.dart';
import 'package:app/models/road_condition_model.dart';

class ApiException implements Exception {
  final String message;
  final int? statusCode;

  ApiException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class ApiRemoteDataSource {
  final http.Client client;

  ApiRemoteDataSource({http.Client? client}) : client = client ?? http.Client();

  Future<RouteModel> createRoute({
    required double originLat,
    required double originLng,
    required double destLat,
    required double destLng,
    String? originName,
    String? destName,
  }) async {
    final payload = {
      'origin_lat': originLat,
      'origin_lng': originLng,
      'dest_lat': destLat,
      'dest_lng': destLng,
      'origin_name': originName ?? 'Origin',
      'dest_name': destName ?? 'Destination',
    };

    final response = await BackendConfig.instance.executeWithFallback(
      (activeBaseUrl) => client.post(
        Uri.parse('$activeBaseUrl${ApiConstants.routes}'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(payload),
      ),
    );

    if (response.statusCode == 201) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return RouteModel.fromJson(data);
    } else {
      final error = _parseError(response.body);
      throw ApiException(error, statusCode: response.statusCode);
    }
  }

  Future<RouteModel> getRoute(String routeId) async {
    final response = await BackendConfig.instance.executeWithFallback(
      (activeBaseUrl) => client.get(
        Uri.parse('$activeBaseUrl${ApiConstants.routes}/$routeId'),
      ),
    );

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return RouteModel.fromJson(data);
    } else {
      final error = _parseError(response.body);
      throw ApiException(error, statusCode: response.statusCode);
    }
  }

  Future<String> triggerAnalysis(String routeId) async {
    final response = await BackendConfig.instance.executeWithFallback(
      (activeBaseUrl) => client.post(
        Uri.parse('$activeBaseUrl${ApiConstants.routes}/$routeId/analyze'),
      ),
    );

    if (response.statusCode == 202) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return data['id'] as String;
    } else {
      final error = _parseError(response.body);
      throw ApiException(error, statusCode: response.statusCode);
    }
  }

  Future<SafetyModel> fetchSafety(String routeId) async {
    final response = await BackendConfig.instance.executeWithFallback(
      (activeBaseUrl) => client.get(
        Uri.parse('$activeBaseUrl${ApiConstants.routes}/$routeId/safety'),
      ),
    );

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return SafetyModel.fromJson(data);
    } else {
      final error = _parseError(response.body);
      throw ApiException(error, statusCode: response.statusCode);
    }
  }

  Future<List<Map<String, dynamic>>> searchLocations(String query) async {
    final response = await BackendConfig.instance.executeWithFallback(
      (activeBaseUrl) => client.get(
        Uri.parse('$activeBaseUrl${ApiConstants.geocodingSearch}?q=${Uri.encodeComponent(query)}'),
      ),
    );

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final results = (data['results'] as List<dynamic>?) ?? [];
      return results.map((r) => r as Map<String, dynamic>).toList();
    } else {
      throw ApiException('Failed to search locations: ${response.statusCode}');
    }
  }

  Future<String?> reverseGeocode({
  required double latitude,
  required double longitude,
}) async {
  final uri = Uri.https(
    'nominatim.openstreetmap.org',
    '/reverse',
    {
      'format': 'jsonv2',
      'lat': latitude.toString(),
      'lon': longitude.toString(),
    },
  );

  final response = await client.get(
    uri,
    headers: {
      'User-Agent': 'OptiRoad-RoadSafetyApp/1.0',
      'Accept-Language': 'en',
    },
  );

  if (response.statusCode == 200) {
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return data['display_name'] as String?;
  }

  return null;
}

  Future<RoadConditionReportModel> submitRoadHazard({
    required double latitude,
    required double longitude,
    required String hazardType,
    required String severity,
    String? description,
    String? locationName,
    List<int>? photoBytes,
    String? photoFilename,
  }) async {
    http.MultipartRequest buildRequest(String activeBaseUrl) {
      final url = Uri.parse('$activeBaseUrl${ApiConstants.roadConditions}');
      final request = http.MultipartRequest('POST', url);
      request.fields['latitude'] = latitude.toString();
      request.fields['longitude'] = longitude.toString();
      request.fields['hazard_type'] = hazardType;
      request.fields['severity'] = severity;
      if (locationName != null && locationName.isNotEmpty) {
        request.fields['location_name'] = locationName;
      }
      if (description != null && description.isNotEmpty) {
        request.fields['description'] = description;
      }
      if (photoBytes != null && photoBytes.isNotEmpty) {
        final filename = photoFilename ?? 'hazard.jpg';
        request.files.add(http.MultipartFile.fromBytes(
          'photo',
          photoBytes,
          filename: filename,
        ));
      }
      return request;
    }

    http.Response response;
    try {
      final streamedResponse = await client.send(buildRequest(ApiConstants.baseUrl));
      response = await http.Response.fromStream(streamedResponse);
    } catch (e) {
      if (BackendConfig.instance.isLocalActive && BackendConfig.isConnectionFailure(e)) {
        BackendConfig.instance.switchToProduction();
        final streamedResponse = await client.send(buildRequest(ApiConstants.baseUrl));
        response = await http.Response.fromStream(streamedResponse);
      } else {
        rethrow;
      }
    }

    if (response.statusCode == 201) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return RoadConditionReportModel.fromJson(data);
    } else {
      final error = _parseError(response.body);
      throw ApiException(error, statusCode: response.statusCode);
    }
  }

  String _parseError(String body) {
    try {
      final parsed = jsonDecode(body);
      if (parsed is Map && parsed.containsKey('detail')) {
        return parsed['detail'].toString();
      }
    } catch (_) {}
    return 'Server communication error';
  }

  Future<Map<String, dynamic>> fetchAdminRiskSummary(String reviewerKey) async {
    final response = await BackendConfig.instance.executeWithFallback(
      (activeBaseUrl) => client.get(
        Uri.parse('$activeBaseUrl${ApiConstants.adminRiskSummary}'),
        headers: {'X-Reviewer-Key': reviewerKey},
      ),
    );

    if (response.statusCode == 200) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    } else {
      final error = _parseError(response.body);
      throw ApiException(error, statusCode: response.statusCode);
    }
  }

  Future<List<Map<String, dynamic>>> fetchAdminReports(String reviewerKey) async {
    final response = await BackendConfig.instance.executeWithFallback(
      (activeBaseUrl) => client.get(
        Uri.parse('$activeBaseUrl${ApiConstants.adminReports}'),
        headers: {'X-Reviewer-Key': reviewerKey},
      ),
    );

    if (response.statusCode == 200) {
      final list = jsonDecode(response.body) as List<dynamic>;
      return list.map((item) => item as Map<String, dynamic>).toList();
    } else {
      final error = _parseError(response.body);
      throw ApiException(error, statusCode: response.statusCode);
    }
  }

Future<List<Map<String, dynamic>>> fetchVerifiedReports(
  String reviewerKey,
) async {
  final response = await BackendConfig.instance.executeWithFallback(
    (activeBaseUrl) => client.get(
      Uri.parse('$activeBaseUrl${ApiConstants.adminReports}/verified'),
      headers: {'X-Reviewer-Key': reviewerKey},
    ),
  );

  if (response.statusCode == 200) {
    final list = jsonDecode(response.body) as List<dynamic>;
    return list.map((item) => item as Map<String, dynamic>).toList();
  } else {
    final error = _parseError(response.body);
    throw ApiException(error, statusCode: response.statusCode);
  }
}

Future<Map<String, dynamic>> resolveReport(
  String reportId,
  String reviewerKey,
) async {
  final response = await BackendConfig.instance.executeWithFallback(
    (activeBaseUrl) => client.patch(
      Uri.parse('$activeBaseUrl${ApiConstants.adminReports}/$reportId/resolve'),
      headers: {
        'X-Reviewer-Key': reviewerKey,
      },
    ),
  );

  if (response.statusCode == 200) {
    return jsonDecode(response.body) as Map<String, dynamic>;
  } else {
    final error = _parseError(response.body);
    throw ApiException(error, statusCode: response.statusCode);
  }
}

  Future<Map<String, dynamic>> updateReportVerification(
    String reportId,
    String status,
    String reviewerKey,
  ) async {
    final response = await BackendConfig.instance.executeWithFallback(
      (activeBaseUrl) => client.patch(
        Uri.parse('$activeBaseUrl${ApiConstants.adminReports}/$reportId/verification'),
        headers: {
          'Content-Type': 'application/json',
          'X-Reviewer-Key': reviewerKey,
        },
        body: jsonEncode({'status_update': status}),
      ),
    );

    if (response.statusCode == 200) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    } else {
      final error = _parseError(response.body);
      throw ApiException(error, statusCode: response.statusCode);
    }
  }
  
  Future<Map<String, dynamic>> uploadAdminCsv({
  required List<int> bytes,
  required String filename,
  required String reviewerKey,
}) async {
  http.MultipartRequest buildRequest(String activeBaseUrl) {
    final uploadUrl =
        '$activeBaseUrl${ApiConstants.apiV1}/admin/import-csv';

    print('CSV UPLOAD URL: $uploadUrl');

    final request = http.MultipartRequest(
      'POST',
      Uri.parse(uploadUrl),
    );

    request.headers['X-Reviewer-Key'] = reviewerKey;

    request.files.add(
      http.MultipartFile.fromBytes(
        'file',
        bytes,
        filename: filename,
      ),
    );

    return request;
  }

  http.Response response;

  try {
    final streamed = await client.send(
      buildRequest(ApiConstants.baseUrl),
    );

    response = await http.Response.fromStream(streamed);
  } catch (e) {
    if (BackendConfig.instance.isLocalActive &&
        BackendConfig.isConnectionFailure(e)) {
      BackendConfig.instance.switchToProduction();

      final streamed = await client.send(
        buildRequest(ApiConstants.baseUrl),
      );

      response = await http.Response.fromStream(streamed);
    } else {
      rethrow;
    }
  }

  print('CSV UPLOAD STATUS: ${response.statusCode}');
  print('CSV UPLOAD RESPONSE: ${response.body}');

  if (response.statusCode == 200) {
    final result = jsonDecode(response.body);
    return Map<String, dynamic>.from(result);
  }

  final error = _parseError(response.body);
  throw ApiException(error, statusCode: response.statusCode);
}
}