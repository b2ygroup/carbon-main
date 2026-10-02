// lib/models/biome_carbon_factors.dart
//
// Fatores de conversão hectare -> CO2 equivalente por bioma brasileiro.
//
// ESTIMATIVAS — não são valores oficiais certificados. Cerrado e Mata
// Atlântica calculados a partir de dados públicos recentes (IPAM/SEEG,
// set/2024; Atlas SOS Mata Atlântica, 2024). Os demais biomas usam
// estimativas da literatura geral. Antes de usar em relatório de
// auditoria formal, validar com fonte oficial (INPE/SEEG) para a
// região específica da operação.
enum Bioma {
  amazonia,
  cerrado,
  mataAtlantica,
  caatinga,
  pantanal,
  pampa,
}

extension BiomaExtension on Bioma {
  String get displayName {
    switch (this) {
      case Bioma.amazonia:
        return 'Amazônia';
      case Bioma.cerrado:
        return 'Cerrado';
      case Bioma.mataAtlantica:
        return 'Mata Atlântica';
      case Bioma.caatinga:
        return 'Caatinga';
      case Bioma.pantanal:
        return 'Pantanal';
      case Bioma.pampa:
        return 'Pampa';
    }
  }

  /// Toneladas de CO2 equivalente por hectare desmatado (estimativa).
  double get toneladasCO2PorHectare {
    switch (this) {
      case Bioma.amazonia:
        return 450.0;
      case Bioma.cerrado:
        return 116.0;
      case Bioma.mataAtlantica:
        return 478.0;
      case Bioma.caatinga:
        return 60.0;
      case Bioma.pantanal:
        return 90.0;
      case Bioma.pampa:
        return 35.0;
    }
  }
}

Bioma? biomaFromString(String? name) {
  if (name == null) return null;
  for (final b in Bioma.values) {
    if (b.name == name) return b;
  }
  return null;
}
