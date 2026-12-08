# frozen_string_literal: true

# Pré-cadastro geral (ateliê ou armarinho). Substitui distributor_interests:
# os contatos já coletados são copiados antes de a tabela antiga sair.
class CreatePreRegistrations < ActiveRecord::Migration[8.1]
  def up
    create_table :pre_registrations do |t|
      t.string :name, null: false
      t.string :business_name, null: false
      t.string :instagram
      t.string :facebook
      t.string :whatsapp_number, null: false
      t.datetime :consent_at, null: false
      t.datetime :contacted_at

      t.timestamps
    end

    add_index :pre_registrations, :whatsapp_number, unique: true
    add_index :pre_registrations, :contacted_at

    execute <<~SQL.squish
      INSERT INTO pre_registrations (name, business_name, whatsapp_number, consent_at, contacted_at, created_at, updated_at)
      SELECT 'Não informado', 'Armarinho (interesse anterior)', whatsapp_number, consent_at, notified_at, created_at, updated_at
      FROM distributor_interests
      ORDER BY id
      ON CONFLICT (whatsapp_number) DO NOTHING
    SQL

    drop_table :distributor_interests
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
