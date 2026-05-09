// lib/api_service.dart
// Semua HTTP request ke backend Smart Cane

import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'models.dart';

class ApiService {
  final String baseUrl;

  ApiService(this.baseUrl);

  void _log(String message) => debugPrint('[ApiService] $message');

  // ── Auth ──────────────────────────────────────────────────
  Future<Map<String, dynamic>> requestOtp(String email) async {
    try {
      final r = await http.post(
        Uri.parse('$baseUrl/api/auth/register/request-otp'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'email': email}),
      );
      final d = jsonDecode(r.body);
      if (r.statusCode == 200) {
        return d;
      } else {
        throw Exception(d['detail'] ?? 'Error');
      }
    } catch (e) {
      _log('requestOtp error: $e');
      throw e;
    }
  }

  Future<Map<String, dynamic>> verifyOtp(String email, String otp) async {
    try {
      final r = await http.post(
        Uri.parse('$baseUrl/api/auth/register/verify-otp'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'email': email, 'otp_code': otp}),
      );
      final d = jsonDecode(r.body);
      if (r.statusCode == 200) {
        return d;
      } else {
        throw Exception(d['detail'] ?? 'Error');
      }
    } catch (e) {
      _log('verifyOtp error: $e');
      throw e;
    }
  }

  Future<Map<String, dynamic>> register(User user, String password, String passwordConfirmation) async {
    try {
      final r = await http.post(
        Uri.parse('$baseUrl/api/auth/register'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'name': user.name,
          'username': user.username,
          'email': user.email,
          'password': password,
          'password_confirmation': passwordConfirmation,
          'role': user.role,
          'alamat': user.alamat,
          'nama_kerabat': user.namaKerabat,
          'alamat_kerabat': user.alamatKerabat,
          'no_kerabat': user.noKerabat,
          'device_code': user.deviceCode,
        }),
      );
      final d = jsonDecode(r.body);
      if (r.statusCode == 200 || r.statusCode == 201) {
        return d;
      } else {
        throw Exception(d['detail'] ?? 'Error');
      }
    } catch (e) {
      _log('register error: $e');
      throw e;
    }
  }

  Future<Map<String, dynamic>> login(String email, String password) async {
    try {
      final r = await http.post(
        Uri.parse('$baseUrl/api/auth/login'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'email': email, 'password': password}),
      );
      final d = jsonDecode(r.body);
      if (r.statusCode == 200) {
        return d;
      } else {
        throw Exception(d['detail'] ?? 'Error');
      }
    } catch (e) {
      _log('login error: $e');
      throw e;
    }
  }

  Future<Map<String, dynamic>> googleLogin(String token, {String deviceCode = 'netrix001'}) async {
    try {
      final r = await http.post(
        Uri.parse('$baseUrl/api/auth/google'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'token': token, 'device_code': deviceCode}),
      );
      final d = jsonDecode(r.body);
      if (r.statusCode == 200) {
        return d;
      } else {
        throw Exception(d['detail'] ?? 'Error');
      }
    } catch (e) {
      _log('googleLogin error: $e');
      throw e;
    }
  }

  Future<User> getMe(String token) async {
    try {
      final r = await http.get(
        Uri.parse('$baseUrl/api/auth/me'),
        headers: {'Authorization': 'Bearer $token'},
      );
      final d = jsonDecode(r.body);
      if (r.statusCode == 200) {
        return User.fromJson(d);
      } else {
        throw Exception(d['detail'] ?? 'Error');
      }
    } catch (e) {
      _log('getMe error: $e');
      throw e;
    }
  }

  // ── Devices ──────────────────────────────────────────────

  /// Global: ambil semua device di sistem (untuk admin)
  Future<List<DeviceModel>> getDevices() async {
    try {
      final r = await http
          .get(Uri.parse('$baseUrl/api/devices'))
          .timeout(const Duration(seconds: 5));
      final d = jsonDecode(r.body);
      return (d['devices'] as List? ?? [])
          .map((e) => DeviceModel.fromJson(e))
          .toList();
    } catch (e) {
      _log('getDevices error: $e');
      return [];
    }
  }

  /// User/Kerabat: ambil device milik user yang login (GET /api/me/devices)
  Future<List<DeviceModel>> getMyDevices(String token) async {
    try {
      final r = await http.get(
        Uri.parse('$baseUrl/api/me/devices'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 5));
      _log('getMyDevices: statusCode=${r.statusCode}');
      final d = jsonDecode(r.body);
      return (d['devices'] as List? ?? [])
          .map((e) => DeviceModel.fromJson(e))
          .toList();
    } catch (e) {
      _log('getMyDevices error: $e');
      return [];
    }
  }

  /// Admin only: membuat device baru di sistem (POST /api/devices)
  Future<Map<String, dynamic>> createDevice(String code, String name, String owner) async {
    try {
      final r = await http.post(
        Uri.parse('$baseUrl/api/devices'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'device_code': code, 'name': name, 'owner': owner}),
      );
      final d = jsonDecode(r.body);
      if (r.statusCode == 200 || r.statusCode == 201) {
        return {'success': true, 'message': 'Tongkat berhasil didaftarkan'};
      } else {
        return {'success': false, 'message': d['detail'] ?? 'Gagal mendaftarkan tongkat'};
      }
    } catch (e) {
      _log('createDevice error: $e');
      return {'success': false, 'message': 'Koneksi gagal: $e'};
    }
  }

  /// User/Kerabat: klaim tongkat yang sudah ada (POST /api/me/devices)
  /// Validasi di backend: cek device ada, cek belum dipakai user lain
  Future<Map<String, dynamic>> claimDevice(String code, String token) async {
    final url = '$baseUrl/api/me/devices';
    _log('claimDevice: POST $url body={"device_code": "$code"}');
    try {
      final r = await http.post(
        Uri.parse(url),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({'device_code': code}),
      );
      _log('claimDevice: statusCode=${r.statusCode}');
      _log('claimDevice: body=${r.body}');
      final d = jsonDecode(r.body);
      if (r.statusCode == 200 || r.statusCode == 201) {
        return {'success': true, 'message': d['pesan'] ?? 'Tongkat berhasil ditambahkan'};
      } else {
        return {'success': false, 'message': d['detail'] ?? 'Gagal menambahkan tongkat'};
      }
    } catch (e) {
      _log('claimDevice error: $e');
      return {'success': false, 'message': 'Koneksi gagal: $e'};
    }
  }

  /// User/Kerabat: hapus tongkat dari akun (DELETE /api/me/devices/{code})
  Future<Map<String, dynamic>> removeMyDevice(String code, String token) async {
    final url = '$baseUrl/api/me/devices/$code';
    _log('removeMyDevice: DELETE $url');
    _log('removeMyDevice: token=${token.substring(0, token.length > 20 ? 20 : token.length)}...');
    try {
      final r = await http.delete(
        Uri.parse(url),
        headers: {'Authorization': 'Bearer $token'},
      );
      _log('removeMyDevice: statusCode=${r.statusCode}');
      _log('removeMyDevice: body=${r.body}');
      final d = jsonDecode(r.body);
      if (r.statusCode == 200) {
        return {'success': true, 'message': d['pesan'] ?? 'Tongkat berhasil dihapus'};
      } else {
        return {'success': false, 'message': d['detail'] ?? 'Gagal menghapus tongkat (${r.statusCode})'};
      }
    } catch (e) {
      _log('removeMyDevice error: $e');
      return {'success': false, 'message': 'Koneksi gagal: $e'};
    }
  }

  /// Admin only: hapus device dari sistem (DELETE /api/devices/{code})
  Future<bool> deleteDevice(String code) async {
    try {
      await http.delete(Uri.parse('$baseUrl/api/devices/$code'));
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> updateDeviceTTS(
      String code, String ip, int port) async {
    try {
      final r = await http.put(
        Uri.parse('$baseUrl/api/devices/$code'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'tts_server_ip': ip, 'tts_server_port': port}),
      );
      return r.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  // ── WiFi ─────────────────────────────────────────────────
  Future<List<WifiConfig>> getWifi(String deviceCode) async {
    try {
      final r = await http
          .get(Uri.parse('$baseUrl/api/devices/$deviceCode/wifi'))
          .timeout(const Duration(seconds: 5));
      final d = jsonDecode(r.body);
      return (d['wifi_configs'] as List? ?? [])
          .map((e) => WifiConfig.fromJson(e))
          .toList();
    } catch (e) {
      _log('getWifi $deviceCode error: $e');
      return [];
    }
  }

  Future<bool> addWifi(
      String deviceCode, String ssid, String password) async {
    try {
      final r = await http.post(
        Uri.parse('$baseUrl/api/devices/$deviceCode/wifi'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'ssid': ssid, 'password': password, 'priority': 0}),
      );
      return r.statusCode == 200 || r.statusCode == 201;
    } catch (_) {
      return false;
    }
  }

  Future<void> deleteWifi(String deviceCode, int wifiId) async {
    try {
      await http.delete(
          Uri.parse('$baseUrl/api/devices/$deviceCode/wifi/$wifiId'));
    } catch (_) {}
  }

  Future<String> sendWifi(String deviceCode, int wifiId) async {
    try {
      final r = await http.post(
          Uri.parse('$baseUrl/api/devices/$deviceCode/wifi/$wifiId/send'));
      final d = jsonDecode(r.body);
      return d['status'] ?? 'error';
    } catch (_) {
      return 'error';
    }
  }

  // ── TTS ──────────────────────────────────────────────────
  Future<void> sendTTS(String deviceCode, String text) async {
    try {
      final req = http.MultipartRequest(
          'POST', Uri.parse('$baseUrl/tts/send'));
      req.fields['text'] = text;
      req.fields['device_code'] = deviceCode;
      await req.send().timeout(const Duration(seconds: 5));
    } catch (e) {
      _log('sendTTS $deviceCode error: $e');
    }
  }

  Future<String> queueTTS(String deviceCode, String text) async {
    try {
      final req = http.MultipartRequest(
          'POST', Uri.parse('$baseUrl/queue/text'));
      req.fields['text'] = text;
      req.fields['device_code'] = deviceCode;
      final res = await req.send();
      final body = await res.stream.bytesToString();
      final d = jsonDecode(body);
      return d['status'] ?? 'error';
    } catch (e) {
      _log('queueTTS $deviceCode error: $e');
      return 'error';
    }
  }

  Future<void> sendAudioCmd(String deviceCode, int cmd) async {
    try {
      final req = http.MultipartRequest(
          'POST', Uri.parse('$baseUrl/api/audio/cmd'));
      req.fields['cmd'] = cmd.toString();
      req.fields['device_code'] = deviceCode;
      await req.send().timeout(const Duration(seconds: 5));
    } catch (_) {}
  }

  // ── Navigation ───────────────────────────────────────────
  Future<Map<String, dynamic>?> getRoute(
      double fLat, double fLng, double tLat, double tLng) async {
    const osrm = 'https://router.project-osrm.org/route/v1/foot';
    try {
      final url =
          '$osrm/$fLng,$fLat;$tLng,$tLat?overview=full&geometries=geojson&steps=true';
      final r = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 10));
      final d = jsonDecode(r.body);
      if (d['code'] == 'Ok') return d;
    } catch (_) {}
    return null;
  }

  Future<void> startNav(String deviceCode, String destName, double dLat,
      double dLng, List<NavStep> steps) async {
    try {
      await http.post(
        Uri.parse('$baseUrl/api/devices/$deviceCode/nav/start'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'dest_name': destName,
          'dest_lat': dLat,
          'dest_lng': dLng,
          'steps': steps
              .map((s) => {
                    'location': [s.lng, s.lat],
                    'type': s.type,
                    'modifier': s.modifier,
                    'name': s.name,
                  })
              .toList(),
        }),
      );
    } catch (_) {}
  }

  Future<void> stopNav(String deviceCode) async {
    try {
      await http.post(
          Uri.parse('$baseUrl/api/devices/$deviceCode/nav/stop'));
    } catch (_) {}
  }

  // ── SOS ──────────────────────────────────────────────────
  Future<void> confirmSOS(String sosId) async {
    try {
      await http.post(Uri.parse('$baseUrl/api/sos/confirm/$sosId'));
    } catch (_) {}
  }

  // ── Geocoding ────────────────────────────────────────────
  Future<List<Map<String, dynamic>>> searchPlace(String query) async {
    try {
      final url =
          'https://nominatim.openstreetmap.org/search?q=${Uri.encodeComponent(query)}&format=json&limit=5&countrycodes=id';
      final r = await http.get(Uri.parse(url),
          headers: {'User-Agent': 'SmartCaneApp/1.0'}).timeout(const Duration(seconds: 8));
      final d = jsonDecode(r.body) as List;
      return d
          .map((e) => {
                'name': (e['display_name'] as String).split(',')[0],
                'lat': double.parse(e['lat']),
                'lng': double.parse(e['lon']),
              })
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<String> reverseGeo(double lat, double lng) async {
    try {
      final url =
          'https://nominatim.openstreetmap.org/reverse?lat=$lat&lon=$lng&format=json&accept-language=id';
      final r = await http.get(Uri.parse(url),
          headers: {'User-Agent': 'SmartCaneApp/1.0'}).timeout(const Duration(seconds: 5));
      final d = jsonDecode(r.body);
      final a = d['address'] as Map<String, dynamic>? ?? {};
      return a['amenity'] ??
          a['shop'] ??
          a['road'] ??
          a['suburb'] ??
          '${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)}';
    } catch (_) {
      return '${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)}';
    }
  }

}
