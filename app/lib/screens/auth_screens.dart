import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../i18n.dart';
import '../theme.dart';
import '../widgets/common.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  Future<void> _login() async {
    setState(() { _busy = true; _error = null; });
    try {
      await Supabase.instance.client.auth.signInWithPassword(email: _email.text.trim(), password: _password.text);
      if (mounted) context.go('/home');
    } on AuthException catch (e) {
      setState(() => _error = e.message);
    } catch (_) {
      setState(() => _error = 'No internet connection.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _forgot() async {
    final email = _email.text.trim();
    if (!email.contains('@')) {
      setState(() => _error = L.t('enterEmailFirst'));
      return;
    }
    try {
      await Supabase.instance.client.auth.resetPasswordForEmail(email);
      if (mounted) showSnack(context, L.t('resetSent'));
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    // Light status-bar icons on the dark header; the form panel fills the
    // rest of the screen however tall the phone is.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: lightStatusBar,
      child: Scaffold(
        backgroundColor: AppColors.soil,
        body: SafeArea(
          bottom: false,
          child: CustomScrollView(slivers: [
            SliverToBoxAdapter(child: _header()),
            SliverFillRemaining(hasScrollBody: false, child: _form()),
          ]),
        ),
      ),
    );
  }

  Widget _header() => Padding(
        padding: const EdgeInsets.fromLTRB(28, 36, 28, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: AppColors.turmeric,
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Icon(Icons.eco, color: AppColors.soil, size: 30),
            ),
            const SizedBox(height: 18),
            Text(
              L.t('welcomeBack'),
              style: const TextStyle(
                fontFamily: AppFonts.heading,
                fontSize: 32,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
            Text(
              L.alt('welcomeBack'),
              style: const TextStyle(
                fontSize: 16,
                color: AppColors.turmeric,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );

  Widget _form() => Container(
        padding: EdgeInsets.fromLTRB(24, 28, 24, 24 + MediaQuery.of(context).padding.bottom),
        decoration: const BoxDecoration(
          color: AppColors.ground,
          borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
        ),
        child: AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                decoration: InputDecoration(
                  labelText: L.t('email'),
                  prefixIcon: const Icon(Icons.mail_outline),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _password,
                obscureText: true,
                autofillHints: const [AutofillHints.password],
                decoration: InputDecoration(
                  labelText: L.t('password'),
                  prefixIcon: const Icon(Icons.lock_outline),
                ),
                onSubmitted: (_) => _login(),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(onPressed: _forgot, child: Text(L.t('forgotPassword'))),
              ),
              const SizedBox(height: 4),
              if (_error != null) ...[ErrorBox(_error!), const SizedBox(height: 12)],
              FilledButton(
                onPressed: _busy ? null : _login,
                child: _busy
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.5),
                      )
                    : Text(L.both('login')),
              ),
              const SizedBox(height: 12),
              Text(
                L.t('otpSoon'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, color: AppColors.muted),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(L.t('newHere')),
                  TextButton(
                    onPressed: () => context.go('/register'),
                    child: Text(L.t('createAccount')),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
}

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});
  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _village = TextEditingController();
  final _district = TextEditingController();
  String _state = 'Telangana';
  bool _agreed = false;
  bool _busy = false;
  String? _error;

  Future<void> _register() async {
    if (!_form.currentState!.validate()) return;
    if (!_agreed) {
      setState(() => _error = L.t('mustAgree'));
      return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      final res = await Supabase.instance.client.auth.signUp(
        email: _email.text.trim(),
        password: _password.text,
        data: {'full_name': _name.text.trim(), 'village': _village.text.trim(), 'district': _district.text.trim(), 'state': _state},
      );
      if (!mounted) return;
      if (res.session != null) {
        context.go('/home');
      } else {
        showSnack(context, L.t('checkEmail'));
        context.go('/login');
      }
    } on AuthException catch (e) {
      setState(() => _error = e.message);
    } catch (_) {
      setState(() => _error = 'No internet connection.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String? _required(String? v) => (v == null || v.trim().isEmpty) ? 'Required' : null;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const PageTitle('createAccount')),
        body: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.fromLTRB(24, 8, 24, 32), children: [
            TextFormField(controller: _name, decoration: InputDecoration(labelText: L.t('fullName')), validator: _required),
            const SizedBox(height: 12),
            TextFormField(controller: _email, keyboardType: TextInputType.emailAddress, decoration: InputDecoration(labelText: L.t('email')),
                validator: (v) => (v == null || !v.contains('@')) ? 'Enter a valid email' : null),
            const SizedBox(height: 12),
            TextFormField(controller: _password, obscureText: true, decoration: InputDecoration(labelText: L.t('password')),
                validator: (v) => (v == null || v.length < 8) ? 'At least 8 characters' : null),
            const SizedBox(height: 12),
            TextFormField(controller: _village, decoration: InputDecoration(labelText: L.t('village'))),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: TextFormField(controller: _district, decoration: InputDecoration(labelText: L.t('district')))),
              const SizedBox(width: 10),
              Expanded(
                child: LabeledDropdown<String>(
                  label: L.t('state'),
                  value: _state,
                  options: const ['Telangana', 'Andhra Pradesh', 'Other'],
                  display: (s) => s,
                  onChanged: (v) => setState(() => _state = v ?? 'Telangana'),
                ),
              ),
            ]),
            const SizedBox(height: 8),
            Text(L.t('stateNote'), style: const TextStyle(fontSize: 13, color: AppColors.muted)),
            const SizedBox(height: 8),
            CheckboxListTile(
              value: _agreed,
              onChanged: (v) => setState(() => _agreed = v ?? false),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(L.t('agreeTerms'), style: const TextStyle(fontSize: 14)),
            ),
            const SizedBox(height: 8),
            if (_error != null) ...[ErrorBox(_error!), const SizedBox(height: 12)],
            FilledButton(onPressed: _busy ? null : _register, child: _busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)) : Text(L.both('createAccount'))),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text(L.t('haveAccount')),
              TextButton(onPressed: () => context.go('/login'), child: Text(L.t('login'))),
            ]),
          ]),
        ),
      );
}
