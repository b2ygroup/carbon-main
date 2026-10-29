// lib/screens/fleet/fleet_cockpit_screen.dart
//
// Cockpit do gestor de frota: quantos veículos e motoristas (próprios e
// terceiros), quem está em rota agora, quantas viagens iniciadas/finalizadas e
// quanto CO₂ foi emitido hoje, na semana e no mês, com acesso às viagens, às
// fotos de placa/hodômetro e aos horários.
import 'dart:async';
import 'dart:math' as math;

import 'package:carbon/screens/company/company_esg_dashboard_screen.dart';
import 'package:carbon/screens/company/incentives/incentives_hub_screen.dart';
import 'package:carbon/screens/company/manage_drivers_screen.dart';
import 'package:carbon/screens/fleet/fleet_benefits_card.dart';
import 'package:carbon/screens/fleet/fleet_format.dart';
import 'package:carbon/screens/fleet/fleet_offset_sheet.dart';
import 'package:carbon/screens/fleet/fleet_offsets_history_sheet.dart';
import 'package:carbon/screens/fleet/fleet_trips_screen.dart';
import 'package:carbon/screens/fleet_management_screen.dart';
import 'package:carbon/services/company_totals_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class FleetCockpitScreen extends StatefulWidget {
  const FleetCockpitScreen({super.key});

  @override
  State<FleetCockpitScreen> createState() => _FleetCockpitScreenState();
}

class _FleetCockpitScreenState extends State<FleetCockpitScreen>
    with WidgetsBindingObserver {
  static const Color _bg = Color(0xFF14131C);

  String _range = 'day';
  Map<String, dynamic>? _data;
  bool _loading = true;
  bool _fetching = false;
  bool _foreground = true;
  String? _error;
  DateTime? _updatedAt;
  Timer? _timer;
  String _companyName = 'Empresa';
  int _selectedDay = 13;
  bool _showAllDrivers = false;
  bool _showAllVehicles = false;

  String? get _uid => FirebaseAuth.instance.currentUser?.uid;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadCompanyName();
    _load();
    // Atualiza sozinho a cada minuto enquanto o app está aberto.
    _timer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (mounted && _foreground) _load(silent: true);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground && mounted) _load(silent: true);
  }

  Future<void> _loadCompanyName() async {
    final uid = _uid;
    if (uid == null) return;
    try {
      final snap =
          await FirebaseFirestore.instance.collection('users').doc(uid).get();
      final d = snap.data();
      final n = (d?['tradeName'] ?? d?['fullName'] ?? d?['companyName'] ?? '')
          .toString();
      if (n.isNotEmpty && mounted) setState(() => _companyName = n);
    } catch (_) {}
  }

  Future<void> _load({bool silent = false}) async {
    if (_fetching) return;
    _fetching = true;
    if (!silent && mounted) {
      setState(() {
        _loading = _data == null;
        _error = null;
      });
    }
    try {
      final res = await FirebaseFunctions.instanceFor(region: 'southamerica-east1')
          .httpsCallable('getFleetCockpit')
          .call<dynamic>({'range': _range});
      if (!mounted) return;
      setState(() {
        _data = FleetFmt.map(res.data);
        _updatedAt = DateTime.now();
        _loading = false;
        _error = null;
      });
    } on FirebaseFunctionsException catch (e) {
      if (!mounted) return;
      if (_data == null || !silent) {
        setState(() {
          _error = e.message ?? 'Não foi possível carregar o cockpit.';
          _loading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      if (_data == null || !silent) {
        setState(() {
          _error = 'Não foi possível carregar o cockpit. Verifique a conexão.';
          _loading = false;
        });
      }
    } finally {
      _fetching = false;
    }
  }

  // ------------------------------------------------------------ componentes

  Widget _card({required Widget child, EdgeInsets? padding, Color? border}) {
    return Container(
      width: double.infinity,
      padding: padding ?? const EdgeInsets.all(14),
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: Colors.white.withAlpha(12),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border ?? Colors.white.withAlpha(22)),
      ),
      child: child,
    );
  }

  Widget _title(String text, {Widget? trailing}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(text,
                style: GoogleFonts.orbitron(
                    color: Colors.cyanAccent, fontSize: 12, letterSpacing: 0.5)),
          ),
          if (trailing != null) trailing,
        ],
      ),
    );
  }

  Widget _kpi({
    required double width,
    required IconData icon,
    required Color color,
    required String label,
    required String value,
    required String sub,
    VoidCallback? onTap,
  }) {
    return SizedBox(
      width: width,
      child: Material(
        color: Colors.white.withAlpha(12),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: color.withAlpha(70)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(icon, color: color, size: 18),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(label,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white60, fontSize: 12)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(value,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 24,
                          fontWeight: FontWeight.bold)),
                ),
                const SizedBox(height: 4),
                Text(sub,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white54, fontSize: 11.5)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _rangeSelector() {
    return Row(
      children: [
        for (final r in const ['day', 'week', 'month'])
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(FleetFmt.rangeLabel(r)),
              selected: _range == r,
              onSelected: (_) {
                setState(() => _range = r);
                _load();
              },
              selectedColor: Colors.cyanAccent.withAlpha(60),
              backgroundColor: Colors.white.withAlpha(12),
              labelStyle: TextStyle(
                  color: _range == r ? Colors.cyanAccent : Colors.white70,
                  fontSize: 13),
              side: BorderSide(
                  color: _range == r ? Colors.cyanAccent : Colors.white24),
            ),
          ),
        const Spacer(),
        if (_updatedAt != null)
          Text('Atualizado ${FleetFmt.hm(_updatedAt!.millisecondsSinceEpoch)}',
              style: const TextStyle(color: Colors.white38, fontSize: 11.5)),
      ],
    );
  }

  // Viagens dos motoristas que ainda esperam a conferência do gestor.
  Widget _pendingBanner(Map<String, dynamic> data) {
    final pend = FleetFmt.map(data['pending']);
    final n = (pend['trips'] as num?)?.toInt() ?? 0;
    if (n == 0) return const SizedBox.shrink();
    final attention = (pend['needAttention'] as num?)?.toInt() ?? 0;
    final oldest = pend['oldestMs'];
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: Colors.amber.withAlpha(26),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.amber.withAlpha(150)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: _openPendingTrips,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.fact_check_outlined, color: Colors.amber),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      n == 1
                          ? '1 viagem aguardando sua aprovação'
                          : '$n viagens aguardando sua aprovação',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.bold),
                    ),
                  ),
                  const Icon(Icons.chevron_right, color: Colors.amber),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '${FleetFmt.km(pend['km'] as num?)} · ${FleetFmt.co2(pend['co2Kg'] as num?)} de CO₂'
                '${oldest != null ? ' · a mais antiga é de ${FleetFmt.dm(oldest)}' : ''}',
                style: const TextStyle(color: Colors.white70, fontSize: 12.5),
              ),
              const SizedBox(height: 6),
              Text(
                'Confira placa, hodômetro e itinerário. Só depois de aprovadas elas entram nos indicadores, na compensação, nos selos e no ranking.'
                '${attention > 0 ? '\n$attention com alerta ou sem foto: abra uma a uma.' : ''}',
                style: const TextStyle(
                    color: Colors.white60, fontSize: 12, height: 1.35),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: ElevatedButton.icon(
                  onPressed: _openPendingTrips,
                  icon: const Icon(Icons.rule, size: 18),
                  label: const Text('Revisar agora'),
                  style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.amber,
                      foregroundColor: Colors.black),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _kpis(Map<String, dynamic> data) {
    final totals = FleetFmt.map(data['totals']);
    final p = FleetFmt.map(FleetFmt.map(data['periods'])[_range]);
    final label = FleetFmt.rangeLabel(_range).toLowerCase();
    final offset = FleetFmt.num0(p['offsetKg']);
    final co2PerKm = FleetFmt.num0(p['co2PerKm']);
    // Saldo em aberto de todo o histórico (aprovado - compensado). Servidor
    // antigo, sem "balance": cai para o líquido do período.
    final bal = FleetFmt.map(data['balance']);
    final hasBalance = bal.isNotEmpty;
    final toOffset = hasBalance
        ? FleetFmt.num0(bal['toOffsetKg'])
        : FleetFmt.num0(p['netCo2Kg']);
    // "Para revisar" = viagens que ainda esperam a conferência do gestor.
    // Viagem já aprovada nunca volta para essa fila.
    final pend = FleetFmt.map(data['pending']);
    final toReview = (pend['trips'] as num?)?.toInt() ?? 0;
    final needAttention = (pend['needAttention'] as num?)?.toInt() ?? 0;

    return LayoutBuilder(
      builder: (context, c) {
        final w = (c.maxWidth - 10) / 2;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _kpi(
              width: w,
              icon: Icons.local_shipping,
              color: Colors.cyanAccent,
              label: 'Em rota agora',
              value: FleetFmt.int0(totals['inRoute'] as num?),
              sub:
                  '${FleetFmt.int0(totals['driversInRoute'] as num?)} motorista(s) na estrada\ntoque para ver quem está em rota',
              onTap: _scrollToActive,
            ),
            _kpi(
              width: w,
              icon: Icons.groups,
              color: Colors.lightBlueAccent,
              label: 'Motoristas ativos',
              value: FleetFmt.int0(totals['driversActive'] as num?),
              sub:
                  '${FleetFmt.int0(totals['driversOwn'] as num?)} próprios · ${FleetFmt.int0(totals['driversThirdParty'] as num?)} terceiros\ntoque para gerenciar',
              onTap: _openDrivers,
            ),
            _kpi(
              width: w,
              icon: Icons.cloud_outlined,
              color: Colors.orangeAccent,
              label: 'CO₂ emitido ($label)',
              value: FleetFmt.co2(p['co2Kg'] as num?),
              sub:
                  '${FleetFmt.int0(p['finished'] as num?)} viagens aprovadas · ${co2PerKm.toStringAsFixed(2)} kg/km',
              onTap: () => _openTripsList(status: 'approved'),
            ),
            _kpi(
              width: w,
              icon: Icons.straighten,
              color: Colors.greenAccent,
              label: 'Distância ($label)',
              value: FleetFmt.km(p['km'] as num?),
              sub:
                  '${FleetFmt.int0(p['started'] as num?)} iniciadas · ${FleetFmt.int0(p['finished'] as num?)} finalizadas',
              onTap: () => _openTripsList(status: 'approved'),
            ),
            _kpi(
              width: w,
              icon: Icons.eco_rounded,
              color: Colors.lightGreenAccent,
              label: 'CO₂ evitado ($label)',
              value: FleetFmt.co2(p['co2SavedKg'] as num?),
              sub:
                  '${FleetFmt.trees(p['treesEquivalent'] as num?)} árvores equivalentes\ntoque para ver as viagens',
              onTap: () => _openTripsList(status: 'approved'),
            ),
            _kpi(
              width: w,
              icon: Icons.smoke_free,
              color: toOffset > 0.01 ? Colors.redAccent : Colors.greenAccent,
              label: 'A compensar (total)',
              value: FleetFmt.co2(toOffset),
              sub: toOffset > 0.01
                  ? 'Emissão aprovada ainda em aberto · toque para compensar'
                  : 'Tudo o que foi aprovado já está compensado',
              onTap: () => _openOffset(toOffset, allTime: hasBalance),
            ),
            _kpi(
              width: w,
              icon: Icons.park_outlined,
              color: Colors.tealAccent,
              label: 'Compensado ($label)',
              value: FleetFmt.co2(offset),
              sub: hasBalance
                  ? 'Total já compensado: ${FleetFmt.co2(bal['offsetKg'] as num?)}\ntoque para ver o histórico'
                  : 'Toque para ver o histórico',
              onTap: _openOffsetsHistory,
            ),
            _kpi(
              width: w,
              icon: Icons.fact_check_outlined,
              color: toReview > 0 ? Colors.amber : Colors.white38,
              label: 'Para revisar',
              value: FleetFmt.int0(toReview),
              sub: toReview > 0
                  ? (needAttention > 0
                      ? '$needAttention com alerta ou sem foto · toque para aprovar'
                      : 'Aguardando sua aprovação · toque para aprovar')
                  : 'Nenhuma viagem aguardando',
              onTap: toReview > 0 ? _openPendingTrips : () => _openTripsList(),
            ),
            _kpi(
              width: w,
              icon: Icons.local_shipping_outlined,
              color: Colors.purpleAccent,
              label: 'Veículos',
              value: FleetFmt.int0(totals['vehicles'] as num?),
              sub:
                  '${FleetFmt.int0(totals['vehiclesInRoute'] as num?)} em rota · ${FleetFmt.int0(totals['vehiclesIdle'] as num?)} parados\ntoque para gerenciar',
              onTap: _openVehicles,
            ),
          ],
        );
      },
    );
  }

  Widget _activeCard(Map<String, dynamic> a) {
    final stale = a['stale'] == true;
    final abandoned = a['abandoned'] == true;
    final Color status = abandoned
        ? Colors.redAccent
        : (stale ? Colors.amber : Colors.greenAccent);
    final String statusLabel =
        abandoned ? 'Sem sinal há muito tempo' : (stale ? 'Sem sinal' : 'Em rota');
    final origin = (a['origin']?.toString() ?? '').trim();
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: status.withAlpha(16),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: status.withAlpha(90)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.white.withAlpha(22),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(a['plate']?.toString().isEmpty ?? true ? '-' : a['plate'].toString(),
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.8,
                        fontSize: 13)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(a['driverName']?.toString() ?? 'Motorista',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 14)),
              ),
              DriverTypeChip(type: a['driverType']?.toString()),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(color: status, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Text(statusLabel,
                  style: TextStyle(
                      color: status, fontSize: 12.5, fontWeight: FontWeight.w600)),
              const SizedBox(width: 8),
              Expanded(
                child: Text('último sinal ${FleetFmt.ago(a['lastPingMs'])}',
                    style: const TextStyle(color: Colors.white54, fontSize: 12)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Saída ${FleetFmt.hm(a['startMs'])}'
            '${origin.isEmpty ? '' : ' de $origin'}'
            ' · ${FleetFmt.duration(a['minutesElapsed'] as num?)} de viagem'
            ' · ${FleetFmt.km(FleetFmt.num0(a['distanceKm']))}',
            style: const TextStyle(color: Colors.white70, fontSize: 12.5),
          ),
          if (stale || abandoned)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                icon: const Icon(Icons.stop_circle_outlined, size: 18),
                label: const Text('Encerrar viagem'),
                style: TextButton.styleFrom(foregroundColor: Colors.amber),
                onPressed: () => _confirmCancel(a),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _confirmCancel(Map<String, dynamic> a) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF2c2c2e),
        title: const Text('Encerrar viagem?', style: TextStyle(color: Colors.white)),
        content: Text(
          'A viagem de ${a['driverName'] ?? 'motorista'} (${a['plate'] ?? ''}) sairá da lista "em rota". '
          'Use quando o celular do motorista ficou sem bateria ou sem sinal. '
          'Se ele ainda finalizar a viagem no app, ela será registrada normalmente.',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Voltar')),
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Encerrar')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await FirebaseFunctions.instanceFor(region: 'southamerica-east1')
          .httpsCallable('cancelTrip')
          .call<dynamic>({
        'driverId': a['userId'],
        'reason': 'Encerrada pelo gestor (sem sinal)',
      });
      await _load(silent: true);
    } on FirebaseFunctionsException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message ?? 'Não foi possível encerrar a viagem.')));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Não foi possível encerrar a viagem. Tente de novo.')));
    }
  }

  Widget _activeSection(Map<String, dynamic> data) {
    final active = FleetFmt.list(data['active']);
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _title('EM ROTA AGORA (${active.length})'),
          if (active.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text('Nenhum veículo em viagem neste momento.',
                  style: TextStyle(color: Colors.white54, fontSize: 13)),
            )
          else
            ...active.map(_activeCard),
        ],
      ),
    );
  }

  Widget _chartSection(Map<String, dynamic> data) {
    final daily = FleetFmt.list(data['daily']);
    if (daily.isEmpty) return const SizedBox.shrink();
    var maxV = 0.0;
    for (final d in daily) {
      maxV = math.max(maxV, FleetFmt.num0(d['co2Kg']));
    }
    final sel = daily[_selectedDay.clamp(0, daily.length - 1)];
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _title('CO₂ POR DIA (ÚLTIMOS 14 DIAS)'),
          SizedBox(
            height: 110,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < daily.length; i++)
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() => _selectedDay = i),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: Container(
                            height: maxV <= 0
                                ? 3.0
                                : math.max(3.0,
                                    100.0 * FleetFmt.num0(daily[i]['co2Kg']) / maxV),
                            decoration: BoxDecoration(
                              color: i == _selectedDay
                                  ? Colors.orangeAccent
                                  : Colors.orangeAccent.withAlpha(110),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              for (var i = 0; i < daily.length; i++)
                Expanded(
                  child: Text(
                    (daily[i]['date']?.toString() ?? '').length >= 10
                        ? daily[i]['date'].toString().substring(8, 10)
                        : '',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: i == _selectedDay ? Colors.white : Colors.white38,
                        fontSize: 10),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${(sel['date']?.toString() ?? '').split('-').reversed.join('/')}: '
            '${FleetFmt.co2(sel['co2Kg'] as num?)} · ${FleetFmt.km(sel['km'] as num?)} · '
            '${FleetFmt.int0(sel['trips'] as num?)} viagens',
            style: const TextStyle(color: Colors.white70, fontSize: 12.5),
          ),
        ],
      ),
    );
  }

  Widget _driversSection(Map<String, dynamic> data) {
    final rows = FleetFmt.list(data['byDriver']);
    final shown = _showAllDrivers ? rows : rows.take(6).toList();
    return _card(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _title('MOTORISTAS — ${FleetFmt.rangeLabel(_range).toUpperCase()}',
              trailing: TextButton(
                onPressed: _openDrivers,
                child: const Text('Gerenciar'),
              )),
          if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text(
                  'Nenhum motorista cadastrado. Toque em "Gerenciar" para adicionar motoristas próprios ou terceiros.',
                  style: TextStyle(color: Colors.white54, fontSize: 13)),
            ),
          ...shown.map((d) {
            final active = d['active'] != false;
            final inRoute = d['inRoute'] == true;
            return InkWell(
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => FleetTripsScreen(
                  initialRange: _range,
                  driverId: d['userId']?.toString(),
                  title: d['name']?.toString() ?? 'Motorista',
                ),
              )),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Opacity(
                  opacity: active ? 1 : 0.5,
                  child: Row(
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: inRoute ? Colors.greenAccent : Colors.white24,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(d['name']?.toString() ?? 'Motorista',
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          color: Colors.white, fontSize: 14)),
                                ),
                                const SizedBox(width: 6),
                                DriverTypeChip(
                                    type: d['driverType']?.toString(),
                                    company: d['thirdPartyCompany']?.toString()),
                                if (!active) ...[
                                  const SizedBox(width: 6),
                                  const Text('desativado',
                                      style: TextStyle(
                                          color: Colors.redAccent, fontSize: 11)),
                                ],
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${FleetFmt.int0(d['trips'] as num?)} viagens · ${FleetFmt.km(d['km'] as num?)} · ${FleetFmt.co2WithSaved(d['co2Kg'] as num?, d['co2SavedKg'] as num?)}',
                              style: const TextStyle(
                                  color: Colors.white54, fontSize: 12),
                            ),
                            if (((d['pending'] as num?) ?? 0) > 0)
                              Text(
                                '${FleetFmt.int0(d['pending'] as num?)} aguardando aprovação',
                                style: const TextStyle(
                                    color: Colors.amber, fontSize: 12),
                              ),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right, color: Colors.white38),
                    ],
                  ),
                ),
              ),
            );
          }),
          if (rows.length > 6)
            Align(
              alignment: Alignment.center,
              child: TextButton(
                onPressed: () => setState(() => _showAllDrivers = !_showAllDrivers),
                child: Text(_showAllDrivers
                    ? 'Mostrar menos'
                    : 'Mostrar todos (${rows.length})'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _vehiclesSection(Map<String, dynamic> data) {
    final rows = FleetFmt.list(data['byVehicle']);
    final shown = _showAllVehicles ? rows : rows.take(6).toList();
    return _card(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _title('VEÍCULOS — ${FleetFmt.rangeLabel(_range).toUpperCase()}',
              trailing: TextButton(
                onPressed: _openVehicles,
                child: const Text('Gerenciar'),
              )),
          if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text(
                  'Nenhum veículo cadastrado. Toque em "Gerenciar" para cadastrar os veículos da empresa.',
                  style: TextStyle(color: Colors.white54, fontSize: 13)),
            ),
          ...shown.map((v) {
            final inRoute = v['inRoute'] == true;
            final plate = v['plate']?.toString() ?? '';
            return InkWell(
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => FleetTripsScreen(
                  initialRange: _range,
                  vehicleId: v['vehicleId']?.toString(),
                  title: plate.isEmpty ? 'Veículo' : plate,
                ),
              )),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Icon(Icons.local_shipping,
                        color: inRoute ? Colors.greenAccent : Colors.white38,
                        size: 22),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                              '${plate.isEmpty ? '-' : plate}  ${v['name'] ?? ''}'.trim(),
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white, fontSize: 14)),
                          const SizedBox(height: 2),
                          Text(
                            '${FleetFmt.int0(v['trips'] as num?)} viagens · ${FleetFmt.km(v['km'] as num?)} · ${FleetFmt.co2WithSaved(v['co2Kg'] as num?, v['co2SavedKg'] as num?)}'
                            '${v['lastTripMs'] == null ? '' : ' · última ${FleetFmt.dm(v['lastTripMs'])}'}',
                            style: const TextStyle(color: Colors.white54, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: (inRoute ? Colors.greenAccent : Colors.white24).withAlpha(30),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(inRoute ? 'Em rota' : 'Parado',
                          style: TextStyle(
                              color: inRoute ? Colors.greenAccent : Colors.white60,
                              fontSize: 11,
                              fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
              ),
            );
          }),
          if (rows.length > 6)
            Align(
              alignment: Alignment.center,
              child: TextButton(
                onPressed: () => setState(() => _showAllVehicles = !_showAllVehicles),
                child: Text(_showAllVehicles
                    ? 'Mostrar menos'
                    : 'Mostrar todos (${rows.length})'),
              ),
            ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------ navegação

  void _openDrivers() {
    final uid = _uid;
    if (uid == null) return;
    Navigator.of(context)
        .push(MaterialPageRoute(
          builder: (_) => ManageDriversScreen(companyId: uid, companyName: _companyName),
        ))
        .then((_) => _load(silent: true));
  }

  void _openVehicles() {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const FleetManagementScreen()))
        .then((_) => _load(silent: true));
  }

  final GlobalKey _activeKey = GlobalKey();

  void _scrollToActive() {
    final ctx = _activeKey.currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(ctx,
        duration: const Duration(milliseconds: 350), curve: Curves.easeOut);
  }

  void _openTripsList({String status = 'all'}) {
    Navigator.of(context)
        .push(MaterialPageRoute(
          builder: (_) => FleetTripsScreen(
            initialRange: _range,
            initialStatus: status,
          ),
        ))
        .then((_) => _load(silent: true));
  }

  Future<void> _openOffsetsHistory() async {
    final uid = _uid;
    if (uid == null) return;
    final snap = await CompanyTotalsService.watch(uid)
        .firstWhere((t) => t.loaded)
        .timeout(const Duration(seconds: 8),
            onTimeout: () => const CompanyTotals(loaded: true));
    if (!mounted) return;
    final p = FleetFmt.map(FleetFmt.map(_data?['periods'])[_range]);
    final bal = FleetFmt.map(_data?['balance']);
    await showOffsetsHistorySheet(
      context,
      totals: snap,
      onOffset: () => _openOffset(
        bal.isNotEmpty
            ? FleetFmt.num0(bal['toOffsetKg'])
            : FleetFmt.num0(p['netCo2Kg']),
        allTime: bal.isNotEmpty,
      ),
    );
  }

  void _openTrips() {
    Navigator.of(context)
        .push(MaterialPageRoute(
          builder: (_) => FleetTripsScreen(initialRange: _range),
        ))
        .then((_) => _load(silent: true));
  }

  void _openPendingTrips() {
    Navigator.of(context)
        .push(MaterialPageRoute(
          builder: (_) => FleetTripsScreen(
            initialRange: _range,
            initialStatus: 'pending',
            title: 'Aprovar viagens',
          ),
        ))
        .then((_) => _load(silent: true));
  }

  Future<void> _openOffset(double pendingKg, {bool allTime = false}) async {
    final ok = await showFleetOffsetSheet(
      context,
      pendingKg: pendingKg > 0 ? pendingKg : 0,
      periodLabel:
          allTime ? 'total em aberto' : FleetFmt.rangeLabel(_range).toLowerCase(),
    );
    if (!mounted) return;
    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Compensação registrada. O painel já foi atualizado.'),
      ));
      _load(silent: true);
    }
  }

  void _openIncentives() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const IncentivesHubScreen()),
    );
  }

  void _openEsg() {
    final uid = _uid;
    if (uid == null) return;
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) =>
          CompanyEsgDashboardScreen(companyId: uid, companyName: _companyName),
    ));
  }

  Widget _actions() {
    Widget btn(IconData i, String t, VoidCallback f) => OutlinedButton.icon(
          icon: Icon(i, size: 18),
          label: Text(t),
          onPressed: f,
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.cyanAccent,
            side: BorderSide(color: Colors.cyanAccent.withAlpha(110)),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        );
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        btn(Icons.list_alt, 'Todas as viagens', _openTrips),
        btn(Icons.groups_outlined, 'Motoristas', _openDrivers),
        btn(Icons.local_shipping_outlined, 'Veículos', _openVehicles),
        btn(Icons.park_outlined, 'Compensar', () {
          final bal = FleetFmt.map(_data?['balance']);
          if (bal.isNotEmpty) {
            _openOffset(FleetFmt.num0(bal['toOffsetKg']), allTime: true);
            return;
          }
          final p = FleetFmt.map(FleetFmt.map(_data?['periods'])[_range]);
          _openOffset(FleetFmt.num0(p['netCo2Kg']).toDouble());
        }),
        btn(Icons.savings_outlined, 'Incentivos', _openIncentives),
        btn(Icons.bar_chart_outlined, 'Painel ESG', _openEsg),
      ],
    );
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final totals = FleetFmt.map(data?['totals']);
    final isEmptyFleet = data != null &&
        ((totals['vehicles'] as num?) ?? 0) == 0 &&
        ((totals['drivers'] as num?) ?? 0) == 0;

    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        title: Text('Cockpit da Frota', style: GoogleFonts.orbitron(fontSize: 16)),
        backgroundColor: Colors.black.withAlpha(77),
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Atualizar',
            onPressed: _fetching ? null : () => _load(),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: Colors.cyanAccent))
          : (_error != null && data == null)
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white70)),
                        const SizedBox(height: 12),
                        ElevatedButton(
                            onPressed: () => _load(),
                            child: const Text('Tentar de novo')),
                      ],
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: () => _load(),
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
                    children: [
                      Text(_companyName,
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 20,
                              fontWeight: FontWeight.bold)),
                      const SizedBox(height: 10),
                      _rangeSelector(),
                      const SizedBox(height: 12),
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Text('Sem conexão agora; mostrando os últimos dados. ($_error)',
                              style: const TextStyle(color: Colors.amber, fontSize: 12)),
                        ),
                      if (isEmptyFleet)
                        _card(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _title('COMECE POR AQUI'),
                              const Text(
                                '1. Cadastre os veículos da empresa.\n'
                                '2. Crie o acesso dos motoristas (próprios ou terceiros).\n'
                                '3. Cada motorista escolhe o veículo no app, fotografa a placa e o hodômetro e inicia a viagem. '
                                'Você acompanha tudo aqui.',
                                style: TextStyle(color: Colors.white70, height: 1.45, fontSize: 13.5),
                              ),
                            ],
                          ),
                        ),
                      if (data != null) ...[
                        _pendingBanner(data),
                        FleetBenefitsCard(
                          data: data,
                          onOpenTrips: () => _openTripsList(status: 'approved'),
                        ),
                        const SizedBox(height: 14),
                        _kpis(data),
                        const SizedBox(height: 14),
                        KeyedSubtree(key: _activeKey, child: _activeSection(data)),
                        _chartSection(data),
                        _driversSection(data),
                        _vehiclesSection(data),
                      ],
                      _actions(),
                      const SizedBox(height: 16),
                      const Text(
                        'CO₂ estimado por tipo de veículo e distância percorrida (fatores de emissão em validação). '
                        'Compensação em B2Y Coin é crédito de uso na plataforma e não substitui crédito de carbono certificado. '
                        'A B2Y Carbon não é certificadora nem auditora.',
                        style: TextStyle(color: Colors.white38, fontSize: 11.5, height: 1.4),
                      ),
                    ],
                  ),
                ),
    );
  }
}
