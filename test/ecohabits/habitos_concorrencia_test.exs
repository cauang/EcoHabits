defmodule Ecohabits.HabitosConcorrenciaTest do
  @moduledoc """
  Check-ins simultâneos em conexões de verdade.

  O sandbox prende o teste inteiro a uma transação, o que esconderia a disputa.
  Por isso cada processo usa a própria conexão, com commit, e o teste remove o
  usuário que criou.
  """
  use ExUnit.Case, async: false

  import Ecohabits.AccountsFixtures
  import Ecohabits.HabitosFixtures

  alias Ecohabits.Habitos
  alias Ecohabits.Habitos.PontuacaoSemanal
  alias Ecohabits.Repo
  alias Ecto.Adapters.SQL.Sandbox

  setup do
    sem_sandbox(fn ->
      scope = user_scope_fixture()

      on_exit(fn -> sem_sandbox(fn -> Repo.delete!(scope.user) end) end)

      %{scope: scope, habitos: for(_ <- 1..4, do: habito_fixture(scope))}
    end)
  end

  defp sem_sandbox(fun), do: Sandbox.unboxed_run(Repo, fun)

  defp simultaneamente(ids, scope) do
    ids |> Enum.map(&Task.async(fn -> checkin(scope, &1) end)) |> Task.await_many()
  end

  defp checkin(scope, id), do: sem_sandbox(fn -> Habitos.fazer_checkin(scope, id) end)

  test "só um dos check-ins no mesmo hábito é aceito", %{scope: scope, habitos: [habito | _]} do
    resultados = simultaneamente(List.duplicate(habito.id, 5), scope)

    assert Enum.count(resultados, &match?({:ok, _}, &1)) == 1
    assert Enum.count(resultados, &match?({:error, %Ecto.Changeset{}}, &1)) == 4
    assert sem_sandbox(fn -> Habitos.total_points(scope.user.id) end) == 10
  end

  test "nenhum ponto da semana se perde entre hábitos diferentes", ctx do
    resultados = ctx.habitos |> Enum.map(& &1.id) |> simultaneamente(ctx.scope)
    assert Enum.all?(resultados, &match?({:ok, _}, &1))

    assert sem_sandbox(fn ->
             Repo.get_by!(PontuacaoSemanal, usuario_id: ctx.scope.user.id).total_pontos
           end) == 40
  end
end
