// lib/screens/admin_financial_panel_screen.dart
//
// Painel financeiro do admin: resumo geral + detalhamento por fonte, e
// as filas de confirmação de PIX individual e compra corporativa —
// nenhum saldo é creditado sem passar por aqui.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

/// Converte um mapa aninhado vindo de Cloud Functions (que no Android chega
/// como Map<Object?, Object?>, não Map<String, dynamic>) num mapa seguro
/// pra usar no Dart, sem quebrar em cast direto.
Map<String, dynamic> _asStringKeyedMap(dynamic value) {
  if (value is Map) {
    return value.map((k, v) => MapEntry(k.toString(), v));
  }
  return {};
}

class AdminFinancialPanelScreen extends StatefulWidget {
  const AdminFinancialPanelScreen({super.key});

  @override
  State<AdminFinancialPanelScreen> createState() =>
      _AdminFinancialPanelScreenState();
}

class _AdminFinancialPanelScreenState extends State<AdminFinancialPanelScreen> {
  static const Color primaryColor = Color(0xFF00BFFF);
  static const Color secondaryColor = Color(0xFF00FFFF);
  final _currencyFormatter =
      NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
  final _numberFormatter = NumberFormat("#,##0", "pt_BR");

  bool _isLoadingSummary = true;
  Map<String, dynamic>? _summary;
  final Set<String> _processingIds = {};

  @override
  void initState() {
    super.initState();
    _loadSummary();
  }

  Future<void> _loadSummary() async {
    setState(() => _isLoadingSummary = true);
    try {
      final callable =
          FirebaseFunctions.instanceFor(region: 'southamerica-east1')
              .httpsCallable('getFinancialSummary');
      final response = await callable.call<Map<Object?, Object?>>({});
      setState(() => _summary = _asStringKeyedMap(response.data));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Erro ao carregar resumo: $e'),
            backgroundColor: Colors.redAccent));
      }
    } finally {
      if (mounted) setState(() => _isLoadingSummary = false);
    }
  }

  Future<void> _confirmPix(String requestId) async {
    setState(() => _processingIds.add(requestId));
    try {
      final callable =
          FirebaseFunctions.instanceFor(region: 'southamerica-east1')
              .httpsCallable('confirmPixPurchase');
      await callable.call<Map<Object?, Object?>>({'requestId': requestId});
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('PIX confirmado, saldo creditado.'),
            backgroundColor: Colors.green));
      }
      _loadSummary();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Erro ao confirmar: $e'),
            backgroundColor: Colors.redAccent));
      }
    } finally {
      if (mounted) setState(() => _processingIds.remove(requestId));
    }
  }

  Future<void> _confirmBulk(String requestId) async {
    setState(() => _processingIds.add(requestId));
    try {
      final callable =
          FirebaseFunctions.instanceFor(region: 'southamerica-east1')
              .httpsCallable('confirmBulkPurchase');
      await callable.call<Map<Object?, Object?>>({'requestId': requestId});
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Compra corporativa confirmada.'),
            backgroundColor: Colors.green));
      }
      _loadSummary();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Erro ao confirmar: $e'),
            backgroundColor: Colors.redAccent));
      }
    } finally {
      if (mounted) setState(() => _processingIds.remove(requestId));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[900],
      appBar: AppBar(
        title: Text('Painel Financeiro', style: GoogleFonts.orbitron()),
        backgroundColor: const Color(0xFF1A1A1A),
        elevation: 0,
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _loadSummary),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadSummary,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _buildSummarySection(),
            const SizedBox(height: 24),
            Text('PIX aguardando confirmação',
                style: GoogleFonts.rajdhani(
                    color: primaryColor,
                    fontSize: 17,
                    fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            _buildPendingPixList(),
            const SizedBox(height: 24),
            Text('Compras corporativas aguardando confirmação',
                style: GoogleFonts.rajdhani(
                    color: primaryColor,
                    fontSize: 17,
                    fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            _buildPendingBulkList(),
            const SizedBox(height: 30),
          ],
        ),
      ),
    );
  }

  Widget _buildSummarySection() {
    if (_isLoadingSummary) {
      return const Center(
          child: Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(color: primaryColor)));
    }
    if (_summary == null) {
      return const Center(
          child: Text('Não foi possível carregar o resumo.',
              style: TextStyle(color: Colors.white54)));
    }

    final totalRevenue =
        (_summary!['totalRevenueBRL'] as num?)?.toDouble() ?? 0.0;
    final totalCoins =
        (_summary!['totalCoinsInCirculation'] as num?)?.toDouble() ?? 0.0;
    final bySource = _asStringKeyedMap(_summary!['bySource']);
    final pix = _asStringKeyedMap(bySource['pixIndividual']);
    final bulk = _asStringKeyedMap(bySource['corporateBulk']);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
                colors: [Color(0xFF0F6E56), Color(0xFF00E6A8)]),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('RECEITA TOTAL CONFIRMADA',
                  style: GoogleFonts.rajdhani(
                      color: Colors.white70,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1)),
              const SizedBox(height: 4),
              Text(_currencyFormatter.format(totalRevenue),
                  style: GoogleFonts.orbitron(
                      color: Colors.white,
                      fontSize: 30,
                      fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              Text(
                  '${_numberFormatter.format(totalCoins)} B2Y Coins em circulação',
                  style: const TextStyle(color: Colors.white70, fontSize: 13)),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text('Detalhamento por fonte',
            style: GoogleFonts.rajdhani(
                color: primaryColor,
                fontSize: 16,
                fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        _sourceCard(
          icon: Icons.pix,
          title: 'PIX Individual',
          revenue: (pix['revenueBRL'] as num?)?.toDouble() ?? 0.0,
          confirmedCount: pix['confirmedCount'] as int? ?? 0,
          pendingCount: pix['pendingCount'] as int? ?? 0,
        ),
        const SizedBox(height: 10),
        _sourceCard(
          icon: Icons.local_offer_outlined,
          title: 'Compra Corporativa em Volume',
          revenue: (bulk['revenueBRL'] as num?)?.toDouble() ?? 0.0,
          confirmedCount: bulk['confirmedCount'] as int? ?? 0,
          pendingCount: bulk['pendingCount'] as int? ?? 0,
        ),
      ],
    );
  }

  Widget _sourceCard({
    required IconData icon,
    required String title,
    required double revenue,
    required int confirmedCount,
    required int pendingCount,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.grey[850],
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey[700]!),
      ),
      child: Row(
        children: [
          Icon(icon, color: primaryColor, size: 26),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(
                    '$confirmedCount confirmada(s)${pendingCount > 0 ? ' • $pendingCount pendente(s)' : ''}',
                    style:
                        const TextStyle(color: Colors.white54, fontSize: 12)),
              ],
            ),
          ),
          Text(_currencyFormatter.format(revenue),
              style: GoogleFonts.orbitron(
                  color: primaryColor,
                  fontSize: 15,
                  fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  Widget _buildPendingPixList() {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('pix_purchase_requests')
          .where('status', isEqualTo: 'pendente')
          .orderBy('createdAt', descending: true)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
              child: Padding(
                  padding: EdgeInsets.all(12),
                  child: CircularProgressIndicator(color: primaryColor)));
        }
        if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
          return const Text('Nenhum PIX pendente.',
              style: TextStyle(color: Colors.white38, fontSize: 13));
        }
        return Column(
          children: snapshot.data!.docs.map((doc) {
            final data = doc.data() as Map<String, dynamic>;
            final amount = (data['amountBRL'] as num?)?.toDouble() ?? 0.0;
            final coins = data['coinsRequested'];
            final isProcessing = _processingIds.contains(doc.id);
            final referenceCode = data['referenceCode'] as String?;
            return Card(
              color: Colors.grey[850],
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: const Icon(Icons.pix, color: primaryColor),
                title: Text(
                    '${data['packageName'] ?? 'Pacote'} — $coins B2Y Coins',
                    style: const TextStyle(color: Colors.white)),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_currencyFormatter.format(amount),
                        style: const TextStyle(color: Colors.white54)),
                    if (referenceCode != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: secondaryColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                                color: secondaryColor.withValues(alpha: 0.4)),
                          ),
                          child: Text(referenceCode,
                              style: GoogleFonts.orbitron(
                                  color: secondaryColor,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold)),
                        ),
                      ),
                  ],
                ),
                isThreeLine: referenceCode != null,
                trailing: isProcessing
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: primaryColor))
                    : TextButton(
                        onPressed: () => _confirmPix(doc.id),
                        child: const Text('Confirmar',
                            style: TextStyle(color: secondaryColor)),
                      ),
              ),
            );
          }).toList(),
        );
      },
    );
  }

  Widget _buildPendingBulkList() {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('corporate_bulk_purchases')
          .where('status', isEqualTo: 'pending_confirmation')
          .orderBy('createdAt', descending: true)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
              child: Padding(
                  padding: EdgeInsets.all(12),
                  child: CircularProgressIndicator(color: primaryColor)));
        }
        if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
          return const Text('Nenhuma compra corporativa pendente.',
              style: TextStyle(color: Colors.white38, fontSize: 13));
        }
        return Column(
          children: snapshot.data!.docs.map((doc) {
            final data = doc.data() as Map<String, dynamic>;
            final total = (data['totalPriceBRL'] as num?)?.toDouble() ?? 0.0;
            final coins = data['coinsRequested'];
            final companyName = data['companyName'] as String? ?? 'Empresa';
            final isProcessing = _processingIds.contains(doc.id);
            return Card(
              color: Colors.grey[850],
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading:
                    const Icon(Icons.local_offer_outlined, color: primaryColor),
                title: Text('$companyName — $coins B2Y Coins',
                    style: const TextStyle(color: Colors.white)),
                subtitle: Text(_currencyFormatter.format(total),
                    style: const TextStyle(color: Colors.white54)),
                trailing: isProcessing
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: primaryColor))
                    : TextButton(
                        onPressed: () => _confirmBulk(doc.id),
                        child: const Text('Confirmar',
                            style: TextStyle(color: secondaryColor)),
                      ),
              ),
            );
          }).toList(),
        );
      },
    );
  }
}
