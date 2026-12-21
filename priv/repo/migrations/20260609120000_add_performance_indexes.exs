defmodule Ecohabits.Repo.Migrations.AddPerformanceIndexes do
  use Ecto.Migration

  def change do
    create_if_not_exists index(:habitos, [:usuario_id])
    create_if_not_exists index(:habitos, [:categoria_id])
    create_if_not_exists index(:registros_habitos, [:habito_id])
    create_if_not_exists index(:registros_habitos, [:usuario_id, :data_realizacao])
  end
end
