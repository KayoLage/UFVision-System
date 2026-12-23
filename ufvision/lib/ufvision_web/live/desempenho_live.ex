defmodule UfvisionWeb.DesempenhoLive do
  @moduledoc """
  Gráficos de entregas (tarefas e horas na sede), da pessoa ou da
  equipe. Quem pode ver o quê vive em `Ufvision.Performance`. Os gráficos são HTML
  e CSS, sem biblioteca.

  `?ver=` é `eu`, `equipe` ou o id de uma pessoa; `?periodo=`, o período.
  """
  use UfvisionWeb, :live_view

  import UfvisionWeb.Formatters, only: [format_hours: 1, month_abbr: 1, weekday_abbr: 1]
  import UfvisionWeb.TeamComponents, only: [parse_id: 1]

  alias Ufvision.{Accounts, Performance, Tasks}

  @periods [
    {:week, "semana", "Semana"},
    {:month, "mes", "Mês"},
    {:semester, "semestre", "Semestre"},
    {:year, "ano", "Ano"},
    {:all, "tudo", "Tudo"}
  ]
  @units %{day: "dia", week: "semana", month: "mês", year: "ano"}

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: Tasks.subscribe()
    user = socket.assigns.current_user
    people = if Accounts.can_view_all?(user), do: Accounts.list_users(), else: []

    {:ok,
     assign(socket,
       page_title: "Desempenho",
       periods: @periods,
       people: Enum.reject(people, &(&1.id == user.id))
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    {period, _, _} =
      Enum.find(@periods, {:semester, nil, nil}, &(elem(&1, 1) == params["periodo"]))

    {:noreply,
     socket |> assign(period: period, scope: parse_scope(params["ver"], socket)) |> load()}
  end

  @impl true
  def handle_event("person", %{"ver" => ver}, socket),
    do: {:noreply, push_patch(socket, to: page_path(ver, socket.assigns.period))}

  @impl true
  def handle_info(:tasks_changed, socket), do: {:noreply, load(socket)}

  # Pessoa que não existe ou que não se pode ver: volta para "eu", sem distinguir.
  defp parse_scope("equipe", _socket), do: :team

  defp parse_scope(raw, socket) do
    id = parse_id(raw)

    if Enum.any?(socket.assigns.people, &(&1.id == id)),
      do: id,
      else: socket.assigns.current_user.id
  end

  defp load(socket) do
    %{current_user: user, scope: scope, period: period} = socket.assigns
    {:ok, report} = Performance.report(user, scope, period)
    assign(socket, report: report, unit: @units[report.unit])
  end

  # ------------------------------------------------------------- Para o template

  defp page_path(ver, period) do
    {_, param, _} = List.keyfind(@periods, period, 0)
    ~p"/desempenho?#{[ver: ver, periodo: param]}"
  end

  defp scope_param(:team, _user), do: "equipe"
  defp scope_param(id, %{id: id}), do: "eu"
  defp scope_param(id, _user), do: id

  defp short_date(date), do: Calendar.strftime(date, "%d/%m")

  # Rótulo curto, embaixo da coluna.
  defp axis_label(%{start: date}, :week), do: weekday_abbr(date)
  defp axis_label(%{start: date, finish: date}, _period), do: short_date(date)
  defp axis_label(bucket, :semester), do: short_date(bucket.start)

  defp axis_label(bucket, _period) do
    if whole_year?(bucket), do: "#{bucket.start.year}", else: month_label(bucket.start)
  end

  # Rótulo completo, na dica e na tabela.
  defp bucket_label(%{start: date, finish: date}, _period),
    do: "#{weekday_abbr(date)}, #{short_date(date)}"

  defp bucket_label(bucket, :semester),
    do: "#{short_date(bucket.start)} a #{short_date(bucket.finish)}"

  defp bucket_label(bucket, period), do: axis_label(bucket, period)

  defp whole_year?(%{start: start, finish: finish}), do: start.month == 1 and finish.month == 12
  defp month_label(date), do: "#{month_abbr(date)}/#{Calendar.strftime(date, "%y")}"

  defp count_label(1), do: "1 tarefa"
  defp count_label(count), do: "#{count} tarefas"

  @doc false
  # Marcas do eixo: 0 e até quatro valores redondos, o último cobrindo o maior dado.
  def ticks(max) do
    step =
      Stream.iterate(1, &(&1 * 10))
      |> Stream.flat_map(&[&1, 2 * &1, 5 * &1])
      |> Enum.find(&(4 * &1 >= max))

    Enum.map(0..max(ceil(max / step), 1), &(&1 * step))
  end

  defp percent(_value, max) when max == 0, do: 0
  defp percent(value, max), do: Float.round(value * 100 / max, 2)

  # --------------------------------------------------------------------- Gráficos

  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :buckets, :list, required: true
  attr :period, :atom, required: true
  attr :field, :atom, required: true
  attr :format, :any, required: true, doc: "valor -> texto"
  attr :unit, :string, required: true

  defp colunas(assigns) do
    max = assigns.buckets |> Enum.map(& &1[assigns.field]) |> Enum.max()
    ticks = ticks(max)

    assigns =
      assign(assigns,
        max: max,
        ticks: ticks,
        top: List.last(ticks),
        # no máximo uns sete rótulos no eixo, contando do mais recente para trás
        label_step: ceil(length(assigns.buckets) / 7),
        last: length(assigns.buckets) - 1
      )

    ~H"""
    <figure class="card grafico" id={@id}>
      <figcaption>
        <h2 class="grafico__titulo">{@title}</h2>
        <span class="texto-secundario">{@unit}</span>
      </figcaption>
      <div class="grafico__area">
        <span
          :for={tick <- @ticks}
          class="grafico__linha"
          style={"bottom: #{percent(tick, @top)}%"}
          aria-hidden="true"
        >
          <span>{tick}</span>
        </span>
        <ol class="grafico__colunas">
          <li :for={{bucket, index} <- Enum.with_index(@buckets)} class="grafico__coluna" tabindex="0">
            <span class="grafico__barra" style={"height: #{percent(bucket[@field], @top)}%"}></span>
            <span
              :if={rem(@last - index, @label_step) == 0}
              class="grafico__rotulo"
              aria-hidden="true"
            >
              {axis_label(bucket, @period)}
            </span>
            <span class={["grafico__dica", index > @last / 2 && "grafico__dica--esquerda"]}>
              <strong>{@format.(bucket[@field])}</strong> {bucket_label(bucket, @period)}
            </span>
          </li>
        </ol>
        <p :if={@max == 0} class="grafico__vazio">Nada neste período ainda.</p>
      </div>
    </figure>
    """
  end

  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :rows, :list, required: true, doc: "lista de {nome, valor}"
  attr :format, :any, required: true

  defp barras(assigns) do
    rows = Enum.sort_by(assigns.rows, fn {name, value} -> {-value, name} end)
    assigns = assign(assigns, rows: rows, max: rows |> Enum.map(&elem(&1, 1)) |> Enum.max())

    ~H"""
    <figure class="card grafico" id={@id}>
      <figcaption>
        <h2 class="grafico__titulo">{@title}</h2>
      </figcaption>
      <ol class="grafico__setores">
        <li :for={{name, value} <- @rows}>
          <span>{name}</span>
          <span class="grafico__trilho">
            <span class="grafico__barra" style={"width: #{percent(value, @max)}%"}></span>
          </span>
          <strong>{@format.(value)}</strong>
        </li>
      </ol>
    </figure>
    """
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_user={@current_user} active={:desempenho}>
      <section class="secao">
        <div class="container">
          <h1>Desempenho</h1>
          <p class="texto-secundario">
            Tarefas entregues e horas na sede. A tarefa conta para quem é o responsável por ela.
          </p>

          <div class="desempenho__filtros">
            <nav class="filtros" aria-label="De quem">
              <.link
                patch={page_path("eu", @period)}
                aria-current={@scope == @current_user.id && "true"}
              >
                Eu
              </.link>
              <.link patch={page_path("equipe", @period)} aria-current={@scope == :team && "true"}>
                Equipe toda
              </.link>
            </nav>
            <form :if={@people != []} id="form-pessoa" phx-change="person" class="desempenho__pessoa">
              <label for="ver" class="sr-only">Ver uma pessoa</label>
              <select id="ver" name="ver">
                <option value="eu">Ver uma pessoa...</option>
                {Phoenix.HTML.Form.options_for_select(Enum.map(@people, &{&1.name, &1.id}), @scope)}
              </select>
            </form>
            <nav class="filtros" aria-label="Período">
              <.link
                :for={{period, _param, label} <- @periods}
                patch={page_path(scope_param(@scope, @current_user), period)}
                aria-current={@period == period && "true"}
              >
                {label}
              </.link>
            </nav>
          </div>

          <dl class="desempenho__numeros">
            <div class="card">
              <dt>Tarefas entregues</dt>
              <dd>{@report.tasks}</dd>
            </div>
            <div class="card">
              <dt>Horas na sede</dt>
              <dd>{format_hours(@report.hours)}</dd>
            </div>
            <div class="card">
              <dt>Entregues no prazo</dt>
              <dd>
                <%= if @report.with_deadline > 0 do %>
                  {round(@report.on_time * 100 / @report.with_deadline)}%
                  <small>{@report.on_time} de {@report.with_deadline} com prazo</small>
                <% else %>
                  – <small>nenhuma tinha prazo</small>
                <% end %>
              </dd>
            </div>
          </dl>

          <div class="desempenho__graficos">
            <.colunas
              id="grafico-tarefas"
              title={"Tarefas entregues por #{@unit}"}
              unit="tarefas"
              buckets={@report.buckets}
              period={@period}
              field={:tasks}
              format={&count_label/1}
            />
            <.colunas
              id="grafico-horas"
              title={"Horas na sede por #{@unit}"}
              unit="horas"
              buckets={@report.buckets}
              period={@period}
              field={:hours}
              format={&format_hours/1}
            />
            <.barras
              :if={@scope == :team}
              id="grafico-setores-tarefas"
              title="Tarefas entregues por setor"
              rows={Enum.map(@report.sectors, &{&1.name, &1.tasks})}
              format={&to_string/1}
            />
            <.barras
              :if={@scope == :team && Accounts.can_view_all?(@current_user)}
              id="grafico-setores-horas"
              title="Horas na sede por setor"
              rows={Enum.map(@report.sectors, &{&1.name, &1.hours})}
              format={&format_hours/1}
            />
          </div>

          <details class="desempenho__tabela">
            <summary>Ver os números em tabela</summary>
            <div class="tabela-wrap">
              <table class="tabela">
                <thead>
                  <tr>
                    <th>Período</th>
                    <th>Tarefas entregues</th>
                    <th>Horas na sede</th>
                  </tr>
                </thead>
                <tbody>
                  <tr :for={bucket <- Enum.reverse(@report.buckets)}>
                    <td>{bucket_label(bucket, @period)}</td>
                    <td>{bucket.tasks}</td>
                    <td>{format_hours(bucket.hours)}</td>
                  </tr>
                </tbody>
              </table>
            </div>
          </details>
        </div>
      </section>
    </Layouts.app>
    """
  end
end
