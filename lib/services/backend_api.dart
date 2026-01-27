import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

class BackendApi {
  // Cloud Run base URL (no trailing slash)
  static const String baseUrl =
      'https://dosadriver-api-1056710019958.me-central1.run.app';

  Future<Map<String, dynamic>> get(String path) async {
    final token = await FirebaseAuth.instance.currentUser!.getIdToken();
    final uri = Uri.parse('$baseUrl$path');

    final res = await http.get(
      uri,
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      },
    );

    final body = res.body.isEmpty ? '{}' : res.body;
    final jsonMap = jsonDecode(body) as Map<String, dynamic>;

    if (res.statusCode >= 400) {
      throw Exception(jsonMap['message'] ?? 'HTTP ${res.statusCode}');
    }
    return jsonMap;
  }

  Future<Map<String, dynamic>> post(String path, {Map<String, dynamic>? body}) async {
    final token = await FirebaseAuth.instance.currentUser!.getIdToken();
    final uri = Uri.parse('$baseUrl$path');

    final res = await http.post(
      uri,
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      },
      body: jsonEncode(body ?? {}),
    );

    final text = res.body.isEmpty ? '{}' : res.body;
    final jsonMap = jsonDecode(text) as Map<String, dynamic>;

    if (res.statusCode >= 400) {
      throw Exception(jsonMap['message'] ?? 'HTTP ${res.statusCode}');
    }
    return jsonMap;
  }
}
