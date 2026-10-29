// lib/screens/esg/esg_cockpit_screen.dart
//
// Cockpit ESG da empresa: emissões DECLARADAS pela própria empresa (por
// escopo e categoria), compensação registrada na plataforma, próximos passos,
// ranking opcional e notícias. A B2Y Carbon não audita nem certifica os
// valores declarados; isso aparece na tela.

import 'dart:async';

import 'package:carbon/screens/esg/engagement_service.dart';
import 'package:carbon/screens/fleet/fleet_format.dart';
import 'package:carbon/services/company_totals_service.dart';
import 'package:carbon/screens/esg/esg_widgets.dart';
import 'package:carbon/screens/inventory/inventory_audit_screen.dart';
import 'package:carbon/screens/inventory/inventory_models.dart';
import 'package:carbon/screens/offsets/certified_offsets_screen.dart';
import 'package:carbon/widgets/ad_banner_placeholder.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

class EsgCockpitScreen extends StatefulWidget {
  final void Function(String segmentKey)? onOpenSegment;
  const EsgCockpitScreen({super.key, this.onOpenSegment});

  @override
  State<EsgCockpitScreen> createState() => _EsgCockpitScreenState();
}

const List<String> _monthAbbr = [
  'jan', 'fev', 'mar', 'abr', 'mai', 'jun', 'jul', 'ago', 'set', 'out', 'nov', 'dez'
];

class _EsgCockpitScreenState extends State<EsgCockpitScreen> {
  final String? _uid = FirebaseAuth.instance.currentUser?.uid;

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _declSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _offSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _offCompanySub;
  // Compensações da própria conta + as feitas pelos motoristas em nome da
  // empresa (carbon_offsets.companyId). Juntas por id para não contar duas vezes.
  final Map<String, Map<String, dynamic>> _offsMine = {};
  final Map<String, Map<String, dynamic>> _offsByCompany = {};
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _orderSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _cycleSub;
  // Viagens aprovadas da frota (própria + motoristas) e compensações, ao vivo.
  Stream<CompanyTotals>? _fleetStream;

  List<EmissionDeclaration> _decls = const [];
  List<Map<String, dynamic>> _offsets = const [];
  List<Map<String, dynamic>> _orders = const [];
  Map<String, dynamic>? _cycle;
  bool _declLoaded = false;
  bool _hadError = false;

  EngagementFeed _feed = EngagementFeed.empty;
  bool _feedLoading = true;
  bool _feedFailed = false;
  bool? _optInLocal;

  String _name = '';
  int _year = DateTime.now().year;
  int _touchedScope = -1;

  @override
  void initState() {
    super.initState();
    final uid = _uid;
    if (uid == null) return;
    final db = FirebaseFirestore.instance;
    _declSub = db
        .collection('emission_declarations')
        .where('companyId', isEqualTo: uid)
        .snapshots()
        .listen((s) {
      if (!mounted) return;
      setState(() {
        _decls = s.docs.map(EmissionDeclaration.fromDoc).toList();
        _declLoaded = true;
      });
    }, onError: (_) {
      if (mounted) setState(() => _hadError = true);
    });
    _offSub = db
        .collection('carbon_offsets')
        .where('userId', isEqualTo: uid)
        .snapshots()
        .listen((s) {
      _offsMine
        ..clear()
        ..addEntries(s.docs.map((d) => MapEntry(d.id, d.data())));
      _mergeOffsets();
    }, onError: (_) {});
    _offCompanySub = db
        .collection('carbon_offsets')
        .where('companyId', isEqualTo: uid)
        .snapshots()
        .listen((s) {
      _offsByCompany
        ..clear()
        ..addEntries(s.docs.map((d) => MapEntry(d.id, d.data())));
      _mergeOffsets();
    }, onError: (_) {});
    _orderSub = db
        .collection('certified_offset_orders')
        .where('companyId', isEqualTo: uid)
        .snapshots()
        .listen((s) {
      if (mounted) setState(() => _orders = s.docs.map((d) => d.data()).toList());
    }, onError: (_) {});
    _listenCycle();
    _loadName();
    _loadFeed();
  }

  void _mergeOffsets() {
    if (!mounted) return;
    setState(() => _offsets = [
          ..._offsMine.values,
          ..._offsByCompany.entries
              .where((e) => !_offsMine.containsKey(e.key))
              .map((e) => e.value),
        ]);
  }

  @override
  void dispose() {
    _declSub?.cancel();
    _offSub?.cancel();
    _offCompanySub?.cancel();
    _orderSub?.cancel();
    _cycleSub?.cancel();
    super.dispose();
  }

  void _listenCycle() {
    _cycleSub?.cancel();
    final uid = _uid;
    if (uid == null) return;
    _cycleSub = FirebaseFirestore.instance
        .collection('inventory_cycles')
        .doc('${uid}_$_year')
        .snapshots()
        .listen((s) {
      if (mounted) setState(() => _cycle = s.data());
    }, onError: (_) {});
  }

  Future<void> _loadName() async {
    try {
      final s = await FirebaseFirestore.instance.collection('users').doc(_uid).get();
      final d = s.data();
      final n = (d?['tradeName'] ?? d?['fullName'] ?? '').toString();
      if (mounted) setState(() => _name = n);
    } catch (_) {}
  }

  Future<void> _loadFeed() async {
    if (mounted) {
      setState(() {
        _feedLoading = true;
        _feedFailed = false;
      });
    }
    try {
      final f = await EngagementService.fetch();
      if (mounted) setState(() => _feed = f);
    } catch (_) {
      if (mounted) setState(() => _feedFailed = true);
    } finally {
      if (mounted) setState(() => _feedLoading = false);
    }
  }

  // ---------------------------------------------------------------- cálculos

  List<EmissionDeclaration> get _yearDecls => _decls.where((d) => d.year == _year).toList();

  double _scopeTons(int scope) =>
      _yearDecls.where((d) => d.scope == scope).fold(0.0, (s, d) => s + d.tons);

  double get _declaredT => _scopeTons(1) + _scopeTons(2) + _scopeTons(3);

  List<int> get _years {
    final set = <int>{DateTime.now().year, ..._decls.map((d) => d.year)};
    final l = set.toList()..sort();
    return l;
  }

  DateTime? _ts(dynamic v) => v is Timestamp ? v.toDate() : null;

  double get _coinKgYear {
    double s = 0;
    for (final o in _offsets) {
      final t = _ts(o['createdAt']);
      if (t != null && t.year == _year) s += (o['offsetAmountKg'] as num?)?.toDouble() ?? 0;
    }
    return s;
  }

  double get _certKgYear {
    double s = 0;
    for (final o in _orders) {
      if (o['status'] != 'retired') continue;
      final r = o['retirement'];
      if (r is! Map) continue;
      final t = _ts(r['retiredAt']);
      if (t != null && t.year == _year) {
        s += ((r['quantity'] as num?)?.toDouble() ?? (o['tonnes'] as num?)?.toDouble() ?? 0) * 1000;
      }
    }
    return s;
  }

  double get _compensatedT => (_coinKgYear + _certKgYear) / 1000;

  Map<String, double> get _last6Months {
    final now = DateTime.now();
    final out = <String, double>{};
    for (int i = 5; i >= 0; i--) {
      final m = DateTime(now.year, now.month - i, 1);
      out['${m.year}-${m.month}'] = 0;
    }
    void add(DateTime? t, double kg) {
      if (t == null) return;
      final k = '${t.year}-${t.month}';
      if (out.containsKey(k)) out[k] = out[k]! + kg / 1000;
    }

    for (final o in _offsets) {
      add(_ts(o['createdAt']), (o['offsetAmountKg'] as num?)?.toDouble() ?? 0);
    }
    for (final o in _orders) {
      if (o['status'] != 'retired' || o['retirement'] is! Map) continue;
      final r = o['retirement'] as Map;
      add(_ts(r['retiredAt']),
          ((r['quantity'] as num?)?.toDouble() ?? (o['tonnes'] as num?)?.toDouble() ?? 0) * 1000);
    }
    return out;
  }

  bool get _optIn => _optInLocal ?? _feed.me?.optIn ?? false;

  // ----------------------------------------------------------------- ações

  Future<void> _openUrl(String url) async {
    if (!url.startsWith('https://')) return;
    final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Não foi possível abrir o link.')));
    }
  }

  void _openAudit() {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => InventoryAuditScreen(year: _year)));
  }

  void _openInventory() {
    final cb = widget.onOpenSegment;
    if (cb != null) {
      cb('inventory');
    }
  }

  void _openOffsets() {
    final remaining = (_declaredT - _compensatedT);
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => CertifiedOffsetsScreen(suggestedTonnes: remaining > 0 ? remaining : null)));
  }

  Future<void> _toggleOptIn(bool value) async {
    if (value) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: kEsgCard,
          title: const Text('Aparecer no ranking público',
              style: TextStyle(color: Colors.white)),
          content: const Text(
              'O nome fantasia da sua empresa e o total de CO2 evitado e compensado na plataforma passam a aparecer no ranking do app e do site appcarbon.com.br. Os valores do seu inventário não são divulgados. Você pode desligar quando quiser.',
              style: TextStyle(color: Colors.white70, height: 1.4)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Agora não')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Aceitar')),
          ],
        ),
      );
      if (ok != true) return;
    }
    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(_uid)
          .update({'publicRanking': value});
      if (!mounted) return;
      setState(() => _optInLocal = value);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(value
              ? 'Pronto. Sua empresa aparece no ranking em alguns minutos.'
              : 'Sua empresa deixou de aparecer no ranking.')));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Não foi possível salvar. Tente novamente.')));
    }
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    if (_uid == null) {
      return const Scaffold(body: Center(child: Text('Faça login para continuar.')));
    }
    final tickerItems = _feed.news
        .map((n) => EsgNewsItem(n.title, n.source, n.url, n.publishedAt))
        .toList();
    return Scaffold(
      backgroundColor: kEsgBg1,
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
              begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [kEsgBg1, kEsgBg2]),
        ),
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Expanded(
                child: RefreshIndicator(
                  color: kEsgGreen,
                  onRefresh: _loadFeed,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                    children: _sections(),
                  ),
                ),
              ),
              EsgTicker(items: tickerItems, onTap: (n) => _openUrl(n.url)),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _sections() {
    final widgets = <Widget>[
      _header(),
      const SizedBox(height: 14),
    ];
    if (_hadError && !_declLoaded) {
      widgets.add(const EsgCard(
          child: Text('Não foi possível carregar os dados. Puxe para atualizar.',
              style: TextStyle(color: Colors.white70))));
      return widgets;
    }
    if (!_declLoaded) {
      widgets.add(const Padding(
          padding: EdgeInsets.all(40),
          child: Center(child: CircularProgressIndicator(color: kEsgGreen))));
      return widgets;
    }

    final hasData = _yearDecls.isNotEmpty;
    int i = 0;
    widgets.add(EsgReveal(index: i++, child: _hero(hasData)));
    widgets.add(const SizedBox(height: 14));
    widgets.add(EsgReveal(index: i++, child: _fleetCard()));
    if (hasData) {
      widgets.add(EsgReveal(index: i++, child: _scopeCards()));
      widgets.add(const SizedBox(height: 14));
      widgets.add(EsgReveal(index: i++, child: _scopeDonut()));
      widgets.add(const SizedBox(height: 14));
      widgets.add(EsgReveal(index: i++, child: _topCategories()));
      widgets.add(const SizedBox(height: 14));
    }
    widgets.add(EsgReveal(index: i++, child: _trends()));
    widgets.add(const SizedBox(height: 14));
    widgets.add(EsgReveal(index: i++, child: _nextSteps()));
    widgets.add(const SizedBox(height: 14));
    widgets.add(const AdBannerPlaceholder(height: 150));
    widgets.add(const SizedBox(height: 18));
    widgets.add(EsgReveal(index: i++, child: _rankingCard()));
    widgets.add(const SizedBox(height: 14));
    widgets.add(EsgReveal(index: i++, child: _communityCard()));
    widgets.add(const SizedBox(height: 14));
    widgets.add(_newsList());
    widgets.add(const SizedBox(height: 14));
    widgets.add(const Text(
      'Os valores de emissão são declarados pela própria empresa e não são auditados nem certificados pela B2Y Carbon. Fatores de emissão em validação. O ranking mede CO2 evitado e compensado registrado na plataforma, não a qualidade ambiental da empresa. Notícias são manchetes de fontes externas.',
      style: TextStyle(color: Colors.white38, fontSize: 11, height: 1.4),
    ));
    return widgets;
  }

  // ----------------------------------------------------------------- seções

  Widget _header() {
    final years = _years;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_name.isEmpty ? 'Cockpit ESG' : _name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.rajdhani(
                        color: Colors.white, fontSize: 26, fontWeight: FontWeight.bold)),
                Text('Cockpit ESG · inventário $_year',
                    style: const TextStyle(color: kEsgGreen, fontSize: 12.5, letterSpacing: 0.4)),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Atualizar',
            onPressed: _loadFeed,
            icon: _feedLoading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: kEsgGreen))
                : const Icon(Icons.refresh, color: Colors.white70),
          ),
        ]),
        const SizedBox(height: 8),
        SizedBox(
          height: 36,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final y in years)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text('$y'),
                    selected: y == _year,
                    selectedColor: kEsgGreen,
                    backgroundColor: kEsgCard,
                    labelStyle: TextStyle(
                        color: y == _year ? Colors.black : Colors.white70,
                        fontWeight: FontWeight.w600),
                    onSelected: (_) {
                      setState(() {
                        _year = y;
                        _touchedScope = -1;
                      });
                      _listenCycle();
                    },
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _hero(bool hasData) {
    if (!hasData) {
      return EsgCard(
        borderColor: kEsgGreen.withAlpha(90),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Comece o inventário de $_year',
                style: GoogleFonts.rajdhani(
                    color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            const Text(
              'Declare emissões por escopo, anexe notas e faturas, e a plataforma valida, registra a trilha de auditoria e prepara o dossiê para o verificador.',
              style: TextStyle(color: Colors.white70, height: 1.4),
            ),
            const SizedBox(height: 12),
            ElevatedButton.icon(
              onPressed: _openInventory,
              style: ElevatedButton.styleFrom(backgroundColor: kEsgGreen, foregroundColor: Colors.black),
              icon: const Icon(Icons.playlist_add),
              label: const Text('Declarar emissões'),
            ),
          ],
        ),
      );
    }
    final progress = _declaredT > 0 ? _compensatedT / _declaredT : 0.0;
    final remaining = (_declaredT - _compensatedT).clamp(0.0, double.infinity);
    return EsgCard(
      borderColor: kEsgGreen.withAlpha(70),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            EsgRing(
              progress: progress,
              size: 132,
              center: Column(mainAxisSize: MainAxisSize.min, children: [
                EsgCounter(
                  value: progress * 100,
                  format: (v) => '${v.toStringAsFixed(0)}%',
                  style: GoogleFonts.orbitron(
                      color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold),
                ),
                const Text('compensado',
                    style: TextStyle(color: Colors.white54, fontSize: 11)),
              ]),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Emissões declaradas',
                    style: TextStyle(color: Colors.white54, fontSize: 12)),
                EsgCounter(
                  value: _declaredT,
                  format: esgTons,
                  style: GoogleFonts.rajdhani(
                      color: Colors.white, fontSize: 30, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                _miniStat('Compensado', esgTons(_compensatedT), kEsgGreen),
                _miniStat('Falta compensar', esgTons(remaining), kEsgAmber),
              ]),
            ),
          ]),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 6, children: [
            _pill(Icons.edit_note, 'Declarado pela empresa', Colors.white70),
            _pill(Icons.layers_outlined, '${_yearDecls.length} lançamentos', Colors.white70),
            if (_cycle?['status'] == 'submitted_for_verification')
              _pill(Icons.send_outlined, 'Enviado para verificação', kEsgCyan),
          ]),
        ],
      ),
    );
  }

  /// Frota em operação: o que as viagens APROVADAS (da conta e dos motoristas)
  /// já registraram. Fica separado do inventário declarado para não contar duas
  /// vezes o mesmo combustível; o veículo elétrico entra em CO₂ evitado.
  Widget _fleetCard() {
    final uid = _uid;
    if (uid == null) return const SizedBox.shrink();
    _fleetStream ??= CompanyTotalsService.watch(uid);
    return StreamBuilder<CompanyTotals>(
      stream: _fleetStream,
      builder: (context, snap) {
        final t = snap.data;
        if (t == null || !t.loaded) return const SizedBox.shrink();
        if (t.trips + t.pendingTrips + t.rejectedTrips == 0) {
          return const SizedBox.shrink();
        }
        final trees = t.co2SavedKg / 22;
        final treesText = FleetFmt.trees(trees);
        void openFleet() => widget.onOpenSegment?.call('fleet');
        return Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: EsgCard(
            borderColor: kEsgCyan.withAlpha(80),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  const Icon(Icons.local_shipping_outlined, color: kEsgCyan, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('FROTA EM OPERAÇÃO',
                        style: GoogleFonts.orbitron(
                            color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.bold)),
                  ),
                  _pill(Icons.fact_check_outlined, 'só viagens aprovadas', Colors.white70),
                ]),
                const SizedBox(height: 14),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: _fleetStat(t.km, (v) => FleetFmt.km(v), 'percorridos\n${FleetFmt.int0(t.trips)} viagens', kEsgCyan),
                  ),
                  Expanded(
                    child: _fleetStat(t.co2Kg, (v) => FleetFmt.co2(v), 'CO₂ emitido\n${FleetFmt.co2(t.toOffsetKg)} a compensar', kEsgScope1),
                  ),
                  Expanded(
                    child: _fleetStat(t.co2SavedKg, (v) => FleetFmt.co2(v), 'CO₂ evitado\n$treesText árvores equiv.', kEsgGreen),
                  ),
                ]),
                if (t.pendingTrips > 0) ...[
                  const SizedBox(height: 12),
                  InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: openFleet,
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: kEsgAmber.withAlpha(24),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: kEsgAmber.withAlpha(90)),
                      ),
                      child: Text(
                        '${t.pendingTrips} viagem(ns) aguardando a aprovação do gestor. Elas entram aqui depois de aprovadas. Toque para revisar.',
                        style: const TextStyle(color: kEsgAmber, fontSize: 12.5, height: 1.35),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Row(children: [
                  const Expanded(
                    child: Text(
                      'Calculado pelo app a partir das viagens. Não está somado ao total declarado do inventário.',
                      style: TextStyle(color: Colors.white38, fontSize: 11, height: 1.35),
                    ),
                  ),
                  if (widget.onOpenSegment != null)
                    TextButton(onPressed: openFleet, child: const Text('Ver a frota')),
                ]),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _fleetStat(double value, String Function(double) fmt, String label, Color color) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: EsgCounter(
            value: value,
            format: fmt,
            style: GoogleFonts.rajdhani(color: color, fontSize: 24, fontWeight: FontWeight.bold),
          ),
        ),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(color: Colors.white60, fontSize: 11.5, height: 1.3)),
      ]),
    );
  }

  Widget _miniStat(String label, String value, Color color) {
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Row(children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text('$label  ', style: const TextStyle(color: Colors.white54, fontSize: 12)),
        Text(value,
            style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600)),
      ]),
    );
  }

  Widget _pill(IconData icon, String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
          color: Colors.white.withAlpha(12), borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 5),
        Text(text, style: TextStyle(color: color, fontSize: 11.5)),
      ]),
    );
  }

  Widget _scopeCards() {
    final items = [
      (1, 'Escopo 1', 'Operações próprias', kEsgScope1),
      (2, 'Escopo 2', 'Energia comprada', kEsgScope2),
      (3, 'Escopo 3', 'Cadeia de valor', kEsgScope3),
    ];
    return SizedBox(
      height: 112,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final it in items)
            Container(
              width: 150,
              margin: const EdgeInsets.only(right: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: kEsgCard,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: it.$4.withAlpha(110)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(it.$2,
                      style: GoogleFonts.rajdhani(
                          color: it.$4, fontSize: 15, fontWeight: FontWeight.bold)),
                  EsgCounter(
                    value: _scopeTons(it.$1),
                    format: esgTons,
                    style: GoogleFonts.rajdhani(
                        color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold),
                  ),
                  Text(
                      '${it.$3} · ${_yearDecls.where((d) => d.scope == it.$1).length} itens',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white54, fontSize: 11)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _scopeDonut() {
    final total = _declaredT;
    final scopes = [
      (1, 'Escopo 1', kEsgScope1),
      (2, 'Escopo 2', kEsgScope2),
      (3, 'Escopo 3', kEsgScope3),
    ];
    final sections = <PieChartSectionData>[];
    final present = <int>[];
    for (int i = 0; i < scopes.length; i++) {
      final v = _scopeTons(scopes[i].$1);
      if (v <= 0) continue;
      present.add(i);
      final touched = _touchedScope == i;
      sections.add(PieChartSectionData(
        value: v,
        color: scopes[i].$3,
        radius: touched ? 54 : 46,
        title: total > 0 ? '${(v / total * 100).toStringAsFixed(0)}%' : '',
        titleStyle: const TextStyle(
            color: Colors.black, fontWeight: FontWeight.bold, fontSize: 12),
      ));
    }
    return EsgCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const EsgSectionTitle('Emissões por escopo', subtitle: 'Toque nas fatias para destacar'),
          SizedBox(
            height: 190,
            child: Row(children: [
              Expanded(
                child: PieChart(PieChartData(
                  sectionsSpace: 3,
                  centerSpaceRadius: 42,
                  sections: sections,
                  pieTouchData: PieTouchData(touchCallback: (event, resp) {
                    final raw = resp?.touchedSection?.touchedSectionIndex ?? -1;
                    final idx = (raw >= 0 && raw < present.length) ? present[raw] : -1;
                    if (event.isInterestedForInteractions && idx != _touchedScope) {
                      setState(() => _touchedScope = idx);
                    }
                  }),
                )),
              ),
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final s in scopes)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(children: [
                        Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(color: s.$3, shape: BoxShape.circle)),
                        const SizedBox(width: 8),
                        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(s.$2,
                              style: const TextStyle(color: Colors.white70, fontSize: 12)),
                          Text(esgTons(_scopeTons(s.$1)),
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600)),
                        ]),
                      ]),
                    ),
                ],
              ),
              const SizedBox(width: 6),
            ]),
          ),
        ],
      ),
    );
  }

  Widget _topCategories() {
    final byCat = <String, double>{};
    final scopeOf = <String, int>{};
    for (final d in _yearDecls) {
      byCat[d.category] = (byCat[d.category] ?? 0) + d.tons;
      scopeOf[d.category] = d.scope;
    }
    final entries = byCat.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final top = entries.take(5).toList();
    final maxV = top.isEmpty ? 1.0 : top.first.value;
    final colors = {1: kEsgScope1, 2: kEsgScope2, 3: kEsgScope3};
    return EsgCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const EsgSectionTitle('Onde estão as maiores emissões',
              subtitle: 'Top categorias do inventário'),
          for (final e in top)
            EsgBarRow(
              label: InventoryCatalog.labelOf(e.key),
              valueLabel: esgTons(e.value),
              fraction: maxV > 0 ? e.value / maxV : 0,
              color: colors[scopeOf[e.key]] ?? kEsgGreen,
            ),
        ],
      ),
    );
  }

  Widget _trends() {
    final yearTotals = <int, double>{};
    for (final d in _decls) {
      yearTotals[d.year] = (yearTotals[d.year] ?? 0) + d.tons;
    }
    final ys = yearTotals.keys.toList()..sort();
    final months = _last6Months;
    final monthKeys = months.keys.toList();
    final spots = <FlSpot>[
      for (int i = 0; i < monthKeys.length; i++) FlSpot(i.toDouble(), months[monthKeys[i]]!),
    ];
    final maxMonth = spots.fold<double>(0, (m, s) => s.y > m ? s.y : m);
    final maxYear = yearTotals.values.fold<double>(0, (m, v) => v > m ? v : m);
    const hidden = AxisTitles(sideTitles: SideTitles(showTitles: false));
    return EsgCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const EsgSectionTitle('Tendências'),
          const Text('Emissões declaradas por ano (tCO2e)',
              style: TextStyle(color: Colors.white70, fontSize: 12.5)),
          const SizedBox(height: 8),
          SizedBox(
            height: 150,
            child: ys.isEmpty
                ? const Center(
                    child: Text('Sem dados ainda.', style: TextStyle(color: Colors.white38)))
                : BarChart(BarChartData(
                    alignment: BarChartAlignment.spaceAround,
                    maxY: maxYear <= 0 ? 1 : maxYear * 1.2,
                    gridData: const FlGridData(show: false),
                    borderData: FlBorderData(show: false),
                    titlesData: FlTitlesData(
                      leftTitles: hidden,
                      topTitles: hidden,
                      rightTitles: hidden,
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 24,
                          getTitlesWidget: (v, meta) => Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(v.toInt().toString(),
                                style: const TextStyle(color: Colors.white54, fontSize: 11)),
                          ),
                        ),
                      ),
                    ),
                    barTouchData: BarTouchData(
                      touchTooltipData: BarTouchTooltipData(
                        getTooltipItem: (group, gi, rod, ri) => BarTooltipItem(
                            esgTons(rod.toY),
                            const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                      ),
                    ),
                    barGroups: [
                      for (final y in ys)
                        BarChartGroupData(x: y, barRods: [
                          BarChartRodData(
                            toY: yearTotals[y]!,
                            width: 26,
                            color: y == _year ? kEsgGreen : kEsgGreen.withAlpha(90),
                            borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                          ),
                        ]),
                    ],
                  )),
          ),
          const SizedBox(height: 18),
          const Text('Compensação nos últimos 6 meses (tCO2e)',
              style: TextStyle(color: Colors.white70, fontSize: 12.5)),
          const SizedBox(height: 8),
          SizedBox(
            height: 150,
            child: LineChart(LineChartData(
              minY: 0,
              maxY: maxMonth <= 0 ? 1 : maxMonth * 1.25,
              gridData: FlGridData(
                show: true,
                drawVerticalLine: false,
                getDrawingHorizontalLine: (v) => const FlLine(color: Colors.white10, strokeWidth: 1),
              ),
              borderData: FlBorderData(show: false),
              titlesData: FlTitlesData(
                leftTitles: hidden,
                topTitles: hidden,
                rightTitles: hidden,
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 24,
                    interval: 1,
                    getTitlesWidget: (v, meta) {
                      final i = v.toInt();
                      if (i < 0 || i >= monthKeys.length) return const SizedBox.shrink();
                      final parts = monthKeys[i].split('-');
                      final dt = DateTime(int.parse(parts[0]), int.parse(parts[1]), 1);
                      return Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(_monthAbbr[dt.month - 1],
                            style: const TextStyle(color: Colors.white54, fontSize: 11)),
                      );
                    },
                  ),
                ),
              ),
              lineBarsData: [
                LineChartBarData(
                  spots: spots,
                  isCurved: true,
                  color: kEsgCyan,
                  barWidth: 3,
                  dotData: const FlDotData(show: true),
                  belowBarData: BarAreaData(show: true, color: kEsgCyan.withAlpha(35)),
                ),
              ],
            )),
          ),
        ],
      ),
    );
  }

  Widget _nextSteps() {
    final scopesDone = [1, 2, 3].where((s) => _yearDecls.any((d) => d.scope == s)).length;
    final lv = _cycle?['lastValidation'];
    final validated = lv is Map && (lv['errors'] as num?) == 0;
    final submitted = _cycle?['status'] == 'submitted_for_verification';
    final progress = _declaredT > 0 ? _compensatedT / _declaredT : 0.0;
    final pendingOrders =
        _orders.where((o) => ['requested', 'quoted', 'accepted', 'paid'].contains(o['status'])).length;

    final steps = <Widget>[
      _step(
        done: scopesDone == 3,
        title: 'Declarar os 3 escopos',
        detail: '$scopesDone de 3 escopos com lançamentos',
        action: scopesDone == 3 ? null : 'Declarar',
        onTap: _openInventory,
      ),
      _step(
        done: validated,
        title: 'Validar o inventário e anexar evidências',
        detail: validated ? 'Pré-validação sem erros' : 'Rode a validação e anexe notas e faturas',
        action: validated ? null : 'Validar',
        onTap: _openAudit,
      ),
      _step(
        done: submitted,
        title: 'Enviar para verificação',
        detail: submitted
            ? 'Dossiê enviado, aguardando verificador'
            : 'Gera o dossiê com hash e trilha de auditoria',
        action: submitted ? null : 'Abrir auditoria',
        onTap: _openAudit,
      ),
      _step(
        done: progress >= 1,
        title: 'Compensar as emissões',
        detail: pendingOrders > 0
            ? '$pendingOrders pedido(s) de crédito certificado em andamento'
            : 'B2Y Coin ou crédito certificado aposentado em registro externo',
        action: progress >= 1 ? null : 'Compensar',
        onTap: _openOffsets,
      ),
      _step(
        done: _optIn,
        title: 'Aparecer no ranking público',
        detail: _optIn ? 'Sua empresa aparece no ranking' : 'Opcional: ganhe visibilidade',
        action: _optIn ? null : 'Ativar',
        onTap: () => _toggleOptIn(true),
      ),
    ];
    final doneCount = [scopesDone == 3, validated, submitted, progress >= 1, _optIn]
        .where((b) => b)
        .length;
    return EsgCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          EsgSectionTitle('Próximos passos',
              subtitle: '$doneCount de 5 concluídos',
              trailing: SizedBox(
                width: 80,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: doneCount / 5),
                  duration: const Duration(milliseconds: 900),
                  builder: (context, v, _) => ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: v,
                      minHeight: 8,
                      backgroundColor: Colors.white10,
                      valueColor: const AlwaysStoppedAnimation<Color>(kEsgGreen),
                    ),
                  ),
                ),
              )),
          ...steps,
        ],
      ),
    );
  }

  Widget _step({
    required bool done,
    required String title,
    required String detail,
    required String? action,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 400),
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            color: done ? kEsgGreen : Colors.transparent,
            shape: BoxShape.circle,
            border: Border.all(color: done ? kEsgGreen : Colors.white24, width: 2),
          ),
          child: done ? const Icon(Icons.check, size: 16, color: Colors.black) : null,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title,
                style: TextStyle(
                    color: done ? Colors.white54 : Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 13.5,
                    decoration: done ? TextDecoration.lineThrough : null)),
            Text(detail, style: const TextStyle(color: Colors.white54, fontSize: 11.5)),
          ]),
        ),
        if (action != null)
          TextButton(
            onPressed: onTap,
            child: Text(action, style: const TextStyle(color: kEsgGreen)),
          ),
      ]),
    );
  }

  Widget _rankingCard() {
    final me = _feed.me;
    return EsgCard(
      borderColor: kEsgAmber.withAlpha(80),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const EsgSectionTitle('Ranking de empresas',
              subtitle: 'CO2 evitado e compensado registrado na plataforma'),
          if (_feedLoading && _feed.ranking.isEmpty)
            const Padding(
                padding: EdgeInsets.all(18),
                child: Center(child: CircularProgressIndicator(color: kEsgAmber)))
          else if (_feedFailed)
            Row(children: [
              const Expanded(
                  child: Text('Não foi possível carregar o ranking agora.',
                      style: TextStyle(color: Colors.white54))),
              TextButton(onPressed: _loadFeed, child: const Text('Tentar de novo')),
            ])
          else ...[
            if (me != null)
              Container(
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                    color: kEsgAmber.withAlpha(24), borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  EsgCounter(
                    value: me.rank.toDouble(),
                    format: (v) => '#${v.round()}',
                    style: GoogleFonts.orbitron(
                        color: kEsgAmber, fontSize: 24, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Sua posição entre ${me.of} empresas ativas',
                          style: const TextStyle(color: Colors.white, fontSize: 13)),
                      Text('${esgTons(me.totalKg / 1000)} evitadas e compensadas',
                          style: const TextStyle(color: Colors.white60, fontSize: 12)),
                    ]),
                  ),
                ]),
              )
            else
              const Padding(
                padding: EdgeInsets.only(bottom: 10),
                child: Text(
                    'Compense emissões ou aposente crédito certificado para entrar no ranking.',
                    style: TextStyle(color: Colors.white60, fontSize: 12.5)),
              ),
            if (_feed.ranking.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text(
                    'Nenhuma empresa ativou o ranking público ainda. Seja a primeira.',
                    style: TextStyle(color: Colors.white54, fontSize: 12.5)),
              )
            else
              for (final r in _feed.ranking.take(5)) _rankRow(r),
          ],
          const Divider(color: Colors.white12, height: 22),
          Row(children: [
            const Expanded(
              child: Text('Mostrar minha empresa no ranking público',
                  style: TextStyle(color: Colors.white70, fontSize: 12.5)),
            ),
            Switch(value: _optIn, activeTrackColor: kEsgGreen, onChanged: _toggleOptIn),
          ]),
        ],
      ),
    );
  }

  Widget _rankRow(RankingRow r) {
    final medal = r.rank == 1
        ? const Color(0xFFFFD700)
        : r.rank == 2
            ? const Color(0xFFC0C0C0)
            : r.rank == 3
                ? const Color(0xFFCD7F32)
                : Colors.white38;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: r.isMe ? kEsgGreen.withAlpha(24) : Colors.white.withAlpha(8),
        borderRadius: BorderRadius.circular(14),
        border: r.isMe ? Border.all(color: kEsgGreen.withAlpha(120)) : null,
      ),
      child: Row(children: [
        SizedBox(
          width: 34,
          child: Text('#${r.rank}',
              style: GoogleFonts.orbitron(
                  color: medal, fontWeight: FontWeight.bold, fontSize: 14)),
        ),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(r.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13.5)),
            if (r.city.isNotEmpty)
              Text('${r.city}${r.state.isNotEmpty ? '/${r.state}' : ''}',
                  style: const TextStyle(color: Colors.white38, fontSize: 11)),
          ]),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(esgTons(r.totalKg / 1000),
              style: const TextStyle(
                  color: kEsgGreen, fontWeight: FontWeight.bold, fontSize: 13)),
          if (r.certifiedKg > 0)
            const Text('com crédito certificado',
                style: TextStyle(color: Colors.white38, fontSize: 10)),
        ]),
      ]),
    );
  }

  Widget _communityCard() {
    return EsgCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const EsgSectionTitle('Impacto da comunidade B2Y',
              subtitle: 'Soma de todas as empresas na plataforma'),
          Row(children: [
            Expanded(
              child: _bigStat(_feed.totalKg / 1000, (v) => esgTons(v), 'CO2 evitado e compensado'),
            ),
            Expanded(
              child: _bigStat(_feed.treesEquivalent.toDouble(), (v) => esgNum0.format(v),
                  'árvores equivalentes'),
            ),
            Expanded(
              child: _bigStat(_feed.companiesActive.toDouble(), (v) => esgNum0.format(v),
                  'empresas ativas'),
            ),
          ]),
        ],
      ),
    );
  }

  Widget _bigStat(double value, String Function(double) fmt, String label) {
    return Column(children: [
      EsgCounter(
        value: value,
        format: fmt,
        style: GoogleFonts.rajdhani(
            color: kEsgGreen, fontSize: 22, fontWeight: FontWeight.bold),
      ),
      Text(label,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white54, fontSize: 11)),
    ]);
  }

  Widget _newsList() {
    if (_feed.news.isEmpty) return const SizedBox.shrink();
    return EsgCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const EsgSectionTitle('Mercado de carbono', subtitle: 'Manchetes de fontes externas'),
          for (final n in _feed.news.take(5))
            InkWell(
              onTap: () => _openUrl(n.url),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(children: [
                  const Icon(Icons.article_outlined, color: kEsgCyan, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(n.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontSize: 13)),
                      Text(
                          [
                            if (n.source.isNotEmpty) n.source,
                            if (n.publishedAt != null)
                              DateFormat('dd/MM').format(n.publishedAt!.toLocal()),
                          ].join(' · '),
                          style: const TextStyle(color: Colors.white38, fontSize: 11)),
                    ]),
                  ),
                  const Icon(Icons.open_in_new, color: Colors.white24, size: 16),
                ]),
              ),
            ),
        ],
      ),
    );
  }
}
