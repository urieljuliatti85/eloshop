# Página estática por categoria de um ateliê com página própria (ex.: canecas
# personalizadas da A Provocativa). O HTML vive no repo; só entra aqui o que
# está em Seller::CUSTOM_CATEGORY_PAGES, então o slug nunca vira caminho de
# arquivo sem passar pela lista. Mesma visibilidade da página do ateliê:
# suspenso, escondido ou fora da vitrine é 404.
class SellerCategoryPagesController < StorefrontController
  allow_unauthenticated_customer_access

  def show
    @seller = Seller.atelier.publicly_listed.find_by!(slug: params[:seller_slug])
    # O caminho do template sai do elemento da lista, nunca do parâmetro.
    page = @seller.custom_category_pages.find { |slug| slug == params[:categoria] } or raise ActiveRecord::RecordNotFound

    render "sellers/custom/#{@seller.custom_page}/categorias/#{page.tr('-', '_')}"
  end
end
