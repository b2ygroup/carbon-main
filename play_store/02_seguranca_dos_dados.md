# Google Play · Segurança dos dados (rascunho para preencher em "Conteúdo do app")

Baseado no que o app faz hoje: sem rede de anúncios de terceiros, sem análise de uso (analytics) e sem Crashlytics. O app mostra cards "Publicidade" próprios (ofertas de parceiros, como a da BYD), então a declaração de anúncios é "Sim". Tem login (e-mail/senha e Google), localização durante viagens, câmera, ML Kit no aparelho (leitura de texto e código de barras), Stripe para pagamento, Firebase (Google) como infraestrutura. Revise com a Tamires e, se houver dúvida jurídica, com seu advogado antes de enviar. A Google compara estas respostas com o que o app faz.

## Perguntas gerais
| Pergunta | Resposta |
|---|---|
| O app coleta ou compartilha dados do usuário? | Sim |
| Todos os dados são criptografados em trânsito? | Sim (HTTPS/TLS em tudo) |
| Você oferece forma de o usuário pedir a exclusão dos dados? | Sim |
| URL para pedir exclusão | https://appcarbon.com.br/excluir-conta/ |
| Exclusão parcial de dados é possível? | Não (a conta é apagada por inteiro; o que a lei manda guardar fica sem identificação) |
| Revisão independente de segurança | Não |
| Segue a política Families? | Não (público 18+) |

## Tipos de dados
Legenda: **C** = coletado · **Comp.** = compartilhado com terceiros · **Obrig.** = obrigatório ou opcional · Finalidade principal = o que marcar.

| Categoria / tipo | C | Comp. | Obrig. | Finalidade |
|---|---|---|---|---|
| Informações pessoais: Nome | Sim | Sim, quando o usuário pede cotação ou verificação a fornecedor/verificador | Obrigatório | Funcionalidade do app, Gerenciamento de conta |
| Informações pessoais: Endereço de e-mail | Sim | Sim (mesmo caso) | Obrigatório | Funcionalidade do app, Gerenciamento de conta, Comunicações |
| Informações pessoais: Telefone | Sim | Sim (mesmo caso) | Opcional | Funcionalidade do app, Comunicações |
| Informações pessoais: IDs do usuário (UID da conta) | Sim | Não | Obrigatório | Funcionalidade do app, Gerenciamento de conta |
| Informações pessoais: Outras (CPF ou CNPJ e razão social) | Sim | Não | Obrigatório para criar conta | Funcionalidade do app, Prevenção de fraude, Conformidade legal |
| ~~Informações financeiras: pagamento e histórico de compras~~ | **Não na versão da loja.** A carteira, o PIX e a compra de moedas ficam escondidos (`STORE_BUILD`), então o app não coleta pagamento. Se esses recursos voltarem, declare: pagamento (Stripe, compartilhado) e histórico de compras | | | |
| Local: Local aproximado | Sim | Não | Opcional | Funcionalidade do app |
| Local: Local preciso | Sim (só durante o registro da viagem, app aberto) | Não | Opcional | Funcionalidade do app, Prevenção de fraude (conferência da viagem) |
| Fotos e vídeos: Fotos | Sim (placa, hodômetro, comprovações) | Não | Opcional | Funcionalidade do app, Prevenção de fraude |
| Arquivos e documentos: Arquivos e documentos | Sim (documentos de projetos, inventário, reciclagem) | Sim, só quando o usuário os envia a fornecedor ou verificador | Opcional | Funcionalidade do app |
| Atividade no app: Interações no app | Sim (trilha de auditoria das ações) | Não | Obrigatório (faz parte do serviço) | Funcionalidade do app, Prevenção de fraude |

Não coletamos: contatos, SMS, ligações, calendário, saúde, áudio, mensagens, histórico de navegação, lista de apps, identificador de publicidade, falhas e diagnósticos.

Observações:
- Biometria (Face ID/digital) é lida só pelo sistema do aparelho; o app recebe apenas "ok" ou "falhou". Não é dado coletado.
- ML Kit roda no aparelho: a imagem não vai para a Google por causa dele.
- A infraestrutura Google/Firebase processa os dados por conta do B2Y Carbon (prestador de serviço), por isso não entra como "compartilhamento".
- Marquei "compartilhado" em nome, e-mail, telefone e documentos porque o usuário manda esses dados a fornecedores de crédito e a verificadores quando pede cotação. Se você preferir tratar como "ação iniciada pelo usuário", pode desmarcar, mas declarar a mais é o lado seguro.

## Outras declarações em "Conteúdo do app"
| Seção | Resposta sugerida |
|---|---|
| Política de Privacidade | https://appcarbon.com.br/privacidade/ |
| Acesso ao app | O app exige login. Informe uma **conta de teste** (e-mail e senha) e passos curtos para chegar nas telas principais. Crie a conta antes (veja o checklist). |
| Anúncios | **Contém anúncios: Sim.** O app mostra cards "Publicidade" montados pela própria B2Y (sem rede de anúncios de terceiros e sem ID de publicidade). Mantenha o rótulo "Publicidade" visível em cada card |
| Classificação de conteúdo (IARC) | Categoria "Utilitário/produtividade". Responda "não" para violência, conteúdo sexual, drogas, jogos de azar e conteúdo gerado por usuário aberto ao público. Resultado esperado: livre |
| Público-alvo | 18 anos ou mais |
| App de notícias | Não |
| Recursos financeiros | **Versão da loja: nenhum recurso financeiro.** Carteira (Depositar/Trade/Sacar), PIX, compra de moedas, Loja B2Y, PRO, Banco e Finanças ficam escondidos pela flag `STORE_BUILD`. Marque "Meu app não oferece recursos financeiros". A compensação é por pedido de cotação de crédito certificado, fechada fora do app |
| Saúde, governo, COVID | Não se aplica |
| Permissões sensíveis | Localização apenas em primeiro plano (sem vídeo de justificativa). Câmera e biometria não exigem formulário |
| Compras no app | Nenhuma na versão da loja (não há compra nem pagamento dentro do app). A receita vem de venda fora do app: cotação de compensação certificada, contrato de frota e assinatura de projeto fechada pela equipe. Evite no app qualquer texto que mande o usuário pagar por fora; fale só de "falar com a equipe" |
