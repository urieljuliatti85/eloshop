class SitemapsController < StorefrontController
  allow_unauthenticated_customer_access

  # Páginas de texto fixo não têm updated_at: a data é a da última vez em que o
  # conteúdo mudou de verdade. Atualize ao editar a view — um lastmod que muda
  # a cada deploy faz o Google parar de confiar no campo.
  STATIC_PAGES_LASTMOD = {
    how_it_works: Time.utc(2026, 10, 6),
    new_seller_registration: Time.utc(2026, 10, 6),
    privacy_policy: Time.utc(2026, 9, 24)
  }.freeze

  # Mesma regra das páginas fixas: atualize ao editar a view da categoria.
  CATEGORY_PAGES_LASTMOD = { "canecas-personalizadas" => Time.utc(2026, 12, 9) }.freeze

  def show
    products = Product.publicly_visible
    @products = products.includes(:seller).order(:slug)
    tree = Category::Tree.load(order: :slug)
    # Só ateliês com peça publicada: uma vitrine vazia não é conteúdo que
    # valha indexar.
    @sellers = Seller.publicly_listed.where(id: products.select(:seller_id)).order(:slug)

    # A listagem muda quando uma peça entra, sai ou é editada, então o lastmod
    # de home, catálogo, categorias e ateliês vem da peça mais recente que
    # eles mostram.
    latest_by_category = products.group("products.category_id").maximum("products.updated_at")
    # Categoria sem peça pública (nela ou nas subcategorias, que a listagem
    # também mostra) abre vazia, e o Google trata página vazia como soft 404.
    # Ela volta ao sitemap sozinha quando ganhar uma peça.
    @categories = tree.visible.select { |category| tree.self_and_descendant_ids(category).any? { |id| latest_by_category.key?(id) } }
    latest_by_seller = products.group("products.seller_id").maximum("products.updated_at")
    @catalog_lastmod = latest_by_category.values.max
    @category_lastmod = @categories.index_with do |category|
      [ category.updated_at, *latest_by_category.values_at(*tree.self_and_descendant_ids(category)) ].compact.max
    end
    # Sem `seller.updated_at`: o registro do vendedor muda também por renovação
    # de token do Mercado Pago, o que não altera a página pública.
    @seller_lastmod = @sellers.index_with { |seller| latest_by_seller.fetch(seller.id) }

    # Armarinhos de exemplo (Seller#example?) são só vitrine para apresentação:
    # ficam fora do sitemap, em linha com o noindex das próprias páginas.
    supplies = Product.supply_visible.where.not(seller_id: Seller.where(slug: Seller::EXAMPLE_SLUGS).select(:id))
    @supplies = supplies.preload(:seller).order(:slug)
    @distributors = Seller.supply_listed.where.not(slug: Seller::EXAMPLE_SLUGS).where(id: supplies.select(:seller_id)).order(:slug)
    latest_supply_by_seller = supplies.group(:seller_id).maximum(:updated_at)
    @supply_lastmod = latest_supply_by_seller.values.max
    @distributor_lastmod = @distributors.index_with { |seller| latest_supply_by_seller.fetch(seller.id) }

    render layout: false
  end
end
