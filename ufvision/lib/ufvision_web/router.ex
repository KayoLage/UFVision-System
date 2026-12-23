defmodule UfvisionWeb.Router do
  use UfvisionWeb, :router
  import UfvisionWeb.Auth, only: [authenticate_user: 2, require_password_change: 2]

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {UfvisionWeb.Layouts, :root}
    plug :protect_from_forgery
    plug UfvisionWeb.Plugs.SafeParams
    plug :put_secure_browser_headers
    plug UfvisionWeb.Auth
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/", UfvisionWeb do
    pipe_through :browser

    get "/", PageController, :home
    get "/sobre", PageController, :about
    get "/apoie", PageController, :support
    get "/processo-seletivo", PageController, :selection
    post "/contato", ContactController, :create
    resources "/sessions", SessionController, only: [:new, :create, :delete]
  end

  # Trocar a própria senha: precisa estar logado, mas fica FORA do bloqueio de
  # "senha provisória" (é justamente para onde essa pessoa é mandada).
  scope "/", UfvisionWeb do
    pipe_through [:browser, :authenticate_user]

    get "/conta/senha", ContaController, :edit_password
    put "/conta/senha", ContaController, :update_password
  end

  # Área da equipe: só entra quem estiver logado e já com senha definitiva
  scope "/", UfvisionWeb do
    pipe_through [:browser, :authenticate_user, :require_password_change]

    get "/conta", ContaController, :edit
    put "/conta/perfil", ContaController, :update_profile
    delete "/conta/foto", ContaController, :delete_photo
    get "/membros/:id/foto", ContaController, :photo
    get "/horas", HorasController, :index
    # Correção de registros (capitão geral ou de setor; permissão no contexto)
    get "/horas/membros/:user_id", RegistrosController, :show
    get "/horas/membros/:user_id/registros/novo", RegistrosController, :new
    post "/horas/membros/:user_id/registros", RegistrosController, :create
    get "/horas/registros/:id/editar", RegistrosController, :edit
    put "/horas/registros/:id", RegistrosController, :update
    get "/faltas", FaltasController, :index
    post "/faltas", FaltasController, :create

    # Contas da equipe: só capitão geral ou de setor (checado no controller e no contexto)
    get "/usuarios", UsuariosController, :index
    get "/usuarios/novo", UsuariosController, :new
    post "/usuarios", UsuariosController, :create
    post "/usuarios/:id/senha", UsuariosController, :reset_password
    get "/usuarios/:id/cargo", UsuariosController, :edit_position
    put "/usuarios/:id/cargo", UsuariosController, :update_position
    get "/usuarios/:id/desativar", UsuariosController, :confirm_deactivation
    post "/usuarios/:id/desativar", UsuariosController, :deactivate
    post "/usuarios/:id/reativar", UsuariosController, :reactivate

    # Telas LiveView. Os plugs acima só valem para o carregamento da página; o
    # on_mount repete a checagem quando o WebSocket conecta.
    live_session :team, on_mount: {UfvisionWeb.Auth, :require_team_member} do
      live "/ponto", PontoLive

      live "/tarefas", TarefasLive, :index
      live "/tarefas/nova", TarefasLive, :new
      live "/tarefas/:id", TarefasLive, :show

      live "/reunioes", ReunioesLive, :index
      live "/reunioes/nova", ReunioesLive, :new
      live "/reunioes/:id", ReunioesLive, :show

      live "/calendario", CalendarioLive

      live "/desempenho", DesempenhoLive
      live "/mensagens", MensagensLive

      live "/processo-seletivo/editais", EditaisLive, :index
      live "/processo-seletivo/editais/novo", EditaisLive, :new
      live "/processo-seletivo/editais/:id", EditaisLive, :edit
    end
  end

  # Other scopes may use custom stacks.
  # scope "/api", UfvisionWeb do
  #   pipe_through :api
  # end

  # Enable LiveDashboard and Swoosh mailbox preview in development
  if Application.compile_env(:ufvision, :dev_routes) do
    # If you want to use the LiveDashboard in production, you should put
    # it behind authentication and allow only admins to access it.
    # If your application does not have an admins-only section yet,
    # you can use Plug.BasicAuth to set up some basic authentication
    # as long as you are also using SSL (which you should anyway).
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser

      live_dashboard "/dashboard",
        metrics: UfvisionWeb.Telemetry,
        csp_nonce_assign_key: :csp_nonce

      forward "/mailbox", Plug.Swoosh.MailboxPreview
    end
  end
end
