defmodule Ecohabits.Habitos do
  @moduledoc """
  Hábitos, check-ins diários, pontuação e feed da comunidade.

  As funções que leem ou alteram hábitos recebem o `Ecohabits.Accounts.Scope` de
  quem está logado e só enxergam os hábitos dessa pessoa. As que dependem do dia
  corrente aceitam `hoje` como último argumento, com o dia local como padrão.
  """

  import Ecto.Query, warn: false

  alias Ecohabits.Accounts.Scope
  alias Ecohabits.Accounts.User
  alias Ecohabits.Calendario
  alias Ecohabits.Habitos.Categoria
  alias Ecohabits.Habitos.Habito
  alias Ecohabits.Habitos.PontuacaoSemanal
  alias Ecohabits.Habitos.RegistroHabito
  alias Ecohabits.Repo

  @feed_topic "checkins:feed"

  # Estimativa ilustrativa usada nas telas, não uma medição.
  @kg_co2_por_checkin 3.4

  @categorias_padrao [
    %{nome: "Alimentação", descricao: "Escolhas alimentares de menor impacto"},
    %{nome: "Transporte", descricao: "Deslocamentos com menos emissões"},
    %{nome: "Energia", descricao: "Economia de energia elétrica"},
    %{nome: "Água", descricao: "Uso consciente da água"},
    %{nome: "Resíduos", descricao: "Redução, reuso e reciclagem"}
  ]

  ## Categorias

  def list_categorias do
    Repo.all(from c in Categoria, order_by: c.id)
  end

  @doc "Insere as categorias padrão que ainda não existem. Pode ser chamada várias vezes."
  def criar_categorias_padrao do
    Repo.insert_all(Categoria, @categorias_padrao, on_conflict: :nothing)
    :ok
  end

  ## Hábitos

  @doc """
  Lista os hábitos do usuário, do mais novo para o mais antigo.

  Aceita os filtros `:categoria_id` (`"all"` para todas) e `:busca`.
  """
  def list_habitos(%Scope{} = scope, filtros \\ %{}) do
    scope
    |> habitos_do_usuario()
    |> filtrar_categoria(filtros[:categoria_id])
    |> filtrar_busca(filtros[:busca])
    |> order_by([h], desc: h.id)
    |> preload(:categoria)
    |> Repo.all()
  end

  @doc "Busca um hábito do usuário. Retorna `nil` se não existir ou for de outra pessoa."
  def get_habito(%Scope{} = scope, id) do
    scope |> habitos_do_usuario() |> Repo.get(id)
  end

  @doc "Como `get_habito/2`, mas lança `Ecto.NoResultsError`."
  def get_habito!(%Scope{} = scope, id) do
    scope |> habitos_do_usuario() |> Repo.get!(id)
  end

  def change_habito(%Habito{} = habito, attrs \\ %{}) do
    Habito.changeset(habito, attrs)
  end

  def create_habito(%Scope{user: user}, attrs) do
    %Habito{usuario_id: user.id}
    |> Habito.changeset(attrs)
    |> Repo.insert()
  end

  def update_habito(%Scope{user: user}, %Habito{} = habito, attrs, hoje \\ Calendario.hoje()) do
    true = habito.usuario_id == user.id

    Repo.transact(fn ->
      bloquear_usuario(user.id)

      with {:ok, habito} <- habito |> Habito.changeset(attrs) |> Repo.update() do
        sincronizar_pontuacao_semanal(user.id, hoje)
        {:ok, habito}
      end
    end)
  end

  @doc "Exclui o hábito e todos os check-ins dele."
  def delete_habito(%Scope{user: user}, %Habito{} = habito, hoje \\ Calendario.hoje()) do
    true = habito.usuario_id == user.id

    Repo.transact(fn ->
      bloquear_usuario(user.id)
      Repo.delete_all(from r in RegistroHabito, where: r.habito_id == ^habito.id)

      with {:ok, habito} <- Repo.delete(habito, stale_error_field: :id) do
        sincronizar_pontuacao_semanal(user.id, hoje)
        {:ok, habito}
      end
    end)
  end

  defp habitos_do_usuario(%Scope{user: user}) do
    from h in Habito, where: h.usuario_id == ^user.id
  end

  defp filtrar_categoria(query, categoria_id) when categoria_id in [nil, "all"], do: query
  defp filtrar_categoria(query, id), do: where(query, [h], h.categoria_id == ^id)

  defp filtrar_busca(query, busca) when busca in [nil, ""], do: query

  defp filtrar_busca(query, busca) do
    # `%` e `_` digitados na busca são texto, não curingas do LIKE.
    termo = "%" <> String.replace(busca, ["\\", "%", "_"], &"\\#{&1}") <> "%"
    where(query, [h], ilike(h.nome, ^termo) or ilike(h.descricao, ^termo))
  end

  ## Check-ins

  @doc """
  Registra o check-in do dia em um hábito do próprio usuário.

  Retorna `{:error, :not_found}` se o hábito não existir ou for de outra pessoa,
  e `{:error, changeset}` se o check-in do dia já tiver sido feito. A repetição é
  barrada por um índice único, então vale também para requisições simultâneas.
  """
  def fazer_checkin(%Scope{user: user} = scope, habito_id, hoje \\ Calendario.hoje()) do
    with %Habito{} = habito <- get_habito(scope, habito_id),
         {:ok, registro} <- inserir_checkin(user.id, habito.id, hoje) do
      Phoenix.PubSub.broadcast(Ecohabits.PubSub, @feed_topic, {:new_checkin, registro.id})
      {:ok, registro}
    else
      nil -> {:error, :not_found}
      {:error, changeset} -> {:error, changeset}
    end
  end

  defp inserir_checkin(usuario_id, habito_id, hoje) do
    Repo.transact(fn ->
      bloquear_usuario(usuario_id)

      registro = %RegistroHabito{
        usuario_id: usuario_id,
        habito_id: habito_id,
        data_realizacao: hoje
      }

      with {:ok, registro} <- registro |> RegistroHabito.changeset() |> Repo.insert() do
        sincronizar_pontuacao_semanal(usuario_id, hoje)
        {:ok, registro}
      end
    end)
  end

  def list_habitos_checados_hoje(usuario_id, hoje \\ Calendario.hoje()) do
    from(r in RegistroHabito,
      where: r.usuario_id == ^usuario_id and r.data_realizacao == ^hoje,
      select: r.habito_id
    )
    |> Repo.all()
    |> MapSet.new()
  end

  # Serializa as operações que mexem na pontuação de um mesmo usuário, para que
  # dois check-ins simultâneos não gravem totais calculados sem ver um ao outro.
  defp bloquear_usuario(usuario_id) do
    Repo.one!(from u in User, where: u.id == ^usuario_id, select: u.id, lock: "FOR NO KEY UPDATE")
  end

  # O total é recalculado a partir dos check-ins, e não incrementado, para
  # continuar certo quando um hábito é editado ou excluído.
  defp sincronizar_pontuacao_semanal(usuario_id, hoje) do
    total = obter_pontuacao_semanal(usuario_id, hoje)

    Repo.insert!(
      %PontuacaoSemanal{
        usuario_id: usuario_id,
        inicio_semana: Date.beginning_of_week(hoje),
        fim_semana: Date.end_of_week(hoje),
        total_pontos: total
      },
      on_conflict: [set: [total_pontos: total]],
      conflict_target: [:usuario_id, :inicio_semana]
    )
  end

  ## Painel do usuário

  def dashboard_stats(usuario_id, hoje \\ Calendario.hoje()) do
    inicio_mes = Date.beginning_of_month(hoje)
    inicio_semana = Date.beginning_of_week(hoje)

    %{
      weekly_points: obter_pontuacao_semanal(usuario_id, hoje),
      total_points: total_points(usuario_id),
      current_streak: current_streak(usuario_id, hoje),
      weekly_checkins: contar_checkins(usuario_id, inicio_semana, hoje),
      monthly_checkins: contar_checkins(usuario_id, inicio_mes, hoje),
      active_days: count_active_days(usuario_id, hoje),
      weekly_data: weekly_points_data(usuario_id, hoje),
      weekly_change: variacao_semanal(usuario_id, hoje),
      monthly_data: monthly_points_data(usuario_id, hoje),
      recent_checkins: list_checkins_history(usuario_id)
    }
  end

  def total_points(usuario_id) do
    usuario_id |> checkins_com_pontos() |> somar_pontos()
  end

  @doc "Pontos da semana corrente, de segunda a domingo."
  def obter_pontuacao_semanal(usuario_id, hoje \\ Calendario.hoje()) do
    pontos_no_periodo(usuario_id, Date.beginning_of_week(hoje), Date.end_of_week(hoje))
  end

  defp contar_checkins(usuario_id, inicio, fim) do
    from(r in RegistroHabito,
      where: r.usuario_id == ^usuario_id,
      where: r.data_realizacao >= ^inicio and r.data_realizacao <= ^fim
    )
    |> Repo.aggregate(:count)
  end

  @doc "Quantidade de dias do mês corrente com ao menos um check-in."
  def count_active_days(usuario_id, hoje \\ Calendario.hoje()) do
    inicio_mes = Date.beginning_of_month(hoje)

    from(r in RegistroHabito,
      where: r.usuario_id == ^usuario_id,
      where: r.data_realizacao >= ^inicio_mes and r.data_realizacao <= ^hoje,
      select: count(r.data_realizacao, :distinct)
    )
    |> Repo.one()
  end

  @doc """
  Dias consecutivos com check-in.

  Enquanto o dia não termina, a falta do check-in de hoje não zera a sequência:
  ela só é perdida quando um dia inteiro passa em branco.
  """
  def current_streak(usuario_id, hoje \\ Calendario.hoje()) do
    [usuario_id] |> sequencias_atuais(hoje) |> Map.fetch!(usuario_id)
  end

  # Busca as datas de todos os usuários de uma vez, para o feed não precisar de
  # uma consulta por item.
  defp sequencias_atuais(usuario_ids, hoje) do
    datas =
      from(r in RegistroHabito,
        where: r.usuario_id in ^usuario_ids and r.data_realizacao <= ^hoje,
        distinct: true,
        select: {r.usuario_id, r.data_realizacao}
      )
      |> Repo.all()
      |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))

    Map.new(usuario_ids, fn id ->
      dias = MapSet.new(Map.get(datas, id, []))
      ultimo_dia = if hoje in dias, do: hoje, else: Date.add(hoje, -1)
      {id, contar_sequencia(dias, ultimo_dia)}
    end)
  end

  defp contar_sequencia(dias, dia, total \\ 0) do
    if dia in dias, do: contar_sequencia(dias, Date.add(dia, -1), total + 1), else: total
  end

  @doc "Pontos e check-ins de cada um dos últimos sete dias, do mais antigo para hoje."
  def weekly_points_data(usuario_id, hoje \\ Calendario.hoje()) do
    inicio = Date.add(hoje, -6)
    por_dia = pontos_por_dia(usuario_id, inicio, hoje)

    for data <- Date.range(inicio, hoje) do
      por_dia
      |> Map.get(data, %{points: 0, habits: 0})
      |> Map.put(:day, format_weekday(data))
    end
  end

  @doc "Pontos das últimas quatro semanas (segunda a domingo), incluindo a corrente."
  def monthly_points_data(usuario_id, hoje \\ Calendario.hoje()) do
    primeira_semana = hoje |> Date.beginning_of_week() |> Date.add(-21)

    por_semana =
      usuario_id
      |> pontos_por_dia(primeira_semana, Date.end_of_week(hoje))
      |> Enum.group_by(
        fn {data, _valores} -> Date.beginning_of_week(data) end,
        fn {_data, valores} -> valores.points end
      )

    for indice <- 0..3 do
      pontos = Map.get(por_semana, Date.add(primeira_semana, 7 * indice), [])
      %{week: "Sem #{indice + 1}", points: Enum.sum(pontos)}
    end
  end

  # Variação percentual entre os últimos sete dias e os sete anteriores. É `nil`
  # quando não há pontos no período anterior, pois não existe base de comparação.
  defp variacao_semanal(usuario_id, hoje) do
    anterior = pontos_no_periodo(usuario_id, Date.add(hoje, -13), Date.add(hoje, -7))

    if anterior > 0 do
      atual = pontos_no_periodo(usuario_id, Date.add(hoje, -6), hoje)
      round((atual - anterior) * 100 / anterior)
    end
  end

  @doc "Últimos check-ins do usuário, com a sequência que ele tinha em cada data."
  def list_checkins_history(usuario_id, limit \\ 5) do
    registros =
      Repo.all(
        from r in RegistroHabito,
          where: r.usuario_id == ^usuario_id,
          order_by: [desc: r.criado_em, desc: r.id],
          limit: ^limit,
          preload: [habito: :categoria]
      )

    dias =
      from(r in RegistroHabito,
        where: r.usuario_id == ^usuario_id,
        distinct: true,
        select: r.data_realizacao
      )
      |> Repo.all()
      |> MapSet.new()

    for registro <- registros do
      %{
        id: registro.id,
        habit: registro.habito.nome,
        category: registro.habito.categoria.nome,
        points: registro.habito.pontuacao,
        date: registro.data_realizacao,
        streak: contar_sequencia(dias, registro.data_realizacao),
        created_at: registro.criado_em
      }
    end
  end

  defp checkins_com_pontos(usuario_id) do
    from r in RegistroHabito,
      join: h in Habito,
      on: r.habito_id == h.id,
      where: r.usuario_id == ^usuario_id
  end

  defp somar_pontos(query) do
    query |> select([_r, h], coalesce(sum(h.pontuacao), 0)) |> Repo.one()
  end

  defp pontos_no_periodo(usuario_id, inicio, fim) do
    usuario_id |> checkins_com_pontos() |> no_periodo(inicio, fim) |> somar_pontos()
  end

  defp pontos_por_dia(usuario_id, inicio, fim) do
    usuario_id
    |> checkins_com_pontos()
    |> no_periodo(inicio, fim)
    |> group_by([r], r.data_realizacao)
    |> select([r, h], {
      r.data_realizacao,
      %{points: coalesce(sum(h.pontuacao), 0), habits: count(r.id)}
    })
    |> Repo.all()
    |> Map.new()
  end

  defp no_periodo(query, inicio, fim) do
    where(query, [r], r.data_realizacao >= ^inicio and r.data_realizacao <= ^fim)
  end

  ## Comunidade

  @doc """
  Inscreve o processo atual no feed.

  Cada check-in chega como `{:new_checkin, registro_id}`.
  """
  def subscribe_feed do
    Phoenix.PubSub.subscribe(Ecohabits.PubSub, @feed_topic)
  end

  @doc """
  Check-ins mais recentes de toda a comunidade.

  De cada pessoa, só o nome é exposto; e-mail e identificador ficam de fora.
  """
  def list_recent_feed(limit \\ 8, agora \\ DateTime.utc_now()) do
    itens =
      Repo.all(
        from r in RegistroHabito,
          join: h in Habito,
          on: r.habito_id == h.id,
          join: c in Categoria,
          on: h.categoria_id == c.id,
          join: u in User,
          on: r.usuario_id == u.id,
          order_by: [desc: r.criado_em, desc: r.id],
          limit: ^limit,
          select: %{
            id: r.id,
            user_id: u.id,
            user_name: u.name,
            habit: h.nome,
            category: c.nome,
            points: h.pontuacao,
            created_at: r.criado_em
          }
      )

    sequencias =
      itens
      |> Enum.map(& &1.user_id)
      |> Enum.uniq()
      |> sequencias_atuais(Calendario.hoje(agora))

    for item <- itens do
      %{
        id: item.id,
        user: nome_publico(item.user_name),
        avatar: initials(item.user_name),
        habit: item.habit,
        category: item.category,
        points: item.points,
        time: format_relative_time(item.created_at, agora),
        streak: Map.fetch!(sequencias, item.user_id),
        color: category_color(item.category)
      }
    end
  end

  def top_contributors(limit \\ 5) do
    from(r in RegistroHabito,
      join: u in User,
      on: r.usuario_id == u.id,
      join: h in Habito,
      on: r.habito_id == h.id,
      group_by: [u.id, u.name],
      order_by: [desc: coalesce(sum(h.pontuacao), 0), asc: u.id],
      limit: ^limit,
      select: %{name: u.name, points: coalesce(sum(h.pontuacao), 0)}
    )
    |> Repo.all()
    |> Enum.with_index(1)
    |> Enum.map(fn {contribuidor, posicao} ->
      %{
        rank: posicao,
        name: nome_publico(contribuidor.name),
        avatar: initials(contribuidor.name),
        points: contribuidor.points
      }
    end)
  end

  def community_stats(hoje \\ Calendario.hoje()) do
    inicio_semana = Date.beginning_of_week(hoje)

    contagem =
      Repo.one(
        from r in RegistroHabito,
          join: h in Habito,
          on: r.habito_id == h.id,
          select: %{
            total: count(r.id),
            total_points: coalesce(sum(h.pontuacao), 0),
            checkins_today: r.id |> count() |> filter(r.data_realizacao == ^hoje),
            checkins_week:
              r.id
              |> count()
              |> filter(r.data_realizacao >= ^inicio_semana and r.data_realizacao <= ^hoje)
          }
      )

    %{
      members: Repo.aggregate(User, :count),
      total_checkins: contagem.total,
      total_points: contagem.total_points,
      checkins_today: contagem.checkins_today,
      co2_reduced_today: estimar_co2(contagem.checkins_today),
      co2_reduced_week: estimar_co2(contagem.checkins_week)
    }
  end

  defp estimar_co2(checkins), do: Float.round(checkins * @kg_co2_por_checkin, 1)

  defp nome_publico(nome) when nome in [nil, ""], do: "Usuário"
  defp nome_publico(nome), do: nome

  defp initials(nome) do
    nome
    |> nome_publico()
    |> String.split()
    |> Enum.take(2)
    |> Enum.map_join(&String.first/1)
  end

  defp format_relative_time(%DateTime{} = instante, agora) do
    minutos = DateTime.diff(agora, instante, :minute)
    local = Calendario.local(instante)
    dias = Date.diff(Calendario.hoje(agora), NaiveDateTime.to_date(local))

    cond do
      minutos < 2 -> "Há poucos segundos"
      minutos < 60 -> "Há #{minutos} minutos"
      minutos < 120 -> "Há 1 hora"
      dias == 0 -> "Hoje, #{Calendar.strftime(local, "%H:%M")}"
      dias == 1 -> "Ontem, #{Calendar.strftime(local, "%H:%M")}"
      true -> "Há #{dias} dias"
    end
  end

  defp category_color("Transporte"), do: "blue"
  defp category_color("Alimentação"), do: "orange"
  defp category_color("Água"), do: "cyan"
  defp category_color("Energia"), do: "yellow"
  defp category_color(_), do: "emerald"

  defp format_weekday(data) do
    Enum.at(~w(Seg Ter Qua Qui Sex Sáb Dom), Date.day_of_week(data) - 1)
  end
end
