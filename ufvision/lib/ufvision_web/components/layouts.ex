defmodule UfvisionWeb.Layouts do
  @moduledoc """
  Layouts da aplicação UFVision.

    * `layouts/root.html.heex` (embutido por `embed_templates`) é o "envelope"
      HTML: `<html>`, `<head>` e `<body>`. Vale para todas as páginas.

    * `app/1` é o layout interno: cabeçalho + conteúdo da página + rodapé.
      Cada template o chama explicitamente:

          <Layouts.app flash={@flash} active={:home}>
            ...conteúdo da página...
          </Layouts.app>
  """
  use UfvisionWeb, :html

  embed_templates "layouts/*"

  attr :flash, :map, required: true, doc: "mensagens flash (@flash)"
  attr :active, :atom, default: nil, doc: "página atual, para destacar o link do menu"
  slot :inner_block, required: true

  def app(assigns) do
    ~H"""
    <.site_header active={@active} />

    <main>
      <.flash_messages flash={@flash} />
      {render_slot(@inner_block)}
    </main>

    <.site_footer />
    """
  end

  # ------------------------------------------------------------------ Header

  attr :active, :atom, default: nil

  def site_header(assigns) do
    ~H"""
    <header class="header">
      <div class="header__inner">
        <.link href={~p"/"} class="header__marca">
          <img src={~p"/images/LogoLight.png"} alt="Logo do UFVision" /> UFVision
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
          <.link href={~p"/"} class={nav_class(@active == :home)}>Início</.link>
          <.link href={~p"/sobre"} class={nav_class(@active == :about)}>Sobre</.link>
          <.link href={~p"/apoie"} class={nav_class(@active == :support)}>Apoie</.link>
          <%!-- FASE 3: esta rota ainda não existe (por isso não usamos ~p aqui) --%>
          <a href="/sessions/new" class="nav__entrar">Entrar</a>
        </nav>
      </div>
    </header>
    """
  end

  defp nav_class(true), do: "ativo"
  defp nav_class(false), do: nil

  # ------------------------------------------------------------------ Footer

  def site_footer(assigns) do
    ~H"""
    <footer class="footer">
      <div class="footer__inner">
        <span>© {Date.utc_today().year} UFVision · Universidade Federal de Viçosa</span>
        <span>
          <.link href={~p"/sobre"}>Sobre</.link>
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
