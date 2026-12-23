defmodule UfvisionWeb.ContaController do
  @moduledoc """
  Minha conta: a pessoa edita os PRÓPRIOS dados (nomes, matrícula e foto) e a senha.

  A troca de senha fica fora do bloqueio de senha provisória (é para cá
  que quem acabou de receber uma senha provisória é mandado).

  Exige a senha atual. Como isso permite adivinhar a senha atual, há um limite
  de tentativas por usuário (mesma ideia do login).
  """
  use UfvisionWeb, :controller

  import UfvisionWeb.TeamComponents, only: [parse_id: 1]

  alias Ufvision.{Accounts, RateLimiter}
  alias UfvisionWeb.Auth

  @limit 5
  @window :timer.minutes(10)

  def edit(conn, _params), do: render_form(conn, [])

  def update_profile(conn, %{"perfil" => params}) when is_map(params) do
    case Accounts.update_profile(conn.assigns.current_user, params, uploaded(params["photo"])) do
      {:ok, _user} ->
        conn |> put_flash(:info, "Dados salvos.") |> redirect(to: ~p"/conta/senha")

      {:error, %Ecto.Changeset{} = changeset} ->
        render_form(conn, [], changeset)
    end
  end

  def update_profile(conn, _params), do: redirect(conn, to: ~p"/conta/senha")

  def delete_photo(conn, _params) do
    {:ok, _user} = Accounts.remove_photo(conn.assigns.current_user)
    conn |> put_flash(:info, "Foto removida.") |> redirect(to: ~p"/conta/senha")
  end

  @doc "Foto de um membro, só para quem está logado (ver o router)."
  def photo(conn, %{"id" => raw_id}) do
    with id when is_integer(id) <- parse_id(raw_id),
         %{content: content, content_type: type} <- Accounts.get_photo(id) do
      conn
      |> put_resp_content_type(type, nil)
      # o endereço muda com a foto (?v=), então o navegador pode guardá-la
      |> put_resp_header("cache-control", "private, max-age=31536000, immutable")
      |> send_resp(200, content)
    else
      _ -> send_resp(conn, 404, "")
    end
  end

  defp uploaded(%Plug.Upload{path: path}), do: File.read!(path)
  defp uploaded(_none), do: nil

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

  defp render_form(conn, errors, profile \\ nil) do
    user = conn.assigns.current_user
    profile = profile || Accounts.change_profile(user)

    render(conn, :edit,
      page_title: if(user.must_change_password, do: "Trocar senha", else: "Minha conta"),
      errors: errors,
      forced: user.must_change_password,
      profile: profile,
      profile_errors:
        if(profile.action,
          do: UfvisionWeb.FormErrors.messages(profile, profile_labels()),
          else: []
        )
    )
  end

  defp profile_labels do
    %{
      name: "Nome completo",
      display_name: "Nome de usuário exibido",
      registration_number: "Matrícula",
      photo: "Foto"
    }
  end

  defp labels do
    %{
      current_password: "Senha atual",
      password: "Nova senha",
      password_confirmation: "Confirmação"
    }
  end
end
