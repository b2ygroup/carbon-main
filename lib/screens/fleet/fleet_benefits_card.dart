// lib/screens/fleet/fleet_benefits_card.dart
//
// "Benefícios da sua frota": o que os veículos limpos (elétricos etc.) já
// evitaram, em CO₂ e em árvores equivalentes, mais a posição da empresa no
// ranking. Sem este cartão o veículo elétrico ficaria invisível no cockpit,
// já que ele emite ~0 e o painel só mostrava emissão.
//
// Os números vêm do servidor (getFleetCockpit -> benefits), só de viagens
// aprovadas pelo gestor. O ranking vem de getCompanyImpactRanking.
import 'package:carbon/screens/fleet/fleet_format.dart';
import 'package:carbon/screens/global_dashboard_screen.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class FleetBenefitsCard extends StatefulWidget {
  /// Resposta do getFleetCockpit.
  final Map<String, dynamic> data;

  /// Abre a lista de viagens aprovadas.
  final VoidCallback? onOpenTrips;

  const FleetBenefitsCard({super.key, required this.data, this.onOpenTrips});

  @override
  State<FleetBenefitsCard> createState() => _FleetBenefitsCardState();
}

class _RankInfo {
  final int position;
  final int total;
  final bool greenSeal;
  const _RankInfo(this.position, this.total, this.greenSeal);
}

class _FleetBenefitsCardState extends State<FleetBenefitsCard> {
  static const Color _neon = Color(0xFF00F5D4);
  Future<_RankInfo?>? _rank;

  @override
  void initState() {
    super.initState();
    _rank = _loadRank();
  }

  Future<_RankInfo?> _loadRank() async {
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return null;
      final res = await FirebaseFunctions.instanceFor(region: 'southamerica-east1')
          .httpsCallable('getCompanyImpactRanking')
          .call<Map<Object?, Object?>>({});
      final list = (res.data['ranking'] as List?) ?? const [];
      for (var i = 0; i < list.length; i++) {
        final m = list[i];
        if (m is Map && m['companyId'] == uid) {
          return _RankInfo(i + 1, list.length, m['hasGreenSeal'] == true);
        }
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  static String _trees(num? v) => FleetFmt.trees(v);

  @override
  Widget build(BuildContext context) {
    final b = FleetFmt.map(widget.data['benefits']);
    final avoided = (b['co2AvoidedKg'] as num?)?.toDouble() ?? 0;
    final trees = (b['treesEquivalent'] as num?)?.toDouble() ?? 0;
    final cleanTrips = (b['cleanTrips'] as num?)?.toInt() ?? 0;
    final cleanKm = (b['cleanKm'] as num?)?.toDouble() ?? 0;
    final offset = (b['offsetKg'] as num?)?.toDouble() ?? 0;
    final coins = (b['coinsEarned'] as num?)?.toDouble() ?? 0;
    final kgPerTree = (b['kgPerTree'] as num?)?.toInt() ?? 22;
    final hasData = avoided > 0 || offset > 0;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0D3B2E), Color(0xFF0B2A3A)],
        ),
        border: Border.all(color: _neon.withAlpha(110)),
        boxShadow: [
          BoxShadow(color: _neon.withAlpha(40), blurRadius: 22, spreadRadius: 1),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.eco_rounded, color: _neon, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text('BENEFÍCIOS DA SUA FROTA',
                    style: GoogleFonts.orbitron(
                        color: Colors.white,
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                        letterSpacing: .6)),
              ),
              FutureBuilder<_RankInfo?>(
                future: _rank,
                builder: (context, snap) {
                  final r = snap.data;
                  if (r == null) return const SizedBox.shrink();
                  return InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => const GlobalDashboardScreen())),
                    child: Container(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFD700).withAlpha(30),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                            color: const Color(0xFFFFD700).withAlpha(140)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.emoji_events,
                              color: Color(0xFFFFD700), size: 14),
                          const SizedBox(width: 4),
                          Text(
                              '${r.position}º de ${r.total}${r.greenSeal ? ' · Selo Verde' : ''}',
                              style: const TextStyle(
                                  color: Color(0xFFFFD700),
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (!hasData)
            const Text(
              'Assim que o gestor aprovar as primeiras viagens de veículos elétricos ou de baixa emissão, '
              'o CO₂ evitado e as árvores equivalentes aparecem aqui.',
              style: TextStyle(color: Colors.white70, fontSize: 13.5, height: 1.45),
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _stat(
                    value: avoided,
                    format: (v) => FleetFmt.co2(v),
                    label: 'CO₂ evitado',
                    color: Colors.greenAccent,
                  ),
                ),
                Expanded(
                  child: _stat(
                    value: trees,
                    format: _trees,
                    label: 'árvores equivalentes',
                    color: _neon,
                    icon: Icons.park,
                  ),
                ),
                Expanded(
                  child: _stat(
                    value: cleanTrips.toDouble(),
                    format: (v) => FleetFmt.int0(v),
                    label: 'viagens limpas\n${FleetFmt.km(cleanKm)}',
                    color: Colors.lightBlueAccent,
                  ),
                ),
              ],
            ),
          if (hasData && coins > 0) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                const Icon(Icons.toll, color: Color(0xFFFFD700), size: 16),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                      '${coins.toStringAsFixed(2).replaceAll('.', ',')} B2Y Coins gerados pela frota limpa, usados para compensar emissões',
                      style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
                ),
              ],
            ),
          ],
          if (hasData && offset > 0) ...[
            const SizedBox(height: 6),
            Text('+ ${FleetFmt.co2(offset)} já compensados pela empresa',
                style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                    'Equivalência estimada (~$kgPerTree kg de CO₂ por árvore ao ano), não é medição por árvore. '
                    'Só viagens aprovadas.',
                    style: const TextStyle(
                        color: Colors.white38, fontSize: 10.5, height: 1.35)),
              ),
              if (widget.onOpenTrips != null && cleanTrips > 0)
                TextButton(
                  onPressed: widget.onOpenTrips,
                  child: const Text('Ver viagens'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _stat({
    required double value,
    required String Function(double) format,
    required String label,
    required Color color,
    IconData? icon,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: value),
            duration: const Duration(milliseconds: 1400),
            curve: Curves.easeOutCubic,
            builder: (context, v, _) => FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, color: color, size: 20),
                    const SizedBox(width: 4),
                  ],
                  Text(format(v),
                      style: GoogleFonts.orbitron(
                          color: color,
                          fontSize: 20,
                          fontWeight: FontWeight.bold)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(label,
              style: const TextStyle(
                  color: Colors.white70, fontSize: 11.5, height: 1.3)),
        ],
      ),
    );
  }
}
