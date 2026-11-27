// lib/screens/signup/journey_selection_screen.dart
//
// Segunda etapa do cadastro: a conta já foi criada (nome, CPF/CNPJ, e-mail,
// senha, celular e endereço) e agora a pessoa escolhe o que quer fazer no app.
// A escolha vira os SEGMENTOS da conta (as abas do app) e fica guardada em
// discoveryData.initialJourneySelection. Se a pessoa fechar o app antes de
// escolher, o app abre o seletor de segmentos na primeira entrada.

import 'package:carbon/services/signup_gate.dart';
import 'package:carbon/config/store_build.dart';
import 'package:carbon/screens/signup/company_discovery_screen.dart';
import 'package:carbon/screens/signup/widgets/vehicle_form_widget.dart';
import 'package:carbon/services/segment_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

class JourneySelectionScreen extends StatefulWidget {
  /// Usuário recém-criado no cadastro.
  final User user;

  /// true no cadastro de empresa (PJ).
  final bool isCompany;

  const JourneySelectionScreen({
    super.key,
    required this.user,
    required this.isCompany,
  });

  @override
  State<JourneySelectionScreen> createState() => _JourneySelectionScreenState();
}

class _JourneySelectionScreenState extends State<JourneySelectionScreen> {
  static const Color primaryColor = Color(0xFF00BFFF);

  /// Jornada do cadastro -> segmento do app (mesma regra do servidor).
  static const Map<String, String> _journeyToSegment = {
    'dirigir_ganhar': 'vehicle',
    'empresas_frota': 'vehicle',
    'area_de_mata': 'forest',
    'obras_construcao': 'construction',
    'viagens_aereas': 'flight',
    'reciclagem': 'recycling',
    'empresas_inventario': 'inventory',
    'projetos_carbono': 'project',
    'banco_extrato': 'bank',
    'financiamento': 'finance',
  };

  static const List<String> _vehicleJourneys = [
    'dirigir_ganhar',
    'empresas_frota',
  ];

  final Set<String> _selectedJourneys = {};
  bool _isContinuing = false;

  late final List<Map<String, dynamic>> _journeys = [
    {
      'key': 'area_de_mata',
      'icon': Icons.satellite_alt_outlined,
      'title': 'Área de Mata',
      'description':
          'Registre uma área e compense CO2 com verificação por satélite.',
      'color': Colors.greenAccent[400]!,
    },
    {
      'key': 'dirigir_ganhar',
      'icon': Icons.directions_car_filled_outlined,
      'title': 'Dirigir, Ganhar e Contribuir',
      'description':
          'Rode com seu carro, ganhe ou compense B2Y Coin por viagem.',
      'color': Colors.cyanAccent[400]!,
    },
    {
      'key': 'empresas_frota',
      'icon': Icons.local_shipping_outlined,
      'title': 'Empresas, Caminhão e Frota',
      'description':
          'Gerencie frota, motoristas e emissões — inclusive parado, com motor ligado.',
      'color': Colors.deepOrangeAccent[100]!,
    },
    if (widget.isCompany)
      {
        'key': 'empresas_inventario',
        'icon': Icons.fact_check_outlined,
        'title': 'Empresa: Inventário e Compensação',
        'description':
            'Registre as emissões da empresa por escopo, anexe evidências, exporte o relatório e compense.',
        'color': Colors.tealAccent[200]!,
      },
    {
      'key': 'obras_construcao',
      'icon': Icons.apartment_outlined,
      'title': 'Obras e Construção',
      'description':
          'Meça o carbono dos materiais pelas notas fiscais da obra e registre reduções.',
      'color': Colors.purpleAccent[100]!,
    },
    {
      'key': 'viagens_aereas',
      'icon': Icons.flight_takeoff_outlined,
      'title': 'Voos e Viagens Aéreas',
      'description':
          'Leia o cartão de embarque, meça a emissão do voo e compense.',
      'color': Colors.lightBlueAccent,
    },
    {
      'key': 'reciclagem',
      'icon': Icons.recycling_outlined,
      'title': 'Reciclagem',
      'description':
          'Envie o comprovante de destinação (MTR, CDF ou nota fiscal) e acompanhe a análise.',
      'color': Colors.amberAccent[400]!,
    },
    {
      'key': 'projetos_carbono',
      'icon': Icons.folder_special_outlined,
      'title': 'Projetos de Carbono',
      'description':
          'Estruture o projeto, organize os documentos e controle cada etapa até o registro.',
      'color': const Color(0xFF7CF29A),
    },
    // Banco e Financiamento ficam fora da versão da loja.
    if (!kStoreBuild)
      {
        'key': 'banco_extrato',
        'icon': Icons.account_balance_outlined,
        'title': 'Banco: Extrato de Carbono',
        'description':
            'Demonstração para bancos: a pegada das compras e de todas as frentes, meta e certificado.',
        'color': Colors.lightGreenAccent,
      },
    if (!kStoreBuild)
      {
        'key': 'financiamento',
        'icon': Icons.request_quote_outlined,
        'title': 'Financiamento Sustentável',
        'description':
            'Monte o dossiê de provas para o crédito verde: mata, frota, indústria e ESG.',
        'color': const Color(0xFF3DF5A8),
      },
  ];

  Future<void> _continue() async {
    if (_isContinuing || _selectedJourneys.isEmpty) return;
    setState(() => _isContinuing = true);

    final journeys = _selectedJourneys.toList();
    final segments = SegmentCatalog.normalize(
        journeys.map((j) => _journeyToSegment[j]).whereType<String>());

    // A tela de dados da frota (PJ) lê esta lista.
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('pendingJourneySelection', journeys);
    } catch (e) {
      debugPrint('Erro ao guardar seleção de jornada: $e');
    }

    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(widget.user.uid)
          .set({
        'discoveryData': {
          'initialJourneySelection': journeys,
          'answeredAt': FieldValue.serverTimestamp(),
        },
      }, SetOptions(merge: true));
    } catch (e) {
      debugPrint('Erro ao salvar a escolha de jornadas: $e');
    }

    // Os segmentos são o que monta as abas do app. Se falhar, o app abre o
    // seletor de segmentos na primeira entrada, então não trava o cadastro.
    try {
      await SegmentService.save(segments);
    } on SegmentException catch (e) {
      debugPrint('Erro ao salvar os segmentos: $e');
    }

    // Escolha salva: agora o AuthGate pode abrir o app (ou a confirmação de
    // e-mail) já com as áreas certas.
    signupInProgress.value = false;

    if (!mounted) return;
    final needsVehicle = journeys.any((j) => _vehicleJourneys.contains(j));
    if (!needsVehicle) {
      // O AuthGate abre o app (ou a confirmação de e-mail) na raiz.
      Navigator.of(context).popUntil((route) => route.isFirst);
      return;
    }
    if (widget.isCompany) {
      Navigator.of(context).pushReplacement(MaterialPageRoute(
        builder: (_) => CompanyDiscoveryScreen(user: widget.user),
      ));
    } else {
      Navigator.of(context).pushReplacement(MaterialPageRoute(
        builder: (_) => _PersonalVehicleStep(user: widget.user),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    // A conta já existe: voltar levaria de volta ao formulário de cadastro.
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: Colors.grey[900],
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 12),
                Text('Conta criada! O que você quer fazer primeiro?',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.orbitron(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.bold))
                    .animate()
                    .fadeIn(),
                const SizedBox(height: 8),
                Text(
                        'Escolha um ou mais. Você só verá o que escolher e pode mudar depois em Conta.',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.poppins(
                            color: Colors.white60, fontSize: 13))
                    .animate()
                    .fadeIn(delay: 100.ms),
                const SizedBox(height: 24),
                Expanded(
                  child: ListView.separated(
                    itemCount: _journeys.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 14),
                    itemBuilder: (context, index) {
                      final journey = _journeys[index];
                      final key = journey['key'] as String;
                      final isSelected = _selectedJourneys.contains(key);
                      final color = journey['color'] as Color;

                      return InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: _isContinuing
                            ? null
                            : () {
                                setState(() {
                                  if (isSelected) {
                                    _selectedJourneys.remove(key);
                                  } else {
                                    _selectedJourneys.add(key);
                                  }
                                });
                              },
                        child: Container(
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? color.withValues(alpha: 0.12)
                                : Colors.white.withValues(alpha: 0.04),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                                color: isSelected ? color : Colors.grey[800]!,
                                width: isSelected ? 2 : 1),
                          ),
                          child: Row(
                            children: [
                              Icon(journey['icon'] as IconData,
                                  color: color, size: 32),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(journey['title'] as String,
                                        style: GoogleFonts.rajdhani(
                                            color: Colors.white,
                                            fontSize: 17,
                                            fontWeight: FontWeight.bold)),
                                    const SizedBox(height: 4),
                                    Text(journey['description'] as String,
                                        style: GoogleFonts.poppins(
                                            color: Colors.white60,
                                            fontSize: 12.5)),
                                  ],
                                ),
                              ),
                              Icon(
                                isSelected
                                    ? Icons.check_circle
                                    : Icons.circle_outlined,
                                color: isSelected ? color : Colors.grey[700],
                              ),
                            ],
                          ),
                        ),
                      ).animate().fadeIn(delay: (150 + index * 80).ms);
                    },
                  ),
                ),
                const SizedBox(height: 16),
                _isContinuing
                    ? const Center(
                        child: CircularProgressIndicator(color: primaryColor))
                    : ElevatedButton(
                        onPressed:
                            _selectedJourneys.isEmpty ? null : _continue,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _selectedJourneys.isEmpty
                              ? Colors.grey[800]
                              : primaryColor,
                          foregroundColor: _selectedJourneys.isEmpty
                              ? Colors.grey[500]
                              : Colors.black87,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                        child: Text('Continuar',
                            style: GoogleFonts.poppins(
                                fontSize: 16, fontWeight: FontWeight.bold)),
                      ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Passo de veículo do cadastro pessoal (só para quem escolheu uma jornada
/// com veículo). Pode ser pulado: o veículo se cadastra depois, na aba Veículos.
class _PersonalVehicleStep extends StatelessWidget {
  final User user;
  const _PersonalVehicleStep({required this.user});

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        appBar: AppBar(
          title: Text('Cadastre seu veículo (opcional)',
              style: GoogleFonts.rajdhani(fontWeight: FontWeight.w600)),
          backgroundColor: Colors.grey[900],
          automaticallyImplyLeading: false,
        ),
        body: VehicleFormWidget(
          userId: user.uid,
          accountType: 'PF',
          onSkip: () => Navigator.of(context).popUntil((route) => route.isFirst),
        ),
      ),
    );
  }
}
