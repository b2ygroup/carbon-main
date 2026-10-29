// lib/services/br_lookup_service.dart
//
// Busca de CEP (ViaCEP, com BrasilAPI como reserva) e de CNPJ (BrasilAPI, dados
// públicos da Receita Federal). Não existe consulta pública e gratuita de nome por
// CPF, então CPF só é validado pelos dígitos (veja utils/br_documents.dart).

import 'dart:convert';

import 'package:carbon/utils/br_documents.dart';
import 'package:http/http.dart' as http;

class BrLookupException implements Exception {
  final String message;
  BrLookupException(this.message);

  @override
  String toString() => message;
}

class AddressInfo {
  final String cep;
  final String street;
  final String number;
  final String complement;
  final String neighborhood;
  final String city;
  final String state;

  const AddressInfo({
    this.cep = '',
    this.street = '',
    this.number = '',
    this.complement = '',
    this.neighborhood = '',
    this.city = '',
    this.state = '',
  });
}

class CnpjInfo {
  final String legalName;
  final String tradeName;
  final String status;
  final String cnaeCode;
  final String cnaeDescription;
  final String phoneDigits;
  final String email;
  final AddressInfo address;

  const CnpjInfo({
    required this.legalName,
    required this.tradeName,
    required this.status,
    required this.cnaeCode,
    required this.cnaeDescription,
    required this.phoneDigits,
    required this.email,
    required this.address,
  });

  bool get isActive => status.isEmpty || status.toUpperCase() == 'ATIVA';
}

class BrLookupService {
  static const Duration _timeout = Duration(seconds: 8);

  static String _str(dynamic v) => v == null ? '' : v.toString().trim();

  /// Retorna null quando o CEP não existe. Lança [BrLookupException] se não houver conexão.
  static Future<AddressInfo?> fetchCep(String cep) async {
    final digits = onlyDigits(cep);
    if (digits.length != 8) return null;

    try {
      final response = await http
          .get(Uri.parse('https://viacep.com.br/ws/$digits/json/'))
          .timeout(_timeout);
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data is Map<String, dynamic>) {
          if (data['erro'] == true || data['erro'] == 'true') return null;
          return AddressInfo(
            cep: digits,
            street: _str(data['logradouro']),
            complement: _str(data['complemento']),
            neighborhood: _str(data['bairro']),
            city: _str(data['localidade']),
            state: _str(data['uf']).toUpperCase(),
          );
        }
      }
    } on Object {
      // Segue para o serviço de reserva.
    }

    try {
      final response = await http
          .get(Uri.parse('https://brasilapi.com.br/api/cep/v1/$digits'))
          .timeout(_timeout);
      if (response.statusCode == 404) return null;
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data is Map<String, dynamic>) {
          return AddressInfo(
            cep: digits,
            street: _str(data['street']),
            neighborhood: _str(data['neighborhood']),
            city: _str(data['city']),
            state: _str(data['state']).toUpperCase(),
          );
        }
      }
    } on Object {
      // Cai no erro de conexão abaixo.
    }
    throw BrLookupException('Não foi possível buscar o CEP agora.');
  }

  /// Retorna null quando o CNPJ não foi encontrado. Lança [BrLookupException] em falha de rede.
  static Future<CnpjInfo?> fetchCnpj(String cnpj) async {
    final value = onlyAlphanumeric(cnpj);
    if (value.length != 14) return null;

    http.Response response;
    try {
      response = await http
          .get(Uri.parse('https://brasilapi.com.br/api/cnpj/v1/$value'))
          .timeout(_timeout);
    } on Object {
      throw BrLookupException('Não foi possível consultar o CNPJ agora.');
    }

    if (response.statusCode == 404 || response.statusCode == 400) return null;
    if (response.statusCode != 200) {
      throw BrLookupException('Não foi possível consultar o CNPJ agora.');
    }

    final data = json.decode(response.body);
    if (data is! Map<String, dynamic>) return null;

    final type = _str(data['descricao_tipo_de_logradouro']);
    final street = _str(data['logradouro']);
    final fullStreet = toTitleCase('$type $street'.trim());

    final address = AddressInfo(
      cep: onlyDigits(_str(data['cep'])),
      street: fullStreet,
      number: _str(data['numero']),
      complement: toTitleCase(_str(data['complemento'])),
      neighborhood: toTitleCase(_str(data['bairro'])),
      city: toTitleCase(_str(data['municipio'])),
      state: _str(data['uf']).toUpperCase(),
    );

    final fantasia = _str(data['nome_fantasia']);
    return CnpjInfo(
      legalName: toTitleCase(_str(data['razao_social'])),
      tradeName: toTitleCase(fantasia),
      status: _str(data['descricao_situacao_cadastral']),
      cnaeCode: _str(data['cnae_fiscal']),
      cnaeDescription: _str(data['cnae_fiscal_descricao']),
      phoneDigits: onlyDigits(_str(data['ddd_telefone_1'])),
      email: _str(data['email']).toLowerCase(),
      address: address,
    );
  }

  /// Sugere o ramo de atividade do cadastro a partir do CNAE (divisão = 2 primeiros dígitos).
  /// As chaves são as mesmas do seletor "Ramo de Atividade". Retorna null se não houver sugestão.
  static String? suggestSectorFromCnae(String cnaeCode) {
    final digits = onlyDigits(cnaeCode).padLeft(7, '0');
    final division = int.tryParse(digits.substring(0, 2)) ?? -1;
    if (division == 41 || division == 42 || division == 43 || division == 23) {
      return 'concretagem';
    }
    if (division >= 49 && division <= 53) return 'transporte_logistica';
    if (division == 1 || division == 3) return 'agronegocio';
    if (division == 2 || division == 16 || division == 17) return 'florestal';
    if (division == 5 || division == 7 || division == 8 || division == 9) {
      return 'mineracao';
    }
    if (division >= 37 && division <= 39) return 'reciclagem';
    if (division == 21) return 'farmaceutica';
    if (division == 20) return 'quimica';
    if (division == 10 || division == 11) return 'alimentos_bebidas';
    if (division == 13 ||
        division == 14 ||
        division == 15 ||
        division == 18 ||
        division == 22 ||
        (division >= 24 && division <= 33)) {
      return 'industria_geral';
    }
    return null;
  }
}
