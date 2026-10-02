// lib/screens/signup/personal_discovery_screen.dart
//
// Discovery da pessoa física. Também recupera a escolha feita na tela de
// Jornada (antes do PF/PJ), guardada temporariamente via SharedPreferences,
// e mescla tudo num só registro de discoveryData.

import 'package:carbon/screens/signup/vehicle_registration_signup_screen.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:carbon/screens/dashboard_screen.dart';

class PersonalDiscoveryScreen extends StatefulWidget {
  final User user;
  const PersonalDiscoveryScreen({super.key, required this.user});

  @override
  State<PersonalDiscoveryScreen> createState() =>
      _PersonalDiscoveryScreenState();
}

class _PersonalDiscoveryScreenState extends State<PersonalDiscoveryScreen> {
  static const Color primaryColor = Color(0xFF00BFFF);
  static const Color secondaryColor = Color(0xFF00FFFF);

  bool _isSaving = false;

  final Map<String, String> _usageOptions = {
    'reduzir_pegada': 'Reduzir minha pegada de carbono',
    'ganhar_coin_eletrico': 'Ganhar B2Y Coin com meu elétrico',
    'motorista_app': 'Dirijo por aplicativo (Uber, 99, etc.)',
    'compensar_viagens': 'Só quero compensar minhas viagens',
    'outro': 'Outro motivo',
  };
  final Set<String> _selectedUsages = {};

  bool get _canContinue => _selectedUsages.isNotEmpty;

  Future<void> _saveAndContinue() async {
    setState(() => _isSaving = true);

    // Declarado FORA do try, com valor padrão vazio — assim continua
    // acessível depois, mesmo se algo no try falhar antes de preenchê-lo.
    List<String> pendingJourneys = [];

    try {
      final prefs = await SharedPreferences.getInstance();
      pendingJourneys = prefs.getStringList('pendingJourneySelection') ?? [];

      await FirebaseFirestore.instance
          .collection('users')
          .doc(widget.user.uid)
          .update({
        'discoveryData': {
          'usageReasons': _selectedUsages.toList(),
          'initialJourneySelection': pendingJourneys,
          'answeredAt': FieldValue.serverTimestamp(),
        },
      });

      await prefs.remove('pendingJourneySelection');
    } catch (e) {
      debugPrint('Erro ao salvar discovery pessoal: $e');
      // Não bloqueia o cadastro por causa disso — segue o fluxo mesmo se falhar.
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }

    if (mounted) {
      // Decide a próxima tela pela jornada escolhida — só vai pra
      // cadastro de veículo se "dirigir_ganhar" ou "empresas_frota"
      // foram marcados. As outras jornadas (mata, reciclagem) ainda não
      // têm tela de cadastro própria construída — por enquanto caem
      // direto no Dashboard, sem forçar cadastro de veículo que não
      // faz sentido pra elas.
      final precisaDeVeiculo = pendingJourneys.contains('dirigir_ganhar') ||
          pendingJourneys.contains('empresas_frota');

      if (precisaDeVeiculo) {
        Navigator.of(context).pushReplacement(MaterialPageRoute(
          builder: (_) => VehicleRegistrationScreenForSignup(user: widget.user),
        ));
      } else {
        // Ajuste aqui se DashboardScreen exigir parâmetro obrigatório
        // (ex: `user: widget.user`) — não tenho certeza da assinatura
        // exata do construtor, escrevi supondo que não exige nenhum.
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const DashboardScreen()),
          (route) => false,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[900],
      appBar: AppBar(
        title: Text('Conte sobre você',
            style: GoogleFonts.rajdhani(fontWeight: FontWeight.w600)),
        backgroundColor: Colors.grey[900],
        automaticallyImplyLeading: false,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Isso leva 10 segundos e ajuda a gente a te mostrar as funções certas primeiro.',
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(color: Colors.white70, fontSize: 14),
              ).animate().fadeIn(),
              const SizedBox(height: 32),
              Text('Como você pretende usar o app?',
                  style: GoogleFonts.rajdhani(
                      color: primaryColor,
                      fontSize: 18,
                      fontWeight: FontWeight.w600)),
              Text('(marque todos que se aplicam)',
                  style:
                      GoogleFonts.poppins(color: Colors.white54, fontSize: 12)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: _usageOptions.entries.map((entry) {
                  final isSelected = _selectedUsages.contains(entry.key);
                  return FilterChip(
                    label: Text(entry.value),
                    selected: isSelected,
                    onSelected: (selected) {
                      setState(() {
                        if (selected) {
                          _selectedUsages.add(entry.key);
                        } else {
                          _selectedUsages.remove(entry.key);
                        }
                      });
                    },
                    backgroundColor: Colors.white.withValues(alpha: 0.05),
                    selectedColor: secondaryColor,
                    checkmarkColor: Colors.black,
                    labelStyle: TextStyle(
                        color: isSelected ? Colors.black : Colors.white70),
                    side: BorderSide(
                        color: isSelected ? secondaryColor : Colors.grey[700]!),
                  );
                }).toList(),
              ).animate().fadeIn(delay: 100.ms),
              const SizedBox(height: 48),
              _isSaving
                  ? const Center(
                      child: CircularProgressIndicator(color: primaryColor))
                  : ElevatedButton(
                      onPressed: _canContinue ? _saveAndContinue : null,
                      style: ElevatedButton.styleFrom(
                        backgroundColor:
                            _canContinue ? primaryColor : Colors.grey[800],
                        foregroundColor:
                            _canContinue ? Colors.black87 : Colors.grey[500],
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
    );
  }
}
