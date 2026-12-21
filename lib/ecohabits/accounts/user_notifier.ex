defmodule Ecohabits.Accounts.UserNotifier do
  @moduledoc """
  E-mails enviados aos usuários: confirmação, acesso e troca de endereço.
  """
  import Swoosh.Email

  alias Ecohabits.Mailer
  alias Ecohabits.Accounts.User

  # Delivers the email using the application mailer.
  defp deliver(recipient, subject, body) do
    email =
      new()
      |> to(recipient)
      |> from({"EcoHabits", remetente()})
      |> subject(subject)
      |> text_body(body)

    with {:ok, _metadata} <- Mailer.deliver(email) do
      {:ok, email}
    end
  end

  defp remetente do
    Application.get_env(:ecohabits, :mail_from, "nao-responda@example.com")
  end

  @doc """
  Deliver instructions to update a user email.
  """
  def deliver_update_email_instructions(user, url) do
    deliver(user.email, "Alteração de e-mail no EcoHabits", """

    ==============================

    Olá, #{user.name || user.email}!

    Para confirmar o novo e-mail, acesse o endereço abaixo:

    #{url}

    Se você não pediu esta alteração, ignore esta mensagem.

    ==============================
    """)
  end

  @doc """
  Deliver instructions to log in with a magic link.
  """
  def deliver_login_instructions(user, url) do
    case user do
      %User{confirmed_at: nil} -> deliver_confirmation_instructions(user, url)
      _ -> deliver_magic_link_instructions(user, url)
    end
  end

  defp deliver_magic_link_instructions(user, url) do
    deliver(user.email, "Acesso ao EcoHabits", """

    ==============================

    Olá, #{user.name || user.email}!

    Para entrar na sua conta, acesse o endereço abaixo:

    #{url}

    Se você não pediu este e-mail, ignore esta mensagem.

    ==============================
    """)
  end

  defp deliver_confirmation_instructions(user, url) do
    deliver(user.email, "Confirme seu e-mail no EcoHabits", """

    ==============================

    Olá, #{user.name || user.email}!

    Para confirmar a sua conta, acesse o endereço abaixo:

    #{url}

    Se você não criou uma conta, ignore esta mensagem.

    ==============================
    """)
  end
end
