defmodule Ecohabits.Repo.Migrations.CreateBaseTables do
  @moduledoc """
  Cria todas as tabelas usadas pela aplicação.

  Originalmente elas só existiam no banco hospedado, criadas à mão, e por isso
  um clone novo do projeto não conseguia subir. A data desta migração é anterior
  à de `AddPerformanceIndexes` de propósito, pois aquela já depende das tabelas.

  Em um banco que já tem o esquema, cada comando vira um no-op
  (`IF NOT EXISTS`): nenhuma tabela, coluna ou linha existente é alterada.
  """
  use Ecto.Migration

  def up do
    # Em um banco existente `users.email` já tem o seu tipo; só um banco novo
    # precisa da extensão (e do privilégio para criá-la).
    unless tabela_existe?("users"), do: execute("CREATE EXTENSION IF NOT EXISTS citext")

    create_if_not_exists table(:users) do
      add :email, :citext, null: false
      add :name, :string
      add :bio, :string
      add :points, :integer, default: 0
      add :hashed_password, :string
      add :confirmed_at, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    create_if_not_exists table(:users_tokens) do
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :token, :binary, null: false
      add :context, :string, null: false
      add :sent_to, :string
      add :authenticated_at, :utc_datetime

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create_if_not_exists table(:categorias) do
      add :nome, :string, null: false
      add :descricao, :text
    end

    create_if_not_exists table(:habitos) do
      add :nome, :string, null: false
      add :descricao, :text, null: false
      add :pontuacao, :integer, null: false, default: 0

      add :categoria_id, references(:categorias, name: :fk_habitos_categoria), null: false

      add :usuario_id,
          references(:users, name: :fk_habitos_usuario, on_delete: :delete_all),
          null: false

      timestamps(inserted_at: :criado_em, updated_at: :atualizado_em, type: :utc_datetime)
    end

    create_if_not_exists table(:registros_habitos) do
      add :data_realizacao, :date, null: false

      add :habito_id,
          references(:habitos, name: :fk_registros_habito, on_delete: :delete_all),
          null: false

      add :usuario_id,
          references(:users, name: :fk_registros_usuario, on_delete: :delete_all),
          null: false

      timestamps(inserted_at: :criado_em, updated_at: :atualizado_em, type: :utc_datetime)
    end

    create_if_not_exists table(:pontuacoes_semanais) do
      add :usuario_id,
          references(:users, name: :fk_pontuacoes_usuario, on_delete: :delete_all),
          null: false

      add :inicio_semana, :date, null: false
      add :fim_semana, :date, null: false
      add :total_pontos, :integer, null: false, default: 0

      timestamps(inserted_at: :criado_em, updated_at: false, type: :utc_datetime)
    end
  end

  def down do
    raise Ecto.MigrationError,
      message:
        "migração irreversível: desfazê-la apagaria todos os dados. " <>
          "Em desenvolvimento, use `mix ecto.reset`."
  end

  defp tabela_existe?(nome) do
    %{rows: [[existe]]} =
      repo().query!("SELECT to_regclass($1) IS NOT NULL", [nome], log: false)

    existe
  end
end
