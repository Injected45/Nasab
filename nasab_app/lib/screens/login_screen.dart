import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/auth_store.dart';
import '../theme/app_theme.dart';
import '../widgets/logo.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _phone.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _error = null);
    final error = await context.read<AuthStore>().login(_phone.text, _password.text);
    if (mounted && error != null) setState(() => _error = error);
  }

  @override
  Widget build(BuildContext context) {
    final busy = context.select<AuthStore, bool>((a) => a.busy);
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
                        child: Form(
                          key: _form,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Text(
                                'تسجيل الدخول',
                                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.emerald900),
                              ),
                              const SizedBox(height: 4),
                              const Text(
                                'الحسابات تُنشأ من الإدارة العليا. تواصل معها إن لم يكن لديك حساب.',
                                style: TextStyle(color: AppColors.ink500, fontSize: 12.5),
                              ),
                              const SizedBox(height: 16),
                              TextFormField(
                                key: const Key('login-phone'),
                                controller: _phone,
                                keyboardType: TextInputType.phone,
                                textDirection: TextDirection.ltr,
                                autofillHints: const [AutofillHints.telephoneNumber],
                                decoration: const InputDecoration(
                                  labelText: 'رقم الهاتف',
                                  hintText: '+2189XXXXXXXX',
                                  prefixIcon: Icon(Icons.phone_outlined),
                                ),
                                validator: (v) => (v == null || v.trim().isEmpty) ? 'يرجى إدخال رقم الهاتف.' : null,
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                key: const Key('login-password'),
                                controller: _password,
                                obscureText: _obscure,
                                autofillHints: const [AutofillHints.password],
                                onFieldSubmitted: (_) => _submit(),
                                decoration: InputDecoration(
                                  labelText: 'كلمة المرور',
                                  prefixIcon: const Icon(Icons.lock_outline_rounded),
                                  suffixIcon: IconButton(
                                    tooltip: _obscure ? 'إظهار' : 'إخفاء',
                                    icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                                    onPressed: () => setState(() => _obscure = !_obscure),
                                  ),
                                ),
                                validator: (v) => (v == null || v.isEmpty) ? 'يرجى إدخال كلمة المرور.' : null,
                              ),
                              if (_error != null) ...[
                                const SizedBox(height: 12),
                                Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: AppColors.dangerBg,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(Icons.error_outline_rounded, color: AppColors.danger, size: 18),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(_error!, style: const TextStyle(color: AppColors.danger, fontWeight: FontWeight.w700)),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                              const SizedBox(height: 18),
                              FilledButton(
                                key: const Key('login-submit'),
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppColors.gold500,
                                  foregroundColor: AppColors.emerald950,
                                ),
                                onPressed: busy ? null : _submit,
                                child: busy
                                    ? const SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(strokeWidth: 2.4, color: AppColors.emerald950),
                                      )
                                    : const Text('تسجيل الدخول'),
                              ),
                            ],
                          ),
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
