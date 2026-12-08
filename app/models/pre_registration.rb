# Pré-cadastro de quem quer vender na EloShop (ateliê ou armarinho). Guarda só
# o contato e o consentimento; a equipe fala com a pessoa pelo WhatsApp e marca
# o contato como feito no admin.
class PreRegistration < ApplicationRecord
  normalizes :name, :business_name, with: ->(value) { value.to_s.squish }
  normalizes :whatsapp_number, with: ->(value) { value.to_s.gsub(/\D/, "") }
  normalizes :instagram, with: ->(value) { value.to_s.strip.sub(%r{\Ahttps?://(www\.)?instagram\.com/}i, "").delete_prefix("@").split(/[\/?]/).first.to_s.presence }
  normalizes :facebook, with: ->(value) { value.to_s.strip.presence }

  validates :name, :business_name, presence: true, length: { maximum: 120 }
  validates :instagram, format: { with: /\A[\w.]{1,30}\z/, message: "deve ser o @ do perfil, sem espaços" }, allow_nil: true
  validates :facebook, length: { maximum: 200 }, allow_nil: true
  validates :whatsapp_number, presence: true, uniqueness: true,
    format: { with: /\A(?:55)?[1-9]\d{9,10}\z/, message: "deve incluir DDD e número de WhatsApp" }
  validate :consent_given

  scope :awaiting_contact, -> { where(contacted_at: nil) }

  def whatsapp_url_number
    return whatsapp_number if whatsapp_number.length.between?(12, 13) && whatsapp_number.start_with?("55")

    "55#{whatsapp_number}"
  end

  def instagram_url
    "https://www.instagram.com/#{instagram}" if instagram
  end

  # Só vira link o que é endereço https; o resto aparece como texto.
  def facebook_url
    facebook if facebook&.match?(%r{\Ahttps://}i)
  end

  private

  def consent_given
    errors.add(:base, "Autorize o contato para continuar.") if consent_at.blank?
  end
end
