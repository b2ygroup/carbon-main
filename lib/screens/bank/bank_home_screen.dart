// lib/screens/bank/bank_home_screen.dart
//
// Jornada "Banco": o Extrato de Carbono como o cliente de um banco parceiro vê.
//
// O que é: uma vitrine para apresentar a banco. Chama a demonstração pública da API para bancos
// (sem chave, sempre com valores ILUSTRATIVOS). Se a API não responder, calcula aqui mesmo com os
// mesmos valores ilustrativos e avisa na tela.
// O que NÃO é: o extrato real de uma conta. As compras são exemplos que a pessoa edita; nada é lido
// de banco nenhum e nada é gravado.

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import 'bank_data.dart';
import 'bank_ecosystem.dart';
import 'bank_widgets.dart';

class BankHomeScreen extends StatefulWidget {
  /// Jornadas ativas do app (para os cartões "Todas as frentes" saberem quais abrir).
  final List<String> activeSegments;

  /// Abre outra jornada na casca do app. Nulo quando a tela roda sozinha.
  final ValueChanged<String>? onOpenSegment;

  const BankHomeScreen({
    super.key,
    this.activeSegments = const <String>[],
    this.onOpenSegment,
  });

  @override
  State<BankHomeScreen> createState() => _BankHomeScreenState();
}

class _BankHomeScreenState extends State<BankHomeScreen> {
  final NumberFormat _fmt2 = NumberFormat('#,##0.00', 'pt_BR');
  final NumberFormat _fmt1 = NumberFormat('#,##0.0', 'pt_BR');

  int _tab = 0;
  bool _hidden = false;
  int _seq = 0;
  int _reqId = 0;
  bool _loading = false;
  String? _error;
  BankStatement? _statement;
  BankBudget? _budget;
  BankCmp? _cmp;
  double? _limit = 800;
  double? _prev = 700;
  double _offsetKg = 0;
  int _burstKey = 0;
  bool _showAll = false;
  String? _filterCat;
  late final List<BankPurchase> _purchases;

  @override
  void initState() {
    super.initState();
    _purchases = <BankPurchase>[
      _newPurchase('Combustível', 5541, 'card_debit', 189.90, 0),
      _newPurchase('Supermercado', 5411, 'card_credit', 420.50, 1),
      _newPurchase('Passagem aérea', 4511, 'card_credit', 960.00, 2),
      _newPurchase('Restaurante', 5812, 'card_debit', 78.50, 2),
      _newPurchase('Transporte por app', 4121, 'pix_pj', 250.00, 4),
      _newPurchase('Loja de departamentos', 5311, 'pix_pf', 150.00, 5),
    ];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _calculate();
    });
  }

  BankPurchase _newPurchase(
      String label, int mcc, String channel, double amount, int daysAgo) {
    _seq += 1;
    final now = DateTime.now();
    final day = DateTime(now.year, now.month, now.day);
    return BankPurchase(
      id: 'p$_seq',
      label: label,
      mcc: mcc,
      channel: channel,
      amount: amount,
      date: day.subtract(Duration(days: daysAgo)),
    );
  }

  // ------------------------------------------------------------------ formatação

  String _kg(double v) => _fmt2.format(v);
  String _money(double v) => 'R\$ ${_fmt2.format(v)}';
  String _v(String s) => _hidden ? '••••' : s;

  TextStyle _t(double size,
      {FontWeight w = FontWeight.w600, Color c = Colors.white}) {
    return GoogleFonts.poppins(fontSize: size, fontWeight: w, color: c);
  }

  double? _parseNumber(String raw) {
    final cleaned = raw.trim().replaceAll('.', '').replaceAll(',', '.');
    if (cleaned.isEmpty) return null;
    final v = double.tryParse(cleaned);
    if (v == null || v <= 0) return null;
    return v;
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  // ------------------------------------------------------------------ cálculo

  List<Map<String, dynamic>> _txPayload() {
    return _purchases
        .map((p) => <String, dynamic>{
              'id': p.id,
              'amountCents': (p.amount * 100).round(),
              'channel': p.channel,
              'mcc': p.mcc,
            })
        .toList();
  }

  BankStatement _calcLocal(String source) {
    double total = 0;
    int excluded = 0;
    final Map<String, double> byCat = <String, double>{};
    for (final p in _purchases) {
      if (!p.inScope) {
        excluded += 1;
        continue;
      }
      total = bankRound6(total + p.kg);
      byCat[p.category] = bankRound6((byCat[p.category] ?? 0) + p.kg);
    }
    final cats = byCat.entries.map((e) => BankCat(e.key, e.value)).toList()
      ..sort((a, b) => b.kg.compareTo(a.kg));
    final tips = cats
        .where((c) => c.kg > 0)
        .take(3)
        .map((c) => BankTip(c.id, kBankTips[c.id] ?? kBankTips['outros']!))
        .toList();
    return BankStatement(
      totalKg: total,
      categories: cats,
      insights: tips,
      suggestedOffsetKg: total > 0 ? math.max(1, total.ceil()) : 0,
      pixPfExcluded: excluded,
      source: source,
    );
  }

  BankStatement _fromApi(Map<String, dynamic> st) {
    final catsRaw = (st['categories'] as List<dynamic>? ?? <dynamic>[]);
    final cats = <BankCat>[];
    for (final raw in catsRaw) {
      final c = raw as Map<String, dynamic>;
      cats.add(BankCat(c['categoryId'] as String, (c['kgCO2e'] as num).toDouble()));
    }
    final insRaw = (st['insights'] as List<dynamic>? ?? <dynamic>[]);
    final tips = <BankTip>[];
    for (final raw in insRaw) {
      final i = raw as Map<String, dynamic>;
      tips.add(BankTip(i['categoryId'] as String, i['tip'] as String));
    }
    final excluded = st['excluded'];
    int pix = 0;
    if (excluded is Map && excluded['pix_pf_fora_do_escopo'] is num) {
      pix = (excluded['pix_pf_fora_do_escopo'] as num).toInt();
    }
    return BankStatement(
      totalKg: (st['totalKgCO2e'] as num).toDouble(),
      categories: cats,
      insights: tips,
      suggestedOffsetKg: (st['suggestedOffsetKg'] as num).toInt(),
      pixPfExcluded: pix,
      source: 'Calculado pela API da B2Y (demonstração pública, valores ilustrativos).',
    );
  }

  // Meta e comparativo calculados aqui: a demonstração só recebe o total do mês anterior.
  void _applyExtras(BankStatement st) {
    final limit = _limit;
    if (limit == null || limit <= 0) {
      _budget = null;
    } else {
      final ratio = st.totalKg / limit;
      _budget = BankBudget(
        limit,
        st.totalKg,
        (ratio * 1000).round() / 10,
        ratio > 1 ? 'estourou' : (ratio >= 0.8 ? 'atencao' : 'dentro'),
      );
    }
    final prev = _prev;
    if (prev == null || prev <= 0) {
      _cmp = null;
    } else {
      final delta = bankRound6(st.totalKg - prev);
      _cmp = BankCmp(
        prev,
        delta,
        (delta / prev * 1000).round() / 10,
        delta > 0 ? 'subiu' : (delta < 0 ? 'caiu' : 'igual'),
      );
    }
  }

  Future<void> _calculate() async {
    final int id = ++_reqId;
    setState(() {
      _loading = true;
      _error = null;
    });
    BankStatement? result;
    String? error;
    if (_purchases.isEmpty) {
      result = _calcLocal('Adicione compras para ver o extrato.');
    } else {
      try {
        final response = await http
            .post(
              Uri.parse(kBankDemoUrl),
              headers: const {'Content-Type': 'application/json'},
              body: jsonEncode({'transactions': _txPayload()}),
            )
            .timeout(const Duration(seconds: 12));
        final decoded = jsonDecode(response.body);
        if (response.statusCode == 200 && decoded is Map<String, dynamic>) {
          final data = decoded['data'] as Map<String, dynamic>;
          result = _fromApi(data['statement'] as Map<String, dynamic>);
        } else if (decoded is Map<String, dynamic> && decoded['error'] is Map) {
          error = ((decoded['error'] as Map)['message'] ?? 'A API recusou a chamada.')
              .toString();
        } else {
          error = 'A API recusou a chamada.';
        }
      } catch (_) {
        // Rede fora do ar ou resposta inesperada: cai na simulação local e avisa.
        result = _calcLocal(
            'A API não respondeu agora; simulação feita no aparelho, com valores ilustrativos.');
      }
    }
    if (!mounted || id != _reqId) return;
    setState(() {
      _loading = false;
      _error = error;
      if (result != null) {
        _statement = result;
        _applyExtras(result);
      }
    });
    if (result != null) HapticFeedback.lightImpact();
  }

  // ------------------------------------------------------------------ ações

  Future<void> _open(String url) async {
    final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    if (!ok) _toast('Não foi possível abrir o link.');
  }

  Future<T?> _showSheet<T>(WidgetBuilder builder) {
    return showModalBottomSheet<T>(
      context: context,
      backgroundColor: kBankSurface,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: builder,
    );
  }

  Widget _sheet(BuildContext ctx, List<Widget> children) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 12, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 18),
            ...children,
          ],
        ),
      ),
    );
  }

  InputDecoration _inputDeco(String label, {String? prefix, String? error}) {
    return InputDecoration(
      labelText: label,
      prefixText: prefix,
      errorText: error,
      filled: true,
      fillColor: kBankSurface2,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
    );
  }

  Future<void> _editNumber({
    required String title,
    required String help,
    required double? current,
    required void Function(double?) onSave,
  }) async {
    final ctrl = TextEditingController(
        text: current == null ? '' : current.toStringAsFixed(2).replaceAll('.', ','));
    final result = await _showSheet<String>((ctx) {
      return _sheet(ctx, [
        Text(title, style: _t(20, w: FontWeight.w700)),
        const SizedBox(height: 6),
        Text(help, style: _t(13, w: FontWeight.w400, c: Colors.white70)),
        const SizedBox(height: 16),
        TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: const TextStyle(color: Colors.white),
          decoration: _inputDeco('Valor em kg CO₂e'),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.of(ctx).pop(''),
                child: const Text('Remover'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: kBankMint,
                  foregroundColor: const Color(0xFF04211A),
                ),
                onPressed: () => Navigator.of(ctx).pop(ctrl.text),
                child: const Text('Salvar'),
              ),
            ),
          ],
        ),
      ]);
    });
    if (result == null || !mounted) return;
    final value = result.isEmpty ? null : _parseNumber(result);
    if (result.isNotEmpty && value == null) {
      _toast('Informe um valor maior que zero.');
      return;
    }
    setState(() {
      onSave(value);
      final s = _statement;
      if (s != null) _applyExtras(s);
    });
    HapticFeedback.selectionClick();
  }

  Future<void> _addPurchase() async {
    // Estado fora do builder: o teclado refaz o builder da folha e zeraria tudo.
    int typeIndex = 0;
    String channel = 'card_debit';
    String? err;
    final amountCtrl = TextEditingController();
    final added = await _showSheet<BankPurchase>((ctx) {
      return StatefulBuilder(builder: (ctx, setLocal) {
        return _sheet(ctx, [
          Text('Adicionar compra', style: _t(20, w: FontWeight.w700)),
          const SizedBox(height: 16),
          Text('Tipo de compra', style: _t(12, c: Colors.white60)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: List<Widget>.generate(kBankPurchaseTypes.length, (i) {
              final item = kBankPurchaseTypes[i];
              return ChoiceChip(
                avatar: Icon(item.icon, size: 18, color: Colors.white70),
                label: Text(item.label),
                selected: typeIndex == i,
                selectedColor: kBankMint.withValues(alpha: 0.25),
                backgroundColor: kBankSurface2,
                onSelected: (_) => setLocal(() => typeIndex = i),
              );
            }),
          ),
          const SizedBox(height: 16),
          Text('Canal', style: _t(12, c: Colors.white60)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: kBankChannelNames.entries
                .map((e) => ChoiceChip(
                      label: Text(e.value),
                      selected: channel == e.key,
                      selectedColor: kBankCyan.withValues(alpha: 0.25),
                      backgroundColor: kBankSurface2,
                      onSelected: (_) => setLocal(() => channel = e.key),
                    ))
                .toList(),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: amountCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: const TextStyle(color: Colors.white),
            decoration: _inputDeco('Valor em reais', prefix: 'R\$ ', error: err),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: kBankMint,
                foregroundColor: const Color(0xFF04211A),
              ),
              onPressed: () {
                final v = _parseNumber(amountCtrl.text);
                if (v == null) {
                  setLocal(() => err = 'Informe um valor maior que zero.');
                  return;
                }
                final type = kBankPurchaseTypes[typeIndex];
                Navigator.of(ctx)
                    .pop(_newPurchase(type.label, type.mcc, channel, v, 0));
              },
              child: const Text('Adicionar'),
            ),
          ),
        ]);
      });
    });
    if (added == null || !mounted) return;
    setState(() => _purchases.add(added));
    _calculate();
  }

  void _removePurchase(String id) {
    setState(() => _purchases.removeWhere((p) => p.id == id));
    _calculate();
  }

  double get _remaining {
    final st = _statement;
    if (st == null) return 0;
    return math.max(0.0, st.suggestedOffsetKg - _offsetKg);
  }

  Future<void> _openOffsetSheet() async {
    final st = _statement;
    if (st == null) return;
    final kg = _remaining.ceil();
    final confirmed = await _showSheet<bool>((ctx) {
      Widget step(IconData icon, String text) => Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: kBankMint.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, size: 18, color: kBankMint),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(text,
                        style: _t(13, w: FontWeight.w400, c: Colors.white70)),
                  ),
                ),
              ],
            ),
          );
      return _sheet(ctx, [
        Text('Compensar $kg kg', style: _t(22, w: FontWeight.w700)),
        const SizedBox(height: 6),
        Text(
          'Zere a pegada do mês apoiando crédito de carbono certificado.',
          style: _t(13, w: FontWeight.w400, c: Colors.white70),
        ),
        const SizedBox(height: 18),
        step(Icons.touch_app_rounded,
            'O cliente confirma a compensação no app do banco.'),
        step(Icons.fact_check_rounded,
            'O pedido segue para a B2Y, que dá a baixa do crédito certificado.'),
        step(Icons.verified_rounded,
            'O cliente recebe um código que qualquer pessoa confere em appcarbon.com.br/certificado.'),
        const SizedBox(height: 8),
        BankSheenButton(
          label: 'Compensar agora',
          icon: Icons.eco_rounded,
          onTap: () => Navigator.of(ctx).pop(true),
        ),
        const SizedBox(height: 8),
        Center(
          child: TextButton(
            onPressed: () {
              Navigator.of(ctx).pop(false);
              _open(kBankCertUrl);
            },
            child: const Text('Ver certificado de exemplo'),
          ),
        ),
        Center(
          child: Text(
            'Demonstração: nenhum crédito é emitido de verdade.',
            style: _t(11, w: FontWeight.w400, c: Colors.white38),
          ),
        ),
      ]);
    });
    if (confirmed == true && mounted) {
      HapticFeedback.mediumImpact();
      setState(() {
        _offsetKg = st.suggestedOffsetKg.toDouble();
        _burstKey += 1;
      });
      _toast('Pegada do mês compensada. Certificado de exemplo disponível.');
    }
  }

  void _openTips() {
    final st = _statement;
    _showSheet<void>((ctx) {
      final tips = st?.insights ?? <BankTip>[];
      return _sheet(ctx, [
        Text('Reduza sua pegada', style: _t(22, w: FontWeight.w700)),
        const SizedBox(height: 6),
        Text('Dicas pelas categorias que mais pesam no seu extrato.',
            style: _t(13, w: FontWeight.w400, c: Colors.white70)),
        const SizedBox(height: 16),
        if (tips.isEmpty)
          Text('Adicione compras para receber dicas.',
              style: _t(14, w: FontWeight.w400, c: Colors.white70)),
        ...tips.map((tip) {
          final meta = bankMetaOf(tip.categoryId);
          return Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: kBankSurface2,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: meta.color.withValues(alpha: 0.16),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(meta.icon, size: 20, color: meta.color),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(meta.name, style: _t(14)),
                      const SizedBox(height: 4),
                      Text(tip.text,
                          style: _t(12.5, w: FontWeight.w400, c: Colors.white70)),
                    ],
                  ),
                ),
              ],
            ),
          );
        }),
      ]);
    });
  }

  void _openCompare() {
    _showSheet<void>((ctx) {
      final st = _statement;
      final cmp = _cmp;
      final List<Widget> body = <Widget>[
        Text('Saldo por mês', style: _t(22, w: FontWeight.w700)),
        const SizedBox(height: 6),
        Text('Este mês contra o mês anterior.',
            style: _t(13, w: FontWeight.w400, c: Colors.white70)),
        const SizedBox(height: 18),
      ];
      if (st == null || cmp == null) {
        body.addAll([
          Text('Informe o total do mês anterior para comparar.',
              style: _t(14, w: FontWeight.w400, c: Colors.white70)),
          const SizedBox(height: 14),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: kBankMint,
              foregroundColor: const Color(0xFF04211A),
            ),
            onPressed: () {
              Navigator.of(ctx).pop();
              _editPrev();
            },
            child: const Text('Informar mês anterior'),
          ),
        ]);
      } else {
        final maxV = math.max(st.totalKg, cmp.previousKg);
        Widget bar(String label, double value, Color color) {
          final frac = maxV <= 0 ? 0.0 : (value / maxV).clamp(0.0, 1.0).toDouble();
          return Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(label, style: _t(13, w: FontWeight.w500, c: Colors.white70)),
                    Text('${_v(_kg(value))} kg', style: _t(14)),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: 0, end: frac),
                    duration: const Duration(milliseconds: 900),
                    curve: Curves.easeOutCubic,
                    builder: (c, v, _) => LinearProgressIndicator(
                      value: v,
                      minHeight: 14,
                      backgroundColor: Colors.white.withValues(alpha: 0.08),
                      valueColor: AlwaysStoppedAnimation<Color>(color),
                    ),
                  ),
                ),
              ],
            ),
          );
        }

        final down = cmp.direction == 'caiu';
        body.addAll([
          bar('Mês anterior', cmp.previousKg, Colors.white54),
          bar('Este mês', st.totalKg, down ? kBankMint : kBankAmber),
          const SizedBox(height: 4),
          if (cmp.direction != 'igual')
            BankChip(
              text:
                  '${down ? 'Caiu' : 'Subiu'} ${_v(_kg(cmp.deltaKg.abs()))} kg'
                  '${cmp.deltaPercent == null ? '' : ' (${_fmt1.format(cmp.deltaPercent!.abs())}%)'}',
              color: down ? kBankMint : kBankAmber,
              icon: down ? Icons.south_east_rounded : Icons.north_east_rounded,
            )
          else
            const BankChip(text: 'Igual ao mês anterior', color: kBankCyan),
        ]);
      }
      return _sheet(ctx, body);
    });
  }

  void _editLimit() => _editNumber(
        title: 'Meta do mês',
        help: 'Quanto de CO₂e você quer, no máximo, emitir por mês.',
        current: _limit,
        onSave: (v) => _limit = v,
      );

  void _editPrev() => _editNumber(
        title: 'Mês anterior',
        help: 'Total de CO₂e do mês passado, para comparar com este mês.',
        current: _prev,
        onSave: (v) => _prev = v,
      );

  Future<void> _share() async {
    final st = _statement;
    final total = st == null ? '' : '${_kg(st.totalKg)} kg CO₂e ';
    await Clipboard.setData(ClipboardData(
      text: 'Meu extrato de carbono do mês: $total(estimativa). '
          'Acompanhe e compense com o Extrato de Carbono da B2Y: $kBankSiteUrl',
    ));
    _toast('Resumo copiado. É só colar onde quiser.');
  }

  void _showHelp() {
    _showSheet<void>((ctx) {
      return _sheet(ctx, [
        Text('Como ler este extrato', style: _t(22, w: FontWeight.w700)),
        const SizedBox(height: 12),
        Text(
          'Cada compra no cartão ou Pix para empresa vira uma estimativa de CO₂e: o valor gasto vezes um fator da categoria do estabelecimento. É uma estimativa por gasto, não uma medição direta.\n\nO círculo mostra quanto da sua meta do mês já foi usado. Toque nas categorias para filtrar o histórico e deslize uma compra para o lado para removê-la.',
          style: _t(13.5, w: FontWeight.w400, c: Colors.white70),
        ),
        const SizedBox(height: 14),
        TextButton(
          onPressed: () {
            Navigator.of(ctx).pop();
            setState(() => _tab = 1);
          },
          child: const Text('Ver a aba Sobre o Extrato'),
        ),
      ]);
    });
  }

  void _openTx(BankPurchase p) {
    _showSheet<void>((ctx) {
      final meta = bankMetaOf(p.category);
      final factor = kBankSandboxFactors[p.category] ?? 0.1;
      return _sheet(ctx, [
        Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: meta.color.withValues(alpha: 0.16),
                shape: BoxShape.circle,
              ),
              child: Icon(meta.icon, color: meta.color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(p.label, style: _t(18, w: FontWeight.w700)),
                  Text(kBankChannelTags[p.channel] ?? '',
                      style: _t(11, w: FontWeight.w500, c: Colors.white54)),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        if (p.inScope) ...[
          Text('Como calculamos', style: _t(13, c: Colors.white60)),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: kBankSurface2,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              '${_money(p.amount)} × ${_fmt2.format(factor)} kg por real (${meta.name}) = ${_kg(p.kg)} kg CO₂e',
              style: _t(14, w: FontWeight.w500),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Estimativa por gasto: valor da transação vezes o fator da categoria do estabelecimento.',
            style: _t(12, w: FontWeight.w400, c: Colors.white54),
          ),
        ] else
          Text(
            'Pix para pessoa fica fora do escopo do extrato: não há como saber o que foi comprado, então não entra no cálculo.',
            style: _t(13.5, w: FontWeight.w400, c: Colors.white70),
          ),
      ]);
    });
  }

  // ------------------------------------------------------------------ blocos de UI

  Widget _card({
    required Widget child,
    EdgeInsets padding = const EdgeInsets.all(18),
    Color? border,
  }) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: kBankSurface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: border ?? Colors.white.withValues(alpha: 0.06)),
      ),
      child: child,
    );
  }

  Widget _in(Widget w, int i) {
    return w
        .animate(delay: (70 * i).ms)
        .fadeIn(duration: 420.ms)
        .slideY(begin: 0.06, end: 0, duration: 420.ms, curve: Curves.easeOutCubic);
  }

  Widget _header() {
    Widget roundBtn(IconData icon, String tip, VoidCallback onTap) {
      return IconButton(
        tooltip: tip,
        onPressed: onTap,
        style: IconButton.styleFrom(backgroundColor: kBankSurface2),
        icon: Icon(icon, color: Colors.white, size: 22),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 12, 0),
      child: Row(
        children: [
          Expanded(
            child: Text('Extrato de Carbono', style: _t(21, w: FontWeight.w700)),
          ),
          roundBtn(
            _hidden ? Icons.visibility_off_rounded : Icons.visibility_rounded,
            _hidden ? 'Mostrar valores' : 'Ocultar valores',
            () {
              HapticFeedback.selectionClick();
              setState(() => _hidden = !_hidden);
            },
          ),
          const SizedBox(width: 6),
          roundBtn(Icons.help_outline_rounded, 'Ajuda', _showHelp),
        ],
      ),
    );
  }

  Widget _tabs() {
    const labels = <String>['Geral', 'Sobre o Extrato'];
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
      child: Row(
        children: List<Widget>.generate(labels.length, (i) {
          final sel = _tab == i;
          return Expanded(
            child: InkWell(
              onTap: () {
                if (_tab != i) {
                  HapticFeedback.selectionClick();
                  setState(() => _tab = i);
                }
              },
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      labels[i],
                      style: _t(14, c: sel ? Colors.white : Colors.white54),
                    ),
                  ),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeOut,
                    height: 3,
                    decoration: BoxDecoration(
                      color: sel ? kBankMint : Colors.transparent,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _heroSection() {
    final st = _statement;
    final b = _budget;
    final cmp = _cmp;
    final compensated = st != null && st.suggestedOffsetKg > 0 && _remaining <= 0;
    final accent = compensated ? kBankMint : bankStatusColor(b?.status);

    final chips = <Widget>[];
    if (compensated) {
      chips.add(const BankChip(
          text: 'Neutro no mês', color: kBankMint, icon: Icons.verified_rounded));
    }
    if (cmp != null && cmp.direction != 'igual') {
      final down = cmp.direction == 'caiu';
      final pct = cmp.deltaPercent == null
          ? ''
          : ' (${_fmt1.format(cmp.deltaPercent!.abs())}%)';
      chips.add(BankChip(
        text: '${down ? 'Caiu' : 'Subiu'} ${_v(_kg(cmp.deltaKg.abs()))} kg$pct',
        color: down ? kBankMint : kBankAmber,
        icon: down ? Icons.south_east_rounded : Icons.north_east_rounded,
      ));
    }
    if (b != null) {
      chips.add(BankChip(
        text: '${bankStatusLabel(b.status)} · ${_fmt1.format(b.usedPercent)}%',
        color: bankStatusColor(b.status),
        icon: Icons.flag_rounded,
      ));
    } else {
      chips.add(const BankChip(
          text: 'Sem meta definida', color: kBankCyan, icon: Icons.flag_rounded));
    }

    return BankHero(
      totalKg: st?.totalKg,
      hidden: _hidden,
      hasBudget: b != null,
      percent: b?.usedPercent ?? 0.0,
      accent: accent,
      fmt: _kg,
      chips: chips,
    );
  }

  Widget _offsetSection() {
    final st = _statement;
    final suggested = st?.suggestedOffsetKg ?? 0;
    final remaining = _remaining;
    final double pct = suggested <= 0
        ? 0.0
        : (_offsetKg / suggested).clamp(0.0, 1.0).toDouble();
    final done = suggested > 0 && remaining <= 0;

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Compensação do mês', style: _t(16, w: FontWeight.w700))),
              Text(
                '${_v(_kg(_offsetKg))} de $suggested kg',
                style: _t(12.5, w: FontWeight.w500, c: Colors.white60),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: pct),
              duration: const Duration(milliseconds: 1000),
              curve: Curves.easeOutCubic,
              builder: (c, v, _) => LinearProgressIndicator(
                value: v,
                minHeight: 10,
                backgroundColor: Colors.white.withValues(alpha: 0.08),
                valueColor: const AlwaysStoppedAnimation<Color>(kBankMint),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            suggested <= 0
                ? 'Nada a compensar neste mês.'
                : (done
                    ? 'Pegada do mês compensada. O certificado já está disponível.'
                    : 'Faltam ${_v(_remaining.ceil().toString())} kg para zerar a pegada do mês.'),
            style: _t(13, w: FontWeight.w400, c: Colors.white70),
          ),
          const SizedBox(height: 14),
          BankSheenButton(
            label: done ? 'Ver certificado' : 'Compensar ${_remaining.ceil()} kg',
            icon: done ? Icons.verified_rounded : Icons.eco_rounded,
            onTap: st == null || suggested <= 0
                ? null
                : (done ? () => _open(kBankCertUrl) : _openOffsetSheet),
          ),
        ],
      ),
    );
  }

  Widget _miniStat(String label, String value, VoidCallback onTap) {
    return Expanded(
      child: Material(
        color: kBankSurface2,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(label, style: _t(11.5, w: FontWeight.w500, c: Colors.white54)),
                    const Spacer(),
                    const Icon(Icons.edit_rounded, size: 14, color: Colors.white38),
                  ],
                ),
                const SizedBox(height: 4),
                Text(value, style: _t(15)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _budgetSection() {
    final b = _budget;
    final color = bankStatusColor(b?.status);
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Meta do mês', style: _t(16, w: FontWeight.w700))),
              if (b != null)
                BankChip(
                  text: bankStatusLabel(b.status),
                  color: color,
                ),
            ],
          ),
          const SizedBox(height: 14),
          if (b == null)
            Text('Defina uma meta para acompanhar o quanto já usou.',
                style: _t(13, w: FontWeight.w400, c: Colors.white70))
          else
            LayoutBuilder(builder: (context, cons) {
              final w = cons.maxWidth;
              final double frac = (b.usedPercent / 100).clamp(0.0, 1.0).toDouble();
              return SizedBox(
                height: 14,
                child: Stack(
                  children: [
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 3,
                      child: Container(
                        height: 8,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      top: 3,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween<double>(begin: 0, end: frac),
                        duration: const Duration(milliseconds: 1200),
                        curve: Curves.easeOutCubic,
                        builder: (c, v, _) => Container(
                          width: w * v,
                          height: 8,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [color.withValues(alpha: 0.55), color],
                            ),
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: w * 0.8 - 1,
                      top: 0,
                      child: Container(width: 2, height: 14, color: Colors.white38),
                    ),
                  ],
                ),
              );
            }),
          if (b != null) ...[
            const SizedBox(height: 8),
            Text(
              '${_v(_kg(b.usedKg))} de ${_v(_kg(b.limitKg))} kg usados · atenção a partir de 80%',
              style: _t(12, w: FontWeight.w400, c: Colors.white54),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              _miniStat('Meta', _limit == null ? 'Definir' : '${_v(_kg(_limit!))} kg', _editLimit),
              const SizedBox(width: 10),
              _miniStat('Mês anterior', _prev == null ? 'Definir' : '${_v(_kg(_prev!))} kg', _editPrev),
            ],
          ),
        ],
      ),
    );
  }

  Widget _categoriesSection() {
    final st = _statement;
    final cats = st?.categories ?? <BankCat>[];
    final total = st?.totalKg ?? 0;
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Para onde vai a sua pegada', style: _t(16, w: FontWeight.w700))),
              if (_filterCat != null)
                TextButton(
                  onPressed: () => setState(() => _filterCat = null),
                  child: const Text('Limpar'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (cats.isEmpty)
            Text('Sem compras no escopo do extrato.',
                style: _t(13, w: FontWeight.w400, c: Colors.white70)),
          ...List<Widget>.generate(cats.length, (i) {
            final c = cats[i];
            final meta = bankMetaOf(c.id);
            final double share =
                total <= 0 ? 0.0 : (c.kg / total).clamp(0.0, 1.0).toDouble();
            final selected = _filterCat == c.id;
            return Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Material(
                color: selected ? meta.color.withValues(alpha: 0.10) : Colors.transparent,
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _filterCat = selected ? null : c.id);
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: meta.color.withValues(alpha: 0.16),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(meta.icon, size: 20, color: meta.color),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(meta.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: _t(13.5, w: FontWeight.w500)),
                                  ),
                                  Text('${_v(_kg(c.kg))} kg', style: _t(13.5)),
                                ],
                              ),
                              const SizedBox(height: 6),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: TweenAnimationBuilder<double>(
                                  tween: Tween<double>(begin: 0, end: share),
                                  duration: Duration(milliseconds: 800 + i * 120),
                                  curve: Curves.easeOutCubic,
                                  builder: (ctx, v, _) => LinearProgressIndicator(
                                    value: v,
                                    minHeight: 8,
                                    backgroundColor: Colors.white.withValues(alpha: 0.08),
                                    valueColor: AlwaysStoppedAnimation<Color>(meta.color),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        SizedBox(
                          width: 38,
                          child: Text(
                            '${(share * 100).round()}%',
                            textAlign: TextAlign.right,
                            style: _t(12.5, w: FontWeight.w500, c: Colors.white60),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _actionsSection() {
    Widget tile(IconData icon, String label, Color color, VoidCallback onTap) {
      return Expanded(
        child: Material(
          color: kBankSurface,
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () {
              HapticFeedback.selectionClick();
              onTap();
            },
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, size: 20, color: color),
                  ),
                  const SizedBox(height: 12),
                  Text(label, style: _t(12.5, w: FontWeight.w500, c: Colors.white70)),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 10),
          child: Text('Ações para você', style: _t(16, w: FontWeight.w700)),
        ),
        Row(
          children: [
            tile(Icons.lightbulb_outline_rounded, 'Reduza sua pegada', kBankAmber, _openTips),
            const SizedBox(width: 10),
            tile(Icons.calendar_month_rounded, 'Saldo por mês', kBankCyan, _openCompare),
            const SizedBox(width: 10),
            tile(Icons.ios_share_rounded, 'Multiplique essa ideia', kBankMint, _share),
          ],
        ),
      ],
    );
  }

  Widget _txRow(BankPurchase p) {
    final meta = bankMetaOf(p.category);
    final color = p.inScope ? meta.color : const Color(0xFF9AA7B4);
    return InkWell(
      onTap: () => _openTx(p),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.16),
                shape: BoxShape.circle,
              ),
              child: Icon(p.inScope ? meta.icon : Icons.swap_horiz_rounded,
                  size: 21, color: color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(kBankChannelTags[p.channel] ?? '',
                      style: GoogleFonts.poppins(
                          fontSize: 10.5,
                          letterSpacing: 0.8,
                          color: Colors.white54,
                          fontWeight: FontWeight.w500)),
                  Text(p.label,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(14.5)),
                  Text(_v(_money(p.amount)),
                      style: _t(12, w: FontWeight.w400, c: Colors.white54)),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  p.inScope ? '${_v(_kg(p.kg))} kg' : '—',
                  style: _t(14.5, c: p.inScope ? Colors.white : Colors.white38),
                ),
                Text(
                  p.inScope ? 'CO₂e' : 'fora do escopo',
                  style: _t(10.5, w: FontWeight.w400, c: Colors.white38),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _historySection() {
    final all = _purchases
        .where((p) => _filterCat == null || p.category == _filterCat)
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    final visible = _showAll ? all : all.take(5).toList();

    final rows = <Widget>[];
    String? lastDay;
    for (final p in visible) {
      final label = bankDayLabel(p.date);
      if (label != lastDay) {
        lastDay = label;
        rows.add(Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 2),
          child: Text(label, style: _t(12.5, c: Colors.white54)),
        ));
      }
      rows.add(Dismissible(
        key: ValueKey<String>(p.id),
        direction: DismissDirection.endToStart,
        background: Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: 20),
          color: kBankDanger.withValues(alpha: 0.25),
          child: const Icon(Icons.delete_outline_rounded, color: Colors.white),
        ),
        onDismissed: (_) => _removePurchase(p.id),
        child: _txRow(p),
      ));
      rows.add(const Divider(height: 1, color: Colors.white10));
    }

    return _card(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Histórico de emissões', style: _t(16, w: FontWeight.w700))),
              TextButton.icon(
                onPressed: _addPurchase,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Adicionar'),
              ),
            ],
          ),
          if (_filterCat != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: BankChip(
                text: 'Filtrando: ${bankMetaOf(_filterCat!).name}',
                color: bankMetaOf(_filterCat!).color,
                icon: Icons.filter_alt_rounded,
              ),
            ),
          if (all.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Text('Nenhuma compra por aqui. Toque em Adicionar.',
                  style: _t(13, w: FontWeight.w400, c: Colors.white70)),
            ),
          ...rows,
          if (all.length > 5)
            Center(
              child: TextButton(
                onPressed: () => setState(() => _showAll = !_showAll),
                child: Text(_showAll ? 'Mostrar menos' : 'Exibir todos (${all.length})'),
              ),
            )
          else
            const SizedBox(height: 6),
        ],
      ),
    );
  }

  Widget _footer() {
    final st = _statement;
    if (st == null) return const SizedBox.shrink();
    final extra = st.pixPfExcluded > 0
        ? ' ${st.pixPfExcluded} Pix para pessoa ficou fora do escopo.'
        : '';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Text(
        '${st.source}$extra',
        style: _t(11.5, w: FontWeight.w400, c: Colors.white38),
      ),
    );
  }

  Widget _errorCard() {
    return _card(
      border: kBankDanger.withValues(alpha: 0.5),
      child: Row(
        children: [
          const Icon(Icons.error_outline_rounded, color: kBankDanger),
          const SizedBox(width: 12),
          Expanded(
            child: Text(_error ?? '',
                style: _t(13, w: FontWeight.w400, c: Colors.white70)),
          ),
          TextButton(onPressed: _calculate, child: const Text('Tentar de novo')),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ abas

  Widget _general() {
    final sections = <Widget>[
      _heroSection(),
      if (_error != null) _errorCard(),
      _offsetSection(),
      _budgetSection(),
      _categoriesSection(),
      _actionsSection(),
      BankEcosystemSection(
        activeSegments: widget.activeSegments,
        onOpenSegment: widget.onOpenSegment,
        onMessage: _toast,
      ),
      _historySection(),
      _footer(),
    ];
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 36),
      child: Column(
        children: List<Widget>.generate(sections.length, (i) {
          return Padding(
            padding: EdgeInsets.only(bottom: i == sections.length - 1 ? 0 : 14),
            child: _in(sections[i], i),
          );
        }),
      ),
    );
  }

  Widget _about() {
    Widget step(int n, IconData icon, String title, String text) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [kBankMint, kBankCyan]),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, size: 21, color: const Color(0xFF04211A)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('$n. $title', style: _t(14.5)),
                  const SizedBox(height: 2),
                  Text(text, style: _t(12.5, w: FontWeight.w400, c: Colors.white70)),
                ],
              ),
            ),
          ],
        ),
      );
    }

    Widget scope(IconData icon, Color color, String text) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: _t(13.5, w: FontWeight.w400, c: Colors.white70))),
          ],
        ),
      );
    }

    Widget faq(String q, String a) {
      return Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 12),
          iconColor: kBankMint,
          collapsedIconColor: Colors.white54,
          title: Text(q, style: _t(14)),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Text(a, style: _t(13, w: FontWeight.w400, c: Colors.white70)),
            ),
          ],
        ),
      );
    }

    final sections = <Widget>[
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF0E3B38), Color(0xFF0B1722)],
          ),
          border: Border.all(color: kBankMint.withValues(alpha: 0.25)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.eco_rounded, size: 40, color: kBankMint),
            const SizedBox(height: 14),
            Text('Acompanhe sua pegada de carbono', style: _t(22, w: FontWeight.w700)),
            const SizedBox(height: 10),
            Text(
              'O Extrato de Carbono calcula a emissão estimada de CO₂e de cada compra ou transferência. Assim você acompanha seu impacto, define uma meta e, se quiser, compensa com crédito de carbono certificado.',
              style: _t(13.5, w: FontWeight.w400, c: Colors.white70),
            ),
          ],
        ),
      ),
      _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Como funciona', style: _t(16, w: FontWeight.w700)),
            const SizedBox(height: 14),
            step(1, Icons.receipt_long_rounded, 'Cada compra vira CO₂e',
                'Pelo tipo de estabelecimento, estimamos a emissão do que você gastou.'),
            step(2, Icons.flag_rounded, 'Você acompanha e define meta',
                'Veja as categorias que mais pesam, compare com o mês anterior e receba dicas.'),
            step(3, Icons.verified_rounded, 'Compensa e recebe certificado',
                'A compensação gera um código que qualquer pessoa confere em appcarbon.com.br/certificado.'),
          ],
        ),
      ),
      _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('O que entra no cálculo', style: _t(16, w: FontWeight.w700)),
            const SizedBox(height: 14),
            scope(Icons.check_circle_rounded, kBankMint, 'Cartão de débito'),
            scope(Icons.check_circle_rounded, kBankMint, 'Cartão de crédito'),
            scope(Icons.check_circle_rounded, kBankMint, 'Pix para empresa'),
            scope(Icons.remove_circle_outline_rounded, Colors.white38,
                'Pix para pessoa: fora do escopo'),
            const SizedBox(height: 4),
            Text(
              'É uma estimativa por gasto: valor da transação vezes o fator da categoria do estabelecimento. Não é uma medição direta.',
              style: _t(12.5, w: FontWeight.w400, c: Colors.white54),
            ),
          ],
        ),
      ),
      _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Perguntas frequentes', style: _t(16, w: FontWeight.w700)),
            const SizedBox(height: 6),
            faq('Isso mexe no meu saldo?',
                'Não. O extrato é informativo e não gera cobrança nem muda nada na sua conta.'),
            faq('De onde vem o cálculo?',
                'De uma tabela de fatores por categoria de estabelecimento, aplicada ao valor de cada compra.'),
            faq('O que é compensar?',
                'É apoiar um projeto de crédito de carbono certificado no valor da sua pegada. O crédito é aposentado em seu nome.'),
            faq('Posso conferir o certificado?',
                'Sim. Cada compensação gera um código público, que qualquer pessoa verifica em appcarbon.com.br/certificado.'),
          ],
        ),
      ),
      _card(
        border: kBankMint.withValues(alpha: 0.35),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Quer isso no app do seu banco?', style: _t(16, w: FontWeight.w700)),
            const SizedBox(height: 8),
            Text(
              'O Extrato de Carbono da B2Y entra no app do banco por API ou por um componente pronto, com a marca do banco.',
              style: _t(13, w: FontWeight.w400, c: Colors.white70),
            ),
            const SizedBox(height: 14),
            BankSheenButton(
              label: 'Conhecer para bancos',
              icon: Icons.account_balance_rounded,
              onTap: () => _open(kBankSiteUrl),
            ),
          ],
        ),
      ),
    ];

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 36),
      child: Column(
        children: List<Widget>.generate(sections.length, (i) {
          return Padding(
            padding: EdgeInsets.only(bottom: i == sections.length - 1 ? 0 : 14),
            child: _in(sections[i], i),
          );
        }),
      ),
    );
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBankBg,
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            Column(
              children: [
                _header(),
                SizedBox(
                  height: 2,
                  child: _loading
                      ? const LinearProgressIndicator(
                          minHeight: 2,
                          color: kBankMint,
                          backgroundColor: Colors.transparent,
                        )
                      : null,
                ),
                _tabs(),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 300),
                    child: KeyedSubtree(
                      key: ValueKey<int>(_tab),
                      child: _tab == 0 ? _general() : _about(),
                    ),
                  ),
                ),
              ],
            ),
            if (_burstKey != 0)
              Positioned.fill(
                child: BankBurst(
                  key: ValueKey<int>(_burstKey),
                  onDone: () {
                    if (mounted) setState(() => _burstKey = 0);
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
