// lib/config/store_build.dart
//
// Versão para as lojas (Google Play / App Store). Ligue com:
//   flutter build appbundle --release --dart-define=STORE_BUILD=true
// Nela saem as telas de dinheiro dentro do app (carteira com Depositar/Trade/Sacar, Loja B2Y,
// Seja PRO, compra de B2Y Coins por PIX e em lote, Banco e Finanças). A compensação passa a ser
// por cotação de crédito certificado, fechada fora do app. O app do site (sem a flag) continua completo.
const bool kStoreBuild = bool.fromEnvironment('STORE_BUILD');
