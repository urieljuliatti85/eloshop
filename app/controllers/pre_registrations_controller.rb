class PreRegistrationsController < StorefrontController
  include EmailAbuseProtection

  allow_unauthenticated_customer_access

  NOTIFY_LIMIT = ContactsController::DAILY_NOTIFY_LIMIT
  SUCCESS_NOTICE = "Recebemos seu pré-cadastro. Entraremos em contato pelo WhatsApp.".freeze

  rate_limit to: 5, within: 10.minutes, only: :create,
    with: -> {
      redirect_to new_pre_registration_path,
        alert: "Muitas tentativas. Aguarde alguns minutos e tente de novo."
    }

  def new
    @pre_registration = PreRegistration.new
  end

  def create
    @pre_registration = PreRegistration.new(pre_registration_params)
    @pre_registration.consent_at = Time.current if params[:consent] == "1"

    case ContactMessage.rejection_for(token: params[:form_token], honeypot: params[:website])
    when :honeypot
      return redirect_to new_pre_registration_path, notice: SUCCESS_NOTICE
    when :token
      @pre_registration.errors.add(:base, "Recarregue a página e tente novamente.")
      return render :new, status: :unprocessable_entity
    end

    unless turnstile_passed?
      @pre_registration.errors.add(:base, TURNSTILE_ERROR)
      return render :new, status: :unprocessable_entity
    end

    if @pre_registration.save
      notify_team(@pre_registration)
      redirect_to new_pre_registration_path, notice: SUCCESS_NOTICE
    elsif duplicate_whatsapp?(@pre_registration)
      # Mesmo WhatsApp de novo: não revela que já existe, só confirma.
      redirect_to new_pre_registration_path, notice: SUCCESS_NOTICE
    else
      render :new, status: :unprocessable_entity
    end
  rescue ActiveRecord::RecordNotUnique
    redirect_to new_pre_registration_path, notice: SUCCESS_NOTICE
  end

  private

  def pre_registration_params
    params.expect(pre_registration: %i[name business_name instagram facebook whatsapp_number])
  end

  def duplicate_whatsapp?(record)
    record.errors.details[:whatsapp_number].any? { |error| error[:error] == :taken } && record.errors.size == 1
  end

  def notify_team(registration)
    unless within_daily_budget?("contact_notify", NOTIFY_LIMIT)
      Rails.logger.warn("pre_registration_notification_daily_limit_reached")
      return
    end

    ContactMailer.pre_registration(registration.id).deliver_later
  rescue StandardError => error
    Rails.logger.error("pre_registration_notification_enqueue_failed error=#{error.class}")
  end
end
