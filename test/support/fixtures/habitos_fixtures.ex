defmodule Ecohabits.HabitosFixtures do
  @moduledoc """
  Funções de apoio para criar hábitos e check-ins nos testes.
  """

  alias Ecohabits.Habitos
  alias Ecohabits.Habitos.Categoria
  alias Ecohabits.Habitos.RegistroHabito
  alias Ecohabits.Repo

  @doc "Uma das categorias padrão, gravadas em `test_helper.exs`."
  def categoria_fixture(nome \\ "Água"), do: Repo.get_by!(Categoria, nome: nome)

  def habito_fixture(scope, attrs \\ %{}) do
    {:ok, habito} =
      Habitos.create_habito(
        scope,
        Enum.into(attrs, %{
          nome: "Banho curto",
          descricao: "Até cinco minutos",
          pontuacao: 10,
          categoria_id: Map.get_lazy(attrs, :categoria_id, fn -> categoria_fixture().id end)
        })
      )

    habito
  end

  @doc "Grava um check-in direto no banco, para montar histórico em datas passadas."
  def registro_fixture(habito, %Date{} = data, attrs \\ %{}) do
    %RegistroHabito{
      habito_id: habito.id,
      usuario_id: habito.usuario_id,
      data_realizacao: data
    }
    |> struct!(attrs)
    |> Repo.insert!()
  end
end
