// lib/screens/company/product/product_form_screen.dart
//
// Ficha do produto: cadastrada UMA vez. Depois disso nada é digitado — as
// notas fiscais (XML) alimentam o resto. A pegada por unidade é calculada no
// servidor (materiais x fator + energia + outros, com perda de processo).

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../incentives/incentives_common.dart';

class _MatRow {
  final TextEditingController name = TextEditingController();
  final TextEditingController massG = TextEditingController();
  final TextEditingController recycled = TextEditingController();
  final TextEditingController factor = TextEditingController();
  final TextEditingController source = TextEditingController();
  bool alu = true;
  bool declared = false;

  void dispose() {
    name.dispose();
    massG.dispose();
    recycled.dispose();
    factor.dispose();
    source.dispose();
  }
}

double? _d(String s) => double.tryParse(s.trim().replaceAll(',', '.'));

String _fmt(num? v, [int digits = 4]) {
  if (v == null) return '';
  final s = v.toStringAsFixed(digits);
  return s.contains('.') ? s.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '') : s;
}

class ProductFormScreen extends StatefulWidget {
  /// Produto existente (para editar) ou null para criar.
  final Map<String, dynamic>? product;
  final String? prefillSku;
  final String? prefillName;
  final String? prefillUnit;

  const ProductFormScreen({
    super.key,
    this.product,
    this.prefillSku,
    this.prefillName,
    this.prefillUnit,
  });

  @override
  State<ProductFormScreen> createState() => _ProductFormScreenState();
}

class _ProductFormScreenState extends State<ProductFormScreen> {
  final _name = TextEditingController();
  final _sku = TextEditingController();
  final _unitsPer = TextEditingController(text: '1');
  final _loss = TextEditingController();
  final _kwh = TextEditingController();
  final _grid = TextEditingController();
  final _gridSource = TextEditingController();
  final _other = TextEditingController();
  final _otherNote = TextEditingController();
  final _evidence = TextEditingController();
  final List<_MatRow> _mats = [];
  String _nfeUnit = 'UN';
  bool _share = false;
  bool _saving = false;
  String? _error;

  bool get _editing => widget.product != null;

  @override
  void initState() {
    super.initState();
    final p = widget.product;
    if (p == null) {
      _name.text = widget.prefillName ?? '';
      _sku.text = widget.prefillSku ?? '';
      if (widget.prefillUnit != null && widget.prefillUnit!.isNotEmpty) {
        _nfeUnit = widget.prefillUnit!;
      }
      _mats.add(_MatRow());
      return;
    }
    _name.text = (p['name'] ?? '').toString();
    _sku.text = (p['sku'] ?? '').toString();
    _nfeUnit = (p['nfeUnit'] ?? 'UN').toString();
    _unitsPer.text = _fmt(p['unitsPerNfeUnit'] as num?, 6);
    _loss.text = _fmt(p['lossPct'] as num?, 2);
    final energy = incMap(p['energy']);
    _kwh.text = _fmt(energy['kwhPerUnit'] as num?, 6);
    _grid.text = _fmt(energy['gridFactor'] as num?, 6);
    _gridSource.text = (energy['source'] ?? '').toString();
    _other.text = _fmt(p['otherKg'] as num?, 6);
    _otherNote.text = (p['otherNote'] ?? '').toString();
    _evidence.text = (p['evidence'] ?? '').toString();
    _share = p['shareComposition'] == true;
    for (final m in incList(p['materials'])) {
      final r = _MatRow();
      r.name.text = (m['name'] ?? '').toString();
      r.alu = m['kind'] == 'aluminio';
      r.massG.text = _fmt(((m['massKg'] as num?) ?? 0) * 1000, 3);
      if (m['mode'] == 'declarado') {
        r.declared = true;
        r.factor.text = _fmt(m['factor'] as num?, 4);
        r.source.text = (m['source'] ?? '').toString();
      } else {
        r.recycled.text = _fmt(m['recycledPct'] as num?, 2);
      }
      _mats.add(r);
    }
    if (_mats.isEmpty) _mats.add(_MatRow());
  }

  @override
  void dispose() {
    for (final c in [_name, _sku, _unitsPer, _loss, _kwh, _grid, _gridSource, _other, _otherNote, _evidence]) {
      c.dispose();
    }
    for (final m in _mats) {
      m.dispose();
    }
    super.dispose();
  }

  void _fillExample() {
    setState(() {
      _name.text = 'Aerossol de alumínio 300 ml (exemplo)';
      _sku.text = 'AER-300';
      _nfeUnit = 'UN';
      _unitsPer.text = '1';
      _loss.text = '8';
      for (final m in _mats) {
        m.dispose();
      }
      _mats
        ..clear()
        ..add(_MatRow()
          ..name.text = 'Alumínio da lata'
          ..massG.text = '45'
          ..recycled.text = '0');
      _kwh.text = '0,12';
      _grid.text = '0,03';
      _gridSource.text = 'MCTI/SIRENE, fator médio do SIN (referência 2025 - confira o fator anual)';
      _other.text = '0,02';
      _otherNote.text = 'Gás natural da estufa de cura (exemplo)';
      _error = null;
    });
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Valores ilustrativos. Troque pelos da sua ficha técnica antes de salvar.')));
  }

  Map<String, dynamic> _payload() {
    final mats = _mats.map((m) {
      final massG = _d(m.massG.text);
      final out = <String, dynamic>{
        'name': m.name.text.trim(),
        'kind': m.alu ? 'aluminio' : 'outro',
        'massKg': massG == null ? null : massG / 1000,
      };
      if (m.alu && !m.declared) {
        out['recycledPct'] = _d(m.recycled.text) ?? 0;
      } else {
        out['declaredFactor'] = _d(m.factor.text);
        out['declaredSource'] = m.source.text.trim();
      }
      return out;
    }).toList();
    return {
      if (_editing) 'id': widget.product!['id'],
      'name': _name.text.trim(),
      'sku': _sku.text.trim(),
      'nfeUnit': _nfeUnit,
      'unitsPerNfeUnit': _d(_unitsPer.text) ?? 1,
      'lossPct': _d(_loss.text) ?? 0,
      'materials': mats,
      'energy': {
        'kwhPerUnit': _d(_kwh.text) ?? 0,
        'gridFactor': _d(_grid.text) ?? 0,
        'source': _gridSource.text.trim(),
      },
      'otherKg': _d(_other.text) ?? 0,
      'otherNote': _otherNote.text.trim(),
      'evidence': _evidence.text.trim(),
      'shareComposition': _share,
    };
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final res = await incCall('saveProductFootprint', _payload());
      if (!mounted) return;
      final b = incMap(res['breakdown']);
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: kIncCard,
          title: const Text('Ficha salva', style: TextStyle(color: Colors.white)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${_fmt(res['unitKg'] as num?, 4)} kg CO₂e por unidade',
                  style: const TextStyle(color: kIncPrimary, fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              Text('Materiais: ${_fmt(b['materialsKg'] as num?)} kg\nEnergia: ${_fmt(b['energyKg'] as num?)} kg\nOutros: ${_fmt(b['otherKg'] as num?)} kg',
                  style: const TextStyle(color: Colors.white70, height: 1.5)),
              const SizedBox(height: 10),
              Text((res['qualityLabel'] ?? '').toString(),
                  style: const TextStyle(color: Colors.white54, fontSize: 12.5)),
              const SizedBox(height: 6),
              const Text('Versão salva. Lotes antigos mantêm o valor da época.',
                  style: TextStyle(color: Colors.white38, fontSize: 12)),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('OK')),
          ],
        ),
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = incError(e);
        _saving = false;
      });
    }
  }

  InputDecoration _deco(String label, {String? hint, String? suffix}) => InputDecoration(
        labelText: label,
        hintText: hint,
        suffixText: suffix,
        labelStyle: const TextStyle(color: Colors.white60),
        hintStyle: const TextStyle(color: Colors.white24),
        suffixStyle: const TextStyle(color: Colors.white54),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Colors.white24)),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: kIncPrimary)),
        filled: true,
        fillColor: Colors.white.withAlpha(8),
      );

  Widget _field(TextEditingController c, String label,
      {String? hint, String? suffix, bool number = false, int maxLines = 1}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: c,
        maxLines: maxLines,
        keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
        style: const TextStyle(color: Colors.white),
        decoration: _deco(label, hint: hint, suffix: suffix),
      ),
    );
  }

  Widget _section(String title, String? sub) => Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
          if (sub != null)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(sub, style: const TextStyle(color: Colors.white54, fontSize: 12.5, height: 1.4)),
            ),
        ]),
      );

  Widget _matCard(int idx, _MatRow m) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: incCardDeco(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
              child: Text('Material ${idx + 1}',
                  style: const TextStyle(color: kIncPrimary, fontWeight: FontWeight.bold))),
          if (_mats.length > 1)
            IconButton(
              tooltip: 'Remover material',
              icon: const Icon(Icons.delete_outline, color: Colors.white54),
              onPressed: () => setState(() {
                _mats.removeAt(idx).dispose();
              }),
            ),
        ]),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: true, label: Text('Alumínio')),
            ButtonSegment(value: false, label: Text('Outro material')),
          ],
          selected: {m.alu},
          onSelectionChanged: (s) => setState(() => m.alu = s.first),
        ),
        const SizedBox(height: 12),
        _field(m.name, 'Nome do material', hint: m.alu ? 'Ex.: Alumínio da lata' : 'Ex.: Tampa plástica'),
        _field(m.massG, 'Massa por unidade', suffix: 'g', number: true),
        if (m.alu) ...[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: m.declared,
            activeThumbColor: kIncPrimary,
            title: const Text('Tenho o fator do meu fornecedor de alumínio',
                style: TextStyle(color: Colors.white, fontSize: 14)),
            subtitle: const Text(
                'Melhora a qualidade do dado: o fator do alumínio varia muito com a origem da energia da fundição.',
                style: TextStyle(color: Colors.white54, fontSize: 12)),
            onChanged: (v) => setState(() => m.declared = v),
          ),
          if (!m.declared)
            _field(m.recycled, '% de alumínio reciclado',
                hint: '0', suffix: '%', number: true),
        ],
        if (!m.alu || m.declared) ...[
          _field(m.factor, 'Fator de emissão', suffix: 'kg CO₂e/kg', number: true),
          _field(m.source, 'Fonte do fator',
              hint: 'Certificado do fornecedor, ficha técnica, base de dados'),
        ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kIncBg,
      appBar: AppBar(
        backgroundColor: kIncBg,
        title: Text(_editing ? 'Editar produto' : 'Novo produto',
            style: GoogleFonts.rajdhani(fontWeight: FontWeight.bold)),
        actions: [
          if (!_editing)
            TextButton(onPressed: _saving ? null : _fillExample, child: const Text('Exemplo')),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: incCardDeco(border: kIncPrimary.withAlpha(90)),
              child: const Text(
                'Preencha uma vez. Depois, cada nota fiscal enviada calcula sozinha a emissão do lote. '
                'O resultado é uma estimativa do berço ao portão (matéria-prima + energia da fábrica), não uma análise de ciclo de vida certificada.',
                style: TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.45),
              ),
            ),
            _section('Produto', 'O código precisa ser o mesmo que aparece na nota fiscal (campo "código do produto").'),
            _field(_name, 'Nome do produto'),
            _field(_sku, 'Código do produto no ERP / nota fiscal', hint: 'Ex.: AER-300'),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 12, right: 8),
                  child: DropdownButtonFormField<String>(
                    initialValue: ['UN', 'MIL', 'CX', 'PC'].contains(_nfeUnit) ? _nfeUnit : 'UN',
                    dropdownColor: kIncCard,
                    style: const TextStyle(color: Colors.white),
                    decoration: _deco('Unidade na nota'),
                    items: const ['UN', 'MIL', 'CX', 'PC']
                        .map((u) => DropdownMenuItem(value: u, child: Text(u)))
                        .toList(),
                    onChanged: (v) => setState(() => _nfeUnit = v ?? 'UN'),
                  ),
                ),
              ),
              Expanded(
                child: _field(_unitsPer, 'Unidades por unidade da nota', number: true, hint: '1'),
              ),
            ]),
            _field(_loss, 'Perda de processo (refugo)', suffix: '%', number: true, hint: '0'),
            _section('Materiais', 'Cada material com a massa por unidade e o fator de emissão.'),
            ...List.generate(_mats.length, (i) => _matCard(i, _mats[i])),
            if (_mats.length < 12)
              OutlinedButton.icon(
                onPressed: () => setState(() => _mats.add(_MatRow())),
                icon: const Icon(Icons.add),
                label: const Text('Adicionar material'),
              ),
            _section('Energia e outras emissões da fábrica',
                'Opcional, mas é o que permite conferir a ficha com o inventário da fábrica.'),
            _field(_kwh, 'Energia elétrica por unidade', suffix: 'kWh', number: true),
            _field(_grid, 'Fator da energia', suffix: 'kg CO₂e/kWh', number: true),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(() {
                  _grid.text = '0,03';
                  _gridSource.text = 'MCTI/SIRENE, fator médio do SIN (referência 2025 - confira o fator anual)';
                }),
                child: const Text('Usar referência 0,03 (SIN, MCTI 2025)'),
              ),
            ),
            _field(_gridSource, 'Fonte do fator da energia', hint: 'Fator do MCTI do ano, contrato de energia renovável...'),
            _field(_other, 'Outras emissões por unidade (gás, caldeira, processo)', suffix: 'kg CO₂e', number: true),
            _field(_otherNote, 'De onde vêm essas emissões', hint: 'Ex.: gás natural da estufa de cura'),
            _section('Evidência e privacidade', null),
            _field(_evidence, 'Onde está a comprovação (opcional)',
                hint: 'Ex.: ficha técnica rev. 3, certificado do fornecedor nº...', maxLines: 2),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _share,
              activeThumbColor: kIncPrimary,
              title: const Text('Mostrar a composição ao comprador',
                  style: TextStyle(color: Colors.white, fontSize: 14)),
              subtitle: const Text(
                  'Desligado: o comprador vê só o total por unidade e a divisão materiais/energia/outros. Ligado: vê também os materiais, massas e fatores.',
                  style: TextStyle(color: Colors.white54, fontSize: 12)),
              onChanged: (v) => setState(() => _share = v),
            ),
            if (_error != null)
              Container(
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.redAccent.withAlpha(30),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.redAccent.withAlpha(120)),
                ),
                child: Text(_error!, style: const TextStyle(color: Colors.redAccent)),
              ),
            const SizedBox(height: 16),
            SizedBox(
              height: 52,
              child: FilledButton(
                onPressed: _saving ? null : _save,
                style: FilledButton.styleFrom(backgroundColor: kIncPrimary, foregroundColor: Colors.black),
                child: _saving
                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(_editing ? 'Salvar nova versão' : 'Salvar produto',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
