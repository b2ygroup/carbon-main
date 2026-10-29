// lib/services/session_service.dart
//
// Sair da conta, do jeito certo, em um lugar só (botão de desligar do painel e
// "Sair" da aba Conta):
//  1. pede confirmação (avisa se há viagem em andamento);
//  2. limpa os dados da sessão e fecha todas as telas empilhadas, para o
//     AuthGate mostrar a tela de login limpa;
//  3. desconecta também do Google, para o próximo login mostrar a escolha de
//     conta em vez de reaproveitar a anterior;
//  4. impede que a biometria abra sozinha logo depois de sair.
import 'package:carbon/providers/trip_provider.dart';
import 'package:carbon/providers/user_provider.dart';
import 'package:carbon/providers/wallet_provider.dart';
import 'package:carbon/services/biometric_login_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb, debugPrint;
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:provider/provider.dart';

/// Pergunta "Sair da conta?" e, se a pessoa confirmar, encerra a sessão e volta
/// para a tela de login. [onConfirmed] roda logo após a confirmação (útil para
/// cancelar listeners da tela atual antes de a sessão cair).
Future<void> confirmAndSignOut(
  BuildContext context, {
  VoidCallback? onConfirmed,
}) async {
  final email = FirebaseAuth.instance.currentUser?.email;
  bool tripRunning = false;
  try {
    tripRunning = context.read<TripProvider>().isTracking;
  } catch (_) {}

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: const Color(0xFF1E2230),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      icon: const Icon(Icons.logout_rounded, color: Colors.redAccent, size: 34),
      title: const Text('Sair da conta?',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
      content: Text(
        tripRunning
            ? 'Há uma viagem em andamento. Se você sair agora, o rastreamento é encerrado e a viagem não será registrada.'
            : (email != null && email.isNotEmpty
                ? 'Você está conectado como $email. Para voltar, será preciso entrar de novo.'
                : 'Para voltar, será preciso entrar de novo.'),
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.white70, height: 1.4),
      ),
      actionsAlignment: MainAxisAlignment.spaceEvenly,
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              side: const BorderSide(color: Colors.white24),
              minimumSize: const Size(110, 46)),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          style: FilledButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
              minimumSize: const Size(110, 46)),
          child: const Text('Sair'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  onConfirmed?.call();
  await signOutNow(context);
}

/// Encerra a sessão sem perguntar. Prefira [confirmAndSignOut].
Future<void> signOutNow(BuildContext context) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  UserProvider? user;
  TripProvider? trip;
  WalletProvider? wallet;
  try {
    user = context.read<UserProvider>();
    trip = context.read<TripProvider>();
    wallet = context.read<WalletProvider>();
  } catch (_) {}

  BiometricLoginService.pending = null;
  // Depois de tocar em "Sair" a biometria não pode abrir sozinha.
  BiometricLoginService.autoPromptDone = true;

  try {
    user?.clearUserDataOnLogout();
    trip?.resetTripState();
    wallet?.resetWalletState();
  } catch (e) {
    debugPrint('Erro ao limpar a sessão: $e');
  }

  // Fecha qualquer tela empilhada; o AuthGate (raiz) mostra o login.
  navigator.popUntil((route) => route.isFirst);

  if (!kIsWeb) {
    try {
      await GoogleSignIn().signOut();
    } catch (_) {}
  }
  try {
    await FirebaseAuth.instance.signOut();
  } catch (e) {
    debugPrint('Erro durante o logout: $e');
    if (FirebaseAuth.instance.currentUser != null) {
      await FirebaseAuth.instance.signOut();
    }
  }
}
