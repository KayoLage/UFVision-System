defmodule UfvisionWeb.CalendarioLive do
  @moduledoc """
  Calendário com os prazos das tarefas e as reuniões, por mês, semana ou dia.

  Tudo fica na URL: `?ver=` é `mes`, `semana` ou `dia`; `?dia=`, qualquer data do
  período (AAAA-MM-DD); `?setor=`, o filtro das outras telas da equipe.
  """
  use UfvisionWeb, :live_view

  import UfvisionWeb.Formatters
  import UfvisionWeb.TeamComponents

  alias Ufvision.{Accounts, Clock, Meetings, Tasks}
  alias Ufvision.Meetings.Meeting
  alias Ufvision.Tasks.Task

  # {visão, valor na URL, nome, "anterior", "próximo"}
  @views [
    {:month, "mes", "Mês", "Mês anterior", "Próximo mês"},
    {:week, "semana", "Semana", "Semana anterior", "Próxima semana"},
    {:day, "dia", "Dia", "Dia anterior", "Próximo dia"}
  ]

  # No mês cabem poucos por dia; o resto vira "mais N", que abre o dia.
  @per_cell 3

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket) do
      Tasks.subscribe()
      Meetings.subscribe()
    end

    {:ok,
     assign(socket,
       page_title: "Calendário",
       views: @views,
       per_cell: @per_cell,
       sectors: Accounts.sectors_by_name()
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    %{sectors: sectors, current_user: user} = socket.assigns
    {view, _, _, _, _} = Enum.find(@views, hd(@views), &(elem(&1, 1) == params["ver"]))

    {:noreply,
     socket
     |> assign(
       view: view,
       date: parse_date(params["dia"]) || Clock.today(),
       filter: parse_filter(params["setor"], sectors, user)
     )
     |> load()}
  end

  @impl true
  # Evento forjado: não há o que fazer.
  def handle_event(_event, _params, socket), do: {:noreply, socket}

  @impl true
  def handle_info(message, socket) when message in [:tasks_changed, :meetings_changed],
    do: {:noreply, load(socket)}

  defp load(socket) do
    %{view: view, date: date, filter: filter} = socket.assigns
    {first, last} = range(view, date)

    # reuniões antes dos prazos: elas têm hora, eles valem o dia todo
    items = Meetings.list_between(filter, first, last) ++ Tasks.list_due(filter, first, last)

    assign(socket,
      today: Clock.today(),
      days: Enum.to_list(Date.range(first, last)),
      items: Enum.group_by(items, &day_of/1)
    )
  end

  defp day_of(%Meeting{starts_at: starts_at}), do: Clock.today(starts_at)
  defp day_of(%Task{due_on: due_on}), do: due_on

  # Um ano absurdo no endereço cai em hoje, em vez de estourar a conta das datas.
  defp parse_date(raw) when is_binary(raw) do
    case Date.from_iso8601(raw) do
      {:ok, %Date{year: year} = date} when year in 2000..2100 -> date
      _ -> nil
    end
  end

  defp parse_date(_raw), do: nil

  # O mês vai do domingo antes do dia 1º ao sábado depois do último dia.
  defp range(:month, date) do
    {Date.beginning_of_week(Date.beginning_of_month(date), :sunday),
     Date.end_of_week(Date.end_of_month(date), :sunday)}
  end

  defp range(:week, date),
    do: {Date.beginning_of_week(date, :sunday), Date.end_of_week(date, :sunday)}

  defp range(:day, date), do: {date, date}

  # ------------------------------------------------------------- Para o template

  defp calendar_path(view, date, filter),
    do: ~p"/calendario?#{query(view, date) ++ [setor: filter_param(filter)]}"

  defp query(view, date),
    do: [ver: @views |> List.keyfind(view, 0) |> elem(1), dia: to_string(date)]

  defp step(date, view, amount), do: Date.shift(date, [{view, amount}])

  defp title(:month, date), do: "#{String.capitalize(month_name(date))} de #{date.year}"

  defp title(:week, date) do
    {first, last} = range(:week, date)

    start =
      cond do
        first.year != last.year -> long_date(first)
        first.month != last.month -> "#{first.day} de #{month_name(first)}"
        true -> first.day
      end

    "#{start} a #{long_date(last)}"
  end

  defp title(:day, date), do: "#{String.capitalize(weekday_name(date))}, #{long_date(date)}"

  defp long_date(date), do: "#{date.day} de #{month_name(date)} de #{date.year}"

  # Mês escrito no cabeçalho da semana: no primeiro dia dela e onde o mês vira.
  defp month_mark(%Date{day: 1, month: 1} = day, _first), do: "#{month_abbr(day)} #{day.year}"
  defp month_mark(%Date{day: 1} = day, _first), do: month_abbr(day)
  defp month_mark(day, day), do: month_abbr(day)
  defp month_mark(_day, _first), do: nil

  defp day_label(day, items) do
    count =
      case length(items) do
        0 -> "nada marcado"
        1 -> "1 item"
        n -> "#{n} itens"
      end

    "#{day.day} de #{month_name(day)}: #{count}"
  end

  defp late?(task, today), do: task.status != :done and Date.before?(task.due_on, today)

  # Reunião de um setor só leva a cor dele; a de vários, a do site.
  defp meeting_color(%Meeting{sectors: [sector]}), do: "--cor-setor: #{sector.color}"
  defp meeting_color(_meeting), do: nil

  attr :item, :map, required: true, doc: "reunião ou tarefa"
  attr :sectors, :map, required: true
  attr :today, Date, required: true
  attr :filter, :string, required: true
  attr :details, :boolean, default: false

  defp evento(%{item: %Meeting{}} = assigns) do
    ~H"""
    <.link
      navigate={~p"/reunioes/#{@item}?#{[setor: filter_param(@filter)]}"}
      class="evento evento--reuniao"
      style={meeting_color(@item)}
      title={@item.title}
    >
      <span class="evento__titulo">
        <span class="sr-only">Reunião: </span>
        <time :if={!@details}>{format_time(@item.starts_at)}</time>
        {@item.title}
      </span>
      <span :if={@details} class="evento__detalhe">
        {format_interval(@item.starts_at, @item.duration_minutes)} · {place(@item)}
      </span>
    </.link>
    """
  end

  defp evento(%{item: %Task{}} = assigns) do
    ~H"""
    <.link
      navigate={~p"/tarefas/#{@item}?#{[setor: filter_param(@filter)]}"}
      class={[
        "evento evento--tarefa",
        @item.status == :done && "evento--feita",
        late?(@item, @today) && "evento--atrasada"
      ]}
      style={"--cor-setor: #{@sectors[@item.sector].color}"}
      title={@item.title}
    >
      <span class="evento__titulo"><span class="sr-only">Prazo: </span>{@item.title}</span>
      <span :if={@details} class="evento__detalhe">
        <.avatar :if={@item.assignee} user={@item.assignee} sector={@sectors[@item.sector]} />
        <%= cond do %>
          <% @item.status == :done -> %>
            Entregue
          <% late?(@item, @today) -> %>
            Atrasada
          <% true -> %>
            Prazo
        <% end %>
        · {@item.sector}
      </span>
    </.link>
    """
  end
end
