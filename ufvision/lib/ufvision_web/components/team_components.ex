defmodule UfvisionWeb.TeamComponents do
  @moduledoc "Componentes visuais da área da equipe (estilos em priv/static/css/quadro.css)."
  use UfvisionWeb, :html

  alias Ufvision.Accounts
  alias Ufvision.Accounts.{Sector, User}

  @doc "Etiqueta com o nome e a cor do setor."
  attr :sector, Sector, required: true

  def setor_tag(assigns) do
    ~H"""
    <span class="setor-tag" style={"--cor-setor: #{@sector.color}"}>{@sector.name}</span>
    """
  end

  @doc "Círculo com a foto da pessoa ou, sem foto, as iniciais na cor do setor."
  attr :user, User, required: true
  attr :sector, :any, required: true, doc: "`Sector`, ou nil para o orientador"

  def avatar(assigns) do
    assigns = assign(assigns, :name, Accounts.display_name(assigns.user))

    ~H"""
    <span class="avatar" style={@sector && "--cor-setor: #{@sector.color}"} title={@name}>
      <img :if={@user.photo_version} src={photo_path(@user)} alt="" loading="lazy" />
      <span :if={!@user.photo_version} aria-hidden="true">{initials(@name)}</span>
      <span class="sr-only">{@name}</span>
    </span>
    """
  end

  @doc "Foto (ou iniciais) ao lado do nome, para listas em que se procura alguém."
  attr :user, User, required: true
  attr :sector, :any, required: true, doc: "como em `avatar/1`"
  slot :inner_block, required: true, doc: "o nome, como a página o mostra"

  def pessoa(assigns) do
    ~H"""
    <span class="pessoa">
      <%!-- o nome já está escrito ao lado: o leitor de tela não precisa dele duas vezes --%>
      <span class="pessoa__foto" aria-hidden="true"><.avatar user={@user} sector={@sector} /></span>
      <span class="pessoa__nome">{render_slot(@inner_block)}</span>
    </span>
    """
  end

  @doc "Endereço da foto; muda a cada troca, para o navegador não mostrar a antiga."
  def photo_path(%User{} = user), do: ~p"/membros/#{user.id}/foto?#{[v: user.photo_version]}"

  @doc ~S|"Kayo Lage" -> "KL"; "Ana" -> "A".|
  def initials(name) do
    words = String.split(name)

    [List.first(words), if(length(words) > 1, do: List.last(words))]
    |> Enum.map_join(&String.first(&1 || ""))
    |> String.upcase()
  end

  # ---------------------------------------------------------- Filtro por setor
  # O filtro fica na URL (?setor=), para sobreviver a recarregar e compartilhar.

  @all_sectors "todos"

  @doc "Valor de `?setor=` para `filter` (`nil` = todos os setores)."
  def filter_param(filter), do: filter || @all_sectors

  @doc """
  Lê `?setor=`. Sem filtro válido, o membro começa no próprio setor, e os
  capitães e orientadores, em todos. `sectors` é o mapa nome => setor.
  """
  def parse_filter(@all_sectors, _sectors, _user), do: nil
  def parse_filter(name, sectors, _user) when is_map_key(sectors, name), do: name
  def parse_filter(_other, _sectors, %{role: :member} = user), do: user.sector
  def parse_filter(_other, _sectors, _user), do: nil

  attr :path, :string, required: true, doc: "caminho da tela, sem query"
  attr :params, :list, default: [], doc: "o que mais vai na query, para não se perder ao filtrar"
  attr :filter, :string, default: nil
  attr :sectors, :map, required: true

  def filtro_setores(assigns) do
    assigns = assign(assigns, :all, @all_sectors)

    ~H"""
    <nav class="setores-filtro" aria-label="Filtrar por setor">
      <.link
        patch={"#{@path}?#{URI.encode_query([setor: @all] ++ @params)}"}
        aria-current={is_nil(@filter) && "true"}
      >
        Todos
      </.link>
      <.link
        :for={{name, sector} <- @sectors}
        patch={"#{@path}?#{URI.encode_query([setor: name] ++ @params)}"}
        aria-current={@filter == name && "true"}
        style={"--cor-setor: #{sector.color}"}
      >
        {name}
      </.link>
    </nav>
    """
  end

  # -------------------------------------------------------------------- Janela

  @doc "Janela sobre a página. Fecha com Esc, no × ou clicando fora: vai para `close`."
  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :close, :string, required: true
  slot :inner_block, required: true

  def janela(assigns) do
    ~H"""
    <div class="modal" id={@id} phx-window-keydown={JS.patch(@close)} phx-key="Escape">
      <.link patch={@close} class="modal__fundo" aria-hidden="true" tabindex="-1"></.link>
      <.focus_wrap
        id={"#{@id}-conteudo"}
        class="modal__caixa card"
        role="dialog"
        aria-modal="true"
        aria-labelledby={"#{@id}-titulo"}
      >
        <div class="modal__topo">
          <h2 id={"#{@id}-titulo"}>{@title}</h2>
          <.link patch={@close} class="modal__fechar" aria-label="Fechar">×</.link>
        </div>
        {render_slot(@inner_block)}
      </.focus_wrap>
    </div>
    """
  end

  # --------------------------------------------------------------------- Ponto

  @doc "Etiqueta para a saída batida sem confirmar que a pessoa estava na sede."
  attr :entry, Ufvision.Attendance.TimeEntry, required: true

  def saida_nao_verificada(assigns) do
    ~H"""
    <span :if={@entry.clock_out_verified == false} class="tag tag--alerta">
      saída não verificada ({if @entry.clock_out_distance_m,
        do: "a #{UfvisionWeb.Formatters.format_distance(@entry.clock_out_distance_m)} da sede",
        else: "sem localização"})
    </span>
    """
  end

  # ------------------------------------------------------------------ Reuniões

  attr :date, Date, required: true

  def data_reuniao(assigns) do
    ~H"""
    <time class="reuniao__data" datetime={@date}>
      <strong>{@date.day}</strong>{UfvisionWeb.Formatters.month_abbr(@date)}
    </time>
    """
  end

  @doc ~S|"Sala 3 · Online"|
  def place(meeting) do
    [meeting.in_person && (meeting.location || "Presencial"), meeting.online && "Online"]
    |> Enum.filter(& &1)
    |> Enum.join(" · ")
  end

  @doc ~S|Setores convidados, ou "Geral" quando são todos.|
  attr :meeting, Ufvision.Meetings.Meeting, required: true
  attr :sectors, :map, required: true

  def convidados(assigns) do
    ~H"""
    <span :if={length(@meeting.sectors) == map_size(@sectors)} class="tag">Geral</span>
    <%= if length(@meeting.sectors) < map_size(@sectors) do %>
      <.setor_tag :for={sector <- @meeting.sectors} sector={sector} />
    <% end %>
    """
  end

  # Limite do bigint: um id maior que isso estouraria na consulta.
  @doc "Id vindo da URL ou de um evento: inteiro positivo, ou `nil`."
  def parse_id(raw) when is_binary(raw) do
    case Integer.parse(raw) do
      {id, ""} when id in 1..9_223_372_036_854_775_807 -> id
      _ -> nil
    end
  end

  def parse_id(_raw), do: nil
end
