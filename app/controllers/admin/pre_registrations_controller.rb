module Admin
  class PreRegistrationsController < BaseController
    def index
      @awaiting_contact_count = PreRegistration.awaiting_contact.count
      @pre_registrations = paginate(PreRegistration.order(created_at: :desc, id: :desc))
    end

    def mark_contacted
      PreRegistration.find(params[:id]).update!(contacted_at: Time.current)
      redirect_to admin_pre_registrations_path(page: params[:page]), notice: "Contato marcado como feito."
    end

    def destroy
      PreRegistration.find(params[:id]).destroy!
      redirect_to admin_pre_registrations_path(page: params[:page]), notice: "Pré-cadastro removido."
    end
  end
end
