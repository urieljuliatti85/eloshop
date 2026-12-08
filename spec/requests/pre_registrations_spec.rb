# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Pre-registration", type: :request do
  def aged_token
    travel_to(10.seconds.ago) { ContactMessage.issue_token }
  end

  def valid_params(whatsapp: "(11) 98765-4321", consent: "1", **extra)
    {
      pre_registration: { name: "Ana", business_name: "Ateliê da Ana", whatsapp_number: whatsapp, instagram: "@ateliedaana", facebook: "" },
      consent: consent,
      form_token: aged_token
    }.merge(extra)
  end

  before { allow(Turnstile).to receive(:verify).and_return(:ok) }

  it "renders the public form at /pre-cadastro" do
    get new_pre_registration_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Nome do empreendimento", "Instagram (opcional)", "Facebook (opcional)")
  end

  it "redirects the old armarinhos address" do
    get "/pre-cadastro/armarinhos"

    expect(response).to have_http_status(:moved_permanently)
    expect(response).to redirect_to("/pre-cadastro")
  end

  it "creates a pre-registration and queues the team notification" do
    expect { post pre_registrations_path, params: valid_params }
      .to change(PreRegistration, :count).by(1)
      .and have_enqueued_mail(ContactMailer, :pre_registration)

    expect(response).to redirect_to(new_pre_registration_path)
    expect(PreRegistration.last).to have_attributes(instagram: "ateliedaana", whatsapp_number: "11987654321")
  end

  it "does not create a duplicate for the same WhatsApp and does not reveal it" do
    post pre_registrations_path, params: valid_params

    expect { post pre_registrations_path, params: valid_params }.not_to change(PreRegistration, :count)
    expect(response).to redirect_to(new_pre_registration_path)
  end

  it "accepts honeypot submissions without storing or mailing" do
    expect { post pre_registrations_path, params: valid_params(website: "bot") }.not_to change(PreRegistration, :count)

    expect(response).to redirect_to(new_pre_registration_path)
    expect(enqueued_jobs).to be_empty
  end

  it "rejects an invalid form token" do
    post pre_registrations_path, params: valid_params(form_token: "forjado")

    expect(response).to have_http_status(:unprocessable_entity)
    expect(PreRegistration.count).to eq(0)
  end

  it "rejects when Turnstile fails" do
    allow(Turnstile).to receive(:verify).and_return(:failed)

    post pre_registrations_path, params: valid_params

    expect(response).to have_http_status(:unprocessable_entity)
    expect(PreRegistration.count).to eq(0)
  end

  it "requires consent" do
    post pre_registrations_path, params: valid_params(consent: nil)

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.body).to include("Autorize o contato para continuar.")
  end

  it "rate limits repeated submissions" do
    6.times { |i| post pre_registrations_path, params: valid_params(whatsapp: "1198765432#{i}") }

    expect(response).to redirect_to(new_pre_registration_path)
    expect(flash[:alert]).to include("Muitas tentativas")
  end
end
