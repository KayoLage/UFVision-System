defmodule Ufvision.Attendance do
  @moduledoc """
  Contexto do ponto: registrar entrada/saída da sede e somar horas.

  Regras (herdadas do `ponto.js` do front-end, agora garantidas no servidor):

    * Esqueceu de bater a saída? Todo registro aberto há mais de
      `max_open_hours/0` (12h) é fechado automaticamente com saída = entrada + 12h
      e marcado como `auto_closed`. O fechamento acontece "sob demanda", antes de
      qualquer leitura ou comando de ponto (`close_stale_entries/1`).
    * Cada membro tem no máximo UM registro aberto (sem saída). Quem garante
      isso é um índice único parcial no banco, então vale até com cliques
      simultâneos.
    * Pelo site, a entrada só vale na sede (`clock_in_on_site/3`). A saída é sempre
      aceita, mas fica marcada quando não dá para confirmar o local.
    * "Hoje", "semana" (começa no domingo) e "mês" usam o horário de Brasília.
    * Uma visita entra no total do período em que a ENTRADA aconteceu. Visitas
      em andamento contam o tempo até agora.
    * Correções: o capitão (qualquer membro) e o capitão de setor (membros do
      próprio setor) podem corrigir ou criar registros de ponto, SEMPRE com
      justificativa. Cada ajuste vira uma linha de auditoria (`EntryEdit`).
      Regra de quem pode: `Accounts.can_manage_hours?/2`.
    * Todas as funções recebem o usuário como argumento: nunca há como mexer
      no ponto de outra pessoa.
    * O relatório de horas (`hours_report/3`) aplica a regra de visibilidade:
      só os capitães veem a equipe toda; os demais veem só a si.
  """
  import Ecto.Query, warn: false

  alias Ufvision.{Accounts, Clock, Headquarters, Repo}
  alias Ufvision.Accounts.User
  alias Ufvision.Attendance.{EntryEdit, EntryForm, TimeEntry}

  # Tempo máximo que um registro pode ficar aberto antes do fechamento automático.
  @max_open_hours 12

  def max_open_hours, do: @max_open_hours

  @doc """
  Fecha automaticamente os registros abertos há mais de `max_open_hours/0` horas
  (de qualquer membro): saída = entrada + 12h e `auto_closed = true`.
  Retorna quantos foram fechados.

  É uma única instrução UPDATE, barata e idempotente, então é chamada antes de
  cada leitura/comando de ponto em vez de depender de um processo em segundo plano.
  """
  def close_stale_entries(now \\ DateTime.utc_now()) do
    max_seconds = @max_open_hours * 3600
    cutoff = DateTime.add(now, -max_seconds)

    {count, _} =
      Repo.update_all(
        from(e in TimeEntry,
          where: is_nil(e.clock_out_at) and e.clock_in_at <= ^cutoff,
          update: [
            set: [
              clock_out_at: fragment("? + make_interval(secs => ?)", e.clock_in_at, ^max_seconds),
              auto_closed: true
            ]
          ]
        ),
        []
      )

    count
  end

  # ----------------------------------------------------------------- Consultas

  @doc "Registro aberto (sem saída) do usuário, ou `nil`."
  def get_open_entry(%User{id: user_id}, now \\ DateTime.utc_now()) do
    close_stale_entries(now)

    Repo.one(from e in TimeEntry, where: e.user_id == ^user_id and is_nil(e.clock_out_at))
  end

  @doc "Todos os registros do usuário, do mais recente para o mais antigo."
  def list_entries(%User{id: user_id}) do
    Repo.all(
      from e in TimeEntry,
        where: e.user_id == ^user_id,
        order_by: [desc: e.clock_in_at, desc: e.id],
        preload: :edits
    )
  end

  @entries_per_page 30

  @doc """
  Uma página dos registros do usuário, do mais recente para o mais antigo.

  Nada é apagado: o histórico inteiro continua no banco, só a tela mostra
  `#{@entries_per_page}` por vez. `page` é limitado ao intervalo válido
  (valor absurdo vira a primeira/última página).

  Retorna `%{entries: [...], page: n, total_pages: n, total: n}`.
  """
  def paginate_entries(%User{id: user_id}, page \\ 1, per_page \\ @entries_per_page) do
    total = Repo.aggregate(from(e in TimeEntry, where: e.user_id == ^user_id), :count)
    total_pages = max(div(total + per_page - 1, per_page), 1)
    page = page |> max(1) |> min(total_pages)

    entries =
      Repo.all(
        from e in TimeEntry,
          where: e.user_id == ^user_id,
          order_by: [desc: e.clock_in_at, desc: e.id],
          limit: ^per_page,
          offset: ^((page - 1) * per_page),
          preload: :edits
      )

    %{entries: entries, page: page, total_pages: total_pages, total: total}
  end

  @doc "Registro por id (com o dono carregado), ou `nil`."
  def get_entry(id) do
    Repo.one(from e in TimeEntry, where: e.id == ^id, preload: :user)
  end

  @doc "Histórico de ajustes dos registros de `target`, do mais recente para o mais antigo."
  def list_edits(%User{id: user_id}) do
    Repo.all(
      from ed in EntryEdit,
        join: e in assoc(ed, :time_entry),
        where: e.user_id == ^user_id,
        order_by: [desc: ed.inserted_at, desc: ed.id],
        preload: [:editor]
    )
  end

  # ------------------------------------------------------------------- Comandos

  @doc """
  Registra a entrada de quem está na sede. `location` é o que o navegador
  informou (`nil` se não informou).

  Retorna `{:ok, entry}`, `{:error, :already_clocked_in}` ou o `{:error, motivo}`
  de `Headquarters.check/1`.
  """
  def clock_in_on_site(%User{} = user, location, now \\ DateTime.utc_now()) do
    with {:ok, distance} <- Headquarters.check(location) do
      open_entry(user, now, %TimeEntry{clock_in_distance_m: distance})
    end
  end

  @doc """
  Registra a entrada SEM conferir o local. O site usa `clock_in_on_site/3`.
  `now` existe para permitir testes com horário fixo.

  Retorna `{:ok, entry}`, `{:error, :already_clocked_in}` se já houver uma
  entrada em aberto ou `{:error, :forbidden}` para o orientador, que não bate ponto.
  """
  def clock_in(%User{} = user, now \\ DateTime.utc_now()), do: open_entry(user, now, %TimeEntry{})

  defp open_entry(%User{role: :advisor}, _now, _entry), do: {:error, :forbidden}

  defp open_entry(user, now, entry) do
    # Um registro esquecido não pode impedir uma nova entrada.
    close_stale_entries(now)

    attrs = %{user_id: user.id, clock_in_at: DateTime.truncate(now, :second)}

    entry
    |> TimeEntry.clock_in_changeset(attrs)
    |> Repo.insert()
    |> case do
      {:ok, entry} ->
        {:ok, entry}

      {:error, %Ecto.Changeset{} = changeset} ->
        if open_entry_conflict?(changeset),
          do: {:error, :already_clocked_in},
          else: {:error, changeset}
    end
  end

  @doc """
  Registra a saída com a localização informada pelo navegador. Longe da sede ou
  sem localização, a saída vale do mesmo jeito, com `clock_out_verified: false`.
  Mesmo retorno de `clock_out/2`.
  """
  def clock_out_with_location(%User{} = user, location, now \\ DateTime.utc_now()) do
    {verified, distance} =
      case Headquarters.check(location) do
        {:ok, distance} -> {true, distance}
        {:error, {:too_far, distance}} -> {false, distance}
        {:error, _reason} -> {false, nil}
      end

    close_entry(user, now, clock_out_verified: verified, clock_out_distance_m: distance)
  end

  @doc """
  Registra a saída do registro aberto, sem conferir o local.

  Retorna `{:ok, entry}`, `{:error, :not_clocked_in}` (não há entrada aberta)
  ou `{:error, changeset}`.
  """
  def clock_out(%User{} = user, now \\ DateTime.utc_now()), do: close_entry(user, now, [])

  defp close_entry(user, now, location_fields) do
    case get_open_entry(user, now) do
      nil ->
        {:error, :not_clocked_in}

      %TimeEntry{} = entry ->
        entry
        |> TimeEntry.clock_out_changeset(%{clock_out_at: DateTime.truncate(now, :second)})
        |> Ecto.Changeset.change(location_fields)
        |> Repo.update()
    end
  end

  # ------------------------------------------------- Correção / criação manual

  @doc """
  Formulário (changeset) para corrigir `entry`, já preenchido com os horários
  atuais em horário de Brasília. Sem `entry`, devolve um formulário vazio.
  """
  def change_entry_form(entry_or_nil, attrs \\ %{})

  def change_entry_form(%TimeEntry{} = entry, attrs) do
    form = %EntryForm{
      clock_in: Clock.to_local_naive(entry.clock_in_at),
      clock_out: entry.clock_out_at && Clock.to_local_naive(entry.clock_out_at)
    }

    EntryForm.changeset(form, attrs)
  end

  def change_entry_form(nil, attrs), do: EntryForm.changeset(%EntryForm{}, attrs)

  @doc """
  Corrige a entrada/saída de `entry`. Só `Accounts.can_manage_hours?/2` pode.

  Retorna `{:ok, entry}`, `{:error, :forbidden}`, `{:error, :open_entry}`
  (registro em andamento: quem fecha é o próprio membro, ao bater a saída) ou
  `{:error, changeset}` (dados inválidos, justificativa faltando, horário
  sobreposto a outro registro do membro).

  A correção e a linha de auditoria são gravadas na mesma transação. Um
  registro fechado automaticamente deixa de ser `auto_closed` após corrigido.
  """
  def update_entry(%User{} = editor, %TimeEntry{} = entry, attrs, now \\ DateTime.utc_now()) do
    entry = Repo.preload(entry, :user)

    cond do
      not Accounts.can_manage_hours?(editor, entry.user) ->
        {:error, :forbidden}

      is_nil(entry.clock_out_at) ->
        {:error, :open_entry}

      true ->
        with {:ok, form} <- validated_form(entry.user, attrs, entry.id, now) do
          {clock_in, clock_out} = to_utc_range(form)

          Ecto.Multi.new()
          |> Ecto.Multi.update(
            :entry,
            Ecto.Changeset.change(entry,
              clock_in_at: clock_in,
              clock_out_at: clock_out,
              auto_closed: false,
              clock_out_verified: nil
            )
          )
          |> Ecto.Multi.insert(:audit, fn %{entry: saved} ->
            audit(:edited, saved, editor, form.reason, entry)
          end)
          |> run_adjustment()
        end
    end
  end

  @doc """
  Cria um registro manual para `target` (ex.: o membro esqueceu de bater a
  entrada). Mesmas regras de permissão, validação e auditoria de `update_entry/4`.
  """
  def create_entry(%User{} = editor, %User{} = target, attrs, now \\ DateTime.utc_now()) do
    if Accounts.can_manage_hours?(editor, target) do
      with {:ok, form} <- validated_form(target, attrs, nil, now) do
        {clock_in, clock_out} = to_utc_range(form)

        Ecto.Multi.new()
        |> Ecto.Multi.insert(
          :entry,
          %TimeEntry{user_id: target.id, clock_in_at: clock_in, clock_out_at: clock_out}
        )
        |> Ecto.Multi.insert(:audit, fn %{entry: saved} ->
          audit(:created, saved, editor, form.reason, nil)
        end)
        |> run_adjustment()
      end
    else
      {:error, :forbidden}
    end
  end

  defp validated_form(%User{} = owner, attrs, except_entry_id, now) do
    changeset = EntryForm.changeset(%EntryForm{}, attrs, now)

    changeset =
      if changeset.valid?,
        do: validate_no_overlap(changeset, owner, except_entry_id, now),
        else: changeset

    case Ecto.Changeset.apply_action(changeset, :insert) do
      {:ok, form} -> {:ok, form}
      {:error, changeset} -> {:error, changeset}
    end
  end

  # Dois registros do mesmo membro não podem se sobrepor (senão a mesma hora
  # contaria duas vezes). Um registro em andamento conta até `now`.
  defp validate_no_overlap(changeset, %User{id: user_id}, except_entry_id, now) do
    {clock_in, clock_out} = to_utc_range(Ecto.Changeset.apply_changes(changeset))
    now = DateTime.truncate(now, :second)

    query =
      from e in TimeEntry,
        where:
          e.user_id == ^user_id and e.clock_in_at < ^clock_out and
            coalesce(e.clock_out_at, ^now) > ^clock_in

    query = if except_entry_id, do: from(e in query, where: e.id != ^except_entry_id), else: query

    if Repo.exists?(query),
      do:
        Ecto.Changeset.add_error(
          changeset,
          :clock_in,
          "se sobrepõe a outro registro deste membro"
        ),
      else: changeset
  end

  defp to_utc_range(%EntryForm{clock_in: clock_in, clock_out: clock_out}) do
    {Clock.local_to_utc(clock_in), Clock.local_to_utc(clock_out)}
  end

  defp audit(action, %TimeEntry{} = saved, %User{} = editor, reason, old_entry) do
    %EntryEdit{
      time_entry_id: saved.id,
      editor_id: editor.id,
      action: action,
      reason: reason,
      old_clock_in_at: old_entry && old_entry.clock_in_at,
      old_clock_out_at: old_entry && old_entry.clock_out_at,
      new_clock_in_at: saved.clock_in_at,
      new_clock_out_at: saved.clock_out_at
    }
  end

  defp run_adjustment(multi) do
    case Repo.transaction(multi) do
      {:ok, %{entry: entry}} -> {:ok, entry}
      {:error, _step, reason, _changes} -> {:error, reason}
    end
  end

  # -------------------------------------------------------------------- Duração

  @doc "Duração em segundos. Registro aberto conta até `now`."
  def duration_seconds(%TimeEntry{} = entry, now \\ DateTime.utc_now()) do
    finished_at = entry.clock_out_at || now
    max(DateTime.diff(finished_at, entry.clock_in_at), 0)
  end

  @doc "Duração em horas decimais (ex.: 1.5 = 1h30)."
  def duration_hours(%TimeEntry{} = entry, now \\ DateTime.utc_now()) do
    duration_seconds(entry, now) / 3600
  end

  # --------------------------------------------------------------------- Resumo

  @doc """
  Totais em horas decimais: `%{today: _, week: _, month: _}`.
  """
  def summary(%User{id: user_id}, now \\ DateTime.utc_now()) do
    close_stale_entries(now)

    today_start = Clock.beginning_of_day(now)
    week_start = Clock.beginning_of_week(now)
    month_start = Clock.beginning_of_month(now)

    # A semana pode ter começado no mês anterior: buscamos desde o mais antigo.
    earliest = Enum.min([week_start, month_start], DateTime)
    entries = list_entries_since(user_id, earliest)

    %{
      today: total_hours(entries, today_start, now),
      week: total_hours(entries, week_start, now),
      month: total_hours(entries, month_start, now)
    }
  end

  defp list_entries_since(user_id, %DateTime{} = since) do
    Repo.all(from e in TimeEntry, where: e.user_id == ^user_id and e.clock_in_at >= ^since)
  end

  defp total_hours(entries, since, now) do
    entries
    |> Enum.filter(fn entry -> DateTime.compare(entry.clock_in_at, since) != :lt end)
    |> Enum.map(&duration_seconds(&1, now))
    |> Enum.sum()
    |> Kernel./(3600)
  end

  # ------------------------------------------------------------ Relatório (Fase 5)

  @doc """
  Relatório de horas por membro, do que mais contribuiu para o que menos.

  `period` é `:week` (desde o domingo), `:month` ou `:all`. Retorna uma lista de
  `%{user: user, visits: n, hours: horas_decimais, on_site: boolean}`.

  REGRA DE PERMISSÃO (fica aqui, não no controller): se `viewer` não puder ver
  todos (`Accounts.can_view_all?/1`), a lista traz apenas ele mesmo, não importa
  o que venha na URL.

  Quem saiu da equipe ou virou orientador só aparece nos períodos em que tem visitas.

  `on_site` indica se o membro está na sede AGORA (registro aberto), mesmo que
  a entrada tenha sido antes do período filtrado.
  """
  def hours_report(%User{} = viewer, period, now \\ DateTime.utc_now())
      when period in [:week, :month, :all] do
    close_stale_entries(now)

    users = visible_users(viewer)
    user_ids = Enum.map(users, & &1.id)

    entries_by_user =
      user_ids
      |> entries_for_users(period_start(period, now))
      |> Enum.group_by(& &1.user_id)

    on_site = open_user_ids(user_ids)

    users
    |> Enum.map(fn user ->
      entries = Map.get(entries_by_user, user.id, [])

      %{
        user: user,
        visits: length(entries),
        hours: entries |> Enum.map(&duration_seconds(&1, now)) |> Enum.sum() |> Kernel./(3600),
        on_site: MapSet.member?(on_site, user.id)
      }
    end)
    |> Enum.filter(&(participates?(&1.user) or &1.visits > 0))
    |> Enum.sort_by(&{-&1.hours, &1.user.name})
  end

  defp participates?(user), do: Accounts.active?(user) and user.role != :advisor

  defp visible_users(%User{} = viewer) do
    if Accounts.can_view_all?(viewer),
      do: Accounts.list_users() ++ Accounts.list_former_users(),
      else: [viewer]
  end

  defp period_start(:week, now), do: Clock.beginning_of_week(now)
  defp period_start(:month, now), do: Clock.beginning_of_month(now)
  defp period_start(:all, _now), do: nil

  defp entries_for_users(user_ids, since) do
    query = from e in TimeEntry, where: e.user_id in ^user_ids

    query =
      if since, do: from(e in query, where: e.clock_in_at >= ^since), else: query

    Repo.all(query)
  end

  defp open_user_ids(user_ids) do
    Repo.all(
      from e in TimeEntry,
        where: e.user_id in ^user_ids and is_nil(e.clock_out_at),
        select: e.user_id
    )
    |> MapSet.new()
  end

  # O índice único parcial do banco devolve erro no campo :user_id.
  defp open_entry_conflict?(%Ecto.Changeset{errors: errors}) do
    Enum.any?(errors, fn
      {:user_id, {_message, opts}} -> opts[:constraint] == :unique
      _other -> false
    end)
  end
end
