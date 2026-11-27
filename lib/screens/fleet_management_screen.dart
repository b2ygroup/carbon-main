// lib/screens/fleet_management_screen.dart
import 'package:carbon/config/store_build.dart';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:carbon/models/vehicle_type_enum.dart';
import 'package:carbon/screens/company/manage_drivers_screen.dart';
import 'package:carbon/screens/company/company_esg_dashboard_screen.dart';
import 'package:carbon/screens/company/deforestation_screen.dart';
import 'package:carbon/screens/company/corporate_bulk_purchase_screen.dart';
import 'package:carbon/screens/company/green_seal_status_screen.dart';
import 'package:carbon/screens/company/incentives/incentives_hub_screen.dart';
import 'package:carbon/screens/company/company_leaderboard_screen.dart';
import 'package:carbon/screens/idle_session_screen.dart';
import 'package:carbon/screens/registration_screen.dart';

class FleetManagementScreen extends StatefulWidget {
  const FleetManagementScreen({super.key});

  @override
  State<FleetManagementScreen> createState() => _FleetManagementScreenState();
}

class _FleetManagementScreenState extends State<FleetManagementScreen> {
  final User? _currentUser = FirebaseAuth.instance.currentUser;

  bool _isLoadingContext = true;
  bool _isCompanyView = false;
  String? _companyName;
  String? _scopeId;
  Map<String, String> _driverNamesById = {};
  List<String> _discoveryVehicleTypes = [];

  // Veículos antigos não têm marca/modelo gravados: busca no catálogo uma vez.
  final Map<String, String> _modelNames = {};
  final Set<String> _modelLookups = {};

  @override
  void initState() {
    super.initState();
    _loadContext();
  }

  Future<void> _loadContext() async {
    if (_currentUser == null) {
      setState(() => _isLoadingContext = false);
      return;
    }
    try {
      final ownDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(_currentUser.uid)
          .get();
      final ownData = ownDoc.data();
      final bool isCompany = ownData?['accountType'] == 'PJ';

      Map<String, String> driverNames = {};
      if (isCompany) {
        final driversSnapshot = await FirebaseFirestore.instance
            .collection('users')
            .where('companyId', isEqualTo: _currentUser.uid)
            .get();
        for (final d in driversSnapshot.docs) {
          driverNames[d.id] = (d.data()['fullName'] as String?) ?? 'Motorista';
        }
        driverNames[_currentUser.uid] =
            (ownData?['fullName'] as String?) ?? 'Empresa';
      }

      final discoveryData = ownData?['discoveryData'] as Map<String, dynamic>?;
      final vehicleTypes =
          (discoveryData?['vehicleTypes'] as List?)?.cast<String>() ?? [];

      if (mounted) {
        setState(() {
          _isCompanyView = isCompany;
          _companyName = ownData?['fullName'] as String?;
          _scopeId = _currentUser.uid;
          _driverNamesById = driverNames;
          _discoveryVehicleTypes = vehicleTypes;
          _isLoadingContext = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _isLoadingContext = false);
    }
  }

  Future<void> _resolveModelNames(Iterable<String> modelIds) async {
    final missing = modelIds
        .where((id) =>
            id.isNotEmpty &&
            !_modelNames.containsKey(id) &&
            !_modelLookups.contains(id))
        .toList();
    if (missing.isEmpty) return;
    _modelLookups.addAll(missing);
    try {
      for (var i = 0; i < missing.length; i += 30) {
        final end = i + 30 > missing.length ? missing.length : i + 30;
        final snap = await FirebaseFirestore.instance
            .collection('vehicle_models')
            .where(FieldPath.documentId, whereIn: missing.sublist(i, end))
            .get();
        for (final d in snap.docs) {
          final m = d.data();
          final name = '${m['make'] ?? ''} ${m['model'] ?? ''}'.trim();
          if (name.isNotEmpty) _modelNames[d.id] = name;
        }
      }
      if (mounted) setState(() {});
    } catch (_) {
      // Sem catálogo: a tela usa o apelido ou "Veículo".
    }
  }

  String _vehicleTitle(Map<String, dynamic> v) {
    final make = (v['make'] ?? '').toString().trim();
    final model = (v['model'] ?? '').toString().trim();
    final joined = '$make $model'.trim();
    if (joined.isNotEmpty) return joined;
    final fromCatalog = _modelNames[(v['modelId'] ?? '').toString()];
    if (fromCatalog != null) return fromCatalog;
    final nick = (v['nickname'] ?? '').toString().trim();
    return nick.isNotEmpty ? nick : 'Veículo';
  }

  Future<void> _deleteVehicle(String vehicleId, String ownerUserId) async {
    if (_currentUser == null) return;
    if (_isCompanyView && ownerUserId != _currentUser.uid) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Somente o motorista dono do veículo pode excluí-lo.'),
          backgroundColor: Colors.orangeAccent));
      return;
    }

    final bool? confirmDelete = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          backgroundColor: const Color(0xFF2c2c2e),
          title: const Text('Confirmar Exclusão',
              style: TextStyle(color: Colors.white)),
          content: const Text(
              'Tem certeza de que deseja excluir este veículo? Esta ação não pode ser desfeita.',
              style: TextStyle(color: Colors.white70)),
          actions: <Widget>[
            TextButton(
              child:
                  const Text('Cancelar', style: TextStyle(color: Colors.grey)),
              onPressed: () => Navigator.of(context).pop(false),
            ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
              child: const Text('EXCLUIR'),
              onPressed: () => Navigator.of(context).pop(true),
            ),
          ],
        );
      },
    );

    if (confirmDelete == true) {
      try {
        await FirebaseFirestore.instance
            .collection('vehicles')
            .doc(vehicleId)
            .delete();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content: Text('Veículo excluído com sucesso.'),
                backgroundColor: Colors.green),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
                content: Text('Erro ao excluir veículo: $e'),
                backgroundColor: Colors.red),
          );
        }
      }
    }
  }

  Widget? _buildDiscoveryBanner() {
    if (!_isCompanyView || !_discoveryVehicleTypes.contains('Caminhao')) {
      return null;
    }
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.deepOrangeAccent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border:
            Border.all(color: Colors.deepOrangeAccent.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(Icons.timer_outlined,
              color: Colors.deepOrangeAccent[100], size: 26),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Vimos que sua frota tem caminhão — cada veículo desse tipo abaixo tem um botão "Espera/Bomba" pra registrar tempo parado com motor ligado (carregando ou bombeando concreto).',
              style: TextStyle(
                  color: Colors.white.withAlpha(220),
                  fontSize: 12.5,
                  height: 1.4),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accentColor = Colors.cyanAccent[400]!;
    final discoveryBanner = _buildDiscoveryBanner();

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      floatingActionButton: (_isCompanyView && _currentUser != null)
          ? FloatingActionButton.extended(
              backgroundColor: accentColor,
              foregroundColor: Colors.black,
              icon: const Icon(Icons.add),
              label: const Text('Adicionar veículo'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const RegistrationScreen()),
              ),
            )
          : null,
      appBar: AppBar(
        title: Text(_isCompanyView ? 'Frota da Empresa' : 'Gestão de Frota',
            style: GoogleFonts.orbitron()),
        backgroundColor: Colors.black.withValues(alpha: 0.3),
        elevation: 0,
        actions: [
          if (_isCompanyView && _currentUser != null) ...[
            IconButton(
              icon: const Icon(Icons.bar_chart_outlined),
              tooltip: 'Painel ESG',
              onPressed: () {
                Navigator.of(context).push(MaterialPageRoute(
                  builder: (ctx) => CompanyEsgDashboardScreen(
                    companyId: _currentUser.uid,
                    companyName: _companyName ?? 'Empresa',
                  ),
                ));
              },
            ),
            IconButton(
              icon: const Icon(Icons.forest_outlined),
              tooltip: 'Desmatamento',
              onPressed: () {
                Navigator.of(context).push(MaterialPageRoute(
                  builder: (ctx) => DeforestationScreen(
                    companyId: _currentUser.uid,
                    companyName: _companyName ?? 'Empresa',
                  ),
                ));
              },
            ),
            IconButton(
              icon: const Icon(Icons.workspace_premium_outlined),
              tooltip: 'Selo Verde',
              onPressed: () {
                Navigator.of(context).push(MaterialPageRoute(
                  builder: (ctx) => const GreenSealStatusScreen(),
                ));
              },
            ),
            IconButton(
              icon: const Icon(Icons.savings_outlined),
              tooltip: 'Carbono e incentivos',
              onPressed: () {
                Navigator.of(context).push(MaterialPageRoute(
                  builder: (ctx) => const IncentivesHubScreen(),
                ));
              },
            ),
            if (!kStoreBuild)
            IconButton(
              icon: const Icon(Icons.local_offer_outlined),
              tooltip: 'Compra em Volume',
              onPressed: () {
                Navigator.of(context).push(MaterialPageRoute(
                  builder: (ctx) => const CorporateBulkPurchaseScreen(),
                ));
              },
            ),
            IconButton(
              icon: const Icon(Icons.groups_outlined),
              tooltip: 'Gerenciar motoristas',
              onPressed: () {
                Navigator.of(context).push(MaterialPageRoute(
                  builder: (ctx) => ManageDriversScreen(
                    companyId: _currentUser.uid,
                    companyName: _companyName ?? 'Empresa',
                  ),
                ));
              },
            ),
            IconButton(
              icon: const Icon(Icons.emoji_events_outlined),
              tooltip: 'Ranking de Motoristas',
              onPressed: () {
                Navigator.of(context).push(MaterialPageRoute(
                  builder: (ctx) => CompanyLeaderboardScreen(
                    companyId: _currentUser.uid,
                    companyName: _companyName ?? 'Empresa',
                  ),
                ));
              },
            ),
          ],
        ],
      ),
      body: _isLoadingContext
          ? Center(child: CircularProgressIndicator(color: accentColor))
          : _currentUser == null
              ? const Center(
                  child: Text('Usuário não logado.',
                      style: TextStyle(color: Colors.white70)))
              : Column(
                  children: [
                    if (discoveryBanner != null) discoveryBanner,
                    Expanded(
                      child: StreamBuilder<QuerySnapshot>(
                        stream: FirebaseFirestore.instance
                            .collection('vehicles')
                            .where(_isCompanyView ? 'companyId' : 'userId',
                                isEqualTo: _scopeId)
                            .orderBy('createdAt', descending: true)
                            .snapshots(),
                        builder: (context, snapshot) {
                          if (snapshot.connectionState ==
                              ConnectionState.waiting) {
                            return Center(
                                child: CircularProgressIndicator(
                                    color: accentColor));
                          }
                          if (snapshot.hasError) {
                            return Center(
                                child: Text(
                                    'Erro ao carregar veículos: ${snapshot.error}',
                                    style: const TextStyle(
                                        color: Colors.redAccent)));
                          }
                          if (!snapshot.hasData ||
                              snapshot.data!.docs.isEmpty) {
                            return Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text(
                                    _isCompanyView
                                        ? 'Nenhum veículo cadastrado.\nToque em "Adicionar veículo" para cadastrar os veículos da empresa.'
                                        : 'Nenhum veículo cadastrado.',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                        color: Colors.white70, fontSize: 16)),
                              ),
                            );
                          }

                          final vehicleDocs = snapshot.data!.docs;
                          final needModels = vehicleDocs
                              .map((d) => d.data() as Map<String, dynamic>)
                              .where((v) =>
                                  (v['make'] ?? '').toString().isEmpty &&
                                  (v['model'] ?? '').toString().isEmpty)
                              .map((v) => (v['modelId'] ?? '').toString())
                              .toSet();
                          if (needModels.isNotEmpty) {
                            WidgetsBinding.instance.addPostFrameCallback(
                                (_) => _resolveModelNames(needModels));
                          }

                          return ListView.builder(
                            padding: const EdgeInsets.all(12.0),
                            itemCount: vehicleDocs.length,
                            itemBuilder: (context, index) {
                              final vehicleDoc = vehicleDocs[index];
                              final vehicleData =
                                  vehicleDoc.data() as Map<String, dynamic>;
                              final vehicleType =
                                  vehicleTypeFromString(vehicleData['type']);
                              final ownerUserId =
                                  vehicleData['userId'] as String?;
                              final driverName = _isCompanyView
                                  ? (_driverNamesById[ownerUserId] ??
                                      'Motorista')
                                  : null;
                              final licensePlate =
                                  vehicleData['licensePlate'] as String? ?? '';
                              final displayName = _vehicleTitle(vehicleData);
                              final canOperate = !_isCompanyView ||
                                  ownerUserId == _currentUser.uid;
                              final isCaminhao =
                                  vehicleData['category'] == 'Caminhao';

                              return Card(
                                color: Colors.grey[850]?.withAlpha(200),
                                margin:
                                    const EdgeInsets.symmetric(vertical: 8.0),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  side: BorderSide(
                                      color: Colors.grey[700]!, width: 0.8),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(16.0),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Icon(
                                              vehicleType?.icon ??
                                                  Icons.directions_car,
                                              color:
                                                  vehicleType?.displayColor ??
                                                      Colors.white70,
                                              size: 36),
                                          const SizedBox(width: 16),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  displayName,
                                                  style: const TextStyle(
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      fontSize: 17,
                                                      color: Colors.white),
                                                ),
                                                const SizedBox(height: 4),
                                                Text(
                                                  'Placa: ${licensePlate.isEmpty ? 'N/A' : licensePlate} - Ano: ${vehicleData['year'] ?? 'N/A'}',
                                                  style: TextStyle(
                                                      color: Colors.white
                                                          .withAlpha(200),
                                                      fontSize: 13),
                                                ),
                                                if ((vehicleData['assignedDriverName'] ?? '')
                                                    .toString()
                                                    .isNotEmpty) ...[
                                                  const SizedBox(height: 4),
                                                  Text(
                                                      'Reservado para: ${vehicleData['assignedDriverName']}',
                                                      style: const TextStyle(
                                                          color: Colors.amberAccent,
                                                          fontSize: 12.5,
                                                          fontWeight:
                                                              FontWeight.w600)),
                                                ],
                                                if (driverName != null) ...[
                                                  const SizedBox(height: 4),
                                                  Text('Motorista: $driverName',
                                                      style: TextStyle(
                                                          color: accentColor,
                                                          fontSize: 12.5,
                                                          fontWeight:
                                                              FontWeight.w600)),
                                                ],
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 12),
                                      Divider(color: Colors.grey[700]),
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.end,
                                        children: [
                                          if (canOperate && isCaminhao)
                                            TextButton.icon(
                                              icon: const Icon(
                                                  Icons.timer_outlined,
                                                  size: 20),
                                              label: const Text('Espera/Bomba'),
                                              style: TextButton.styleFrom(
                                                  foregroundColor:
                                                      Colors.cyanAccent[100]),
                                              onPressed: licensePlate.isEmpty
                                                  ? null
                                                  : () {
                                                      Navigator.of(context)
                                                          .push(
                                                              MaterialPageRoute(
                                                        builder: (ctx) =>
                                                            IdleSessionScreen(
                                                          vehicleId:
                                                              vehicleDoc.id,
                                                          licensePlate:
                                                              licensePlate,
                                                          vehicleDisplayName:
                                                              displayName,
                                                        ),
                                                      ));
                                                    },
                                            ),
                                          if (!_isCompanyView ||
                                              ownerUserId == _currentUser.uid)
                                            TextButton.icon(
                                              icon: const Icon(
                                                  Icons.delete_outline,
                                                  size: 20),
                                              label: const Text('Excluir'),
                                              style: TextButton.styleFrom(
                                                  foregroundColor:
                                                      Colors.redAccent[100]),
                                              onPressed: () => _deleteVehicle(
                                                  vehicleDoc.id,
                                                  ownerUserId ?? ''),
                                            ),
                                        ],
                                      )
                                    ],
                                  ),
                                ),
                              );
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ),
    );
  }
}
