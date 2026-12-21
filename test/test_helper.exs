ExUnit.start()

# As categorias são dados de referência. Gravá-las antes dos testes evita que
# transações paralelas esperem umas pelas outras no índice único de `nome`.
Ecohabits.Habitos.criar_categorias_padrao()

Ecto.Adapters.SQL.Sandbox.mode(Ecohabits.Repo, :manual)
