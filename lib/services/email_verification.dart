// lib/services/email_verification.dart
//
// Confirmação de e-mail do cadastro. Vale só para contas NOVAS criadas com
// e-mail e senha. Contas anteriores a [kEmailVerificationStart] (inclusive a
// conta de teste usada pelo revisor da Google Play) continuam entrando direto.

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

/// Contas criadas a partir deste instante (UTC) precisam confirmar o e-mail.
final DateTime kEmailVerificationStart = DateTime.utc(2026, 11, 24, 17);

/// true quando a conta precisa confirmar o e-mail antes de usar o app.
bool needsEmailVerification(User? user) {
  if (user == null) return false;
  if (user.emailVerified) return false;
  final viaPassword = user.providerData.any((p) => p.providerId == 'password');
  if (!viaPassword) return false;
  final created = user.metadata.creationTime;
  if (created == null) return false;
  return created.toUtc().isAfter(kEmailVerificationStart);
}

/// Envia o e-mail com o link de confirmação. Nunca lança erro: falhar aqui não
/// pode derrubar a criação da conta (a pessoa pode pedir o reenvio na tela).
Future<bool> sendVerificationEmail(User user) async {
  try {
    await user.sendEmailVerification();
    return true;
  } catch (e) {
    debugPrint('Erro ao enviar e-mail de confirmação: $e');
    return false;
  }
}
