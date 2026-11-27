// lib/screens/segments/segment_account_screen.dart
import 'package:carbon/providers/user_provider.dart';
import 'package:carbon/screens/admin_hub_screen.dart';
import 'package:carbon/screens/inventory/company_access_screens.dart';
import 'package:carbon/screens/offsets/certified_offsets_screen.dart';
import 'package:carbon/screens/privacy_data_sheet.dart';
import 'package:carbon/screens/profile/delete_account_flow.dart';
import 'package:carbon/screens/profile/profile_screen.dart';
import 'package:carbon/services/biometric_login_service.dart';
import 'package:carbon/services/segment_service.dart';
import 'package:carbon/services/session_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

class SegmentAccountScreen extends StatelessWidget {
  final List<String> segments;
  final VoidCallback onEditSegments;

  const SegmentAccountScreen({
    super.key,
    required this.segments,
    required this.onEditSegments,
  });

  Future<void> _logout(BuildContext context) => confirmAndSignOut(context);

  @override
  Widget build(BuildContext context) {
    final userProvider = context.watch<UserProvider>();
    final user = FirebaseAuth.instance.currentUser;
    final name = (userProvider.userName?.isNotEmpty == true)
        ? userProvider.userName!
        : (user?.displayName ?? user?.email?.split('@').first ?? 'Usuário');
    final initial = name.isNotEmpty ? name[0].toUpperCase() : '?';
    final segmentNames =
        segments.map((k) => SegmentCatalog.byKey(k).navLabel).join(' · ');

    void openProfile() => Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const ProfileScreen()));

    return Scaffold(
      appBar: AppBar(
        title: Text('Conta',
            style: GoogleFonts.rajdhani(fontWeight: FontWeight.bold)),
      ),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: user == null
            ? null
            : FirebaseFirestore.instance
                .collection('users')
                .doc(user.uid)
                .snapshots(),
        builder: (context, snap) {
          final data = snap.data?.data();
          final photoUrl = (data?['photoUrl'] ?? '').toString();
          final incomplete = profileIsIncomplete(data);
          return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: openProfile,
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white.withAlpha(13),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white12),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 26,
                    backgroundColor: Colors.cyanAccent.withAlpha(46),
                    backgroundImage:
                        photoUrl.isNotEmpty ? NetworkImage(photoUrl) : null,
                    child: photoUrl.isEmpty
                        ? Text(initial,
                            style: const TextStyle(
                                color: Colors.cyanAccent,
                                fontSize: 22,
                                fontWeight: FontWeight.bold))
                        : null,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.bold)),
                        if (user?.email != null)
                          Text(user!.email!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Colors.white54, fontSize: 13)),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right, color: Colors.white38),
                ],
              ),
            ),
          ),
          if (incomplete)
            Container(
              margin: const EdgeInsets.only(top: 12),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.orangeAccent.withAlpha(25),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.orangeAccent.withAlpha(110)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.info_outline, color: Colors.orangeAccent),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'Faltam dados de contato no seu perfil (telefone, endereço ou responsável). Complete para continuar usando todos os recursos.',
                      style: TextStyle(
                          color: Colors.white70, fontSize: 13, height: 1.35),
                    ),
                  ),
                  TextButton(
                      onPressed: openProfile, child: const Text('Completar')),
                ],
              ),
            ),
          const SizedBox(height: 16),
          _tile(
            icon: Icons.manage_accounts_outlined,
            title: 'Meu perfil',
            subtitle: 'Dados, telefone, endereço e foto',
            onTap: openProfile,
          ),
          _tile(
            icon: Icons.verified_outlined,
            title: 'Compensação certificada',
            subtitle: 'Pedir cotação e ver certificados de aposentadoria',
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const CertifiedOffsetsScreen())),
          ),
          if ((data?['accountType'] ?? '').toString() == 'PJ')
            _tile(
              icon: Icons.groups_outlined,
              title: 'Equipe e acessos',
              subtitle:
                  'Convide analistas, leitores e verificadores com login próprio',
              onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const CompanyTeamScreen())),
            ),
          _tile(
            icon: Icons.apartment_outlined,
            title: 'Empresas que eu acesso',
            subtitle: 'Entrar com um código de convite ou abrir uma empresa',
            onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const MyCompaniesScreen())),
          ),
          _tile(
            icon: Icons.tune,
            title: 'Meus segmentos',
            subtitle: segmentNames,
            onTap: onEditSegments,
          ),
          _tile(
            icon: Icons.privacy_tip_outlined,
            title: 'Privacidade e dados (LGPD)',
            subtitle: 'O que coletamos, para quê, quem vê e por quanto tempo',
            onTap: () => showDriverPrivacySheet(context),
          ),
          _BiometricTile(key: ValueKey(user?.uid)),
          if (userProvider.canAccessAdminPanel)
            _tile(
              icon: Icons.admin_panel_settings,
              title: 'Painel administrativo',
              iconColor: Colors.amberAccent,
              onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const AdminHubScreen())),
            ),
          _tile(
            icon: Icons.delete_forever_outlined,
            title: 'Excluir minha conta',
            subtitle: 'Apaga seus dados e o seu login',
            iconColor: Colors.redAccent,
            titleColor: Colors.redAccent,
            onTap: () => showDeleteAccountFlow(context),
          ),
          const SizedBox(height: 8),
          _tile(
            icon: Icons.logout,
            title: 'Sair',
            iconColor: Colors.redAccent,
            titleColor: Colors.redAccent,
            showChevron: false,
            onTap: () => _logout(context),
          ),
        ],
          );
        },
      ),
    );
  }

  Widget _tile({
    required IconData icon,
    required String title,
    String? subtitle,
    Color iconColor = Colors.cyanAccent,
    Color titleColor = Colors.white,
    bool showChevron = true,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.white.withAlpha(13),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  Icon(icon, color: iconColor),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            style: TextStyle(
                                color: titleColor,
                                fontSize: 15,
                                fontWeight: FontWeight.w600)),
                        if (subtitle != null && subtitle.isNotEmpty)
                          Text(subtitle,
                              style: const TextStyle(
                                  color: Colors.white54, fontSize: 12.5)),
                      ],
                    ),
                  ),
                  if (showChevron)
                    const Icon(Icons.chevron_right, color: Colors.white38),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}


/// Liga/desliga a entrada com biometria DESTA conta. O item sempre aparece;
/// fica desabilitado, com o motivo, se o aparelho não tem biometria cadastrada
/// ou se a conta entra por Google/Apple. Para ligar, digita a senha uma vez.
class _BiometricTile extends StatefulWidget {
  const _BiometricTile({super.key});

  @override
  State<_BiometricTile> createState() => _BiometricTileState();
}

class _BiometricTileState extends State<_BiometricTile> {
  bool _loaded = false;
  bool _deviceOk = false; // o aparelho tem Face ID / digital cadastrados
  bool _hasPassword = false; // a conta entra com e-mail e senha
  bool _enabled = false;
  bool _busy = false;
  String _label = 'Biometria';

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final current = FirebaseAuth.instance.currentUser;
    final hasPassword = (current?.providerData ?? const <UserInfo>[])
        .any((p) => p.providerId == 'password');
    final deviceOk = await BiometricLoginService.isAvailable();
    final enabled = hasPassword &&
        deviceOk &&
        await BiometricLoginService.isEnabledFor(current?.email);
    final label = deviceOk ? await BiometricLoginService.label() : 'Biometria';
    if (!mounted) return;
    setState(() {
      _loaded = true;
      _deviceOk = deviceOk;
      _hasPassword = hasPassword;
      _enabled = enabled;
      _label = label;
    });
  }

  Future<void> _toggle(bool value) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (!value) {
        await BiometricLoginService.disable(
            FirebaseAuth.instance.currentUser?.email);
      } else {
        final email = FirebaseAuth.instance.currentUser?.email;
        if (email == null) return;
        final password = await _askPassword(email);
        if (password == null || password.isEmpty) return;
        try {
          await FirebaseAuth.instance.currentUser!.reauthenticateWithCredential(
              EmailAuthProvider.credential(email: email, password: password));
        } on FirebaseAuthException {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                content: Text('Senha incorreta. Tente de novo.')));
          }
          return;
        }
        final ok = await BiometricLoginService.confirm(
            'Confirme para ativar a entrada com $_label');
        if (!ok) return;
        await BiometricLoginService.enable(email, password);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
      await _refresh();
    }
  }

  Future<String?> _askPassword(String email) {
    final controller = TextEditingController();
    bool obscure = true;
    return showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          backgroundColor: const Color(0xFF2c2c2e),
          title: Text('Ativar $_label',
              style: const TextStyle(color: Colors.white)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Digite a senha de $email uma vez. Ela fica guardada de forma criptografada só neste aparelho e é liberada apenas depois do $_label.',
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: controller,
                obscureText: obscure,
                autofocus: true,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  labelText: 'Senha',
                  suffixIcon: IconButton(
                    tooltip: obscure ? 'Mostrar senha' : 'Ocultar senha',
                    icon: Icon(obscure
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined),
                    onPressed: () => setLocal(() => obscure = !obscure),
                  ),
                ),
                onSubmitted: (v) => Navigator.of(ctx).pop(v),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Cancelar')),
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(controller.text),
                child: const Text('Ativar')),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const SizedBox.shrink();
    // O item sempre aparece, para a pessoa saber onde fica e por que não dá
    // para ligar (aparelho sem biometria cadastrada ou conta Google/Apple).
    final usable = _deviceOk && _hasPassword;
    final subtitle = usable
        ? 'Entre sem digitar a senha neste aparelho'
        : (!_deviceOk
            ? 'Cadastre Face ID ou digital nos Ajustes do aparelho para usar'
            : 'Contas Google/Apple entram pelo botão da própria rede');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.white.withAlpha(13),
        borderRadius: BorderRadius.circular(14),
        child: SwitchListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 16),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          secondary: Icon(
              _label == 'Face ID' ? Icons.face_unlock_outlined : Icons.fingerprint,
              color: usable ? Colors.cyanAccent : Colors.white38),
          title: Text('Entrar com $_label',
              style: TextStyle(
                  color: usable ? Colors.white : Colors.white54,
                  fontSize: 15,
                  fontWeight: FontWeight.w600)),
          subtitle: Text(subtitle,
              style: const TextStyle(color: Colors.white54, fontSize: 12.5)),
          value: usable && _enabled,
          activeTrackColor: Colors.cyanAccent.withAlpha(120),
          onChanged: (_busy || !usable) ? null : _toggle,
        ),
      ),
    );
  }
}
