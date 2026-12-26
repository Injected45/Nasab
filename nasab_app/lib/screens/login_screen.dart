import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/api_exception.dart';
import '../domain/phone.dart';
import '../state/auth_store.dart';
import '../theme/app_theme.dart';
import '../widgets/digits.dart';
import '../widgets/text_editing.dart';
import '../widgets/logo.dart';

/// Sign-in by the registered phone and a code sent on WhatsApp from the
/// company number (owner, 2026-12-21). Only an account the super admin made
/// gets a code.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  /// Seconds before another code may be asked for.
  static const resendAfter = 60;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  // Debug runs: the developer's number is there already.
  final _phone = TextEditingController(text: kDebugMode ? const String.fromEnvironment('DEV_PHONE') : null);
  final _code = TextEditingController();
  CodeSent? _sent;
  String _sentTo = '';
  String? _error;
  Timer? _tick;
  int _wait = 0;

  @override
  void dispose() {
    _tick?.cancel();
    _phone.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final phone = _phone.text.trim();
    final why = phone.isEmpty
        ? 'يرجى إدخال رقم الهاتف.'
        : normalizePhone(phone) == null
        ? 'رقم الهاتف غير صالح.'
        : null;
    setState(() => _error = why);
    if (why != null) return;
    try {
      final sent = await context.read<AuthStore>().requestCode(phone);
      if (!mounted) return;
      _code.clear();
      setState(() {
        _sent = sent;
        _sentTo = phone;
        _wait = LoginScreen.resendAfter;
      });
      _tick?.cancel();
      _tick = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) return;
        setState(() => _wait--);
        if (_wait <= 0) t.cancel();
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _verify() async {
    final digits = _sent!.digits;
    if (_code.text.length != digits) {
      setState(() => _error = 'رمز التحقق من $digits أرقام.');
      return;
    }
    setState(() => _error = null);
    final error = await context.read<AuthStore>().verify(_sentTo, _code.text);
    if (!mounted || error == null) return;
    _code.clear();
    setState(() => _error = error);
  }

  void _changeNumber() {
    _tick?.cancel();
    setState(() {
      _sent = null;
      _error = null;
      _wait = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final busy = context.select<AuthStore, bool>((a) => a.busy);
    final sent = _sent;
    const note = TextStyle(color: AppColors.ink500, fontSize: 12.5);
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: AppColors.heroGradient),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  children: [
                    const NasabLogo(size: 92),
                    const SizedBox(height: 12),
                    Text('نسب برعاص', style: AppTheme.brand(context, size: 32)),
                    const Text('الأنساب • البطون • الذاكرة العائلية', style: TextStyle(color: Color(0xFFD6EBE2))),
                    const SizedBox(height: 28),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              sent == null ? 'تسجيل الدخول' : 'رمز التحقق',
                              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.emerald900),
                            ),
                            const SizedBox(height: 4),
                            if (sent == null) ...[
                              const Text('أدخل رقمك المسجّل، ويصلك رمز على واتساب.', style: note),
                              const SizedBox(height: 16),
                              TextField(
                                selectionWidthStyle: kTightSelection,
                                contextMenuBuilder: editMenu,
                                selectAllOnFocus: false,
                                key: const Key('login-phone'),
                                controller: _phone,
                                keyboardType: TextInputType.phone,
                                textDirection: TextDirection.ltr,
                                inputFormatters: kWesternDigits,
                                autofillHints: const [AutofillHints.telephoneNumber],
                                onSubmitted: (_) => _send(),
                                decoration: const InputDecoration(
                                  labelText: 'رقم الهاتف',
                                  hintText: '09XXXXXXXX',
                                  prefixIcon: Icon(Icons.phone_outlined),
                                ),
                              ),
                            ] else ...[
                              const Text('أُرسل الرمز على واتساب إلى:', style: note),
                              Text(
                                sent.maskedPhone,
                                textDirection: TextDirection.ltr,
                                textAlign: TextAlign.end,
                                style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.emerald900),
                              ),
                              const SizedBox(height: 12),
                              TextField(
                                selectionWidthStyle: kTightSelection,
                                contextMenuBuilder: editMenu,
                                selectAllOnFocus: false,
                                key: const Key('login-code'),
                                controller: _code,
                                autofocus: true,
                                keyboardType: TextInputType.number,
                                textDirection: TextDirection.ltr,
                                textAlign: TextAlign.center,
                                autofillHints: const [AutofillHints.oneTimeCode],
                                style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: 10),
                                inputFormatters: [
                                  ...kWesternDigits,
                                  FilteringTextInputFormatter.digitsOnly,
                                  LengthLimitingTextInputFormatter(sent.digits),
                                ],
                                onChanged: (v) {
                                  if (v.length == sent.digits && !busy) _verify();
                                },
                                decoration: const InputDecoration(hintText: '——————', counterText: ''),
                              ),
                            ],
                            if (_error != null) ...[
                              const SizedBox(height: 12),
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(color: AppColors.dangerBg, borderRadius: BorderRadius.circular(12)),
                                child: Row(
                                  children: [
                                    const Icon(Icons.error_outline_rounded, color: AppColors.danger, size: 18),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        _error!,
                                        style: const TextStyle(color: AppColors.danger, fontWeight: FontWeight.w700),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            const SizedBox(height: 18),
                            FilledButton.icon(
                              key: const Key('login-submit'),
                              style: FilledButton.styleFrom(
                                backgroundColor: AppColors.gold500,
                                foregroundColor: AppColors.emerald950,
                              ),
                              onPressed: busy ? null : (sent == null ? _send : _verify),
                              icon: busy
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(strokeWidth: 2.4, color: AppColors.emerald950),
                                    )
                                  : Icon(sent == null ? Icons.chat_rounded : Icons.login_rounded),
                              label: Text(sent == null ? 'إرسال الرمز عبر واتساب' : 'دخول'),
                            ),
                            if (sent != null) ...[
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  TextButton(
                                    key: const Key('login-change'),
                                    onPressed: busy ? null : _changeNumber,
                                    child: const Text('تغيير الرقم'),
                                  ),
                                  Expanded(
                                    child: Align(
                                      alignment: AlignmentDirectional.centerEnd,
                                      child: _wait > 0
                                          ? Text(
                                              'إعادة الإرسال بعد ${_wait ~/ 60}:${(_wait % 60).toString().padLeft(2, '0')}',
                                              textAlign: TextAlign.end,
                                              style: note,
                                            )
                                          : TextButton(
                                              key: const Key('login-resend'),
                                              onPressed: busy ? null : _send,
                                              child: const Text('إعادة إرسال الرمز'),
                                            ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
