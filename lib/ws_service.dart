// lib/ws_service.dart
// Support multi-device connection untuk admin

import 'dart:async';
import 'dart:convert';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'models.dart';

class _DeviceWs {
  WebSocketChannel? channel;
  StreamSubscription? sub;
  Timer? retryTimer;
  int attempts = 0;
  bool disposed = false;
}

class WsService {
  final Map<String, _DeviceWs> _connections = {};
  String _baseWsUrl = '';
  final AppState state;

  WsService(this.state) {
    state.wsStatus = 'offline';
  }

  void init(String baseUrl) {
    try {
      final uri = Uri.parse(baseUrl.trim());
      final scheme = uri.scheme == 'https' ? 'wss' : 'ws';
      _baseWsUrl = '$scheme://${uri.host}:${uri.port}';
      state.addLog('✅ WS BASE URL: $_baseWsUrl');
    } catch (e) {
      state.addLog('❌ ERROR parsing base URL: $e');
    }
  }

  /// Connect satu perangkat (untuk user & admin)
  void connect(String deviceCode) {
    final clean = AppState.cleanDeviceCode(deviceCode);
    if (clean.isEmpty) {
      state.addLog('❌ DEVICE CODE KOSONG!');
      state.wsStatus = 'unavailable';
      state.update();
      return;
    }

    // Disconnect yang lama untuk kode yang sama
    _disconnectDevice(clean);

    final dws = _DeviceWs();
    _connections[clean] = dws;
    dws.disposed = false;
    dws.attempts = 0;

    _startConnection(clean, dws);
  }

  /// Connect banyak perangkat sekaligus (untuk admin)
  void connectAll(List<String> deviceCodes) {
    for (final code in deviceCodes) {
      if (!_connections.containsKey(code)) {
        connect(code);
      }
    }
  }

  /// Disconnect satu perangkat
  void _disconnectDevice(String code) {
    final dws = _connections.remove(code);
    if (dws != null) {
      dws.disposed = true;
      dws.retryTimer?.cancel();
      dws.sub?.cancel();
      dws.channel?.sink.close();
    }
  }

  void _startConnection(String code, _DeviceWs dws) {
    if (dws.disposed) return;
    if (_baseWsUrl.isEmpty) { state.addLog('❌ BASE URL BELUM INIT!'); return; }

    final url = '$_baseWsUrl/ws/$code';
    state.addLog('🚀 WS CONNECT: $url');

    if (!url.startsWith('ws://') && !url.startsWith('wss://')) {
      _handleFailure(code, dws);
      return;
    }

    Future.delayed(Duration.zero, () async {
      try {
        final uri = Uri.parse(url);
        dws.channel = WebSocketChannel.connect(uri);

        final ds = state.getDeviceState(code);
        ds.wsStatus = 'connecting';
        if (code == state.currentDeviceCode) {
          state.wsStatus = 'connecting';
        }
        state.update();

        dws.sub = dws.channel!.stream.listen(
          (raw) => _onMessage(code, raw),
          onError: (e) {
            state.addLog('❌ WS ERROR [$code]: $e');
            _handleFailure(code, dws);
          },
          onDone: () {
            state.addLog('⚠️ WS CLOSED [$code]');
            _handleFailure(code, dws);
          },
          cancelOnError: true,
        );

        Timer(const Duration(seconds: 2), () {
          if (!dws.disposed) {
            final ds2 = state.getDeviceState(code);
            if (ds2.wsStatus == 'connecting') {
              ds2.wsStatus = 'live';
              if (code == state.currentDeviceCode) state.wsStatus = 'live';
              state.addLog('✅ WS LIVE: $code');
              state.update();
            }
          }
        });
      } catch (e) {
        state.addLog('❌ CONNECT EXCEPTION [$code]: $e');
        _handleFailure(code, dws);
      }
    });
  }

  void _onMessage(String code, dynamic raw) {
    try {
      if (raw is! String) return;
      final msg = jsonDecode(raw);
      final type = msg['type'] ?? '';

      switch (type) {
        case 'init':
          _handleInit(code, msg['data']);
          break;

        case 'gps':
          if (msg['data'] != null) {
            final gps = GpsData.fromJson(msg['data']);
            state.updateDeviceGps(code, gps);

            // Update trail untuk current device
            if (code == state.currentDeviceCode && gps.lat != 0) {
              final prev = state.trailCoords.isNotEmpty ? state.trailCoords.last : null;
              if (prev == null || (prev['lat'] != gps.lat || prev['lng'] != gps.lng)) {
                state.trailCoords.add({'lat': gps.lat, 'lng': gps.lng});
              }
            }
          }
          break;

        case 'fall':
          final ds = state.getDeviceState(code);
          ds.fallCount++;
          if (code == state.currentDeviceCode) state.fallCount++;
          state.update();
          break;

        case 'sos':
          if (msg['data'] != null) {
            final sos = SosData.fromJson(msg['data']);
            // SOS hanya tampil untuk admin — dihandle di AppState.addSos
            state.addSos(sos);
          }
          break;

        case 'nav_arrived':
          final ds = state.getDeviceState(code);
          ds.navOn = false;
          if (code == state.currentDeviceCode) state.navOn = false;
          state.update();
          break;
      }
    } catch (e) {
      state.addLog('❌ PARSE ERROR [$code]: $e');
    }
  }

  void _handleInit(String code, dynamic data) {
    if (data == null) return;
    try {
      final ds = state.getDeviceState(code);
      if (data['gps'] != null) {
        final gps = GpsData.fromJson(data['gps']);
        ds.gpsData = gps;
        if (code == state.currentDeviceCode) state.gpsData = gps;
      }
      if (data['sos_pending'] != null) {
        for (var s in data['sos_pending']) {
          state.addSos(SosData.fromJson(s));
        }
      }
      state.update();
    } catch (e) {
      state.addLog('❌ INIT ERROR [$code]: $e');
    }
  }

  void _handleFailure(String code, _DeviceWs dws) {
    if (dws.disposed) return;
    dws.sub?.cancel();
    dws.channel?.sink.close();
    dws.sub = null;
    dws.channel = null;

    if (dws.attempts >= 5) {
      final ds = state.getDeviceState(code);
      ds.wsStatus = 'unavailable';
      if (code == state.currentDeviceCode) state.wsStatus = 'unavailable';
      state.addLog('❌ MAX RETRY [$code]');
      state.update();
      return;
    }

    dws.attempts++;
    final ds = state.getDeviceState(code);
    ds.wsStatus = 'offline';
    if (code == state.currentDeviceCode) state.wsStatus = 'offline';
    state.addLog('🔄 RETRY $code ${dws.attempts}/5');
    state.update();

    dws.retryTimer?.cancel();
    dws.retryTimer = Timer(const Duration(seconds: 5), () {
      if (!dws.disposed) _startConnection(code, dws);
    });
  }

  void disconnect() {
    for (final code in _connections.keys.toList()) {
      _disconnectDevice(code);
    }
    state.wsStatus = 'offline';
    state.addLog('👋 ALL WS DISCONNECTED');
    state.update();
  }

  void disconnectDevice(String code) {
    _disconnectDevice(code);
    if (code == state.currentDeviceCode) {
      state.wsStatus = 'offline';
      state.update();
    }
  }

  void dispose() => disconnect();
}