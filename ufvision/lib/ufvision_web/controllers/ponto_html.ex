defmodule UfvisionWeb.PontoHTML do
  use UfvisionWeb, :html

  import UfvisionWeb.Formatters
  alias Ufvision.Attendance

  embed_templates "ponto_html/*"
end
