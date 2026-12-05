import 'dart:convert';
import 'dart:io';
import '../models/ad_policy.dart';
import '../utils/logger.dart';

class ApiService {
  static const String baseUrl = 'https://www.simtech.pe.kr';

  // 광고/공지 정책 조회
  Future<AdPolicyModel?> getAdPolicy() async {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client
          .getUrl(Uri.parse('$baseUrl/api/mydb/adpolicy'))
          .timeout(const Duration(seconds: 5));
      final response = await request.close().timeout(const Duration(seconds: 5));
      if (response.statusCode == 200) {
        final body = await response
            .transform(utf8.decoder)
            .join()
            .timeout(const Duration(seconds: 5));
        final decoded = jsonDecode(body);
        if (decoded is Map<String, dynamic>) {
          return AdPolicyModel.fromJson(decoded);
        }
      }
    } catch (e) {
      print('[ApiService] getAdPolicy error: $e');
    } finally {
      client.close(force: true);
    }
    return null;
  }
}
