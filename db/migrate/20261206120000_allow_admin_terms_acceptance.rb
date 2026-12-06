# Aceite dos termos registrado pelo admin para vitrine sem conta (ateliê sem
# nenhum User). O aceite do artesão continua exigindo user_id; o do admin fica
# sem user_id e com `accepted_by_admin_id`, e vale uma vez por vendedor e versão.
class AllowAdminTermsAcceptance < ActiveRecord::Migration[8.1]
  def change
    change_column_null :seller_terms_acceptances, :user_id, true
    add_reference :seller_terms_acceptances, :accepted_by_admin, foreign_key: { to_table: :users }, index: true
    add_index :seller_terms_acceptances, %i[seller_id terms_version], unique: true,
              where: "user_id IS NULL", name: "index_seller_terms_acceptances_admin_seller_version"
    add_check_constraint :seller_terms_acceptances,
                         "user_id IS NOT NULL OR accepted_by_admin_id IS NOT NULL",
                         name: "seller_terms_acceptances_has_acceptor"
  end
end
