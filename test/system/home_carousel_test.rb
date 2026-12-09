require "application_system_test_case"

class HomeCarouselTest < ApplicationSystemTestCase
  test "the visitor reaches the Instagram banner through the carousel controls" do
    visit root_path

    assert_text "Tem um ateliê ou um armarinho? Venda na EloShop."
    # Os controles só existem com JavaScript; sem ele a rolagem da faixa dá conta.
    click_button "Próximo banner"

    assert_selector "[aria-label='Ir para o banner 2'][aria-selected='true']"
  end

  test "the carousel opens with the pre-registration banner, followed by the Instagram one" do
    visit root_path

    assert_selector "[aria-label='Ir para o banner 1'][aria-selected='true']"
    within("[aria-roledescription='carrossel'] [aria-label='1 de 2']") { assert_link "Faça já o seu pré-cadastro", href: new_pre_registration_path }
    within("[aria-roledescription='carrossel'] [aria-label='2 de 2']") do
      assert_link "Seguir @eloshop__ no Instagram (abre em nova aba)", href: "https://www.instagram.com/eloshop__"
    end
  end

  test "on mobile, the Instagram icon sits in the top bar without widening the page" do
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 2, mobile: true)
    customer = Customer.create!(name: "Cliente Topo", email: "cliente-topo@example.com", password: "password123")
    visit new_customer_session_path
    fill_in "E-mail", with: customer.email
    fill_in "Senha", with: "password123"
    click_button "Entrar"
    assert_no_current_path new_customer_session_path

    visit root_path

    within("header") do
      assert_link "Instagram da EloShop (abre em nova aba)"
      assert_link "Notificações"
    end
    assert_equal 0, page.evaluate_script("document.documentElement.scrollWidth - document.documentElement.clientWidth")
  ensure
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  end
end
