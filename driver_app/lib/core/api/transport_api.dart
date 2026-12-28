import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

const apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'http://localhost:3000',
);

class TransportApi {
  TransportApi(this.baseUrl);

  final String baseUrl;
  String? token;

  Map<String, String> get _headers => {
    if (token != null) 'Authorization': 'Bearer $token',
  };

  Future<Map<String, dynamic>> login(String email, String password) async {
    final response = await http.post(
      Uri.parse('$baseUrl/auth/login'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'email': email, 'password': password}),
    );
    return Map<String, dynamic>.from(_decode(response)['data'] as Map);
  }

  Future<List<Map<String, dynamic>>> attendance() async {
    final response = await http.get(
      Uri.parse('$baseUrl/attendance'),
      headers: _headers,
    );
    return List<Map<String, dynamic>>.from(_decode(response)['data'] as List);
  }

  Future<List<Map<String, dynamic>>> adminAttendance() async {
    final response = await http.get(
      Uri.parse('$baseUrl/admin/attendance'),
      headers: _headers,
    );
    return List<Map<String, dynamic>>.from(_decode(response)['data'] as List);
  }

  Future<void> markAttendance(String event) async {
    final response = await http.post(
      Uri.parse('$baseUrl/attendance'),
      headers: {..._headers, 'Content-Type': 'application/json'},
      body: jsonEncode({'event': event}),
    );
    _decode(response);
  }

  Future<List<Map<String, dynamic>>> reports({bool admin = false}) async {
    final endpoint = admin ? '/admin/reports' : '/reports';
    final response = await http.get(
      Uri.parse('$baseUrl$endpoint'),
      headers: _headers,
    );
    return List<Map<String, dynamic>>.from(_decode(response)['data'] as List);
  }

  Future<void> submitReport({
    required String category,
    required String title,
    required String details,
    String? audioPath,
  }) async {
    final request = http.MultipartRequest('POST', Uri.parse('$baseUrl/reports'))
      ..headers.addAll(_headers)
      ..fields.addAll({
        'category': category,
        'title': title,
        'details': details,
      });
    if (audioPath != null) {
      request.files.add(
        await http.MultipartFile.fromPath(
          'audio',
          audioPath,
          contentType: MediaType('audio', 'mp4'),
        ),
      );
    }
    final response = await http.Response.fromStream(await request.send());
    _decode(response);
  }

  Future<void> reviewReport(
    String id, {
    required String status,
    String? note,
  }) async {
    final response = await http.patch(
      Uri.parse('$baseUrl/admin/reports/$id/review'),
      headers: {..._headers, 'Content-Type': 'application/json'},
      body: jsonEncode({'status': status, 'admin_note': note}),
    );
    _decode(response);
  }

  Future<String> audioUrl(String id) async {
    final response = await http.get(
      Uri.parse('$baseUrl/admin/reports/$id/audio'),
      headers: _headers,
    );
    return _decode(response)['url'] as String;
  }

  Map<String, dynamic> _decode(http.Response response) {
    final dynamic decoded = response.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = decoded is Map ? decoded['error'] : null;
      throw Exception(message ?? 'Request failed (${response.statusCode})');
    }
    return {'data': decoded};
  }
}
