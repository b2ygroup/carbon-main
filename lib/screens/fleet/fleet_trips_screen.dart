// lib/screens/fleet/fleet_trips_screen.dart
//
// Todas as viagens da frota, com filtros (situação, período, motorista
// próprio/terceiro, só com alerta) e acesso ao detalhe de cada viagem.
//
// Aprovação: a viagem de um motorista da empresa nasce "aguardando
// aprovação". O gestor confere placa, hodômetro e itinerário (tela de
// detalhe) e só então ela entra nos indicadores, na compensação, nos selos e
// no ranking. Aqui também dá para aprovar em lote as viagens sem alerta.
import 'package:carbon/screens/fleet/fleet_format.dart';
import 'package:carbon/screens/fleet/fleet_trip_detail_screen.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class FleetTripsScreen extends StatefulWidget {
  final String initialRange; // day | week | month | all
  final String initialStatus; // all | pending | approved | rejected
  final String? driverId;
  final String? vehicleId;
  final String title;

  const FleetTripsScreen({
    super.key,
    this.initialRange = 'month',
    this.initialStatus = 'all',
    this.driverId,
    this.vehicleId,
    this.title = 'Viagens da frota',
  });

  @override
  State<FleetTripsScreen> createState() => _FleetTripsScreenState();
}

class _FleetTripsScreenState extends State<FleetTripsScreen> {
  late String _range;
  late String _status;
  String _driverType = 'all'; // all | own | third_party
  bool _onlyFlagged = false;
  bool _loading = true;
  bool _bulkRunning = false;
  String? _error;
  List<Map<String, dynamic>> _trips = const <Map<String, dynamic>>[];
  int _total = 0;
  bool _truncated = false;

  @override
  void initState() {
    super.initState();
    _range = widget.initialRange;
    _status = widget.initialStatus;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await FirebaseFunctions.instanceFor(region: 'southamerica-east1')
          .httpsCallable('getFleetTrips')
          .call<dynamic>({
        'range': _range,
        'limit': 200,
        if (_status != 'all') 'status': _status,
        if (widget.driverId != null) 'driverId': widget.driverId,
        if (widget.vehicleId != null) 'vehicleId': widget.vehicleId,
        if (_onlyFlagged) 'onlyFlagged': true,
        if (_driverType != 'all') 'driverType': _driverType,
      });
      final data = FleetFmt.map(res.data);
      if (!mounted) return;
      setState(() {
        _trips = FleetFmt.list(data['trips']);
        _total = (data['total'] as num?)?.toInt() ?? _trips.length;
        _truncated = data['truncated'] == true;
        _loading = false;
      });
    } on FirebaseFunctionsException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message ?? 'Não foi possível carregar as viagens.';
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Não foi possível carregar as viagens. Verifique a conexão.';
        _loading = false;
      });
    }
  }

  Future<void> _openDetail(Map<String, dynamic> t) async {
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => FleetTripDetailScreen(trip: t),
    ));
    if (changed == true && mounted) _load();
  }

  // Viagens pendentes e "limpas": sem alerta e com as três fotos.
  List<Map<String, dynamic>> get _cleanPending => _trips
      .where((t) =>
          t['approvalStatus'] == 'pending' && t['needsAttention'] != true)
      .toList();

  Future<void> _approveClean() async {
    final clean = _cleanPending;
    if (clean.isEmpty || _bulkRunning) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.grey[900],
        title: Text('Aprovar ${clean.length} viagem(ns)?',
            style: const TextStyle(color: Colors.white)),
        content: const Text(
          'Serão aprovadas só as viagens sem alerta e com foto da placa e dos hodômetros. '
          'Elas entram nos indicadores da empresa e as moedas de veículos elétricos são creditadas.\n\n'
          'As viagens com alerta ficam de fora: abra e confira uma a uma.',
          style: TextStyle(color: Colors.white70, height: 1.35),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Voltar')),
          ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: ElevatedButton.styleFrom(backgroundColor: Colors.green),
              child: const Text('Aprovar todas')),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _bulkRunning = true);
    var approved = 0;
    var failed = 0;
    try {
      final ids = clean.map((t) => t['id'].toString()).toList();
      for (var i = 0; i < ids.length; i += 100) {
        final chunk = ids.sublist(i, i + 100 > ids.length ? ids.length : i + 100);
        final res = await FirebaseFunctions.instanceFor(region: 'southamerica-east1')
            .httpsCallable('reviewTripsBulk')
            .call<dynamic>({'tripIds': chunk});
        final m = FleetFmt.map(res.data);
        approved += (m['approved'] as num?)?.toInt() ?? 0;
        failed += (m['failed'] is List) ? (m['failed'] as List).length : 0;
      }
    } on FirebaseFunctionsException catch (e) {
      failed = clean.length - approved;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(e.message ?? 'Não foi possível aprovar agora.'),
          backgroundColor: Colors.redAccent,
        ));
      }
    } catch (_) {
      failed = clean.length - approved;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Sem conexão. Tente novamente.'),
          backgroundColor: Colors.redAccent,
        ));
      }
    }
    if (!mounted) return;
    setState(() => _bulkRunning = false);
    if (approved > 0) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            '$approved viagem(ns) aprovada(s) e já contabilizada(s) nos indicadores.'
            '${failed > 0 ? ' $failed não foi possível aprovar.' : ''}'),
        backgroundColor: Colors.green,
      ));
    }
    _load();
  }

  Widget _filterChip(String label, bool selected, VoidCallback onTap,
      {Color accent = Colors.cyanAccent}) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => onTap(),
        selectedColor: accent.withAlpha(60),
        backgroundColor: Colors.white.withAlpha(12),
        labelStyle:
            TextStyle(color: selected ? accent : Colors.white70, fontSize: 12.5),
        side: BorderSide(color: selected ? accent : Colors.white24),
      ),
    );
  }

  Widget _statusChip(Map<String, dynamic> t) {
    final status = t['approvalStatus']?.toString() ?? 'approved';
    late final String text;
    late final Color color;
    switch (status) {
      case 'pending':
        text = 'Aguardando';
        color = Colors.amber;
        break;
      case 'rejected':
        text = 'Recusada';
        color = Colors.redAccent;
        break;
      default:
        text = 'Aprovada';
        color = Colors.greenAccent;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withAlpha(34),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withAlpha(140)),
      ),
      child: Text(text,
          style: TextStyle(
              color: color, fontSize: 11, fontWeight: FontWeight.w600)),
    );
  }

  Widget _tripTile(Map<String, dynamic> t) {
    final pending = t['approvalStatus'] == 'pending';
    // Alerta/falta de foto só pede ação enquanto a viagem espera aprovação.
    final attention =
        pending && (t['needsAttention'] == true || t['flagged'] == true);
    final reviewedWithAlert = !pending && t['flagged'] == true;
    final co2 = FleetFmt.num0(t['co2Kg']);
    final saved = FleetFmt.num0(t['co2SavedKg']);
    final origin = (t['origin']?.toString() ?? '').trim();
    final dest = (t['destination']?.toString() ?? '').trim();
    return Card(
      color: Colors.white.withAlpha(12),
      margin: const EdgeInsets.symmetric(vertical: 5),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
            color: pending
                ? Colors.amber.withAlpha(attention ? 190 : 90)
                : Colors.white.withAlpha(20)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _openDetail(t),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.white.withAlpha(20),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(t['plate']?.toString() ?? '-',
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.8,
                            fontSize: 13)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(t['driverName']?.toString() ?? 'Motorista',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 14)),
                  ),
                  _statusChip(t),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  DriverTypeChip(
                      type: t['driverType']?.toString(),
                      company: t['thirdPartyCompany']?.toString()),
                  if (attention) ...[
                    const SizedBox(width: 8),
                    const Icon(Icons.warning_amber_rounded,
                        color: Colors.amber, size: 18),
                    const SizedBox(width: 2),
                    Expanded(
                      child: Text(
                        t['flagged'] == true
                            ? 'Com alerta'
                            : 'Falta foto de evidência',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.amber, fontSize: 12),
                      ),
                    ),
                  ] else if (reviewedWithAlert) ...[
                    const SizedBox(width: 8),
                    const Icon(Icons.verified_outlined,
                        color: Colors.white38, size: 16),
                    const SizedBox(width: 4),
                    const Expanded(
                      child: Text('Alerta conferido pelo gestor',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: Colors.white54, fontSize: 12)),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Icon(Icons.route, size: 16, color: Colors.white38),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${origin.isEmpty ? '—' : origin}  →  ${dest.isEmpty ? '—' : dest}',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  const Icon(Icons.schedule, size: 16, color: Colors.white38),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${FleetFmt.dmhm(t['startMs'])}  →  ${FleetFmt.hm(t['endMs'])}'
                      '  (${FleetFmt.duration(t['durationMinutes'] as num?)})',
                      style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Text(FleetFmt.km(FleetFmt.num0(t['distanceKm'])),
                      style: const TextStyle(
                          color: Colors.cyanAccent,
                          fontSize: 13,
                          fontWeight: FontWeight.w600)),
                  const SizedBox(width: 14),
                  if (co2 > 0)
                    Text(FleetFmt.co2(co2),
                        style: const TextStyle(
                            color: Colors.orangeAccent,
                            fontSize: 13,
                            fontWeight: FontWeight.w600)),
                  if (saved > 0)
                    Text('evitou ${FleetFmt.co2(saved)}',
                        style: const TextStyle(
                            color: Colors.greenAccent,
                            fontSize: 13,
                            fontWeight: FontWeight.w600)),
                  const Spacer(),
                  Text(pending ? 'conferir' : 'detalhes',
                      style: TextStyle(
                          color: pending ? Colors.amber : Colors.white38,
                          fontSize: 12)),
                  Icon(Icons.chevron_right,
                      color: pending ? Colors.amber : Colors.white38),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String get _emptyText {
    switch (_status) {
      case 'pending':
        return 'Nenhuma viagem aguardando aprovação. Tudo em dia!';
      case 'rejected':
        return 'Nenhuma viagem recusada neste período.';
      case 'approved':
        return 'Nenhuma viagem aprovada neste período.';
      default:
        return 'Nenhuma viagem finalizada neste período.';
    }
  }

  String get _header {
    if (_status == 'pending') {
      return '$_total viagem(ns) aguardando aprovação';
    }
    return _truncated
        ? 'Mostrando ${_trips.length} das $_total viagens mais recentes'
        : '$_total viagem(ns) no período';
  }

  @override
  Widget build(BuildContext context) {
    final clean = _cleanPending;
    return Scaffold(
      backgroundColor: const Color(0xFF14131C),
      appBar: AppBar(
        title: Text(widget.title, style: GoogleFonts.orbitron(fontSize: 15)),
        backgroundColor: Colors.black.withAlpha(77),
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Atualizar',
            onPressed: _loading ? null : _load,
          ),
        ],
      ),
      bottomNavigationBar: (_status == 'pending' && clean.isNotEmpty)
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                child: ElevatedButton.icon(
                  onPressed: _bulkRunning ? null : _approveClean,
                  icon: _bulkRunning
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.done_all),
                  label: Text(
                      'Aprovar as ${clean.length} sem alerta'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
            )
          : null,
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
            child: Row(
              children: [
                _filterChip('Todas', _status == 'all', () {
                  setState(() => _status = 'all');
                  _load();
                }),
                _filterChip('Aguardando', _status == 'pending', () {
                  setState(() => _status = 'pending');
                  _load();
                }, accent: Colors.amber),
                _filterChip('Aprovadas', _status == 'approved', () {
                  setState(() => _status = 'approved');
                  _load();
                }, accent: Colors.greenAccent),
                _filterChip('Recusadas', _status == 'rejected', () {
                  setState(() => _status = 'rejected');
                  _load();
                }, accent: Colors.redAccent),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
            child: Row(
              children: [
                // "Aguardando" ignora o período: pendente antiga também aparece.
                if (_status != 'pending') ...[
                  for (final r in const ['day', 'week', 'month', 'all'])
                    _filterChip(FleetFmt.rangeLabel(r), _range == r, () {
                      setState(() => _range = r);
                      _load();
                    }),
                  const SizedBox(width: 6),
                ],
                _filterChip('Todos', _driverType == 'all', () {
                  setState(() => _driverType = 'all');
                  _load();
                }),
                _filterChip('Próprios', _driverType == 'own', () {
                  setState(() => _driverType = 'own');
                  _load();
                }),
                _filterChip('Terceiros', _driverType == 'third_party', () {
                  setState(() => _driverType = 'third_party');
                  _load();
                }),
                _filterChip('Só com alerta', _onlyFlagged, () {
                  setState(() => _onlyFlagged = !_onlyFlagged);
                  _load();
                }),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(
                    child: CircularProgressIndicator(color: Colors.cyanAccent))
                : _error != null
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
                                  onPressed: _load,
                                  child: const Text('Tentar de novo')),
                            ],
                          ),
                        ),
                      )
                    : _trips.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                _emptyText,
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.white54),
                              ),
                            ),
                          )
                        : RefreshIndicator(
                            onRefresh: _load,
                            child: ListView.builder(
                              padding: const EdgeInsets.fromLTRB(12, 4, 12, 28),
                              itemCount: _trips.length + 1,
                              itemBuilder: (context, i) {
                                if (i == 0) {
                                  return Padding(
                                    padding: const EdgeInsets.fromLTRB(4, 4, 4, 6),
                                    child: Text(
                                      _header,
                                      style: const TextStyle(
                                          color: Colors.white54, fontSize: 12.5),
                                    ),
                                  );
                                }
                                return _tripTile(_trips[i - 1]);
                              },
                            ),
                          ),
          ),
        ],
      ),
    );
  }
}
