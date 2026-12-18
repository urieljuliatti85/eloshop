# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Seller custom page (Ateliê da Sandrinha)", type: :request do
  let(:seller) do
    Seller.create!(name: "Ateliê da Sandrinha", owner_full_name: "Pessoa de teste", cpf: generate_valid_cpf,
                   whatsapp_number: "5511999990001", instagram_handle: "ateliedasandrinha").tap(&:showcase!)
  end
  let!(:product) do
    Product.create!(seller: seller, name: "Bolsa de crochê", sku: "SAND-001", price_cents: 15_990, stock_quantity: 3,
                    currency: "BRL", status: :active)
  end

  it "renders the custom atelier with the catalog and seller contact, without prices" do
    get seller_path(seller.slug)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('class="sandrinha"', "/ateliers/atelie-da-sandrinha/assets/site.css")
    expect(response.body).to include("Bolsa de crochê", product_path(seller, product.slug))
    expect(response.body).not_to include("159,90")
    expect(response.body).to include("https://wa.me/5511999990001", "https://instagram.com/ateliedasandrinha")
    expect(product.reload.price_cents).to eq(0)
  end

  it "frames the product page without a price and links the order button to WhatsApp" do
    get product_path(seller, product.slug)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include(
      'class="sandrinha"', "Bolsa de crochê", "Pedir por encomenda", "https://wa.me/5511999990001?text="
    )
    expect(response.body).not_to include("159,90", "Solicitar orçamento")
  end

  it "does not apply the custom theme to another seller" do
    other = Seller.create!(name: "Ateliê Comum", owner_full_name: "Outra Pessoa", cpf: generate_valid_cpf).tap(&:showcase!)

    get seller_path(other.slug)

    expect(response.body).not_to include('class="sandrinha"')
  end
end
