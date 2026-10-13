// lib/screens/segments/segment_account_screen.dart
import 'package:carbon/providers/trip_provider.dart';
import 'package:carbon/providers/user_provider.dart';
import 'package:carbon/providers/wallet_provider.dart';
import 'package:carbon/screens/admin_hub_screen.dart';
import 'package:carbon/services/segment_service.dart';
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

  Future<void> _logout(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF2c2c2e),
        title:
            const Text('Sair da conta?', style: TextStyle(color: Colors.white)),
        content: const Text('Você precisará entrar de novo para continuar.',
            style: TextStyle(color: Colors.white70)),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancelar')),
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Sair',
                  style: TextStyle(color: Colors.redAccent))),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    try {
      context.read<UserProvider>().clearUserDataOnLogout();
      context.read<TripProvider>().resetTripState();
      context.read<WalletProvider>().resetWalletState();
      await FirebaseAuth.instance.signOut();
    } catch (e) {
      debugPrint('Erro durante o logout: $e');
      if (FirebaseAuth.instance.currentUser != null) {
        await FirebaseAuth.instance.signOut();
      }
    }
  }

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

    return Scaffold(
      appBar: AppBar(
        title: Text('Conta',
            style: GoogleFonts.rajdhani(fontWeight: FontWeight.bold)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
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
                  child: Text(initial,
                      style: const TextStyle(
                          color: Colors.cyanAccent,
                          fontSize: 22,
                          fontWeight: FontWeight.bold)),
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
              ],
            ),
          ),
          const SizedBox(height: 16),
          _tile(
            icon: Icons.tune,
            title: 'Meus segmentos',
            subtitle: segmentNames,
            onTap: onEditSegments,
          ),
          if (userProvider.canAccessAdminPanel)
            _tile(
              icon: Icons.admin_panel_settings,
              title: 'Painel administrativo',
              iconColor: Colors.amberAccent,
              onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const AdminHubScreen())),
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
