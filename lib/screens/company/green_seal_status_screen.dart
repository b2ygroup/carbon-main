// lib/screens/company/green_seal_status_screen.dart
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class GreenSealStatusScreen extends StatefulWidget {
  const GreenSealStatusScreen({super.key});

  @override
  State<GreenSealStatusScreen> createState() => _GreenSealStatusScreenState();
}

class _GreenSealStatusScreenState extends State<GreenSealStatusScreen> {
  static const Color primaryColor = Color(0xFF00E6A8);
  bool _isLoading = true;
  Map<String, dynamic>? _result;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final callable =
          FirebaseFunctions.instanceFor(region: 'southamerica-east1')
              .httpsCallable('checkGreenSealEligibility');
      final response = await callable.call<dynamic>({});
      final raw = response.data;
      final data = raw is Map
          ? raw.map((k, v) => MapEntry(k.toString(), v))
          : <String, dynamic>{};
      if (!mounted) return;
      setState(() => _result = data);
    } on FirebaseFunctionsException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message ??
          'Não foi possível verificar o Selo Verde agora. Tente de novo.');
    } catch (_) {
      if (!mounted) return;
      setState(() => _error =
          'Sem conexão. Confira a internet e tente de novo.');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[900],
      appBar: AppBar(
        title: Text('Selo Verde',
            style: GoogleFonts.rajdhani(fontWeight: FontWeight.bold)),
        backgroundColor: const Color(0xFF1A1A1A),
        elevation: 0,
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: primaryColor))
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.redAccent)),
                        const SizedBox(height: 16),
                        OutlinedButton.icon(
                          onPressed: _load,
                          icon: const Icon(Icons.refresh),
                          label: const Text('Tentar de novo'),
                        ),
                      ],
                    ),
                  ),
                )
              : _buildContent(),
    );
  }

  Widget _buildContent() {
    final result = _result!;
    final isEligible = result['isEligible'] as bool? ?? false;
    final totalCo2 = (result['totalCo2Kg'] as num?)?.toDouble() ?? 0.0;
    final co2Threshold =
        (result['co2ThresholdKg'] as num?)?.toDouble() ?? 10000.0;
    final meetsCo2 = result['meetsCo2Criteria'] as bool? ?? false;
    final hasArea = result['hasQualifyingArea'] as bool? ?? false;
    final areaName = result['qualifyingAreaName'] as String?;
    final monitoredDays =
        (result['monitoredDaysThreshold'] as num?)?.toInt() ?? 90;
    final avoided = (result['avoidedKg'] as num?)?.toDouble() ?? 0.0;
    final offset = (result['offsetKg'] as num?)?.toDouble() ?? 0.0;
    final progress =
        co2Threshold > 0 ? (totalCo2 / co2Threshold).clamp(0.0, 1.0) : 0.0;

    return Padding(
      padding: const EdgeInsets.all(20.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 110,
              height: 110,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isEligible
                    ? primaryColor.withValues(alpha: 0.15)
                    : Colors.grey[800],
                border: Border.all(
                    color: isEligible ? primaryColor : Colors.grey[600]!,
                    width: 2),
              ),
              child: Icon(
                isEligible ? Icons.verified : Icons.shield_outlined,
                color: isEligible ? primaryColor : Colors.white38,
                size: 52,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            isEligible ? 'Elegível para o Selo Verde' : 'Ainda não elegível',
            textAlign: TextAlign.center,
            style: GoogleFonts.orbitron(
                color: isEligible ? primaryColor : Colors.white70,
                fontSize: 18,
                fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 24),
          _criterionCard(
            met: meetsCo2,
            title: 'Impacto de CO₂ (evitado + compensado)',
            detail:
                '${totalCo2.toStringAsFixed(0)} kg de ${co2Threshold.toStringAsFixed(0)} kg necessários\n'
                'Evitado em viagens: ${avoided.toStringAsFixed(0)} kg · Compensado com B2Y Coin: ${offset.toStringAsFixed(0)} kg',
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 8,
                backgroundColor: Colors.white12,
                color: primaryColor,
              ),
            ),
          ),
          const SizedBox(height: 12),
          _criterionCard(
            met: hasArea,
            title: 'Área de Mata monitorada',
            detail: hasArea
                ? 'Área "$areaName" sem alertas há mais de $monitoredDays dias'
                : 'Nenhuma área com $monitoredDays+ dias de monitoramento limpo ainda',
          ),
          const Spacer(),
          const Text(
            'O Selo Verde exige os dois critérios: só compensar não basta, é preciso ter uma área monitorada por satélite comprovando preservação real. '
            'É um critério interno da B2Y Carbon, em fase de testes — não é certificação nem auditoria.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white38, fontSize: 11.5),
          ),
        ],
      ),
    );
  }

  Widget _criterionCard(
      {required bool met, required String title, required String detail}) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.grey[850],
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
            color:
                met ? primaryColor.withValues(alpha: 0.4) : Colors.grey[700]!),
      ),
      child: Row(
        children: [
          Icon(met ? Icons.check_circle : Icons.radio_button_unchecked,
              color: met ? primaryColor : Colors.white38, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(detail,
                    style:
                        const TextStyle(color: Colors.white54, fontSize: 12)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
