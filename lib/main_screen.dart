// lib/main_screen.dart — FIXED v2
// Fix utama:
//  1. _isSpeaking bool flag sebagai sync mutex → cegah TTS tumpang tindih
//  2. GPS debounce 2 detik → _checkNav tidak dipanggil tiap 1 detik
//  3. _navActive flag → nav benar-benar berhenti saat stopNav()
//  4. Alert threshold kumulatif & ann direset per-step

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:provider/provider.dart';
import 'models.dart';
import 'api_service.dart';
import 'ws_service.dart';
import 'screen_widgets.dart';
import 'profile_screen.dart';
import 'main.dart';

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});
  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  GoogleMapController? _mapCtrl;
  Set<Marker> _markers = {};
  Set<Polyline> _polylines = {};
  bool _autoFollow = true;
  bool _clickMode = false;
  bool _mapReady = false;

  BitmapDescriptor? _dotMarker;

  // SOS
  Timer? _sosBlinkTimer;
  bool _sosBlink = false;
  Map<String, Marker> _sosMarkers = {};

  // ── NAVIGASI STATE ────────────────────────────────────────

  // Flag utama: apakah navigasi sedang aktif
  bool _navActive = false;

  // MUTEX SYNC: true = TTS sedang berjalan, skip semua check baru
  // Ini harus boolean, BUKAN timestamp, agar tidak ada race condition
  bool _isSpeaking = false;

  // Kapan _isSpeaking boleh direset paksa (fallback jika TTS gagal)
  int _speakingDeadline = 0;

  // Annotation per navIdx — Set<String> threshold yang sudah diumumkan
  // Key = navIdx, otomatis fresh karena putIfAbsent
  final Map<int, Set<String>> _ann = {};

  // Debounce GPS: timestamp terakhir _checkNav dipanggil
  int _lastCheckMs = 0;
  // Interval minimum antar _checkNav (ms) — cukup 2 detik
  static const _checkIntervalMs = 2000;

  // Countdown berkala (setiap 45 detik)
  int _lastCountdownMs = 0;

  bool _offRoute = false;
  int _offRouteStartMs = 0;
  int _offLastWarnMs = 0;
  bool _isRerouting = false;

  double _navDistRemaining = 0;

  // ── UI CONTROLLERS ────────────────────────────────────────
  final _searchCtrl = TextEditingController();
  List<Map<String, dynamic>> _searchResults = [];
  bool _searching = false;

  final _ttsCtrl = TextEditingController();
  final _ttsIpCtrl = TextEditingController(text: '43.134.191.180');
  final _ttsPortCtrl = TextEditingController(text: '8000');
  final _wifiSsidCtrl = TextEditingController();
  final _wifiPassCtrl = TextEditingController();

  late AppState _state;
  late ApiService _api;
  late WsService _ws;
  Timer? _devTimer;

  OverlayEntry? _notifOverlay;

  @override
  void initState() {
    super.initState();
    _state = context.read<AppState>();
    _api = context.read<ApiService>();
    _ws = context.read<WsService>();
    _state.addListener(_onStateUpdate);
    _loadDevices();
    _devTimer = Timer.periodic(const Duration(seconds: 20), (_) => _loadDevices());
    _createDotMarker();
    _startSosBlinkTimer();
  }

  @override
  void dispose() {
    _navActive = false;
    _isSpeaking = false;
    _state.removeListener(_onStateUpdate);
    _devTimer?.cancel();
    _sosBlinkTimer?.cancel();
    _notifOverlay?.remove();
    _searchCtrl.dispose();
    _ttsCtrl.dispose();
    _ttsIpCtrl.dispose();
    _ttsPortCtrl.dispose();
    _wifiSsidCtrl.dispose();
    _wifiPassCtrl.dispose();
    super.dispose();
  }

  // ─────────────────────────────────────────────────────────
  // TTS MUTEX
  // Semua TTS navigasi wajib lewat _speak().
  // Jika _isSpeaking = true, langsung return false (skip).
  // ─────────────────────────────────────────────────────────

  /// Kirim TTS dengan mutex. Return true jika berhasil dikirim.
  Future<bool> _speak(String text) async {
    if (!_navActive) return false;

    // Cek mutex sync
    if (_isSpeaking) {
      // Cek deadline — jika melewati batas, paksa reset
      final now = DateTime.now().millisecondsSinceEpoch;
      if (now < _speakingDeadline) return false; // masih bicara
      // Lewat deadline — reset paksa
      _isSpeaking = false;
    }

    // Set mutex SEBELUM await
    _isSpeaking = true;
    // Estimasi durasi: 120ms/karakter + 4000ms buffer, minimal 5000ms
    final durationMs = math.max(5000, text.length * 120 + 4000);
    _speakingDeadline = DateTime.now().millisecondsSinceEpoch + durationMs;

    try {
      await _api.sendTTS(_state.currentDeviceCode, text);
    } catch (_) {
      // Jika gagal kirim, reset mutex
      _isSpeaking = false;
      return false;
    }

    // Jadwalkan reset mutex setelah estimasi selesai bicara
    Future.delayed(Duration(milliseconds: durationMs), () {
      _isSpeaking = false;
    });

    return true;
  }

  // ─────────────────────────────────────────────────────────
  // GPS STATE UPDATE
  // ─────────────────────────────────────────────────────────

  int _prevSosCount = 0;

  void _onStateUpdate() {
    if (!mounted) return;
    final gps = _state.gpsData;
    if (gps != null && gps.lat != 0) {
      _updateUserMarker(gps.lat, gps.lng);
      if (_autoFollow) {
        _mapCtrl?.animateCamera(CameraUpdate.newLatLng(LatLng(gps.lat, gps.lng)));
      }

      // GPS debounce: hanya panggil _checkNav setiap 2 detik
      if (_navActive && _state.navOn) {
        final now = DateTime.now().millisecondsSinceEpoch;
        if (now - _lastCheckMs >= _checkIntervalMs) {
          _lastCheckMs = now;
          _checkNav(gps.lat, gps.lng, gps.speedKmh);
        }
      }
    }
    _updateTrailPolyline();

    if (_state.isAdmin && _state.sosPending.length > _prevSosCount) {
      final newSos = _state.sosPending.last;
      _showSosNotification(newSos);
      if (newSos.lat != null && newSos.lng != null && _mapCtrl != null) {
        _mapCtrl!.animateCamera(
            CameraUpdate.newLatLngZoom(LatLng(newSos.lat!, newSos.lng!), 16));
      }
    }
    _prevSosCount = _state.sosPending.length;
    if (_state.isAdmin) _updateSosMarkers();
    setState(() {});
  }

  // ─────────────────────────────────────────────────────────
  // NAVIGASI LOGIC — FIXED
  //
  // Struktur step OSRM:
  //   steps[0]       = depart  (titik mulai)
  //   steps[1..n-2]  = belokan-belokan
  //   steps[n-1]     = arrive  (tujuan)
  //
  // navIdx = index step yang SEDANG dijalani
  // Belokan berikutnya ada di steps[navIdx + 1]
  // ─────────────────────────────────────────────────────────

  void _checkNav(double lat, double lng, double speedKmh) {
    // Guard: nav harus aktif
    if (!_navActive || !_state.navOn || _state.navSteps.isEmpty) return;

    // Guard: jika TTS sedang berjalan, jangan proses apapun
    if (_isSpeaking) {
      final now = DateTime.now().millisecondsSinceEpoch;
      if (now < _speakingDeadline) return;
      _isSpeaking = false; // fallback reset
    }

    final steps = _state.navSteps;
    final idx = _state.navIdx;
    if (idx >= steps.length) return;

    // Init annotation set untuk step ini
    final ann = _ann.putIfAbsent(idx, () => <String>{});

    // Update jarak tersisa
    _updateRemainingDist(lat, lng, idx);

    // ── OFF-ROUTE CHECK ──────────────────────────────────
    if (speedKmh >= 0.5) {
      final distToRoute = _minDistToRoute(lat, lng);
      if (distToRoute > 35) {
        final now = DateTime.now().millisecondsSinceEpoch;
        if (!_offRoute) {
          _offRoute = true;
          _offRouteStartMs = now;
        }
        if (now - _offLastWarnMs > 12000) {
          _offLastWarnMs = now;
          _speak('Anda keluar jalur. Menghitung ulang rute.');
          return;
        }
        if (!_isRerouting && now - _offRouteStartMs > 18000) {
          _isRerouting = true;
          _getRoute(_state.destLat, _state.destLng, isReroute: true);
        }
        return;
      } else if (_offRoute) {
        _offRoute = false;
        _offRouteStartMs = 0;
        _isRerouting = false;
      }
    }

    // ── STEP TERAKHIR (arrive) ───────────────────────────
    final isLastStep = idx >= steps.length - 1;
    if (isLastStep) {
      final distToArrive = _haversine(lat, lng, steps[idx].lat, steps[idx].lng);
      if (distToArrive <= 15 && !ann.contains('arrive')) {
        ann.add('arrive');
        _speak('Anda telah tiba di ${_state.destName}.');
        _stopNavUI();
      }
      return;
    }

    // ── ADVANCE: sudah lewati titik maneuver step saat ini? ──
    // Jika jarak ke titik step[idx] <= 10m, advance ke step berikutnya
    final distToCurrentPoint = _haversine(lat, lng, steps[idx].lat, steps[idx].lng);
    if (distToCurrentPoint <= 10 && !ann.contains('adv')) {
      ann.add('adv');
      final newIdx = idx + 1;
      _state.navIdx = newIdx;
      _state.update();

      // Reset speaking agar instruksi step baru langsung bisa keluar
      _isSpeaking = false;
      _speakingDeadline = 0;

      // Instruksi step baru
      final newStep = steps[newIdx];
      final isNewLast = newIdx >= steps.length - 1;
      if (!isNewLast) {
        final nextTurn = steps[newIdx + 1];
        final distNext = _distanceAlongSteps(newIdx);
        _speak(
          '${newStep.instruction}. '
          'Dalam ${_fmtJarak(distNext)}, ${nextTurn.turnInstruction}.',
        );
      } else {
        final distFinal = _haversine(lat, lng, steps[newIdx].lat, steps[newIdx].lng);
        _speak(
          '${newStep.instruction}. '
          '${_fmtJarak(distFinal)} menuju tujuan.',
        );
      }
      return;
    }

    // ── ALERT BELOKAN ────────────────────────────────────
    // Jarak ke titik maneuver step[idx+1] (belokan berikutnya)
    final nextStep = steps[idx + 1];
    final distToTurn = _haversine(lat, lng, nextStep.lat, nextStep.lng);
    final turnText = nextStep.turnInstruction;
    final streetText = nextStep.name.isNotEmpty ? ' ke ${nextStep.name}' : '';

    // Cek threshold dari TERDEKAT ke terjauh
    // Setiap threshold lebih dekat otomatis mark threshold yang lebih jauh
    if (distToTurn <= 15 && !ann.contains('t15')) {
      _markAnn(ann, 't15', 't30', 't50', 't100', 't200');
      _speak('Sekarang $turnText$streetText!');
      return;
    }
    if (distToTurn <= 30 && !ann.contains('t30')) {
      _markAnn(ann, 't30', 't50', 't100', 't200');
      _speak('${distToTurn.round()} meter, $turnText$streetText.');
      return;
    }
    if (distToTurn <= 50 && !ann.contains('t50')) {
      _markAnn(ann, 't50', 't100', 't200');
      _speak('50 meter lagi, $turnText$streetText.');
      return;
    }
    if (distToTurn <= 100 && !ann.contains('t100')) {
      _markAnn(ann, 't100', 't200');
      _speak('100 meter lagi, $turnText$streetText.');
      return;
    }
    if (distToTurn <= 200 && !ann.contains('t200')) {
      _markAnn(ann, 't200');
      _speak('Dalam 200 meter, $turnText$streetText.');
      return;
    }

    // ── COUNTDOWN BERKALA (setiap 45 detik, jika > 200m) ──
    if (distToTurn > 200) {
      final now = DateTime.now().millisecondsSinceEpoch;
      if (now - _lastCountdownMs > 45000) {
        _lastCountdownMs = now;
        final rounded = ((distToTurn / 50).round() * 50).clamp(50, 9999).toInt();
        _speak('Lurus terus. $rounded meter lagi, $turnText.');
      }
    }
  }

  /// Tandai beberapa threshold sekaligus
  void _markAnn(Set<String> ann, String primary, [
    String? a, String? b, String? c, String? d,
  ]) {
    ann.add(primary);
    if (a != null) ann.add(a);
    if (b != null) ann.add(b);
    if (c != null) ann.add(c);
    if (d != null) ann.add(d);
  }

  /// Jarak dari step[fromIdx] ke step[fromIdx+1] (jarak segmen step saat ini)
  double _distanceAlongSteps(int fromIdx) {
    final steps = _state.navSteps;
    if (fromIdx >= steps.length - 1) return 0;
    return steps[fromIdx].distance;
  }

  String _fmtJarak(double m) {
    if (m >= 1000) return '${(m / 1000).toStringAsFixed(1)} kilometer';
    return '${m.round()} meter';
  }

  void _updateRemainingDist(double lat, double lng, int idx) {
    final steps = _state.navSteps;
    if (idx >= steps.length) return;
    // Jarak dari posisi ke maneuver saat ini
    final distNow = _haversine(lat, lng, steps[idx].lat, steps[idx].lng);
    // Jarak akumulasi step setelah idx
    double afterIdx = 0;
    for (int i = idx; i < steps.length; i++) {
      afterIdx += steps[i].distance;
    }
    _navDistRemaining = math.max(distNow, afterIdx);
    _state.navDistRemaining = _navDistRemaining;
  }

  double _minDistToRoute(double lat, double lng) {
    final route = _polylines.cast<Polyline?>()
        .firstWhere((p) => p!.polylineId.value == 'route', orElse: () => null);
    if (route == null || route.points.length < 2) return 0;
    double minD = double.infinity;
    for (int i = 0; i < route.points.length - 1; i++) {
      final d = _distPointToSegment(
        lat, lng,
        route.points[i].latitude, route.points[i].longitude,
        route.points[i + 1].latitude, route.points[i + 1].longitude,
      );
      if (d < minD) minD = d;
    }
    return minD;
  }

  double _distPointToSegment(
    double pLat, double pLng,
    double aLat, double aLng,
    double bLat, double bLng,
  ) {
    final dAB = _haversine(aLat, aLng, bLat, bLng);
    if (dAB < 1) return _haversine(pLat, pLng, aLat, aLng);
    final t = (((pLat - aLat) * (bLat - aLat) + (pLng - aLng) * (bLng - aLng)) /
            ((bLat - aLat) * (bLat - aLat) + (bLng - aLng) * (bLng - aLng)))
        .clamp(0.0, 1.0);
    return _haversine(pLat, pLng, aLat + t * (bLat - aLat), aLng + t * (bLng - aLng));
  }

  double _haversine(double la1, double lo1, double la2, double lo2) {
    const r = 6371000.0;
    final dLat = (la2 - la1) * math.pi / 180;
    final dLon = (lo2 - lo1) * math.pi / 180;
    final a = math.pow(math.sin(dLat / 2), 2) +
        math.cos(la1 * math.pi / 180) *
            math.cos(la2 * math.pi / 180) *
            math.pow(math.sin(dLon / 2), 2);
    return r * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  // ─────────────────────────────────────────────────────────
  // START / STOP NAVIGASI
  // ─────────────────────────────────────────────────────────

  Future<void> selectDest(double lat, double lng, String name) async {
    if (!_state.esp32Online) {
      _showSnack('ESP32 offline! Tidak bisa set rute.');
      return;
    }
    setState(() {
      _searchResults = [];
      _searchCtrl.text = name;
    });
    _markers = {
      ..._markers.where((m) => m.markerId.value != 'dest'),
      Marker(
        markerId: const MarkerId('dest'),
        position: LatLng(lat, lng),
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
        infoWindow: InfoWindow(title: name),
      ),
    };
    _state.destLat = lat;
    _state.destLng = lng;
    _state.destName = name;
    await _getRoute(lat, lng);
  }

  Future<void> _getRoute(double tLat, double tLng, {bool isReroute = false}) async {
    if (!_state.esp32Online) {
      _showSnack('ESP32 offline!');
      return;
    }
    if (_state.gpsData == null || _state.gpsData!.lat == 0) {
      _showSnack('Menunggu data GPS dari perangkat...');
      return;
    }

    final from = LatLng(_state.gpsData!.lat, _state.gpsData!.lng);
    if (!isReroute) _showSnack('Menghitung rute...');

    final data = await _api.getRoute(from.latitude, from.longitude, tLat, tLng);
    if (data == null) {
      if (!isReroute) _showSnack('Rute tidak ditemukan');
      return;
    }

    final route = data['routes'][0];
    final coords = (route['geometry']['coordinates'] as List)
        .map<LatLng>((c) => LatLng(c[1].toDouble(), c[0].toDouble()))
        .toList();

    _polylines = {
      ..._polylines.where((p) => p.polylineId.value != 'route'),
      Polyline(
        polylineId: const PolylineId('route'),
        points: coords,
        color: AppColors.primary,
        width: 5,
      ),
    };

    final steps = (route['legs'][0]['steps'] as List)
        .map((s) => NavStep.fromOsrm(s))
        .toList();

    // ── Reset SEMUA state navigasi sebelum aktifkan ──
    _navActive = false;         // matikan dulu agar tidak ada race
    _isSpeaking = false;        // clear mutex
    _speakingDeadline = 0;
    _ann.clear();
    _offRoute = false;
    _offRouteStartMs = 0;
    _isRerouting = false;
    _lastCountdownMs = 0;
    _lastCheckMs = 0;

    _state.navSteps = steps;
    _state.navIdx = 0;
    _state.navOn = true;
    _state.navDist = (route['distance'] as num).toDouble();
    _state.navDuration = (route['duration'] as num).toDouble();
    _navDistRemaining = _state.navDist;

    // Baru aktifkan setelah state siap
    _navActive = true;

    // Bangun teks pembuka navigasi
    // Selalu umumkan tujuan + jarak + instruksi pertama
    final totalDist = _fmtJarak(_state.navDist);
    String firstTurn = '';
    if (steps.length > 1) {
      final seg0Dist = _fmtJarak(steps[0].distance);
      firstTurn = ' Dalam $seg0Dist, ${steps[1].turnInstruction}.';
    }

    if (isReroute) {
      await _speak('Rute diperbarui. Jarak $totalDist.$firstTurn');
    } else {
      // Announce tujuan dulu, baru instruksi pertama setelah delay
      await _api.startNav(_state.currentDeviceCode, _state.destName, tLat, tLng, steps);

      // Kirim TTS pertama: konfirmasi tujuan
      await _speak('Navigasi ke ${_state.destName}. Jarak $totalDist.$firstTurn');
      _showSnack('Navigasi dimulai ke ${_state.destName}');
    }

    _state.update();

    if (_mapCtrl != null && !isReroute) {
      final bounds = LatLngBounds(
        southwest: LatLng(math.min(from.latitude, tLat), math.min(from.longitude, tLng)),
        northeast: LatLng(math.max(from.latitude, tLat), math.max(from.longitude, tLng)),
      );
      _mapCtrl!.animateCamera(CameraUpdate.newLatLngBounds(bounds, 60));
    }
  }

  /// Stop navigasi — matikan flag PERTAMA sebelum clear state
  void _stopNavUI() {
    _navActive = false;   // hentikan _checkNav
    _isSpeaking = false;  // clear mutex
    _speakingDeadline = 0;

    _state.navOn = false;
    _state.navSteps = [];
    _state.navIdx = 0;
    _state.navDistRemaining = 0;
    _ann.clear();
    _offRoute = false;
    _offRouteStartMs = 0;
    _isRerouting = false;
    _lastCountdownMs = 0;
    _lastCheckMs = 0;

    _polylines = _polylines.where((p) => p.polylineId.value != 'route').toSet();
    _markers = _markers.where((m) => m.markerId.value != 'dest').toSet();
    _searchCtrl.clear();
    _state.update();
  }

  Future<void> stopNav() async {
    _stopNavUI();
    await _api.stopNav(_state.currentDeviceCode);
    _showSnack('Navigasi dihentikan');
  }

  // ─────────────────────────────────────────────────────────
  // HELPER METHODS
  // ─────────────────────────────────────────────────────────

  String fmtDist(double m) =>
      m >= 1000 ? '${(m / 1000).toStringAsFixed(1)} km' : '${m.round()} m';

  String fmtDur(double s) {
    final sec = s.round();
    if (sec < 60) return '$sec dtk';
    final h = sec ~/ 3600;
    final m = (sec % 3600) ~/ 60;
    return h > 0 ? '${h}j ${m}mnt' : '$m mnt';
  }

  void showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Row(children: [
        Container(
          width: 24, height: 24,
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.15),
            borderRadius: BorderRadius.circular(7),
          ),
          child: const Icon(Icons.info_outline_rounded, size: 14, color: Colors.white),
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(msg, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500))),
      ]),
      backgroundColor: AppColors.textPrimary,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      duration: const Duration(seconds: 2),
    ));
  }

  void _showSnack(String msg) => showSnack(msg);

  // ─────────────────────────────────────────────────────────
  // SOS
  // ─────────────────────────────────────────────────────────

  void _startSosBlinkTimer() {
    _sosBlinkTimer = Timer.periodic(const Duration(milliseconds: 600), (_) {
      if (mounted && _state.sosPending.isNotEmpty && _state.isAdmin) {
        setState(() => _sosBlink = !_sosBlink);
        _updateSosMarkers();
      }
    });
  }

  void _updateSosMarkers() {
    final newMarkers = <String, Marker>{};
    for (final sos in _state.sosPending) {
      if (sos.lat != null && sos.lng != null) {
        newMarkers[sos.sosId] = Marker(
          markerId: MarkerId('sos_${sos.sosId}'),
          position: LatLng(sos.lat!, sos.lng!),
          icon: BitmapDescriptor.defaultMarkerWithHue(
              _sosBlink ? BitmapDescriptor.hueRed : BitmapDescriptor.hueOrange),
          infoWindow: InfoWindow(
            title: 'SOS - ${sos.deviceCode}',
            snippet: sos.auto ? 'Auto (Jatuh)' : 'Manual',
          ),
          onTap: () => _showSOS(sos: sos),
          zIndex: 20,
        );
      }
    }
    setState(() {
      _markers = _markers.where((m) => !m.markerId.value.startsWith('sos_')).toSet();
      _sosMarkers = newMarkers;
      _markers = {..._markers, ..._sosMarkers.values.toSet()};
    });
  }

  void _showSosNotification(SosData sos) {
    _notifOverlay?.remove();
    _notifOverlay = null;
    final overlay = Overlay.of(context);
    _notifOverlay = OverlayEntry(
      builder: (_) => Positioned(
        top: MediaQuery.of(context).padding.top + 8,
        left: 12, right: 12,
        child: Material(
          color: Colors.transparent,
          child: _SosNotificationBanner(
            sos: sos,
            onTap: () { _notifOverlay?.remove(); _notifOverlay = null; _showSOS(sos: sos); },
            onDismiss: () { _notifOverlay?.remove(); _notifOverlay = null; },
          ),
        ),
      ),
    );
    overlay.insert(_notifOverlay!);
    Timer(const Duration(seconds: 8), () { _notifOverlay?.remove(); _notifOverlay = null; });
  }

  void _showSOS({SosData? sos}) {
    final target = sos ?? (_state.sosPending.isNotEmpty ? _state.sosPending[0] : null);
    if (target == null) return;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A1A),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(children: [
          Icon(Icons.sos_rounded, color: AppColors.error, size: 28),
          SizedBox(width: 10),
          Text('SOS DARURAT', style: TextStyle(color: AppColors.error, fontWeight: FontWeight.w800, letterSpacing: 1.2)),
        ]),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _sosRow(Icons.device_hub_rounded, 'Tongkat', target.deviceCode),
            _sosRow(Icons.warning_amber_rounded, 'Tipe', target.auto ? 'Auto (Jatuh)' : 'Manual'),
            if (target.lat != null)
              _sosRow(Icons.location_on_rounded, 'Koordinat',
                  '${target.lat!.toStringAsFixed(5)}, ${target.lng!.toStringAsFixed(5)}'),
            _sosRow(Icons.access_time_rounded, 'Waktu',
                '${target.receivedAt.hour.toString().padLeft(2, '0')}:${target.receivedAt.minute.toString().padLeft(2, '0')}'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () { Navigator.pop(context); _state.sosPending.remove(target); _state.update(); },
            child: const Text('Tunda', style: TextStyle(color: Colors.grey, fontSize: 13)),
          ),
          if (target.lat != null)
            TextButton(
              onPressed: () {
                Navigator.pop(context);
                _mapCtrl?.animateCamera(CameraUpdate.newLatLngZoom(LatLng(target.lat!, target.lng!), 17));
              },
              child: const Text('Lihat Peta', style: TextStyle(color: AppColors.warning, fontSize: 13)),
            ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error, foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            ),
            onPressed: () async {
              Navigator.pop(context);
              await _api.confirmSOS(target.sosId);
              _state.sosPending.remove(target);
              _state.update();
              if (mounted) _showSnack('Bantuan dikonfirmasi');
            },
            child: const Text('Kirim Bantuan', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _sosRow(IconData icon, String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(children: [
      Icon(icon, size: 14, color: Colors.grey),
      const SizedBox(width: 8),
      Text('$label: ', style: const TextStyle(color: Colors.grey, fontSize: 12)),
      Expanded(child: Text(value, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600))),
    ]),
  );

  // ─────────────────────────────────────────────────────────
  // SEARCH
  // ─────────────────────────────────────────────────────────

  Future<void> doSearch() async {
    final q = _searchCtrl.text.trim();
    if (q.isEmpty) return;
    setState(() { _searching = true; _searchResults = []; });
    final results = await _api.searchPlace(q);
    setState(() { _searching = false; _searchResults = results; });
  }

  // ─────────────────────────────────────────────────────────
  // DEVICE & MAP
  // ─────────────────────────────────────────────────────────

  Future<void> _loadDevices() async {
    List<DeviceModel> list;
    if (_state.isAdmin) {
      list = await _api.getDevices();
    } else {
      final token = _state.accessToken;
      list = token != null ? await _api.getMyDevices(token) : await _api.getDevices();
    }
    _state.devices = list;
    if (_state.isAdmin) {
      _ws.connectAll(list.map((d) => d.deviceCode).toList());
      if (_state.currentDeviceCode.isEmpty && list.isNotEmpty) {
        _state.currentDeviceCode = list[0].deviceCode;
      }
    } else {
      if (_state.currentDeviceCode.isEmpty && list.isNotEmpty) {
        _switchDevice(list[0].deviceCode);
      }
    }
    _state.update();
  }

  void _switchDevice(String code) {
    if (code.isEmpty || code == _state.currentDeviceCode) return;
    final cleaned = AppState.cleanDeviceCode(code);
    _state.currentDeviceCode = cleaned;
    if (!_state.isAdmin) {
      _state.trailCoords = [];
      _state.trailDist = 0;
      _state.navOn = false;
      _navActive = false;
      _isSpeaking = false;
    }
    _ws.connect(cleaned);
    _loadWifi();
    final dev = _state.devices.cast<DeviceModel?>()
        .firstWhere((d) => d!.deviceCode == code, orElse: () => null);
    if (dev != null) {
      _ttsIpCtrl.text = dev.ttsServerIp;
      _ttsPortCtrl.text = dev.ttsServerPort.toString();
    }
    final ds = _state.getDeviceState(cleaned);
    if (ds.gpsData != null) _state.gpsData = ds.gpsData;
    _state.update();
  }

  Future<void> _loadWifi() async {
    if (_state.currentDeviceCode.isEmpty) return;
    _state.wifiList = await _api.getWifi(_state.currentDeviceCode);
    _state.update();
  }

  Future<void> _createDotMarker() async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    const size = 28.0;
    canvas.drawCircle(const Offset(size / 2, size / 2), size / 2, Paint()..color = AppColors.primary.withOpacity(0.25));
    canvas.drawCircle(const Offset(size / 2, size / 2), 10, Paint()..color = Colors.white);
    canvas.drawCircle(const Offset(size / 2, size / 2), 7, Paint()..color = AppColors.primary);
    final picture = recorder.endRecording();
    final image = await picture.toImage(size.toInt(), size.toInt());
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    if (mounted) setState(() => _dotMarker = BitmapDescriptor.fromBytes(byteData!.buffer.asUint8List()));
  }

  void _updateUserMarker(double lat, double lng) {
    final dev = _state.currentDevice;
    final userName = _state.currentUser?.name ?? 'Pengguna';
    _markers = {
      ..._markers.where((m) => m.markerId.value != 'user'),
      Marker(
        markerId: const MarkerId('user'),
        position: LatLng(lat, lng),
        icon: _dotMarker ?? BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueOrange),
        infoWindow: InfoWindow(title: userName, snippet: '${_state.currentDeviceCode} | ${dev?.name ?? "Smart Cane"}'),
        zIndex: 10,
        anchor: const Offset(0.5, 0.5),
      ),
    };
  }

  void _updateAllDeviceMarkers() {
    if (!_state.isAdmin) return;
    final Set<Marker> dm = {};
    for (final device in _state.devices) {
      final gps = _state.getDeviceState(device.deviceCode).gpsData;
      if (gps != null && gps.lat != 0) {
        final isActive = device.deviceCode == _state.currentDeviceCode;
        dm.add(Marker(
          markerId: MarkerId('dev_${device.deviceCode}'),
          position: LatLng(gps.lat, gps.lng),
          icon: BitmapDescriptor.defaultMarkerWithHue(isActive ? BitmapDescriptor.hueOrange : BitmapDescriptor.hueCyan),
          infoWindow: InfoWindow(title: device.name, snippet: '${device.deviceCode} | ${device.owner}'),
          onTap: () => _switchDevice(device.deviceCode),
          zIndex: isActive ? 10 : 5,
        ));
      }
    }
    setState(() { _markers = {..._markers.where((m) => !m.markerId.value.startsWith('dev_')), ...dm}; });
  }

  void _updateTrailPolyline() {
    if (_state.trailCoords.isEmpty) {
      _polylines = _polylines.where((p) => p.polylineId.value != 'trail').toSet();
      return;
    }
    _polylines = {
      ..._polylines.where((p) => p.polylineId.value != 'trail'),
      Polyline(
        polylineId: const PolylineId('trail'),
        points: _state.trailCoords.map((c) => LatLng(c['lat']!, c['lng']!)).toList(),
        color: AppColors.success,
        width: 4, geodesic: true,
      ),
    };
  }

  void _showProfile() {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ProfileScreen()));
  }

  // ─────────────────────────────────────────────────────────
  // BUILD
  // ─────────────────────────────────────────────────────────

  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  Widget _buildMap() {
    return GoogleMap(
      mapType: MapType.normal,
      initialCameraPosition: const CameraPosition(target: LatLng(-2.9539, 104.7482), zoom: 14),
      markers: _markers,
      polylines: _polylines,
      myLocationButtonEnabled: false,
      zoomControlsEnabled: false,
      compassEnabled: true,
      mapToolbarEnabled: false,
      onMapCreated: (ctrl) {
        _mapCtrl = ctrl;
        _mapReady = true;
        if (mounted) setState(() {});
        if (_state.isAdmin) _updateAllDeviceMarkers();
      },
      onTap: _clickMode
          ? (pos) async {
              if (!_state.esp32Online) { _showSnack('ESP32 offline!'); setState(() => _clickMode = false); return; }
              final name = await _api.reverseGeo(pos.latitude, pos.longitude);
              selectDest(pos.latitude, pos.longitude, name);
              setState(() => _clickMode = false);
            }
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<AppState>(
      builder: (context, state, _) => Scaffold(
        key: _scaffoldKey,
        backgroundColor: AppColors.background,
        appBar: _buildAppBar(state),
        drawer: _buildDrawer(state),
        body: SafeArea(
          bottom: true,
          child: Column(children: [
            // ── MAP ──
            Flexible(
              flex: 55,
              child: Stack(children: [
                Positioned.fill(child: _buildMap()),
                if (!_mapReady)
                  const Positioned.fill(
                    child: ColoredBox(color: Colors.white,
                        child: Center(child: CircularProgressIndicator(color: AppColors.primary))),
                  ),
                if (state.gpsData != null && state.gpsData!.lat != 0)
                  Positioned(top: 8, left: 8, child: _SpeedHud(speed: state.gpsData!.speedKmh)),
                if (state.isAdmin && state.devices.length > 1)
                  Positioned(
                    top: 8, left: 65, right: 48,
                    child: _AdminDeviceSelector(
                      devices: state.devices, currentCode: state.currentDeviceCode,
                      deviceStates: state.deviceStates, onSelect: _switchDevice,
                    ),
                  ),
                if (state.navOn && state.navSteps.isNotEmpty && state.navIdx < state.navSteps.length
                    && (!state.isAdmin || state.devices.length <= 1))
                  Positioned(
                    top: 8,
                    left: MediaQuery.of(context).size.width / 2 - 85,
                    child: _TurnHud(step: state.navSteps[state.navIdx]),
                  ),
                Positioned(
                  top: 8, right: 8,
                  child: Column(children: [
                    _MapFab(icon: Icons.my_location_rounded, tooltip: 'Ke lokasi saya', onTap: () {
                      _autoFollow = true;
                      if (state.gpsData != null) _mapCtrl?.animateCamera(
                          CameraUpdate.newLatLngZoom(LatLng(state.gpsData!.lat, state.gpsData!.lng), 16));
                    }),
                    const SizedBox(height: 5),
                    _MapFab(
                      icon: _autoFollow ? Icons.lock_rounded : Icons.lock_open_rounded,
                      tooltip: _autoFollow ? 'Auto-follow aktif' : 'Auto-follow nonaktif',
                      active: _autoFollow,
                      onTap: () => setState(() => _autoFollow = !_autoFollow),
                    ),
                    const SizedBox(height: 5),
                    _MapFab(icon: Icons.add_rounded, tooltip: 'Zoom in', onTap: () => _mapCtrl?.animateCamera(CameraUpdate.zoomIn())),
                    const SizedBox(height: 5),
                    _MapFab(icon: Icons.remove_rounded, tooltip: 'Zoom out', onTap: () => _mapCtrl?.animateCamera(CameraUpdate.zoomOut())),
                  ]),
                ),
                if (state.isAdmin && state.sosPending.isNotEmpty)
                  Positioned(
                    bottom: 8, left: 8,
                    child: GestureDetector(
                      onTap: () => _showSOS(),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: _sosBlink ? AppColors.error : const Color(0xFFCC0000),
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: [BoxShadow(
                            color: _sosBlink ? AppColors.error.withOpacity(0.5) : AppColors.error.withOpacity(0.25),
                            blurRadius: _sosBlink ? 16 : 8, spreadRadius: _sosBlink ? 2 : 0, offset: const Offset(0, 3),
                          )],
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.sos_rounded, color: Colors.white, size: 12),
                          const SizedBox(width: 4),
                          Text('SOS ${state.sosPending.length}',
                              style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800)),
                        ]),
                      ),
                    ),
                  ),
                if (_clickMode)
                  Positioned(
                    bottom: 10, left: 50, right: 50,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(20)),
                      child: const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Icon(Icons.touch_app_rounded, color: Colors.white, size: 13),
                        SizedBox(width: 6),
                        Text('Tap peta untuk pilih tujuan', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w600)),
                      ]),
                    ),
                  ),
              ]),
            ),

            // ── BOTTOM PANEL ──
            Flexible(
              flex: 45,
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
                  boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 16, offset: const Offset(0, -4))],
                ),
                child: Column(children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: AppColors.primaryLight,
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
                    ),
                    child: Row(children: [
                      const Icon(Icons.navigation_rounded, size: 14, color: AppColors.primaryDark),
                      const SizedBox(width: 6),
                      const Text('NAVIGASI', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.primaryDark, letterSpacing: 0.5)),
                      const Spacer(),
                      Icon(Icons.circle, size: 5, color: state.esp32Online ? AppColors.success : AppColors.error),
                      const SizedBox(width: 4),
                      Text(state.esp32Online ? 'Online' : 'Offline',
                          style: TextStyle(fontSize: 9, fontWeight: FontWeight.w600,
                              color: state.esp32Online ? AppColors.success : AppColors.error)),
                    ]),
                  ),
                  Expanded(
                    child: NavTab(
                      state: state, api: _api,
                      searchCtrl: _searchCtrl, ttsCtrl: _ttsCtrl,
                      searchResults: _searchResults, searching: _searching,
                      clickMode: _clickMode,
                      onSearch: doSearch, onSelectDest: selectDest,
                      onToggleClick: () => setState(() => _clickMode = !_clickMode),
                      onStopNav: stopNav,
                      fmtDist: fmtDist, fmtDur: fmtDur,
                      showSnack: showSnack,
                    ),
                  ),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────
  // DRAWER & APP BAR
  // ─────────────────────────────────────────────────────────

  PreferredSizeWidget _buildAppBar(AppState state) {
    return AppBar(
      backgroundColor: Colors.white, elevation: 0,
      surfaceTintColor: Colors.transparent,
      systemOverlayStyle: SystemUiOverlayStyle.dark,
      centerTitle: false, toolbarHeight: 52, titleSpacing: 0,
      leading: IconButton(
        icon: const Icon(Icons.menu_rounded, size: 22, color: AppColors.textPrimary),
        onPressed: () => _scaffoldKey.currentState?.openDrawer(),
        padding: EdgeInsets.zero,
      ),
      title: Row(children: [
        Container(
          width: 32, height: 32,
          decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(9)),
          child: const Center(child: Icon(Icons.accessible_forward, color: Colors.white, size: 17)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
            Row(children: [
              const Text('Smart Cane', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.textPrimary, letterSpacing: -0.3)),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.primaryLight, borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: AppColors.primary.withOpacity(0.3)),
                ),
                child: Text(state.isAdmin ? 'ADMIN' : 'USER',
                    style: const TextStyle(fontSize: 8, fontWeight: FontWeight.w800, color: AppColors.primaryDark, letterSpacing: 0.5)),
              ),
            ]),
            Text(state.currentDeviceCode.isNotEmpty ? state.currentDeviceCode : 'Belum ada tongkat',
                style: const TextStyle(fontSize: 10, color: AppColors.textSecondary, fontWeight: FontWeight.w400)),
          ]),
        ),
      ]),
      actions: [
        _StatusChip(status: state.esp32Online ? 'live' : 'offline', label: 'ESP32'),
        const SizedBox(width: 8),
      ],
    );
  }

  Widget _buildDrawer(AppState state) {
    final user = state.currentUser;
    return Drawer(
      width: MediaQuery.of(context).size.width * 0.78,
      child: SafeArea(
        child: Column(children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
            decoration: const BoxDecoration(color: AppColors.primary),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  width: 42, height: 42,
                  decoration: BoxDecoration(color: Colors.white.withOpacity(0.2), borderRadius: BorderRadius.circular(11)),
                  child: const Icon(Icons.accessible_forward_rounded, color: Colors.white, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(user?.name ?? 'Pengguna', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: Colors.white)),
                  const SizedBox(height: 2),
                  Text(user?.email ?? '', style: TextStyle(fontSize: 10, color: Colors.white.withOpacity(0.8)), overflow: TextOverflow.ellipsis),
                ])),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(color: Colors.white.withOpacity(0.2), borderRadius: BorderRadius.circular(5)),
                  child: Text(state.isAdmin ? 'ADMIN' : 'USER',
                      style: const TextStyle(fontSize: 8, fontWeight: FontWeight.w700, color: Colors.white, letterSpacing: 0.5)),
                ),
              ]),
              if (state.currentDeviceCode.isNotEmpty) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(color: Colors.white.withOpacity(0.15), borderRadius: BorderRadius.circular(6)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.router_rounded, size: 11, color: Colors.white.withOpacity(0.9)),
                    const SizedBox(width: 6),
                    Text(state.currentDeviceCode, style: TextStyle(fontSize: 10, color: Colors.white.withOpacity(0.9), fontWeight: FontWeight.w600)),
                  ]),
                ),
              ],
            ]),
          ),
          Expanded(
            child: ListView(padding: const EdgeInsets.symmetric(vertical: 8), children: [
              _DrawerItem(icon: Icons.monitor_heart_rounded, label: 'Status Perangkat',
                  subtitle: state.esp32Online ? 'Online' : 'Offline',
                  statusColor: state.esp32Online ? AppColors.success : AppColors.error,
                  onTap: () { Navigator.pop(context); _showStatusSheet(state); }),
              _DrawerItem(icon: Icons.wifi_rounded, label: 'WiFi Tersimpan',
                  subtitle: '${state.wifiList.length} jaringan',
                  onTap: () { Navigator.pop(context); _showConfigSheet(state); }),
              _DrawerItem(icon: Icons.settings_rounded, label: 'Konfigurasi',
                  subtitle: 'Tongkat & TTS',
                  onTap: () { Navigator.pop(context); _showConfigSheet(state); }),
              _DrawerItem(icon: Icons.person_rounded, label: 'Profil',
                  subtitle: user?.email ?? '',
                  onTap: () { Navigator.pop(context); _showProfile(); }),
              const Divider(height: 16, indent: 16, endIndent: 16),
              if (state.isAdmin) ...[
                _DrawerItem(icon: Icons.admin_panel_settings_rounded, label: 'Admin Panel',
                    subtitle: '${state.devices.length} tongkat dipantau',
                    onTap: () { Navigator.pop(context); _showAdminSheet(state); }),
                if (state.sosPending.isNotEmpty)
                  _DrawerItem(icon: Icons.sos_rounded, label: 'SOS Aktif',
                      subtitle: '${state.sosPending.length} alert', statusColor: AppColors.error,
                      onTap: () { Navigator.pop(context); _showSOS(); }),
                const Divider(height: 16, indent: 16, endIndent: 16),
              ],
              _DrawerItem(icon: Icons.add_circle_outline_rounded, label: 'Tambah Tongkat',
                  subtitle: 'Daftarkan perangkat baru',
                  onTap: () { Navigator.pop(context); _showAddDevice(); }),
            ]),
          ),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: AppColors.border))),
            child: Row(children: [
              Icon(Icons.info_outline_rounded, size: 14, color: AppColors.textSecondary),
              const SizedBox(width: 8),
              Text('Smart Cane v1.0', style: TextStyle(fontSize: 10, color: AppColors.textSecondary)),
            ]),
          ),
        ]),
      ),
    );
  }

  void _showStatusSheet(AppState state) => showModalBottomSheet(
    context: context, backgroundColor: Colors.white, isScrollControlled: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
    builder: (_) => DraggableScrollableSheet(
      initialChildSize: 0.7, maxChildSize: 0.9, minChildSize: 0.4, expand: false,
      builder: (_, sc) => SingleChildScrollView(
        controller: sc, padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(2)))),
          const SizedBox(height: 16),
          const Text('Status Perangkat', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
          const SizedBox(height: 16),
          StatusTab(
            state: state, polylines: _polylines, fmtDist: fmtDist,
            onClearTrail: () {
              state.trailCoords = []; state.trailDist = 0;
              _polylines = _polylines.where((p) => p.polylineId.value != 'trail').toSet();
              state.update(); Navigator.pop(context);
            },
          ),
        ]),
      ),
    ),
  );

  void _showConfigSheet(AppState state) => showModalBottomSheet(
    context: context, backgroundColor: Colors.white, isScrollControlled: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
    builder: (_) => DraggableScrollableSheet(
      initialChildSize: 0.7, maxChildSize: 0.9, minChildSize: 0.4, expand: false,
      builder: (_, sc) => SingleChildScrollView(
        controller: sc, padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(2)))),
          const SizedBox(height: 16),
          const Text('Konfigurasi', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
          const SizedBox(height: 16),
          ConfigTab(
            state: state, api: _api, ws: _ws,
            ttsIpCtrl: _ttsIpCtrl, ttsPortCtrl: _ttsPortCtrl,
            wifiSsidCtrl: _wifiSsidCtrl, wifiPassCtrl: _wifiPassCtrl,
            onSwitchDevice: _switchDevice, onAddDevice: _showAddDevice,
            onLoadDevices: _loadDevices, onLoadWifi: _loadWifi, showSnack: showSnack,
          ),
        ]),
      ),
    ),
  );

  void _showAdminSheet(AppState state) => showModalBottomSheet(
    context: context, backgroundColor: Colors.white, isScrollControlled: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
    builder: (_) => DraggableScrollableSheet(
      initialChildSize: 0.7, maxChildSize: 0.9, minChildSize: 0.4, expand: false,
      builder: (_, sc) => SingleChildScrollView(
        controller: sc, padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(2)))),
          const SizedBox(height: 16),
          const Text('Admin Panel', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
          const SizedBox(height: 16),
          AdminConfigTab(
            state: state, api: _api, ws: _ws,
            ttsIpCtrl: _ttsIpCtrl, ttsPortCtrl: _ttsPortCtrl,
            onSwitchDevice: _switchDevice, onLoadDevices: _loadDevices,
            showSnack: showSnack, onShowSos: () => _showSOS(),
          ),
        ]),
      ),
    ),
  );

  void _showAddDevice() {
    final isAdmin = _state.isAdmin;
    final codeCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final ownerCtrl = TextEditingController();
    showModalBottomSheet(
      context: context, isScrollControlled: true, backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (_) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(2)))),
            const SizedBox(height: 16),
            Text(isAdmin ? 'Daftarkan Tongkat Baru' : 'Tambah Tongkat',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
            const SizedBox(height: 14),
            _ProTextField(controller: codeCtrl, label: 'Kode Perangkat *', hint: 'netrix001'),
            if (isAdmin) ...[
              const SizedBox(height: 12),
              _ProTextField(controller: nameCtrl, label: 'Nama Tongkat *', hint: 'Tongkat Smart #1'),
              const SizedBox(height: 12),
              _ProTextField(controller: ownerCtrl, label: 'Pemilik (opsional)', hint: 'Nama pemilik...'),
            ],
            const SizedBox(height: 20),
            Row(children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(context),
                  style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: AppColors.border),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      padding: const EdgeInsets.symmetric(vertical: 12)),
                  child: const Text('Batal', style: TextStyle(color: AppColors.textSecondary, fontWeight: FontWeight.w600, fontSize: 13)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary, foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      elevation: 0, padding: const EdgeInsets.symmetric(vertical: 12)),
                  onPressed: () async {
                    final code = AppState.cleanDeviceCode(codeCtrl.text.trim());
                    if (code.isEmpty) { _showSnack('Kode tongkat wajib diisi'); return; }
                    if (isAdmin) {
                      final name = nameCtrl.text.trim();
                      if (name.isEmpty) { _showSnack('Nama tongkat wajib diisi'); return; }
                      final result = await _api.createDevice(code, name, ownerCtrl.text.trim());
                      if (result['success'] == true) {
                        Navigator.pop(context);
                        _showSnack('Tongkat "$code" berhasil didaftarkan');
                        await _loadDevices();
                        _switchDevice(code);
                      } else {
                        _showSnack(result['message'] ?? 'Gagal mendaftarkan');
                      }
                    } else {
                      final token = _state.accessToken;
                      if (token == null) { _showSnack('Silakan login ulang'); return; }
                      final result = await _api.claimDevice(code, token);
                      if (result['success'] == true) {
                        Navigator.pop(context);
                        _showSnack(result['message'] ?? 'Tongkat berhasil ditambahkan');
                        await _loadDevices();
                        _switchDevice(code);
                      } else {
                        _showSnack(result['message'] ?? 'Gagal menambahkan tongkat');
                      }
                    }
                  },
                  child: Text(isAdmin ? 'Daftarkan' : 'Tambah',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// ADMIN CONFIG TAB
// ─────────────────────────────────────────────────────────────

class AdminConfigTab extends StatelessWidget {
  final AppState state;
  final ApiService api;
  final WsService ws;
  final TextEditingController ttsIpCtrl;
  final TextEditingController ttsPortCtrl;
  final void Function(String) onSwitchDevice;
  final Future<void> Function() onLoadDevices;
  final void Function(String) showSnack;
  final VoidCallback onShowSos;

  const AdminConfigTab({
    super.key,
    required this.state, required this.api, required this.ws,
    required this.ttsIpCtrl, required this.ttsPortCtrl,
    required this.onSwitchDevice, required this.onLoadDevices,
    required this.showSnack, required this.onShowSos,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (state.sosPending.isNotEmpty) ...[
          _SectionLabel('SOS AKTIF'),
          const SizedBox(height: 8),
          ...state.sosPending.map((sos) => _SosPendingCard(
            sos: sos,
            onConfirm: () async {
              await api.confirmSOS(sos.sosId);
              state.sosPending.remove(sos);
              state.update();
              showSnack('SOS dikonfirmasi');
            },
            onLocate: () { if (sos.lat != null) onShowSos(); },
          )),
          const SizedBox(height: 16),
        ],
        _SectionLabel('TONGKAT DIPANTAU'),
        const SizedBox(height: 8),
        ...state.devices.map((d) {
          final ds = state.getDeviceState(d.deviceCode);
          return _AdminDeviceCard(
            device: d, deviceState: ds,
            isActive: d.deviceCode == state.currentDeviceCode,
            onTap: () => onSwitchDevice(d.deviceCode),
            onRemove: () async {
              ws.disconnectDevice(d.deviceCode);
              await api.deleteDevice(d.deviceCode);
              await onLoadDevices();
              showSnack('Dihapus: ${d.deviceCode}');
            },
          );
        }),
        const SizedBox(height: 8),
        ElevatedButton.icon(
          onPressed: () {
            final codeCtrl = TextEditingController();
            showModalBottomSheet(
              context: context, backgroundColor: Colors.white,
              shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
              builder: (_) => Padding(
                padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom + 24, left: 20, right: 20, top: 16),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Tambah Pantauan', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                  const SizedBox(height: 16),
                  TextField(
                    controller: codeCtrl,
                    decoration: InputDecoration(
                      labelText: 'Kode Perangkat', hintText: 'netrix001',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.primary, width: 1.5)),
                      filled: true, fillColor: AppColors.inputBg,
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          padding: const EdgeInsets.symmetric(vertical: 14)),
                      onPressed: () async {
                        final code = AppState.cleanDeviceCode(codeCtrl.text.trim());
                        if (code.isEmpty) return;
                        Navigator.pop(context);
                        final token = state.accessToken;
                        if (token != null) {
                          final result = await api.claimDevice(code, token);
                          if (result['success'] == true) {
                            onSwitchDevice(code);
                            await onLoadDevices();
                            showSnack('Pantau: $code');
                          } else {
                            showSnack(result['message'] ?? 'Gagal menambahkan');
                          }
                        }
                      },
                      child: const Text('Mulai Pantau', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ]),
              ),
            );
          },
          icon: const Icon(Icons.add_rounded, size: 15),
          label: const Text('Tambah Tongkat Pantauan', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary, foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            elevation: 0, padding: const EdgeInsets.symmetric(vertical: 12),
            minimumSize: const Size(double.infinity, 44),
          ),
        ),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────
// SMALL WIDGETS
// ─────────────────────────────────────────────────────────────

class _SosNotificationBanner extends StatefulWidget {
  final SosData sos;
  final VoidCallback onTap;
  final VoidCallback onDismiss;
  const _SosNotificationBanner({required this.sos, required this.onTap, required this.onDismiss});
  @override
  State<_SosNotificationBanner> createState() => _SosNotificationBannerState();
}

class _SosNotificationBannerState extends State<_SosNotificationBanner>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<Offset> _slide;
  late Animation<double> _fade;
  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 400));
    _slide = Tween<Offset>(begin: const Offset(0, -1), end: Offset.zero)
        .animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOutBack));
    _fade = CurvedAnimation(parent: _ctrl, curve: Curves.easeIn);
    _ctrl.forward();
  }
  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    return SlideTransition(
      position: _slide,
      child: FadeTransition(
        opacity: _fade,
        child: GestureDetector(
          onTap: widget.onTap,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF1A1A1A),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.error, width: 1.5),
              boxShadow: [BoxShadow(color: AppColors.error.withOpacity(0.4), blurRadius: 20, offset: const Offset(0, 4))],
            ),
            child: Row(children: [
              Container(width: 42, height: 42,
                decoration: BoxDecoration(color: AppColors.error, borderRadius: BorderRadius.circular(12)),
                child: const Icon(Icons.sos_rounded, color: Colors.white, size: 22)),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('SOS DARURAT', style: TextStyle(color: AppColors.error, fontWeight: FontWeight.w800, fontSize: 13, letterSpacing: 0.5)),
                const SizedBox(height: 2),
                Text('Tongkat: ${widget.sos.deviceCode}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                Text(widget.sos.auto ? 'Auto (Jatuh)' : 'Manual', style: const TextStyle(color: Colors.white54, fontSize: 11)),
              ])),
              GestureDetector(onTap: widget.onDismiss, child: const Icon(Icons.close, color: Colors.white54, size: 18)),
            ]),
          ),
        ),
      ),
    );
  }
}

class _AdminDeviceSelector extends StatelessWidget {
  final List<DeviceModel> devices;
  final String currentCode;
  final Map<String, DeviceGpsState> deviceStates;
  final void Function(String) onSelect;
  const _AdminDeviceSelector({required this.devices, required this.currentCode, required this.deviceStates, required this.onSelect});
  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: devices.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final d = devices[i];
          final isActive = d.deviceCode == currentCode;
          final ds = deviceStates[d.deviceCode];
          final isLive = ds?.wsStatus == 'live';
          final hasSos = ds?.sosPending.isNotEmpty ?? false;
          return GestureDetector(
            onTap: () => onSelect(d.deviceCode),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: isActive ? AppColors.primary : Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: hasSos ? Border.all(color: AppColors.error, width: 1.5)
                    : Border.all(color: isActive ? Colors.transparent : AppColors.border.withOpacity(0.5)),
                boxShadow: [
                  BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 8, offset: const Offset(0, 2)),
                  if (isActive) BoxShadow(color: AppColors.primary.withOpacity(0.3), blurRadius: 8, offset: const Offset(0, 2)),
                ],
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Container(width: 7, height: 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: hasSos ? AppColors.error : isLive ? AppColors.success : AppColors.textSecondary,
                    boxShadow: [if (isLive) BoxShadow(color: AppColors.success.withOpacity(0.4), blurRadius: 4, spreadRadius: 1)],
                  )),
                const SizedBox(width: 6),
                Text(d.deviceCode, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: isActive ? Colors.white : AppColors.textPrimary)),
              ]),
            ),
          );
        },
      ),
    );
  }
}

class _AdminDeviceCard extends StatelessWidget {
  final DeviceModel device;
  final DeviceGpsState deviceState;
  final bool isActive;
  final VoidCallback onTap;
  final VoidCallback onRemove;
  const _AdminDeviceCard({required this.device, required this.deviceState, required this.isActive, required this.onTap, required this.onRemove});
  @override
  Widget build(BuildContext context) {
    final isLive = deviceState.wsStatus == 'live';
    final gps = deviceState.gpsData;
    final hasSos = deviceState.sosPending.isNotEmpty;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: hasSos ? const Color(0xFFFEF2F2) : isActive ? AppColors.primaryLight : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: hasSos ? AppColors.error.withOpacity(0.5) : isActive ? AppColors.primary.withOpacity(0.3) : AppColors.border.withOpacity(0.5),
            width: hasSos ? 1.5 : 1,
          ),
        ),
        child: Row(children: [
          Container(width: 34, height: 34,
            decoration: BoxDecoration(color: isLive ? const Color(0xFFECFDF5) : AppColors.inputBg, borderRadius: BorderRadius.circular(9)),
            child: Icon(Icons.accessible_forward_rounded, size: 16, color: isLive ? AppColors.success : AppColors.textSecondary)),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Flexible(child: Text(device.name, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textPrimary), overflow: TextOverflow.ellipsis)),
              if (hasSos) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(color: AppColors.error, borderRadius: BorderRadius.circular(6)),
                  child: Text('SOS ${deviceState.sosPending.length}', style: const TextStyle(color: Colors.white, fontSize: 7, fontWeight: FontWeight.w800)),
                ),
              ],
            ]),
            const SizedBox(height: 1),
            Text(device.deviceCode, style: const TextStyle(fontSize: 9, color: AppColors.primaryDark, fontWeight: FontWeight.w500)),
            Text(
              '${isLive ? "LIVE" : "OFFLINE"}${gps != null ? " | ${gps.lat.toStringAsFixed(4)}, ${gps.lng.toStringAsFixed(4)}" : ""}',
              style: TextStyle(fontSize: 9, color: isLive ? AppColors.success : AppColors.textSecondary),
            ),
          ])),
          if (isActive)
            Container(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(6)),
              child: const Text('Aktif', style: TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.w700))),
          const SizedBox(width: 6),
          GestureDetector(
            onTap: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (_) => AlertDialog(
                  backgroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  title: const Text('Hapus dari pantauan?', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  content: Text('Tongkat "${device.deviceCode}" tidak lagi dipantau.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal', style: TextStyle(color: AppColors.primary))),
                    TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Hapus', style: TextStyle(color: AppColors.error, fontWeight: FontWeight.w700))),
                  ],
                ),
              );
              if (ok == true) onRemove();
            },
            child: Container(width: 26, height: 26,
              decoration: BoxDecoration(color: AppColors.error.withOpacity(0.08), borderRadius: BorderRadius.circular(7)),
              child: const Icon(Icons.delete_outline_rounded, size: 13, color: AppColors.error)),
          ),
        ]),
      ),
    );
  }
}

class _SosPendingCard extends StatelessWidget {
  final SosData sos;
  final VoidCallback onConfirm;
  final VoidCallback onLocate;
  const _SosPendingCard({required this.sos, required this.onConfirm, required this.onLocate});
  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF1F0),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.error, width: 1.5),
      ),
      child: Row(children: [
        const Icon(Icons.sos_rounded, color: AppColors.error, size: 24),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(sos.deviceCode, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.error)),
          Text(sos.auto ? 'Auto - Jatuh terdeteksi' : 'Manual - Tombol SOS',
              style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
        ])),
        if (sos.lat != null)
          GestureDetector(
            onTap: onLocate,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              margin: const EdgeInsets.only(right: 6),
              decoration: BoxDecoration(color: AppColors.warning, borderRadius: BorderRadius.circular(8)),
              child: const Text('Peta', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
            ),
          ),
        GestureDetector(
          onTap: onConfirm,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(color: AppColors.error, borderRadius: BorderRadius.circular(8)),
            child: const Text('Konfirmasi', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
          ),
        ),
      ]),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String text;
  const _SectionLabel(this.text);
  @override
  Widget build(BuildContext context) {
    return Text(text, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.textSecondary, letterSpacing: 0.8));
  }
}

class _SpeedHud extends StatelessWidget {
  final double speed;
  const _SpeedHud({required this.speed});
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 50,
      padding: const EdgeInsets.symmetric(vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white, borderRadius: BorderRadius.circular(10),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.07), blurRadius: 8, offset: const Offset(0, 2))],
        border: Border.all(color: AppColors.border.withOpacity(0.4)),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(speed.toStringAsFixed(1), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.textPrimary, letterSpacing: -0.5)),
        const Text('km/h', style: TextStyle(fontSize: 7.5, color: AppColors.textSecondary, fontWeight: FontWeight.w500, letterSpacing: 0.3)),
      ]),
    );
  }
}

class _TurnHud extends StatelessWidget {
  final NavStep step;
  const _TurnHud({required this.step});
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 180,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.white, borderRadius: BorderRadius.circular(14),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.08), blurRadius: 12, offset: const Offset(0, 3))],
        border: Border.all(color: AppColors.primary.withOpacity(0.15)),
      ),
      child: Row(children: [
        Container(width: 34, height: 34,
          decoration: BoxDecoration(color: AppColors.primaryLight, borderRadius: BorderRadius.circular(10)),
          child: Center(child: Text(step.icon, style: const TextStyle(fontSize: 18)))),
        const SizedBox(width: 10),
        Expanded(child: Text(step.name,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
            overflow: TextOverflow.ellipsis, maxLines: 2)),
      ]),
    );
  }
}

class _MapFab extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final bool active;
  final String? tooltip;
  const _MapFab({required this.icon, required this.onTap, this.active = false, this.tooltip});
  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip ?? '',
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 32, height: 32,
          decoration: BoxDecoration(
            color: active ? AppColors.primary : Colors.white,
            borderRadius: BorderRadius.circular(9),
            boxShadow: [
              BoxShadow(color: Colors.black.withOpacity(0.07), blurRadius: 8, offset: const Offset(0, 2)),
              if (active) BoxShadow(color: AppColors.primary.withOpacity(0.25), blurRadius: 6, offset: const Offset(0, 2)),
            ],
          ),
          child: Icon(icon, size: 15, color: active ? Colors.white : AppColors.textPrimary),
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  final String status;
  final String label;
  const _StatusChip({required this.status, required this.label});
  @override
  Widget build(BuildContext context) {
    final online = status == 'live';
    final warn = status == 'warn';
    final color = online ? AppColors.success : warn ? AppColors.warning : AppColors.error;
    final bg = online ? const Color(0xFFECFDF5) : warn ? const Color(0xFFFFFBEB) : const Color(0xFFFEF2F2);
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 12, horizontal: 2),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8), border: Border.all(color: color.withOpacity(0.2))),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 5, height: 5, decoration: BoxDecoration(
          color: color, shape: BoxShape.circle,
          boxShadow: [BoxShadow(color: color.withOpacity(0.4), blurRadius: 3, spreadRadius: 0.5)],
        )),
        const SizedBox(width: 4),
        Text('$label: ${online ? "ON" : warn ? "WRN" : "OFF"}',
            style: TextStyle(fontSize: 8, color: color, fontWeight: FontWeight.w700, letterSpacing: 0.3)),
      ]),
    );
  }
}

class _ProTextField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String hint;
  final bool obscure;
  final TextInputType? keyboard;
  const _ProTextField({required this.controller, required this.label, required this.hint, this.obscure = false, this.keyboard});
  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.textPrimary, letterSpacing: 0.2)),
      const SizedBox(height: 7),
      TextField(
        controller: controller, obscureText: obscure, keyboardType: keyboard,
        style: const TextStyle(fontSize: 13),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: TextStyle(fontSize: 13, color: AppColors.textSecondary.withOpacity(0.5)),
          isDense: true, filled: true, fillColor: AppColors.inputBg,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: AppColors.border.withOpacity(0.5))),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: AppColors.border.withOpacity(0.5))),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.primary, width: 1.5)),
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        ),
      ),
    ]);
  }
}

class _DrawerItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final String subtitle;
  final Color? statusColor;
  final VoidCallback onTap;
  const _DrawerItem({required this.icon, required this.label, required this.subtitle, this.statusColor, required this.onTap});
  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(children: [
          Container(width: 36, height: 36,
            decoration: BoxDecoration(color: AppColors.primaryLight, borderRadius: BorderRadius.circular(9)),
            child: Icon(icon, size: 17, color: AppColors.primaryDark)),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
            const SizedBox(height: 1),
            Text(subtitle, style: TextStyle(fontSize: 10, color: statusColor ?? AppColors.textSecondary), overflow: TextOverflow.ellipsis),
          ])),
          Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.textSecondary.withOpacity(0.5)),
        ]),
      ),
    );
  }
}