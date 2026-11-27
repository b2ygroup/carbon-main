// lib/screens/profile/delete_account_flow.dart
//
// "Excluir minha conta": exigência da Google Play, da App Store e da LGPD.
// Passos: 1) explica o que sai e o que fica, 2) confirma a identidade de novo (senha ou Google),
// 3) pede para digitar EXCLUIR, 4) o servidor apaga (função deleteMyAccount) e o app volta ao login.
import 'package:carbon/services/session_service.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:url_launcher/url_launcher.dart';

const String kDeleteAccountPageUrl = 'https://appcarbon.com.br/excluir-conta/';

const Color _bg = Color(0xFF14181F);

Future<void> showDeleteAccountFlow(BuildContext context) async {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) return;
  final messenger = ScaffoldMessenger.of(context);

  // 1) O que acontece
  final understood = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: _bg,
      title: const Text('Excluir minha conta',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
      content: const SingleChildScrollView(
        child: Text(
          'Isto não pode ser desfeito.\n\n'
          'Será apagado: seu perfil, viagens, veículos, áreas, projetos de carbono, '
          'arquivos enviados e o seu login.\n\n'
          'Será guardado, sem o seu nome, e-mail ou telefone: compras, pagamentos PIX e '
          'aposentadoria de créditos, que a lei manda manter por alguns anos.\n\n'
          'Se você ainda tem saldo na carteira, motoristas ou equipe ativos, o app vai pedir '
          'para resolver isso antes.',
          style: TextStyle(color: Colors.white70, height: 1.4),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar')),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          style: FilledButton.styleFrom(
              backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
          child: const Text('Continuar'),
        ),
      ],
    ),
  );
  if (understood != true || !context.mounted) return;

  // 2) Confirmar quem é
  final reauth = await _reauthenticate(context, user);
  if (reauth != true || !context.mounted) return;

  // 3) Digitar EXCLUIR
  final typed = await showDialog<bool>(
    context: context,
    builder: (_) => const _TypeConfirmDialog(),
  );
  if (typed != true || !context.mounted) return;

  // 4) Servidor apaga
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const PopScope(
      canPop: false,
      child: AlertDialog(
        backgroundColor: _bg,
        content: Row(children: [
          SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5)),
          SizedBox(width: 16),
          Expanded(
              child: Text('Excluindo sua conta...',
                  style: TextStyle(color: Colors.white))),
        ]),
      ),
    ),
  );

  String? error;
  try {
    final appleCode = _appleAuthorizationCode;
    _appleAuthorizationCode = null;
    if (appleCode != null && appleCode.isNotEmpty) {
      try {
        await FirebaseAuth.instance.revokeTokenWithAuthorizationCode(appleCode);
      } catch (_) {
        // Melhor esforço: se a Apple não responder, a exclusão segue.
      }
    }
    await FirebaseAuth.instance.currentUser?.getIdToken(true);
    final fn = FirebaseFunctions.instanceFor(region: 'southamerica-east1');
    await fn
        .httpsCallable('deleteMyAccount',
            options: HttpsCallableOptions(timeout: const Duration(minutes: 5)))
        .call(<String, dynamic>{'confirm': 'EXCLUIR'});
  } on FirebaseFunctionsException catch (e) {
    error = e.message ?? 'Não foi possível excluir agora. Tente de novo.';
  } catch (_) {
    error = 'Não foi possível excluir agora. Verifique a internet e tente de novo.';
  }

  if (context.mounted) Navigator.of(context, rootNavigator: true).pop();

  if (error != null) {
    messenger.showSnackBar(SnackBar(
        content: Text(error), duration: const Duration(seconds: 8)));
    return;
  }

  // A conta já não existe: limpa a sessão local e volta ao login.
  if (context.mounted) {
    await signOutNow(context);
  } else {
    try {
      await FirebaseAuth.instance.signOut();
    } catch (_) {}
  }
  messenger.showSnackBar(const SnackBar(
      content: Text('Conta excluída. Obrigado por ter usado o B2Y Carbon.'),
      duration: Duration(seconds: 6)));
}

/// Código de autorização da Apple, guardado só até a exclusão: a Apple exige revogar o
/// acesso do app à conta quando a pessoa exclui o cadastro (App Review 5.1.1(v)).
String? _appleAuthorizationCode;

/// Pede o login de novo. Devolve true quando confirmou.
Future<bool> _reauthenticate(BuildContext context, User user) async {
  final messenger = ScaffoldMessenger.of(context);
  _appleAuthorizationCode = null;
  try {
    final providers = user.providerData.map((p) => p.providerId).toList();
    if (providers.contains('password') && (user.email ?? '').isNotEmpty) {
      final password = await showDialog<String>(
        context: context,
        builder: (_) => const _PasswordDialog(),
      );
      if (password == null || password.isEmpty) return false;
      await user.reauthenticateWithCredential(
          EmailAuthProvider.credential(email: user.email!, password: password));
      return true;
    }
    if (providers.contains('google.com')) {
      if (kIsWeb) {
        await user.reauthenticateWithPopup(GoogleAuthProvider());
      } else {
        final account = await GoogleSignIn(scopes: const ['email']).signIn();
        if (account == null) return false;
        final auth = await account.authentication;
        await user.reauthenticateWithCredential(GoogleAuthProvider.credential(
            accessToken: auth.accessToken, idToken: auth.idToken));
      }
      return true;
    }
    if (providers.contains('apple.com')) {
      final result = await user.reauthenticateWithProvider(AppleAuthProvider());
      _appleAuthorizationCode = result.additionalUserInfo?.authorizationCode;
      return true;
    }
    messenger.showSnackBar(const SnackBar(
        content: Text(
            'Não conseguimos confirmar este tipo de login. Peça a exclusão pela página do site.')));
    launchUrl(Uri.parse(kDeleteAccountPageUrl),
        mode: LaunchMode.externalApplication);
    return false;
  } on FirebaseAuthException catch (e) {
    final wrong = e.code == 'wrong-password' || e.code == 'invalid-credential';
    messenger.showSnackBar(SnackBar(
        content: Text(wrong
            ? 'Senha incorreta.'
            : 'Não foi possível confirmar sua identidade. Tente de novo.')));
    return false;
  } catch (_) {
    messenger.showSnackBar(const SnackBar(
        content: Text('Não foi possível confirmar sua identidade. Tente de novo.')));
    return false;
  }
}

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog();
  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _c = TextEditingController();
  bool _hide = true;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: _bg,
      title: const Text('Confirme sua senha',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
      content: TextField(
        controller: _c,
        obscureText: _hide,
        autofocus: true,
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(
          labelText: 'Senha',
          labelStyle: const TextStyle(color: Colors.white60),
          suffixIcon: IconButton(
            icon: Icon(_hide ? Icons.visibility : Icons.visibility_off,
                color: Colors.white60),
            onPressed: () => setState(() => _hide = !_hide),
          ),
        ),
        onSubmitted: (v) => Navigator.of(context).pop(v),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancelar')),
        FilledButton(
            onPressed: () => Navigator.of(context).pop(_c.text),
            child: const Text('Confirmar')),
      ],
    );
  }
}

class _TypeConfirmDialog extends StatefulWidget {
  const _TypeConfirmDialog();
  @override
  State<_TypeConfirmDialog> createState() => _TypeConfirmDialogState();
}

class _TypeConfirmDialogState extends State<_TypeConfirmDialog> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ok = _c.text.trim().toUpperCase() == 'EXCLUIR';
    return AlertDialog(
      backgroundColor: _bg,
      title: const Text('Última confirmação',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Para apagar a conta para sempre, digite EXCLUIR.',
              style: TextStyle(color: Colors.white70, height: 1.4)),
          const SizedBox(height: 12),
          TextField(
            controller: _c,
            autofocus: true,
            textCapitalization: TextCapitalization.characters,
            style: const TextStyle(color: Colors.white, letterSpacing: 1.5),
            decoration: const InputDecoration(hintText: 'EXCLUIR'),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar')),
        FilledButton(
          onPressed: ok ? () => Navigator.of(context).pop(true) : null,
          style: FilledButton.styleFrom(
              backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
          child: const Text('Excluir para sempre'),
        ),
      ],
    );
  }
}
