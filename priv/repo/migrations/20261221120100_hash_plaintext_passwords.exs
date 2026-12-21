defmodule Ecohabits.Repo.Migrations.HashPlaintextPasswords do
  @moduledoc """
  Gera o hash das senhas que estavam gravadas em texto puro.

  O login aceitava senhas em texto puro em `users.hashed_password`. Esse caminho
  foi removido, e esta migração evita que contas nessa situação percam o acesso:
  a senha continua a mesma, só passa a ser guardada como hash.

  Valores que começam com `$` já são hashes e não são tocados.
  """
  use Ecto.Migration

  import Ecto.Query

  def up do
    from(u in "users",
      where: not is_nil(u.hashed_password) and u.hashed_password != "",
      where: not like(u.hashed_password, "$%"),
      select: {u.id, u.hashed_password}
    )
    |> repo().all(log: false)
    |> Enum.each(fn {id, senha} ->
      repo().update_all(
        from(u in "users", where: u.id == ^id),
        [set: [hashed_password: Pbkdf2.hash_pwd_salt(senha)]],
        log: false
      )
    end)
  end

  # Um hash não pode ser revertido, e não haveria motivo para isso.
  def down, do: :ok
end
