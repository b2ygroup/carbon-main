// lib/screens/admin_hub_screen.dart
//
// Ponto de entrada real do Painel Administrativo — diferente da tela do
// usuário comum, organizado por área de gestão.
import 'package:carbon/screens/admin_screen.dart';
import 'package:carbon/screens/admin_financial_panel_screen.dart';
import 'package:carbon/screens/admin_users_screen.dart';
import 'package:carbon/screens/admin_products_screen.dart';
import 'package:carbon/screens/admin_ads_screen.dart';
import 'package:carbon/screens/admin_trade_pricing_screen.dart';
import 'package:carbon/screens/admin_p2p_purchases_screen.dart';
import 'package:carbon/screens/admin_operations_screen.dart';
import 'package:carbon/screens/admin_verification_logs_screen.dart';
import 'package:carbon/screens/admin_recycling_screen.dart';
import 'package:carbon/screens/admin_incentive_requests_screen.dart';
import 'package:carbon/screens/offsets/admin_certified_offsets_screen.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AdminHubScreen extends StatelessWidget {
  const AdminHubScreen({super.key});

  static const Color accentColor = Color(0xFFFFC107);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0D0D0D),
      appBar: AppBar(
        title: Text('Painel Administrativo',
            style: GoogleFonts.orbitron(color: accentColor)),
        backgroundColor: Colors.black,
        elevation: 0,
        iconTheme: const IconThemeData(color: accentColor),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _buildQuickStats(),
          const SizedBox(height: 24),
          Text('GESTÃO',
              style: GoogleFonts.rajdhani(
                  color: Colors.white54, fontSize: 12, letterSpacing: 2)),
          const SizedBox(height: 10),
          _hubTile(
            context,
            icon: Icons.people_outline,
            title: 'Usuários',
            subtitle: 'Listagem, contagem, saldo por usuário',
            onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const AdminUsersScreen())),
          ),
          _hubTile(
            context,
            icon: Icons.account_balance_wallet_outlined,
            title: 'Financeiro',
            subtitle:
                'Receita, coins em circulação, confirmação de PIX e compra corporativa',
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const AdminFinancialPanelScreen())),
          ),
          _hubTile(
            context,
            icon: Icons.storefront_outlined,
            title: 'Produtos da Loja',
            subtitle: 'Criar, editar e desativar produtos do marketplace',
            onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const AdminProductsScreen())),
          ),
          _hubTile(
            context,
            icon: Icons.campaign_outlined,
            title: 'Anúncios',
            subtitle: 'Criar, editar e desativar anúncios do banner rotativo',
            onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const AdminAdsScreen())),
          ),
          _hubTile(
            context,
            icon: Icons.price_change_outlined,
            title: 'Preços do Trade',
            subtitle: 'Preço base e faixas de desconto da Compra Corporativa',
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const AdminTradePricingScreen())),
          ),
          _hubTile(
            context,
            icon: Icons.pending_actions_outlined,
            title: 'Compras P2P Pendentes',
            subtitle:
                'Aprovar ou rejeitar compras do Trade aguardando confirmação de pagamento',
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const AdminP2PPurchasesScreen())),
          ),
          _hubTile(
            context,
            icon: Icons.fact_check_outlined,
            title: 'Correção de Operações',
            subtitle:
                'Ajuste manual de saldo e cancelamento de ordens travadas',
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const AdminOperationsScreen())),
          ),
          _hubTile(
            context,
            icon: Icons.fact_check_outlined,
            title: 'Log de Verificações',
            subtitle: 'Auditoria de toda tentativa de foto de placa/hodômetro',
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const AdminVerificationLogsScreen())),
          ),
          _hubTile(
            context,
            icon: Icons.verified_outlined,
            title: 'Compensação certificada',
            subtitle: 'Cotar, confirmar pagamento e registrar aposentadoria',
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const AdminCertifiedOffsetsScreen())),
          ),
          _hubTile(
            context,
            icon: Icons.recycling,
            title: 'Reciclagem',
            subtitle: 'Conferir comprovantes de destinação e aprovar ou recusar',
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const AdminRecyclingScreen())),
          ),
          _hubTile(
            context,
            icon: Icons.support_agent_outlined,
            title: 'Pedidos de incentivos',
            subtitle: 'Empresas que pediram diagnóstico de Lei do Bem, LIR, PSA, fomento',
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const AdminIncentiveRequestsScreen())),
          ),
          const SizedBox(height: 20),
          Text('FERRAMENTAS',
              style: GoogleFonts.rajdhani(
                  color: Colors.white54, fontSize: 12, letterSpacing: 2)),
          const SizedBox(height: 10),
          _hubTile(
            context,
            icon: Icons.build_outlined,
            title: 'Ferramentas Técnicas',
            subtitle: 'Conceder admin, limpar duplicatas de modelos',
            onTap: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const AdminScreen())),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickStats() {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance.collection('users').snapshots(),
      builder: (context, snapshot) {
        final userCount = snapshot.data?.docs.length ?? 0;
        return Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.grey[900],
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: accentColor.withValues(alpha: 0.25)),
          ),
          child: Row(
            children: [
              const Icon(Icons.people, color: accentColor, size: 28),
              const SizedBox(width: 14),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                      snapshot.connectionState == ConnectionState.waiting
                          ? '...'
                          : '$userCount',
                      style: GoogleFonts.orbitron(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.bold)),
                  const Text('usuários cadastrados',
                      style: TextStyle(color: Colors.white54, fontSize: 12)),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _hubTile(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback? onTap,
  }) {
    final bool isEnabled = onTap != null;
    return Card(
      color: Colors.grey[900],
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
            color: isEnabled
                ? accentColor.withValues(alpha: 0.2)
                : Colors.grey[850]!),
      ),
      child: ListTile(
        enabled: isEnabled,
        leading: Icon(icon, color: isEnabled ? accentColor : Colors.white24),
        title: Text(title,
            style: TextStyle(
                color: isEnabled ? Colors.white : Colors.white38,
                fontWeight: FontWeight.w600)),
        subtitle: Text(subtitle,
            style: TextStyle(
                color: isEnabled ? Colors.white54 : Colors.white24,
                fontSize: 12)),
        trailing: isEnabled
            ? const Icon(Icons.chevron_right, color: Colors.white38)
            : null,
        onTap: onTap,
      ),
    );
  }
}
