defmodule Ecohabits.Calendario do
  @moduledoc """
  Datas no horário local dos usuários.

  Os horários são gravados em UTC, mas "hoje" precisa ser o dia de quem usa o
  app: às 21h30 em Brasília já é o dia seguinte em UTC, e um check-in feito
  nesse horário contaria para a data errada.

  O deslocamento vem de `config :ecohabits, :utc_offset_horas` (padrão: -3). Um
  valor fixo é suficiente porque o Brasil não adota horário de verão desde 2019,
  e evita depender de uma base de fusos horários.
  """

  @doc "Data local correspondente ao instante informado."
  def hoje(%DateTime{} = agora \\ DateTime.utc_now()) do
    agora |> local() |> NaiveDateTime.to_date()
  end

  @doc "Converte um instante para data e hora locais."
  def local(%DateTime{} = instante) do
    offset = Application.get_env(:ecohabits, :utc_offset_horas, -3)

    instante
    |> DateTime.shift_zone!("Etc/UTC")
    |> DateTime.to_naive()
    |> NaiveDateTime.add(offset, :hour)
  end
end
