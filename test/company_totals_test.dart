// Totais da empresa (indicadores do painel): o elétrico aprovado entra em km e
// CO₂ evitado, o pendente fica separado e o recusado não conta.
import 'package:carbon/services/company_totals_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Map<String, dynamic> trip(String status,
          {double km = 40, double emitted = 0, double saved = 0}) =>
      {
        'approvalStatus': status,
        'distanceKm': km,
        'co2EmittedKg': emitted,
        'co2SavedKg': saved,
      };

  test('elétrico aprovado soma km e CO₂ evitado, sem criar emissão', () {
    final t = CompanyTotals.compute({
      'a': trip('approved', km: 40, emitted: 0, saved: 7.11),
      'b': trip('approved', km: 100, emitted: 80, saved: 0),
    }, {});
    expect(t.trips, 2);
    expect(t.km, 140);
    expect(t.co2SavedKg, closeTo(7.11, 0.001));
    expect(t.co2Kg, 80);
    expect(t.toOffsetKg, 80);
  });

  test('pendente fica separado e recusado não conta', () {
    final t = CompanyTotals.compute({
      'p': trip('pending', saved: 5),
      'r': trip('rejected', saved: 9),
    }, {});
    expect(t.trips, 0);
    expect(t.co2SavedKg, 0);
    expect(t.pendingTrips, 1);
    expect(t.rejectedTrips, 1);
  });

  test('viagem antiga sem approvalStatus conta como aprovada', () {
    final t = CompanyTotals.compute({
      'x': {'distanceKm': 10, 'co2EmittedKg': 3},
    }, {});
    expect(t.trips, 1);
    expect(t.co2Kg, 3);
  });

  test('compensação abate o saldo e nunca fica negativo', () {
    final t = CompanyTotals.compute({
      'a': trip('approved', emitted: 50),
    }, {
      'o': {'offsetAmountKg': 80},
    });
    expect(t.toOffsetKg, 0);
  });
}
