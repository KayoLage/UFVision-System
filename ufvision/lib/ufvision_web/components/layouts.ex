defmodule UfvisionWeb.Layouts do
  @moduledoc """
  Layouts da aplicação UFVision.

    * `layouts/root.html.heex` (embutido por `embed_templates`) é o "envelope"
      HTML: `<html>`, `<head>` e `<body>`. Vale para todas as páginas.

    * `app/1` é o layout interno: cabeçalho + conteúdo da página + rodapé (só para o visitante).
      Cada template o chama explicitamente:

          <Layouts.app flash={@flash} current_user={@current_user} active={:home}>
            ...conteúdo da página...
          </Layouts.app>

  O cabeçalho muda conforme `current_user` (nil = visitante).
  """
  use UfvisionWeb, :html

  alias Ufvision.{Accounts, Contact, Recruitment}

  embed_templates "layouts/*"

  attr :flash, :map, required: true, doc: "mensagens flash (@flash)"
  attr :current_user, :map, default: nil, doc: "usuário logado (@current_user) ou nil"
  attr :active, :atom, default: nil, doc: "página atual, para destacar o link do menu"
  slot :inner_block, required: true

  def app(assigns) do
    ~H"""
    <.site_header active={@active} current_user={@current_user} />

    <main>
      <.flash_messages flash={@flash} />
      {render_slot(@inner_block)}
    </main>

    <%!-- Só para o visitante: quem é da equipe já sabe de quem é o site. --%>
    <.site_footer :if={!@current_user} />
    """
  end

  # ------------------------------------------------------------------ Header

  attr :active, :atom, default: nil
  attr :current_user, :map, default: nil

  def site_header(assigns) do
    ~H"""
    <header class="header">
      <div class="header__inner">
        <%!-- Logado, o logo leva ao início da área da equipe (não às páginas públicas). --%>
        <.link
          href={if @current_user, do: UfvisionWeb.Auth.home_path(@current_user), else: ~p"/"}
          class="header__marca"
        >
          <img src={~p"/images/LogoLight.png"} alt="UFVision" />
        </.link>

        <button
          type="button"
          class="header__toggle"
          id="nav-toggle"
          aria-label="Abrir menu"
          aria-expanded="false"
        >
          ☰
        </button>

        <nav class="nav" id="nav">
          <%!-- Botão de tema fica no início do menu, para os dois tipos de visitante. --%>
          <.tema_toggle />
          <%= if @current_user do %>
            <.link
              :if={@current_user.role != :advisor}
              href={~p"/ponto"}
              class={nav_class(@active == :ponto)}
            >
              Bater ponto
            </.link>
            <.link href={~p"/tarefas"} class={nav_class(@active == :tarefas)}>Tarefas</.link>
            <.link href={~p"/reunioes"} class={nav_class(@active == :reunioes)}>Reuniões</.link>
            <.link href={~p"/calendario"} class={nav_class(@active == :calendario)}>
              Calendário
            </.link>
            <.link href={~p"/horas"} class={nav_class(@active == :horas)}>Horas</.link>
            <.link href={~p"/faltas"} class={nav_class(@active == :faltas)}>Faltas</.link>
            <.link href={~p"/desempenho"} class={nav_class(@active == :desempenho)}>
              Desempenho
            </.link>
            <%!-- Quem administra tem mais páginas do que cabe na barra: ficam num submenu. --%>
            <details
              :if={Accounts.can_create_users?(@current_user)}
              class="nav__grupo"
              id="nav-equipe"
            >
              <summary class={nav_class(@active in [:usuarios, :mensagens, :selecao])}>
                Equipe
              </summary>
              <div class="nav__submenu">
                <.link href={~p"/usuarios"} class={nav_class(@active == :usuarios)}>Membros</.link>
                <.link
                  :if={Contact.can_read?(@current_user)}
                  href={~p"/mensagens"}
                  class={nav_class(@active == :mensagens)}
                >
                  Mensagens
                </.link>
                <%!-- Quem publica editais vai direto para a gestão deles. --%>
                <.link
                  href={
                    if Recruitment.can_manage?(@current_user),
                      do: ~p"/processo-seletivo/editais",
                      else: ~p"/processo-seletivo"
                  }
                  class={nav_class(@active == :selecao)}
                >
                  Processo Seletivo
                </.link>
              </div>
            </details>
            <.link
              :if={!Accounts.can_create_users?(@current_user)}
              href={~p"/processo-seletivo"}
              class={nav_class(@active == :selecao)}
            >
              Processo Seletivo
            </.link>
            <.link href={~p"/conta"} class={nav_class(@active == :conta)}>Minha conta</.link>
            <%!-- Nome comprido termina em "…"; o title mostra inteiro. --%>
            <span
              class="nav__usuario"
              title={"#{@current_user.name} · #{Accounts.role_label(@current_user)}"}
            >
              <img
                :if={@current_user.photo_version}
                src={UfvisionWeb.TeamComponents.photo_path(@current_user)}
                alt=""
                class="nav__foto"
              />
              <strong>{Accounts.display_name(@current_user)}</strong>
              <span>{Accounts.role_label(@current_user)}</span>
            </span>
            <%!-- Logout é DELETE /sessions/:id. O <.form method="delete"> gera o POST
                 com _method=delete e o token CSRF automaticamente. --%>
            <.form for={%{}} action={~p"/sessions/#{@current_user.id}"} method="delete">
              <button type="submit" class="nav__sair">Sair</button>
            </.form>
          <% else %>
            <.link href={~p"/"} class={nav_class(@active == :home)}>Início</.link>
            <.link href={~p"/sobre"} class={nav_class(@active == :about)}>Sobre</.link>
            <.link href={~p"/processo-seletivo"} class={nav_class(@active == :selecao)}>
              Processo Seletivo
            </.link>
            <.link href={~p"/apoie"} class={nav_class(@active == :support)}>Apoie</.link>
            <.link href={~p"/sessions/new"} class={entrar_class(@active == :login)}>Entrar</.link>
          <% end %>
        </nav>
      </div>
    </header>
    """
  end

  @doc """
  Marca "UFVISION" como na bandeira da equipe: letras em Orbitron 800 e o
  "O" trocado pelo olho amarelo do jacaré (SVG). Leitores de tela leem "UFVision".

  `id` precisa ser único na página (é usado no id do gradiente do olho).
  """
  attr :id, :string, required: true
  attr :class, :string, default: nil

  def marca(assigns) do
    ~H"""
    <span class={["marca", @class]}>
      <span class="sr-only">UFVision</span>
      <span class="marca__letras" aria-hidden="true">UFVISI</span><svg
        class="marca__olho"
        viewBox="0 0 100 100"
        aria-hidden="true"
        focusable="false"
      ><defs>
        <radialGradient id={"olho-#{@id}"} cx="38%" cy="32%" r="78%">
          <stop offset="0" stop-color="#ffe866" />
          <stop offset="0.5" stop-color="#f8b616" />
          <stop offset="1" stop-color="#e06a08" />
        </radialGradient>
      </defs>
      <circle cx="50" cy="50" r="47" fill={"url(#olho-#{@id})"} stroke="#a94f05" stroke-width="3" />
      <path d="M50 6 C60 30 60 70 50 94 C40 70 40 30 50 6 Z" fill="#15120e" /></svg><span
        class="marca__letras"
        aria-hidden="true"
      >N</span>
    </span>
    """
  end

  # Botão claro/escuro. O ícone mostra o tema PARA O QUAL vai trocar
  # (CSS em base.css; comportamento em assets/js/ufvision.js).
  def tema_toggle(assigns) do
    ~H"""
    <button
      type="button"
      class="tema-toggle"
      id="tema-toggle"
      aria-label="Alternar tema claro/escuro"
      title="Alternar tema claro/escuro"
    >
      <%!-- Ícones em SVG (os caracteres ☾/☀ mudam muito de fonte para fonte). --%>
      <svg class="tema-toggle__escuro" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
        <path d="M21 12.79A9 9 0 1 1 11.21 3 7 7 0 0 0 21 12.79z" />
      </svg>
      <svg
        class="tema-toggle__claro"
        viewBox="0 0 24 24"
        fill="none"
        stroke="currentColor"
        stroke-width="2"
        stroke-linecap="round"
        aria-hidden="true"
      >
        <circle cx="12" cy="12" r="4.5" fill="currentColor" />
        <path d="M12 1.5v2.5M12 20v2.5M1.5 12H4M20 12h2.5M4.6 4.6l1.8 1.8M17.6 17.6l1.8 1.8M4.6 19.4l1.8-1.8M17.6 6.4l1.8-1.8" />
      </svg>
    </button>
    """
  end

  defp nav_class(true), do: "ativo"
  defp nav_class(false), do: nil

  defp entrar_class(true), do: "nav__entrar ativo"
  defp entrar_class(false), do: "nav__entrar"

  # ------------------------------------------------------------------ Footer

  @doc "Redes da equipe, mostradas no contato da página inicial e no rodapé."
  def social_networks do
    [
      %{
        name: "Instagram",
        label: "@ufvision",
        icon: "instagram",
        url: "https://www.instagram.com/ufvision.team/"
      },
      %{
        name: "LinkedIn",
        label: "UFVision",
        icon: "linkedin",
        url: "https://www.linkedin.com/company/ufvision-eletroquad/?originalSubdomain=br"
      },
      %{
        name: "YouTube",
        label: "UFVision",
        icon: "youtube",
        url: "https://www.youtube.com/@UFVsion"
      }
    ]
  end

  def site_footer(assigns) do
    ~H"""
    <footer class="footer">
      <div class="footer__inner">
        <div class="footer__logos">
          <img src={~p"/images/LogoLight.png"} alt="" height="38" />
          <.marca id="rodape" />
          <%!-- Versão horizontal toda em branco: a que o manual da UFV indica para fundo
               escuro. 38px (1 cm) é a menor altura que ele permite. --%>
          <img
            src={~p"/images/ufv-branco.webp"}
            alt="Universidade Federal de Viçosa"
            class="footer__ufv"
            width="219"
            height="38"
          />
        </div>
        <div class="footer__redes">
          <a :for={network <- social_networks()} href={network.url} target="_blank" rel="noopener">
            <img
              src={~p"/images/icons/#{network.icon <> "-branco.svg"}"}
              alt={"UFVision no #{network.name}"}
              width="24"
              height="24"
            />
          </a>
        </div>
        <span class="footer__links">
          <.link href={~p"/sobre"}>Sobre</.link>
          · <.link href={~p"/processo-seletivo"}>Processo Seletivo</.link>
          · <.link href={~p"/apoie"}>Apoie a equipe</.link>
          · <.link href={~p"/" <> "#contato"}>Contato</.link>
        </span>
      </div>
    </footer>
    """
  end

  # ------------------------------------------------------------------- Flash
  # Usa as classes .aviso do CSS da UFVision (em vez dos toasts do Phoenix).

  attr :flash, :map, required: true

  def flash_messages(assigns) do
    ~H"""
    <div
      :if={Phoenix.Flash.get(@flash, :info) || Phoenix.Flash.get(@flash, :error)}
      class="container"
      style="padding-top: 24px;"
    >
      <div :if={Phoenix.Flash.get(@flash, :info)} class="aviso aviso--sucesso" role="status">
        {Phoenix.Flash.get(@flash, :info)}
      </div>
      <div :if={Phoenix.Flash.get(@flash, :error)} class="aviso aviso--erro" role="alert">
        {Phoenix.Flash.get(@flash, :error)}
      </div>
    </div>
    """
  end
end
