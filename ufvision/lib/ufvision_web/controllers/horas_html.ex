defmodule UfvisionWeb.HorasHTML do
  use UfvisionWeb, :html

  import UfvisionWeb.Formatters
  alias Ufvision.Accounts

  embed_templates "horas_html/*"
end
