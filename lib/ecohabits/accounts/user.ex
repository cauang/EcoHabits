defmodule Ecohabits.Accounts.User do
  use Ecto.Schema
  import Ecto.Changeset

  schema "users" do
    field :email, :string
    field :name, :string
    field :bio, :string
    field :password, :string, virtual: true, redact: true
    field :hashed_password, :string, redact: true
    field :confirmed_at, :utc_datetime
    field :authenticated_at, :utc_datetime, virtual: true
    field :points, :integer, default: 0

    timestamps(type: :utc_datetime)
  end

  def email_changeset(user, attrs, opts \\ []) do
    user
    |> cast(attrs, [:email])
    |> validate_email(opts)
    |> validate_email_changed(opts)
  end

  defp validate_email_changed(changeset, opts) do
    if Keyword.get(opts, :validate_unique, true) and not changed?(changeset, :email) do
      add_error(changeset, :email, "é igual ao atual")
    else
      changeset
    end
  end

  def registration_changeset(user, attrs, opts \\ []) do
    user
    |> cast(attrs, [:name, :email, :password])
    |> validate_name()
    |> validate_confirmation(:password, message: "as senhas não são iguais")
    |> validate_email(opts)
    |> validate_password(opts)
  end

  # O e-mail fica de fora: trocá-lo exige reautenticação e confirmação, o que é
  # feito em `email_changeset/3` pela tela de configurações da conta.
  def profile_changeset(user, attrs) do
    user
    |> cast(attrs, [:name, :bio])
    |> validate_name()
    |> validate_length(:bio, max: 160)
  end

  defp validate_name(changeset) do
    changeset
    |> validate_required([:name])
    |> validate_length(:name, max: 160)
  end

  defp validate_email(changeset, opts) do
    changeset =
      changeset
      |> validate_required([:email])
      |> validate_format(:email, ~r/^[^@,;\s]+@[^@,;\s]+$/, message: "formato de e-mail inválido")
      |> validate_length(:email, max: 160)

    if Keyword.get(opts, :validate_unique, true) do
      changeset
      |> unsafe_validate_unique(:email, Ecohabits.Repo)
      |> unique_constraint(:email)
    else
      changeset
    end
  end

  def password_changeset(user, attrs, opts \\ []) do
    user
    |> cast(attrs, [:password])
    |> validate_confirmation(:password, message: "as senhas não são iguais")
    |> validate_password(opts)
  end

  defp validate_password(changeset, opts) do
    changeset
    |> validate_required([:password])
    |> validate_length(:password, min: 12, max: 72)
    |> maybe_hash_password(opts)
  end

  defp maybe_hash_password(changeset, opts) do
    hash_password? = Keyword.get(opts, :hash_password, true)
    password = get_change(changeset, :password)

    if hash_password? && password && changeset.valid? do
      changeset
      |> put_change(:hashed_password, Pbkdf2.hash_pwd_salt(password))
      |> delete_change(:password)
    else
      changeset
    end
  end

  def confirm_changeset(user) do
    now = DateTime.utc_now(:second)
    change(user, confirmed_at: now)
  end

  # Só aceita hashes gerados pelo Pbkdf2. Comparar a senha digitada com um valor
  # em outro formato transformaria o conteúdo da coluna em uma senha válida.
  def valid_password?(%__MODULE__{hashed_password: "$pbkdf2" <> _ = hash}, password)
      when byte_size(password) > 0 do
    Pbkdf2.verify_pass(password, hash)
  end

  def valid_password?(_, _) do
    Pbkdf2.no_user_verify()
    false
  end
end
