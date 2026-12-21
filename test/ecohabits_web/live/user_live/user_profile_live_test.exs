defmodule EcohabitsWeb.UserLive.UserProfileLiveTest do
  use EcohabitsWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Ecohabits.HabitosFixtures

  alias Ecohabits.Accounts
  alias Ecohabits.Calendario

  setup :register_and_log_in_user

  test "mostra os números e as atividades do usuário", %{conn: conn, scope: scope} do
    {:ok, lv, _html} = live(conn, ~p"/perfil")
    assert has_element?(lv, "#pontos-semana", "+0")

    registro = registro_fixture(habito_fixture(scope, %{pontuacao: 12}), Calendario.hoje())
    {:ok, lv, _html} = live(conn, ~p"/perfil")
    assert has_element?(lv, "#pontos-semana", "+12")
    assert has_element?(lv, "#atividade-#{registro.id}", "Banho curto")
  end

  test "edita nome e bio, mas não o e-mail", %{conn: conn, user: user} do
    {:ok, lv, _html} = live(conn, ~p"/perfil")
    lv |> element("button[phx-click=show_profile_form]") |> render_click()
    assert has_element?(lv, "#link-configuracoes")

    render_submit(lv, "save", %{
      "user" => %{"name" => "Novo Nome", "bio" => "Oi", "email" => "outro@example.com"}
    })

    assert %{name: "Novo Nome", bio: "Oi", email: email} = Accounts.get_user!(user.id)
    assert email == user.email
  end
end
