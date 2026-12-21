defmodule EcohabitsWeb.FeedLiveTest do
  use EcohabitsWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Ecohabits.AccountsFixtures
  import Ecohabits.HabitosFixtures

  alias Ecohabits.Calendario
  alias Ecohabits.Habitos

  setup :register_and_log_in_user

  setup do
    %{outra: user_scope_fixture(user_fixture(%{name: "Ana Souza"}))}
  end

  test "exige login" do
    assert {:error, {:redirect, %{to: "/users/log-in"}}} = live(build_conn(), ~p"/comunidade")
  end

  test "mostra o nome de quem fez o check-in, nunca o e-mail", %{conn: conn, outra: outra} do
    registro = registro_fixture(habito_fixture(outra), Calendario.hoje())

    {:ok, lv, html} = live(conn, ~p"/comunidade")
    assert has_element?(lv, "#feed-#{registro.id}", "Ana Souza")
    assert has_element?(lv, "#feed-#{registro.id}", "1 dia")
    assert has_element?(lv, "#contribuidor-1", "Ana Souza")
    refute html =~ outra.user.email
  end

  test "recebe novos check-ins ao vivo", %{conn: conn, outra: outra} do
    habito = habito_fixture(outra)
    {:ok, lv, _html} = live(conn, ~p"/comunidade")

    {:ok, registro} = Habitos.fazer_checkin(outra, habito.id)
    assert has_element?(lv, "#feed-#{registro.id}", "Banho curto")
  end

  test "carrega mais atividades enquanto houver", %{conn: conn, outra: outra} do
    habito = habito_fixture(outra)

    registros =
      for dias <- 0..8, do: registro_fixture(habito, Date.add(Calendario.hoje(), -dias))

    {:ok, lv, _html} = live(conn, ~p"/comunidade")
    primeiro = hd(registros)
    refute has_element?(lv, "#feed-#{primeiro.id}")

    lv |> element("#carregar-mais") |> render_click()
    assert has_element?(lv, "#feed-#{primeiro.id}")
    refute has_element?(lv, "#carregar-mais")
  end
end
