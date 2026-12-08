# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Admin pre-registrations", type: :request do
  def create_registration(n)
    PreRegistration.create!(name: "Pessoa #{n}", business_name: "Ateliê #{n}", whatsapp_number: "119876543#{n.to_s.rjust(2, '0')}", consent_at: Time.current)
  end

  let!(:registration) { create_registration(1) }

  it "blocks visitors who are not logged in" do
    get admin_pre_registrations_path

    expect(response).to redirect_to(new_session_path)
  end

  it "blocks a seller account" do
    seller = Seller.create!(name: "Ateliê", owner_full_name: "Pessoa", cpf: generate_valid_cpf)
    sign_in_as(User.create!(email_address: "seller-pre@example.com", password: "password123", role: :seller, seller: seller))

    get admin_pre_registrations_path

    expect(response).to redirect_to(new_session_path)
  end

  it "lists, marks contacted and removes for an admin" do
    sign_in_as(User.create!(email_address: "admin-pre@example.com", password: "password123"))

    get admin_pre_registrations_path
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Pessoa 1", "Ateliê 1", "11987654301")

    patch mark_contacted_admin_pre_registration_path(registration)
    expect(response).to redirect_to(admin_pre_registrations_path(page: nil))
    expect(registration.reload.contacted_at).to be_present

    expect { delete admin_pre_registration_path(registration) }.to change(PreRegistration, :count).by(-1)
  end

  it "paginates the list" do
    sign_in_as(User.create!(email_address: "admin-pre2@example.com", password: "password123"))
    (2..17).each { |n| create_registration(n) }

    get admin_pre_registrations_path, params: { page: 2 }

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Pessoa 1<")
    expect(response.body).not_to include("Pessoa 17<")
  end
end
