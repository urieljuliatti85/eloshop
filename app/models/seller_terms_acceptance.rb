class SellerTermsAcceptance < ApplicationRecord
  # Sem `user` é o aceite registrado por um admin para uma vitrine sem conta
  # (`record_by_admin!`): o artesão nunca aceitou, e `accepted_by_admin` diz quem
  # registrou. O aceite do dono, quando ele tiver conta, é um registro à parte.
  belongs_to :user, optional: true
  belongs_to :accepted_by_admin, class_name: "User", optional: true
  belongs_to :seller

  validates :terms_version, :terms_text, :terms_digest, :accepted_at, :ip_address, presence: true
  validates :terms_version, uniqueness: { scope: :user_id }, if: :user_id
  validates :terms_version, uniqueness: { scope: :seller_id }, unless: :user_id
  validate :user_or_admin_present

  def by_admin?
    user_id.nil?
  end

  # A versão vigente é a do tipo do vendedor (ADR 007): ateliê e distribuidor
  # têm termos próprios. Usuário sem vendedor não tem termos a aceitar.
  def self.current_for?(user)
    seller = user&.seller
    return false if seller.blank?

    exists?(user: user, terms_version: SellerTerms.version(seller.kind))
  end

  def self.record!(user:, seller:, request:)
    version = SellerTerms.version(seller.kind)
    text = SellerTerms.text(seller.kind)

    find_or_create_by!(user: user, terms_version: version) do |acceptance|
      acceptance.assign_attributes(
        seller: seller,
        terms_text: text,
        terms_digest: Digest::SHA256.hexdigest(text),
        accepted_at: Time.current,
        ip_address: request.remote_ip,
        user_agent: request.user_agent
      )
    end
  end

  # Só para vendedor sem nenhum usuário (vitrine cadastrada pelo admin): quem
  # tem conta aceita pelo próprio painel.
  def self.record_by_admin!(admin:, seller:, request:)
    raise ArgumentError, "vendedor com conta aceita os termos pelo painel" if seller.users.exists?

    version = SellerTerms.version(seller.kind)
    text = SellerTerms.text(seller.kind)

    find_or_create_by!(seller: seller, user: nil, terms_version: version) do |acceptance|
      acceptance.assign_attributes(
        accepted_by_admin: admin,
        terms_text: text,
        terms_digest: Digest::SHA256.hexdigest(text),
        accepted_at: Time.current,
        ip_address: request.remote_ip,
        user_agent: request.user_agent
      )
    end
  end

  private

  def user_or_admin_present
    errors.add(:base, "precisa de um usuário ou de um admin responsável") if user_id.nil? && accepted_by_admin_id.nil?
  end
end
