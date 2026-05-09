// lib/screen_widgets.dart
// Smart Cane – Tab Widgets (v4: role-based, yellow/white theme)

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'models.dart';
import 'api_service.dart';
import 'ws_service.dart';
import 'main.dart';

// ═══════════════════════════════════════════════════════
// NAV TAB (User: navigasi only, Admin: navigasi + TTS form)
// ═══════════════════════════════════════════════════════
class NavTab extends StatelessWidget {
  final AppState state;
  final ApiService api;
  final TextEditingController searchCtrl;
  final TextEditingController ttsCtrl;
  final List<Map<String, dynamic>> searchResults;
  final bool searching;
  final bool clickMode;
  final VoidCallback onSearch;
  final Future<void> Function(double, double, String) onSelectDest;
  final VoidCallback onToggleClick;
  final Future<void> Function() onStopNav;
  final String Function(double) fmtDist;
  final String Function(double) fmtDur;
  final void Function(String) showSnack;

  const NavTab({
    super.key,
    required this.state,
    required this.api,
    required this.searchCtrl,
    required this.ttsCtrl,
    required this.searchResults,
    required this.searching,
    required this.clickMode,
    required this.onSearch,
    required this.onSelectDest,
    required this.onToggleClick,
    required this.onStopNav,
    required this.fmtDist,
    required this.fmtDur,
    required this.showSnack,
  });

  @override
  Widget build(BuildContext context) {
    final noDevice = state.currentDeviceCode.isEmpty;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Info role
          if (state.isAdmin)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.primaryLight,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.primary.withOpacity(0.2)),
              ),
              child: Row(children: [
                Container(
                  width: 28, height: 28,
                  decoration: BoxDecoration(
                    color: AppColors.primary.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.admin_panel_settings_rounded, size: 14, color: AppColors.primary),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Admin: set rute untuk tongkat ${state.currentDeviceCode.isNotEmpty ? state.currentDeviceCode : "-"}',
                    style: const TextStyle(fontSize: 11, color: AppColors.primaryDark, fontWeight: FontWeight.w600),
                  ),
                ),
              ]),
            ),

          // ESP32 Offline Warning
          if (!state.esp32Online && state.currentDeviceCode.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.error.withOpacity(0.3)),
              ),
              child: Row(children: [
                Container(
                  width: 28, height: 28,
                  decoration: BoxDecoration(
                    color: AppColors.error.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.wifi_off_rounded, size: 14, color: AppColors.error),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'ESP32 offline - Set rute tidak tersedia',
                    style: TextStyle(fontSize: 11, color: AppColors.error, fontWeight: FontWeight.w600),
                  ),
                ),
              ]),
            ),

          if (noDevice)
            _NoDeviceCard(isAdmin: state.isAdmin)
          else ...[
            // ── Search bar ──
            Row(children: [
              Expanded(
                child: Container(
                  height: 46,
                  decoration: BoxDecoration(
                    color: AppColors.inputBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.border),
                    boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.02), blurRadius: 8, offset: const Offset(0, 2))],
                  ),
                  child: Row(children: [
                    const SizedBox(width: 12),
                    Icon(Icons.search_rounded, size: 18, color: AppColors.primary.withOpacity(0.6)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: searchCtrl,
                        decoration: const InputDecoration(
                          hintText: 'Cari lokasi tujuan...',
                          hintStyle: TextStyle(fontSize: 13, color: AppColors.textSecondary),
                          border: InputBorder.none,
                          isDense: true,
                        ),
                        style: const TextStyle(fontSize: 13, color: AppColors.textPrimary),
                        onSubmitted: (_) => onSearch(),
                      ),
                    ),
                  ]),
                ),
              ),
              const SizedBox(width: 8),
              _ActionIconButton(
                icon: Icons.search_rounded,
                onTap: onSearch,
                color: AppColors.primary,
              ),
              const SizedBox(width: 6),
              _ActionIconButton(
                icon: Icons.location_on_rounded,
                onTap: onToggleClick,
                color: clickMode ? AppColors.success : AppColors.textSecondary,
              ),
            ]),

            // Search results
            if (searching)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary)),
              ),
            if (searchResults.isNotEmpty) ...[
              const SizedBox(height: 6),
              Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                  boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.04), blurRadius: 10, offset: const Offset(0, 2))],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Column(
                    children: searchResults.asMap().entries.map((e) {
                      final i = e.key;
                      final r = e.value;
                      return Column(children: [
                        InkWell(
                          onTap: () => onSelectDest(r['lat'], r['lng'], r['name']),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                            child: Row(children: [
                              Container(
                                width: 28, height: 28,
                                decoration: BoxDecoration(
                                  color: AppColors.primaryLight,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Icon(Icons.place_rounded, size: 14, color: AppColors.primary),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(r['name'],
                                    style: const TextStyle(fontSize: 12, color: AppColors.textPrimary),
                                    overflow: TextOverflow.ellipsis),
                              ),
                            ]),
                          ),
                        ),
                        if (i < searchResults.length - 1)
                          Divider(height: 1, indent: 52, color: AppColors.border),
                      ]);
                    }).toList(),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 10),

            // ── Nav info ──
            if (!state.navOn)
              _NavPlaceholder(isAdmin: state.isAdmin)
            else ...[
              _NavInfoCard(state: state, fmtDist: fmtDist, fmtDur: fmtDur),
              const SizedBox(height: 10),
              if (state.navIdx < state.navSteps.length) ...[
                _CurrentStepCard(step: state.navSteps[state.navIdx], fmtDist: fmtDist),
                const SizedBox(height: 8),
                _StepListCard(steps: state.navSteps, currentIdx: state.navIdx, fmtDist: fmtDist),
              ],
              const SizedBox(height: 10),
              _DangerButton(
                label: 'Hentikan Navigasi',
                icon: Icons.stop_rounded,
                onTap: onStopNav,
              ),
            ],

            // ── TTS Section — Available for both Admin and User ──
            const SizedBox(height: 18),
            _SectionLabel('KIRIM TTS'),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border.withOpacity(0.6)),
                boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.02), blurRadius: 8, offset: const Offset(0, 2))],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    decoration: BoxDecoration(
                      color: AppColors.inputBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border.withOpacity(0.5)),
                    ),
                    child: TextField(
                      controller: ttsCtrl,
                      maxLines: 2,
                      decoration: InputDecoration(
                        hintText: 'Ketik teks untuk diucapkan...',
                        hintStyle: TextStyle(fontSize: 12, color: AppColors.textSecondary.withOpacity(0.5)),
                        border: InputBorder.none,
                        isDense: true,
                        contentPadding: const EdgeInsets.all(12),
                        prefixIcon: Padding(
                          padding: const EdgeInsets.only(left: 12, right: 8),
                          child: Icon(Icons.record_voice_over_rounded, size: 16, color: AppColors.primary.withOpacity(0.6)),
                        ),
                        prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
                      ),
                      style: const TextStyle(fontSize: 12, color: AppColors.textPrimary),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(
                      child: _PrimaryButton(
                        label: 'Kirim',
                        icon: Icons.send_rounded,
                        onTap: () async {
                          final t = ttsCtrl.text.trim();
                          if (t.isEmpty) return;
                          await api.sendTTS(state.currentDeviceCode, t);
                          showSnack('TTS terkirim');
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _SecondaryButton(
                        label: 'Queue',
                        icon: Icons.queue_rounded,
                        onTap: () async {
                          final t = ttsCtrl.text.trim();
                          if (t.isEmpty) return;
                          final s = await api.queueTTS(state.currentDeviceCode, t);
                          showSnack(s == 'queued' ? 'Queued' : 'Gagal');
                        },
                      ),
                    ),
                  ]),
                  const SizedBox(height: 12),
                  const Text('Perintah Cepat', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8, runSpacing: 8,
                    children: [
                      _PresetChip(label: 'Belok Kanan', onTap: () {
                        ttsCtrl.text = 'Belok kanan';
                        api.sendTTS(state.currentDeviceCode, 'Belok kanan');
                      }),
                      _PresetChip(label: 'Belok Kiri', onTap: () {
                        ttsCtrl.text = 'Belok kiri';
                        api.sendTTS(state.currentDeviceCode, 'Belok kiri');
                      }),
                      _PresetChip(label: 'Lurus', onTap: () {
                        ttsCtrl.text = 'Lurus terus';
                        api.sendTTS(state.currentDeviceCode, 'Lurus terus');
                      }),
                      _PresetChip(label: 'Tiba', onTap: () {
                        ttsCtrl.text = 'Anda telah tiba';
                        api.sendTTS(state.currentDeviceCode, 'Anda telah tiba');
                      }),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════
// STATUS TAB
// ═══════════════════════════════════════════════════════
class StatusTab extends StatelessWidget {
  final AppState state;
  final Set<Polyline> polylines;
  final String Function(double) fmtDist;
  final VoidCallback onClearTrail;

  const StatusTab({
    super.key,
    required this.state,
    required this.polylines,
    required this.fmtDist,
    required this.onClearTrail,
  });

  @override
  Widget build(BuildContext context) {
    final gps = state.gpsData;
    final hasGps = gps != null && gps.lat != 0;
    final obs = gps?.obstacleCm ?? 999;
    final obsPct = (1 - (obs / 200)).clamp(0.0, 1.0);
    final obsColor = obs <= 40
        ? AppColors.error
        : obs <= 100
            ? AppColors.warning
            : AppColors.success;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ESP32 Status
          _SectionLabel('STATUS PERANGKAT'),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: _ConnectionCard(label: 'ESP32', status: state.esp32Online ? 'live' : 'offline')),
            const SizedBox(width: 8),
            Expanded(child: _ConnectionCard(label: 'WebSocket', status: state.wsStatus)),
          ]),
          const SizedBox(height: 14),

          _SectionLabel('MONITOR'),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: _MonitorCard(
                icon: Icons.satellite_alt_rounded,
                label: 'Satelit',
                value: hasGps ? '${gps.satellites}' : '-',
                color: AppColors.success)),
            const SizedBox(width: 8),
            Expanded(child: _MonitorCard(
                icon: Icons.sensors_rounded,
                label: 'Halangan',
                value: hasGps && obs < 999 ? '${obs.toStringAsFixed(0)} cm' : '-',
                color: hasGps ? obsColor : AppColors.textSecondary)),
            const SizedBox(width: 8),
            Expanded(child: _MonitorCard(
                icon: Icons.warning_amber_rounded,
                label: 'Jatuh',
                value: '${state.fallCount}',
                color: AppColors.warning)),
            if (state.isAdmin) ...[
              const SizedBox(width: 8),
              Expanded(child: _MonitorCard(
                  icon: Icons.sos_rounded,
                  label: 'SOS',
                  value: '${state.sosTotal}',
                  color: AppColors.error)),
            ],
          ]),
          const SizedBox(height: 14),

          // Obstacle progress - only show when data available
          if (hasGps && obs < 999) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Jarak Halangan',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                      Text('${obs.toStringAsFixed(0)} cm',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: obsColor)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: obsPct,
                      backgroundColor: AppColors.inputBg,
                      valueColor: AlwaysStoppedAnimation<Color>(obsColor),
                      minHeight: 8,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],

          _SectionLabel('POSISI GPS'),
          const SizedBox(height: 8),
          if (!hasGps)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 20),
              decoration: BoxDecoration(
                color: AppColors.inputBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(children: [
                Icon(Icons.gps_off_rounded, size: 28, color: AppColors.textSecondary),
                const SizedBox(height: 8),
                const Text('Menunggu data GPS...',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
                const SizedBox(height: 4),
                const Text('Data akan muncul saat ESP32 mengirim lokasi',
                    style: TextStyle(fontSize: 10, color: AppColors.textSecondary)),
              ]),
            )
          else
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(children: [
                _GpsTile(label: 'Latitude', value: gps.lat.toStringAsFixed(6)),
                _GpsDivider(),
                _GpsTile(label: 'Longitude', value: gps.lng.toStringAsFixed(6)),
                _GpsDivider(),
                Row(children: [
                  Expanded(child: _GpsTile(label: 'HDOP', value: gps.hdop.toStringAsFixed(1))),
                  Container(width: 1, height: 40, color: AppColors.border),
                  Expanded(child: _GpsTile(label: 'Kecepatan', value: '${gps.speedKmh.toStringAsFixed(1)} km/h')),
                ]),
              ]),
            ),
          const SizedBox(height: 14),

          _SectionLabel('JEJAK PERJALANAN'),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: _InfoCard(
                icon: Icons.location_on_rounded,
                label: 'Titik',
                value: '${state.trailCoords.length}',
                color: AppColors.primary)),
            const SizedBox(width: 8),
            Expanded(child: _InfoCard(
                icon: Icons.straighten_rounded,
                label: 'Jarak Tempuh',
                value: fmtDist(state.trailDist),
                color: AppColors.info)),
          ]),
          const SizedBox(height: 10),
          _DangerButton(
            label: 'Hapus Jejak',
            icon: Icons.delete_sweep_rounded,
            onTap: () async => onClearTrail(),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════
// CONFIG TAB (role-based)
// ═══════════════════════════════════════════════════════
class ConfigTab extends StatelessWidget {
  final AppState state;
  final ApiService api;
  final WsService ws;
  final TextEditingController ttsIpCtrl;
  final TextEditingController ttsPortCtrl;
  final TextEditingController wifiSsidCtrl;
  final TextEditingController wifiPassCtrl;
  final void Function(String) onSwitchDevice;
  final VoidCallback? onAddDevice;
  final Future<void> Function() onLoadDevices;
  final Future<void> Function() onLoadWifi;
  final void Function(String) showSnack;

  const ConfigTab({
    super.key,
    required this.state,
    required this.api,
    required this.ws,
    required this.ttsIpCtrl,
    required this.ttsPortCtrl,
    required this.wifiSsidCtrl,
    required this.wifiPassCtrl,
    required this.onSwitchDevice,
    this.onAddDevice,
    required this.onLoadDevices,
    required this.onLoadWifi,
    required this.showSnack,
  });

  Future<void> _removeDevice(BuildContext context, String deviceCode) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Text('Lepas Tongkat?', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        content: Text(
          'Lepaskan tongkat "$deviceCode" dari akun Anda?\n\n'
          'Tongkat tidak akan dihapus dari sistem, hanya dilepas dari akun Anda. '
          'Anda bisa menambahkannya kembali kapan saja.',
          style: const TextStyle(fontSize: 12, color: AppColors.textPrimary, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal', style: TextStyle(color: AppColors.textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Lepaskan', style: TextStyle(color: AppColors.error, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    final token = state.accessToken;
    debugPrint('[ConfigTab] _removeDevice: deviceCode=$deviceCode, token=${token != null ? "ada" : "null"}');
    if (token == null) {
      showSnack('Silakan login ulang');
      return;
    }
    final result = await api.removeMyDevice(deviceCode, token);
    debugPrint('[ConfigTab] _removeDevice result: $result');
    if (result['success'] == true) {
      showSnack('Tongkat "$deviceCode" dilepas dari akun');
      state.currentDeviceCode = '';
      await onLoadDevices();
    } else {
      showSnack(result['message'] ?? 'Gagal melepas tongkat');
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Perangkat ──
          _SectionLabel('TONGKAT SAYA'),
          const SizedBox(height: 8),
          ...state.devices.map((d) => _DeviceCard(
                device: d,
                isActive: d.deviceCode == state.currentDeviceCode,
                onTap: () => onSwitchDevice(d.deviceCode),
              )),
          if (state.devices.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 14),
              alignment: Alignment.center,
              child: const Text(
                'Belum ada tongkat. Tambahkan tongkat di bawah.',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                textAlign: TextAlign.center,
              ),
            ),

          // Tombol Tambah Tongkat (untuk semua role)
          if (onAddDevice != null) ...[
            const SizedBox(height: 8),
            _PrimaryButton(
              label: state.isAdmin ? 'Daftarkan Tongkat Baru' : 'Tambah Tongkat',
              icon: Icons.add_rounded,
              onTap: () async => onAddDevice!(),
            ),
          ],

          // Tombol Lepas Tongkat (untuk user yang sudah punya tongkat)
          if (!state.isAdmin && state.currentDeviceCode.isNotEmpty) ...[
            const SizedBox(height: 8),
            _DangerButton(
              label: 'Lepas Tongkat (${state.currentDeviceCode})',
              icon: Icons.link_off_rounded,
              onTap: () => _removeDevice(context, state.currentDeviceCode),
            ),
          ],

          if (!state.isAdmin)
            Container(
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.primaryLight,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(children: [
                const Icon(Icons.info_outline_rounded, size: 13, color: AppColors.primaryDark),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Kode tongkat harus sudah didaftarkan oleh admin ke sistem. '
                    'Hubungi admin jika kode tongkat Anda belum terdaftar.',
                    style: TextStyle(fontSize: 10, color: AppColors.textSecondary),
                  ),
                ),
              ]),
            ),

          const SizedBox(height: 20),

          // ── WiFi ──
          _SectionLabel('WIFI TERSIMPAN'),
          const SizedBox(height: 8),
          if (state.wifiList.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 14),
              alignment: Alignment.center,
              child: const Text('Belum ada WiFi tersimpan',
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
            )
          else
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                children: state.wifiList.asMap().entries.map((entry) {
                  final i = entry.key;
                  final w = entry.value;
                  return Column(children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      child: Row(children: [
                        Container(
                          width: 30, height: 30,
                          decoration: BoxDecoration(
                            color: AppColors.primaryLight,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(Icons.wifi_rounded, size: 15, color: AppColors.primary),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(w.ssid,
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.textPrimary)),
                        ),
                        IconButton(
                          icon: const Icon(Icons.send_rounded, size: 14, color: AppColors.primary),
                          onPressed: () async {
                            final s = await api.sendWifi(state.currentDeviceCode, w.id);
                            showSnack(s == 'sent' ? 'WiFi dikirim' : 'MQTT offline');
                          },
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_rounded, size: 14, color: AppColors.error),
                          onPressed: () async {
                            await api.deleteWifi(state.currentDeviceCode, w.id);
                            showSnack('WiFi dihapus');
                            onLoadWifi();
                          },
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                        ),
                      ]),
                    ),
                    if (i < state.wifiList.length - 1)
                      Divider(height: 1, indent: 54, color: AppColors.border),
                  ]);
                }).toList(),
              ),
            ),
          const SizedBox(height: 12),
          _ConfigTextField(controller: wifiSsidCtrl, label: 'SSID', hint: 'Nama jaringan WiFi'),
          const SizedBox(height: 8),
          _ConfigTextField(controller: wifiPassCtrl, label: 'Password', hint: 'Password WiFi', obscure: true),
          const SizedBox(height: 8),
          _PrimaryButton(
            label: 'Tambah WiFi',
            icon: Icons.wifi_protected_setup_rounded,
            onTap: () async {
              final ssid = wifiSsidCtrl.text.trim();
              if (ssid.isEmpty) {
                showSnack('SSID wajib');
                return;
              }
              final ok = await api.addWifi(state.currentDeviceCode, ssid, wifiPassCtrl.text);
              if (ok) {
                showSnack('WiFi "$ssid" ditambah');
                wifiSsidCtrl.clear();
                wifiPassCtrl.clear();
                onLoadWifi();
              }
            },
          ),

          // ── Danger zone — ADMIN ONLY ──
          if (state.isAdmin) ...[
            const SizedBox(height: 20),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF1F0),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.error.withOpacity(0.3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(children: [
                    Icon(Icons.warning_amber_rounded, size: 14, color: AppColors.error),
                    SizedBox(width: 6),
                    Text('Zona Berbahaya',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.error, letterSpacing: 0.3)),
                  ]),
                  const SizedBox(height: 10),
                  _DangerButton(
                    label: 'Hapus Tongkat Ini',
                    icon: Icons.delete_forever_rounded,
                    onTap: () async {
                      final code = state.currentDeviceCode;
                      if (code.isEmpty) return;
                      final confirm = await showDialog<bool>(
                          context: context,
                          builder: (_) => AlertDialog(
                                backgroundColor: Colors.white,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                                title: const Text('Hapus Tongkat?',
                                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                                content: Text(
                                    'Hapus "$code" dari daftar? Tindakan ini tidak dapat dibatalkan.',
                                    style: const TextStyle(fontSize: 13, color: AppColors.textPrimary)),
                                actions: [
                                  TextButton(
                                      onPressed: () => Navigator.pop(context, false),
                                      child: const Text('Batal', style: TextStyle(color: AppColors.primary))),
                                  TextButton(
                                      onPressed: () => Navigator.pop(context, true),
                                      child: const Text('Hapus',
                                          style: TextStyle(color: AppColors.error, fontWeight: FontWeight.w700))),
                                ],
                              ));
                      if (confirm == true) {
                        await api.deleteDevice(code);
                        ws.disconnect();
                        state.currentDeviceCode = '';
                        await onLoadDevices();
                        showSnack('Dihapus: $code');
                      }
                    },
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════
// SHARED SMALL WIDGETS
// ═══════════════════════════════════════════════════════

class _SectionLabel extends StatelessWidget {
  final String text;
  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      Container(
        width: 3, height: 14,
        decoration: BoxDecoration(
          color: AppColors.primary,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
      const SizedBox(width: 8),
      Text(text,
          style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: AppColors.textSecondary,
              letterSpacing: 0.8)),
    ]);
  }
}

// ── Buttons ──────────────────────────────────────────────
class _PrimaryButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  const _PrimaryButton({required this.label, required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 16),
        label: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          elevation: 0,
          shadowColor: Colors.transparent,
          padding: const EdgeInsets.symmetric(vertical: 13),
        ),
      ),
    );
  }
}

class _SecondaryButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  const _SecondaryButton({required this.label, required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 16),
        label: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.primary,
          side: BorderSide(color: AppColors.primary.withOpacity(0.3)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          padding: const EdgeInsets.symmetric(vertical: 13),
        ),
      ),
    );
  }
}

class _DangerButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  const _DangerButton({required this.label, required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 16),
        label: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.error,
          side: BorderSide(color: AppColors.error.withOpacity(0.5)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          padding: const EdgeInsets.symmetric(vertical: 13),
        ),
      ),
    );
  }
}

class _ActionIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final Color color;

  const _ActionIconButton({required this.icon, required this.onTap, required this.color});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 46, height: 46,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(14),
          boxShadow: [BoxShadow(color: color.withOpacity(0.3), blurRadius: 8, offset: const Offset(0, 3))],
        ),
        child: Icon(icon, color: Colors.white, size: 18),
      ),
    );
  }
}

// ── Nav placeholder ───────────────────────────────────────
class _NoDeviceCard extends StatelessWidget {
  final bool isAdmin;
  const _NoDeviceCard({required this.isAdmin});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
      decoration: BoxDecoration(
        color: AppColors.primaryLight,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.primary.withOpacity(0.15)),
      ),
      child: Column(children: [
        Container(
          width: 44, height: 44,
          decoration: BoxDecoration(
            color: AppColors.primary.withOpacity(0.12),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(Icons.accessible_forward, size: 22, color: AppColors.primary),
        ),
        const SizedBox(height: 12),
        Text(
            isAdmin
                ? 'Pilih tongkat yang ingin dipantau'
                : 'Tidak ada tongkat. Hubungi admin.',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
            textAlign: TextAlign.center),
        const SizedBox(height: 4),
        Text(
            isAdmin
                ? 'Tambahkan tongkat di tab Admin'
                : 'Minta admin untuk menambahkan perangkat Anda',
            style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
            textAlign: TextAlign.center),
      ]),
    );
  }
}

class _NavPlaceholder extends StatelessWidget {
  final bool isAdmin;
  const _NavPlaceholder({required this.isAdmin});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
      decoration: BoxDecoration(
        color: AppColors.primaryLight,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.primary.withOpacity(0.12)),
      ),
      child: Column(children: [
        Container(
          width: 44, height: 44,
          decoration: BoxDecoration(
            color: AppColors.primary.withOpacity(0.12),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(Icons.navigation_rounded, size: 22, color: AppColors.primary),
        ),
        const SizedBox(height: 14),
        Text(
            isAdmin
                ? 'Set rute untuk tongkat aktif'
                : 'Cari tujuan untuk mulai navigasi',
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
        const SizedBox(height: 6),
        Text(
            isAdmin
                ? 'Set rute & TTS  |  Monitor posisi real-time'
                : 'Panduan suara otomatis  |  Deteksi keluar rute\n'
                    'Jejak real-time',
            style: const TextStyle(fontSize: 11, color: AppColors.textSecondary, height: 1.4),
            textAlign: TextAlign.center),
      ]),
    );
  }
}

class _NavInfoCard extends StatelessWidget {
  final AppState state;
  final String Function(double) fmtDist;
  final String Function(double) fmtDur;

  const _NavInfoCard({required this.state, required this.fmtDist, required this.fmtDur});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.primaryLight,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.primary.withOpacity(0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Container(
              width: 28, height: 28,
              decoration: BoxDecoration(
                color: AppColors.primary.withOpacity(0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.navigation_rounded, size: 14, color: AppColors.primary),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(state.destName,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                  overflow: TextOverflow.ellipsis),
            ),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: _MiniStatCard(
              label: 'Tersisa',
              value: fmtDist(state.navDistRemaining > 0 ? state.navDistRemaining : state.navDist),
              icon: Icons.straighten_rounded,
            )),
            const SizedBox(width: 8),
            Expanded(child: _MiniStatCard(label: 'Estimasi', value: fmtDur(state.navDuration), icon: Icons.access_time_rounded)),
          ]),
        ],
      ),
    );
  }
}

class _CurrentStepCard extends StatelessWidget {
  final NavStep step;
  final String Function(double) fmtDist;

  const _CurrentStepCard({required this.step, required this.fmtDist});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.03), blurRadius: 6, offset: const Offset(0, 2))],
      ),
      child: Row(children: [
        Container(
          width: 44, height: 44,
          decoration: BoxDecoration(
            color: AppColors.primaryLight,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Center(child: Text(step.icon, style: const TextStyle(fontSize: 22))),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(step.instruction,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                  maxLines: 2, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 2),
              Text(fmtDist(step.distance),
                  style: const TextStyle(fontSize: 10, color: AppColors.textSecondary)),
            ],
          ),
        ),
      ]),
    );
  }
}

class _StepListCard extends StatelessWidget {
  final List<NavStep> steps;
  final int currentIdx;
  final String Function(double) fmtDist;

  const _StepListCard({required this.steps, required this.currentIdx, required this.fmtDist});

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(maxHeight: 100),
      decoration: BoxDecoration(
        color: AppColors.inputBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(vertical: 4),
        itemCount: steps.length,
        itemBuilder: (_, i) {
          final s = steps[i];
          final isCurrent = i == currentIdx;
          final isDone = i < currentIdx;
          return Container(
            margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: isCurrent ? AppColors.primaryLight : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              border: isCurrent
                  ? const Border(left: BorderSide(color: AppColors.primary, width: 2.5))
                  : null,
            ),
            child: Row(children: [
              Text(s.icon, style: TextStyle(fontSize: 11, color: isDone ? AppColors.border : null)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  s.name.isNotEmpty ? s.name : s.type,
                  style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: isCurrent ? FontWeight.w600 : FontWeight.normal,
                      color: isDone ? AppColors.border : AppColors.textPrimary),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(fmtDist(s.distance),
                  style: TextStyle(fontSize: 9, color: isDone ? AppColors.border : AppColors.textSecondary)),
            ]),
          );
        },
      ),
    );
  }
}

// ── Status widgets ─────────────────────────────────────────
class _MonitorCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color color;

  const _MonitorCard({required this.icon, required this.label, required this.value, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border.withOpacity(0.5)),
      ),
      child: Column(children: [
        Container(
          width: 22, height: 22,
          decoration: BoxDecoration(
            color: color.withOpacity(0.1),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Icon(icon, size: 11, color: color),
        ),
        const SizedBox(height: 4),
        Text(value, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: color)),
        const SizedBox(height: 1),
        Text(label, style: const TextStyle(fontSize: 8, color: AppColors.textSecondary), textAlign: TextAlign.center),
      ]),
    );
  }
}

class _GpsTile extends StatelessWidget {
  final String label;
  final String value;
  const _GpsTile({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          Text(value, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
        ],
      ),
    );
  }
}

class _GpsDivider extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Divider(height: 1, color: AppColors.border);
  }
}

class _InfoCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color color;

  const _InfoCard({required this.icon, required this.label, required this.value, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border.withOpacity(0.5)),
      ),
      child: Row(children: [
        Container(
          width: 30, height: 30,
          decoration: BoxDecoration(
            color: color.withOpacity(0.1),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 14, color: color),
        ),
        const SizedBox(width: 8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
            Text(label, style: const TextStyle(fontSize: 9, color: AppColors.textSecondary)),
          ],
        ),
      ]),
    );
  }
}

class _ConnectionCard extends StatelessWidget {
  final String label;
  final String status;
  const _ConnectionCard({required this.label, required this.status});

  @override
  Widget build(BuildContext context) {
    final online = status == 'live';
    final warn = status == 'warn';
    final color = online ? AppColors.success : warn ? AppColors.warning : AppColors.error;
    final bg = online ? const Color(0xFFECFDF5) : warn ? const Color(0xFFFFFBEB) : const Color(0xFFFEF2F2);

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withOpacity(0.2)),
      ),
      child: Row(children: [
        Container(
          width: 8, height: 8,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            boxShadow: [BoxShadow(color: color.withOpacity(0.3), blurRadius: 4, spreadRadius: 0.5)],
          ),
        ),
        const SizedBox(width: 8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 9, color: AppColors.textSecondary, fontWeight: FontWeight.w500)),
            const SizedBox(height: 1),
            Text(online ? 'LIVE' : warn ? 'WARN' : 'OFFLINE',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: color, letterSpacing: 0.3)),
          ],
        ),
      ]),
    );
  }
}

// ── Device card ───────────────────────────────────────────
class _DeviceCard extends StatelessWidget {
  final DeviceModel device;
  final bool isActive;
  final VoidCallback onTap;

  const _DeviceCard({required this.device, required this.isActive, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isActive ? AppColors.primaryLight : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isActive ? AppColors.primary.withOpacity(0.3) : AppColors.border.withOpacity(0.5),
          ),
        ),
        child: Row(children: [
          Container(
            width: 34, height: 34,
            decoration: BoxDecoration(
              color: device.online ? const Color(0xFFECFDF5) : AppColors.inputBg,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(Icons.accessible_forward_rounded, size: 17,
                color: device.online ? AppColors.success : AppColors.textSecondary),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(device.name,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                const SizedBox(height: 2),
                Text(device.deviceCode,
                    style: const TextStyle(fontSize: 9, color: AppColors.primaryDark, fontWeight: FontWeight.w500)),
                Text(
                    '${device.owner.isNotEmpty ? device.owner : "-"} | '
                    '${device.online ? "Online" : "Offline"}',
                    style: const TextStyle(fontSize: 9, color: AppColors.textSecondary)),
              ],
            ),
          ),
          if (isActive)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: AppColors.primary,
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Text('Aktif',
                  style: TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.w700)),
            ),
        ]),
      ),
    );
  }
}

class _ConfigTextField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String hint;
  final bool obscure;
  final TextInputType? keyboard;

  const _ConfigTextField({
    required this.controller,
    required this.label,
    required this.hint,
    this.obscure = false,
    this.keyboard,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
        const SizedBox(height: 5),
        TextField(
          controller: controller,
          obscureText: obscure,
          keyboardType: keyboard,
          style: const TextStyle(fontSize: 13),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(fontSize: 13, color: AppColors.textSecondary.withOpacity(0.5)),
            isDense: true,
            filled: true,
            fillColor: AppColors.inputBg,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
            focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: AppColors.primary, width: 1.5)),
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          ),
        ),
      ],
    );
  }
}

// ── Chip widgets ──────────────────────────────────────────
class _PresetChip extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _PresetChip({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: AppColors.primaryLight,
          border: Border.all(color: AppColors.primary.withOpacity(0.2)),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(label,
            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: AppColors.primaryDark)),
      ),
    );
  }
}

// ── Mini stat card ────────────────────────────────────────
class _MiniStatCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;

  const _MiniStatCard({required this.label, required this.value, required this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border.withOpacity(0.6)),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.02), blurRadius: 4, offset: const Offset(0, 1))],
      ),
      child: Row(children: [
        Container(
          width: 24, height: 24,
          decoration: BoxDecoration(
            color: AppColors.primary.withOpacity(0.1),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Icon(icon, size: 12, color: AppColors.primary),
        ),
        const SizedBox(width: 8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
            Text(label, style: const TextStyle(fontSize: 9, color: AppColors.textSecondary)),
          ],
        ),
      ]),
    );
  }
}
