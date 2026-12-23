defmodule Ufvision.Meetings do
  @moduledoc """
  Contexto das reuniões da equipe.

  Regras:

    * Os capitães (geral e de setor) marcam reuniões e convidam qualquer
      combinação de setores (todos = reunião geral).
    * Quem marcou e o capitão geral editam e cancelam.
    * Todos da equipe veem todas as reuniões, filtráveis por setor convidado.
    * Toda mudança é avisada por PubSub (`subscribe/0`).
  """
  import Ecto.Query, warn: false

  alias Ufvision.{Accounts, Clock, Repo}
  alias Ufvision.Accounts.User
  alias Ufvision.Meetings.Meeting

  @topic "meetings"
  @past_limit 30
  @justifiable_days 60

  @doc "Quem assina recebe `:meetings_changed` a cada mudança."
  def subscribe, do: Phoenix.PubSub.subscribe(Ufvision.PubSub, @topic)

  # ---------------------------------------------------------------- Permissões

  def can_schedule?(%User{role: role}), do: role in [:captain, :sector_head]

  def can_manage?(%User{role: :captain}, %Meeting{}), do: true

  def can_manage?(%User{id: id} = user, %Meeting{creator_id: id}), do: can_schedule?(user)
  def can_manage?(%User{}, %Meeting{}), do: false

  # ----------------------------------------------------------------- Consultas

  @doc "Reuniões futuras ou em andamento, a mais próxima primeiro. `sector` nil: todas."
  def list_upcoming(sector \\ nil, now \\ DateTime.utc_now()) do
    from(m in for_sector(sector),
      where: fragment("? + make_interval(mins => ?)", m.starts_at, m.duration_minutes) > ^now,
      order_by: [m.starts_at, m.id]
    )
    |> Repo.all()
  end

  @doc "As últimas #{@past_limit} reuniões encerradas, a mais recente primeiro."
  def list_past(sector \\ nil, now \\ DateTime.utc_now()) do
    from(m in for_sector(sector),
      where: fragment("? + make_interval(mins => ?)", m.starts_at, m.duration_minutes) <= ^now,
      order_by: [desc: m.starts_at, desc: m.id],
      limit: @past_limit
    )
    |> Repo.all()
  end

  @doc "Reuniões que começam de `first` a `last` (dias de Brasília). `sector` nil: todas."
  def list_between(sector, %Date{} = first, %Date{} = last) do
    from(m in for_sector(sector),
      where: m.starts_at >= ^midnight(first) and m.starts_at < ^midnight(Date.add(last, 1)),
      order_by: [m.starts_at, m.id]
    )
    |> Repo.all()
  end

  defp midnight(date), do: date |> NaiveDateTime.new!(~T[00:00:00]) |> Clock.local_to_utc()

  @doc """
  Reuniões em que `user` pode justificar falta: convidaram um setor dele e são de
  hoje ou dos últimos #{@justifiable_days} dias.
  """
  def list_justifiable(%User{} = user, now \\ DateTime.utc_now()) do
    from = now |> DateTime.add(-@justifiable_days, :day) |> Clock.beginning_of_day()
    today = Clock.today(now)

    from(m in for_sectors(Accounts.sectors_of(user)),
      where: m.starts_at >= ^from,
      order_by: [desc: m.starts_at]
    )
    |> Repo.all()
    |> Enum.filter(&(Date.compare(Clock.today(&1.starts_at), today) != :gt))
  end

  @doc "Reunião por id (com setores e quem marcou), ou `nil`."
  def get_meeting(id), do: Repo.one(from m in for_sector(nil), where: m.id == ^id)

  defp for_sector(nil), do: from(m in Meeting, preload: [:sectors, :creator])

  defp for_sector(sector), do: for_sectors([sector])

  # Subconsulta, e não join: a reunião que convida dois dos setores vem uma vez só.
  defp for_sectors(sectors) do
    invited = from s in "meeting_sectors", where: s.sector in ^sectors, select: s.meeting_id
    from m in for_sector(nil), where: m.id in subquery(invited)
  end

  # ------------------------------------------------------------------ Comandos

  @doc "Changeset do formulário, já preenchido quando a reunião existe."
  def change_meeting(%Meeting{} = meeting, attrs \\ %{}) do
    meeting |> with_form_fields() |> Meeting.changeset(attrs)
  end

  def create_meeting(%User{} = actor, attrs, now \\ DateTime.utc_now()) do
    if can_schedule?(actor) do
      %Meeting{creator_id: actor.id, sectors: []}
      |> Meeting.changeset(attrs, now)
      |> put_sectors()
      |> Repo.insert()
      |> notify()
    else
      {:error, :forbidden}
    end
  end

  def update_meeting(%User{} = actor, %Meeting{} = meeting, attrs, now \\ DateTime.utc_now()) do
    if can_manage?(actor, meeting) do
      meeting
      |> with_form_fields()
      |> Meeting.changeset(attrs, now)
      |> put_sectors()
      |> Repo.update(stale_error_field: :title, stale_error_message: "a reunião foi cancelada")
      |> notify()
    else
      {:error, :forbidden}
    end
  end

  def delete_meeting(%User{} = actor, %Meeting{} = meeting) do
    if can_manage?(actor, meeting) do
      # allow_stale: outra pessoa pode ter cancelado antes; o resultado é o mesmo
      meeting |> Repo.delete(allow_stale: true) |> notify()
    else
      {:error, :forbidden}
    end
  end

  # ---------------------------------------------------------------- Auxiliares

  defp with_form_fields(%Meeting{id: nil} = meeting), do: meeting

  defp with_form_fields(%Meeting{} = meeting) do
    %{
      meeting
      | starts_at_local: Clock.to_local_naive(meeting.starts_at),
        sector_names: Enum.map(meeting.sectors, & &1.name)
    }
  end

  defp put_sectors(changeset) do
    names = changeset |> Ecto.Changeset.get_field(:sector_names) |> Enum.uniq()
    sectors = Enum.filter(Accounts.list_sectors(), &(&1.name in names))

    if length(sectors) == length(names),
      do: Ecto.Changeset.put_assoc(changeset, :sectors, sectors),
      else: Ecto.Changeset.add_error(changeset, :sector_names, "setor inexistente")
  end

  defp notify({:ok, _} = result) do
    Phoenix.PubSub.broadcast(Ufvision.PubSub, @topic, :meetings_changed)
    result
  end

  defp notify(error), do: error
end
