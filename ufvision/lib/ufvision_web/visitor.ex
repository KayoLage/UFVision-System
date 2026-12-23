defmodule UfvisionWeb.Visitor do
  @moduledoc "De onde veio a requisição, para os limites de tentativas."

  @doc """
  Endereço de quem fez a requisição. Atrás de um proxy (ex.: Render), todos chegam
  com o IP dele, então o `x-forwarded-for` entra junto e inteiro: um visitante pode
  inventar o começo do cabeçalho, e com isso escapar do próprio limite, mas não
  consegue se passar por outra pessoa e bloqueá-la.
  """
  def address(conn) do
    {conn.remote_ip, Plug.Conn.get_req_header(conn, "x-forwarded-for")}
  end
end
