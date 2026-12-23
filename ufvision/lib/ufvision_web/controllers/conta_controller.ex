defmodule UfvisionWeb.ContaController do
  @moduledoc """
  Minha conta: a pessoa edita os PRÓPRIOS dados (nomes, matrícula e foto) e, em
  outra página, a senha.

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

  def edit(conn, _params),
    do: render_profile(conn, Accounts.change_profile(conn.assigns.current_user))

  def update_profile(conn, %{"perfil" => params}) when is_map(params) do
    case Accounts.update_profile(conn.assigns.current_user, params, uploaded(params["photo"])) do
      {:ok, _user} ->
        conn |> put_flash(:info, "Dados salvos.") |> redirect(to: ~p"/conta")

      {:error, %Ecto.Changeset{} = changeset} ->
        render_profile(conn, changeset)
    end
  end

  def update_profile(conn, _params), do: redirect(conn, to: ~p"/conta")

  def delete_photo(conn, _params) do
    {:ok, _user} = Accounts.remove_photo(conn.assigns.current_user)
    conn |> put_flash(:info, "Foto removida.") |> redirect(to: ~p"/conta")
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

  def edit_password(conn, _params), do: render_password(conn, [])

  def update_password(conn, %{"conta" => %{"current_password" => current} = params})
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
            |> redirect(to: if(user.must_change_password, do: ~p"/ponto", else: ~p"/conta"))

          {:error, %Ecto.Changeset{} = changeset} ->
            render_password(conn, UfvisionWeb.FormErrors.messages(changeset, labels()))
        end

      {:error, retry_ms} ->
        conn
        |> put_status(:too_many_requests)
        |> render_password([
          "Muitas tentativas. Tente novamente em #{max(ceil(retry_ms / 60_000), 1)} min."
        ])
    end
  end

  def update_password(conn, _params), do: render_password(conn, ["Preencha todos os campos."])

  defp render_password(conn, errors) do
    render(conn, :password,
      page_title: "Trocar senha",
      errors: errors,
      forced: conn.assigns.current_user.must_change_password
    )
  end

  defp render_profile(conn, changeset) do
    render(conn, :edit,
      page_title: "Minha conta",
      profile: changeset,
      errors:
        if(changeset.action,
          do: UfvisionWeb.FormErrors.messages(changeset, profile_labels()),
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
