import Config

# config/runtime.exs is executed for all environments, including
# during releases. It is executed after compilation and before the
# system starts, so it is typically used to load production configuration
# and secrets from environment variables or elsewhere. Do not define
# any compile-time configuration in here, as it won't be applied.
# The block below contains prod specific runtime configuration.

# ## Using releases
#
# If you use `mix release`, you need to explicitly enable the server
# by passing the PHX_SERVER=true when you start it:
#
#     PHX_SERVER=true bin/ecohabits start
#
# Alternatively, you can use `mix phx.gen.release` to generate a `bin/server`
# script that automatically sets the env var above.
if System.get_env("PHX_SERVER") do
  config :ecohabits, EcohabitsWeb.Endpoint, server: true
end

# ## Banco de dados
#
# A ordem de prioridade é SUPABASE_DATABASE_URL, DATABASE_URL e, por fim, as
# variáveis DB_*. Em desenvolvimento, sem nenhuma delas, usa um Postgres local.
if config_env() in [:dev, :prod] do
  env = fn nome ->
    case System.get_env(nome) do
      vazio when vazio in [nil, ""] -> nil
      valor -> valor
    end
  end

  inteiro = fn nome, padrao -> String.to_integer(env.(nome) || padrao) end

  supabase_url = env.("SUPABASE_DATABASE_URL")

  url_por_partes =
    if env.("DB_USERNAME") && env.("DB_PASSWORD") && env.("DB_HOST") && env.("DB_NAME") do
      usuario = URI.encode_www_form(env.("DB_USERNAME"))
      senha = URI.encode_www_form(env.("DB_PASSWORD"))
      porta = env.("DB_PORT") || "5432"
      "ecto://#{usuario}:#{senha}@#{env.("DB_HOST")}:#{porta}/#{env.("DB_NAME")}"
    end

  url_local =
    if config_env() == :dev, do: "ecto://postgres:postgres@localhost/ecohabits_dev"

  database_url =
    supabase_url || env.("DATABASE_URL") || url_por_partes || url_local ||
      raise """
      Banco de dados não configurado. Defina DATABASE_URL, SUPABASE_DATABASE_URL
      ou o conjunto DB_USERNAME, DB_PASSWORD, DB_HOST e DB_NAME.
      Exemplo: ecto://USUARIO:SENHA@HOST/BANCO
      """

  # Com SSL ligado, o certificado do servidor é sempre verificado, a menos que
  # DATABASE_SSL_VERIFY=none seja definido de forma explícita. O Supabase assina os
  # certificados com uma autoridade própria: baixe o arquivo no painel do projeto e
  # aponte DATABASE_SSL_CACERTFILE para ele.
  ssl =
    cond do
      is_nil(supabase_url) and env.("DATABASE_SSL") not in ~w(true 1) -> false
      env.("DATABASE_SSL_VERIFY") == "none" -> [verify: :verify_none]
      cacertfile = env.("DATABASE_SSL_CACERTFILE") -> [cacertfile: cacertfile]
      true -> true
    end

  config :ecohabits, Ecohabits.Repo,
    url: database_url,
    ssl: ssl,
    pool_size: inteiro.("POOL_SIZE", if(config_env() == :dev, do: "4", else: "10")),
    queue_target: inteiro.("QUEUE_TARGET", "50"),
    queue_interval: inteiro.("QUEUE_INTERVAL", "1000"),
    timeout: inteiro.("DB_TIMEOUT", "15000"),
    socket_options: if(env.("ECTO_IPV6") in ~w(true 1), do: [:inet6], else: [])

  # O pooler do Supabase (pgbouncer em modo transação) não aceita prepared
  # statements nomeados.
  if supabase_url, do: config(:ecohabits, Ecohabits.Repo, prepare: :unnamed)
end

if config_env() == :prod do
  # The secret key base is used to sign/encrypt cookies and other secrets.
  # A default value is used in config/dev.exs and config/test.exs but you
  # want to use a different value for prod and you most likely don't want
  # to check this value into version control, so we use an environment
  # variable instead.
  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise """
      environment variable SECRET_KEY_BASE is missing.
      You can generate one by calling: mix phx.gen.secret
      """

  host = System.get_env("PHX_HOST") || "example.com"
  port = String.to_integer(System.get_env("PORT") || "4000")

  config :ecohabits, :dns_cluster_query, System.get_env("DNS_CLUSTER_QUERY")

  config :ecohabits, EcohabitsWeb.Endpoint,
    url: [host: host, port: 443, scheme: "https"],
    http: [
      # Enable IPv6 and bind on all interfaces.
      # Set it to  {0, 0, 0, 0, 0, 0, 0, 1} for local network only access.
      # See the documentation on https://hexdocs.pm/bandit/Bandit.html#t:options/0
      # for details about using IPv6 vs IPv4 and loopback vs public addresses.
      ip: {0, 0, 0, 0, 0, 0, 0, 0},
      port: port
    ],
    secret_key_base: secret_key_base

  # ## SSL Support
  #
  # To get SSL working, you will need to add the `https` key
  # to your endpoint configuration:
  #
  #     config :ecohabits, EcohabitsWeb.Endpoint,
  #       https: [
  #         ...,
  #         port: 443,
  #         cipher_suite: :strong,
  #         keyfile: System.get_env("SOME_APP_SSL_KEY_PATH"),
  #         certfile: System.get_env("SOME_APP_SSL_CERT_PATH")
  #       ]
  #
  # The `cipher_suite` is set to `:strong` to support only the
  # latest and more secure SSL ciphers. This means old browsers
  # and clients may not be supported. You can set it to
  # `:compatible` for wider support.
  #
  # `:keyfile` and `:certfile` expect an absolute path to the key
  # and cert in disk or a relative path inside priv, for example
  # "priv/ssl/server.key". For all supported SSL configuration
  # options, see https://hexdocs.pm/plug/Plug.SSL.html#configure/1
  #
  # We also recommend setting `force_ssl` in your config/prod.exs,
  # ensuring no data is ever sent via http, always redirecting to https:
  #
  #     config :ecohabits, EcohabitsWeb.Endpoint,
  #       force_ssl: [hsts: true]
  #
  # Check `Plug.SSL` for all available options in `force_ssl`.

  # ## E-mail
  #
  # Sem um provedor configurado, os envios são só registrados no log (sem o corpo,
  # que contém links de acesso). O login por senha funciona normalmente; a
  # confirmação e a troca de e-mail dependem de um provedor.
  if from = System.get_env("MAIL_FROM"), do: config(:ecohabits, :mail_from, from)

  if mailgun_api_key = System.get_env("MAILGUN_API_KEY") do
    config :ecohabits, Ecohabits.Mailer,
      adapter: Swoosh.Adapters.Mailgun,
      api_key: mailgun_api_key,
      domain: System.fetch_env!("MAILGUN_DOMAIN")
  else
    config :ecohabits, Ecohabits.Mailer, adapter: Swoosh.Adapters.Logger
  end
end
