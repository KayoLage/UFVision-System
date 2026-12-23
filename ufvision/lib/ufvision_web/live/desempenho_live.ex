defmodule UfvisionWeb.DesempenhoLive do
  @moduledoc """
  Gráficos de entregas por semana (tarefas e horas na sede), da pessoa ou da
  equipe. Quem pode ver o quê vive em `Ufvision.Performance`. Os gráficos são HTML
  e CSS, sem biblioteca.

  `?ver=` é `eu`, `equipe` ou o id de uma pessoa; `?semanas=`, o período.
  """
  use UfvisionWeb, :live_view

  import UfvisionWeb.Formatters, only: [format_hours: 1]
  import UfvisionWeb.TeamComponents, only: [parse_id: 1]

  alias Ufvision.{Accounts, Performance, Tasks}

  @periods [4, 12, 26]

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
    weeks = Enum.find(@periods, 12, &(to_string(&1) == params["semanas"]))

    {:noreply,
     socket |> assign(weeks: weeks, scope: parse_scope(params["ver"], socket)) |> load()}
  end

  @impl true
  def handle_event("person", %{"ver" => ver}, socket),
    do: {:noreply, push_patch(socket, to: page_path(ver, socket.assigns.weeks))}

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
    %{current_user: user, scope: scope, weeks: weeks} = socket.assigns
    {:ok, report} = Performance.report(user, scope, weeks)
    assign(socket, report: report)
  end

  # ------------------------------------------------------------- Para o template

  defp page_path(ver, weeks), do: ~p"/desempenho?#{[ver: ver, semanas: weeks]}"

  defp scope_param(:team, _user), do: "equipe"
  defp scope_param(id, %{id: id}), do: "eu"
  defp scope_param(id, _user), do: id

  defp short_date(date), do: Calendar.strftime(date, "%d/%m")

  defp week_label(start), do: "#{short_date(start)} a #{short_date(Date.add(start, 6))}"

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
  attr :weeks, :list, required: true
  attr :field, :atom, required: true
  attr :format, :any, required: true, doc: "valor -> texto"
  attr :unit, :string, required: true

  defp colunas(assigns) do
    max = assigns.weeks |> Enum.map(& &1[assigns.field]) |> Enum.max()
    ticks = ticks(max)

    assigns =
      assign(assigns,
        max: max,
        ticks: ticks,
        top: List.last(ticks),
        # no máximo uns seis rótulos no eixo, contando da semana atual para trás
        label_step: ceil(length(assigns.weeks) / 6),
        last: length(assigns.weeks) - 1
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
          <li :for={{week, index} <- Enum.with_index(@weeks)} class="grafico__coluna" tabindex="0">
            <span class="grafico__barra" style={"height: #{percent(week[@field], @top)}%"}></span>
            <span
              :if={rem(@last - index, @label_step) == 0}
              class="grafico__semana"
              aria-hidden="true"
            >
              {short_date(week.start)}
            </span>
            <span class={["grafico__dica", index > @last / 2 && "grafico__dica--esquerda"]}>
              <strong>{@format.(week[@field])}</strong> {week_label(week.start)}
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
            Tarefas entregues e horas na sede, por semana. A tarefa conta para quem é o responsável por ela.
          </p>

          <div class="desempenho__filtros">
            <nav class="filtros" aria-label="De quem">
              <.link
                patch={page_path("eu", @weeks)}
                aria-current={@scope == @current_user.id && "true"}
              >
                Eu
              </.link>
              <.link patch={page_path("equipe", @weeks)} aria-current={@scope == :team && "true"}>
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
                :for={weeks <- @periods}
                patch={page_path(scope_param(@scope, @current_user), weeks)}
                aria-current={@weeks == weeks && "true"}
              >
                {weeks} semanas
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
              title="Tarefas entregues por semana"
              unit="tarefas"
              weeks={@report.weeks}
              field={:tasks}
              format={&count_label/1}
            />
            <.colunas
              id="grafico-horas"
              title="Horas na sede por semana"
              unit="horas"
              weeks={@report.weeks}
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
                    <th>Semana</th>
                    <th>Tarefas entregues</th>
                    <th>Horas na sede</th>
                  </tr>
                </thead>
                <tbody>
                  <tr :for={week <- Enum.reverse(@report.weeks)}>
                    <td>{week_label(week.start)}</td>
                    <td>{week.tasks}</td>
                    <td>{format_hours(week.hours)}</td>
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
