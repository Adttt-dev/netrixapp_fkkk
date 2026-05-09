// lib/login_screen.dart
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'models.dart';
import 'api_service.dart';
import 'main.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen>
    with SingleTickerProviderStateMixin {
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _usernameCtrl = TextEditingController();
  final _passwordConfirmCtrl = TextEditingController();
  final _deviceCodeCtrl = TextEditingController(); // kosong di awal
  final _deviceNameCtrl = TextEditingController();
  final _alamatCtrl = TextEditingController();
  final _namaKerabatCtrl = TextEditingController();
  final _alamatKerabatCtrl = TextEditingController();
  final _noKerabatCtrl = TextEditingController();

  final GoogleSignIn _googleSignIn = GoogleSignIn(
    scopes: ['email', 'profile'],
    serverClientId:
        '386066009636-h9m2t2p1j9ujbb94lkgrstl7dkrvd493.apps.googleusercontent.com',
  );

  bool _isLogin = true;
  bool _loading = false;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  String _role = 'user';
  String? _errorMessage;

  // Google register completion state
  bool _showGoogleCompleteForm = false;
  String? _googleIdToken;
  String? _googleEmail;
  String? _googleName;

  late AppState _appState;
  late ApiService _api;
  late AnimationController _animCtrl;
  late Animation<double> _fadeAnim;

  @override
  void initState() {
    super.initState();
    _appState = context.read<AppState>();
    _api = context.read<ApiService>();
    _animCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
    );
    _fadeAnim = CurvedAnimation(parent: _animCtrl, curve: Curves.easeInOut);
    _animCtrl.forward();
  }

  @override
  void dispose() {
    _animCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _nameCtrl.dispose();
    _usernameCtrl.dispose();
    _passwordConfirmCtrl.dispose();
    _deviceCodeCtrl.dispose();
    _deviceNameCtrl.dispose();
    _alamatCtrl.dispose();
    _namaKerabatCtrl.dispose();
    _alamatKerabatCtrl.dispose();
    _noKerabatCtrl.dispose();
    super.dispose();
  }

  void _setError(String? msg) => setState(() => _errorMessage = msg);

  void _setLoading(bool v) => setState(() {
        _loading = v;
        if (v) _errorMessage = null;
      });

  Future<void> _saveTokenAndNavigate(String token) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('access_token', token);
    final user = await _api.getMe(token);
    _appState.currentUser = user;
    _appState.accessToken = token;
    _appState.mqttOk = true;
    _appState.addLog('Login berhasil: ${user.name} (${user.role})');
    if (mounted) Navigator.of(context).pushReplacementNamed('/main');
  }

  Future<void> _login() async {
    final email = _emailCtrl.text.trim();
    final pass = _passwordCtrl.text;
    if (email.isEmpty || pass.isEmpty) {
      _setError('Email dan password wajib diisi');
      return;
    }
    _setLoading(true);
    try {
      final res = await _api.login(email, pass);
      await _saveTokenAndNavigate(res['access_token']);
    } catch (e) {
      _setError(e.toString().replaceAll('Exception: ', ''));
    }
    _setLoading(false);
  }

  Future<void> _googleLogin() async {
    _setLoading(true);
    try {
      await _googleSignIn.signOut();
      final account = await _googleSignIn.signIn();
      if (account == null) {
        _setLoading(false);
        return;
      }

      final auth = await account.authentication;
      final idToken = auth.idToken;
      if (idToken == null) {
        throw Exception('Tidak dapat memperoleh ID Token dari Google.');
      }

      // Try login first - if user exists, login directly
      try {
        String deviceCode = AppState.cleanDeviceCode(
            _deviceCodeCtrl.text.trim().isEmpty
                ? 'netrix001'
                : _deviceCodeCtrl.text.trim());

        final res = await _api.googleLogin(idToken, deviceCode: deviceCode);
        await _saveTokenAndNavigate(res['access_token']);
      } catch (e) {
        // If login fails (user not registered), show completion form
        final msg = e.toString();
        if (msg.contains('not found') || msg.contains('not registered') || msg.contains('404') || msg.contains('belum terdaftar')) {
          setState(() {
            _showGoogleCompleteForm = true;
            _googleIdToken = idToken;
            _googleEmail = account.email;
            _googleName = account.displayName ?? '';
            _nameCtrl.text = _googleName ?? '';
            _emailCtrl.text = _googleEmail ?? '';
          });
        } else {
          // User exists, login succeeded or other error
          // Try to navigate if we got a token
          _setError(msg.replaceAll('Exception: ', ''));
        }
      }
    } catch (e) {
      String msg = e.toString().replaceAll('Exception: ', '');
      if (msg.contains('network_error') || msg.contains('SocketException')) {
        msg = 'Tidak dapat terhubung ke server.';
      } else if (msg.contains('sign_in_failed') ||
          msg.contains('ApiException')) {
        msg =
            'Google Sign-In gagal. Pastikan SHA-1 sudah terdaftar di Firebase.';
      }
      _setError(msg);
    }
    _setLoading(false);
  }

  Future<void> _completeGoogleRegister() async {
    if (_nameCtrl.text.trim().isEmpty) {
      _setError('Nama wajib diisi');
      return;
    }
    if (_alamatCtrl.text.trim().isEmpty) {
      _setError('Alamat wajib diisi');
      return;
    }

    _setLoading(true);
    try {
      String deviceCode = AppState.cleanDeviceCode(
          _deviceCodeCtrl.text.trim().isEmpty ? '' : _deviceCodeCtrl.text.trim());

      final res = await _api.googleLogin(_googleIdToken!, deviceCode: deviceCode);
      await _saveTokenAndNavigate(res['access_token']);
    } catch (e) {
      _setError(e.toString().replaceAll('Exception: ', ''));
    }
    _setLoading(false);
  }

  Future<void> _register() async {
    if (_nameCtrl.text.trim().isEmpty ||
        _usernameCtrl.text.trim().isEmpty ||
        _emailCtrl.text.trim().isEmpty ||
        _passwordCtrl.text.isEmpty) {
      _setError('Nama, username, email, dan password wajib diisi');
      return;
    }
    if (_passwordCtrl.text != _passwordConfirmCtrl.text) {
      _setError('Password tidak cocok');
      return;
    }
    if (_passwordCtrl.text.length < 6) {
      _setError('Password minimal 6 karakter');
      return;
    }
    if (_role == 'user' && _deviceCodeCtrl.text.trim().isEmpty) {
      _setError('Kode tongkat wajib diisi untuk user');
      return;
    }

    String deviceCode = AppState.cleanDeviceCode(
        _deviceCodeCtrl.text.trim().isEmpty ? '' : _deviceCodeCtrl.text.trim());

    final user = User(
      id: 0,
      name: _nameCtrl.text.trim(),
      username: _usernameCtrl.text.trim(),
      email: _emailCtrl.text.trim(),
      role: _role,
      alamat: _alamatCtrl.text.trim().isNotEmpty
          ? _alamatCtrl.text.trim()
          : null,
      deviceCode: deviceCode,
      namaKerabat: _namaKerabatCtrl.text.trim().isNotEmpty
          ? _namaKerabatCtrl.text.trim()
          : null,
      alamatKerabat: _alamatKerabatCtrl.text.trim().isNotEmpty
          ? _alamatKerabatCtrl.text.trim()
          : null,
      noKerabat: _noKerabatCtrl.text.trim().isNotEmpty
          ? _noKerabatCtrl.text.trim()
          : null,
      isVerified: false,
    );

    _setLoading(true);
    try {
      await _api.register(user, _passwordCtrl.text, _passwordConfirmCtrl.text);
      // Device assignment sudah ditangani oleh backend saat register

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Registrasi berhasil! Silakan login.'),
            backgroundColor: AppColors.success,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        );
        setState(() {
          _isLogin = true;
          _errorMessage = null;
          _passwordCtrl.clear();
          _passwordConfirmCtrl.clear();
        });
        _animCtrl
          ..reset()
          ..forward();
      }
    } catch (e) {
      _setError(e.toString().replaceAll('Exception: ', ''));
    }
    _setLoading(false);
  }

  void _toggleMode() {
    _animCtrl.reset();
    setState(() {
      _isLogin = !_isLogin;
      _errorMessage = null;
      _showGoogleCompleteForm = false;
    });
    _animCtrl.forward();
  }

  @override
  Widget build(BuildContext context) {
    // Google complete form
    if (_showGoogleCompleteForm) {
      return _buildGoogleCompleteScreen();
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: FadeTransition(
              opacity: _fadeAnim,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _LogoHeader(),
                  const SizedBox(height: 36),
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: AppColors.border.withOpacity(0.5)),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withOpacity(0.06),
                          blurRadius: 24,
                          offset: const Offset(0, 10),
                        ),
                        BoxShadow(
                          color: Colors.black.withOpacity(0.03),
                          blurRadius: 40,
                          offset: const Offset(0, 16),
                        ),
                      ],
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildTabSwitcher(),
                          const SizedBox(height: 24),
                          if (_isLogin) ..._buildLoginForm(),
                          if (!_isLogin) ..._buildRegisterForm(),
                          if (_errorMessage != null) ...[
                            const SizedBox(height: 16),
                            _ErrorBanner(message: _errorMessage!),
                          ],
                          const SizedBox(height: 20),
                          if (_isLogin) ...[
                            _PrimaryButton(
                                label: 'Masuk',
                                loading: _loading,
                                onPressed: _login),
                            const SizedBox(height: 16),
                            _buildDivider(),
                            const SizedBox(height: 16),
                            _GoogleButton(
                                loading: _loading, onPressed: _googleLogin),
                          ] else ...[
                            _PrimaryButton(
                                label: 'Buat Akun',
                                loading: _loading,
                                onPressed: _register),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  TextButton(
                    onPressed: _loading ? null : _toggleMode,
                    child: Text(
                      _isLogin
                          ? 'Belum punya akun? Daftar sekarang'
                          : 'Sudah punya akun? Masuk',
                      style: TextStyle(
                        color: AppColors.primary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ── Google Complete Registration Screen ──
  Widget _buildGoogleCompleteScreen() {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: AppColors.textPrimary),
          onPressed: () {
            setState(() {
              _showGoogleCompleteForm = false;
              _googleIdToken = null;
            });
          },
        ),
        title: const Text(
          'Lengkapi Profil',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Info banner
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.primaryLight,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.primary.withOpacity(0.3)),
                ),
                child: Row(children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppColors.primary.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.person_add_rounded, size: 20, color: AppColors.primary),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Akun Google Terdeteksi',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _googleEmail ?? '',
                          style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF8E1),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFFFE082)),
                ),
                child: const Row(children: [
                  Icon(Icons.info_outline, size: 14, color: Color(0xFFF9A825)),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Lengkapi data berikut untuk menyelesaikan pendaftaran.',
                      style: TextStyle(fontSize: 11, color: Color(0xFF795548)),
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: 24),

              // Role selector
              _buildSectionLabel('PILIH ROLE'),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: _buildRoleCard(
                    'user', 'User', 'Pemakai tongkat',
                    Icons.person, _role == 'user',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _buildRoleCard(
                    'admin', 'Admin', 'Pemantau tongkat',
                    Icons.admin_panel_settings, _role == 'admin',
                  ),
                ),
              ]),
              const SizedBox(height: 20),

              _buildSectionLabel('INFORMASI PRIBADI'),
              const SizedBox(height: 10),
              _InputField(
                controller: _nameCtrl,
                label: 'Nama Lengkap *',
                hint: 'Nama kamu',
                prefixIcon: Icons.person_outline,
                enabled: !_loading,
              ),
              const SizedBox(height: 10),
              _InputField(
                controller: _alamatCtrl,
                label: 'Alamat *',
                hint: 'Alamat lengkap kamu',
                prefixIcon: Icons.home_outlined,
                enabled: !_loading,
              ),

              if (_role == 'user') ...[
                const SizedBox(height: 20),
                _buildSectionLabel('TONGKAT & KONTAK DARURAT'),
                const SizedBox(height: 10),
                _InputField(
                  controller: _deviceCodeCtrl,
                  label: 'Kode Tongkat',
                  hint: 'netrix001 (opsional)',
                  prefixIcon: Icons.device_hub_outlined,
                  enabled: !_loading,
                ),
                const SizedBox(height: 10),
                _InputField(
                  controller: _namaKerabatCtrl,
                  label: 'Nama Kerabat Darurat',
                  hint: 'Nama kerabat',
                  prefixIcon: Icons.people_outline,
                  enabled: !_loading,
                ),
                const SizedBox(height: 10),
                _InputField(
                  controller: _noKerabatCtrl,
                  label: 'No. Telepon Kerabat',
                  hint: '08xxxxxxxxxx',
                  keyboardType: TextInputType.phone,
                  prefixIcon: Icons.phone_outlined,
                  enabled: !_loading,
                ),
              ],

              if (_errorMessage != null) ...[
                const SizedBox(height: 16),
                _ErrorBanner(message: _errorMessage!),
              ],

              const SizedBox(height: 24),
              _PrimaryButton(
                label: 'Selesaikan Pendaftaran',
                loading: _loading,
                onPressed: _completeGoogleRegister,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSectionLabel(String label) {
    return Text(
      label,
      style: const TextStyle(
        fontSize: 10,
        fontWeight: FontWeight.w700,
        color: AppColors.textSecondary,
        letterSpacing: 1.2,
      ),
    );
  }

  Widget _buildRoleCard(String role, String title, String subtitle, IconData icon, bool selected) {
    return GestureDetector(
      onTap: _loading ? null : () => setState(() => _role = role),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.border,
            width: selected ? 2 : 1,
          ),
          boxShadow: selected
              ? [BoxShadow(color: AppColors.primary.withOpacity(0.2), blurRadius: 8, offset: const Offset(0, 3))]
              : null,
        ),
        child: Column(children: [
          Icon(icon, size: 22, color: selected ? Colors.white : AppColors.textSecondary),
          const SizedBox(height: 6),
          Text(title,
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : AppColors.textPrimary)),
          Text(subtitle,
              style: TextStyle(
                  fontSize: 10,
                  color: selected ? Colors.white70 : AppColors.textSecondary)),
        ]),
      ),
    );
  }

  Widget _buildTabSwitcher() {
    return Container(
      height: 46,
      decoration: BoxDecoration(
        color: AppColors.inputBg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          _TabItem(
              label: 'Masuk',
              selected: _isLogin,
              onTap: _isLogin || _loading ? null : _toggleMode),
          _TabItem(
              label: 'Daftar',
              selected: !_isLogin,
              onTap: !_isLogin || _loading ? null : _toggleMode),
        ],
      ),
    );
  }

  List<Widget> _buildLoginForm() {
    return [
      _InputField(
          controller: _emailCtrl,
          label: 'Email',
          hint: 'nama@email.com',
          keyboardType: TextInputType.emailAddress,
          prefixIcon: Icons.email_outlined,
          enabled: !_loading),
      const SizedBox(height: 12),
      _InputField(
        controller: _passwordCtrl,
        label: 'Password',
        hint: 'Masukkan password',
        obscureText: _obscurePassword,
        prefixIcon: Icons.lock_outline,
        enabled: !_loading,
        onSubmitted: (_) => _login(),
        suffixIcon: IconButton(
          icon: Icon(
              _obscurePassword
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
              size: 18,
              color: AppColors.textSecondary),
          onPressed: () =>
              setState(() => _obscurePassword = !_obscurePassword),
        ),
      ),
      const SizedBox(height: 12),
      _InputField(
          controller: _deviceCodeCtrl,
          label: 'Kode Perangkat (opsional)',
          hint: 'netrix001',
          prefixIcon: Icons.device_hub_outlined,
          enabled: !_loading),
    ];
  }

  List<Widget> _buildRegisterForm() {
    return [
      _buildSectionLabel('PILIH ROLE'),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(
          child: _buildRoleCard(
            'user', 'User', 'Pemakai tongkat',
            Icons.person, _role == 'user',
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _buildRoleCard(
            'admin', 'Admin', 'Pemantau tongkat',
            Icons.admin_panel_settings, _role == 'admin',
          ),
        ),
      ]),
      const SizedBox(height: 16),
      _buildSectionLabel('INFORMASI AKUN'),
      const SizedBox(height: 10),
      _InputField(
          controller: _nameCtrl,
          label: 'Nama Lengkap *',
          hint: 'Nama kamu',
          prefixIcon: Icons.person_outline,
          enabled: !_loading),
      const SizedBox(height: 10),
      _InputField(
          controller: _usernameCtrl,
          label: 'Username *',
          hint: 'username_unik',
          prefixIcon: Icons.alternate_email,
          enabled: !_loading),
      const SizedBox(height: 10),
      _InputField(
          controller: _emailCtrl,
          label: 'Email *',
          hint: 'nama@email.com',
          keyboardType: TextInputType.emailAddress,
          prefixIcon: Icons.email_outlined,
          enabled: !_loading),
      const SizedBox(height: 10),
      _InputField(
        controller: _passwordCtrl,
        label: 'Password *',
        hint: 'Min. 6 karakter',
        obscureText: _obscurePassword,
        prefixIcon: Icons.lock_outline,
        enabled: !_loading,
        suffixIcon: IconButton(
          icon: Icon(
              _obscurePassword
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
              size: 18,
              color: AppColors.textSecondary),
          onPressed: () =>
              setState(() => _obscurePassword = !_obscurePassword),
        ),
      ),
      const SizedBox(height: 10),
      _InputField(
        controller: _passwordConfirmCtrl,
        label: 'Konfirmasi Password *',
        hint: 'Ulangi password',
        obscureText: _obscureConfirm,
        prefixIcon: Icons.lock_outline,
        enabled: !_loading,
        suffixIcon: IconButton(
          icon: Icon(
              _obscureConfirm
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
              size: 18,
              color: AppColors.textSecondary),
          onPressed: () =>
              setState(() => _obscureConfirm = !_obscureConfirm),
        ),
      ),
      const SizedBox(height: 16),
      if (_role == 'user') ...[
        _buildSectionLabel('TONGKAT & KONTAK DARURAT'),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.primaryLight,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.primary.withOpacity(0.3)),
          ),
          child: Row(children: [
            Icon(Icons.info_outline, size: 14, color: AppColors.primary),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Daftarkan tongkat kamu sekarang. Satu tongkat hanya untuk satu user.',
                style: TextStyle(fontSize: 11, color: AppColors.textPrimary),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 10),
        _InputField(
            controller: _deviceCodeCtrl,
            label: 'Kode Tongkat *',
            hint: 'netrix001',
            prefixIcon: Icons.device_hub_outlined,
            enabled: !_loading),
        const SizedBox(height: 10),
        _InputField(
            controller: _deviceNameCtrl,
            label: 'Nama Tongkat *',
            hint: 'Tongkat #1',
            prefixIcon: Icons.accessible_forward,
            enabled: !_loading),
        const SizedBox(height: 10),
        _InputField(
            controller: _alamatCtrl,
            label: 'Alamat',
            hint: 'Alamat kamu (opsional)',
            prefixIcon: Icons.home_outlined,
            enabled: !_loading),
        const SizedBox(height: 10),
        _InputField(
            controller: _namaKerabatCtrl,
            label: 'Nama Kerabat Darurat',
            hint: 'Nama kerabat',
            prefixIcon: Icons.people_outline,
            enabled: !_loading),
        const SizedBox(height: 10),
        _InputField(
            controller: _noKerabatCtrl,
            label: 'No. Telepon Kerabat',
            hint: '08xxxxxxxxxx',
            keyboardType: TextInputType.phone,
            prefixIcon: Icons.phone_outlined,
            enabled: !_loading),
      ] else ...[
        _buildSectionLabel('INFORMASI ADMIN'),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.primaryLight,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.primary.withOpacity(0.3)),
          ),
          child: Row(children: [
            Icon(Icons.admin_panel_settings, size: 14, color: AppColors.primaryDark),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Admin dapat memantau banyak tongkat. Tambah tongkat setelah login menggunakan kode tongkat.',
                style: TextStyle(fontSize: 11, color: AppColors.textPrimary),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 10),
        _InputField(
            controller: _alamatCtrl,
            label: 'Alamat (opsional)',
            hint: 'Alamat admin',
            prefixIcon: Icons.home_outlined,
            enabled: !_loading),
      ],
    ];
  }

  Widget _buildDivider() {
    return Row(children: [
      Expanded(child: Divider(thickness: 0.8, color: AppColors.border)),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Text('atau lanjutkan dengan',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
      ),
      Expanded(child: Divider(thickness: 0.8, color: AppColors.border)),
    ]);
  }
}

// ── Sub Widgets ──────────────────────────────────────────────

class _LogoHeader extends StatelessWidget {
  const _LogoHeader();
  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Container(
        width: 80,
        height: 80,
        decoration: BoxDecoration(
          color: AppColors.primary,
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
              color: AppColors.primary.withOpacity(0.25),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
            BoxShadow(
              color: AppColors.accent.withOpacity(0.15),
              blurRadius: 30,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: const Icon(Icons.accessible_forward,
            color: Colors.white, size: 40),
      ),
      const SizedBox(height: 20),
      const Text('Smart Cane',
          style: TextStyle(
              fontSize: 30,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
              letterSpacing: -0.5)),
      const SizedBox(height: 6),
      const Text('Tongkat pintar untuk tunanetra',
          style: TextStyle(fontSize: 14, color: AppColors.textSecondary, fontWeight: FontWeight.w400)),
    ]);
  }
}

class _TabItem extends StatelessWidget {
  const _TabItem(
      {required this.label, required this.selected, this.onTap});
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          margin: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: selected ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            boxShadow: selected
                ? [
                    BoxShadow(
                        color: AppColors.primary.withOpacity(0.12),
                        blurRadius: 6,
                        offset: const Offset(0, 2))
                  ]
                : null,
          ),
          child: Center(
            child: Text(label,
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: selected
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: selected ? AppColors.primary : AppColors.textSecondary)),
          ),
        ),
      ),
    );
  }
}

class _InputField extends StatelessWidget {
  const _InputField({
    required this.controller,
    required this.label,
    this.hint,
    this.keyboardType,
    this.obscureText = false,
    this.prefixIcon,
    this.suffixIcon,
    this.enabled = true,
    this.onSubmitted,
  });
  final TextEditingController controller;
  final String label;
  final String? hint;
  final TextInputType? keyboardType;
  final bool obscureText;
  final IconData? prefixIcon;
  final Widget? suffixIcon;
  final bool enabled;
  final ValueChanged<String>? onSubmitted;
  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      obscureText: obscureText,
      enabled: enabled,
      onSubmitted: onSubmitted,
      style: const TextStyle(fontSize: 14, color: AppColors.textPrimary),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        hintStyle: TextStyle(fontSize: 13, color: AppColors.textSecondary.withOpacity(0.5)),
        labelStyle: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
        prefixIcon: prefixIcon != null
            ? Icon(prefixIcon, size: 18, color: AppColors.primary)
            : null,
        suffixIcon: suffixIcon,
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: AppColors.border)),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: AppColors.border)),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide:
                const BorderSide(color: AppColors.primary, width: 1.5)),
        disabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: AppColors.border.withOpacity(0.5))),
        filled: true,
        fillColor: enabled ? Colors.white : AppColors.inputBg,
      ),
    );
  }
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton(
      {required this.label,
      required this.loading,
      required this.onPressed});
  final String label;
  final bool loading;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 50,
      child: ElevatedButton(
        onPressed: loading ? null : onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          disabledBackgroundColor: AppColors.primary.withOpacity(0.4),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14)),
          elevation: 0,
        ),
        child: loading
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: Colors.white))
            : Text(label,
                style: const TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w700)),
      ),
    );
  }
}

class _GoogleButton extends StatelessWidget {
  const _GoogleButton(
      {required this.loading, required this.onPressed});
  final bool loading;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 50,
      child: OutlinedButton(
        onPressed: loading ? null : onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.textPrimary,
          side: BorderSide(color: AppColors.border),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14)),
          backgroundColor: Colors.white,
        ),
        child: loading
            ? SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: AppColors.textSecondary))
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                      width: 20,
                      height: 20,
                      child: CustomPaint(
                          painter: _GoogleLogoPainter())),
                  const SizedBox(width: 10),
                  const Text('Lanjutkan dengan Google',
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600)),
                ]),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});
  final String message;
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
          color: const Color(0xFFFFF1F0),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.error.withOpacity(0.3))),
      child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.error_outline, size: 16, color: AppColors.error),
            const SizedBox(width: 8),
            Expanded(
                child: Text(message,
                    style: TextStyle(
                        fontSize: 12,
                        color: AppColors.error,
                        height: 1.4))),
          ]),
    );
  }
}

class _GoogleLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2;
    canvas.drawCircle(c, r, Paint()..color = Colors.white);
    final segments = [
      (const Color(0xFF4285F4), -15.0, 90.0),
      (const Color(0xFF34A853), 75.0, 90.0),
      (const Color(0xFFFBBC05), 165.0, 90.0),
      (const Color(0xFFEA4335), 255.0, 90.0),
    ];
    for (final seg in segments) {
      canvas.drawArc(
          Rect.fromCircle(center: c, radius: r),
          seg.$2 * (3.14159 / 180),
          seg.$3 * (3.14159 / 180),
          true,
          Paint()..color = seg.$1);
    }
    canvas.drawCircle(c, r * 0.65, Paint()..color = Colors.white);
    canvas.drawRect(
        Rect.fromLTWH(c.dx - 0.5, c.dy - r * 0.18, r * 0.9, r * 0.36),
        Paint()..color = const Color(0xFF4285F4));
  }

  @override
  bool shouldRepaint(_GoogleLogoPainter oldDelegate) => false;
}
