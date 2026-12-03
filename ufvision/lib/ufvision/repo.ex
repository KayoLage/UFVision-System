defmodule Ufvision.Repo do
  use Ecto.Repo,
    otp_app: :ufvision,
    adapter: Ecto.Adapters.Postgres
end
