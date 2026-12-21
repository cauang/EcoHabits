defmodule EcohabitsWeb.UserLive.LoginTest do
  use EcohabitsWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Ecohabits.AccountsFixtures

  test "mostra o formulário e leva ao cadastro", %{conn: conn} do
    {:ok, lv, _html} = live(conn, ~p"/users/log-in")
    assert has_element?(lv, "#login_form_password")

    {:ok, registro, _html} =
      lv
      |> element(~s(a[href="/users/register"]))
      |> render_click()
      |> follow_redirect(conn, ~p"/users/register")

    assert has_element?(registro, "#registration_form")
  end

  test "entra com e-mail e senha válidos", %{conn: conn} do
    user = user_fixture()
    {:ok, lv, _html} = live(conn, ~p"/users/log-in")

    conn =
      lv
      |> form("#login_form_password",
        user: %{email: user.email, password: valid_user_password()}
      )
      |> submit_form(conn)

    assert redirected_to(conn) == ~p"/habitos"
  end

  test "mostra o erro na tela quando as credenciais são inválidas", %{conn: conn} do
    {:ok, lv, _html} = live(conn, ~p"/users/log-in")

    form =
      form(lv, "#login_form_password", user: %{email: "ninguem@example.com", password: "123456"})

    render_submit(form)
    conn = follow_trigger_action(form, conn)
    assert redirected_to(conn) == ~p"/users/log-in"

    {:ok, lv, _html} = live(conn, ~p"/users/log-in")
    assert has_element?(lv, "#flash-error", "E-mail ou senha inválidos")
  end

  test "preenche o e-mail de quem precisa se autenticar de novo", %{conn: conn} do
    user = user_fixture()
    {:ok, lv, _html} = conn |> log_in_user(user) |> live(~p"/users/log-in")
    assert has_element?(lv, ~s(input[type="email"][value="#{user.email}"]))
  end
end
