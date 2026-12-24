# frozen_string_literal: true

require "rails_helper"

# Página feita à mão do Ateliê Isabel Andreassa. Começa só por orçamento (WhatsApp), como a
# Sandrinha; ao sair de Seller::QUOTE_ONLY_PAGES passa a vender pelo checkout.
RSpec.describe "Seller custom page (Ateliê Isabel Andreassa)", type: :request do
  let(:seller) do
    Seller.create!(name: "Ateliê Isabel Andreassa", owner_full_name: "Pessoa de teste", cpf: generate_valid_cpf,
                   whatsapp_number: "5511999990001", instagram_handle: "atelieisabelteste").tap(&:showcase!)
  end
  let!(:product) do
    Product.create!(seller: seller, name: "Folhas de Outono", sku: "ISA-001", price_cents: 5_990, stock_quantity: 3,
                    currency: "BRL", status: :active)
  end

  it "renders the hand-made page with pieces, without prices, and the seller's contacts" do
    get seller_path(seller.slug)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('class="isabel"', "/ateliers/atelie-isabel-andreassa/assets/site.css")
    expect(response.body).to include("Folhas de Outono", product_path(seller, product.slug), "Sob orçamento")
    expect(response.body).not_to include("59,90")
    expect(response.body).to include("https://wa.me/5511999990001", "https://instagram.com/atelieisabelteste")
    expect(seller).to be_quote_only
  end

  it "frames the product page and links the quote button to WhatsApp" do
    get product_path(seller, product.slug)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('class="isabel"', "isabel-page", "Solicitar orçamento", "https://wa.me/5511999990001?text=")
    expect(response.body).not_to include("59,90")
  end

  it "shows prices once the page leaves quote-only mode" do
    stub_const("Seller::QUOTE_ONLY_PAGES", [].freeze)
    product.update!(price_cents: 5_990)

    get seller_path(seller.slug)

    expect(response.body).to include("59,90")
    expect(response.body).not_to include("Sob orçamento")
  end

  it "does not put the brand frame on other sellers" do
    other = Seller.create!(name: "Ateliê Comum", owner_full_name: "Outra Pessoa", cpf: generate_valid_cpf).tap(&:showcase!)

    get seller_path(other.slug)

    expect(response.body).not_to include('class="isabel"')
  end
end
