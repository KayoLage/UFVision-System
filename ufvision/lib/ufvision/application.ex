defmodule Ufvision.Application do
  # See https://elixir.hexdocs.pm/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      UfvisionWeb.Telemetry,
      Ufvision.Repo,
      Ufvision.RateLimiter,
      {DNSCluster, query: Application.get_env(:ufvision, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: Ufvision.PubSub},
      {Task.Supervisor, name: Ufvision.TaskSupervisor},
      # Start a worker by calling: Ufvision.Worker.start_link(arg)
      # {Ufvision.Worker, arg},
      # Start to serve requests, typically the last entry
      UfvisionWeb.Endpoint
    ]

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Ufvision.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    UfvisionWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
