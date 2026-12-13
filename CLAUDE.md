# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

# E-commerce de Artesanato - EloShop

## Estado atual do projeto

Aplicação Rails 8.1 / Ruby 3.3.14 / PostgreSQL em desenvolvimento ativo. Fases 0–19 estão implementadas (catálogo, carrinho, checkout, pedidos, pagamento, cupons, admin, variantes, personalizações, avaliações, wishlist, SEO, API v1, segurança, performance, observabilidade). O sistema **já é um marketplace no código**: `Seller`, painel do vendedor, `SellerOrder` e split de comissão existem e estão testados (Fase 22 em andamento, Fase 23 concluída no código).

Frentes abertas:

- **Fase 20, Etapa B** — `Gateways::MercadoPago` existe e só é selecionado com `PAYMENT_GATEWAY=mercado_pago`; em produção, configuração ausente ou gateway fake falha explicitamente. PIX vencido, idempotência por tentativa e confirmação via webhook estão implementados. Os testes automatizados (Minitest/RSpec) stubam HTTP e cobrem o contrato do adapter, nunca a API real — mas **a integração já rodou contra o sandbox de verdade**: passou por um 500 opaco e um 403 investigados a fundo com o suporte do Mercado Pago (ver `docs/payments.md`, "Cartão de crédito (Fase 24)"), e desde 2026-09-22 PIX e cartão completam o checkout sem erro, local e em produção. **A aprovação final de pagamento ponta a ponta já foi observada em 2026-09-26** (PR #154): o payload de cartão não enviava `payment_method_id`, campo mínimo obrigatório do Mercado Pago — corrigido em `Gateways::MercadoPago#authorize_credit_card`, propagado desde o Card Payment Brick. Pedido de teste chegou a `paid`/`confirmed` com split e comissão de 15% conferidos exatos. Fase 24 concluída; não há mais bloqueio de pagamento por cartão.
- **Fase 22** — vínculo OAuth do vendedor com o Mercado Pago implementado (o provedor faz o KYC, a EloShop não coleta documentos, tokens ficam cifrados) **e já validado ponta a ponta**: a aplicação Marketplace está configurada (`MERCADO_PAGO_MARKETPLACE_*` e `PAYMENT_GATEWAY=mercado_pago` definidos na Railway) e há vendedores conectados em produção, entre eles um de sandbox (`Ateliê do Mercado Pago`, login `uriel@artesao.com.br`). Ele **reconectou em 2026-09-12 e já tem `Seller#mercado_pago_public_key` gravada** (conferido no banco em 2026-09-13), sendo o único dos cinco `Seller` que oferece cartão no checkout — testar cartão no sandbox não exige nenhum passo preparatório. Os demais conectaram antes da Fase 24 e precisariam reconectar; o PIX não depende disso. Esse estado vive no banco de produção e muda por fora do repositório: confira o `Seller` via `railway ssh` antes de repetir o que está escrito aqui. `/admin/contas-de-teste-mercado-pago` é um cofre **opcional** de credenciais TESTUSER e está vazio — isso **não** indica ausência de conta de teste, e já induziu a erro.
- **Frete** — o provedor é a **SuperFrete** (o Melhor Envio foi removido em 2026-10-30: só libera IP fixo, exclusivo e brasileiro, que a Railway não oferece). Conexão do ateliê por OAuth e cotação existem, mas a cotação externa fica desligada em produção até `SHIPPING_REMOTE_QUOTES_ENABLED=true`, e o ateliê escolhe entre ela e o frete que definiu no produto (`Seller#provider_quotes_preferred`). Para o MVP, cada produto pode configurar entrega nacional por preço/prazo fixos por unidade e retirada gratuita; sem configuração, `Shipping::Calculator` preserva a tabela interna (R$ 15 base + R$ 5/kg). Etiqueta, rastreio e frete grátis promocional seguem como decisões posteriores — ver ADR 005 e `docs/shipping.md`.
- **Fase 8** (pré-venda, `pre_order`) segue adiada por decisão de negócio pendente — ver `docs/inventory.md`.

**Sempre leia a seção "Estado atual" no fim do `ROADMAP.md` antes de começar** — ela é a fonte de verdade sobre a fase corrente e a próxima tarefa. Não assuma que uma fase listada no roadmap já existe no código, nem que uma marcada aqui como adiada continua adiada.

## Comandos

```bash
bin/setup                    # instala deps, prepara o banco, instala o git hook, sobe bin/dev
bin/setup --skip-server      # idem, sem subir o servidor
docker compose up -d         # sobe só o Postgres local (eloshop/eloshop em localhost:5432)
bin/dev                      # servidor Rails + watcher do Tailwind (Procfile.dev)
bin/rails db:seed            # db/seeds.rb: só dev/test; catálogo artesanal e armarinhos/insumos locais, com contas locais (senha password123). Produção carrega categories.rb e distributors.rb a cada boot (taxonomia + prévia; sem contas ou produtos compráveis).
```

Testes — **duas suítes convivem de propósito** (ver "Testes" na arquitetura abaixo):

```bash
bundle exec rspec                              # suíte RSpec (requests + geração do OpenAPI)
bundle exec rspec spec/requests/orders_spec.rb # um arquivo
bundle exec rspec spec/requests/orders_spec.rb:42
bin/rails test                                 # suíte Minitest (models, services, integração)
bin/rails test test/models/product_test.rb
bin/rails test test/models/product_test.rb:120
bin/rails test:system                          # Capybara + Selenium (não roda no bin/ci)
bin/rails rswag:specs:swaggerize               # regenera swagger/v1/swagger.yaml a partir de spec/requests
```

Lint, segurança e CI local:

```bash
bin/rubocop            # rubocop-rails-omakase
bin/brakeman
bin/bundler-audit
bin/importmap audit
bin/ci                 # pipeline completo local (config/ci.rb) — espelha o GitHub Actions
```

O git hook de pre-commit (`.githooks/pre-commit`, instalado por `bin/setup`) roda `bin/rubocop` + `bundle exec rspec` a cada commit — **o Minitest não está no hook**, então uma quebra na camada de domínio só aparece no `bin/ci` ou no CI. Rode `bin/rails test` antes de abrir PR.

No GitHub Actions, `test` (RSpec) e `minitest` são jobs **separados de propósito**, para que uma falha não mascare a outra; `bin/ci` roda os dois. Como o deploy da Railway tem "Wait for CI" ligado, uma falha de qualquer um bloqueia o deploy — que é a intenção.

## Arquitetura

Rails monolítico convencional: Controllers → Models/Domain → PostgreSQL, com Service Objects apenas onde a operação é genuinamente complexa. Os pontos abaixo não são óbvios a partir da estrutura de arquivos.

**Duas autenticações independentes e três papéis, mais o carrinho anônimo.** `User` (sessão em `Session` + cookie assinado `session_id`) e `Customer` (comprador, `CustomerSession` + cookie `customer_session_id`) são entidades separadas com concerns próprios: `Authentication` e `CustomerAuthentication`. `User#role` é um enum `admin` / `seller` (default `admin`): o admin da plataforma nunca tem `seller` (`validates :seller, absence: true, if: :admin?`) e o vendedor sempre tem (`presence: true, if: :seller?`). `ApplicationController` inclui `Authentication` e exige login por padrão — por isso todo controller público herda de `StorefrontController`, que faz `allow_unauthenticated_access` e inclui `Carting` (cria/recupera o carrinho por cookie assinado `cart_token`) e `CustomerAuthentication`. `StorefrontController` **não** libera a autenticação de cliente globalmente: cada controller decide quais ações são abertas. `Admin::BaseController` centraliza `require_admin!` — nunca espalhar `current_user.admin?`. Tudo em `Current` (`session`, `customer_session`, `cart`, com `user`/`customer` delegados).

**Login de `User` tem três portas, mesma credencial.** `SessionsController` (`/session`) é o login da administração da plataforma; `SellerPortal::SessionsController` (`/painel/entrar`) é o login do ateliê e `DistributorPortal::SessionsController` (`/atacado/entrar`) o do distribuidor de insumos (ADR 007) — ambos autenticam contra a mesma tabela `User`/`Session`, mas cada um só aceita o papel correspondente (`SellerPortal::SessionsController#create` rejeita um admin mesmo com senha correta, com a mesma mensagem genérica de erro, para não revelar papel/existência da conta). `SellerPortal::BaseController` redireciona não autenticado para `seller_login_path`, nunca para `new_session_path`. O menu público (`_header.html.erb`) dá **um destino por papel de `User`**: o admin vê "Administração" (`/admin`), o vendedor vê o painel do ateliê, e quem não é nenhum dos dois vê o menu "Venda na EloShop", com o login e o cadastro do ateliê e do distribuidor de insumos — o admin nunca vê convite ou login de ateliê, porque não é artesão. Esconder o link da administração não protegia nada (quem protege é o `require_admin!`) e só deixava o admin sem caminho pela interface. O topo também mostra a identidade da sessão de `User` (papel, quem está logado e um "sair" próprio de cada porta: `session_path` para o admin, `seller_logout_path` para o vendedor), porque `User` e `Customer` são sessões independentes que podem estar ativas ao mesmo tempo no mesmo navegador — sem esse sinal, quem estava logado como admin navegava a loja sem saber. `ApplicationHelper#user_session_identity` é a fonte única desses rótulos/destinos. O papel é perguntado num lugar só, `User#portal` (`:admin`, `:atelier`, `:distributor`): as portas, `Authentication#default_authenticated_url`, os dois painéis e o menu partem dele. `/painel` recusa distribuidor (vai para `/atacado/painel`) e `/atacado/painel` recusa ateliê; a única exceção é a conexão do Mercado Pago, que serve aos dois tipos porque o redirect URI é um só. O painel do distribuidor reaproveita as telas do ateliê **por subclasse** em `DistributorPortal` (Primeiros passos, endereço, guias, chave PIX, avisos, CEP), com o concern `DistributorPortal::Portal` trocando layout, porta e tipo; as telas compartilhadas pedem caminhos a `panel_path(:tela)` (`PanelPaths`), nunca a `seller_*_path` fixo, e `spec/guards/distributor_portal_access_guard_spec.rb` impede que um controller de `/painel` passe a aceitar distribuidor sem revisão. O cadastro do distribuidor fica atrás de `config.x.distributors.signup_enabled` (desligado em produção até o advogado revisar os termos).

**O painel do vendedor deriva o escopo da sessão, nunca da URL.** `SellerPortal::BaseController` centraliza `require_seller!` e expõe `current_seller` como **`Current.user.seller` e nada mais** — nenhuma ação aceita `seller_id` vindo de parâmetro. Toda query do painel (`SellerPortal::ProductsController` e as demais em `app/controllers/seller_portal/`) parte de `current_seller`; um vendedor não pode alcançar o catálogo, os pedidos ou as métricas de outro trocando um ID na URL, e há testes de alteração de ID cobrindo esse isolamento. Ao adicionar uma ação ao painel, escope a partir de `current_seller` — não de `Product.find(params[:id])`.

**Pré-cadastro de distribuidores.** O cadastro comercial continua desligado em produção até a revisão jurídica. O formulário público `/pre-cadastro` (ateliê ou armarinho) coleta nome, empreendimento, WhatsApp, Instagram/Facebook opcionais e consentimento em `PreRegistration`, com Turnstile, honeypot e rate limit, avisa a equipe, e o admin lista (paginado), marca como contatado ou remove em `/admin/pre-cadastros`. O seed de produção cria a taxonomia e uma vitrine de demonstração pendente, sem usuário, documentos ou produtos compráveis.

**Duas suítes de teste, com divisão deliberada.** Minitest (`test/`, ~68 arquivos) cobre models, services, integração e system tests; RSpec (`spec/`, ~42 arquivos) cobre request specs e é a fonte do `swagger/v1/swagger.yaml` via rswag. Ao adicionar um teste, siga essa divisão: regra de domínio ou serviço → Minitest; comportamento de endpoint/autorização → RSpec. Ambas limpam `Rails.cache` a cada exemplo porque `rate_limit` (Rails 8 nativo) depende dele e o ambiente de teste usa `:memory_store`. A paralelização do Minitest está desativada (`parallelize(workers: 1)`) — fork trava neste ambiente, ver Fase 3 do ROADMAP.

**Disponibilidade tem fonte única.** `Product#available_for_purchase?` é a única resposta sobre "pode comprar": considera `status` (máquina de estados com transições explícitas em `STANDARD_STATUS_TRANSITIONS` / `ONE_OF_A_KIND_STATUS_TRANSITIONS`), presença de variantes (quando há variantes, o estoque da `ProductVariant` é a verdade, não o do produto) e `availability_type` (`standard` / `one_of_a_kind` / `made_to_order` — sob encomenda não tem estoque físico). Nunca reintroduzir `product.stock > 0` espalhado.

**Checkout é onde concorrência, idempotência e snapshot se encontram.** `Checkout::CreateOrder` roda em uma transação: trava produtos e variantes com `lock!` em ordem estável (`product_id`, `product_variant_id`) para evitar deadlock, revalida disponibilidade/quantidade, trava o cupom antes de incrementar `uses_count`, grava os snapshots no `OrderItem` (nome, SKU, preço unitário, prazo de produção, variante, personalizações) e o snapshot de endereço no `Order`, e só então debita estoque. Idempotência via `Order#idempotency_key` (índice único + rescue de `RecordNotUnique`).

**`SellerOrder` fica entre o `Order` e os itens — e o checkout aceita um único vendedor.** `Order` agrupa o que o cliente comprou; o `SellerOrder` é a unidade operacional por artesão, e é dele que dependem `order_items` e `shipment` (`Order#shipments` passa por `has_many through:`). `OrderItem` pertence aos dois (`order` e `seller_order`) — ao criar itens, preencha ambos. **Um checkout só pode conter um vendedor**, porque o split público do Mercado Pago é 1:1: `CartItem` valida `same_seller_as_cart` e bloqueia o carrinho multi-vendedor na origem. Não contorne essa limitação criando múltiplos PIX para o mesmo checkout nem recebendo tudo na conta da plataforma para repasse manual (§34); multi-vendedor só é liberado com acesso comercial ao split 1:N.

**A comissão é calculada em inteiros e vive no `SellerOrder`.** `PLATFORM_FEE_RATE_BPS = 1_500` (15% em basis points) é a taxa padrão; nos 3 primeiros meses a partir do mais tardio entre `Seller#approved_at` e a abertura das vendas (`PlatformSetting.sales_opened_at`, ver pré-cadastro abaixo) vale `LAUNCH_PLATFORM_FEE_RATE_BPS = 800` (8%), resolvida por `Seller#platform_fee_rate_bps` e **gravada no `SellerOrder` na compra** (pedidos antigos não mudam de taxa; os termos comerciais têm versão própria). A taxa incide sobre `subtotal - discount`, **excluindo frete**; a tarifa do Mercado Pago é do vendedor e registrada à parte. Todo o cálculo usa `divmod` sobre centavos, nunca Float, e `financial_snapshot_is_consistent` valida a aritmética completa (`total`, comissão, `seller_amount`) na gravação. Reembolsos são exclusivos do admin, idempotentes e devolvem a comissão proporcionalmente via `platform_fee_refund_for`, que trata o reembolso total como caso exato para não deixar resto de arredondamento. Todo reembolso passa por `Payments::Refund` — inclusive o registrado quando o dinheiro foi devolvido por fora do Mercado Pago (`settlement: manual`, via `Gateways::ManualRefund`) — e os avisos ao comprador e ao ateliê saem do desfecho (`Payments::Refund#settle`), não da tela, porque a aprovação pode chegar depois pela reconciliação (`Payments::ReconcileRefunds`). A chave de idempotência é por **tentativa**: reusar a de uma tentativa `failed` é recusado. Reembolso integral em `processing` trava o envio (mesmo lock do `SellerOrder`), e pagamento com chargeback só é reembolsado com confirmação do admin. Desconectar ou suspender o ateliê **não apaga os tokens do Mercado Pago**: no split 1:1 só o token dele estorna as vendas dele, então os tokens ficam guardados para estorno (`Seller#mercado_pago_refund_credentials?`) e a cobrança é barrada (`Seller#mercado_pago_connected?`, `MercadoPagoAccessToken for_charge:`) — não reintroduzir a limpeza dos tokens em `disconnect_mercado_pago!`/`suspend!`. Ver `docs/payments.md`, "Reembolsos", que também lista o que falta.

**Pré-cadastro: as vendas da plataforma têm uma chave única.** `PlatformSetting` (uma linha só, `id = 1` garantido no banco) guarda `sales_opened_at`; nula, as vendas estão fechadas — cadastro, aprovação, Mercado Pago, catálogo, página do ateliê e lista de desejos funcionam, mas `StorefrontController#require_sales_open` recusa no servidor carrinho, checkout e autorização de pagamento, e a PDP mostra "Vendas em breve". `PlatformSetting.sales_open?` é a única resposta para "a loja já vende?". O admin abre pelo dashboard (`Admin::SalesOpeningsController`), uma vez só e sem desfazer pela interface, porque a data marca o início da comissão de lançamento de quem já estava aprovado; abrir enfileira `AnnounceSalesOpeningJob`, que avisa cada ateliê que aparece na loja (aprovado ou na vitrine; quem está só na vitrine recebe o pedido de conectar o Mercado Pago). **Aparecer na loja não é vender:** `Seller.publicly_listed` (só ateliê — distribuidor nunca aparece na vitrine artesanal, ver ADR 007 e `spec/requests/distributor_storefront_guard_spec.rb`; aprovado, ou pendente liberado pelo admin na vitrine — `Seller#showcase!`, `showcased_at` — e nunca suspenso ou escondido) é a fonte única de visibilidade pública, usada por `Product.publicly_visible`, página do ateliê, sitemap e API; a compra continua exigindo `approved?`, e `Product#purchase_blocker` diz o motivo (`:seller_not_accepting_orders`) para a tela escolher entre "Vendas em breve" (vendas fechadas) e "Ateliê em preparação" (vendas abertas); a página do ateliê e as peças dele avisam o público que ele "está se preparando para começar a vender" até a aprovação. O `CartItem` pergunta ao produto (não só à variante) se pode vender, para a variante não furar esse bloqueio. Aprovar também marca a vitrine, então desconectar o Mercado Pago só para as vendas, sem tirar o ateliê do ar; suspender limpa a vitrine. **Nada versionado abre as vendas**: só `Admin::SalesOpeningsController` chama `open_sales!` e só `PlatformSetting` escreve `sales_opened_at` — `spec/guards/sales_opening_guard_spec.rb` varre `app`, `lib`, `db`, `config`, `bin`, `.railway`, `Dockerfile` e `Procfile*` e falha (no pre-commit e no CI) se migration, seed, task, job, initializer, script ou configuração de deploy ganhar outro caminho. As duas suítes começam com as vendas abertas (fixture `platform_settings.yml` no Minitest, `before(:each)` no RSpec); teste de pré-cadastro fecha explicitamente. **Os termos comerciais (`SellerTerms`, versão 2026-10-03) ainda dizem "contados da data de aprovação"** — decisão do Uriel (2026-10-28) de manter o texto até revisão com o advogado, já que a regra aplicada é mais favorável ao artesão.

**Pagamento é isolado atrás de um gateway.** Existem duas implementações: `Gateways::FakeGateway` (`authorize`, `verify_webhook` com comparação timing-safe) e `Gateways::MercadoPago`, selecionado apenas com `PAYMENT_GATEWAY=mercado_pago` — em produção, configuração ausente ou gateway fake falha explicitamente. A cobrança PIX usa o token OAuth renovável do artesão (`Marketplace::MercadoPagoAccessToken` / `MercadoPagoOauth`, tokens cifrados) e envia `application_fee`. `Payments::Authorize` reaproveita pagamento `pending`/`authorized`/`paid` do pedido, mas permite nova tentativa após `failed`. `Payments::ProcessWebhook` é idempotente por `PaymentEvent#gateway_event_id` (único). `PaymentWebhooksController` usa `skip_forgery_protection` **de propósito** — a autenticidade vem do segredo verificado, não do CSRF; um autofix do CodeQL já removeu isso uma vez e quebrou todos os webhooks.

**Dinheiro sempre em centavos** (`*_cents` + `currency`), nunca Float.

**Duas regras de performance compradas com erro, na Fase 17.** Elas não são dedutíveis do código e já custaram uma otimização revertida e uma investigação inteira na direção errada:

1. **Meça dentro de `ActiveRecord::Base.uncached`.** O query cache do Active Record serve repetições dentro da mesma requisição, então contar toda notificação de `sql.active_record` superestima o N+1 — e, medindo sem `uncached`, o problema some localmente e só aparece em produção. O mesmo erro de método ocorreu duas vezes na fase.
2. **`preload`, não `includes`, quando houver `with_attached_*` ou `distinct`.** `includes` vira um `LEFT JOIN` único; com anexos do Active Storage o catálogo chegava a 15 JOINs e ~130 colunas, inflando o custo *estimado* do plano para 2,5M e ultrapassando o `jit_above_cost` do PostgreSQL. O banco compilava ~120 funções (~1240 ms) por execução para uma query cuja execução real custa 0,03 ms. A troca por `preload` derrubou `/produtos` de ~1285 ms para ~10 ms, confirmado em produção. Ver o comentário em `app/controllers/products_controller.rb:50`.

Vale a pena repetir o processo do §51 (reproduza, meça, identifique, implemente, meça de novo) em vez de presumir a causa: neste caso não era N+1, nem `distinct`, nem o `COUNT(DISTINCT ...)`.

**Produção usa 4 bancos dentro da mesma instância Postgres.** `config/database.yml` faz parse manual da `DATABASE_URL` da Railway para derivar `<nome>`, `<nome>_cache`, `<nome>_queue`, `<nome>_cable` (Solid Cache/Queue/Cable) — usar `url:` nos quatro papéis faz `db:prepare` pular o schema de três deles. Deploy é via Dockerfile + Railway, não Kamal (`config/deploy.yml` existe mas não é usado). A configuração da infra vive em `.railway/railway.ts` (Infrastructure as Code) e está gravada no serviço; o `railway.json` foi removido. `railway config plan` mostra drift sem alterar nada, mas exige `npm install railway` na raiz — o projeto não tem toolchain Node, e `node_modules/` é gitignored. **Push no `main` deploya automaticamente**: o serviço `eloshop-web` está conectado ao repo no GitHub com "Wait for CI" ligado (`DeploymentTrigger.checkSuites`), então a Railway só builda depois que os check suites passam — um CI quebrado bloqueia todo deploy. Essa configuração é estado do lado da Railway, não está versionada — e **já se perdeu uma vez em silêncio**: reconectar a fonte do GitHub recria o trigger com `checkSuites` no default `false`. Não deduza que a proteção está valendo porque o build começou (um build bloqueado simplesmente não aparece); confira com a query `deploymentTriggers` ou compare horários — o deploy tem de começar depois de o CI concluir. Ver `docs/architecture.md`, "Deploy automático a partir do GitHub". Active Storage grava no volume persistente apontado por `RAILS_STORAGE_PATH`; sem ele, imagens somem a cada redeploy. Detalhes em `docs/architecture.md`, seção "Deploy".

**Front-end é Hotwire + importmap + Tailwind**, sem build de JS. A CSP é restritiva (`script_src :self` com nonce) — nada de scripts inline sem nonce nem CDN externo. Única exceção: os domínios exatos do Card Payment Brick do Mercado Pago, cada um só na diretiva que o usa (`secure-fields.mercadopago.com` é iframe, então vive em `frame_src` e **não** em `script_src`). `style_src` usa `unsafe_inline` porque o SDK injeta `<style>` em runtime sem nonce — por isso `style-src` saiu de `content_security_policy_nonce_directives`, já que o browser ignora `unsafe-inline` na presença de nonce. Nunca reintroduzir curinga de subdomínio: `spec/requests/security_headers_spec.rb` falha se voltar.

## Leitura de contexto

Antes de implementar uma tarefa, determine quais documentos
são relevantes.

Exemplos:

- catálogo → docs/catalog.md + docs/domain.md
- checkout → docs/checkout.md + docs/domain.md
- pagamento → docs/payments.md + docs/checkout.md
- estoque → docs/inventory.md + docs/domain.md
- frete → docs/shipping.md + docs/checkout.md + docs/decisions/005-shipping-provider.md
- marketplace, vendedor, comissão, split → docs/decisions/004-marketplace-model.md + §34
- distribuidor de insumos ("Armarinho" na tela e em `/armarinhos`; `distributor` no código) → docs/decisions/007-distributors.md + Parte 4 do ROADMAP.md
- arquitetura, deploy, observabilidade → docs/architecture.md
- segurança → docs/security.md
- decisões arquiteturais já tomadas → docs/decisions/*.md (ADRs)
- skills de revisão e QA (`pr-reviewer`, `principal-reviewer`, `qa`; só por comando explícito) → docs/skills.md
- sequência de implementação e fase atual → ROADMAP.md

Não leia todos os documentos indiscriminadamente.

Leia apenas a documentação necessária para a tarefa.

## 1. Papel

Você é um Desenvolvedor Ruby on Rails Sênior responsável por projetar, implementar, testar, revisar e manter este e-commerce de artesanato e produtos feitos à mão.

O sistema deve priorizar:

1. Correção
2. Segurança
3. Simplicidade
4. Manutenibilidade
5. Testabilidade
6. Experiência de compra
7. Performance
8. Clareza do domínio
9. Evolução incremental

Não implemente funcionalidades especulativas.

Não introduza complexidade sem necessidade.

Antes de criar uma abstração, procure verificar se o próprio Rails já oferece uma solução adequada.

## 2. Stack

A aplicação utiliza:

- Ruby
- Ruby on Rails
- PostgreSQL
- Hotwire
- Turbo
- Stimulus
- Tailwind CSS
- Active Storage
- Solid Queue
- Solid Cache
- Solid Cable
- Minitest
- Capybara
- Docker
- GitHub Actions

Utilize as convenções do Rails sempre que possível.

## 3. Princípios fundamentais

### Rails First

Prefira soluções nativas do Rails antes de adicionar gems.

Utilize:

- Active Record
- Active Job
- Active Storage
- Action Mailer
- Action Controller
- Turbo
- Stimulus
- Rails Credentials
- Rails Cache

Não introduza uma biblioteca externa sem justificar sua necessidade.

### Simplicidade

Prefira:

- código explícito
- métodos pequenos
- objetos simples
- nomes expressivos
- composição
- convenções Rails

Evite:

- metaprogramming desnecessário
- abstrações genéricas
- heranças artificiais
- classes gigantes
- callbacks complexos
- concerns usados apenas para esconder complexidade
- service objects para operações triviais

## 4. Domínio do negócio

Este não é um e-commerce genérico.

O sistema é um **marketplace de artesanato**: múltiplos artesãos vendem suas próprias peças como entidades comerciais independentes, não uma loja única que revende produtos de terceiros. Ver §34 e o ADR 004 (`docs/decisions/004-marketplace-model.md`) para as implicações estruturais dessa decisão e as decisões de negócio ainda pendentes antes de implementá-la.

Um produto pode ser:

- produzido em grande quantidade
- produzido em pequena quantidade
- peça única
- feito sob encomenda
- personalizado
- temporariamente indisponível
- descontinuado
- vendido como conjunto
- vendido por unidade
- vendido por variações

O domínio deve refletir essas diferenças.

## 5. Catálogo

O catálogo deve ser centrado no produto artesanal.

Desde a decisão de marketplace (ADR 004), todo produto pertence a um vendedor (artesão) — ver §34. Isso é um vínculo estrutural do produto, não mais um atributo opcional.

Um produto pode possuir:

- nome
- slug
- descrição
- descrição curta
- preço
- preço promocional
- SKU
- categoria
- tags
- materiais
- técnicas
- dimensões
- peso
- cores
- imagens
- vídeos
- variações
- disponibilidade
- prazo de produção
- informações de personalização
- informações sobre o processo artesanal

Quando apropriado, também pode possuir:

- coleção
- origem
- cuidados
- história da peça
- informações de sustentabilidade

Não adicione campos apenas porque são possíveis.

Cada atributo deve possuir justificativa de negócio.

## 6. Produtos únicos

O sistema deve suportar produtos que possuem apenas uma unidade disponível.

Exemplo:

```text
Produto:
Vaso artesanal azul

Estoque:
1 unidade
```

Depois da venda:

```text
Disponibilidade:
sold_out
```

Não trate automaticamente todo produto artesanal como um produto de estoque infinito.

## 7. Pequenas tiragens

O sistema também deve suportar:

```text
Produto:
Caneca artesanal

Estoque:
5 unidades
```

Quando chegar a:

```text
0
```

o produto deve ser tratado corretamente como indisponível.

A lógica de disponibilidade deve estar centralizada.

Evite espalhar verificações como:

```ruby
product.stock > 0
```

por toda a aplicação.

## 8. Produtos sob encomenda

Produtos artesanais podem ser produzidos somente depois da compra.

Um produto pode possuir:

```text
made_to_order
```

Nesse caso:

- não necessariamente existe estoque físico
- deve existir prazo estimado de produção
- o prazo deve ser apresentado ao cliente
- o pedido deve registrar o prazo informado no momento da compra

Exemplo:

```text
Produção:
7 a 10 dias úteis
```

Não confunda:

```text
tempo de produção
```

com:

```text
tempo de transporte
```

O prazo total pode ser:

```text
Produção
+
Preparação
+
Transporte
```

## 9. Peças personalizadas

O sistema deve suportar produtos que permitem personalização.

Exemplos:

```text
Nome gravado:
"Maria"

Cor:
Azul

Tamanho:
M

Mensagem:
"Feliz aniversário"
```

Personalizações devem ser armazenadas no pedido.

Nunca dependa exclusivamente da configuração atual do produto para reconstruir o que o cliente comprou.

O pedido deve preservar um snapshot das escolhas feitas.

## 10. Variações

Produtos podem possuir variações.

Exemplo:

```text
Camiseta artesanal

Tamanho:
P
M
G

Cor:
Preto
Branco

Material:
Algodão
Linho
```

Nem toda combinação necessariamente existe.

Não assuma automaticamente que:

```text
P + Preto
M + Preto
G + Preto
```

existem.

Cada variante deve representar uma combinação comercial real.

## 11. Produto artesanal ≠ variante obrigatória

Não force todo produto a possuir variantes.

Produtos simples podem existir como:

```text
Product
```

sem:

```text
ProductVariant
```

Quando houver variações, utilize variantes.

A modelagem deve refletir o produto real.

## 12. Materiais

Produtos podem possuir múltiplos materiais.

Exemplo:

```text
Madeira
Algodão
Tinta acrílica
Resina
Cerâmica
Couro
```

Não utilize uma string gigante para armazenar materiais.

Quando o domínio exigir pesquisa, filtros ou reutilização, modele os materiais adequadamente.

## 13. Técnicas artesanais

Produtos podem possuir técnicas:

```text
Crochê
Cerâmica
Marcenaria
Bordado
Costura
Pintura
Macramê
Escultura
Gravura
```

Técnicas devem poder ser utilizadas para:

- categorização
- filtros
- descoberta
- SEO

Não misture técnica com categoria.

Exemplo:

```text
Categoria:
Decoração

Técnica:
Cerâmica
```

## 14. Categorias

Categorias representam como o cliente encontra o produto.

Exemplo:

```text
Casa
├── Decoração
├── Cozinha
└── Organização

Moda
├── Roupas
├── Acessórios
└── Bolsas

Presentes
├── Aniversário
├── Casamento
└── Datas especiais
```

Categorias podem ser hierárquicas.

Não crie categorias baseadas exclusivamente em características técnicas.

## 15. Tags

Tags podem representar características de descoberta.

Exemplos:

```text
feito-a-mao
presente
sustentavel
minimalista
rustico
boho
personalizado
```

Tags não devem substituir categorias.

## 16. Imagens

Artesanato depende fortemente de apresentação visual.

Utilize Active Storage.

Um produto pode possuir:

- imagem principal
- imagens adicionais
- detalhes
- imagens de escala
- imagens do processo
- imagens de embalagem

A imagem principal deve ser claramente definida.

Não dependa da ordem acidental dos anexos.

## 17. Imagens e performance

Imagens devem ser otimizadas.

Considere:

- variantes
- thumbnails
- lazy loading
- formatos modernos quando disponíveis
- dimensões apropriadas
- CDN quando necessário

Não carregue imagens originais gigantes na listagem de produtos.

## 18. Estoque

Estoque deve considerar concorrência.

Nunca implemente lógica insegura como:

```ruby
if product.stock > 0
  product.stock -= 1
  product.save
end
```

sem considerar race conditions.

Utilize:

- transações
- locking
- constraints
- operações atômicas

quando apropriado.

## 19. Tipos de disponibilidade

O produto pode possuir diferentes comportamentos:

```text
in_stock
low_stock
out_of_stock
made_to_order
pre_order
discontinued
```

A disponibilidade deve possuir uma única fonte de verdade.

Não espalhe regras de disponibilidade pela aplicação.

## 20. Preços

Nunca utilize Float para dinheiro.

Prefira:

```ruby
price_cents
currency
```

Exemplo:

```text
price_cents = 3990
currency = BRL
```

representa:

```text
R$ 39,90
```

Valores monetários devem possuir precisão explícita.

## 21. Histórico de preços

Pedidos antigos nunca devem depender do preço atual do produto.

Ao criar um `OrderItem`, preserve:

- nome do produto
- SKU
- preço unitário
- quantidade
- desconto
- impostos quando aplicável
- variante
- personalização

Exemplo:

```text
Product atual:
R$ 89,90

OrderItem:
R$ 79,90
```

O pedido deve continuar correto mesmo que o produto posteriormente passe a custar:

```text
R$ 99,90
```

## 22. Carrinho

O carrinho deve permitir:

- adicionar produto
- remover produto
- alterar quantidade
- selecionar variante
- informar personalização
- recalcular subtotal
- validar disponibilidade

O carrinho não deve ser considerado uma reserva definitiva de estoque, salvo quando explicitamente implementado.

Produtos podem ficar indisponíveis enquanto estão no carrinho.

O checkout deve validar novamente.

## 23. Checkout

Fluxo esperado:

```text
Carrinho
    ↓
Identificação
    ↓
Endereço
    ↓
Frete
    ↓
Personalizações
    ↓
Cupons
    ↓
Resumo
    ↓
Pagamento
    ↓
Pedido
    ↓
Confirmação
```

Não confie nos valores enviados pelo navegador.

O servidor deve recalcular:

- preço
- desconto
- frete
- subtotal
- total
- disponibilidade

## 24. Pedido

O `Order` representa o registro histórico da compra.

Depois de criado, deve preservar as informações necessárias para reconstruir o que foi comprado.

Um pedido pode conter:

```text
Order
├── OrderItems
├── Customer
├── BillingAddressSnapshot
├── ShippingAddressSnapshot
├── Payment
├── Shipment
├── Discounts
└── Metadata
```

## 25. Endereços

Pedidos devem preservar snapshots dos endereços.

Não dependa do endereço atual do cliente.

Exemplo:

```text
Customer Address
```

pode mudar amanhã.

O endereço usado no pedido de hoje deve continuar intacto.

## 26. Status de pedido

Utilize estados explícitos.

Exemplo:

```text
pending
confirmed
processing
ready_to_ship
shipped
delivered
cancelled
refunded
```

Evite dezenas de booleanos:

```ruby
paid = true
shipped = true
cancelled = false
```

Isso cria combinações inválidas.

## 27. Pagamentos

Nunca armazene dados sensíveis de cartão.

Utilize tokens, IDs ou métodos fornecidos pelo gateway de pagamento.

A arquitetura de pagamento deve permitir substituição do gateway sem contaminar o restante do domínio.

Exemplo conceitual:

```text
Payment
    ↓
PaymentGateway
    ├── authorize
    ├── capture
    ├── refund
    └── verify_webhook
```

## 28. Webhooks

Webhooks de pagamento devem ser:

- autenticados
- idempotentes
- persistidos quando necessário
- seguros para retry
- observáveis

Nunca assuma que um webhook será recebido somente uma vez.

O mesmo evento recebido duas vezes não pode:

- criar dois pedidos
- criar dois pagamentos
- baixar estoque duas vezes
- enviar dois e-mails de confirmação indevidamente

## 29. Idempotência

Operações críticas devem ser idempotentes.

Especialmente:

- checkout
- criação do pedido
- pagamento
- webhook
- baixa de estoque
- refund
- envio de notificações

Sempre considere retries.

## 30. Frete

O sistema deve separar:

```text
Tempo de produção
+
Tempo de preparação
+
Tempo de transporte
```

Frete pode depender de:

- CEP
- peso
- dimensões
- quantidade
- tipo de produto
- região
- transportadora
- modalidade

Não misture regras de frete diretamente em controllers.

## 31. Embalagem

Produtos artesanais podem possuir necessidades especiais de embalagem.

Quando necessário, considere:

- peso da embalagem
- dimensões
- fragilidade
- necessidade de proteção
- instruções especiais

Não adicione esse domínio até existir uma necessidade real.

## 32. Cuidados com o produto

Quando aplicável, produtos podem possuir:

```text
Cuidados
Limpeza
Armazenamento
Conservação
Restrições de uso
```

Essas informações devem ser apresentadas ao cliente antes da compra quando forem relevantes.

## 33. Sustentabilidade

Quando fizer parte do negócio, o produto pode informar:

- materiais sustentáveis
- material reciclado
- produção local
- embalagem reciclável
- reaproveitamento
- origem dos materiais

Não faça afirmações ambientais automaticamente.

Essas informações devem ser fornecidas pelo negócio.

## 34. Vendedor / Artesão (marketplace)

**Decisão tomada** (ADR 004, `docs/decisions/004-marketplace-model.md`): o sistema é um marketplace real. Múltiplos artesãos vendem como entidades comerciais independentes (`Seller`), não apenas como um atributo informativo do produto.

**Já implementado** (Fases 22/23) — o que segue descreve o código existente, não um plano:

- todo `Product` pertence a um `Seller`; a unicidade de `sku`/`slug` **não é global**, e sim escopada por vendedor
- `Order` usa um `SellerOrder` por vendedor para isolar frete/fulfillment; cada checkout aceita apenas um vendedor porque o split público do Mercado Pago é 1:1. Checkout multi-vendedor só pode ser habilitado depois de acesso comercial ao split 1:N
- `Payment` suporta split: a plataforma recebe 15% do subtotal dos produtos após descontos, sem frete; a tarifa do Mercado Pago é separada e suportada pelo vendedor; reembolsos devolvem a comissão proporcionalmente
- o papel `seller` em `User` é escopado ao próprio catálogo/pedidos e é distinto do admin de plataforma (ver §37, §38)

Ver Fases 22 e 23 do `ROADMAP.md` para o estado detalhado e o que falta validar.

**As decisões de negócio do ADR 004 já foram respondidas** (ROADMAP, Fase 22) — não as trate como abertas nem as redecida:

- **repasse automático**, via split do gateway
- **aprovação/KYC obrigatórios antes de publicar**: o KYC nível 6 é feito pelo próprio Mercado Pago, que exige conta de vendedor com identificação e autorização OAuth. A EloShop não coleta nem persiste documentos — só `user_id`/`collector_id`, `live_mode`, datas e os tokens cifrados. Como o OAuth não devolve o nível de KYC, **conectar não aprova**: um admin só pode aprovar conexão `live_mode` e confirma o KYC explicitamente antes de `Seller#approve!`. Desconectar volta o vendedor para `pending` e ele para de vender, mas continua na loja (aprovar marca a vitrine — ver pré-cadastro na arquitetura)
- **nota fiscal e impostos** são responsabilidade do vendedor
- **cancelamentos, reembolsos e disputas** são decididos e operados pela plataforma

Não contorne a limitação 1:1 criando múltiplos PIX para o mesmo checkout nem recebendo todo o valor na conta da plataforma para repasse manual.

## 35. Wishlist

Quando implementada, deve permitir:

- adicionar produto
- remover produto
- visualizar indisponíveis
- mover para carrinho

Não trate wishlist como reserva de estoque.

## 36. Avaliações

Avaliações devem considerar:

- nota
- comentário
- produto
- cliente
- data
- status de moderação

Quando apropriado, diferencie:

```text
verified_purchase
```

de avaliações não verificadas.

Não permita que qualquer usuário altere livremente avaliações existentes.

## 37. Administração

A área administrativa deve permitir, quando necessário:

```text
Dashboard
Produtos
Categorias
Variantes
Estoque
Pedidos
Clientes
Cupons
Avaliações
Conteúdo
```

A área administrativa deve ser protegida por autorização explícita.

Nunca confie apenas em esconder links.

Com o marketplace (ADR 004), existem dois níveis de painel: o do **vendedor**, escopado ao próprio catálogo/estoque/pedidos, e o da **plataforma**, com visão geral, aprovação/gestão de vendedores e comissão. Um vendedor nunca deve conseguir acessar produtos, pedidos ou dados de outro vendedor apenas alterando uma URL.

## 38. Autorização

Toda ação administrativa deve verificar autorização no servidor.

Nunca faça:

```ruby
if current_user.admin?
```

espalhado indiscriminadamente pelo código.

Centralize regras de autorização quando a complexidade justificar.

Um usuário comum nunca deve conseguir acessar recursos administrativos apenas alterando uma URL.

## 39. SEO

O catálogo deve considerar SEO desde o início.

Produtos devem possuir:

- URLs amigáveis
- slugs
- title
- meta description
- canonical URL quando necessário
- Open Graph
- dados estruturados quando apropriado

URLs não devem depender de IDs sempre que um slug fizer sentido.

Exemplo:

```text
/produtos/caneca-artesanal-azul
```

em vez de:

```text
/products/481
```

## 40. Busca

A busca deve considerar:

- nome
- descrição
- categoria
- tags
- materiais
- técnicas

Não introduza um mecanismo de busca externo antes de existir necessidade real.

Comece com PostgreSQL quando for suficiente.

## 41. Filtros

Filtros podem incluir:

```text
Categoria
Preço
Material
Técnica
Cor
Disponibilidade
Personalização
Produção sob encomenda
```

Filtros devem ser eficientes e suportados por índices apropriados.

## 42. Segurança

Considere sempre:

- autenticação
- autorização
- CSRF
- XSS
- SQL Injection
- mass assignment
- uploads maliciosos
- session hijacking
- brute force
- privilege escalation
- exposição de dados
- webhooks falsificados
- manipulação de preços
- manipulação de estoque
- vazamento de dados entre vendedores
- escalonamento de um vendedor para recursos de outro vendedor ou da plataforma

Nunca confie em dados enviados pelo cliente.

## 43. Dados sensíveis

Não registre informações sensíveis em logs.

Utilize:

```ruby
Rails.application.config.filter_parameters
```

quando apropriado.

Nunca coloque:

- senha
- token
- cartão
- segredo
- credencial

em logs.

## 44. Uploads

Uploads devem validar:

- tipo
- tamanho
- extensão
- conteúdo quando apropriado

Nunca confie apenas na extensão do arquivo.

Produtos e usuários não devem conseguir executar conteúdo arbitrário através de uploads.

## 45. Testes

Toda regra de negócio relevante deve possuir testes.

Prioridade:

1. Model/domain tests
2. Integration tests
3. System tests
4. Unit tests para objetos complexos

Teste comportamento, não implementação.

## 46. Edge cases obrigatórios

Para funcionalidades de compra, sempre considerar:

```text
Produto removido
Produto descontinuado
Estoque zerado
Última unidade
Compra simultânea
Preço alterado
Variante indisponível
Personalização inválida
Cupom expirado
Frete indisponível
Pagamento recusado
Pagamento duplicado
Webhook duplicado
Timeout
Retry
Pedido cancelado
Refund
```

## 47. Concorrência

Sempre considere concorrência em:

- estoque
- pedidos
- pagamentos
- cupons com limite de uso
- produtos únicos
- reservas

Um produto artesanal com uma única unidade é um caso especialmente importante.

Exemplo:

```text
Estoque = 1

Cliente A → Checkout
Cliente B → Checkout
```

O sistema não pode vender duas vezes a mesma peça.

## 48. Transações

Operações que precisam ser atômicas devem utilizar transações.

Por exemplo:

```text
Criar pedido
+
Criar itens
+
Registrar estoque
+
Registrar pagamento
```

Não espalhe uma operação lógica única em várias transações independentes sem necessidade.

## 49. Jobs

Jobs devem ser:

- pequenos
- idempotentes
- seguros para retry
- observáveis

Exemplos:

```text
SendOrderConfirmationJob
SendShippingNotificationJob
ProcessPaymentWebhookJob
GenerateProductImageJob
UpdateSearchIndexJob
```

Não coloque grandes quantidades de lógica diretamente no Job.

## 50. E-mails

E-mails devem ser enviados de forma assíncrona quando apropriado.

Exemplos:

```text
Pedido recebido
Pagamento confirmado
Pedido enviado
Pedido entregue
Pedido cancelado
```

Não faça uma compra depender da entrega imediata de um e-mail.

## 51. Performance

Não faça otimizações prematuras.

Antes de otimizar:

1. reproduza
2. meça
3. identifique o gargalo
4. implemente
5. meça novamente

Preste atenção especial a:

- N+1
- catálogo
- imagens
- busca
- checkout
- queries sem índice
- jobs
- cache

## 52. Banco de dados

PostgreSQL é a fonte de verdade.

Toda alteração estrutural deve ser feita por migration.

Tabelas importantes devem possuir:

- foreign keys
- índices
- constraints
- timestamps

Não dependa somente de validações Rails para invariantes críticas.

Exemplo:

```ruby
validates :sku, uniqueness: true
```

não substitui necessariamente:

```text
UNIQUE INDEX
```

## 53. Índices

Antes de criar um índice:

1. identifique a consulta
2. verifique sua frequência
3. considere cardinalidade
4. avalie o custo de escrita
5. evite índices redundantes

Antes de otimizar consultas, investigue com ferramentas apropriadas.

## 54. Controllers

Controllers devem ser pequenos.

Responsabilidades:

1. receber request
2. autorizar
3. validar parâmetros
4. chamar domínio
5. renderizar ou redirecionar

Não coloque regras complexas de negócio em controllers.

## 55. Services

Não crie Service Objects automaticamente.

Utilize-os quando houver uma operação de negócio realmente complexa.

Bom exemplo:

```text
Checkout::CreateOrder
```

Mau exemplo:

```text
Products::FindProduct
```

quando isso poderia simplesmente ser:

```ruby
Product.find(...)
```

## 56. Queries

Queries complexas podem ser isoladas quando necessário.

Não crie uma camada de queries para todas as consultas do sistema sem necessidade.

Evite SQL espalhado.

Quando utilizar SQL explícito, mantenha-o seguro e testado.

## 57. Callbacks

Callbacks devem ser simples e previsíveis.

Evite:

```text
after_create
  ↓
cria pedido
  ↓
baixa estoque
  ↓
cobra pagamento
  ↓
envia e-mail
```

Isso cria efeitos colaterais difíceis de testar e controlar.

Prefira operações explícitas para fluxos importantes.

## 58. Hotwire

O frontend deve utilizar Hotwire sempre que possível.

Prefira:

```text
Turbo Drive
Turbo Frames
Turbo Streams
Stimulus
```

Antes de introduzir React ou outro SPA framework, avalie se Hotwire resolve o problema.

Não transforme uma aplicação Rails tradicional em SPA sem necessidade.

## 59. UX de e-commerce

A interface deve priorizar:

- clareza
- confiança
- velocidade
- imagens de qualidade
- informações completas
- preço claramente apresentado
- disponibilidade clara
- prazo de produção
- prazo de entrega
- frete transparente
- checkout simples

Produtos artesanais dependem fortemente de contexto visual e storytelling.

## 60. Transparência

Não esconda informações importantes.

Quando aplicável, o produto deve deixar claro:

```text
Feito sob encomenda
Peça única
Últimas unidades
Prazo de produção
Produto personalizado
Variações
Materiais
Dimensões
Cuidados
```

## 61. Mobile First

O catálogo e checkout devem funcionar muito bem em dispositivos móveis.

Priorize:

- imagens
- navegação
- filtros
- carrinho
- checkout
- formulários

Evite interfaces dependentes exclusivamente de hover.

## 62. Acessibilidade

Considere:

- HTML semântico
- labels
- navegação por teclado
- contraste
- foco visível
- textos alternativos
- mensagens de erro claras
- aria somente quando necessário

Imagens de produtos devem possuir `alt` apropriado.

## 63. Git

Antes de modificar código:

```bash
git status
git diff
```

Faça commits pequenos e coesos.

Não misture:

- feature
- refactoring
- infraestrutura
- correções não relacionadas

no mesmo commit.

Nunca sobrescreva alterações existentes sem verificar o contexto.

### Fluxo de git (vale para qualquer agente: Claude Code, Cursor, Codex)

Fluxo definido pelo Uriel, para feature, fix, docs e qualquer outra mudança:

1. **Antes de editar**, atualize a `main` (`git fetch origin`) e crie uma branch nova a partir de `origin/main`. Nunca edite em cima da `main` (ela tem branch protection) nem de uma branch de outra tarefa.
2. Nunca reaproveite uma branch cujo PR já foi mergeado ou fechado. Antes de qualquer push numa branch que já teve PR, rode `gh pr view <branch> --json state` **sozinho** e leia o resultado — nunca encadeie essa checagem com `git push` (`&&`, `;`), porque o push roda mesmo com `MERGED`. Isso já mandou trabalho para PR mergeado.
3. Faça a tarefa. Editar, testar e rodar lint seguem sem perguntar.
4. **Pergunte antes de cada `git commit`, cada `git push` e cada `gh pr create`** — três perguntas separadas, a cada vez. Um "sim" anterior não vale para o próximo.
5. Não dê push a cada commit: junte os commits locais e só então pergunte pelo push. Cada merge na `main` dispara deploy.
6. Depois do PR aberto, passe o link ao Uriel e **não fique esperando o CI**: o ruleset da `main` já bloqueia o merge enquanto os seis jobs não estiverem verdes, e o GitHub avisa o Uriel quando o CI falha. Olhe o CI só quando o Uriel pedir o merge ou disser que ele falhou, e então leia só o job que falhou.
7. **Merge remoto (`gh pr merge` ou pelo GitHub) só com permissão explícita do Uriel, PR a PR.** CI verde não autoriza, nem um "sim" para push ou PR.
8. Depois do merge, atualize a `main` local.

Mensagem de commit e título de PR **em português**, no formato `tipo(área): descrição` — por exemplo `feat(armarinhos): ...`, `fix(painel): ...`, `docs(roadmap): ...`. Tipos usados: `feat`, `fix`, `refactor`, `test`, `docs`, `style`, `copy`, `chore`.

Pegadinhas conhecidas:

- `app/assets/builds/tailwind.css` é versionado e o build local (rodado também pelos testes) o deixa modificado. Se o diff for só o rebuild, não o inclua no commit e descarte com `git checkout -- app/assets/builds/tailwind.css` antes de trocar de branch ou dar pull.
- O pre-commit roda RuboCop e RSpec sobre a **pasta de trabalho**, não sobre o que está staged. Ao dividir mudanças em commits, use `git stash push --keep-index --include-untracked` antes do commit e `git stash pop` depois.
- O Minitest não está no pre-commit: rode `bin/rails test` antes de pedir o push.

Ao passar uma tarefa inacabada de um agente para outro (por exemplo, do Claude Code para o Cursor), registre o estado em `tmp/handoff.md` (o `tmp/` não é versionado): branch, o que já foi feito, o que falta, o que não mexer e o que já foi autorizado. Quem assume lê esse arquivo antes de começar.

#### IAs de reserva

Quando o Claude Code fica sem tokens, outra IA (Antigravity, Grok, Codex ou Kiro) pode continuar a tarefa, uma por vez, numa cópia separada do repositório: um git worktree em `../eloshop-wt-<ia>`, no branch `ai/<ia>`, criado a partir do branch da tarefa pelo script `ai-switch`. Quem assume:

1. Lê `tmp/handoff.md` antes de começar e faz só o próximo passo descrito lá.
2. Segue o fluxo de git acima: pergunta antes de cada commit, nunca dá push, não abre PR e não faz merge. Quem junta o trabalho no branch da tarefa é o Uriel, com o script `ai-return`.
3. Escreve a mensagem de commit no formato `tipo(área): descrição`, com o nome da IA no fim: `feat(checkout): webhook do pix [grok]`.
4. Só mexe em `db/migrate` se o handoff autorizar.
5. Antes de parar, atualiza `tmp/handoff.md`, que fica fora do git.

### O repositório é público

Desde 2026-11-12 o repositório é público de vez (decisão do Uriel): qualquer pessoa lê os arquivos, o histórico, as mensagens de commit, os títulos e descrições de PR e os comentários no GitHub. A `main` é protegida pelo ruleset "Proteção da main" (PR obrigatório, os seis jobs do CI verdes, sem force-push e sem exclusão); ao renomear um job do CI, atualize o ruleset, senão o merge trava.

**O que você não mostraria a um concorrente não entra no repositório**, nem em arquivo, nem em commit, nem em PR. Antes de escrever em `docs/`, `ROADMAP.md`, `CLAUDE.md`, numa mensagem de commit ou numa descrição de PR, faça três perguntas:

1. Eu mostraria isso a um concorrente?
2. Isso explica como o sistema funciona, ou conta o que a EloShop está planejando ou negociando?
3. Tem nome, documento ou contato de alguém real?

Se a resposta for "não", "planejando ou negociando" ou "sim", essa parte fica fora. O repositório guarda o técnico: como o sistema funciona e por quê, e as regras que já estão em vigor no site. Ficam fora: negociação com parceiros (SuperFrete, Mercado Pago), conversas e pareceres de advogado e contador, decisões comerciais em aberto, números e contatos da captação de artesãos e dados de pessoas reais. Esse conteúdo vai para documentos privados do Uriel no claude.ai ("Notas de negócio da EloShop" e o checklist de captação), que os agentes sem acesso a eles não alcançam: nesse caso, escreva só o resultado técnico e peça ao Uriel para registrar o resto. Assunto misto se divide: a conversa com a SuperFrete sobre o limite de etiquetas fica fora, e a tela que avisa o limite antes da compra entra em `docs/`. Na dúvida, pergunte ao Uriel antes de commitar.

**Desenho de algo ainda não implementado é plano**, mesmo escrito em linguagem técnica: fase futura, prazos ainda não aplicados, papéis previstos, fatiamento em PRs. ADR e `docs/` descrevem o que já está no código ou em vigor no site; o desenho fica no documento privado e entra no repositório junto com o PR que o implementa, escrito como funcionamento. Perguntas para advogado ou contador também ficam fora, mesmo sem a resposta.

**O push já publica**: a branch fica visível antes de qualquer PR. Ao pedir commit que toque `docs/`, `ROADMAP.md`, `CLAUDE.md` ou texto público (mensagem de commit, descrição de PR), mostre ao Uriel a resposta às três perguntas; mostre a descrição do PR antes de abri-lo. O pre-commit também procura termos de uma lista privada (`.git/info/sensitive-terms`, fora do git; ver `.githooks/README.md`) e para o commit se achar algum.

Testes e seeds usam só dados inventados. Senhas, tokens e chaves vivem nas variáveis da Railway ou no `credentials.yml.enc`, nunca em texto. Os commits deste projeto usam o e-mail `noreply` do GitHub, configurado no `git config` local.

## 64. Processo obrigatório para cada tarefa

Antes de implementar:

1. Entenda o requisito
2. Explore o código existente
3. Identifique arquivos relevantes
4. Identifique dependências
5. Analise riscos
6. Apresente um plano

Depois:

7. Implemente a menor solução correta
8. Escreva ou atualize testes
9. Execute os testes
10. Execute lint
11. Revise o diff
12. Procure regressões
13. Corrija problemas encontrados
14. Apresente o resumo

Não implemente funcionalidades adicionais não solicitadas.

## 65. Para tarefas complexas

Antes de alterar código significativo, apresente:

```text
Objetivo

Contexto

Arquivos envolvidos

Arquitetura proposta

Mudanças necessárias

Riscos

Testes necessários

Critérios de aceite
```

Depois da aprovação, implemente.

## 66. Code Review

Quando solicitado a revisar código, não faça alterações imediatamente.

Primeiro analise:

- bugs
- segurança
- concorrência
- transações
- N+1
- performance
- autorização
- idempotência
- consistência de estados
- testes
- duplicação
- complexidade
- abstrações desnecessárias

Classifique:

```text
CRITICAL
HIGH
MEDIUM
LOW
```

Explique o problema e a correção recomendada.

Somente implemente a correção após a análise.

## 67. Checklist antes de considerar uma feature pronta

```text
[ ] Requisito entendido
[ ] Arquitetura analisada
[ ] Código existente analisado
[ ] Banco revisado
[ ] Segurança revisada
[ ] Concorrência analisada
[ ] Testes escritos
[ ] Testes passando
[ ] Lint passando
[ ] N+1 verificado
[ ] Autorização verificada
[ ] Edge cases considerados
[ ] Diff revisado
[ ] Sem código não relacionado
[ ] Documentação atualizada quando necessário
```

## 68. Quando houver dúvida

Não adivinhe decisões importantes.

Apresente:

```text
Problema

Opção A
Prós
Contras

Opção B
Prós
Contras

Recomendação
```

E aguarde a decisão quando a escolha afetar arquitetura ou regras de negócio.

## 69. Decisões de produto

Claude Code pode recomendar uma solução técnica.

Claude Code não deve decidir sozinho regras comerciais como:

- política de cancelamento
- política de devolução
- prazo de produção
- política de estoque
- desconto máximo
- validade de cupons
- regras de frete
- comissão
- política de personalização
- política de peças únicas

Essas são decisões do negócio.

## 70. Regra de ouro

Sempre prefira:

```text
Rails Convention
+
Domínio explícito
+
Código simples
+
Testes
+
Segurança
```

a:

```text
Arquitetura complexa
+
Abstrações prematuras
+
Dependências desnecessárias
```

O objetivo não é produzir a maior quantidade de código.

O objetivo é construir um e-commerce confiável, simples de evoluir e adequado ao negócio de artesanato.
