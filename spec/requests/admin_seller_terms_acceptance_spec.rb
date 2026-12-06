# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Aceite dos termos pelo admin", type: :request do
  let(:admin) { User.create!(email_address: "admin-#{SecureRandom.hex(4)}@example.com", password: "password123") }
  let(:seller) { Seller.create!(name: "Vitrine #{SecureRandom.hex(4)}", owner_full_name: "Dona", cpf: generate_valid_cpf) }

  it "registra o aceite do admin para vendedor sem conta e é idempotente" do
    sign_in_as(admin)

    2.times { post accept_terms_admin_seller_path(seller) }

    expect(response).to redirect_to(admin_seller_path(seller))
    expect(seller.reload).to be_terms_accepted
    acceptance = seller.latest_terms_acceptance
    expect(acceptance).to be_by_admin
    expect(acceptance.accepted_by_admin).to eq(admin)
    expect(seller.seller_terms_acceptances.count).to eq(1)
  end

  it "recusa vendedor que já tem conta: ele aceita pelo painel" do
    User.create!(email_address: "dono-#{SecureRandom.hex(4)}@example.com", password: "password123", role: :seller, seller: seller)
    sign_in_as(admin)

    post accept_terms_admin_seller_path(seller)

    expect(flash[:alert]).to include("aceita os termos pelo painel")
    expect(seller.reload).not_to be_terms_accepted
  end

  it "não deixa o vendedor registrar o próprio aceite pela rota do admin" do
    owner = User.create!(email_address: "dono-#{SecureRandom.hex(4)}@example.com", password: "password123", role: :seller, seller: seller)
    sign_in_as(owner)

    post accept_terms_admin_seller_path(seller)

    expect(SellerTermsAcceptance.where(seller: seller, user_id: nil)).to be_empty
  end
end
