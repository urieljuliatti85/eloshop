# frozen_string_literal: true

require "rails_helper"

# Página feita à mão do ateliê A Provocativa: o template vem do repo e só a
# listagem de peças vem do sistema. Outros ateliês seguem a vitrine padrão.
RSpec.describe "Seller custom page", type: :request do
  let(:seller) do
    Seller.create!(name: "A Provocativa", owner_full_name: "Dona da Provocativa", cpf: generate_valid_cpf,
                   whatsapp_number: "5511999990000").tap(&:showcase!)
  end
  let!(:product) do
    Product.create!(seller: seller, name: "Caneca do gato", sku: "PROV-001", price_cents: 4_500, stock_quantity: 3,
                    currency: "BRL", status: :active)
  end

  it "renders the hand-made page with the seller's products" do
    get seller_path(seller.slug)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('class="provocativa"')
    expect(response.body).to include("/ateliers/a-provocativa/assets/site.css")
    # Fica entre o topo e o rodapé da loja, não no lugar deles.
    expect(response.body).to include("topo-serrilhado")
    expect(response.body).to include("Caneca do gato")
    expect(response.body).to include(product_path(seller, product.slug))
  end

  it "links the Instagram buttons to the seller's Instagram profile" do
    seller.update!(instagram_handle: "aprovocativa")

    get seller_path(seller.slug)

    expect(response.body.scan('href="https://instagram.com/aprovocativa"').size).to eq(2)
    expect(response.body).not_to include('href="#" aria-label="Instagram"')
  end

  it "publishes the Personalize items as ItemList JSON-LD with title and description" do
    get seller_path(seller.slug)

    json = response.body[%r{<script type="application/ld\+json">(\{"@context":"https://schema.org/","@type":"ItemList".*?)</script>}m, 1]
    items = JSON.parse(json)["itemListElement"]

    expect(items.size).to eq(10)
    expect(items.first).to include("name" => "Canecas personalizadas", "position" => 1)
    expect(items.first["description"]).to be_present
    expect(response.body).to include('aria-label="Saiba mais sobre canecas personalizadas"')
    expect(response.body).to include('aria-label="Personalizar adesivos personalizados pelo WhatsApp"')
  end

  it "sends the Personalize cards, Contato and Quero encomendar to WhatsApp" do
    get seller_path(seller.slug)

    expect(response.body).to include('id="personalize"', "Personalize!")
    expect(response.body).to include("https://wa.me/5511999990000?text=Quero%20fazer%20uma%20encomenda")
    expect(response.body.scan('href="https://wa.me/5511999990000"').size).to be >= 2
    expect(response.body).to include('href="https://wa.me/5511999990000?text=%5BA%20Provocativa%5D%20Quero%20um%20adesivo%20personalizado%21"')
    expect(response.body).not_to include("mailto:")
  end

  it "leads the hero with Personalize! and pairs it with an outlined Nossos Produtos button" do
    get seller_path(seller.slug)

    expect(response.body).to include('class="btn btn-primary" href="#personalize"')
    expect(response.body).to include('class="btn btn-outline" href="#produtos">Nossos Produtos</a>')
    expect(response.body).to include("Não usamos práticas industrializadas")
  end

  it "sells by quote: no price on the page or the product page, and a WhatsApp quote button" do
    get seller_path(seller.slug)
    expect(response.body).not_to include("45,00")
    expect(response.body).to include("Solicitar orçamento")

    get product_path(seller, product.slug)
    expect(response.body).not_to include("45,00")
    expect(response.body).not_to include("Adicionar ao carrinho")
    expect(response.body).not_to include('"offers"')
    expect(response.body).to include("https://wa.me/5511999990000?text=Quero%20solicitar%20um%20or%C3%A7amento%3A%20Caneca%20do%20gato")
  end

  it "does not put a quote-only piece in the cart" do
    post cart_items_path, params: { product_id: product.id, quantity: 1 }

    expect(CartItem.where(product: product)).to be_empty
  end

  it "keeps the price on other sellers' product pages" do
    other = approved_seller
    other_product = Product.create!(seller: other, name: "Vaso comum", sku: "COM-002", price_cents: 3_000, stock_quantity: 2,
                                    currency: "BRL", status: :active)

    get product_path(other, other_product.slug)

    expect(response.body).to include("30,00")
    expect(response.body).to include("Adicionar ao carrinho")
  end

  it "keeps the newsletter form out of the page" do
    get seller_path(seller.slug)

    expect(response.body).not_to include("newsletter-form")
  end

  it "frames the product page with the brand header and footer" do
    get product_path(seller, product.slug)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('class="provocativa"')
    expect(response.body).to include("provocativa-page")
    expect(response.body).to include("topo-serrilhado")
    expect(response.body).to include("Caneca do gato")
  end

  it "does not frame the product page of other sellers" do
    other = Seller.create!(name: "Ateliê Comum", owner_full_name: "Outra Pessoa", cpf: generate_valid_cpf).tap(&:showcase!)
    other_product = Product.create!(seller: other, name: "Vaso comum", sku: "COM-001", price_cents: 3_000, stock_quantity: 2,
                                    currency: "BRL", status: :active)

    get product_path(other, other_product.slug)

    expect(response).to have_http_status(:ok)
    expect(response.body).not_to include('class="provocativa"')
  end

  it "does not change the standard page of other sellers" do
    other = Seller.create!(name: "Ateliê Comum", owner_full_name: "Outra Pessoa", cpf: generate_valid_cpf).tap(&:showcase!)

    get seller_path(other.slug)

    expect(response).to have_http_status(:ok)
    expect(response.body).not_to include('class="provocativa"')
  end

  describe "category page" do
    let(:path) { seller_category_page_path(seller.slug, "canecas-personalizadas") }

    it "renders the static Canecas personalizadas page with its own SEO and the WhatsApp CTA" do
      get path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("<h1>Canecas <span>personalizadas</span></h1>")
      expect(response.body).to include("<title>Canecas personalizadas | A Provocativa | EloShop</title>")
      expect(response.body).to include(%(<link rel="canonical" href="http://www.example.com#{path}">))
      expect(response.body).to include("BreadcrumbList")
      expect(response.body).to include("https://wa.me/5511999990000?text=%5BA%20Provocativa%5D%20Quero%20uma%20caneca%20personalizada%21")
    end

    it "shows the material, lead time and care instructions" do
      get path

      expect(response.body).to include("porcelana fria")
      expect(response.body).to include("entre 7 e 10 dias")
      expect(response.body).to include("Lava-louças")
    end

    it "is linked from the Personalize card and from the ItemList" do
      get seller_path(seller.slug)

      expect(response.body).to include(%(href="#{path}"))
      expect(response.body).to include("http://www.example.com#{path}")
    end

    it "is listed in the sitemap" do
      get "/sitemap.xml"

      expect(response.body).to include("http://www.example.com#{path}")
    end

    it "returns 404 for a category outside the seller's list" do
      get seller_category_page_path(seller.slug, "tapetes-personalizados")
      expect(response).to have_http_status(:not_found)
    end

    it "returns 404 for a seller without a custom page" do
      other = Seller.create!(name: "Ateliê Lua", owner_full_name: "Dona da Lua", cpf: generate_valid_cpf).tap(&:showcase!)

      get seller_category_page_path(other.slug, "canecas-personalizadas")
      expect(response).to have_http_status(:not_found)
    end

    it "returns 404 when the seller is hidden from the storefront" do
      seller.update_columns(status: Seller.statuses.fetch("suspended"))

      get path
      expect(response).to have_http_status(:not_found)
    end
  end
end
