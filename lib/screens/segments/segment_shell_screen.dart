// lib/screens/segments/segment_shell_screen.dart
import 'dart:async';

import 'package:carbon/screens/aviation/aviation_home_screen.dart';
import 'package:carbon/screens/bank/bank_home_screen.dart';
import 'package:carbon/screens/construction/construction_home_screen.dart';
import 'package:carbon/screens/dashboard_screen.dart';
import 'package:carbon/screens/esg/esg_cockpit_screen.dart';
import 'package:carbon/screens/finance/finance_home_screen.dart';
import 'package:carbon/screens/fleet/fleet_cockpit_screen.dart';
import 'package:carbon/screens/forest_areas_list_screen.dart';
import 'package:carbon/screens/inventory/inventory_home_screen.dart';
import 'package:carbon/screens/projects/projects_home_screen.dart';
import 'package:carbon/screens/recycling/recycling_home_screen.dart';
import 'package:carbon/screens/segments/segment_account_screen.dart';
import 'package:carbon/screens/segments/segment_picker_screen.dart';
import 'package:carbon/services/biometric_login_service.dart';
import 'package:carbon/services/segment_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

class SegmentShellScreen extends StatefulWidget {
  const SegmentShellScreen({super.key});

  @override
  State<SegmentShellScreen> createState() => _SegmentShellScreenState();
}

class _SegmentShellScreenState extends State<SegmentShellScreen> {
  static const String _accountKey = 'account';
  static const String _cockpitKey = 'cockpit';
  static const String _fleetKey = 'fleet';
  bool _isCompany = false;

  List<String> _segments = const <String>[];
  String _currentKey = _accountKey;
  final Set<String> _visited = <String>{};
  bool _loading = true;
  String? _error;

  // Quando a conta é criada, o AuthGate abre esta casca antes de o discovery
  // gravar a escolha de jornada. Este listener recarrega UMA vez quando a
  // resposta do cadastro chega, para os segmentos saírem preenchidos.
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _userSub;
  bool _reloadedFromSignup = false;
  bool _reloadAfterLoad = false;

  @override
  void initState() {
    super.initState();
    _listenForSignupAnswers();
    _load();
    WidgetsBinding.instance.addPostFrameCallback((_) => _offerBiometric());
  }

  @override
  void dispose() {
    _userSub?.cancel();
    super.dispose();
  }

  // Depois de um login com senha, oferece entrar com Face ID / digital na
  // próxima vez. Pergunta uma única vez; dá para mudar depois em Conta.
  Future<void> _offerBiometric() async {
    final creds = BiometricLoginService.pending;
    BiometricLoginService.pending = null;
    if (creds == null || !mounted) return;
    if (!await BiometricLoginService.isAvailable()) return;
    // Só atualiza a senha se ESTA conta já tinha ativado a biometria; entrar
    // numa conta nunca mexe na biometria das outras.
    if (await BiometricLoginService.isEnabledFor(creds.email)) {
      await BiometricLoginService.enable(creds.email, creds.password);
      return;
    }
    if (await BiometricLoginService.wasAskedFor(creds.email)) return;
    final label = await BiometricLoginService.label();
    if (!mounted) return;
    final accept = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: const Color(0xFF1E1C27),
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                  label == 'Face ID'
                      ? Icons.face_unlock_outlined
                      : Icons.fingerprint,
                  size: 56,
                  color: Colors.cyanAccent),
              const SizedBox(height: 14),
              Text('Entrar com $label nesta conta?',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text(
                'Da próxima vez, ao digitar o e-mail ${creds.email}, você entra sem digitar a senha. O e-mail e a senha desta conta ficam guardados de forma criptografada só neste aparelho e são liberados apenas depois da biometria.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: Colors.white70, fontSize: 14, height: 1.4),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.cyanAccent,
                      foregroundColor: Colors.black,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14))),
                  child: Text('Ativar $label',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Agora não'),
              ),
            ],
          ),
        ),
      ),
    );
    if (accept == true) {
      final ok = await BiometricLoginService.confirm(
          'Confirme para ativar a entrada com $label');
      if (ok) {
        await BiometricLoginService.enable(creds.email, creds.password);
      }
    } else {
      await BiometricLoginService.markAskedFor(creds.email);
    }
  }

  void _listenForSignupAnswers() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    _userSub = FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .snapshots()
        .listen((snap) {
      if (_reloadedFromSignup || _segments.isNotEmpty) return;
      final data = snap.data();
      if (data == null) return;
      final discovery = data['discoveryData'];
      final journeys =
          discovery is Map ? discovery['initialJourneySelection'] : null;
      final hasAnswer = journeys is List && journeys.isNotEmpty;
      final storedSegments = data['segments'];
      final hasSegments = storedSegments is List && storedSegments.isNotEmpty;
      if (!hasAnswer && !hasSegments) return;
      if (_loading) {
        _reloadAfterLoad = true;
        return;
      }
      _reloadedFromSignup = true;
      _load();
    }, onError: (Object e) {
      debugPrint('Erro ao ouvir o cadastro do usuário: $e');
    });
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final segments = await SegmentService.load();
      bool isCompany = false;
      try {
        final uid = FirebaseAuth.instance.currentUser?.uid;
        if (uid != null) {
          final snap =
              await FirebaseFirestore.instance.collection('users').doc(uid).get();
          isCompany = snap.data()?['accountType'] == 'PJ';
        }
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _segments = segments;
        _isCompany = isCompany;
        _currentKey = segments.isEmpty
            ? _accountKey
            : (isCompany && segments.contains('vehicle')
                ? _fleetKey
                : segments.first);
        _visited
          ..clear()
          ..add(_currentKey);
        _loading = false;
      });
      if (_reloadAfterLoad && segments.isEmpty && !_reloadedFromSignup) {
        _reloadAfterLoad = false;
        _reloadedFromSignup = true;
        await _load();
      }
    } on SegmentException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    }
  }

  void _applySegments(List<String> saved) {
    final added = saved.where((k) => !_segments.contains(k)).toList();
    setState(() {
      _segments = saved;
      if (added.isNotEmpty) {
        _currentKey = added.first;
      } else if (_currentKey == _fleetKey && !saved.contains('vehicle')) {
        _currentKey = _isCompany ? _cockpitKey : saved.first;
      } else if (_currentKey != _accountKey &&
          _currentKey != _cockpitKey &&
          _currentKey != _fleetKey &&
          !saved.contains(_currentKey)) {
        _currentKey = saved.first;
      }
      _visited.removeWhere((k) =>
          k != _accountKey &&
          k != _cockpitKey &&
          k != _fleetKey &&
          !saved.contains(k));
      _visited.add(_currentKey);
    });
  }

  Future<void> _editSegments() async {
    final saved = await Navigator.of(context).push<List<String>>(
      MaterialPageRoute(
        builder: (_) => SegmentPickerScreen(initial: _segments),
      ),
    );
    if (saved != null && mounted) _applySegments(saved);
  }

  void _goTo(String key) {
    if (_segments.contains(key)) {
      setState(() {
        _currentKey = key;
        _visited.add(key);
      });
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Ative esse segmento em Conta > Meus segmentos.')));
  }

  Widget _buildPage(String key) {
    switch (key) {
      case _cockpitKey:
        return EsgCockpitScreen(onOpenSegment: _goTo);
      case _fleetKey:
        return const FleetCockpitScreen();
      case 'vehicle':
        return const DashboardScreen();
      case 'construction':
        return const ConstructionHomeScreen();
      case 'forest':
        return const ForestAreasListScreen();
      case 'flight':
        return const AviationHomeScreen();
      case 'recycling':
        return const RecyclingHomeScreen();
      case 'inventory':
        return const InventoryHomeScreen();
      case 'finance':
        return FinanceHomeScreen(
          activeSegments: _segments,
          onOpenSegment: _goTo,
        );
      case 'project':
        return ProjectsHomeScreen(
          activeSegments: _segments,
          onOpenSegment: _goTo,
        );
      case 'bank':
        return BankHomeScreen(
          activeSegments: _segments,
          onOpenSegment: _goTo,
        );
      default:
        return SegmentAccountScreen(
          segments: _segments,
          onEditSegments: _editSegments,
        );
    }
  }

  NavigationDestination _destination(String key) {
    if (key == _fleetKey) {
      return const NavigationDestination(
        icon: Icon(Icons.local_shipping_outlined),
        selectedIcon: Icon(Icons.local_shipping),
        label: 'Frota',
      );
    }
    if (key == _cockpitKey) {
      return const NavigationDestination(
        icon: Icon(Icons.space_dashboard_outlined),
        selectedIcon: Icon(Icons.space_dashboard),
        label: 'Cockpit',
      );
    }
    if (key == _accountKey) {
      return const NavigationDestination(
        icon: Icon(Icons.person_outline),
        selectedIcon: Icon(Icons.person),
        label: 'Conta',
      );
    }
    final info = SegmentCatalog.byKey(key);
    return NavigationDestination(
      icon: Icon(info.icon),
      selectedIcon: Icon(info.selectedIcon),
      label: info.navLabel,
    );
  }

  // A barra inferior mostra no máximo 5 destinos (padrão Material). Com mais
  // jornadas ativas, as 3 primeiras ficam fixas, o botão "Mais" abre a lista
  // das outras e a Conta fica sempre no canto.
  static const int _maxBarItems = 5;

  Future<void> _openMore(List<String> overflow) async {
    final chosen = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF1E1C27),
      isScrollControlled: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints:
              BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.7),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(4, 0, 4, 10),
                child: Text('Suas jornadas',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.bold)),
              ),
              for (final k in overflow) _moreTile(ctx, k),
              const Divider(color: Colors.white12, height: 24),
              ListTile(
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
                leading: const Icon(Icons.tune, color: Colors.white70),
                title: const Text('Editar jornadas ativas',
                    style: TextStyle(color: Colors.white70)),
                onTap: () => Navigator.of(ctx).pop('__edit__'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || chosen == null) return;
    if (chosen == '__edit__') {
      _editSegments();
      return;
    }
    setState(() {
      _currentKey = chosen;
      _visited.add(chosen);
    });
  }

  Widget _moreTile(BuildContext ctx, String key) {
    final selected = key == _currentKey;
    if (key == _fleetKey) {
      return _moreRow(ctx, key, Icons.local_shipping, 'Frota',
          'Veículos, motoristas e CO₂ da operação', Colors.cyanAccent, selected);
    }
    if (key == _cockpitKey) {
      return _moreRow(ctx, key, Icons.space_dashboard, 'Cockpit ESG',
          'Indicadores e ranking da empresa', Colors.cyanAccent, selected);
    }
    final info = SegmentCatalog.byKey(key);
    return _moreRow(ctx, key, info.selectedIcon, info.title, info.description,
        info.color, selected);
  }

  Widget _moreRow(BuildContext ctx, String key, IconData icon, String title,
      String subtitle, Color color, bool selected) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: selected ? color.withAlpha(30) : Colors.white.withAlpha(13),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => Navigator.of(ctx).pop(key),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                        color: color.withAlpha(36),
                        borderRadius: BorderRadius.circular(12)),
                    child: Icon(icon, color: color),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w600)),
                        Text(subtitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: Colors.white54,
                                fontSize: 12.5,
                                height: 1.3)),
                      ],
                    ),
                  ),
                  if (selected) Icon(Icons.check_circle, color: color),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  NavigationDestination _moreDestination(List<String> overflow) {
    // Se a jornada aberta está dentro do "Mais", o botão mostra o nome dela.
    if (overflow.contains(_currentKey)) {
      if (_currentKey == _fleetKey) {
        return const NavigationDestination(
          icon: Icon(Icons.local_shipping_outlined),
          selectedIcon: Icon(Icons.local_shipping),
          label: 'Frota',
          tooltip: 'Mais jornadas',
        );
      }
      if (_currentKey == _cockpitKey) {
        return const NavigationDestination(
          icon: Icon(Icons.space_dashboard_outlined),
          selectedIcon: Icon(Icons.space_dashboard),
          label: 'Cockpit',
        );
      }
      final info = SegmentCatalog.byKey(_currentKey);
      return NavigationDestination(
        icon: Icon(info.icon),
        selectedIcon: Icon(info.selectedIcon),
        label: info.navLabel,
        tooltip: 'Mais jornadas',
      );
    }
    return const NavigationDestination(
      icon: Icon(Icons.grid_view_outlined),
      selectedIcon: Icon(Icons.grid_view_rounded),
      label: 'Mais',
      tooltip: 'Mais jornadas',
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator(color: Colors.cyanAccent)),
      );
    }
    if (_error != null) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white70)),
                const SizedBox(height: 14),
                ElevatedButton(
                    onPressed: _load, child: const Text('Tentar de novo')),
              ],
            ),
          ),
        ),
      );
    }
    if (_segments.isEmpty) {
      return SegmentPickerScreen(
        isFirstRun: true,
        onSaved: _applySegments,
      );
    }

    final bool hasFleetTab = _isCompany && _segments.contains('vehicle');
    final keys = <String>[
      if (hasFleetTab) _fleetKey,
      if (_isCompany) _cockpitKey,
      ..._segments,
      _accountKey,
    ];
    final bool needsMore = keys.length > _maxBarItems;
    final List<String> barKeys =
        needsMore ? keys.sublist(0, _maxBarItems - 2) : keys;
    final List<String> overflow = needsMore
        ? keys.sublist(_maxBarItems - 2, keys.length - 1)
        : const <String>[];
    int selectedIndex;
    if (!needsMore) {
      selectedIndex = keys.indexOf(_currentKey);
    } else if (_currentKey == _accountKey) {
      selectedIndex = _maxBarItems - 1;
    } else if (overflow.contains(_currentKey)) {
      selectedIndex = _maxBarItems - 2;
    } else {
      selectedIndex = barKeys.indexOf(_currentKey);
    }
    if (selectedIndex < 0) selectedIndex = 0;
    int pageIndex = keys.indexOf(_currentKey);
    if (pageIndex < 0) pageIndex = 0;

    return Scaffold(
      body: IndexedStack(
        index: pageIndex,
        children: keys
            .map((k) => KeyedSubtree(
                  key: ValueKey<String>(k),
                  child: _visited.contains(k)
                      ? _buildPage(k)
                      : const SizedBox.shrink(),
                ))
            .toList(),
      ),
      bottomNavigationBar: NavigationBarTheme(
        data: NavigationBarThemeData(
          backgroundColor: const Color(0xFF1E1C27),
          indicatorColor: Colors.cyanAccent.withAlpha(46),
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
                color: states.contains(WidgetState.selected)
                    ? Colors.cyanAccent
                    : Colors.white60,
              )),
          labelTextStyle: WidgetStateProperty.resolveWith((states) {
            final selected = states.contains(WidgetState.selected);
            return TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.bold : FontWeight.w500,
              color: selected ? Colors.cyanAccent : Colors.white60,
            );
          }),
        ),
        child: NavigationBar(
          selectedIndex: selectedIndex,
          onDestinationSelected: (i) {
            if (!needsMore) {
              setState(() {
                _currentKey = keys[i];
                _visited.add(keys[i]);
              });
              return;
            }
            if (i == _maxBarItems - 2) {
              _openMore(overflow);
              return;
            }
            final key = i == _maxBarItems - 1 ? _accountKey : barKeys[i];
            setState(() {
              _currentKey = key;
              _visited.add(key);
            });
          },
          destinations: needsMore
              ? <NavigationDestination>[
                  ...barKeys.map(_destination),
                  _moreDestination(overflow),
                  _destination(_accountKey),
                ]
              : keys.map(_destination).toList(),
        ),
      ),
    );
  }
}
