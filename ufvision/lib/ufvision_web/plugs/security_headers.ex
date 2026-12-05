
defmodule UfvisionWeb.Plugs.SecurityHeaders do
  # Adiciona cabeçalhos HTTP de segurança às respostas da aplicação.

  import Plug.Conn

  def init(opts), do: opts

  def call(conn, _opts) do
    conn
    |> put_resp_header("x-frame-options", "SAMEORIGIN")
    |> put_resp_header("x-content-type-options", "nosniff")
  end
end
