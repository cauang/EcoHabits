defmodule Ecohabits.Habitos.PontuacaoSemanal do
  @moduledoc """
  Total de pontos de um usuário em uma semana (segunda a domingo).

  É um resumo derivado dos check-ins, mantido por `Ecohabits.Habitos`.
  """
  use Ecto.Schema

  schema "pontuacoes_semanais" do
    field :usuario_id, :integer
    field :inicio_semana, :date
    field :fim_semana, :date
    field :total_pontos, :integer, default: 0

    timestamps(type: :utc_datetime, inserted_at: :criado_em, updated_at: false)
  end
end
