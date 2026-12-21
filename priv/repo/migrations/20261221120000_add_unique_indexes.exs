defmodule Ecohabits.Repo.Migrations.AddUniqueIndexes do
  @moduledoc """
  Garante no banco as regras que o código sozinho não consegue garantir quando
  duas requisições chegam ao mesmo tempo.

  Cada índice só é criado se ainda não houver outro índice único sobre as mesmas
  colunas, seja qual for o nome dele (a exceção é `unique_checkin_diario`). Se já existirem linhas repetidas, a
  migração para com uma mensagem clara e não altera nada. A exceção é
  `pontuacoes_semanais`, um total derivado dos check-ins: as linhas repetidas
  são unificadas, somando os pontos.
  """
  use Ecto.Migration

  def up do
    # Aqui o que importa é o nome: `RegistroHabito.changeset/1` depende dele para
    # traduzir a violação em mensagem de erro.
    colunas_checkin = [:habito_id, :usuario_id, :data_realizacao]
    recusar_duplicatas!(:registros_habitos, colunas_checkin)

    create_if_not_exists unique_index(:registros_habitos, colunas_checkin,
                           name: :unique_checkin_diario
                         )

    indice_unico(:users, [:email], :users_email_index)
    indice_unico(:users_tokens, [:context, :token], :users_tokens_context_token_index)
    indice_unico(:categorias, [:nome], :categorias_nome_index)

    create_if_not_exists index(:users_tokens, [:user_id])

    unificar_pontuacoes_semanais()

    indice_unico(
      :pontuacoes_semanais,
      [:usuario_id, :inicio_semana],
      :pontuacoes_semanais_usuario_id_inicio_semana_index
    )
  end

  # Não remove nada: não há como saber quais índices já existiam antes do `up`.
  def down, do: :ok

  defp indice_unico(tabela, colunas, nome) do
    unless indice_unico_existe?(tabela, colunas) do
      recusar_duplicatas!(tabela, colunas)
      create unique_index(tabela, colunas, name: nome)
    end
  end

  defp indice_unico_existe?(tabela, colunas) do
    %{rows: [[existe]]} =
      repo().query!(
        """
        SELECT EXISTS (
          SELECT 1
          FROM pg_index i
          WHERE i.indrelid = to_regclass($1)
            AND i.indisunique
            AND i.indpred IS NULL
            AND i.indexprs IS NULL
            AND (
              SELECT array_agg(a.attname::text ORDER BY a.attname::text)
              FROM pg_attribute a
              WHERE a.attrelid = i.indrelid AND a.attnum = ANY (i.indkey)
            ) = $2::text[]
        )
        """,
        [to_string(tabela), colunas |> Enum.map(&to_string/1) |> Enum.sort()],
        log: false
      )

    existe
  end

  defp recusar_duplicatas!(:pontuacoes_semanais, _colunas), do: :ok

  defp recusar_duplicatas!(tabela, colunas) do
    lista = Enum.join(colunas, ", ")
    consulta = "SELECT #{lista}, count(*) FROM #{tabela} GROUP BY #{lista} HAVING count(*) > 1"
    %{num_rows: repetidas} = repo().query!(consulta, [], log: false)

    if repetidas > 0 do
      raise Ecto.MigrationError,
        message:
          "#{tabela} tem #{repetidas} grupo(s) de linhas repetidas em (#{lista}). " <>
            "Nada foi alterado. Resolva as repetições listadas por esta consulta " <>
            "e rode a migração de novo:\n\n  #{consulta};\n"
    end
  end

  defp unificar_pontuacoes_semanais do
    execute("""
    UPDATE pontuacoes_semanais p
    SET total_pontos = g.total
    FROM (
      SELECT min(id) AS id, sum(total_pontos) AS total
      FROM pontuacoes_semanais
      GROUP BY usuario_id, inicio_semana
      HAVING count(*) > 1
    ) g
    WHERE p.id = g.id
    """)

    execute("""
    DELETE FROM pontuacoes_semanais p
    USING pontuacoes_semanais anterior
    WHERE p.usuario_id = anterior.usuario_id
      AND p.inicio_semana = anterior.inicio_semana
      AND p.id > anterior.id
    """)
  end
end
