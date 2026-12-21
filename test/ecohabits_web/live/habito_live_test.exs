defmodule EcohabitsWeb.HabitoLiveTest do
  use EcohabitsWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Ecohabits.AccountsFixtures
  import Ecohabits.HabitosFixtures

  alias Ecohabits.Habitos
  alias Ecohabits.Habitos.Habito
  alias Ecohabits.Habitos.RegistroHabito
  alias Ecohabits.Repo

  setup :register_and_log_in_user

  test "exige login" do
    assert {:error, {:redirect, %{to: "/users/log-in"}}} = live(build_conn(), ~p"/habitos")
  end

  describe "listagem" do
    test "mostra os próprios hábitos e esconde os dos outros", %{conn: conn, scope: scope} do
      meu = habito_fixture(scope)
      alheio = habito_fixture(user_scope_fixture())

      {:ok, lv, _html} = live(conn, ~p"/habitos")
      assert has_element?(lv, "#habito-#{meu.id}")
      refute has_element?(lv, "#habito-#{alheio.id}")
    end

    test "filtra por categoria e por texto", %{conn: conn, scope: scope} do
      energia = categoria_fixture("Energia")
      luz = habito_fixture(scope, %{nome: "Apagar a luz", categoria_id: energia.id})
      banho = habito_fixture(scope)

      {:ok, lv, _html} = live(conn, ~p"/habitos")

      lv |> element("#filtro-categoria-#{energia.id}") |> render_click()
      assert has_element?(lv, "#habito-#{luz.id}")
      refute has_element?(lv, "#habito-#{banho.id}")

      lv |> element("button[phx-value-id=all]") |> render_click()
      lv |> form("#busca-form", busca: "banho") |> render_change()
      refute has_element?(lv, "#habito-#{luz.id}")
      assert has_element?(lv, "#habito-#{banho.id}")
    end
  end

  describe "cadastro" do
    test "cria um hábito", %{conn: conn, scope: scope} do
      categoria = categoria_fixture()
      {:ok, lv, _html} = live(conn, ~p"/habitos/novo")

      lv
      |> form("#habito-form",
        habito: %{nome: "Horta", descricao: "Regar", categoria_id: categoria.id, pontuacao: ""}
      )
      |> render_submit()

      assert_patch(lv, ~p"/habitos")
      assert [%{nome: "Horta", pontuacao: 0} = habito] = Habitos.list_habitos(scope)
      assert has_element?(lv, "#habito-#{habito.id}")
    end

    test "mostra erros e mantém o formulário aberto", %{conn: conn, scope: scope} do
      categoria_fixture()
      {:ok, lv, _html} = live(conn, ~p"/habitos/novo")
      lv |> form("#habito-form", habito: %{nome: "", pontuacao: "101"}) |> render_submit()

      assert has_element?(lv, "#habit-modal", "não pode ficar em branco")
      assert has_element?(lv, "#habit-modal", "deve ser menor ou igual a 100")
      assert Habitos.list_habitos(scope) == []
    end

    test "edita um hábito", %{conn: conn, scope: scope} do
      habito = habito_fixture(scope)
      {:ok, lv, _html} = live(conn, ~p"/habitos/#{habito.id}/editar")
      lv |> form("#habito-form", habito: %{nome: "Banho frio"}) |> render_submit()

      assert_patch(lv, ~p"/habitos")
      assert has_element?(lv, "#habito-#{habito.id}", "Banho frio")
    end

    test "exclui depois de confirmar", %{conn: conn, scope: scope} do
      habito = habito_fixture(scope)
      {:ok, lv, _html} = live(conn, ~p"/habitos")

      lv |> element("#deletar-#{habito.id}") |> render_click()
      assert has_element?(lv, "#delete-modal")
      assert Repo.get(Habito, habito.id)

      lv |> element("#confirmar-exclusao") |> render_click()
      refute has_element?(lv, "#habito-#{habito.id}")
      refute Repo.get(Habito, habito.id)
    end
  end

  describe "check-in" do
    test "marca o hábito e atualiza os pontos do cabeçalho", %{conn: conn, scope: scope} do
      habito = habito_fixture(scope, %{pontuacao: 37})
      {:ok, lv, _html} = live(conn, ~p"/habitos")
      lv |> element("#checkin-#{habito.id}") |> render_click()

      assert has_element?(lv, "#realizado-#{habito.id}")
      refute has_element?(lv, "#checkin-#{habito.id}")
      assert has_element?(lv, "header", "37 pts")
    end

    test "repetido em outra aba não duplica e avisa", %{conn: conn, scope: scope} do
      habito = habito_fixture(scope)
      {:ok, lv, _html} = live(conn, ~p"/habitos")
      {:ok, _registro} = Habitos.fazer_checkin(scope, habito.id)

      lv |> element("#checkin-#{habito.id}") |> render_click()
      assert has_element?(lv, "#flash-error", "Check-in já realizado hoje")
      assert has_element?(lv, "#realizado-#{habito.id}")
      assert Repo.aggregate(RegistroHabito, :count) == 1
    end
  end

  describe "id forjado de um hábito alheio" do
    setup %{conn: conn} do
      alheio = habito_fixture(user_scope_fixture())
      {:ok, lv, _html} = live(conn, ~p"/habitos")
      %{alheio: alheio, lv: lv}
    end

    test "não faz check-in", %{lv: lv, alheio: alheio} do
      render_click(lv, "checkin", %{"id" => to_string(alheio.id)})
      assert has_element?(lv, "#flash-error", "Hábito não encontrado")
      assert Repo.aggregate(RegistroHabito, :count) == 0
    end

    test "não exclui", %{lv: lv, alheio: alheio} do
      render_click(lv, "confirmar_exclusao", %{"id" => to_string(alheio.id)})
      refute has_element?(lv, "#delete-modal")
      render_click(lv, "deletar", %{})
      assert Repo.get(Habito, alheio.id)
    end

    test "não abre a edição", %{conn: conn, alheio: alheio} do
      assert_raise Ecto.NoResultsError, fn -> live(conn, ~p"/habitos/#{alheio.id}/editar") end
    end

    test "não troca o dono ao salvar", %{conn: conn, scope: scope, alheio: alheio} do
      habito = habito_fixture(scope)
      {:ok, lv, _html} = live(conn, ~p"/habitos/#{habito.id}/editar")

      render_submit(lv, "save", %{
        "habito" => %{"nome" => "Novo", "usuario_id" => alheio.usuario_id, "id" => alheio.id}
      })

      assert Repo.get!(Habito, habito.id).usuario_id == scope.user.id
      assert Repo.get!(Habito, alheio.id).nome == alheio.nome
    end
  end
end
