require "application_system_test_case"

# O token do formulário exige 3 segundos desde a renderização (ContactMessage),
# então o teste espera antes do envio. O Turnstile fica desligado em teste.
class PreRegistrationSystemTest < ApplicationSystemTestCase
  test "blocks submission without consent and accepts it once consent is given" do
    visit new_pre_registration_path

    fill_in "Seu nome", with: "Ana"
    fill_in "Nome do empreendimento", with: "Ateliê da Ana"
    fill_in "WhatsApp", with: "(11) 98765-4321"

    assert_no_difference "PreRegistration.count" do
      click_button "Fazer pré-cadastro"
      assert_equal false, page.evaluate_script("document.getElementById('consent').checkValidity()")
      assert_no_text "Recebemos seu pré-cadastro"
    end

    sleep 3
    check "Autorizo a EloShop"

    assert_difference "PreRegistration.count", 1 do
      click_button "Fazer pré-cadastro"
      assert_text "Recebemos seu pré-cadastro"
    end
  end
end
