defmodule Ufvision.Absences do
  @moduledoc """
  Contexto das justificativas de falta.

  Regras:

    * Qualquer membro justifica a PRÓPRIA falta (o `user_id` vem da sessão). O
      orientador não tem falta a justificar.
    * A falta pode apontar para uma reunião marcada (a data vem dela) ou, se ela
      não estiver no sistema, só para uma data.
    * Capitães (geral e de setor) e orientadores veem as justificativas de todos; os demais,
      só as suas (decidido aqui, via `Accounts.can_view_all?/1`).
  """
  import Ecto.Query, warn: false

  alias Ufvision.{Accounts, Clock, Meetings, Repo}
  alias Ufvision.Accounts.User
  alias Ufvision.Absences.Justification

  @doc "Justificativas visíveis para `viewer`, da mais recente para a mais antiga."
  def list_justifications(%User{} = viewer) do
    query =
      from j in Justification,
        order_by: [desc: j.inserted_at, desc: j.id],
        preload: [:user, :meeting]

    query =
      if Accounts.can_view_all?(viewer),
        do: query,
        else: from(j in query, where: j.user_id == ^viewer.id)

    Repo.all(query)
  end

  @doc "Changeset vazio para o formulário."
  def change_justification(attrs \\ %{}) do
    Justification.changeset(%Justification{}, attrs)
  end

  @doc """
  Registra a justificativa de `user`. Retorna `{:ok, justification}`,
  `{:error, changeset}` ou `{:error, :forbidden}`.

  Com `meeting_id`, a reunião precisa ser uma das `Meetings.list_justifiable/2`.
  """
  def create_justification(user, attrs, now \\ DateTime.utc_now())

  def create_justification(%User{role: :advisor}, _attrs, _now), do: {:error, :forbidden}

  def create_justification(%User{} = user, attrs, now) do
    attrs = Map.new(attrs, fn {key, value} -> {to_string(key), value} end)

    case Map.get(attrs, "meeting_id") do
      blank when blank in [nil, ""] ->
        insert_justification(%Justification{user_id: user.id}, attrs, now)

      meeting_id ->
        user
        |> Meetings.list_justifiable(now)
        |> Enum.find(&(to_string(&1.id) == to_string(meeting_id)))
        |> case do
          nil ->
            {:error, unavailable(attrs, now)}

          meeting ->
            attrs = Map.put(attrs, "meeting_date", Clock.today(meeting.starts_at))

            insert_justification(
              %Justification{user_id: user.id, meeting_id: meeting.id},
              attrs,
              now
            )
        end
    end
  end

  defp insert_justification(justification, attrs, now) do
    justification |> Justification.changeset(attrs, now) |> Repo.insert()
  end

  defp unavailable(attrs, now) do
    changeset = Justification.changeset(%Justification{}, attrs, now)
    changeset = Ecto.Changeset.add_error(changeset, :meeting_id, "não está disponível")
    %{changeset | action: :insert}
  end
end
