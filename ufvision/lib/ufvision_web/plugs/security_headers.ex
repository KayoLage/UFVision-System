defmodule UfvisionWeb.Plugs.SecurityHeaders do
  @moduledoc """
  Cabeçalhos de segurança de toda resposta.

  A política de conteúdo (CSP) é a segunda barreira contra XSS: o navegador só
  executa os arquivos do próprio site e os `<script>` com o `nonce` desta resposta
  (`@csp_nonce`). Um script que alguém conseguisse gravar em um texto não rodaria.
  Os atributos `style=` dos templates continuam permitidos.
  """
  import Plug.Conn

  def init(opts), do: opts

  def call(conn, _opts) do
    nonce = 18 |> :crypto.strong_rand_bytes() |> Base.url_encode64()

    conn
    |> assign(:csp_nonce, nonce)
    |> put_resp_header("content-security-policy", policy(conn, nonce))
    |> put_resp_header("x-frame-options", "SAMEORIGIN")
    |> put_resp_header("x-content-type-options", "nosniff")
  end

  defp policy(conn, nonce) do
    # Nem todo navegador entende que 'self' vale também para o WebSocket do LiveView.
    scheme = if conn.scheme == :https, do: "wss", else: "ws"
    port = if conn.port in [80, 443], do: "", else: ":#{conn.port}"
    socket = "#{scheme}://#{conn.host}#{port}"

    Enum.join(
      [
        "default-src 'self'",
        "script-src 'self' 'nonce-#{nonce}'",
        "style-src 'self' 'unsafe-inline'",
        # data: ícones do CSS; blob: prévia da foto antes de enviar
        "img-src 'self' data: blob:",
        "connect-src 'self' #{socket}",
        "object-src 'none'",
        "base-uri 'self'",
        "form-action 'self'",
        "frame-ancestors 'self'"
      ],
      "; "
    )
  end
end
