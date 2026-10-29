// lib/screens/company/incentives/incentives_hub_screen.dart
//
// Hub "Gestão de carbono e incentivos" para empresas.
//
// Ideia central: quase nenhuma empresa sabe quanto emite. Medir é o primeiro
// passo — sem o número não dá para reduzir, compensar, comprovar nem avaliar
// qualquer incentivo. A jornada tem 5 passos, alimentados pelos dados reais:
//   1 Medir  2 Entender  3 Reduzir e compensar  4 Comprovar  5 Caminhos de incentivo
// Os incentivos dependem de projeto e elegibilidade: nada aqui promete benefício.

import 'package:carbon/screens/company/incentives/incentive_dossier_pdf.dart';
import 'package:carbon/screens/company/incentives/incentive_support_sheet.dart';
import 'package:carbon/screens/company/incentives/incentives_common.dart';
import 'package:carbon/screens/company/incentives/incentives_diagnosis_screen.dart';
import 'package:carbon/screens/fleet/fleet_offset_sheet.dart';
import 'package:carbon/screens/offsets/certified_offsets_screen.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class IncentivesHubScreen extends StatefulWidget {
  const IncentivesHubScreen({super.key});

  @override
  State<IncentivesHubScreen> createState() => _IncentivesHubScreenState();
}

enum _StepState { pending, doing, done }

class _IncentivesHubScreenState extends State<IncentivesHubScreen> {
  Map<String, dynamic>? _hub;
  bool _loading = true;
  String? _error;
  bool _busyPdf = false;
  int _months = 12;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = _hub == null;
        _error = null;
      });
    }
    try {
      final data = await incCall('getIncentiveHub');
      if (!mounted) return;
      setState(() {
        _hub = data;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (_hub == null) _error = incError(e);
      });
      if (_hub != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(incError(e))));
      }
    }
  }

  // ------------------------------------------------------------------ dados

  Map<String, dynamic> get _footprint => incMap(_hub?['footprint']);
  Map<String, dynamic> get _totals => incMap(_footprint['totals']);
  Map<String, dynamic> get _readiness => incMap(_hub?['readiness']);
  List<Map<String, dynamic>> get _incentives => incList(_hub?['incentives']);
  List<Map<String, dynamic>>? get _assessment {
    final a = _hub?['assessment'];
    return a == null ? null : incList(a);
  }

  double _d(dynamic v) => (v as num?)?.toDouble() ?? 0;

  bool _check(String id) => incList(_readiness['checks'])
      .any((c) => c['id'] == id && c['ok'] == true);

  _StepState get _s1 => (_check('frota') && _check('motoristas') && _check('viagens'))
      ? _StepState.done
      : ((_check('frota') || _check('motoristas')) ? _StepState.doing : _StepState.pending);

  _StepState get _s2 =>
      _d(_totals['trips']) > 0 ? _StepState.done : _StepState.pending;

  _StepState get _s3 {
    if (_d(_totals['trips']) == 0) return _StepState.pending;
    return _d(_totals['netKg']) <= 0 && _d(_totals['co2EmittedKg']) > 0
        ? _StepState.done
        : _StepState.doing;
  }

  _StepState get _s4 {
    final ok = (_readiness['okCount'] as num?)?.toInt() ?? 0;
    final total = (_readiness['total'] as num?)?.toInt() ?? 1;
    if (ok >= total) return _StepState.done;
    return _d(_totals['trips']) > 0 ? _StepState.doing : _StepState.pending;
  }

  _StepState get _s5 =>
      _assessment != null ? _StepState.done : _StepState.pending;

  // ---------------------------------------------------------------- ações

  Future<void> _compensate() async {
    final ok = await showFleetOffsetSheet(
      context,
      pendingKg: _d(_totals['netKg']) > 0 ? _d(_totals['netKg']) : 0,
      periodLabel: 'últimos 12 meses',
    );
    if (!mounted) return;
    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Compensação registrada.')));
      _load(silent: true);
    }
  }

  void _quoteCertified() {
    final t = _d(_totals['netKg']) / 1000;
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => CertifiedOffsetsScreen(suggestedTonnes: t > 0 ? t : null)));
  }

  Future<void> _dossier() async {
    setState(() => _busyPdf = true);
    try {
      final d = await incCall('getIncentiveDossier', {'months': _months});
      await shareIncentiveDossier(d);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Não foi possível gerar o dossiê. ${incError(e)}'),
            backgroundColor: Colors.redAccent));
      }
    } finally {
      if (mounted) setState(() => _busyPdf = false);
    }
  }

  Future<void> _diagnose() async {
    final done = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => IncentivesDiagnosisScreen(
          initial: _hub?['profile'] == null ? null : incMap(_hub?['profile'])),
    ));
    if (done == true && mounted) {
      await _load(silent: true);
    }
  }

  Future<void> _support(List<String> preselected) async {
    final sent = await showIncentiveSupportSheet(context,
        incentives: _incentives, preselected: preselected);
    if (!mounted) return;
    if (sent) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Pedido enviado. A B2Y entra em contato pelo telefone informado.'),
        backgroundColor: Colors.green,
      ));
    }
  }

  List<String> _suggestedThemes() {
    final a = _assessment;
    if (a == null) return const [];
    return a
        .where((x) => x['status'] == 'avaliar' || x['status'] == 'depende')
        .map((x) => x['id'].toString())
        .toList();
  }

  // ------------------------------------------------------------ componentes

  Widget _stateChip(_StepState s) {
    switch (s) {
      case _StepState.done:
        return incChip('Concluído', kIncPrimary);
      case _StepState.doing:
        return incChip('Em andamento', Colors.amber);
      case _StepState.pending:
        return incChip('A fazer', Colors.white54);
    }
  }

  Widget _step(int n, String title, _StepState s, {required List<Widget> children}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: incCardDeco(
          border: s == _StepState.done ? kIncPrimary.withAlpha(90) : Colors.white12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 14,
                backgroundColor: s == _StepState.done ? kIncPrimary : Colors.white12,
                child: s == _StepState.done
                    ? const Icon(Icons.check, size: 16, color: Colors.black)
                    : Text('$n',
                        style: const TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(title,
                    style: GoogleFonts.rajdhani(
                        color: Colors.white, fontSize: 19, fontWeight: FontWeight.bold)),
              ),
              _stateChip(s),
            ],
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }

  Widget _p(String t, {Color color = Colors.white70, double size = 13.5}) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(t, style: TextStyle(color: color, fontSize: size, height: 1.4)),
      );

  Widget _btn(String label, IconData icon, VoidCallback? onTap, {bool primary = false}) {
    final child = primary
        ? FilledButton.icon(
            onPressed: onTap,
            icon: Icon(icon, size: 18),
            label: Text(label),
            style: FilledButton.styleFrom(
                backgroundColor: kIncPrimary,
                foregroundColor: Colors.black,
                minimumSize: const Size(0, 46)),
          )
        : OutlinedButton.icon(
            onPressed: onTap,
            icon: Icon(icon, size: 18),
            label: Text(label),
            style: OutlinedButton.styleFrom(
                foregroundColor: kIncPrimary,
                side: BorderSide(color: kIncPrimary.withAlpha(120)),
                minimumSize: const Size(0, 46)),
          );
    return child;
  }

  // --------------------------------------------------------------- passos

  Widget _step1() {
    final f = incMap(_footprint['fleet']);
    return _step(1, 'Medir', _s1, children: [
      _p('Sem medir não há como saber quanto a empresa emite. Cadastre os veículos, vincule os motoristas e registre as viagens: cada uma entra com GPS, foto da placa e do hodômetro.'),
      _p('${incInt(f['vehicles'] as num?)} veículo(s) · ${incInt(f['drivers'] as num?)} motorista(s) · ${incInt(_totals['trips'] as num?)} viagem(ns) nos últimos 12 meses',
          color: Colors.white, size: 13),
      if (_s1 != _StepState.done)
        _p('Faltando algo? Use o Cockpit da Frota para cadastrar veículos e motoristas.',
            color: Colors.amber, size: 12.5),
    ]);
  }

  Widget _step2() {
    final trips = _d(_totals['trips']);
    final insights = incList(_hub?['insights']);
    final scopes = incMap(_footprint['scopes']);
    final top = incList(_footprint['byVehicle']);
    final total = _d(_totals['co2EmittedKg']);
    return _step(2, 'Entender quanto emite', _s2, children: [
      if (trips == 0)
        _p('Quando as primeiras viagens forem registradas, aqui aparece quanto a empresa emite, de onde vem e o que dá para fazer.')
      else ...[
        Text(incKg(_totals['co2EmittedKg'] as num?),
            style: GoogleFonts.orbitron(
                color: Colors.orangeAccent, fontSize: 26, fontWeight: FontWeight.bold)),
        _p('emitidos nos últimos 12 meses · ${incPerKm(_footprint['co2PerKm'] as num?)} kg CO₂ por km · ${incInt(_totals['km'] as num?)} km',
            size: 12.5),
        const SizedBox(height: 4),
        _p('Escopo 1 (veículos da empresa): ${incKg(scopes['scope1Kg'] as num?)}\nEscopo 3 (veículos de motoristas/terceiros): ${incKg(scopes['scope3Kg'] as num?)}\nClassificação indicativa; o enquadramento final depende do critério do inventário.',
            size: 12),
        if (top.isNotEmpty) ...[
          const SizedBox(height: 6),
          const Text('Maiores emissores',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          for (final v in top.take(3))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                            '${v['licensePlate'] ?? v['name'] ?? 'Veículo'}',
                            style: const TextStyle(color: Colors.white70, fontSize: 13)),
                      ),
                      Text(incKg(v['co2EmittedKg'] as num?),
                          style: const TextStyle(color: Colors.white54, fontSize: 12.5)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: total > 0 ? (_d(v['co2EmittedKg']) / total).clamp(0.0, 1.0) : 0,
                      minHeight: 6,
                      backgroundColor: Colors.white12,
                      color: Colors.orangeAccent,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ],
      for (final i in insights)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                  i['kind'] == 'ok'
                      ? Icons.check_circle_outline
                      : (i['kind'] == 'start' ? Icons.flag_outlined : Icons.lightbulb_outline),
                  size: 16,
                  color: i['kind'] == 'ok' ? kIncPrimary : Colors.amber),
              const SizedBox(width: 8),
              Expanded(
                child: Text('${i['text']}',
                    style: const TextStyle(color: Colors.white70, fontSize: 12.8, height: 1.4)),
              ),
            ],
          ),
        ),
    ]);
  }

  Widget _step3() {
    final net = _d(_totals['netKg']);
    final hasData = _d(_totals['trips']) > 0;
    return _step(3, 'Reduzir e compensar', _s3, children: [
      if (!hasData)
        _p('Depois de medir, você vê o que falta compensar e onde reduzir.')
      else ...[
        _p('Compensado: ${incKg(_totals['offsetKg'] as num?)}   ·   Falta: ${incKg(net > 0 ? net : 0)}',
            color: Colors.white, size: 13),
        _p('Reduzir vem primeiro (rota, carga, manutenção, eletrificação). O que sobra pode ser compensado: com B2Y Coin, que é crédito de uso interno da plataforma, ou com crédito certificado de terceiros, sob cotação e sem custo antes do seu aceite.',
            size: 12.5),
        Wrap(spacing: 8, runSpacing: 8, children: [
          _btn('Compensar com B2Y Coin', Icons.park_outlined, _compensate, primary: net > 0),
          _btn('Cotar crédito certificado', Icons.verified_outlined, _quoteCertified),
        ]),
      ],
    ]);
  }

  Widget _step4() {
    final checks = incList(_readiness['checks']);
    return _step(4, 'Comprovar', _s4, children: [
      _p('Dado com prova vale mais: foto da placa e do hodômetro, rota, horário e revisão das divergências. O dossiê reúne tudo em PDF para contador, cliente ou verificador.'),
      for (final c in checks)
        Padding(
          padding: const EdgeInsets.only(bottom: 5),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(c['ok'] == true ? Icons.check_circle : Icons.radio_button_unchecked,
                  size: 17, color: c['ok'] == true ? kIncPrimary : Colors.white38),
              const SizedBox(width: 8),
              Expanded(
                child: RichText(
                  text: TextSpan(
                    style: const TextStyle(color: Colors.white70, fontSize: 12.8, height: 1.35),
                    children: [
                      TextSpan(text: '${c['label']}'),
                      TextSpan(
                          text: '  ${c['detail']}',
                          style: const TextStyle(color: Colors.white38)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      const SizedBox(height: 8),
      Row(
        children: [
          const Text('Período:', style: TextStyle(color: Colors.white60, fontSize: 13)),
          const SizedBox(width: 8),
          SegmentedButton<int>(
            showSelectedIcon: false,
            style: SegmentedButton.styleFrom(visualDensity: VisualDensity.compact),
            segments: const [
              ButtonSegment(value: 3, label: Text('3 m')),
              ButtonSegment(value: 6, label: Text('6 m')),
              ButtonSegment(value: 12, label: Text('12 m')),
            ],
            selected: {_months},
            onSelectionChanged: (s) => setState(() => _months = s.first),
          ),
        ],
      ),
      const SizedBox(height: 10),
      _btn(_busyPdf ? 'Gerando…' : 'Gerar dossiê em PDF', Icons.picture_as_pdf_outlined,
          _busyPdf ? null : _dossier),
      _p('\nO dossiê organiza evidências. Não é relatório auditado nem conforme ao GHG Protocol por si só.',
          color: Colors.white38, size: 11.5),
    ]);
  }

  Widget _step5() {
    final assessment = _assessment;
    final byId = {for (final i in _incentives) i['id'].toString(): i};
    return _step(5, 'Caminhos de incentivo', _s5, children: [
      _p('Com a empresa medindo, comprovando e reduzindo, dá para avaliar com mais segurança quais caminhos valem a pena. Incentivos dependem de lei, projeto e elegibilidade próprios: o app orienta e organiza as evidências, mas não garante nenhum benefício.'),
      if (assessment == null) ...[
        _btn('Descobrir meus caminhos (2 min)', Icons.explore_outlined, _diagnose,
            primary: true),
      ] else ...[
        for (final a in assessment)
          if (byId[a['id']] != null) _incentiveTile(byId[a['id']]!, a),
        const SizedBox(height: 4),
        Wrap(spacing: 8, runSpacing: 8, children: [
          _btn('Pedir apoio da B2Y', Icons.support_agent_outlined,
              () => _support(_suggestedThemes()),
              primary: true),
          _btn('Refazer diagnóstico', Icons.refresh, _diagnose),
        ]),
      ],
    ]);
  }

  Widget _incentiveTile(Map<String, dynamic> inc, Map<String, dynamic> a) {
    final st = a['status'].toString();
    final color = incStatusColor(st);
    final reasons = (a['reasons'] as List?) ?? const [];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.white.withAlpha(8),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _showDetail(inc, a),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: color.withAlpha(90)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(incStatusIcon(st), color: color, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text('${inc['title']}',
                          style: const TextStyle(
                              color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14)),
                    ),
                    const Icon(Icons.chevron_right, color: Colors.white38),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 4, children: [
                  incChip('${a['statusLabel']}', color),
                  incChip('${inc['categoryLabel']}', Colors.white54),
                ]),
                if (reasons.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text('${reasons.first}',
                      style: const TextStyle(color: Colors.white60, fontSize: 12.3, height: 1.35)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _section(String title, List<dynamic> items, {Color? color}) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: TextStyle(
                  color: color ?? kIncPrimary, fontWeight: FontWeight.w700, fontSize: 13.5)),
          const SizedBox(height: 4),
          for (final t in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('•  ', style: TextStyle(color: Colors.white54)),
                  Expanded(
                    child: Text('$t',
                        style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.4)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  void _showDetail(Map<String, dynamic> inc, Map<String, dynamic> a) {
    final st = a['status'].toString();
    final links = incList(inc['links']);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: kIncCard,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.88,
        maxChildSize: 0.95,
        minChildSize: 0.5,
        builder: (_, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                    color: Colors.white24, borderRadius: BorderRadius.circular(4)),
              ),
            ),
            const SizedBox(height: 14),
            Text('${inc['title']}',
                style: GoogleFonts.rajdhani(
                    color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 4, children: [
              incChip('${a['statusLabel']}', incStatusColor(st)),
              incChip('${inc['categoryLabel']}', Colors.white54),
            ]),
            const SizedBox(height: 10),
            Text('${inc['summary']}',
                style: const TextStyle(color: Colors.white70, height: 1.45)),
            _section('Para o seu perfil', (a['reasons'] as List?) ?? const [],
                color: incStatusColor(st)),
            _section('O que falta para você', (a['missing'] as List?) ?? const [],
                color: Colors.amber),
            _section('O que é', [inc['benefit']]),
            _section('Base legal', [inc['legalBasis']]),
            _section('Requisitos', (inc['requirements'] as List?) ?? const []),
            _section('O que NÃO é', (inc['notThis'] as List?) ?? const [],
                color: Colors.orangeAccent),
            _section('Como a B2Y ajuda', (inc['howB2yHelps'] as List?) ?? const []),
            _section('Documentos que costumam ser pedidos', (inc['documents'] as List?) ?? const []),
            _section('Próximos passos', (inc['nextSteps'] as List?) ?? const []),
            if (links.isNotEmpty) ...[
              const SizedBox(height: 14),
              const Text('Fontes oficiais',
                  style: TextStyle(color: kIncPrimary, fontWeight: FontWeight.w700, fontSize: 13.5)),
              for (final l in links)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.open_in_new, size: 18, color: Colors.white54),
                  title: Text('${l['label']}',
                      style: const TextStyle(color: Colors.lightBlueAccent, fontSize: 13)),
                  onTap: () => incOpenUrl(context, '${l['url']}'),
                ),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () {
                Navigator.of(ctx).pop();
                _support([inc['id'].toString()]);
              },
              icon: const Icon(Icons.support_agent_outlined),
              label: const Text('Pedir apoio sobre este tema'),
              style: FilledButton.styleFrom(
                  backgroundColor: kIncPrimary,
                  foregroundColor: Colors.black,
                  minimumSize: const Size.fromHeight(48)),
            ),
            const SizedBox(height: 10),
            const Text(kIncLegalShort,
                style: TextStyle(color: Colors.white38, fontSize: 11.5, height: 1.4)),
          ],
        ),
      ),
    );
  }

  Widget _why() {
    final items = incList(_hub?['whyMeasure']);
    if (items.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: incCardDeco(),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 16),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          iconColor: kIncPrimary,
          collapsedIconColor: Colors.white54,
          title: Text('Por que medir agora',
              style: GoogleFonts.rajdhani(
                  color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
          subtitle: const Text('Exigências reais que pedem o inventário de emissões',
              style: TextStyle(color: Colors.white54, fontSize: 12)),
          children: [
            for (final w in items)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${w['title']}',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 3),
                    Text('${w['text']}',
                        style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.45)),
                    if (w['link'] is Map)
                      TextButton.icon(
                        onPressed: () => incOpenUrl(context, '${incMap(w['link'])['url']}'),
                        icon: const Icon(Icons.open_in_new, size: 15),
                        label: Text('${incMap(w['link'])['label']}'),
                        style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(0, 32),
                            foregroundColor: Colors.lightBlueAccent),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _values() {
    final items = incList(_hub?['valueItems']);
    if (items.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: incCardDeco(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Ganhos que não são incentivo público',
              style: GoogleFonts.rajdhani(
                  color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          for (final v in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${v['title']}',
                      style: const TextStyle(color: kIncPrimary, fontWeight: FontWeight.w600)),
                  Text('${v['text']}',
                      style: const TextStyle(color: Colors.white70, fontSize: 12.8, height: 1.4)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kIncBg,
      appBar: AppBar(
        title: Text('Carbono e incentivos',
            style: GoogleFonts.rajdhani(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.black.withAlpha(60),
        elevation: 0,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: kIncPrimary))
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
              : RefreshIndicator(
                  onRefresh: () => _load(silent: true),
                  color: kIncPrimary,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16),
                    children: [
                      Text('Medir é o primeiro passo',
                          style: GoogleFonts.rajdhani(
                              color: Colors.white, fontSize: 26, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      const Text(
                        'Quem sabe quanto emite consegue reduzir, compensar, comprovar e avaliar com segurança os caminhos de incentivo. Siga os 5 passos.',
                        style: TextStyle(color: Colors.white60, height: 1.45),
                      ),
                      const SizedBox(height: 16),
                      _step1(),
                      _step2(),
                      _step3(),
                      _step4(),
                      _step5(),
                      _why(),
                      _values(),
                      Text(
                        '${_hub?['legalNotice'] ?? kIncLegalShort}\nBase de conteúdo atualizada em ${_hub?['catalogVersion'] ?? ''}.',
                        style: const TextStyle(color: Colors.white38, fontSize: 11.5, height: 1.45),
                      ),
                      const SizedBox(height: 24),
                    ],
                  ),
                ),
    );
  }
}
