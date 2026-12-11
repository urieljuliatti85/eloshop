# frozen_string_literal: true

require "rails_helper"

# Página feita à mão do Ateliê da Helu: ao contrário da A Provocativa, vende pelo
# checkout, então preço e carrinho continuam valendo.
RSpec.describe "Seller custom page (Ateliê da Helu)", type: :request do
  let(:seller) do
    Seller.create!(name: "Ateliê da Helu", owner_full_name: "Dona da Helu", cpf: generate_valid_cpf,
                   whatsapp_number: "5511999990001", instagram_handle: "ateliedahelu").tap(&:showcase!)
  end
  let!(:product) do
    Product.create!(seller: seller, name: "Pano de boca", sku: "HELU-001", price_cents: 2_900, stock_quantity: 3,
                    currency: "BRL", status: :active)
  end

  it "renders the hand-made page with pieces and prices" do
    get seller_path(seller.slug)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('class="helu"', "/ateliers/atelie-da-helu/assets/site.css")
    expect(response.body).to include("Pano de boca", "29,00", product_path(seller, product.slug))
    expect(response.body).to include("Cada peça é criada artesanalmente", "Feito à mão, com carinho e atenção a cada detalhe.")
    expect(response.body).to include("https://wa.me/5511999990001", "https://instagram.com/ateliedahelu")
  end

  it "keeps the sold-by-checkout rules: not quote-only" do
    expect(seller).not_to be_quote_only
    expect(seller.custom_page).to eq("atelie_da_helu")
  end

  it "frames the product page and keeps price and cart" do
    get product_path(seller, product.slug)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('class="helu"', "helu-page", "29,00")
    expect(response.body).not_to include("Solicitar orçamento")
  end

  it "does not put the brand frame on other sellers" do
    other = Seller.create!(name: "Ateliê Comum", owner_full_name: "Outra Pessoa", cpf: generate_valid_cpf).tap(&:showcase!)

    get seller_path(other.slug)

    expect(response.body).not_to include('class="helu"')
  end
end
