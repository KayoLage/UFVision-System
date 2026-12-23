# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

config :ufvision,
  ecto_repos: [Ufvision.Repo],
  generators: [timestamp_type: :utc_datetime]

# Configure the endpoint
config :ufvision, UfvisionWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: UfvisionWeb.ErrorHTML, json: UfvisionWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: Ufvision.PubSub,
  live_view: [signing_salt: "E+miCBmk"]

# Configure LiveView
config :phoenix_live_view,
  # the attribute set on all root tags. Used for Phoenix.LiveView.ColocatedCSS.
  root_tag_attribute: "phx-r"

# Configure the mailer
#
# By default it uses the "Local" adapter which stores the emails
# locally. You can see the emails in your browser, at "/dev/mailbox".
#
# For production it's recommended to configure a different adapter
# at the `config/runtime.exs`.
config :ufvision, Ufvision.Mailer, adapter: Swoosh.Adapters.Local
# Remetente dos e-mails; `nil` quando o servidor não envia (ver runtime.exs)
config :ufvision, :mail_from, "nao-responda@ufvision.com"

# Configure esbuild (the version is required)
config :esbuild,
  version: "0.25.4",
  ufvision: [
    args:
      ~w(js/app.js --bundle --target=es2022 --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# Banco de fusos horários (Tz): usado para exibir horários de Brasília
config :elixir, :time_zone_database, Tz.TimeZoneDatabase

# Sede (LABENGE, UFV): onde a entrada do ponto é aceita. Ver Ufvision.Headquarters.
config :ufvision, Ufvision.Headquarters,
  latitude: -20.765253747523502,
  longitude: -42.86829557764488,
  radius_m: 200

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"
