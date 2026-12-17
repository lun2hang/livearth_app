import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:geocoding/geocoding.dart';
import '../l10n/app_lang.dart';

/// 逆地理编码服务：原生 CLGeocoder/Android Geocoder 优先，
/// 失败时自动降级到 Google Geocoding API 与 OpenStreetMap Nominatim（解决 iOS 模拟器常只显示经纬度的问题）
class LocationService {
  static const String _googleMapsApiKey = 'AIzaSyCNMKAegs37qzAcMuXZ0bxQ-rBrsBQicN8';

  static Dio _createMapsDio() {
    return Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 6),
      receiveTimeout: const Duration(seconds: 6),
      headers: {
        'X-Ios-Bundle-Identifier': 'com.example.livearthApp',
        'X-Android-Package': 'com.example.livearth_app',
      },
    ));
  }

  /// 将经纬度解析为「省/州 市 区」或城市名称；全链路失败才兜底返回经纬度
  static Future<String> resolveCityText(double lat, double lng) async {
    // 1. 优先尝试原生逆地理编码
    try {
      final placemarks = await placemarkFromCoordinates(lat, lng);
      if (placemarks.isNotEmpty) {
        final place = placemarks.first;
        final text = _joinParts([
          place.administrativeArea,
          place.locality,
          place.subLocality,
        ], fallback: place.country);
        if (text != null && text.isNotEmpty) {
          return text;
        }
      }
    } catch (e) {
      debugPrint('⚠️ [Location] 原生逆地理编码失败，尝试 Google Geocoding 降级: $e');
    }

    // 2. 降级尝试 Google Reverse Geocoding API
    try {
      final dio = _createMapsDio();
      final response = await dio.get(
        'https://maps.googleapis.com/maps/api/geocode/json',
        queryParameters: {
          'latlng': '$lat,$lng',
          'language': AppLang.isEnglish ? 'en' : 'zh-CN',
          'key': _googleMapsApiKey,
        },
      );

      if (response.data is Map && response.data['status'] == 'OK') {
        final results = response.data['results'] as List<dynamic>?;
        if (results != null && results.isNotEmpty) {
          final first = results.first as Map<String, dynamic>;
          final components = (first['address_components'] as List<dynamic>?) ?? [];

          String? province;
          String? city;
          String? district;
          String? country;

          for (final raw in components) {
            final comp = raw as Map<String, dynamic>;
            final types = (comp['types'] as List<dynamic>?)?.cast<String>() ?? [];
            final longName = comp['long_name'] as String?;
            if (longName == null || longName.isEmpty) continue;

            if (types.contains('administrative_area_level_1')) {
              province ??= longName;
            } else if (types.contains('locality')) {
              city ??= longName;
            } else if (types.contains('sublocality_level_1') ||
                types.contains('sublocality') ||
                types.contains('administrative_area_level_2')) {
              district ??= longName;
            } else if (types.contains('country')) {
              country ??= longName;
            }
          }

          final text = _joinParts([province, city, district], fallback: country ?? first['formatted_address'] as String?);
          if (text != null && text.isNotEmpty) {
            return text;
          }
        }
      } else {
        debugPrint('⚠️ [Location] Google Reverse Geocoding 状态异常: ${response.data}');
      }
    } catch (e) {
      debugPrint('⚠️ [Location] Google Reverse Geocoding 失败，尝试 Nominatim 降级: $e');
    }

    // 3. 再次降级尝试 OpenStreetMap Nominatim (无需 API Key)
    try {
      final dio = Dio(BaseOptions(
        connectTimeout: const Duration(seconds: 6),
        receiveTimeout: const Duration(seconds: 6),
        headers: {
          'User-Agent': 'LivearthApp/1.0',
          'Accept-Language': AppLang.isEnglish ? 'en' : 'zh-CN,en',
        },
      ));
      final response = await dio.get(
        'https://nominatim.openstreetmap.org/reverse',
        queryParameters: {
          'format': 'jsonv2',
          'lat': lat,
          'lon': lng,
        },
      );
      if (response.data is Map) {
        final addr = response.data['address'] as Map<String, dynamic>?;
        if (addr != null) {
          final province = (addr['state'] ?? addr['province'] ?? addr['region']) as String?;
          final city = (addr['city'] ?? addr['town'] ?? addr['municipality'] ?? addr['county']) as String?;
          final district = (addr['suburb'] ?? addr['city_district'] ?? addr['borough'] ?? addr['district']) as String?;
          final country = addr['country'] as String?;
          final text = _joinParts([province, city, district], fallback: country);
          if (text != null && text.isNotEmpty) {
            return text;
          }
        }
      }
    } catch (e) {
      debugPrint('⚠️ [Location] Nominatim 逆地理编码失败: $e');
    }

    // 4. 最终兜底显示经纬度
    return '${lat.toStringAsFixed(2)}, ${lng.toStringAsFixed(2)}';
  }

  static String? _joinParts(List<String?> rawParts, {String? fallback}) {
    final List<String> parts = [];
    for (final p in rawParts) {
      final trimmed = p?.trim() ?? '';
      if (trimmed.isNotEmpty && !parts.contains(trimmed)) {
        parts.add(trimmed);
      }
    }
    if (parts.isNotEmpty) {
      return parts.join(' ');
    }
    final fb = fallback?.trim() ?? '';
    return fb.isNotEmpty ? fb : null;
  }
}
