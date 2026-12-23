defmodule UfvisionWeb.HorasHTML do
  use UfvisionWeb, :html

  import UfvisionWeb.Formatters
  import UfvisionWeb.TeamComponents, only: [pessoa: 1]
  alias Ufvision.Accounts

  embed_templates "horas_html/*"
end
