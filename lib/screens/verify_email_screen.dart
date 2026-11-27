// lib/screens/verify_email_screen.dart
//
// Tela "Confirme seu e-mail". O AuthGate mostra esta tela para contas novas
// (e-mail e senha) até o e-mail ser confirmado. Verifica sozinha a cada 4 s.

import 'dart:async';

import 'package:carbon/services/email_verification.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class VerifyEmailScreen extends StatefulWidget {
  /// Chamado quando o e-mail passa a estar confirmado.
  final VoidCallback onVerified;

  const VerifyEmailScreen({super.key, required this.onVerified});

  @override
  State<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends State<VerifyEmailScreen> {
  Timer? _pollTimer;
  Timer? _cooldownTimer;
  int _cooldown = 0;
  bool _checking = false;
  bool _sending = false;
  bool _done = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _pollTimer =
        Timer.periodic(const Duration(seconds: 4), (_) => _check(silent: true));
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _cooldownTimer?.cancel();
    super.dispose();
  }

  Future<void> _check({bool silent = false}) async {
    if (_checking || _done) return;
    if (!silent) {
      setState(() {
        _checking = true;
        _message = null;
      });
    } else {
      _checking = true;
    }
    try {
      await FirebaseAuth.instance.currentUser?.reload();
      final user = FirebaseAuth.instance.currentUser;
      if (user != null && user.emailVerified) {
        _done = true;
        _pollTimer?.cancel();
        if (mounted) widget.onVerified();
        return;
      }
      if (!silent && mounted) {
        setState(() => _message =
            'Ainda não confirmado. Abra o link que enviamos e volte aqui.');
      }
    } catch (e) {
      debugPrint('Erro ao verificar o e-mail: $e');
      if (!silent && mounted) {
        setState(() => _message =
            'Não foi possível verificar agora. Confira a conexão e tente de novo.');
      }
    } finally {
      _checking = false;
      if (!silent && mounted) setState(() {});
    }
  }

  void _startCooldown() {
    _cooldownTimer?.cancel();
    setState(() => _cooldown = 60);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() => _cooldown--);
      if (_cooldown <= 0) timer.cancel();
    });
  }

  Future<void> _resend() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || _cooldown > 0 || _sending) return;
    setState(() {
      _sending = true;
      _message = null;
    });
    final ok = await sendVerificationEmail(user);
    if (!mounted) return;
    setState(() {
      _sending = false;
      _message = ok
          ? 'Enviamos um novo e-mail. Confira também a caixa de spam.'
          : 'Não foi possível reenviar agora. Tente de novo em instantes.';
    });
    if (ok) _startCooldown();
  }

  @override
  Widget build(BuildContext context) {
    final email = FirebaseAuth.instance.currentUser?.email ?? '';
    return Scaffold(
      backgroundColor: Colors.grey[900],
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(Icons.mark_email_unread_outlined,
                    size: 72, color: Colors.cyanAccent),
                const SizedBox(height: 22),
                Text('Confirme seu e-mail',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.orbitron(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.bold)),
                const SizedBox(height: 14),
                Text(
                    'Enviamos um link de confirmação para\n$email\n\nAbra o e-mail, toque no link e volte aqui. Se não achar, olhe a caixa de spam.',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.poppins(
                        color: Colors.white70, fontSize: 14, height: 1.5)),
                const SizedBox(height: 28),
                ElevatedButton.icon(
                  onPressed: _checking ? null : () => _check(),
                  icon: _checking
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.black87))
                      : const Icon(Icons.check_circle_outline),
                  label: const Text('Já confirmei'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.cyanAccent,
                    foregroundColor: Colors.black87,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: (_cooldown > 0 || _sending) ? null : _resend,
                  icon: const Icon(Icons.send_outlined),
                  label: Text(_cooldown > 0
                      ? 'Reenviar e-mail (${_cooldown}s)'
                      : 'Reenviar e-mail'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.cyanAccent,
                    side: const BorderSide(color: Colors.cyanAccent),
                    padding: const EdgeInsets.symmetric(vertical: 15),
                  ),
                ),
                if (_message != null) ...[
                  const SizedBox(height: 16),
                  Text(_message!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: Colors.white60, fontSize: 13, height: 1.4)),
                ],
                const SizedBox(height: 24),
                TextButton(
                  onPressed: () => FirebaseAuth.instance.signOut(),
                  child: const Text('Usar outro e-mail / Sair',
                      style: TextStyle(color: Colors.white54)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
