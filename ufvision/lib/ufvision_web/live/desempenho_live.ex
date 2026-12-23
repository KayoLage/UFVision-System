defmodule UfvisionWeb.DesempenhoLive do
  @moduledoc """
  Gráficos de entregas (tarefas e horas na sede), da pessoa ou da
  equipe. Quem pode ver o quê vive em `Ufvision.Performance`. Os gráficos são HTML,
  CSS e SVG, sem biblioteca: linha para a evolução no tempo e radar para o perfil
  da pessoa diante da média, ou para o peso de cada setor na equipe.

  `?ver=` é `eu`, `equipe` ou o id de uma pessoa; `?periodo=`, o período.
  """
  use UfvisionWeb, :live_view

  import UfvisionWeb.Formatters, only: [format_hours: 1, month_abbr: 1, weekday_abbr: 1]
  import UfvisionWeb.TeamComponents, only: [avatar: 1, parse_id: 1, pessoa: 1]

  alias Ufvision.{Accounts, Clock, Performance, Tasks}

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

    {:ok,
     assign(socket,
       page_title: "Desempenho",
       periods: @periods,
       sectors: Accounts.sectors_by_name(),
       people: Enum.reject(Performance.list_people(user), &(&1.id == user.id))
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    {period, _, _} =
      Enum.find(@periods, {:semester, nil, nil}, &(elem(&1, 1) == params["periodo"]))

    {:noreply,
     socket
     |> assign(period: period, scope: parse_scope(params["ver"], socket), choosing: false)
     |> load()}
  end

  @impl true
  def handle_event("toggle_people", _params, socket),
    do: {:noreply, update(socket, :choosing, &(!&1))}

  def handle_event("close_people", _params, socket),
    do: {:noreply, assign(socket, choosing: false)}

  # Evento forjado: não há o que fazer.
  def handle_event(_event, _params, socket), do: {:noreply, socket}

  @impl true
  def handle_info(:tasks_changed, socket), do: {:noreply, load(socket)}

  # Pessoa que não existe ou que não se pode ver: volta para "eu", sem distinguir.
  defp parse_scope("equipe", _socket), do: :team

  defp parse_scope(raw, socket) do
    id = parse_id(raw)

    if Enum.any?(socket.assigns.people, &(&1.id == id)),
      do: id,
      else: own_scope(socket.assigns.current_user)
  end

  # O orientador não tem entregas: a página dele começa na equipe.
  defp own_scope(%{role: :advisor}), do: :team
  defp own_scope(user), do: user.id

  defp load(socket) do
    %{current_user: user, scope: scope, period: period} = socket.assigns

    case Performance.report(user, scope, period) do
      {:ok, report} ->
        assign(socket, report: report, unit: @units[report.unit], today: Clock.today())

      # a pessoa mudou de setor com a tela aberta
      {:error, :forbidden} ->
        socket |> assign(scope: own_scope(user)) |> load()
    end
  end

  # ------------------------------------------------------------- Para o template

  defp page_path(ver, period) do
    {_, param, _} = List.keyfind(@periods, period, 0)
    ~p"/desempenho?#{[ver: ver, periodo: param]}"
  end

  defp scope_param(:team, _user), do: "equipe"
  defp scope_param(id, %{id: id}), do: "eu"
  defp scope_param(id, _user), do: id

  defp person_name(id, %{id: id}, _people), do: "Você"
  defp person_name(id, _user, people), do: people |> find_person(id) |> Accounts.display_name()

  # `nil` para a equipe toda (e para "eu", que não está em `people`).
  defp find_person(people, scope), do: Enum.find(people, &(&1.id == scope))

  defp position(%{role: :member} = user), do: "Membro · #{user.sector}"
  defp position(user), do: Accounts.role_label(user)

  defp short_date(date), do: Calendar.strftime(date, "%d/%m")

  # Rótulo curto, embaixo da coluna.
  defp axis_label(%{start: date}, :week), do: weekday_abbr(date)
  defp axis_label(%{start: date, finish: date}, _period), do: short_date(date)
  defp axis_label(bucket, :semester), do: short_date(bucket.start)

  defp axis_label(bucket, _period) do
    if whole_year?(bucket), do: "#{bucket.start.year}", else: month_label(bucket.start)
  end

  # Rótulo completo, na dica.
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

  defp ratio(_value, max) when max == 0, do: 0.0
  defp ratio(value, max), do: min(value / max, 1.0)

  defp decimal(number),
    do: number |> :erlang.float_to_binary(decimals: 1) |> String.replace(".", ",")

  # Radar da pessoa: o meio do caminho é a média da equipe, e a borda, o dobro ou mais.
  defp profile_axes(profile) do
    [
      {"Tarefas entregues", profile.tasks, &to_string/1, &"média #{decimal(&1 / 1)}"},
      {"No prazo", profile.on_time, &"#{round(&1)}%", &"equipe #{round(&1)}%"},
      {"Horas na sede", profile.hours, &format_hours/1, &"média #{format_hours(&1)}"},
      {"Dias na sede", profile.days, &to_string/1, &"média #{decimal(&1 / 1)}"}
    ]
    # "No prazo" some quando nenhuma entrega da pessoa tinha prazo
    |> Enum.filter(&elem(&1, 1))
    |> Enum.map(fn {name, {value, average}, format, format_average} ->
      %{
        name: name,
        details: [format.(value), format_average.(average)],
        values: [ratio(value, 2 * average)]
      }
    end)
  end

  # Radar da equipe: a parte de cada setor no total. As horas só vêm para quem as pode ver.
  defp sector_axes(report) do
    shares =
      for sector <- report.sectors do
        hours = if sector.hours, do: [percent(sector.hours, report.hours)], else: []
        {sector.name, [percent(sector.tasks, report.tasks) | hours]}
      end

    ticks = shares |> Enum.flat_map(&elem(&1, 1)) |> Enum.max() |> ticks()
    top = List.last(ticks)

    axes =
      for {name, values} <- shares do
        details =
          case Enum.map(values, &"#{round(&1)}%") do
            [tasks] -> [tasks]
            [tasks, hours] -> [tasks <> " tarefas", hours <> " horas"]
          end

        %{name: name, details: details, values: Enum.map(values, &ratio(&1, top))}
      end

    {axes, for(tick <- tl(ticks), do: {tick / top, "#{tick}%"})}
  end

  defp sector_hours?(report), do: Enum.any?(report.sectors, & &1.hours)

  # --------------------------------------------------------------------- Gráficos

  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :buckets, :list, required: true
  attr :period, :atom, required: true
  attr :today, Date, required: true
  attr :field, :atom, required: true
  attr :format, :any, required: true, doc: "valor -> texto"
  attr :unit, :string, required: true
  attr :class, :string, default: nil

  defp linha(assigns) do
    max = assigns.buckets |> Enum.map(& &1[assigns.field]) |> Enum.max()
    ticks = ticks(max)
    top = List.last(ticks)
    count = length(assigns.buckets)

    # A linha para em hoje: os dias que não chegaram não são dias sem entrega.
    points =
      assigns.buckets
      |> Enum.take_while(&(not Date.after?(&1.start, assigns.today)))
      |> Enum.with_index(fn bucket, index ->
        {Float.round((index + 0.5) * 100 / count, 2), 100 - percent(bucket[assigns.field], top)}
      end)

    assigns =
      assign(assigns,
        max: max,
        ticks: ticks,
        top: top,
        points: points,
        # Até onde vai a linha, em índice.
        reached: length(points) - 1,
        # no máximo uns sete rótulos no eixo, contando do mais recente para trás
        label_step: ceil(count / 7),
        last: count - 1
      )

    ~H"""
    <figure class={["card grafico", @class]} id={@id}>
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
        <%!-- O id muda com o período, para a linha ser desenhada de novo. --%>
        <svg
          :if={@max > 0}
          id={"#{@id}-curva-#{@period}"}
          class="grafico__curva"
          viewBox="0 0 100 100"
          preserveAspectRatio="none"
          aria-hidden="true"
        >
          <polygon points={"#{elem(hd(@points), 0)},100 #{line(@points)} #{elem(List.last(@points), 0)},100"} />
          <polyline points={line(@points)} vector-effect="non-scaling-stroke" />
        </svg>
        <ol class="grafico__colunas">
          <li
            :for={{bucket, index} <- Enum.with_index(@buckets)}
            class="grafico__coluna"
            tabindex={index <= @reached && "0"}
          >
            <span
              :if={index <= @reached and @max > 0}
              class="grafico__ponto"
              style={"bottom: #{percent(bucket[@field], @top)}%"}
            ></span>
            <span
              :if={rem(@last - index, @label_step) == 0}
              class="grafico__rotulo"
              aria-hidden="true"
            >
              {axis_label(bucket, @period)}
            </span>
            <span
              :if={index <= @reached}
              class={["grafico__dica", index > @last / 2 && "grafico__dica--esquerda"]}
            >
              <strong>{@format.(bucket[@field])}</strong> {bucket_label(bucket, @period)}
            </span>
          </li>
        </ol>
        <p :if={@max == 0} class="grafico__vazio">Nada neste período ainda.</p>
      </div>
    </figure>
    """
  end

  defp line(points), do: Enum.map_join(points, " ", fn {x, y} -> "#{x},#{y}" end)

  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :rows, :list, required: true, doc: "lista de {nome, valor}"
  attr :total, :any, required: true, doc: "total da equipe, para a porcentagem"
  attr :format, :any, required: true
  attr :class, :string, default: nil

  defp barras(assigns) do
    rows = Enum.sort_by(assigns.rows, fn {name, value} -> {-value, name} end)
    assigns = assign(assigns, rows: rows, max: rows |> Enum.map(&elem(&1, 1)) |> Enum.max())

    ~H"""
    <figure class={["card grafico", @class]} id={@id}>
      <figcaption>
        <h2 class="grafico__titulo">{@title}</h2>
      </figcaption>
      <ol class="grafico__setores">
        <li :for={{name, value} <- @rows}>
          <span>{name}</span>
          <span class="grafico__trilho">
            <span class="grafico__barra" style={"width: #{percent(value, @max)}%"}></span>
          </span>
          <span><strong>{@format.(value)}</strong> {round(percent(value, @total))}%</span>
        </li>
      </ol>
    </figure>
    """
  end

  # Desenho do radar, na escala do viewBox (420 x 400).
  @center {210, 200}
  @radius 110

  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :note, :string, required: true
  attr :axes, :list, required: true, doc: "%{name: _, details: [_], values: [0 a 1 por série]}"
  attr :rings, :list, required: true, doc: "lista de {posição de 0 a 1, rótulo ou nil}"
  attr :series, :list, required: true, doc: "lista de {nome, classe}, na ordem dos valores"

  attr :average, :boolean,
    default: false,
    doc: "desenha a média no meio do caminho e destaca o valor da pessoa"

  attr :class, :string, default: nil

  defp radar(assigns) do
    assigns = assign(assigns, count: length(assigns.axes))

    ~H"""
    <figure class={["card grafico grafico--radar", @class]} id={@id}>
      <figcaption>
        <h2 class="grafico__titulo">{@title}</h2>
        <span class="texto-secundario">{@note}</span>
      </figcaption>
      <svg class="radar" viewBox="0 0 420 400" role="img" aria-label={radar_text(@axes)}>
        <g class="radar__grade">
          <polygon :for={{at, _label} <- @rings} points={ring(@count, at)} />
          <line
            :for={index <- 0..(@count - 1)}
            x1={x(0, 1, 0)}
            y1={y(0, 1, 0)}
            x2={x(index, @count, 1)}
            y2={y(index, @count, 1)}
          />
        </g>
        <polygon :if={@average} class="radar__media" points={ring(@count, 0.5)} />
        <g :for={{{_name, class}, series} <- Enum.with_index(@series)} class={["radar__serie", class]}>
          <polygon points={shape(@axes, series)} />
          <circle
            :for={{axis, index} <- Enum.with_index(@axes)}
            cx={x(index, @count, Enum.at(axis.values, series))}
            cy={y(index, @count, Enum.at(axis.values, series))}
            r="4.5"
          />
        </g>
        <text
          :for={{at, label} <- @rings}
          :if={label}
          class="radar__marca"
          x={x(0, 1, 0) + 5}
          y={y(0, 1, at) + 4}
        >
          {label}
        </text>
        <g
          :for={{axis, index} <- Enum.with_index(@axes)}
          class={["radar__eixo", @average && "radar__eixo--pessoa"]}
          text-anchor={anchor(index, @count)}
        >
          <text
            :for={{line, row} <- Enum.with_index([axis.name | axis.details])}
            x={x(index, @count, 1.14)}
            y={line_y(index, @count, axis, row)}
          >
            {line}
          </text>
        </g>
      </svg>
      <ul :if={length(@series) > 1 or @average} class="grafico__legenda">
        <li :for={{name, class} <- @series} class={class}>{name}</li>
        <li :if={@average} class="grafico__legenda-media">Média da equipe</li>
      </ul>
    </figure>
    """
  end

  attr :report, :map, required: true

  defp radar_setores(assigns) do
    {axes, rings} = sector_axes(assigns.report)
    assigns = assign(assigns, axes: axes, rings: rings, hours?: sector_hours?(assigns.report))

    ~H"""
    <.radar
      id="radar-setores"
      title="Contribuição de cada setor"
      note={
        if @hours?, do: "parte das tarefas e das horas da equipe", else: "parte das tarefas da equipe"
      }
      class={@hours? && "grafico--alto"}
      axes={@axes}
      rings={@rings}
      series={
        [{"Tarefas entregues", nil}] ++
          if(@hours?, do: [{"Horas na sede", "grafico--horas"}], else: [])
      }
    />
    """
  end

  # O primeiro eixo aponta para cima, e os outros seguem no sentido do relógio.
  defp angle(index, count), do: 2 * :math.pi() * index / count - :math.pi() / 2

  defp x(index, count, at),
    do: Float.round(elem(@center, 0) + @radius * at * :math.cos(angle(index, count)), 1)

  defp y(index, count, at),
    do: Float.round(elem(@center, 1) + @radius * at * :math.sin(angle(index, count)), 1)

  defp ring(count, at),
    do: Enum.map_join(0..(count - 1), " ", &"#{x(&1, count, at)},#{y(&1, count, at)}")

  defp shape(axes, series) do
    count = length(axes)

    axes
    |> Enum.with_index()
    |> Enum.map_join(" ", fn {axis, index} ->
      at = Enum.at(axis.values, series)
      "#{x(index, count, at)},#{y(index, count, at)}"
    end)
  end

  defp anchor(index, count) do
    cos = :math.cos(angle(index, count))

    cond do
      cos > 0.3 -> "start"
      cos < -0.3 -> "end"
      true -> "middle"
    end
  end

  # Acima do desenho o texto cresce para cima; embaixo, para baixo. A distância é na
  # escala do desenho, e não em `em`: quando a pessoa amplia só o texto da página, o
  # Firefox encolhe o `em` dentro do SVG e as linhas ficam uma sobre a outra.
  @line 22
  defp line_y(index, count, axis, row) do
    height = @line * (1 + length(axis.details))
    first = y(index, count, 1.14) + 16 + (:math.sin(angle(index, count)) - 1) / 2 * height
    Float.round(first + @line * row, 1)
  end

  defp radar_text(axes),
    do: Enum.map_join(axes, "; ", &"#{&1.name}: #{Enum.join(&1.details, ", ")}")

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
                :if={@current_user.role != :advisor}
                patch={page_path("eu", @period)}
                aria-current={@scope == @current_user.id && "true"}
              >
                Eu
              </.link>
              <.link patch={page_path("equipe", @period)} aria-current={@scope == :team && "true"}>
                Equipe toda
              </.link>
            </nav>
            <%!-- Lista própria, e não <select>, que não mostra foto. --%>
            <div
              :if={@people != []}
              class="desempenho__pessoa"
              phx-click-away={@choosing && "close_people"}
            >
              <% chosen = find_person(@people, @scope) %>
              <button
                type="button"
                id="btn-pessoa"
                class={chosen && "ativo"}
                phx-click="toggle_people"
                aria-expanded={to_string(@choosing)}
                aria-controls="pessoas"
              >
                <span class="sr-only">Ver uma pessoa: </span>
                <.pessoa :if={chosen} user={chosen} sector={@sectors[chosen.sector]}>
                  {Accounts.display_name(chosen)}
                </.pessoa>
                <span :if={!chosen}>Ver uma pessoa</span>
              </button>
              <ul
                :if={@choosing}
                id="pessoas"
                phx-window-keydown={JS.push("close_people") |> JS.focus(to: "#btn-pessoa")}
                phx-key="Escape"
              >
                <li :for={person <- @people}>
                  <.link
                    patch={page_path(person.id, @period)}
                    aria-current={@scope == person.id && "true"}
                  >
                    <.pessoa user={person} sector={@sectors[person.sector]}>
                      {Accounts.display_name(person)}
                      <small>{position(person)}</small>
                    </.pessoa>
                  </.link>
                </li>
              </ul>
            </div>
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

          <%!-- De quem são os números abaixo --%>
          <div :if={@scope != :team} class="desempenho__quem">
            <% person = find_person(@people, @scope) || @current_user %>
            <span aria-hidden="true"><.avatar user={person} sector={@sectors[person.sector]} /></span>
            <div>
              <h2>{Accounts.display_name(person)}</h2>
              <p class="texto-secundario">{position(person)}</p>
            </div>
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
            <.radar
              :if={@report.profile}
              id="radar-perfil"
              title="Contribuição na equipe"
              note="O meio do caminho é a média da equipe; a borda, o dobro dela ou mais."
              class="grafico--alto"
              axes={profile_axes(@report.profile)}
              rings={[{0.25, nil}, {0.5, nil}, {0.75, nil}, {1.0, nil}]}
              series={[{person_name(@scope, @current_user, @people), nil}]}
              average
            />
            <.linha
              id="grafico-tarefas"
              title={"Tarefas entregues por #{@unit}"}
              unit="tarefas"
              buckets={@report.buckets}
              period={@period}
              today={@today}
              field={:tasks}
              format={&count_label/1}
            />
            <.linha
              id="grafico-horas"
              title={"Horas na sede por #{@unit}"}
              unit="horas"
              buckets={@report.buckets}
              period={@period}
              today={@today}
              field={:hours}
              format={&format_hours/1}
              class="grafico--horas"
            />
            <.radar_setores :if={@scope == :team} report={@report} />
            <.barras
              :if={@scope == :team}
              id="grafico-setores-tarefas"
              title="Tarefas entregues por setor"
              rows={Enum.map(@report.sectors, &{&1.name, &1.tasks})}
              total={@report.tasks}
              format={&to_string/1}
            />
            <.barras
              :if={sector_hours?(@report)}
              id="grafico-setores-horas"
              title="Horas na sede por setor"
              rows={Enum.map(@report.sectors, &{&1.name, &1.hours})}
              total={@report.hours}
              format={&format_hours/1}
              class="grafico--horas"
            />
          </div>
        </div>
      </section>
    </Layouts.app>
    """
  end
end
