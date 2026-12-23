defmodule UfvisionWeb.QrController do
  @moduledoc """
  Destino do QR Code da sede. Rota pública: a leitura fica guardada na sessão e,
  se preciso, a pessoa faz login depois sem ter que ler de novo.
  """
  use UfvisionWeb, :controller

  alias UfvisionWeb.CheckinQr

  def scan(conn, %{"token" => token}) do
    if CheckinQr.valid_token?(token) do
      conn |> CheckinQr.put_scan() |> redirect(to: ~p"/ponto")
    else
      conn
      |> put_flash(:error, "Este QR Code venceu. Leia de novo o que está na tela da sede.")
      |> redirect(to: ~p"/ponto")
    end
  end
end
