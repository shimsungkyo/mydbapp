import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import '../models/ad_policy.dart';
import '../utils/logger.dart';

class ApiService {
  static const String bannerUrl = 'https://api.simtech.pe.kr:8080';

  // 광고/공지 정책 조회
  Future<AdPolicyModel?> getAdPolicy() async {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 5);
    try {
      final info = await PackageInfo.fromPlatform();
      final osType = Platform.isIOS ? 'IOS' : 'AOS';

      final uri = Uri.parse('$bannerUrl/app/ad-policy').replace(
        queryParameters: {
          'app_id': info.packageName,
          'os_type': osType,
          'app_ver': info.version,
        },
      );
      final response = await http.get(uri).timeout(const Duration(seconds:3));
      if (response.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (decoded is Map<String, dynamic>) {
          final errCd = decoded['err_cd']?.toString();
          if (errCd != null && errCd != '00') {
            print('[ApiService] getAdPolicy failed: $errCd (${decoded['err_msg']})');
            return null;
          }

          if (decoded['data'] is Map<String, dynamic>) {
            print("simlog:$decoded['data']");
            return AdPolicyModel.fromJson(
              decoded['data'] as Map<String, dynamic>,
            );
          }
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
