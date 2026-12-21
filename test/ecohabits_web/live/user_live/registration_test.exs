defmodule EcohabitsWeb.UserLive.RegistrationTest do
  use EcohabitsWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Swoosh.TestAssertions
  import Ecohabits.AccountsFixtures

  test "redireciona quem já entrou", %{conn: conn} do
    assert {:error, {:redirect, %{to: "/habitos"}}} =
             conn |> log_in_user(user_fixture()) |> live(~p"/users/register")
  end

  test "leva ao login", %{conn: conn} do
    {:ok, lv, _html} = live(conn, ~p"/users/register")

    {:ok, login, _html} =
      lv
      |> element(~s(a[href="/users/log-in"]))
      |> render_click()
      |> follow_redirect(conn, ~p"/users/log-in")

    assert has_element?(login, "#login_form_password")
  end

  test "valida os campos em português enquanto a pessoa digita", %{conn: conn} do
    {:ok, lv, _html} = live(conn, ~p"/users/register")

    lv
    |> element("#registration_form")
    |> render_change(user: %{"email" => "com espaços", "password" => "curta"})

    assert has_element?(lv, "#registration_form", "formato de e-mail inválido")
    assert has_element?(lv, "#registration_form", "deve ter no mínimo 12 caracteres")
  end

  test "cria a conta, envia a confirmação e pede para entrar", %{conn: conn} do
    {:ok, lv, _html} = live(conn, ~p"/users/register")
    email = unique_user_email()

    {:ok, login, _html} =
      lv
      |> form("#registration_form", user: valid_user_attributes(email: email))
      |> render_submit()
      |> follow_redirect(conn, ~p"/users/log-in")

    assert has_element?(login, "#flash-info", "Conta criada com sucesso!")
    assert_email_sent(fn enviado -> assert [{_nome, ^email}] = enviado.to end)
  end

  test "recusa e-mail já cadastrado", %{conn: conn} do
    user = user_fixture()
    {:ok, lv, _html} = live(conn, ~p"/users/register")

    lv
    |> form("#registration_form", user: valid_user_attributes(email: user.email))
    |> render_submit()

    assert has_element?(lv, "#registration_form", "já está em uso")
  end
end
