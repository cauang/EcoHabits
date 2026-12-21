defmodule Ecohabits.HabitosTest do
  use Ecohabits.DataCase, async: true

  import Ecohabits.AccountsFixtures
  import Ecohabits.HabitosFixtures

  alias Ecohabits.Habitos
  alias Ecohabits.Habitos.Habito
  alias Ecohabits.Habitos.PontuacaoSemanal
  alias Ecohabits.Habitos.RegistroHabito

  # Uma quarta-feira: a semana vai de 9 a 15 de março de 2026.
  @hoje ~D[2026-03-11]

  setup do
    %{scope: user_scope_fixture(), outro: user_scope_fixture()}
  end

  defp erro(changeset, campo), do: changeset |> errors_on() |> Map.get(campo)

  describe "categorias" do
    test "criar_categorias_padrao/0 pode rodar várias vezes" do
      assert :ok = Habitos.criar_categorias_padrao()
      assert :ok = Habitos.criar_categorias_padrao()

      assert ~w(Alimentação Transporte Energia Água Resíduos) ==
               Enum.map(Habitos.list_categorias(), & &1.nome)
    end
  end

  describe "list_habitos/2" do
    test "traz só os hábitos do próprio usuário, do mais novo ao mais antigo", ctx do
      antigo = habito_fixture(ctx.scope)
      novo = habito_fixture(ctx.scope)
      habito_fixture(ctx.outro)

      assert [novo.id, antigo.id] == ctx.scope |> Habitos.list_habitos() |> Enum.map(& &1.id)
    end

    test "filtra por categoria", %{scope: scope} do
      energia = categoria_fixture("Energia")
      habito = habito_fixture(scope, %{categoria_id: energia.id})
      habito_fixture(scope)

      assert [%{id: id}] = Habitos.list_habitos(scope, %{categoria_id: to_string(energia.id)})
      assert id == habito.id
      assert [_, _] = Habitos.list_habitos(scope, %{categoria_id: "all"})
    end

    test "busca no nome e na descrição, sem tratar % e _ como curingas", %{scope: scope} do
      habito_fixture(scope, %{nome: "Reduzir 50% da conta", descricao: "luz"})
      habito_fixture(scope, %{nome: "Bicicleta", descricao: "ir ao trabalho"})

      nomes = fn busca ->
        scope |> Habitos.list_habitos(%{busca: busca}) |> Enum.map(& &1.nome)
      end

      assert nomes.("BICI") == ["Bicicleta"]
      assert nomes.("trabalho") == ["Bicicleta"]
      assert nomes.("%") == ["Reduzir 50% da conta"]
      assert nomes.("_") == []
    end
  end

  describe "create_habito/2" do
    test "o dono é sempre quem está logado", %{scope: scope, outro: outro} do
      attrs = %{
        "nome" => "Horta",
        "descricao" => "Regar",
        "categoria_id" => categoria_fixture().id,
        "usuario_id" => outro.user.id
      }

      assert {:ok, habito} = Habitos.create_habito(scope, attrs)
      assert habito.usuario_id == scope.user.id
      assert habito.pontuacao == 0
    end

    test "exige os campos obrigatórios e limita a pontuação", %{scope: scope} do
      assert {:error, changeset} = Habitos.create_habito(scope, %{pontuacao: -1})
      assert erro(changeset, :nome) && erro(changeset, :descricao)
      assert erro(changeset, :categoria_id) && erro(changeset, :pontuacao)

      assert {:error, changeset} = Habitos.create_habito(scope, %{pontuacao: 1_000_000})
      assert erro(changeset, :pontuacao)
    end

    test "recusa categoria inexistente", %{scope: scope} do
      attrs = %{nome: "x", descricao: "y", categoria_id: 0}
      assert {:error, changeset} = Habitos.create_habito(scope, attrs)
      assert erro(changeset, :categoria_id) == ["Categoria inválida."]
    end
  end

  describe "hábito de outra pessoa" do
    setup %{outro: outro}, do: %{alheio: habito_fixture(outro)}

    test "não pode ser lido", %{scope: scope, alheio: alheio} do
      assert Habitos.get_habito(scope, alheio.id) == nil
      assert_raise Ecto.NoResultsError, fn -> Habitos.get_habito!(scope, alheio.id) end
    end

    test "não pode ser alterado nem excluído", %{scope: scope, alheio: alheio} do
      assert_raise MatchError, fn -> Habitos.update_habito(scope, alheio, %{nome: "x"}) end
      assert_raise MatchError, fn -> Habitos.delete_habito(scope, alheio) end
      assert Repo.get!(Habito, alheio.id).nome == alheio.nome
    end

    test "não aceita check-in", %{scope: scope, alheio: alheio} do
      assert {:error, :not_found} = Habitos.fazer_checkin(scope, alheio.id)
      assert Repo.aggregate(RegistroHabito, :count) == 0
    end
  end

  describe "fazer_checkin/3" do
    test "registra o dia, soma a semana e avisa o feed", %{scope: scope} do
      habito = habito_fixture(scope, %{pontuacao: 15})
      Habitos.subscribe_feed()

      assert {:ok, registro} = Habitos.fazer_checkin(scope, habito.id, @hoje)
      assert registro.data_realizacao == @hoje
      assert Habitos.list_habitos_checados_hoje(scope.user.id, @hoje) == MapSet.new([habito.id])
      assert_receive {:new_checkin, id} when id == registro.id

      assert %{total_pontos: 15, inicio_semana: ~D[2026-03-09], fim_semana: ~D[2026-03-15]} =
               Repo.get_by!(PontuacaoSemanal, usuario_id: scope.user.id)
    end

    test "recusa o segundo check-in do mesmo dia sem somar pontos", %{scope: scope} do
      habito = habito_fixture(scope)
      assert {:ok, _} = Habitos.fazer_checkin(scope, habito.id, @hoje)
      assert {:error, changeset} = Habitos.fazer_checkin(scope, habito.id, @hoje)

      assert erro(changeset, :habito_id) == ["Check-in já realizado hoje para este hábito."]
      assert Habitos.total_points(scope.user.id) == 10
      assert Repo.get_by!(PontuacaoSemanal, usuario_id: scope.user.id).total_pontos == 10
    end

    test "aceita o mesmo hábito em outro dia e outro hábito no mesmo dia", %{scope: scope} do
      [a, b] = [habito_fixture(scope), habito_fixture(scope)]

      assert {:ok, _} = Habitos.fazer_checkin(scope, a.id, @hoje)
      assert {:ok, _} = Habitos.fazer_checkin(scope, a.id, Date.add(@hoje, 1))
      assert {:ok, _} = Habitos.fazer_checkin(scope, b.id, @hoje)
      assert Repo.get_by!(PontuacaoSemanal, usuario_id: scope.user.id).total_pontos == 30
    end
  end

  describe "pontuação semanal gravada" do
    test "acompanha a edição e a exclusão do hábito", %{scope: scope} do
      habito = habito_fixture(scope, %{pontuacao: 10})
      {:ok, _} = Habitos.fazer_checkin(scope, habito.id, @hoje)
      total = fn -> Repo.get_by!(PontuacaoSemanal, usuario_id: scope.user.id).total_pontos end

      {:ok, habito} = Habitos.update_habito(scope, habito, %{pontuacao: 25}, @hoje)
      assert total.() == 25

      assert {:ok, _} = Habitos.delete_habito(scope, habito, @hoje)
      assert total.() == 0
      assert Repo.aggregate(RegistroHabito, :count) == 0
    end

    test "excluir duas vezes retorna erro em vez de falhar", %{scope: scope} do
      habito = habito_fixture(scope)
      assert {:ok, _} = Habitos.delete_habito(scope, habito)
      assert {:error, %Ecto.Changeset{}} = Habitos.delete_habito(scope, habito)
    end
  end

  describe "current_streak/2" do
    setup %{scope: scope}, do: %{habito: habito_fixture(scope), id: scope.user.id}

    defp registrar(habito, dias_atras) do
      for dias <- dias_atras, do: registro_fixture(habito, Date.add(@hoje, -dias))
    end

    test "é zero sem check-ins", %{id: id} do
      assert Habitos.current_streak(id, @hoje) == 0
    end

    test "conta dias consecutivos até hoje e para no primeiro buraco", ctx do
      registrar(ctx.habito, [0, 1, 2, 4, 5])
      assert Habitos.current_streak(ctx.id, @hoje) == 3
    end

    test "continua valendo enquanto o check-in de hoje não foi feito", ctx do
      registrar(ctx.habito, [1, 2])
      assert Habitos.current_streak(ctx.id, @hoje) == 2
    end

    test "zera depois de um dia inteiro sem check-in", ctx do
      registrar(ctx.habito, [2, 3])
      assert Habitos.current_streak(ctx.id, @hoje) == 0
    end

    test "dois hábitos no mesmo dia contam um dia só", ctx do
      registrar(ctx.habito, [0])
      registrar(habito_fixture(ctx.scope), [0])
      assert Habitos.current_streak(ctx.id, @hoje) == 1
    end

    test "atravessa a virada de mês", ctx do
      registro_fixture(ctx.habito, ~D[2026-02-28])
      registro_fixture(ctx.habito, ~D[2026-03-01])
      assert Habitos.current_streak(ctx.id, ~D[2026-03-01]) == 2
    end
  end

  describe "pontos por período" do
    setup %{scope: scope, outro: outro} do
      registro_fixture(habito_fixture(outro, %{pontuacao: 99}), @hoje)
      %{habito: habito_fixture(scope, %{pontuacao: 10}), id: scope.user.id}
    end

    test "a semana vai de segunda a domingo", %{habito: habito, id: id} do
      registro_fixture(habito, ~D[2026-03-08])
      registro_fixture(habito, ~D[2026-03-09])
      registro_fixture(habito, ~D[2026-03-11])

      assert Habitos.obter_pontuacao_semanal(id, @hoje) == 20
      assert Habitos.obter_pontuacao_semanal(id, ~D[2026-03-08]) == 10
    end

    test "weekly_points_data/2 cobre os últimos sete dias, com zeros", ctx do
      registro_fixture(ctx.habito, ~D[2026-03-04])
      registro_fixture(ctx.habito, ~D[2026-03-05])
      registro_fixture(ctx.habito, @hoje)

      dados = Habitos.weekly_points_data(ctx.id, @hoje)
      assert Enum.map(dados, & &1.day) == ~w(Qui Sex Sáb Dom Seg Ter Qua)
      assert Enum.map(dados, & &1.points) == [10, 0, 0, 0, 0, 0, 10]
      assert Enum.map(dados, & &1.habits) == [1, 0, 0, 0, 0, 0, 1]
    end

    test "monthly_points_data/2 agrupa as últimas quatro semanas", ctx do
      # A primeira data fica um dia antes da janela de quatro semanas.
      for data <- [~D[2026-02-15], ~D[2026-02-16], ~D[2026-03-08], ~D[2026-03-09], @hoje] do
        registro_fixture(ctx.habito, data)
      end

      assert Habitos.monthly_points_data(ctx.id, @hoje) == [
               %{week: "Sem 1", points: 10},
               %{week: "Sem 2", points: 0},
               %{week: "Sem 3", points: 10},
               %{week: "Sem 4", points: 20}
             ]
    end

    test "dashboard_stats/2 separa mês, semana e total", ctx do
      outro_habito = habito_fixture(ctx.scope, %{pontuacao: 5})
      registro_fixture(ctx.habito, ~D[2026-02-28])
      registro_fixture(ctx.habito, ~D[2026-03-01])
      registro_fixture(ctx.habito, @hoje)
      registro_fixture(outro_habito, @hoje)

      stats = Habitos.dashboard_stats(ctx.id, @hoje)
      assert stats.total_points == 35
      assert stats.weekly_points == 15
      assert stats.weekly_checkins == 2
      assert stats.monthly_checkins == 3
      assert stats.active_days == 2
      # Os sete dias anteriores (26/02 a 04/03) somam 20 pontos.
      assert stats.weekly_change == -25
    end

    test "não há variação sem pontos no período anterior", ctx do
      registro_fixture(ctx.habito, @hoje)
      assert Habitos.dashboard_stats(ctx.id, @hoje).weekly_change == nil
    end
  end

  test "list_checkins_history/2 traz a sequência que valia em cada data", %{scope: scope} do
    habito = habito_fixture(scope)

    for data <- [~D[2026-03-09], ~D[2026-03-10], ~D[2026-03-12]],
        do: registro_fixture(habito, data)

    assert [{~D[2026-03-12], 1}, {~D[2026-03-10], 2}] ==
             scope.user.id
             |> Habitos.list_checkins_history(2)
             |> Enum.map(&{&1.date, &1.streak})
  end

  describe "comunidade" do
    test "top_contributors/1 ordena por pontos e respeita o limite", ctx do
      registro_fixture(habito_fixture(ctx.scope, %{pontuacao: 10}), @hoje)
      registro_fixture(habito_fixture(ctx.outro, %{pontuacao: 30}), @hoje)

      assert [%{rank: 1, points: 30}, %{rank: 2, points: 10}] = Habitos.top_contributors()
      assert [%{points: 30}] = Habitos.top_contributors(1)
    end

    test "community_stats/1 conta hoje e a semana", %{scope: scope} do
      habito = habito_fixture(scope, %{pontuacao: 10})
      for data <- [~D[2026-03-08], ~D[2026-03-09], @hoje], do: registro_fixture(habito, data)

      assert %{
               members: 2,
               total_checkins: 3,
               total_points: 30,
               checkins_today: 1,
               co2_reduced_today: 3.4,
               co2_reduced_week: 6.8
             } = Habitos.community_stats(@hoje)
    end

    test "o feed e o ranking não expõem e-mail nem dados da conta", %{scope: scope} do
      registro_fixture(habito_fixture(scope), @hoje)
      dados = inspect({Habitos.list_recent_feed(), Habitos.top_contributors()})

      refute dados =~ scope.user.email
      refute dados =~ "hashed_password"
    end

    test "o feed mostra a sequência real e horários locais", %{scope: scope} do
      habito = habito_fixture(scope)
      agora = ~U[2026-03-12 02:00:00Z]

      registro_fixture(habito, ~D[2026-03-10], %{criado_em: ~U[2026-03-10 22:30:00Z]})
      registro_fixture(habito, @hoje, %{criado_em: ~U[2026-03-11 12:15:00Z]})

      # Às 23h do dia 11 em Brasília, embora em UTC já seja dia 12.
      assert [
               %{streak: 2, time: "Hoje, 09:15"},
               %{streak: 2, time: "Ontem, 19:30"}
             ] = Habitos.list_recent_feed(8, agora)
    end

    test "aceita usuário antigo sem nome", %{scope: scope} do
      Repo.update!(Ecto.Changeset.change(scope.user, name: nil))
      registro_fixture(habito_fixture(scope), @hoje)
      assert [%{user: "Usuário", avatar: "U"}] = Habitos.list_recent_feed()
      assert [%{name: "Usuário"}] = Habitos.top_contributors()
    end
  end
end
