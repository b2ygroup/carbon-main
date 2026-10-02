// lib/services/fipe_service.dart
//
// Cliente para a API FIPE da BrasilAPI (gratuita, sem cadastro).
// Documentação: https://brasilapi.com.br/docs#tag/FIPE
//
// Fluxo: marca -> lista de veículos (já vem com modelo+ano combinados,
// segundo a própria BrasilAPI) -> preço/detalhe (inclui combustível).
import 'dart:convert';
import 'package:http/http.dart' as http;

class FipeBrand {
  final String nome;
  final String codigo;
  FipeBrand({required this.nome, required this.codigo});
}

class FipeVehicleOption {
  final String nome;
  final String codigoFipe;
  FipeVehicleOption({required this.nome, required this.codigoFipe});
}

class FipeVehicleDetail {
  final String? marca;
  final String? modelo;
  final String? combustivel;
  final int? anoModelo;
  final String? valor;

  FipeVehicleDetail({
    this.marca,
    this.modelo,
    this.combustivel,
    this.anoModelo,
    this.valor,
  });
}

class FipeService {
  static const _baseUrl = 'https://brasilapi.com.br/api/fipe';

  /// tipoVeiculo: 'carros', 'motos' ou 'caminhoes'
  Future<List<FipeBrand>> getBrands(String tipoVeiculo) async {
    final response =
        await http.get(Uri.parse('$_baseUrl/marcas/v1/$tipoVeiculo'));
    if (response.statusCode != 200) {
      throw Exception(
          'Não foi possível carregar as marcas (${response.statusCode}).');
    }
    final List data = json.decode(response.body);
    final brands = data
        .map((item) => FipeBrand(
              nome: (item['nome'] ?? item['Nome'] ?? '').toString(),
              codigo: (item['valor'] ?? item['codigo'] ?? '').toString(),
            ))
        .where((b) => b.nome.isNotEmpty && b.codigo.isNotEmpty)
        .toList();
    brands.sort((a, b) => a.nome.toLowerCase().compareTo(b.nome.toLowerCase()));
    return brands;
  }

  Future<List<FipeVehicleOption>> getVehicles(
      String tipoVeiculo, String brandCode) async {
    final response = await http
        .get(Uri.parse('$_baseUrl/veiculos/v1/$tipoVeiculo/$brandCode'));
    if (response.statusCode != 200) {
      throw Exception(
          'Não foi possível carregar os modelos (${response.statusCode}).');
    }
    final List data = json.decode(response.body);
    return data
        .map((item) => FipeVehicleOption(
              nome: (item['modelo'] ?? item['nome'] ?? item['Nome'] ?? '')
                  .toString(),
              codigoFipe: (item['valor'] ?? item['codigo'] ?? '').toString(),
            ))
        .where((v) => v.nome.isNotEmpty && v.codigoFipe.isNotEmpty)
        .toList();
  }

  /// Retorna null se não conseguir obter o detalhe (a tela deve permitir
  /// seguir mesmo assim, só sem o combustível pré-preenchido).
  Future<FipeVehicleDetail?> getPrice(String codigoFipe) async {
    try {
      final response =
          await http.get(Uri.parse('$_baseUrl/preco/v1/$codigoFipe'));
      if (response.statusCode != 200) return null;
      final decoded = json.decode(response.body);
      final Map<String, dynamic> item =
          decoded is List ? (decoded.isNotEmpty ? decoded.first : {}) : decoded;
      return FipeVehicleDetail(
        marca: item['marca']?.toString(),
        modelo: item['modelo']?.toString(),
        combustivel: item['combustivel']?.toString(),
        anoModelo: int.tryParse(item['anoModelo']?.toString() ?? ''),
        valor: item['valor']?.toString(),
      );
    } catch (_) {
      return null;
    }
  }
}
