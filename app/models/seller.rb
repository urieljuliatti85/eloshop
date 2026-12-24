class Seller < ApplicationRecord
  # Lista permitida (`only`), nunca `ignore`: a tabela tem tokens cifrados, CPF e
  # endereço, que não podem ir parar em `versions` se alguém criar uma coluna nova.
  has_paper_trail only: %i[name slug status approved_at showcased_at hidden_at mercado_pago_user_id mercado_pago_connected_at mercado_pago_live_mode]

  class VerificationRequired < StandardError; end

  PREVIEW_DISTRIBUTOR_SLUG = "previa-eloshop"
  # Armarinhos de exemplo para apresentação em produção (2026-11-08): só vitrine,
  # nunca compra (status pending, sem CPF nem usuário). Mesmos slugs do seed
  # local (db/seeds/armarinhos.rb).
  EXAMPLE_SLUGS = %w[armarinho-fios-e-cores armarinho-tecidos-e-estampas armarinho-aviamentos-criativos].freeze

  enum :status, {
    pending: "pending",
    approved: "approved",
    suspended: "suspended"
  }, default: "pending"

  # Ateliê vende as próprias peças; distribuidor vende insumos para artesãos
  # (ADR 007). O tipo é fixo depois do cadastro: quem quiser vender os dois
  # cria outro `User` e outro `Seller`. Regras que dependem do tipo perguntam
  # aqui, nunca com `if distributor?` espalhado.
  enum :kind, {
    atelier: "atelier",
    distributor: "distributor"
  }, default: "atelier", validate: true

  ORIGIN_ADDRESS_FIELDS = %i[
    origin_zip_code origin_street origin_number origin_neighborhood origin_city origin_state
  ].freeze

  # Tema da vitrine pública: logo, capa e uma mensagem de rodapé. Tudo
  # opcional — sem capa a vitrine usa a foto da peça mais recente.
  THEME_IMAGE_CONTENT_TYPES = %w[image/png image/jpeg image/webp].freeze
  THEME_IMAGE_MAX_BYTES = 5.megabytes
  FOOTER_TEXT_MAX_LENGTH = 300
  ABOUT_TEXT_MAX_LENGTH = 1000
  NOTICE_TEXT_MAX_LENGTH = 140

  # Opções visuais (paleta, fonte, layout, topo, fundo...): chaves de SellerTheme.
  validates :theme_palette, inclusion: { in: SellerTheme::PALETTES.keys }
  validates :theme_font, inclusion: { in: SellerTheme::FONTS.keys }
  validates :theme_layout, inclusion: { in: SellerTheme::LAYOUTS.keys }
  validates :theme_hero, inclusion: { in: SellerTheme::HEROES.keys }
  validates :theme_corners, inclusion: { in: SellerTheme::CORNERS.keys }
  validates :theme_card_style, inclusion: { in: SellerTheme::CARD_STYLES.keys }
  validates :theme_background, inclusion: { in: SellerTheme::BACKGROUNDS.keys }
  validates :theme_ornament, inclusion: { in: SellerTheme::ORNAMENTS.keys }
  validates :theme_image_ratio, inclusion: { in: SellerTheme::IMAGE_RATIOS.keys }
  validates :theme_heading_font, inclusion: { in: SellerTheme::HEADING_FONTS.keys }
  validate :theme_accent_color_readable
  validates :theme_sections, presence: true
  validate :theme_sections_known
  validates :about_text, length: { maximum: ABOUT_TEXT_MAX_LENGTH }
  validates :notice_text, length: { maximum: NOTICE_TEXT_MAX_LENGTH }
  validates :instagram_handle, format: { with: /\A[A-Za-z0-9._]{1,30}\z/, message: "é inválido" }, allow_nil: true
  validates :whatsapp_number, format: { with: /\A\d{10,13}\z/, message: "deve ter DDD e número (10 a 13 dígitos)" }, allow_nil: true
  before_validation :ensure_catalog_section

  has_one_attached :logo
  has_one_attached :cover_image
  has_one_attached :about_image

  has_many :users, dependent: :restrict_with_error
  has_many :seller_terms_acceptances, dependent: :restrict_with_error
  has_many :products, dependent: :restrict_with_error
  has_many :seller_orders, dependent: :restrict_with_error
  has_many :seller_reports, dependent: :destroy
  has_many :fraud_alerts, dependent: :destroy
  has_many :notifications, as: :recipient, dependent: :destroy
  has_many :category_suggestion_requests, dependent: :destroy

  # Ids de vendedores com uma aceitação registrada para a versão vigente dos
  # termos (`terms_accepted?` faz a mesma pergunta por vendedor, um a um —
  # aqui em uma query só, para filtrar/contar sem N+1). Usado pelo admin
  # (listagem e dashboard de artesãos).
  def self.accepted_current_terms_ids
    SellerTermsAcceptance.where(terms_version: SellerTerms.current_versions).select(:seller_id)
  end

  # Composto em Seller.publicly_listed, onde a visibilidade pública é decidida
  # (Product.publicly_visible, Product#available_for_purchase?) — esconder
  # não muda o status do vendedor, é um filtro à parte.
  scope :visible, -> { where(hidden_at: nil) }

  # Fonte única de "o ateliê aparece na loja?": aprovado, ou liberado na
  # vitrine pelo admin durante o pré-cadastro, sempre fora do escondido.
  # Aparecer não é vender: a compra continua exigindo `approved?` (ver
  # Product#purchase_blocker). Suspenso nunca aparece, e `suspend!` também
  # limpa a vitrine.
  #
  # Só ateliê: a vitrine artesanal (catálogo, busca, home, sitemap, API,
  # `/artesaos`, aviso de abertura das vendas) nunca mostra distribuidor por
  # omissão. Insumo tem vitrine própria (ADR 007, "Vitrine fail-closed").
  scope :publicly_listed, -> { atelier.merge(in_store) }

  # Distribuidores que aparecem na vitrine de insumos (/insumos e
  # /armarinhos, Fase 26), pela mesma regra do ateliê: aprovado, ou
  # pendente liberado pelo admin na vitrine do pré-cadastro (decisão do
  # Uriel, 2026-11-07), nunca escondido ou suspenso.
  scope :supply_listed, -> { distributor.merge(in_store) }

  # A regra comum aos dois tipos; quem lista é `publicly_listed` (peças) ou
  # `supply_listed` (insumos), que nunca se misturam.
  scope :in_store, -> { visible.where(status: :approved).or(visible.where(status: :pending).where.not(showcased_at: nil)) }

  # Nome livre para um novo ateliê? A unicidade é do slug, então "Ateliê da Ana"
  # e "atelie da ana" colidem. Devolve a sugestão mais próxima quando não é.
  def self.name_availability(name)
    base = name.to_s.strip.parameterize
    return { valid: false, available: false } if base.blank?

    taken = where("slug = :base OR slug LIKE :prefix", base: base, prefix: "#{sanitize_sql_like(base)}-%").pluck(:slug).to_set
    return { valid: true, available: true, slug: base } unless taken.include?(base)

    suffix = (2..).find { |n| taken.exclude?("#{base}-#{n}") }
    { valid: true, available: false, slug: base, suggestion: "#{name.to_s.strip} #{suffix}" }
  end

  before_validation :assign_slug, if: -> { slug.blank? && name.present? }

  validates :name, presence: true
  # Sem nome, o slug (derivado dele) também falta: o erro do nome já diz o
  # que corrigir, e repetir "URL do ateliê" confundia quem nem vê esse campo.
  validates :slug, presence: true, unless: -> { name.blank? }
  validates :slug, uniqueness: true
  validates :mercado_pago_user_id, uniqueness: true, allow_blank: true
  validates :footer_text, length: { maximum: FOOTER_TEXT_MAX_LENGTH }
  validate :theme_images_allowed
  # Só exigido na criação: vendedores cadastrados antes deste campo existir
  # não têm o dado, e bloquear todo update (approve!, connect_mercado_pago!
  # etc.) até eles preencherem derrubaria o painel para quem já opera.
  # Preenchimento fica disponível em "Dados do Ateliê", mas não é obrigatório.
  validates :owner_full_name, presence: true, on: :create
  # Único por tipo, não entre todos os vendedores (ADR 007): a artesã que abre
  # uma distribuidora usa o próprio CPF, e o antifraude continua valendo dentro
  # de cada tipo (ver `suspend!`).
  validates :cpf_hash, uniqueness: {
    scope: :kind,
    message: ->(seller, _data) { seller.distributor? ? "já está cadastrado para outro armarinho" : "já está cadastrado para outro ateliê" }
  }, allow_nil: true
  validate :kind_unchanged, on: :update

  # Opcional (ADR 007). Guardado normalizado; o formato alfanumérico de 2026
  # também vale (ver `Cnpj`).
  normalizes :cnpj, with: ->(cnpj) { Cnpj.normalize(cnpj).presence }
  validate :cnpj_must_be_valid, if: -> { cnpj.present? }

  before_validation :assign_cpf, if: -> { @cpf.present? }
  validates :cpf, presence: true, on: :create
  validate :cpf_must_be_valid, if: -> { @cpf.present? }

  # O CEP é guardado só com dígitos: o vendedor digita com traço ou sem, e o
  # cálculo de frete compara com o CEP de destino, que já chega assim.
  normalizes :footer_text, with: ->(text) { text.to_s.strip.presence }
  normalizes :about_text, with: ->(text) { text.to_s.strip.presence }
  normalizes :notice_text, with: ->(text) { text.to_s.squish.presence }
  normalizes :theme_accent_color, with: ->(color) { color.to_s.strip.downcase.presence }
  # Aceita "@loja", "loja" ou a URL do perfil: guarda só o usuário.
  normalizes :instagram_handle, with: ->(handle) { handle.to_s.strip.sub(%r{\A(https?://)?(www\.)?instagram\.com/}i, "").delete_prefix("@").chomp("/").presence }
  normalizes :whatsapp_number, with: ->(number) { number.to_s.gsub(/\D/, "").presence }
  normalizes :theme_sections, with: ->(sections) { Array(sections).map(&:to_s).reject(&:blank?).uniq }
  normalizes :origin_zip_code, with: ->(zip) { zip.to_s.gsub(/\D/, "").presence }

  # Endereço opcional enquanto o frete real não está ligado: os vendedores já
  # cadastrados não o têm, e exigi-lo agora invalidaria o catálogo deles. Mas
  # quem preenche precisa preencher inteiro — meio endereço não despacha nada.
  validates :origin_zip_code, format: { with: /\A\d{8}\z/, message: "deve ter 8 dígitos" }, allow_blank: true
  validates :origin_street, :origin_number, :origin_neighborhood, :origin_city, :origin_state,
    presence: true, if: :origin_address_started?
  validates :origin_zip_code, presence: true, if: :origin_address_started?
  validates :origin_state, length: { is: 2 }, allow_blank: true

  LAUNCH_FEE_PERIOD = 3.months

  # A comissão de lançamento conta dos 3 primeiros meses em que o vendedor
  # pode vender: a aprovação dele ou a abertura das vendas da plataforma, o
  # que vier por último. Aprovado durante o pré-cadastro não perde o prazo
  # esperando a abertura. Sem um dos dois, o prazo ainda não começou.
  def launch_fee_starts_at
    sales_opened_at = PlatformSetting.sales_opened_at
    [ approved_at, sales_opened_at ].max if approved_at.present? && sales_opened_at.present?
  end

  def launch_fee_ends_at
    starts_at = launch_fee_starts_at
    starts_at + LAUNCH_FEE_PERIOD if starts_at.present?
  end

  def launch_fee_active?(at: Time.current)
    ends_at = launch_fee_ends_at
    ends_at.present? && at < ends_at
  end

  # Taxa que vale para uma venda feita agora. O checkout grava o resultado no
  # `SellerOrder`, então mudar de faixa não altera pedidos já criados.
  def platform_fee_rate_bps(at: Time.current)
    launch_fee_active?(at: at) ? SellerOrder::LAUNCH_PLATFORM_FEE_RATE_BPS : SellerOrder::PLATFORM_FEE_RATE_BPS
  end

  def approve!(kyc_level_6_confirmed: false)
    unless approval_requirements_met? && kyc_level_6_confirmed
      raise VerificationRequired, approval_requirements_message
    end

    now = Time.current
    update!(status: :approved, approved_at: now, showcased_at: showcased_at || now)
  end

  # O que precisa estar pronto antes de o admin aprovar (além da confirmação
  # do KYC, que é dele): fonte única para `approve!` e para a tela do admin.
  # A SuperFrete entra só para quem ainda não foi aprovado — a regra não toca
  # `Product#purchase_blocker`, então quem já vende continua vendendo e uma
  # pane ou a chave da cotação desligada não param a loja.
  def approval_requirements_met?
    mercado_pago_connected? && approvable_account? && (superfrete_ready? || !superfrete_required?)
  end

  def approval_requirements_message
    if superfrete_required?
      "Conecte uma conta Mercado Pago de produção e a conta da SuperFrete, e confirme o KYC nível 6 antes da aprovação."
    else
      "Conecte uma conta Mercado Pago de produção e confirme o KYC nível 6 antes da aprovação."
    end
  end

  # Libera o vendedor pendente para aparecer na loja sem o Mercado Pago,
  # depois da revisão do admin. Aprovado já aparece (e esconder é `hide!`);
  # suspenso precisa ser reaprovado. Vale para os dois tipos (decisão do
  # Uriel, 2026-11-07): o ateliê na vitrine de peças, o distribuidor na de
  # insumos (`supply_listed`), que nunca se misturam.
  def showcase!
    raise VerificationRequired, "Só um vendedor pendente pode ser liberado na vitrine." unless pending?

    update!(showcased_at: showcased_at || Time.current)
  end

  def unshowcase!
    raise VerificationRequired, "Só um vendedor pendente pode ser retirado da vitrine." unless pending?

    update!(showcased_at: nil)
  end

  def showcased?
    showcased_at.present?
  end

  def publicly_listed?
    atelier? && in_store?
  end

  # O distribuidor aparece na vitrine de insumos? Par de `supply_listed`.
  def example?
    distributor? && EXAMPLE_SLUGS.include?(slug)
  end

  def supply_listed?
    distributor? && in_store?
  end

  def in_store?
    return false if suspended? || hidden?

    approved? || showcased?
  end

  # Exigir conta real é a regra em produção, onde aprovar um vendedor de teste
  # deixaria dinheiro de cliente sem destino. Em sandbox a mesma exigência
  # torna o ambiente de teste inaprovável por construção — e, como publicar
  # produto exige aprovação (`Product.publicly_visible`), deixa o sandbox sem
  # catálogo e portanto sem como exercitar o checkout. Foi exatamente o que
  # travou o ateliê de teste em 2026-09-09, depois de uma reconexão zerar uma
  # aprovação que era anterior à salvaguarda.
  #
  # Falha fechado: sem `MERCADO_PAGO_MARKETPLACE_SANDBOX` ligada, o
  # comportamento é o de produção. Nenhum ambiente afrouxa por omissão.
  def approvable_account?
    mercado_pago_real_account? || Marketplace::MercadoPagoOauth.sandbox?
  end

  # Suspender também desconecta o Mercado Pago para COBRAR: um pedido com
  # pagamento pendente antes da suspensão não pode mais ser autorizado
  # (Marketplace::MercadoPagoAccessToken recusa a cobrança de ateliê
  # desconectado ou suspenso). Os tokens, porém, ficam guardados cifrados:
  # no split 1:1 só o token do ateliê estorna um pagamento dele, e apagá-los
  # deixaria sem reembolso os compradores das vendas já feitas (decisão de
  # 2026-11-03). Saem quando o prazo de reembolso passa
  # (`purge_retained_mercado_pago_credentials!`).
  #
  # A suspensão vale para os dois tipos do mesmo CPF (ADR 007): o CPF é único
  # por tipo, e sem isso o ateliê suspenso continuaria vendendo como
  # distribuidor — ou o contrário. Vendedor sem CPF (cadastrado antes do campo)
  # não tem par. Devolve todos os vendedores suspensos agora, para quem chamou
  # avisar cada um.
  def suspend!
    transaction do
      suspend_self!
      others = same_owner_sellers.where.not(status: :suspended).lock.to_a
      others.each { |seller| seller.suspend_self! }
      [ self, *others ]
    end
  end

  # Os outros vendedores (do outro tipo) com o mesmo CPF.
  def same_owner_sellers
    return Seller.none if cpf_hash.blank?

    Seller.where(cpf_hash: cpf_hash).where.not(id: id)
  end

  # Sem validação de propósito: suspender é moderação e não pode depender de o
  # cadastro estar completo. Um endereço pela metade (ou o do par do outro
  # tipo) barrava a suspensão inteira com 422 e deixava vendendo quem o admin
  # queria parar (achado do QA, 2026-11-07). `save!` mantém callbacks e o
  # registro do paper_trail.
  def suspend_self!
    assign_attributes(
      status: :suspended,
      approved_at: nil,
      showcased_at: nil,
      **mercado_pago_disconnection_attributes
    )
    save!(validate: false)
  end
  protected :suspend_self!

  # Diferente de suspend!, esconder não é moderação nem penalidade — é uma
  # pausa reversível que o admin decide (ex.: vendedor pediu para não
  # aparecer temporariamente). Por isso não mexe em status nem desconecta o
  # Mercado Pago: o vendedor continua approved e pode ser reexibido a
  # qualquer momento sem passar por reconexão ou novo KYC.
  def hide!
    update!(hidden_at: Time.current)
  end

  def unhide!
    update!(hidden_at: nil)
  end

  # A página pública /artesaos/:slug só existe para ateliê que aparece na loja
  # (ver SellersController#show): pendente fora da vitrine responde 404, e
  # suspenso ou escondido têm uma página de "indisponível". O "Ver a loja" do
  # painel usa isto para não mandar o vendedor a um beco.
  def public_page_available?
    publicly_listed?
  end

  def hidden?
    hidden_at.present?
  end

  # Basta um campo preenchido para o endereço passar a ser cobrado inteiro.
  def origin_address_started?
    ORIGIN_ADDRESS_FIELDS.any? { |field| public_send(field).present? }
  end

  # Pronto para despachar: o cálculo de frete real vai exigir isso.
  def origin_address_complete?
    ORIGIN_ADDRESS_FIELDS.all? { |field| public_send(field).present? }
  end

  # Conta real, apta a receber dinheiro de verdade. `live_mode` sozinho não
  # responde isso: o Mercado Pago o devolve `true` até para TESTUSER, e foi
  # por isso que um vendedor de teste chegou a ser aprovado. A tag
  # `test_user` de /users/me é o que distingue.
  #
  # `nil` (consulta falhou, ou conexão anterior a esta verificação) conta
  # como "não sei", e não passa: aprovar sem certeza é o risco que a
  # salvaguarda existe para evitar.
  def mercado_pago_real_account?
    mercado_pago_live_mode? && mercado_pago_test_account == false
  end

  # Etapas para começar a vender, na ordem da página "Primeiros passos". É a
  # fonte única: a página e o cartão do painel inicial leem daqui, para os dois
  # nunca discordarem sobre o que já está pronto. `pix_key` é declaração do
  # vendedor (o Mercado Pago não permite consultar se há chave PIX).
  # A conexão com a SuperFrete é obrigatória (decisão do Uriel, 2026-11-04)
  # só onde a cotação externa está ligada: com a chave desligada não há como
  # conectar, e exigir travaria todo cadastro. A etapa entra e sai com ela.
  #
  # As etapas são por tipo de vendedor (ADR 007; revisão de arquitetura de
  # 2026-11-07): o distribuidor ainda não cadastra insumo (Fase 26, PR B) nem
  # conecta a SuperFrete (Fase 28), e uma etapa impossível deixava a lista
  # dele aberta para sempre, com efeito no painel, nas abas do celular, no
  # e-mail de aprovação e no admin. "Primeiro insumo" entrou com o cadastro de
  # insumos (Fase 26, PR B); "SuperFrete" entra com a Fase 28.
  def getting_started_steps
    steps = {
      address: origin_address_complete?,
      mercado_pago: mercado_pago_connected?,
      pix_key: pix_key_confirmed_at.present?
    }
    return steps.merge(product: products.exists?, approval: approved?) if distributor?

    steps[:superfrete] = superfrete_ready? if superfrete_required?
    steps.merge(product: products.exists?, approval: approved?)
  end

  # Pagos e ainda não despachados: o mesmo `:preparing` da linha do tempo do
  # pedido. É o "preparar e enviar" do painel inicial e da aba Pedidos.
  def seller_orders_to_prepare
    seller_orders.where(status: %w[confirmed partially_refunded]).joins(:shipment).merge(Shipment.pending)
  end

  # As mesmas etapas como o painel do artesão as cobra (bloco do painel
  # inicial e abas do celular): conta do Mercado Pago conectada mas não
  # aceita conta como pendente, porque é ela que o artesão precisa corrigir.
  def setup_steps
    steps = getting_started_steps
    steps[:mercado_pago] = false if mercado_pago_account_state == :not_accepted
    steps
  end

  # Conectado para cobrar: tem tokens e não desconectou nem foi suspenso.
  def mercado_pago_connected?
    mercado_pago_disconnected_at.nil? && mercado_pago_refund_credentials?
  end

  # Tem os tokens, conectado ou não. Basta para estornar e consultar pagamentos
  # já feitos: depois de desconectar ou ser suspenso, o ateliê não recebe
  # cobranças novas, mas o comprador de uma venda anterior ainda precisa
  # conseguir o reembolso.
  def mercado_pago_refund_credentials?
    mercado_pago_user_id.present? &&
      mercado_pago_access_token_ciphertext.present? &&
      mercado_pago_refresh_token_ciphertext.present?
  end

  # O Mercado Pago só reembolsa até 180 dias depois da aprovação; o dia a mais
  # cobre a diferença entre a criação do pedido e a aprovação do pagamento.
  MERCADO_PAGO_REFUND_RETENTION = 181.days

  # Apaga os tokens guardados só para estorno quando não há mais venda que o
  # Mercado Pago aceite reembolsar, nem reembolso esperando resposta. Ateliê
  # conectado nunca é afetado.
  def purge_retained_mercado_pago_credentials!(now: Time.current)
    with_lock do
      next false unless retained_mercado_pago_credentials_expired?(now)

      update!(
        mercado_pago_user_id: nil,
        mercado_pago_access_token_ciphertext: nil,
        mercado_pago_refresh_token_ciphertext: nil,
        mercado_pago_token_expires_at: nil
      )
    end
  end

  # Renovação do token. Conectado, é a mesma gravação da conexão. Desconectado
  # (token guardado só para estorno), troca só os tokens: renovar não pode
  # reconectar o ateliê para cobrar.
  def renew_mercado_pago_tokens!(credentials)
    return connect_mercado_pago!(credentials) if mercado_pago_disconnected_at.nil?

    update!(
      mercado_pago_access_token_ciphertext: encrypt_credential(credentials.access_token, salt: CREDENTIAL_ENCRYPTION_SALT_MERCADO_PAGO),
      mercado_pago_refresh_token_ciphertext: encrypt_credential(credentials.refresh_token, salt: CREDENTIAL_ENCRYPTION_SALT_MERCADO_PAGO),
      mercado_pago_token_expires_at: credentials.expires_at
    )
  end

  # `mercado_pago_connected?` só diz que há tokens: serve ao gateway e ao
  # OAuth, que precisam do token, mas não diz se a conta pode ser aprovada. O
  # painel usa este estado, que reaproveita `approvable_account?` (a mesma
  # regra de `approve!` e do botão do admin) para não mostrar "conectado" a
  # quem o admin não consegue aprovar — conta de teste em produção, ou
  # conexão anterior à verificação de origem (`test_account` nil).
  def mercado_pago_account_state
    return :not_connected unless mercado_pago_connected?

    approvable_account? ? :ready : :not_accepted
  end

  # Em que ponto da entrada o vendedor está, para o admin ver de relance quem
  # travou. Derivada do estado atual, sem coluna própria: não há como ficar
  # desatualizada em relação à conexão, à aprovação e aos pedidos.
  ONBOARDING_STAGES = %i[
    suspended awaiting_mercado_pago account_not_accepted awaiting_approval
    awaiting_first_product awaiting_first_sale selling
  ].freeze

  def onboarding_stage
    return :suspended if suspended?
    return :awaiting_mercado_pago unless mercado_pago_connected?
    return :account_not_accepted unless approvable_account?
    return :awaiting_approval unless approved?
    return :awaiting_first_product unless products.exists?
    return :awaiting_first_sale unless seller_orders.where.not(status: %w[pending cancelled]).exists?

    :selling
  end

  def connect_mercado_pago!(credentials)
    connection_attributes = {
      mercado_pago_user_id: credentials.user_id,
      mercado_pago_access_token_ciphertext: encrypt_credential(credentials.access_token, salt: CREDENTIAL_ENCRYPTION_SALT_MERCADO_PAGO),
      mercado_pago_refresh_token_ciphertext: encrypt_credential(credentials.refresh_token, salt: CREDENTIAL_ENCRYPTION_SALT_MERCADO_PAGO),
      mercado_pago_token_expires_at: credentials.expires_at,
      mercado_pago_connected_at: Time.current,
      mercado_pago_disconnected_at: nil,
      mercado_pago_live_mode: credentials.live_mode,
      mercado_pago_test_account: credentials.test_account,
      mercado_pago_public_key: credentials.public_key
    }
    if mercado_pago_user_id != credentials.user_id
      connection_attributes.merge!(status: :pending, approved_at: nil)
    end

    update!(connection_attributes)
  end

  # Volta para `pending`, mas não mexe em `showcased_at`: o ateliê continua
  # na loja e só para de vender até reconectar e ser reaprovado.
  # Os tokens ficam guardados só para estorno (ver `suspend!`).
  def disconnect_mercado_pago!
    update!(status: :pending, approved_at: nil, **mercado_pago_disconnection_attributes)
  end

  # Cartão de crédito (Fase 24) exige a Public Key do vendedor no front; sem
  # ela — vendedor conectado antes desta fase, por exemplo — a UI de cartão
  # não é oferecida, mas PIX continua funcionando normalmente.
  def mercado_pago_card_payments_available?
    mercado_pago_connected? && mercado_pago_public_key.present?
  end

  def mercado_pago_access_token
    decrypt_credential(mercado_pago_access_token_ciphertext, salt: CREDENTIAL_ENCRYPTION_SALT_MERCADO_PAGO)
  end

  def mercado_pago_refresh_token
    decrypt_credential(mercado_pago_refresh_token_ciphertext, salt: CREDENTIAL_ENCRYPTION_SALT_MERCADO_PAGO)
  end

  # Frete via SuperFrete (ADR 005, segundo provedor). O token não expira nem
  # tem refresh, e dá acesso à carteira que paga as etiquetas: fica cifrado e
  # nunca sai daqui em texto puro fora do provider. A conta (id e e-mail) vem
  # de `GET /api/v0/user` e é o que o painel mostra ao ateliê.
  def superfrete_connected?
    superfrete_access_token_ciphertext.present?
  end

  # A conexão guarda o ambiente em que foi feita, e a cotação segue esse
  # registro. Se a instalação trocar de ambiente (por exemplo, de sandbox
  # para produção), um token antigo de teste cotaria preço de teste num
  # pedido real: só vale cotar quando os dois batem — senão, reconectar.
  def superfrete_environment_current?
    superfrete_connected? && superfrete_sandbox? == Marketplace::SuperfreteOauth.sandbox?
  end

  # Pronta para cotar: conectada no ambiente configurado e sem 401 desde a
  # conexão. É o "conectado" que a etapa, a aprovação e a cotação usam.
  def superfrete_ready?
    superfrete_environment_current? && superfrete_revoked_at.nil?
  end

  # A conexão só é exigida onde é possível fazê-la (chave da cotação ligada),
  # e só do ateliê: o distribuidor ainda não tem como conectar a SuperFrete
  # (o frete dele é a Fase 28, ADR 007), e exigi-la deixava o distribuidor
  # sem aprovação possível (achado do QA, 2026-11-07). Nenhum distribuidor
  # vende antes da Fase 28, então não exigir aqui não abre venda sem frete.
  def superfrete_required?
    atelier? && Shipping::Providers.enabled?
  end

  # O token não expira: um 401 é a integração removida do lado da SuperFrete.
  # Só revoga se o token que levou o 401 ainda for o gravado: uma cotação com
  # o token antigo pode responder depois de o ateliê reconectar, e esse 401
  # atrasado não pode derrubar a conexão nova (achado do QA, 2026-11-04). Por
  # isso o UPDATE é condicionado ao ciphertext, no banco, e não à cópia em
  # memória — que pode estar desatualizada no meio da cotação.
  def mark_superfrete_revoked!
    now = Time.current
    revoked = self.class.where(id: id, superfrete_access_token_ciphertext: superfrete_access_token_ciphertext, superfrete_revoked_at: nil)
      .update_all(superfrete_revoked_at: now)
    return false if revoked.zero?

    self.superfrete_revoked_at = now
    clear_attribute_changes([ :superfrete_revoked_at ])
    true
  end

  def connect_superfrete!(access_token:, account:, sandbox: false)
    update!(
      superfrete_access_token_ciphertext: encrypt_credential(access_token, salt: CREDENTIAL_ENCRYPTION_SALT_SUPERFRETE),
      superfrete_account_id: account.id,
      superfrete_account_email: account.email,
      superfrete_connected_at: Time.current,
      superfrete_sandbox: sandbox,
      superfrete_revoked_at: nil
    )
  end

  def disconnect_superfrete!
    update!(SUPERFRETE_DISCONNECTED)
  end

  # `state` do OAuth da SuperFrete. O retorno é um GET feito pelo servidor
  # dela, sem a sessão do ateliê, então quem liga o retorno ao ateliê é este
  # valor: imprevisível, só o digest fica gravado, vale uma vez e por
  # SUPERFRETE_OAUTH_STATE_TTL. Sem ele, qualquer um poderia gravar um token
  # (e uma carteira) num ateliê alheio. `update_columns` porque é dado
  # transitório do fluxo — não passa por validação nem vira versão.
  SUPERFRETE_OAUTH_STATE_TTL = 10.minutes

  def issue_superfrete_oauth_state!
    state = SecureRandom.urlsafe_base64(32)
    update_columns(superfrete_oauth_state_digest: Digest::SHA256.hexdigest(state), superfrete_oauth_state_issued_at: Time.current)
    state
  end

  def discard_superfrete_oauth_state!
    update_columns(superfrete_oauth_state_digest: nil, superfrete_oauth_state_issued_at: nil)
  end

  # O ateliê dono do `state`, consumindo-o, ou nil (com o motivo, para o
  # log). O consumo é um UPDATE condicionado ao digest: dois retornos
  # simultâneos com o mesmo `state` não conectam duas vezes. Expirado também
  # é consumido.
  def self.claim_superfrete_oauth_state(state)
    return [ nil, "state_missing" ] if state.blank?

    digest = Digest::SHA256.hexdigest(state.to_s)
    seller = find_by(superfrete_oauth_state_digest: digest)
    return [ nil, "state_unknown" ] unless seller

    claimed = where(id: seller.id, superfrete_oauth_state_digest: digest)
      .update_all(superfrete_oauth_state_digest: nil, superfrete_oauth_state_issued_at: nil)
    return [ nil, "state_already_used" ] unless claimed == 1
    return [ nil, "state_expired" ] if seller.superfrete_oauth_state_issued_at.blank? ||
      seller.superfrete_oauth_state_issued_at < SUPERFRETE_OAUTH_STATE_TTL.ago

    [ seller, nil ]
  end

  def superfrete_access_token
    decrypt_credential(superfrete_access_token_ciphertext, salt: CREDENTIAL_ENCRYPTION_SALT_SUPERFRETE)
  end

  # Webhook de rastreio (ShippingLabels::Webhook). O `secret_token` assina as
  # notificações e só aparece na criação: fica cifrado como o token.
  def superfrete_webhook_registered?
    superfrete_webhook_key.present? && superfrete_webhook_secret_ciphertext.present?
  end

  def superfrete_webhook_secret
    decrypt_credential(superfrete_webhook_secret_ciphertext, salt: CREDENTIAL_ENCRYPTION_SALT_SUPERFRETE_WEBHOOK)
  end

  # `update_columns`: dado da integração, sem validação do cadastro do ateliê
  # (um ateliê com cadastro incompleto continua recebendo o rastreio).
  def store_superfrete_webhook!(id:, key:, secret:)
    update_columns(
      superfrete_webhook_id: id,
      superfrete_webhook_key: key,
      superfrete_webhook_secret_ciphertext: encrypt_credential(secret, salt: CREDENTIAL_ENCRYPTION_SALT_SUPERFRETE_WEBHOOK)
    )
  end

  # CPF nunca é lido de volta em texto plano fora do cadastro (write-only na
  # prática): o dígito é guardado cifrado, e a checagem de duplicidade usa um
  # hash determinístico à parte, já que o ciphertext (IV aleatório) muda a
  # cada gravação e não serve para comparação de unicidade.
  attr_reader :cpf

  def cpf=(value)
    @cpf = Cpf.digits(value)
  end

  # Exibição apenas: "***.***.***-35". O CPF completo nunca volta para a
  # tela — só os dois últimos dígitos, suficientes para o vendedor reconhecer
  # o próprio cadastro sem reexpor o documento inteiro.
  def masked_cpf
    Cpf.mask(decrypted_cpf)
  end

  # CPF completo formatado, só para telas administrativas (o admin da
  # plataforma precisa do documento íntegro para fins de aprovação/KYC).
  # Em qualquer outro lugar — inclusive o próprio painel do vendedor — use
  # `masked_cpf`.
  def cpf_for_admin
    digits = decrypted_cpf
    return nil if digits.blank?

    self.class.format_cpf(digits)
  end

  # "12345678909" → "123.456.789-09", e progressivo para o que ainda está
  # incompleto ("1234" → "123.4"), igual à máscara do cadastro
  # (cpf_input_controller.js). Mais de 11 dígitos volta sem máscara, para a
  # tela de erro mostrar o que foi digitado em vez de cortar em silêncio.
  def self.format_cpf(value)
    Cpf.format(value)
  end

  def to_param
    slug
  end

  def terms_accepted?
    SellerTermsAcceptance.exists?(seller: self, terms_version: SellerTerms.version(kind))
  end

  def latest_terms_acceptance
    seller_terms_acceptances.order(accepted_at: :desc).first
  end

  # As peças da vitrine pública (e da pré-visualização do tema), já com o que
  # os cards usam carregado. preload, e não includes: a capa arrasta as
  # tabelas do Active Storage e o plano estourava o jit_above_cost no
  # catálogo (ver Fase 17). `personalization_options` entra porque o card
  # pergunta se a peça aceita compra rápida e isso era 1 query por card.
  # Ateliês com página feita à mão (slug → pasta em sellers/custom). Entra no
  # deploy, não no banco: o ateliê não edita esse layout.
  CUSTOM_PAGES = { "a-provocativa" => "a_provocativa", "atelie-da-helu" => "atelie_da_helu",
                   "atelie-da-sandrinha" => "atelie_da_sandrinha",
                   "atelie-isabel-andreassa" => "atelie_isabel_andreassa" }.freeze

  def custom_page
    CUSTOM_PAGES[slug]
  end

  # Páginas por categoria do ateliê com página própria: um ERB em
  # sellers/custom/<pasta>/categorias/ por slug (hífen vira sublinhado no
  # arquivo). A lista é a única fonte da rota, do sitemap e do ItemList da
  # página do ateliê; slug fora dela é 404.
  CUSTOM_CATEGORY_PAGES = { "a_provocativa" => %w[canecas-personalizadas] }.freeze

  def custom_category_pages
    CUSTOM_CATEGORY_PAGES.fetch(custom_page, [])
  end

  # Páginas próprias cujo ateliê vende por orçamento (WhatsApp): o preço não
  # aparece e a peça não entra no carrinho. As demais vendem pelo checkout.
  # shortcut: lista fixa no código, upgrade para coluna se o ateliê precisar mudar isso sozinho.
  QUOTE_ONLY_PAGES = %w[a_provocativa atelie_da_sandrinha atelie_isabel_andreassa].freeze

  def quote_only?
    custom_page.in?(QUOTE_ONLY_PAGES)
  end

  def storefront_products
    products.publicly_visible
      .order(created_at: :desc)
      .preload(:seller, :product_variants, :personalization_options, category: :parent)
      .preload_main_image
      .load
  end

  private

  CREDENTIAL_ENCRYPTION_SALT_MERCADO_PAGO = "seller-mercado-pago-oauth".freeze
  CREDENTIAL_ENCRYPTION_SALT_SUPERFRETE = "seller-superfrete-oauth".freeze
  CREDENTIAL_ENCRYPTION_SALT_SUPERFRETE_WEBHOOK = "seller-superfrete-webhook".freeze

  SUPERFRETE_DISCONNECTED = {
    superfrete_access_token_ciphertext: nil,
    superfrete_account_id: nil,
    superfrete_account_email: nil,
    superfrete_connected_at: nil,
    superfrete_sandbox: false,
    superfrete_revoked_at: nil,
    superfrete_webhook_id: nil,
    superfrete_webhook_key: nil,
    superfrete_webhook_secret_ciphertext: nil
  }.freeze
  CREDENTIAL_ENCRYPTION_SALT_CPF = "seller-owner-cpf".freeze

  # Para de cobrar e esconde o cartão, mas guarda conta e tokens (cifrados)
  # para estornar vendas já feitas. `mercado_pago_token_expires_at` também
  # fica: é dele que a renovação depende.
  def mercado_pago_disconnection_attributes
    {
      mercado_pago_disconnected_at: mercado_pago_disconnected_at || Time.current,
      mercado_pago_connected_at: nil,
      mercado_pago_live_mode: false,
      mercado_pago_test_account: nil,
      mercado_pago_public_key: nil
    }
  end

  # Venda que o Mercado Pago ainda aceita reembolsar: pedido pago (ou já
  # parcialmente reembolsado) criado dentro do prazo.
  def retained_mercado_pago_credentials_expired?(now)
    mercado_pago_disconnected_at.present? &&
      mercado_pago_refund_credentials? &&
      !refundable_sales_since?(now - MERCADO_PAGO_REFUND_RETENTION) &&
      !PaymentRefund.processing.joins(payment: { order: :seller_orders }).where(seller_orders: { seller_id: id }).exists?
  end

  def refundable_sales_since?(cutoff)
    seller_orders.where(status: %w[confirmed partially_refunded]).where(created_at: cutoff..).exists?
  end

  def assign_cpf
    self.cpf_ciphertext = encrypt_credential(cpf, salt: CREDENTIAL_ENCRYPTION_SALT_CPF)
    self.cpf_hash = Digest::SHA256.hexdigest(cpf)
  end

  # Dígitos verificadores e sequência repetida: ver `Cpf.valid?`.
  def kind_unchanged
    errors.add(:kind, "não pode ser alterado depois do cadastro") if will_save_change_to_kind?
  end

  def cnpj_must_be_valid
    errors.add(:cnpj, "é inválido") unless Cnpj.valid?(cnpj)
  end

  def cpf_must_be_valid
    return errors.add(:cpf, "deve ter 11 dígitos") unless cpf.match?(/\A\d{11}\z/)
    errors.add(:cpf, "é inválido") unless Cpf.valid?(cpf)
  end

  def decrypted_cpf
    decrypt_credential(cpf_ciphertext, salt: CREDENTIAL_ENCRYPTION_SALT_CPF)
  end

  def credential_encryptor(salt:)
    key = Rails.application.key_generator.generate_key(salt, ActiveSupport::MessageEncryptor.key_len)
    ActiveSupport::MessageEncryptor.new(key, cipher: "aes-256-gcm", serializer: JSON)
  end

  def encrypt_credential(value, salt:)
    credential_encryptor(salt: salt).encrypt_and_sign(value)
  end

  def decrypt_credential(ciphertext, salt:)
    credential_encryptor(salt: salt).decrypt_and_verify(ciphertext) if ciphertext.present?
  end

  def assign_slug
    self.slug = name.parameterize
  end

  # Sem o catálogo a vitrine não tem sentido; mantê-lo aqui evita que um
  # formulário adulterado (ou lista vazia) esconda as peças.
  def ensure_catalog_section
    self.theme_sections = theme_sections + [ "catalog" ] unless theme_sections.include?("catalog")
  end

  def theme_sections_known
    unknown = theme_sections - SellerTheme::SECTIONS.keys
    errors.add(:theme_sections, "tem seção desconhecida") if unknown.any?
  end

  def theme_accent_color_readable
    return if theme_accent_color.blank?

    if !theme_accent_color.match?(SellerTheme::HEX_COLOR)
      errors.add(:theme_accent_color, "deve ser uma cor no formato #rrggbb")
    elsif SellerTheme.contrast_ratio(theme_accent_color) < SellerTheme::MIN_ACCENT_CONTRAST
      errors.add(:theme_accent_color, "é clara demais: o texto sobre ela ficaria difícil de ler. Escolha uma cor mais escura")
    end
  end

  def theme_images_allowed
    %i[logo cover_image about_image].each do |name|
      image = public_send(name)
      next unless image.attached?

      errors.add(name, "deve ser um arquivo PNG, JPEG ou WEBP") unless THEME_IMAGE_CONTENT_TYPES.include?(image.content_type)
      errors.add(name, "deve ter no máximo 5MB") if image.byte_size > THEME_IMAGE_MAX_BYTES
    end
  end
end
