import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../utils/app_theme.dart';
import '../widgets/common/app_button.dart';
import '../widgets/common/app_card.dart';
import '../widgets/common/app_text_field.dart';

enum _Step { email, code, password }

/// Forgot-password flow: email → emailed code → new password. Pops with the
/// email once the password is saved, or null when the user leaves earlier.
class ResetPasswordScreen extends StatefulWidget {
  final String initialEmail;

  const ResetPasswordScreen({super.key, this.initialEmail = ''});

  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  static const _resendCooldown = 60;

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _emailController;
  final _codeController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  // Kept as a field: dispose() must not look up the context.
  late final AuthProvider _auth;

  _Step _step = _Step.email;
  String _email = '';
  bool _busy = false;
  String? _error;
  int _cooldown = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _auth = context.read<AuthProvider>();
    _emailController = TextEditingController(text: widget.initialEmail);
  }

  @override
  void dispose() {
    _timer?.cancel();
    // No-op unless a code was verified and no new password was saved.
    unawaited(_auth.cancelPasswordReset());
    _emailController.dispose();
    _codeController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  void _startCooldown() {
    _timer?.cancel();
    _cooldown = _resendCooldown;
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      setState(() => _cooldown--);
      if (_cooldown <= 0) t.cancel();
    });
  }

  Future<void> _run(Future<bool> Function() action, VoidCallback onSuccess) async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    final ok = await action();
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!ok) _error = _auth.lastMessage ?? 'Terjadi kesalahan. Silakan coba lagi.';
    });
    if (ok) onSuccess();
  }

  Future<void> _sendCode() => _run(() => _auth.forgotPassword(_email), () {
        setState(() {
          _step = _Step.code;
          _codeController.clear();
          _startCooldown();
        });
      });

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    switch (_step) {
      case _Step.email:
        _email = _emailController.text.trim();
        await _sendCode();
      case _Step.code:
        await _run(
          () => _auth.verifyResetCode(email: _email, code: _codeController.text.trim()),
          () => setState(() => _step = _Step.password),
        );
      case _Step.password:
        await _run(
          () => _auth.completePasswordReset(_passwordController.text),
          () => Navigator.of(context).pop(_email),
        );
    }
  }

  ({String title, String text, String button}) get _copy => switch (_step) {
        _Step.email => (
            title: 'Lupa Kata Sandi',
            text: 'Masukkan email akun Anda. Kami akan mengirim kode untuk membuat '
                'kata sandi baru.',
            button: 'Kirim Kode',
          ),
        // Supabase does not reveal whether an address exists; neither do we.
        _Step.code => (
            title: 'Masukkan Kode',
            text: 'Jika $_email terdaftar, kode telah dikirim ke email tersebut. '
                'Periksa juga folder spam.',
            button: 'Verifikasi Kode',
          ),
        _Step.password => (
            title: 'Kata Sandi Baru',
            text: 'Buat kata sandi baru. Semua perangkat akan keluar dan perlu masuk kembali.',
            button: 'Simpan Kata Sandi',
          ),
      };

  List<Widget> get _fields => switch (_step) {
        _Step.email => [
            AppTextField(
              key: const ValueKey('email'),
              controller: _emailController,
              label: 'Email',
              hintText: 'nama@email.com',
              prefixIcon: Icons.email_outlined,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.done,
              enabled: !_busy,
              onSubmitted: (_) => _submit(),
              validator: (v) =>
                  RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch((v ?? '').trim())
                      ? null
                      : 'Format email tidak valid',
            ),
          ],
        _Step.code => [
            AppTextField(
              key: const ValueKey('code'),
              controller: _codeController,
              label: 'Kode dari Email',
              hintText: 'Contoh: 123456',
              prefixIcon: Icons.pin_outlined,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              enabled: !_busy,
              onSubmitted: (_) => _submit(),
              // The code length is a Supabase setting (6 to 10 digits).
              validator: (v) => RegExp(r'^\d{6,10}$').hasMatch((v ?? '').trim())
                  ? null
                  : 'Masukkan kode angka dari email',
            ),
          ],
        _Step.password => [
            AppTextField(
              key: const ValueKey('password'),
              controller: _passwordController,
              label: 'Kata Sandi Baru',
              hintText: 'Minimal 6 karakter',
              prefixIcon: Icons.lock_outline_rounded,
              isPassword: true,
              enabled: !_busy,
              validator: (v) =>
                  (v ?? '').length < 6 ? 'Kata sandi minimal 6 karakter' : null,
            ),
            const SizedBox(height: 18),
            AppTextField(
              key: const ValueKey('confirm'),
              controller: _confirmController,
              label: 'Ulangi Kata Sandi Baru',
              prefixIcon: Icons.lock_outline_rounded,
              isPassword: true,
              textInputAction: TextInputAction.done,
              enabled: !_busy,
              onSubmitted: (_) => _submit(),
              validator: (v) =>
                  v != _passwordController.text ? 'Kata sandi tidak sama' : null,
            ),
          ],
      };

  @override
  Widget build(BuildContext context) {
    final copy = _copy;
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(title: Text(copy.title)),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: AppCard(
            padding: const EdgeInsets.all(22),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    copy.text,
                    style: TextStyle(
                      fontSize: 14.5,
                      height: 1.45,
                      color: AppTheme.secondaryText,
                    ),
                  ),
                  const SizedBox(height: 20),
                  if (_error != null) ...[
                    Text(
                      _error!,
                      style: TextStyle(
                        color: AppTheme.errorColor,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  ..._fields,
                  const SizedBox(height: 24),
                  AppButton.primary(
                    label: copy.button,
                    isLoading: _busy,
                    onPressed: _busy ? null : _submit,
                  ),
                  if (_step == _Step.code) ...[
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: _busy || _cooldown > 0 ? null : _sendCode,
                      child: Text(_cooldown > 0
                          ? 'Kirim ulang kode ($_cooldown dtk)'
                          : 'Kirim ulang kode'),
                    ),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => setState(() {
                                _step = _Step.email;
                                _error = null;
                              }),
                      child: const Text('Ganti email'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
