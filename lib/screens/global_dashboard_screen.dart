// lib/screens/global_dashboard_screen.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

class GlobalDashboardScreen extends StatefulWidget {
  const GlobalDashboardScreen({super.key});

  @override
  State<GlobalDashboardScreen> createState() => _GlobalDashboardScreenState();
}

class _CompanyRankingEntry {
  final String companyId;
  final String companyName;
  final double totalCo2Kg;
  final int treesEquivalent;
  final double treesExact;
  final bool hasGreenSeal;

  _CompanyRankingEntry({
    required this.companyId,
    required this.companyName,
    required this.totalCo2Kg,
    required this.treesEquivalent,
    required this.treesExact,
    required this.hasGreenSeal,
  });
}

class _GlobalDashboardScreenState extends State<GlobalDashboardScreen> {
  final NumberFormat _numberFormatter = NumberFormat("#,##0", "pt_BR");
  final NumberFormat _decimalFormatter = NumberFormat("#,##0.0", "pt_BR");

  /// Árvores equivalentes: 2 casas abaixo de 1, 1 casa até 10, inteiro acima.
  String _trees(double v) {
    if (v >= 10) return _numberFormatter.format(v.round());
    if (v >= 1) return _decimalFormatter.format(v);
    return NumberFormat("#,##0.00", "pt_BR").format(v);
  }

  static const Color goldColor = Color(0xFFFFD700);
  static const Color silverColor = Color(0xFFC0C0C0);
  static const Color bronzeColor = Color(0xFFCD7F32);

  bool _isLoading = true;
  double _totalCo2SavedKg = 0;
  double _totalDistanceKm = 0;
  int _totalMembers = 0;
  double _totalCoinsInCirculation = 0;
  double _totalDeforestationHectares = 0;
  double _totalDeforestationTons = 0;
  int _plantioActionsCount = 0;
  int _co2CompensationActionsCount = 0;

  bool _isLoadingRanking = true;
  List<_CompanyRankingEntry> _companyRanking = [];

  @override
  void initState() {
    super.initState();
    _loadGlobalStats();
    _loadCompanyRanking();
  }

  Future<void> _loadGlobalStats() async {
    try {
      final tripsSnapshot =
          await FirebaseFirestore.instance.collection('trips').get();
      double co2Saved = 0, distance = 0;
      for (final doc in tripsSnapshot.docs) {
        final data = doc.data();
        if ((data['approvalStatus'] as String? ?? 'approved') != 'approved') {
          continue;
        }
        co2Saved += (data['co2SavedKg'] as num?)?.toDouble() ?? 0;
        distance += (data['distanceKm'] as num?)?.toDouble() ?? 0;
      }

      final usersSnapshot =
          await FirebaseFirestore.instance.collection('users').get();

      final walletsSnapshot =
          await FirebaseFirestore.instance.collection('wallets').get();
      double coinsTotal = 0;
      for (final doc in walletsSnapshot.docs) {
        final data = doc.data();
        coinsTotal += (data['balance'] as num?)?.toDouble() ?? 0;
      }

      final deforestationSnapshot = await FirebaseFirestore.instance
          .collection('deforestation_records')
          .get();
      double defHectares = 0, defTons = 0;
      for (final doc in deforestationSnapshot.docs) {
        final data = doc.data();
        defHectares += (data['areaHectares'] as num?)?.toDouble() ?? 0;
        defTons += (data['co2EquivalentTons'] as num?)?.toDouble() ?? 0;
      }

      // Mapa productId -> category, para classificar as compras.
      final productsSnapshot =
          await FirebaseFirestore.instance.collection('products').get();
      final Map<String, String> categoryByProductId = {
        for (final doc in productsSnapshot.docs)
          doc.id: (doc.data()['category'] as String?) ?? 'outro',
      };

      final purchasesSnapshot =
          await FirebaseFirestore.instance.collection('purchases').get();
      int plantioCount = 0;
      int co2CompCount = 0;
      for (final doc in purchasesSnapshot.docs) {
        final productId = doc.data()['productId'] as String?;
        final category = categoryByProductId[productId];
        if (category == 'plantio') plantioCount++;
        if (category == 'compensacao_co2') co2CompCount++;
      }

      if (mounted) {
        setState(() {
          _totalCo2SavedKg = co2Saved;
          _totalDistanceKm = distance;
          _totalMembers = usersSnapshot.docs.length;
          _totalCoinsInCirculation = coinsTotal;
          _totalDeforestationHectares = defHectares;
          _totalDeforestationTons = defTons;
          _plantioActionsCount = plantioCount;
          _co2CompensationActionsCount = co2CompCount;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _loadCompanyRanking() async {
    setState(() => _isLoadingRanking = true);
    try {
      final callable =
          FirebaseFunctions.instanceFor(region: 'southamerica-east1')
              .httpsCallable('getCompanyImpactRanking');
      final response = await callable.call<Map<Object?, Object?>>({});
      final data = response.data;
      final rankingRaw = (data['ranking'] as List?) ?? [];

      final ranking = rankingRaw.map((item) {
        final map = item is Map
            ? item.map((k, v) => MapEntry(k.toString(), v))
            : <String, dynamic>{};
        return _CompanyRankingEntry(
          companyId: map['companyId'] as String? ?? '',
          companyName: map['companyName'] as String? ?? 'Empresa',
          totalCo2Kg: (map['totalCo2Kg'] as num?)?.toDouble() ?? 0.0,
          treesEquivalent: (map['treesEquivalent'] as num?)?.toInt() ?? 0,
          treesExact: (map['treesExact'] as num?)?.toDouble() ??
              ((map['treesEquivalent'] as num?)?.toDouble() ?? 0),
          hasGreenSeal: map['hasGreenSeal'] as bool? ?? false,
        );
      }).toList();

      if (mounted) {
        setState(() {
          _companyRanking = ranking;
          _isLoadingRanking = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _isLoadingRanking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Impacto Global',
            style: GoogleFonts.orbitron(fontWeight: FontWeight.bold)),
        backgroundColor: const Color(0xFF1c1c1e),
      ),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: Colors.cyanAccent))
          : RefreshIndicator(
              onRefresh: () async {
                await _loadGlobalStats();
                await _loadCompanyRanking();
              },
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildAmazonSection(),
                    const SizedBox(height: 28),
                    _buildCompanyRankingSection(),
                    const SizedBox(height: 28),
                    Text('Estatísticas da Comunidade',
                        style: GoogleFonts.orbitron(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: Colors.white)),
                    const Divider(
                        color: Colors.cyanAccent,
                        thickness: 0.5,
                        endIndent: 150),
                    const SizedBox(height: 16),
                    GridView.count(
                      crossAxisCount: 2,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                      childAspectRatio: 1.6,
                      children: [
                        _buildGlobalStatCard(
                          title: 'CO₂ Total Economizado',
                          value:
                              '${_numberFormatter.format(_totalCo2SavedKg)} kg',
                          icon: Icons.eco,
                          color: Colors.greenAccent,
                        ),
                        _buildGlobalStatCard(
                          title: 'KM Sustentáveis Totais',
                          value:
                              '${_numberFormatter.format(_totalDistanceKm)} km',
                          icon: Icons.drive_eta,
                          color: Colors.blueAccent,
                        ),
                        _buildGlobalStatCard(
                          title: 'Membros Ativos',
                          value: _numberFormatter.format(_totalMembers),
                          icon: Icons.people,
                          color: Colors.purpleAccent,
                        ),
                        _buildGlobalStatCard(
                          title: 'B2Y Coins em Circulação',
                          value:
                              _numberFormatter.format(_totalCoinsInCirculation),
                          icon: Icons.toll,
                          color: Colors.amberAccent,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildCompanyRankingSection() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Colors.amber[900]!.withValues(alpha: 0.4),
            Colors.grey[900]!,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: goldColor.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.emoji_events, color: goldColor, size: 22),
              const SizedBox(width: 8),
              Text('Ranking de Empresas',
                  style: GoogleFonts.orbitron(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Colors.white)),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Impacto de frota (viagens elétricas) somado à compensação direta de CO₂ — com ou sem veículos.',
            style: GoogleFonts.poppins(fontSize: 12.5, color: Colors.white70),
          ),
          const SizedBox(height: 16),
          if (_isLoadingRanking)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(
                  child: CircularProgressIndicator(
                      color: goldColor, strokeWidth: 2)),
            )
          else if (_companyRanking.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text(
                  'Nenhuma empresa com impacto registrado ainda — seja a primeira do ranking.',
                  style: TextStyle(color: Colors.white54, fontSize: 13)),
            )
          else
            Column(
              children: _companyRanking.asMap().entries.map((entry) {
                final position = entry.key + 1;
                final company = entry.value;
                Color? medalColor;
                if (position == 1) medalColor = goldColor;
                if (position == 2) medalColor = silverColor;
                if (position == 3) medalColor = bronzeColor;

                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 16,
                        backgroundColor: medalColor ?? Colors.grey[800],
                        child: medalColor != null
                            ? const Icon(Icons.emoji_events,
                                color: Colors.black87, size: 16)
                            : Text('$position',
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(company.companyName,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w600,
                                          fontSize: 13.5)),
                                ),
                                if (company.hasGreenSeal) ...[
                                  const SizedBox(width: 6),
                                  const Icon(Icons.verified,
                                      color: Colors.greenAccent, size: 14),
                                ],
                              ],
                            ),
                            Text(
                                '${_trees(company.treesExact)} árvores equivalentes',
                                style: const TextStyle(
                                    color: Colors.white38, fontSize: 11)),
                          ],
                        ),
                      ),
                      Text('${_numberFormatter.format(company.totalCo2Kg)} kg',
                          style: GoogleFonts.orbitron(
                              color: goldColor,
                              fontSize: 13,
                              fontWeight: FontWeight.bold)),
                    ],
                  ),
                );
              }).toList(),
            ),
        ],
      ),
    ).animate().fadeIn(duration: 600.ms).slideY(begin: 0.1);
  }

  Widget _buildAmazonSection() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Colors.green[900]!.withValues(alpha: 0.6),
            Colors.grey[900]!
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.greenAccent.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Nosso Impacto na Floresta',
              style: GoogleFonts.orbitron(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.white)),
          const SizedBox(height: 4),
          Text(
            'Cada compensação feita na plataforma financia ações reais de preservação.',
            style: GoogleFonts.poppins(fontSize: 12.5, color: Colors.white70),
          ),
          const SizedBox(height: 20),
          Center(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(7, (index) {
                final size = 26.0 + (index.isEven ? 10 : 0);
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Icon(Icons.park,
                          color: Colors.greenAccent[400], size: size)
                      .animate()
                      .fadeIn(delay: (150 * index).ms, duration: 500.ms)
                      .scale(
                          begin: const Offset(0.3, 0.3),
                          curve: Curves.easeOutBack),
                );
              }),
            ),
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: _buildAmazonCounter(
                  label: 'Ações de plantio\nfinanciadas',
                  value: _plantioActionsCount.toDouble(),
                  isInt: true,
                  color: Colors.greenAccent[400]!,
                ),
              ),
              Expanded(
                child: _buildAmazonCounter(
                  label: 'Toneladas de CO2\ncompensadas (desmat.)',
                  value: _totalDeforestationTons,
                  isInt: false,
                  color: Colors.cyanAccent[400]!,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _buildAmazonCounter(
                  label: 'Ações de compensação\nde CO2 financiadas',
                  value: _co2CompensationActionsCount.toDouble(),
                  isInt: true,
                  color: Colors.amberAccent[400]!,
                ),
              ),
              Expanded(
                child: _buildAmazonCounter(
                  label: 'Hectares registrados\npara compensação',
                  value: _totalDeforestationHectares,
                  isInt: false,
                  color: Colors.orangeAccent[400]!,
                ),
              ),
            ],
          ),
        ],
      ),
    ).animate().fadeIn(duration: 600.ms).slideY(begin: 0.1);
  }

  Widget _buildAmazonCounter({
    required String label,
    required double value,
    required bool isInt,
    required Color color,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: value),
            duration: const Duration(milliseconds: 1400),
            curve: Curves.easeOutCubic,
            builder: (context, animatedValue, child) {
              return Text(
                isInt
                    ? _numberFormatter.format(animatedValue)
                    : _decimalFormatter.format(animatedValue),
                style: GoogleFonts.orbitron(
                    fontSize: 24, fontWeight: FontWeight.bold, color: color),
              );
            },
          ),
          const SizedBox(height: 2),
          Text(label,
              style: GoogleFonts.rajdhani(
                  fontSize: 11.5, color: Colors.white70, height: 1.2)),
        ],
      ),
    );
  }

  Widget _buildGlobalStatCard({
    required String title,
    required String value,
    required IconData icon,
    required Color color,
  }) {
    return Card(
      color: const Color(0xFF2D2F41),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(icon, color: color, size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.rajdhani(
                        color: Colors.white70,
                        fontWeight: FontWeight.bold,
                        fontSize: 13),
                  ),
                ),
              ],
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: GoogleFonts.orbitron(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
