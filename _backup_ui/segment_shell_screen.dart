// lib/screens/segments/segment_shell_screen.dart
import 'dart:async';

import 'package:carbon/screens/aviation/aviation_home_screen.dart';
import 'package:carbon/screens/construction/construction_home_screen.dart';
import 'package:carbon/screens/dashboard_screen.dart';
import 'package:carbon/screens/esg/esg_cockpit_screen.dart';
import 'package:carbon/screens/forest_areas_list_screen.dart';
import 'package:carbon/screens/inventory/inventory_home_screen.dart';
import 'package:carbon/screens/recycling/recycling_home_screen.dart';
import 'package:carbon/screens/segments/segment_account_screen.dart';
import 'package:carbon/screens/segments/segment_picker_screen.dart';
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
  }

  @override
  void dispose() {
    _userSub?.cancel();
    super.dispose();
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
            : (isCompany ? _cockpitKey : segments.first);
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
      } else if (_currentKey != _accountKey &&
          _currentKey != _cockpitKey &&
          !saved.contains(_currentKey)) {
        _currentKey = saved.first;
      }
      _visited.removeWhere(
          (k) => k != _accountKey && k != _cockpitKey && !saved.contains(k));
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
      default:
        return SegmentAccountScreen(
          segments: _segments,
          onEditSegments: _editSegments,
        );
    }
  }

  NavigationDestination _destination(String key) {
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

    final keys = <String>[if (_isCompany) _cockpitKey, ..._segments, _accountKey];
    int selectedIndex = keys.indexOf(_currentKey);
    if (selectedIndex < 0) selectedIndex = 0;

    return Scaffold(
      body: IndexedStack(
        index: selectedIndex,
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
          onDestinationSelected: (i) => setState(() {
            _currentKey = keys[i];
            _visited.add(keys[i]);
          }),
          destinations: keys.map(_destination).toList(),
        ),
      ),
    );
  }
}
