defmodule EcohabitsWeb.DashboardLiveTest do
  use EcohabitsWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Ecohabits.AccountsFixtures
  import Ecohabits.HabitosFixtures

  alias Ecohabits.Calendario

  setup :register_and_log_in_user

  test "exige login" do
    assert {:error, {:redirect, %{to: "/users/log-in"}}} = live(build_conn(), ~p"/dashboard")
  end

  test "abre para quem ainda não tem check-ins", %{conn: conn} do
    {:ok, lv, _html} = live(conn, ~p"/dashboard")
    assert has_element?(lv, "#pontos-totais", "0")
    assert has_element?(lv, "#sequencia-atual", "0")
    refute has_element?(lv, "#variacao-semanal")
  end

  test "mostra só os números do próprio usuário", %{conn: conn, scope: scope} do
    hoje = Calendario.hoje()
    meu = registro_fixture(habito_fixture(scope, %{pontuacao: 12}), hoje)
    alheio = registro_fixture(habito_fixture(user_scope_fixture(), %{pontuacao: 50}), hoje)

    {:ok, lv, _html} = live(conn, ~p"/dashboard")
    assert has_element?(lv, "#pontos-totais", "12")
    assert has_element?(lv, "#sequencia-atual", "1")
    assert has_element?(lv, "#checkins-mes", "1")
    assert has_element?(lv, "#checkin-#{meu.id}", "Banho curto")
    refute has_element?(lv, "#checkin-#{alheio.id}")
  end

  test "compara com os sete dias anteriores", %{conn: conn, scope: scope} do
    habito = habito_fixture(scope)
    for dias <- [0, 1, 8], do: registro_fixture(habito, Date.add(Calendario.hoje(), -dias))

    {:ok, lv, _html} = live(conn, ~p"/dashboard")
    assert has_element?(lv, "#variacao-semanal", "+100%")
  end
end
