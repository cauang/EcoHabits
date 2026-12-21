defmodule EcohabitsWeb.PageControllerTest do
  use EcohabitsWeb.ConnCase, async: true

  import Ecohabits.AccountsFixtures

  test "GET / leva visitantes ao login", %{conn: conn} do
    assert conn |> get(~p"/") |> redirected_to() == ~p"/users/log-in"
  end

  test "GET / leva quem já entrou aos hábitos", %{conn: conn} do
    conn = conn |> log_in_user(user_fixture()) |> get(~p"/")
    assert redirected_to(conn) == ~p"/habitos"
  end
end
