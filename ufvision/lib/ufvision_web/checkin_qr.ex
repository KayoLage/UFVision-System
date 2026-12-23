defmodule UfvisionWeb.CheckinQr do
  @moduledoc """
  QR Code da sede, que libera o registro de entrada. São três peças assinadas:

    1. **Chave da tela** (`screen_key/1`): link que o capitão ou um chefe abre no
       computador da sede. Funciona sem login, para ninguém deixar a própria conta
       aberta num computador compartilhado. Vale enquanto quem gerou tiver o cargo.
    2. **Código do QR** (`token/0`): muda a cada minuto na tela.
    3. **Leitura** (`put_scan/1`): quem lê um código válido ganha, na própria
       sessão, alguns minutos para registrar a entrada (dá tempo de fazer login).
  """
  import Plug.Conn, only: [put_session: 3]

  alias Ufvision.Accounts
  alias UfvisionWeb.Endpoint

  @screen_max_age 30 * 24 * 60 * 60
  # o código fica 60 s na tela; a folga cobre quem leu no último segundo
  @rotate_every 60
  @token_max_age @rotate_every + 30
  @scan_max_age 5 * 60

  def rotate_every, do: @rotate_every

  # -------------------------------------------------------------------- Tela

  def screen_key(user), do: Phoenix.Token.sign(Endpoint, "hq screen", user.id)

  def valid_screen_key?(key) do
    with {:ok, user_id} <-
           Phoenix.Token.verify(Endpoint, "hq screen", key, max_age: @screen_max_age),
         %Accounts.User{} = user <- Accounts.get_user(user_id) do
      Accounts.can_show_qr?(user)
    else
      _ -> false
    end
  end

  # ------------------------------------------------------------------ Código

  @doc "`opts` existe para testes (`signed_at`)."
  def token(opts \\ []), do: Phoenix.Token.sign(Endpoint, "hq qr", true, opts)

  def valid_token?(token) do
    match?({:ok, _}, Phoenix.Token.verify(Endpoint, "hq qr", token, max_age: @token_max_age))
  end

  @doc "SVG do QR Code de `text`, em preto no branco (legível nos dois temas)."
  def svg(text) do
    text |> EQRCode.encode(:m) |> EQRCode.svg(viewbox: true, background_color: "#fff")
  end

  # ----------------------------------------------------------------- Leitura

  def put_scan(conn), do: put_session(conn, :qr_scanned_at, System.system_time(:second))

  @doc "Segundos que restam para registrar a entrada (0: precisa ler o QR de novo)."
  def scan_seconds_left(%{"qr_scanned_at" => scanned_at}) when is_integer(scanned_at) do
    max(scanned_at + @scan_max_age - System.system_time(:second), 0)
  end

  def scan_seconds_left(_session), do: 0
end
