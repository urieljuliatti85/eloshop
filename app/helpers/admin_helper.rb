module AdminHelper
  # Como o admin chama o vendedor, conforme o tipo (ADR 007): "artesão" ou
  # "armarinho" (o distribuidor de insumos). Uma fonte só para a ficha, os avisos e os e-mails ao admin.
  def seller_kind_noun(seller)
    seller.distributor? ? "armarinho" : "artesão"
  end

  ADMIN_STATUS_LABELS = {
    "pending" => "Pendente", "confirmed" => "Confirmado", "processing" => "Em produção",
    "ready_to_ship" => "Pronto para envio", "shipped" => "Enviado", "delivered" => "Entregue",
    "cancelled" => "Cancelado", "refunded" => "Reembolsado", "partially_refunded" => "Reembolso parcial", "paid" => "Pago",
    "authorized" => "Autorizado", "failed" => "Falhou", "active" => "Ativo",
    "inactive" => "Inativo", "draft" => "Rascunho", "sold_out" => "Esgotado",
    "discontinued" => "Descontinuado", "approved" => "Aprovado", "rejected" => "Rejeitada",
    "suspended" => "Suspenso", "reviewing" => "Em análise", "resolved" => "Resolvida",
    "dismissed" => "Arquivada", "hidden" => "Escondida", "visible" => "Exibida",
    "returned" => "Devolvido"
  }.freeze

  ADMIN_STATUS_TONES = {
    "return_request" => "admin-badge--warning", "overdue" => "admin-badge--danger",
    "pending" => "admin-badge--warning", "authorized" => "admin-badge--warning",
    "draft" => "admin-badge--neutral", "confirmed" => "admin-badge--success",
    "paid" => "admin-badge--success", "delivered" => "admin-badge--success",
    "active" => "admin-badge--success", "approved" => "admin-badge--success",
    "processing" => "admin-badge--info", "ready_to_ship" => "admin-badge--info",
    "shipped" => "admin-badge--info", "cancelled" => "admin-badge--danger",
    "refunded" => "admin-badge--danger", "partially_refunded" => "admin-badge--warning", "failed" => "admin-badge--danger",
    "sold_out" => "admin-badge--danger", "discontinued" => "admin-badge--danger",
    "rejected" => "admin-badge--danger", "suspended" => "admin-badge--danger",
    "inactive" => "admin-badge--neutral", "reviewing" => "admin-badge--info",
    "resolved" => "admin-badge--success", "dismissed" => "admin-badge--neutral",
    "hidden" => "admin-badge--warning", "visible" => "admin-badge--success",
    "returned" => "admin-badge--danger"
  }.freeze

  ONBOARDING_STAGE_LABELS = {
    suspended: "Suspenso",
    awaiting_mercado_pago: "Falta conectar o Mercado Pago",
    account_not_accepted: "Conta Mercado Pago não aceita",
    awaiting_approval: "Aguardando sua aprovação",
    awaiting_first_product: "Aprovado, sem produto",
    awaiting_first_sale: "Aguardando a 1ª venda",
    selling: "Vendendo"
  }.freeze

  ONBOARDING_STAGE_TONES = {
    suspended: "admin-badge--danger",
    awaiting_mercado_pago: "admin-badge--warning",
    account_not_accepted: "admin-badge--danger",
    awaiting_approval: "admin-badge--info",
    awaiting_first_product: "admin-badge--warning",
    awaiting_first_sale: "admin-badge--neutral",
    selling: "admin-badge--success"
  }.freeze

  def seller_onboarding_badge(seller)
    stage = seller.onboarding_stage
    tag.span(ONBOARDING_STAGE_LABELS.fetch(stage), class: "admin-badge #{ONBOARDING_STAGE_TONES.fetch(stage)}")
  end

  # No celular a lateral se divide em três, sem repetir área: as abas do
  # rodapé (layouts/_admin_mobile_tabs, o trabalho do dia), as abas do topo
  # (layouts/_admin_nav) e o menu "Mais" do topo, com o resto.
  ADMIN_MOBILE_TAB_KEYS = %i[dashboard orders sellers products].freeze
  ADMIN_MOBILE_TOP_KEYS = %i[financials customers reviews fraud_alerts].freeze

  # Fonte única das áreas do admin: a lateral (desktop) lê a lista inteira, e
  # no celular as abas do rodapé, as do topo e o "Mais" a dividem por `key`.
  # `controllers` decide qual área fica ativa na página atual.
  def admin_nav_items(except: [])
    items = [
      { key: :dashboard, label: "Dashboard", path: admin_root_path, icon: :dashboard, controllers: %w[dashboard] },
      { key: :analytics, label: "Analytics", path: admin_analytics_path, icon: :analytics, controllers: %w[analytics] },
      { key: :observability, label: "Observabilidade", path: admin_observability_path, icon: :observability, controllers: %w[observability] },
      { key: :financials, label: "Financials", path: admin_financials_path, icon: :financials, controllers: %w[financials] },
      { key: :products, label: "Produtos", path: admin_products_path, icon: :products, controllers: %w[products product_variants personalization_options product_images] },
      # A lista reúne os dois tipos de vendedor (ADR 007); o rodapé do celular
      # usa `short_label`, porque o nome inteiro não cabe ao lado das outras abas.
      { key: :sellers, label: "Artesãos e Armarinhos", short_label: "Vendedores", path: admin_sellers_path, icon: :customers, controllers: %w[sellers] },
      { key: :orders, label: "Pedidos", path: admin_orders_path, icon: :orders, controllers: %w[orders] },
      { key: :return_requests, label: "Solicitações", path: admin_return_requests_path, icon: :orders, controllers: %w[return_requests] },
      { key: :pre_registrations, label: "Pré-cadastro", path: admin_pre_registrations_path, icon: :customers, controllers: %w[pre_registrations] },
      { key: :customers, label: "Clientes", path: admin_customers_path, icon: :customers, controllers: %w[customers] },
      { key: :admins, label: "Administradores", path: admin_admins_path, icon: :customers, controllers: %w[admins] },
      { key: :categories, label: "Categorias", path: admin_categories_path, icon: :categories, controllers: %w[categories] },
      { key: :coupons, label: "Cupons", path: admin_coupons_path, icon: :coupons, controllers: %w[coupons] },
      { key: :reviews, label: "Avaliações", path: admin_reviews_path, icon: :reviews, controllers: %w[reviews] },
      { key: :seller_reports, label: "Denúncias", path: admin_seller_reports_path, icon: :reviews, controllers: %w[seller_reports] },
      { key: :fraud_alerts, label: "Fraudes", path: admin_fraud_alerts_path, icon: :shield, controllers: %w[fraud_alerts] },
      { key: :audit_logs, label: "Auditoria", path: admin_audit_logs_path, icon: :reviews, controllers: %w[audit_logs] },
      { key: :api_clients, label: "Clientes de API", path: admin_api_clients_path, icon: :categories, controllers: %w[api_clients] },
      { key: :mercado_pago_test_accounts, label: "Contas de teste MP", path: admin_mercado_pago_test_accounts_path, icon: :categories, controllers: %w[mercado_pago_test_accounts] }
    ]
    items.reject { |item| except.include?(item[:key]) }
  end

  # Áreas na ordem das `keys` (as abas do celular seguem a ordem da constante,
  # não a da lateral).
  def admin_nav_items_for(keys)
    admin_nav_items.select { |item| keys.include?(item[:key]) }.sort_by { |item| keys.index(item[:key]) }
  end

  def admin_nav_links
    safe_join(admin_nav_items.map { |item| admin_nav_link(item[:label], item[:path], icon: item[:icon], controllers: item[:controllers]) })
  end

  def admin_nav_active?(controllers)
    Array(controllers).include?(controller_name)
  end

  def admin_nav_link(label, path, icon:, controllers:)
    active = admin_nav_active?(controllers)
    classes = [ "admin-nav-link", ("admin-nav-link--active" if active) ].compact.join(" ")

    link_to path, class: classes, aria: { current: ("page" if active) } do
      safe_join([ admin_icon(icon), tag.span(label) ])
    end
  end

  def admin_status_badge(status, label: nil)
    value = status.to_s
    text = label || ADMIN_STATUS_LABELS.fetch(value, value.humanize)
    tag.span(text, class: "admin-badge #{ADMIN_STATUS_TONES.fetch(value, 'admin-badge--neutral')}")
  end

  # Cabeçalho de coluna clicável para ordenar uma listagem paginada. `key` é
  # o valor de `params[:sort]` que o controller espera; clicar alterna
  # asc/desc quando já é a coluna ativa, e usa `desc` como ponto de partida
  # ao trocar de coluna (mais recente/maior primeiro é o padrão mais útil).
  def admin_sort_header(label, key)
    active = params[:sort] == key
    current_direction = active ? params[:direction].presence || "desc" : nil
    next_direction = current_direction == "asc" ? "desc" : "asc"
    arrow = active ? (current_direction == "asc" ? "▲" : "▼") : nil

    link_to url_for(request.query_parameters.merge(sort: key, direction: next_direction, page: nil)),
      class: "inline-flex items-center gap-1 #{'font-semibold text-slate-900' if active}" do
      safe_join([ label, (tag.span(arrow, class: "text-xs", "aria-hidden": "true") if arrow) ].compact)
    end
  end

  def admin_inventory_item_label(item)
    return item.name unless item.is_a?(ProductVariant)

    "#{item.product.name} — #{item.to_label}"
  end

  def admin_inventory_item_path(item)
    admin_product_path(item.is_a?(ProductVariant) ? item.product : item)
  end

  def admin_icon(name, class_name: "size-5")
    paths = case name.to_sym
    when :dashboard
      [ tag.path(d: "M4 13h6V4H4v9Zm10 7h6v-9h-6v9ZM4 20h6v-3H4v3Zm10-13h6V4h-6v3Z") ]
    when :products
      [ tag.path(d: "m12 3 8 4.5v9L12 21l-8-4.5v-9L12 3Z"), tag.path(d: "m4.5 7.8 7.5 4.3 7.5-4.3M12 12v9") ]
    when :orders
      [ tag.path(d: "M6 3h12a2 2 0 0 1 2 2v16l-3-2-3 2-3-2-3 2-3-2 3-2V5a2 2 0 0 1 2-2Z"), tag.path(d: "M8 8h8M8 12h8M8 16h5") ]
    when :financials
      [ tag.rect(x: "3", y: "5", width: "18", height: "14", rx: "2"), tag.path(d: "M3 10h18M16 15h2") ]
    when :analytics
      [ tag.path(d: "M4 20V10M10 20V4M16 20v-7M22 20H2") ]
    when :observability
      [ tag.path(d: "M3 12h4l3 8 4-16 3 8h4") ]
    when :customers
      [ tag.path(d: "M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"), tag.circle(cx: "9", cy: "7", r: "4"), tag.path(d: "M22 21v-2a4 4 0 0 0-3-3.87M16 3.13a4 4 0 0 1 0 7.75") ]
    when :categories
      [ tag.rect(x: "3", y: "3", width: "7", height: "7", rx: "1"), tag.rect(x: "14", y: "3", width: "7", height: "7", rx: "1"), tag.rect(x: "3", y: "14", width: "7", height: "7", rx: "1"), tag.rect(x: "14", y: "14", width: "7", height: "7", rx: "1") ]
    when :coupons
      [ tag.path(d: "M21 12a3 3 0 0 0-3-3V4H6v5a3 3 0 0 0 0 6v5h12v-5a3 3 0 0 0 3-3Z"), tag.path(d: "M9 9h.01M15 15h.01M15 9l-6 6") ]
    when :reviews
      [ tag.path(d: "m12 3 2.8 5.7 6.2.9-4.5 4.4 1.1 6.2-5.6-3-5.6 3 1.1-6.2L3 9.6l6.2-.9L12 3Z") ]
    when :notifications
      [ tag.path(d: "M6 8a6 6 0 1 1 12 0c0 4 1.5 5.5 1.5 5.5h-15S6 12 6 8Z"), tag.path(d: "M9.5 16a2.5 2.5 0 0 0 5 0") ]
    when :shield
      [ tag.path(d: "M12 3 5 6v5c0 4.4 3 8.3 7 10 4-1.7 7-5.6 7-10V6l-7-3Z"), tag.path(d: "M12 8v4M12 15.5h.01") ]
    when :menu
      [ tag.path(d: "M4 7h16M4 12h16M4 17h16") ]
    when :logout
      [ tag.path(d: "M10 17l5-5-5-5M15 12H3"), tag.path(d: "M14 3h5a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2h-5") ]
    when :store
      [ tag.path(d: "M3 9l2-5h14l2 5"), tag.path(d: "M5 13v8h14v-8M9 21v-6h6v6"), tag.path(d: "M3 9a3 3 0 0 0 6 0 3 3 0 0 0 6 0 3 3 0 0 0 6 0") ]
    else
      [ tag.circle(cx: "12", cy: "12", r: "9") ]
    end

    tag.svg(safe_join(paths), class: class_name, viewBox: "0 0 24 24", fill: "none",
      stroke: "currentColor", stroke_width: "1.8", stroke_linecap: "round",
      stroke_linejoin: "round", aria: { hidden: true })
  end

  AUDIT_EVENT_LABELS = { "create" => "Criado", "update" => "Alterado", "destroy" => "Removido" }.freeze

  def audit_event_label(event)
    AUDIT_EVENT_LABELS.fetch(event, event)
  end

  # Valor de uma mudança da auditoria, curto o bastante para caber na tabela.
  def audit_value(value)
    return tag.span("vazio", class: "text-slate-400") if value.nil? || value == ""

    truncate(value.to_s, length: 60)
  end
end
