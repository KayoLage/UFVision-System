defmodule UfvisionWeb.ContaController do
  @moduledoc """
  Minha conta: a pessoa troca a PRÓPRIA senha e preenche a própria matrícula.

  A troca de senha fica fora do bloqueio de senha provisória (é para cá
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

  def update_registration_number(conn, %{"matricula" => params}) when is_map(params) do
    case Accounts.update_registration_number(conn.assigns.current_user, params) do
      {:ok, _user} ->
        conn |> put_flash(:info, "Matrícula salva.") |> redirect(to: ~p"/conta/senha")

      {:error, %Ecto.Changeset{} = changeset} ->
        render_form(conn, [], changeset)
    end
  end

  def update_registration_number(conn, _params), do: redirect(conn, to: ~p"/conta/senha")

  def update(conn, %{"conta" => %{"current_password" => current} = params})
      when is_map(params) and is_binary(current) do
    user = conn.assigns.current_user
    key = {:change_password, user.id}

    case RateLimiter.check(key, @limit, @window) do
      :ok ->
        case Accounts.change_password(user, current, params) do
          {:ok, updated} ->
            RateLimiter.reset(key)

            # A troca encerra as sessões abertas em outros aparelhos; esta é renovada.
            Auth.disconnect_live(updated)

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

  defp render_form(conn, errors, registration \\ nil) do
    user = conn.assigns.current_user
    registration = registration || Accounts.change_registration_number(user)

    render(conn, :edit,
      page_title: if(user.must_change_password, do: "Trocar senha", else: "Minha conta"),
      errors: errors,
      forced: user.must_change_password,
      registration: registration,
      registration_errors:
        if(registration.action,
          do: UfvisionWeb.FormErrors.messages(registration, %{registration_number: "Matrícula"}),
          else: []
        )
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
