# Checklist: do zero à loja da Google (depois vem a Apple)

Quem faz o quê: **Você** = só você consegue (login, identidade, pagamento). **Eu** = já está pronto ou eu faço. **Juntos** = você abre a tela, eu digo o que colocar.

## 1. Conta de desenvolvedor (Play Console)
- [ ] **Você**: concluir a verificação da organização com o DUNS 93-766-7155. Nome e endereço precisam ser **exatamente** os da D&B:
  - LEONARDO ALMEIDA ALVES "LION SOLUTION", Rua Francisco Nogueira 256, Jardim Jaqueline, 05529-080, São Paulo/SP, CNPJ 11.106.778/0001-04.
  - Se a D&B mostra o nome com o nome fantasia e a Play Console pede só um nome, use o da D&B e confira o que a tela aceita. Divergência de uma letra recusa a verificação.
- [ ] **Você**: o endereço da D&B é o da sua residência. A Google pode exibir o endereço do titular na ficha para usuários da União Europeia e em apps pagos. Publicando **só no Brasil** isso não acontece. Se quiser usar o endereço do escritório, atualize antes na D&B (leva dias).
- [ ] **Você**: verificar telefone e e-mail de contato quando a Console pedir (chega um código).
- [x] E-mails `leonardo.alves@appcarbon.com.br` e `tamires.florentino@appcarbon.com.br` criados. O app, o site e a política já usam o do Leonardo (vale depois do `./publicar.sh app` e `./publicar.sh site`). **Você**: mande um e-mail de teste para ele antes de verificar a conta na Play, porque a Google envia um código para lá.
- [ ] **Você**: criar uma **conta de teste** no app para a Google revisar (e-mail e senha só para isso, sem dado real, com um projeto de exemplo e uma viagem). Anote os dados para colar em "Acesso ao app".

## 2. Preparar o pacote
- [ ] **Eu**: exclusão de conta no app, na função do servidor e na página do site (feito).
- [ ] **Você**: `bash scripts/publicar_exclusao.sh` e depois `./publicar.sh app` e `./publicar.sh site`.
- [ ] **Você**: `bash scripts/build_aab.sh`. Gera o `.aab` na Mesa (Desktop) e verifica o nível de API e o alinhamento de 16 KB.
- [ ] **Você**: faça uma **cópia de segurança** de `~/upload-keystore.jks` e da senha (pen drive e cofre de senhas). Se perder, só recupera pedindo reset à Google.

## 3. Criar o app na Console
Nome, idioma pt-BR, "Aplicativo", "Gratuito", aceitar as declarações. Depois, em **Conteúdo do app**, preencher na ordem (textos prontos em `02_seguranca_dos_dados.md`):
1. Política de Privacidade (URL)
2. Acesso ao app (conta de teste)
3. Anúncios (**Sim**: o app tem cards "Publicidade")
4. Classificação de conteúdo
5. Público-alvo (18+)
6. Segurança dos dados
7. Recursos financeiros (**nenhum**, na versão da loja)
8. Exclusão de conta (URL)

## 4. Ficha da loja
Textos e dados em `01_ficha_da_loja.md`. Gráficos em `gfx/`: `icone_512.png` e `destaque_1024x500.png`. **Você**: 4 telas já estão prontas em `screens/`. Faltam prints dos recursos da descrição (veja a lista em `01_ficha_da_loja.md`). Se quiser, eu monto telas de apresentação com moldura e legenda.

## 5. Publicar
- [ ] Países: só Brasil.
- [ ] Enviar o `.aab` primeiro em **Teste interno** (você e a Tamires instalam pela Play e conferem). Depois promover para **Produção**.
- [ ] Contas de organização, pelo que sei, não precisam do teste fechado de 12 pessoas por 14 dias que vale para contas pessoais. O Painel da Console mostra se algum requisito se aplica a você.
- [ ] A primeira análise costuma levar de alguns dias a cerca de uma semana. Respostas da Google chegam por e-mail.
- [ ] Cada novo envio precisa de `versionCode` maior (o número depois do `+` em `version:` no `pubspec.yaml`). Hoje é `1.1.0+2`.

## 6. Depois de aprovado
- [ ] **Eu**: botão "Google Play" na página `/baixar/` e nos anúncios do site.
- [ ] Atenção: o APK do site e a versão da Play terão **assinaturas diferentes** (a Play assina com a chave dela). Quem instalou o APK do site precisa desinstalar antes de instalar da loja. Se isso for um problema, dá para enviar a sua chave atual como chave de assinatura no primeiro envio (a Console explica "usar chave própria"); decida **antes** do primeiro envio, depois não muda.

## Riscos de reprovação que já mapeei
1. **Exclusão de conta**: resolvido nesta rodada.
2. **Pagamentos**: a Google exige o sistema de compras dela para bens digitais usados dentro do app. Compensação de carbono e serviço de projeto são do mundo real, mas o rótulo "moedas" pode confundir o revisor. Na ficha, evite essa palavra.
3. **Recursos financeiros**: resolvido deixando carteira, PIX, moedas, Loja B2Y, PRO, Banco e Finanças fora da versão da loja. Marque "nenhum".
4. **16 KB e nível de API**: o `build_aab.sh` avisa. Se falhar, me mande a saída que eu ajusto as versões das bibliotecas.
5. **Prints e descrição enganosos**: use só telas reais do app.

## Depois, para o iOS (mesmo DUNS)
- Conta Apple Developer como organização (US$ 99 por ano). A Apple confere o DUNS e liga para validar; pode levar alguns dias.
- Exige **Entrar com a Apple**, porque o app tem login com Google (regra 4.8 da App Store). É um trabalho a mais no app e no servidor.
- Textos de permissão de localização e câmera no `Info.plist`, "Rótulos de privacidade" (parecido com a Segurança dos dados) e a exclusão de conta (já feita).
- Mesma atenção com "moedas" e pagamentos: a Apple é mais rígida com compras dentro do app.
- Compilar exige o Mac e o Xcode (você), enviado pelo Xcode ou Transporter.
