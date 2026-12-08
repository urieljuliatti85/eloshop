require "test_helper"

class PreRegistrationTest < ActiveSupport::TestCase
  def build(**attrs)
    PreRegistration.new({ name: "Ana", business_name: "Ateliê da Ana", whatsapp_number: "(11) 98765-4321", consent_at: Time.current }.merge(attrs))
  end

  test "normalizes WhatsApp and Instagram" do
    registration = build(whatsapp_number: "+55 (11) 98765-4321", instagram: "https://www.instagram.com/ateliedaana/?hl=pt")

    assert_equal "5511987654321", registration.whatsapp_number
    assert_equal "ateliedaana", registration.instagram
    assert_equal "https://www.instagram.com/ateliedaana", registration.instagram_url
  end

  test "Instagram and Facebook are optional" do
    assert_predicate build(instagram: "", facebook: ""), :valid?
  end

  test "rejects an Instagram handle with spaces or symbols" do
    assert_not build(instagram: "meu perfil <b>").valid?
  end

  test "requires name, business name, WhatsApp with area code and consent" do
    assert_not build(name: "").valid?
    assert_not build(business_name: "").valid?
    assert_not build(whatsapp_number: "12345").valid?
    assert_includes build(consent_at: nil).tap(&:valid?).errors[:base], "Autorize o contato para continuar."
  end

  test "WhatsApp is unique regardless of formatting" do
    build.save!

    assert_not build(whatsapp_number: "11987654321").valid?
  end

  test "only https Facebook addresses become links" do
    assert_equal "https://facebook.com/ana", build(facebook: "https://facebook.com/ana").facebook_url
    assert_nil build(facebook: "javascript:alert(1)").facebook_url
    assert_nil build(facebook: "Ateliê da Ana").facebook_url
  end
end
