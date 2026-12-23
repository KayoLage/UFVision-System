defmodule UfvisionWeb.RegistrosController do
  @moduledoc """
  Correção de registros de ponto de um membro, feita por quem tem permissão
  (capitão: qualquer membro; capitão de setor: membros do próprio setor).

  Rotas protegidas. A regra de permissão vive em `Accounts.can_manage_hours?/2`
  (e é conferida de novo dentro de `Attendance`); aqui só buscamos os dados.
  Id inexistente, malformado ou sem permissão têm a MESMA resposta, para não
  revelar quais ids existem.

  Os formulários enviam horário de Brasília (`UfvisionWeb.DateTimeField`) e a justificativa.
  """
  use UfvisionWeb, :controller

  alias Ufvision.{Accounts, Attendance}
  alias UfvisionWeb.DateTimeField

  # Página do membro: todos os registros + histórico de ajustes.
  def show(conn, %{"user_id" => user_id} = params) do
    with_target(conn, user_id, fn target ->
      render(conn, :show,
        page_title: "Registros de #{target.name}",
        target: target,
        history:
          Attendance.paginate_entries(target, UfvisionWeb.Pagination.parse_page(params["pagina"])),
        edits: Attendance.list_edits(target),
        now: DateTime.utc_now()
      )
    end)
  end

  def new(conn, %{"user_id" => user_id}) do
    with_target(conn, user_id, fn target ->
      render_form(conn, :new, target, nil, Attendance.change_entry_form(nil))
    end)
  end

  def create(conn, %{"user_id" => user_id, "registro" => params}) when is_map(params) do
    params = DateTimeField.join(params, ["clock_in", "clock_out"])

    with_target(conn, user_id, fn target ->
      case Attendance.create_entry(conn.assigns.current_user, target, params) do
        {:ok, _entry} ->
          conn
          |> put_flash(:info, "Registro criado.")
          |> redirect(to: ~p"/horas/membros/#{target.id}")

        {:error, %Ecto.Changeset{} = changeset} ->
          render_form(conn, :new, target, nil, changeset)

        {:error, _other} ->
          denied(conn)
      end
    end)
  end

  def create(conn, _params), do: denied(conn)

  def edit(conn, %{"id" => id}) do
    with_entry(conn, id, fn entry ->
      render_form(conn, :edit, entry.user, entry, Attendance.change_entry_form(entry))
    end)
  end

  def update(conn, %{"id" => id, "registro" => params}) when is_map(params) do
    params = DateTimeField.join(params, ["clock_in", "clock_out"])

    with_entry(conn, id, fn entry ->
      case Attendance.update_entry(conn.assigns.current_user, entry, params) do
        {:ok, _entry} ->
          conn
          |> put_flash(:info, "Registro corrigido.")
          |> redirect(to: ~p"/horas/membros/#{entry.user_id}")

        {:error, %Ecto.Changeset{} = changeset} ->
          render_form(conn, :edit, entry.user, entry, changeset)

        {:error, _other} ->
          denied(conn)
      end
    end)
  end

  def update(conn, _params), do: denied(conn)

  # ---------------------------------------------------------------- Auxiliares

  defp render_form(conn, action, target, entry, changeset) do
    render(conn, action,
      page_title: if(entry, do: "Corrigir registro", else: "Novo registro manual"),
      target: target,
      entry: entry,
      changeset: changeset
    )
  end

  defp with_target(conn, raw_id, fun) do
    editor = conn.assigns.current_user

    with {:ok, id} <- parse_id(raw_id),
         %Accounts.User{} = target <- Accounts.get_user(id),
         true <- Accounts.can_manage_hours?(editor, target) do
      fun.(target)
    else
      _ -> denied(conn)
    end
  end

  defp with_entry(conn, raw_id, fun) do
    editor = conn.assigns.current_user

    with {:ok, id} <- parse_id(raw_id),
         %Attendance.TimeEntry{} = entry <- Attendance.get_entry(id),
         true <- Accounts.can_manage_hours?(editor, entry.user),
         false <- is_nil(entry.clock_out_at) do
      fun.(entry)
    else
      _ -> denied(conn)
    end
  end

  defp parse_id(raw) when is_binary(raw) do
    case Integer.parse(raw) do
      {id, ""} when id > 0 -> {:ok, id}
      _ -> :error
    end
  end

  defp parse_id(_raw), do: :error

  defp denied(conn) do
    conn
    |> put_flash(:error, "Registro não encontrado ou sem permissão para alterá-lo.")
    |> redirect(to: ~p"/horas")
  end
end
