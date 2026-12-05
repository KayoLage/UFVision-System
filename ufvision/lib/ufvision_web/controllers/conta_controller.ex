defmodule UfvisionWeb.ContaController do
  @moduledoc """
  Troca da PRÓPRIA senha. Fica fora do bloqueio de senha provisória (é para cá
  que quem acabou de receber uma senha provisória é mandado).

  Exige a senha atual. Como isso permite adivinhar a senha atual, há um limite
  de tentativas por usuário (mesma ideia do login).
  """
  use UfvisionWeb, :controller

  alias Ufvision.{Accounts, RateLimiter}
  alias UfvisionWeb.Auth

  @limit 5
  @window :timer.minutes(10)

  def edit(conn, _params), do: render_form(conn, [])

  def update(conn, %{"conta" => %{"current_password" => current} = params})
      when is_map(params) and is_binary(current) do
    user = conn.assigns.current_user
    key = {:change_password, user.id}

    case RateLimiter.check(key, @limit, @window) do
      :ok ->
        case Accounts.change_password(user, current, params) do
          {:ok, updated} ->
            RateLimiter.reset(key)

            # Auth.login renova a sessão (boa prática depois de trocar credencial).
            conn
            |> Auth.login(updated)
            |> put_flash(:info, "Senha alterada.")
            |> redirect(to: ~p"/ponto")

          {:error, %Ecto.Changeset{} = changeset} ->
            render_form(conn, UfvisionWeb.FormErrors.messages(changeset, labels()))
        end

      {:error, retry_ms} ->
        conn
        |> put_status(:too_many_requests)
        |> render_form([
          "Muitas tentativas. Tente novamente em #{max(ceil(retry_ms / 60_000), 1)} min."
        ])
    end
  end

  def update(conn, _params), do: render_form(conn, ["Preencha todos os campos."])

  defp render_form(conn, errors) do
    render(conn, :edit,
      page_title: "Trocar senha",
      errors: errors,
      forced: conn.assigns.current_user.must_change_password
    )
  end

  defp labels do
    %{
      current_password: "Senha atual",
      password: "Nova senha",
      password_confirmation: "Confirmação"
    }
  end
end
