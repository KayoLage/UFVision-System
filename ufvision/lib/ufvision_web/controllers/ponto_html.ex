defmodule UfvisionWeb.PontoHTML do
  use UfvisionWeb, :html

  import UfvisionWeb.Formatters
  import UfvisionWeb.Pagination, only: [pagination: 1]
  alias Ufvision.Attendance

  embed_templates "ponto_html/*"
end
