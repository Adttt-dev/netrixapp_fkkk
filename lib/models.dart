// lib/models.dart
// Semua model data untuk Smart Cane

import 'package:flutter/foundation.dart';

class DeviceModel {
  final String deviceCode;
  final String name;
  final String owner;
  final bool online;
  final String ttsServerIp;
  final int ttsServerPort;

  DeviceModel({
    required this.deviceCode,
    required this.name,
    this.owner = '',
    this.online = false,
    this.ttsServerIp = '43.134.191.180',
    this.ttsServerPort = 8000,
  });

  factory DeviceModel.fromJson(Map<String, dynamic> j) => DeviceModel(
        deviceCode: (j['device_code'] ?? '').toString().trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), ''),
        name: j['name'] ?? '',
        owner: j['owner'] ?? '',
        online: j['online'] ?? false,
        ttsServerIp: j['tts_server_ip'] ?? '43.134.191.180',
        ttsServerPort: j['tts_server_port'] ?? 8000,
      );

  Map<String, dynamic> toJson() => {
        'device_code': deviceCode,
        'name': name,
        'owner': owner,
        'tts_server_ip': ttsServerIp,
        'tts_server_port': ttsServerPort,
      };
}

class GpsData {
  final double lat;
  final double lng;
  final int satellites;
  final double obstacleCm;
  final double speedKmh;
  final double hdop;
  final bool connected;

  GpsData({
    required this.lat,
    required this.lng,
    this.satellites = 0,
    this.obstacleCm = 999,
    this.speedKmh = 0,
    this.hdop = 0,
    this.connected = true,
  });

  factory GpsData.fromJson(Map<String, dynamic> j) => GpsData(
        lat: (j['lat'] ?? 0).toDouble(),
        lng: (j['lng'] ?? 0).toDouble(),
        satellites: j['satellites'] ?? 0,
        obstacleCm: (j['obstacle_cm'] ?? 999).toDouble(),
        speedKmh: (j['speed_kmh'] ?? 0).toDouble(),
        hdop: (j['hdop'] ?? 0).toDouble(),
        connected: j['connected'] ?? true,
      );
}

class SosData {
  final String sosId;
  final String deviceCode;
  final bool auto;
  final double? lat;
  final double? lng;
  final DateTime receivedAt;

  SosData({
    required this.sosId,
    required this.deviceCode,
    this.auto = false,
    this.lat,
    this.lng,
    DateTime? receivedAt,
  }) : receivedAt = receivedAt ?? DateTime.now();

  factory SosData.fromJson(Map<String, dynamic> j) => SosData(
        sosId: j['sos_id'] ?? '',
        deviceCode: j['device_code'] ?? '',
        auto: j['auto'] ?? false,
        lat: j['lat'] != null ? (j['lat']).toDouble() : null,
        lng: j['lng'] != null ? (j['lng']).toDouble() : null,
      );
}

class WifiConfig {
  final int id;
  final String ssid;

  WifiConfig({required this.id, required this.ssid});

  factory WifiConfig.fromJson(Map<String, dynamic> j) =>
      WifiConfig(id: j['id'] ?? 0, ssid: j['ssid'] ?? '');
}

class NavStep {
  final double lat;
  final double lng;
  final String type;
  final String modifier;
  final String name;
  final double distance;

  NavStep({
    required this.lat,
    required this.lng,
    required this.type,
    required this.modifier,
    required this.name,
    required this.distance,
  });

  factory NavStep.fromOsrm(Map<String, dynamic> j) {
    final m = j['maneuver'] ?? {};
    final loc = m['location'] ?? [0, 0];
    return NavStep(
      lat: (loc[1] ?? 0).toDouble(),
      lng: (loc[0] ?? 0).toDouble(),
      type: m['type'] ?? '',
      modifier: m['modifier'] ?? 'straight',
      name: j['name'] ?? '',
      distance: (j['distance'] ?? 0).toDouble(),
    );
  }

  String get icon {
    const map = {
      'left': '←', 'right': '→', 'straight': '↑',
      'sharp left': '↰', 'sharp right': '↱',
      'slight left': '↖', 'slight right': '↗',
      'uturn': '↩', 'arrive': '🏁', 'depart': '▶',
    };
    return map[modifier] ?? map[type] ?? '↑';
  }

  /// Instruksi arah belok saja (tanpa nama jalan)
  String get turnInstruction {
    if (type == 'depart') return 'Jalan lurus';
    if (type == 'arrive') return 'Tiba di tujuan';
    if (type == 'end of road') {
      if (modifier == 'left') return 'Di ujung jalan, belok kiri';
      if (modifier == 'right') return 'Di ujung jalan, belok kanan';
      return 'Di ujung jalan, lurus';
    }
    if (type == 'roundabout' || type == 'rotary') {
      if (modifier.contains('right')) return 'Masuk bundaran, ambil kanan';
      if (modifier.contains('left')) return 'Masuk bundaran, ambil kiri';
      return 'Masuk bundaran';
    }
    if (type == 'new name' || type == 'continue') return 'Lurus terus';
    const turnMap = {
      'uturn': 'Putar balik',
      'sharp left': 'Belok kiri tajam',
      'left': 'Belok kiri',
      'slight left': 'Agak ke kiri',
      'straight': 'Lurus terus',
      'slight right': 'Agak ke kanan',
      'right': 'Belok kanan',
      'sharp right': 'Belok kanan tajam',
    };
    return turnMap[modifier] ?? 'Ikuti jalan';
  }

  /// Instruksi lengkap dengan nama jalan
  String get instruction {
    if (type == 'depart') {
      return name.isNotEmpty ? 'Mulai jalan di $name' : 'Mulai perjalanan';
    }
    if (type == 'arrive') {
      return name.isNotEmpty ? 'Tiba di tujuan, $name' : 'Tiba di tujuan';
    }
    final turn = turnInstruction;
    if (name.isNotEmpty) return '$turn ke $name';
    return turn;
  }
}

class User {
  final int id;
  final String name;
  final String username;
  final String email;
  final String role;
  final String? alamat;
  final String deviceCode;
  final String? namaKerabat;
  final String? alamatKerabat;
  final String? noKerabat;
  final bool isVerified;

  User({
    required this.id,
    required this.name,
    required this.username,
    required this.email,
    required this.role,
    this.alamat,
    required this.deviceCode,
    this.namaKerabat,
    this.alamatKerabat,
    this.noKerabat,
    required this.isVerified,
  });

  bool get isAdmin => role == 'admin';
  bool get isUser => role == 'user';

  factory User.fromJson(Map<String, dynamic> json) {
    return User(
      id: json['id'] ?? 0,
      name: json['name'] ?? json['nama'] ?? '',
      username: json['username'] ?? '',
      email: json['email'] ?? '',
      role: json['role'] ?? 'user',
      alamat: json['alamat'],
      deviceCode: json['device_code'] ?? json['deviceCode'] ?? '',
      namaKerabat: json['nama_kerabat'],
      alamatKerabat: json['alamat_kerabat'],
      noKerabat: json['no_kerabat'],
      isVerified: json['is_verified'] ?? false,
    );
  }
}

/// Data GPS per perangkat (untuk admin multi-device monitoring)
class DeviceGpsState {
  final String deviceCode;
  GpsData? gpsData;
  int fallCount;
  List<Map<String, double>> trailCoords;
  double trailDist;
  bool navOn;
  List<NavStep> navSteps;
  int navIdx;
  double destLat, destLng;
  String destName;
  double navDist, navDuration;
  String wsStatus;
  bool mqttOk;
  bool esp32Online;
  List<SosData> sosPending;
  int sosTotal;

  DeviceGpsState({required this.deviceCode})
      : fallCount = 0,
        trailCoords = [],
        trailDist = 0,
        navOn = false,
        navSteps = [],
        navIdx = 0,
        destLat = 0,
        destLng = 0,
        destName = '',
        navDist = 0,
        navDuration = 0,
        wsStatus = 'offline',
        mqttOk = false,
        esp32Online = false,
        sosPending = [],
        sosTotal = 0;
}

class AppState extends ChangeNotifier {
  // Device
  List<DeviceModel> devices = [];
  String currentDeviceCode = '';

  // Per-device GPS state (untuk admin multi-monitor)
  Map<String, DeviceGpsState> deviceStates = {};

  // GPS (shortcut ke currentDevice)
  GpsData? gpsData;
  int fallCount = 0;
  int sosTotal = 0;

  // Trail
  List<Map<String, double>> trailCoords = [];
  double trailDist = 0;

  // Nav
  bool navOn = false;
  List<NavStep> navSteps = [];
  int navIdx = 0;
  double destLat = 0, destLng = 0;
  String destName = '';
  double navDist = 0;
  double navDuration = 0;
  double navDistRemaining = 0;

  // SOS — hanya admin yang lihat
  List<SosData> sosPending = [];

  // Wifi
  List<WifiConfig> wifiList = [];

  // Auth
  User? currentUser;
  String? accessToken;

  // Misc
  String wsStatus = 'offline';
  bool mqttOk = false;
  bool esp32Online = false;
  List<String> logs = [];

  bool get isAdmin => currentUser?.isAdmin ?? false;
  bool get isUser => currentUser?.isUser ?? true;

  DeviceModel? get currentDevice =>
      devices.isEmpty ? null : devices.cast<DeviceModel?>().firstWhere(
            (d) => d!.deviceCode == currentDeviceCode,
            orElse: () => null,
          );

  /// Ambil atau buat DeviceGpsState untuk kode tongkat tertentu
  DeviceGpsState getDeviceState(String code) {
    return deviceStates.putIfAbsent(code, () => DeviceGpsState(deviceCode: code));
  }

  /// Update GPS untuk perangkat tertentu (admin multi-device)
  void updateDeviceGps(String code, GpsData gps) {
    final ds = getDeviceState(code);
    ds.gpsData = gps;
    ds.wsStatus = gps.connected ? 'live' : 'warn';
    ds.esp32Online = gps.connected;
    if (code == currentDeviceCode) {
      gpsData = gps;
      wsStatus = ds.wsStatus;
      esp32Online = gps.connected;
    }
    notifyListeners();
  }

  void addSos(SosData sos) {
    sosPending.add(sos);
    final ds = getDeviceState(sos.deviceCode);
    ds.sosPending.add(sos);
    ds.sosTotal++;
    sosTotal++;
    notifyListeners();
  }

  static String cleanDeviceCode(String code) {
    return code.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '').trim();
  }

  void addLog(String message) {
    final ts = DateTime.now();
    logs.insert(0, '[${ts.hour.toString().padLeft(2, '0')}:${ts.minute.toString().padLeft(2, '0')}:${ts.second.toString().padLeft(2, '0')}] $message');
    if (logs.length > 30) logs.removeLast();
    notifyListeners();
  }

  void update() => notifyListeners();
}