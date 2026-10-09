// lib/screens/construction/construction_home_screen.dart
import 'package:carbon/screens/construction/construction_onboarding_screen.dart';
import 'package:carbon/screens/construction/construction_site_create_screen.dart';
import 'package:carbon/screens/construction/construction_site_dashboard_screen.dart';
import 'package:carbon/services/construction_service.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class ConstructionHomeScreen extends StatefulWidget {
  const ConstructionHomeScreen({super.key});

  @override
  State<ConstructionHomeScreen> createState() => _ConstructionHomeScreenState();
}

class _ConstructionHomeScreenState extends State<ConstructionHomeScreen> {
  late Future<Map<String, dynamic>> _future;

  @override
  void initState() {
    super.initState();
    _future = ConstructionService.overview();
  }

  void _reload() {
    setState(() {
      _future = ConstructionService.overview();
    });
  }

  Future<void> _openOnboarding() async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => const ConstructionOnboardingScreen()));
    if (ok == true) _reload();
  }

  Future<void> _openCreateSite() async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => const ConstructionSiteCreateScreen()));
    if (ok == true) _reload();
  }

  Future<void> _openSite(Map<String, dynamic> site) async {
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => ConstructionSiteDashboardScreen(
            siteId: (site['id'] ?? '').toString(),
            siteName: (site['nome'] ?? 'Obra').toString())));
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Scaffold(
      appBar: AppBar(
        title: Text('Obras',
            style: GoogleFonts.rajdhani(fontWeight: FontWeight.bold)),
      ),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(snapshot.error.toString(),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white70)),
                    const SizedBox(height: 12),
                    ElevatedButton(
                        onPressed: _reload,
                        child: const Text('Tentar de novo')),
                  ],
                ),
              ),
            );
          }
          final data = snapshot.data ?? <String, dynamic>{};
          final company = data['company'];
          if (company == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('🏗️', style: TextStyle(fontSize: 56)),
                    const SizedBox(height: 16),
                    Text('Meça o carbono da sua obra',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.rajdhani(
                            color: Colors.white,
                            fontSize: 26,
                            fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    const Text(
                        'Cadastre a construtora e importe as notas fiscais dos materiais.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white60)),
                    const SizedBox(height: 20),
                    ElevatedButton(
                      onPressed: _openOnboarding,
                      style: ElevatedButton.styleFrom(
                          backgroundColor: primary,
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 28, vertical: 14)),
                      child: const Text('Começar',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
              ),
            );
          }
          final companyMap = ConstructionService.asMap(company);
          final sites = ConstructionService.asList(data['sites']);
          return RefreshIndicator(
            onRefresh: () async {
              _reload();
              await _future;
            },
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text((companyMap['razaoSocial'] ?? '').toString(),
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      Text('CNPJ ${companyMap['cnpj'] ?? ''}',
                          style: const TextStyle(
                              color: Colors.white54, fontSize: 12.5)),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                ElevatedButton.icon(
                  onPressed: _openCreateSite,
                  icon: const Icon(Icons.add),
                  label: const Text('Nova obra'),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: primary,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 14)),
                ),
                const SizedBox(height: 14),
                if (sites.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('Nenhuma obra cadastrada ainda.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white54)),
                  ),
                ...sites.map((s) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => _openSite(s),
                        child: Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.05),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: Colors.white12),
                          ),
                          child: Row(
                            children: [
                              const Text('🏢', style: TextStyle(fontSize: 26)),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text((s['nome'] ?? '').toString(),
                                        style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.bold)),
                                    Text(
                                        '${s['cidade'] ?? ''}/${s['uf'] ?? ''} · ${ConstructionService.asDouble(s['areaConstruidaM2']).toStringAsFixed(0)} m²',
                                        style: const TextStyle(
                                            color: Colors.white54,
                                            fontSize: 12.5)),
                                  ],
                                ),
                              ),
                              Icon(Icons.chevron_right, color: primary),
                            ],
                          ),
                        ),
                      ),
                    )),
              ],
            ),
          );
        },
      ),
    );
  }
}
