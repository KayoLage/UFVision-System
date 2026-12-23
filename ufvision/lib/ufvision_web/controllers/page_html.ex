defmodule UfvisionWeb.PageHTML do
  @moduledoc "Páginas renderizadas pelo PageController (templates em page_html/)."
  use UfvisionWeb, :html

  import UfvisionWeb.Formatters, only: [format_date: 1]

  alias Ufvision.Recruitment

  embed_templates "page_html/*"

  @doc "Etiqueta com a situação do edital."
  attr :notice, Recruitment.Notice, required: true

  def situacao(assigns) do
    ~H"""
    <span class={["tag", Recruitment.status(@notice) == :closed && "tag--neutra"]}>
      {case Recruitment.status(@notice) do
        :open -> "Inscrições abertas"
        :upcoming -> "Em breve"
        :closed -> "Encerrado"
      end}
    </span>
    """
  end

  @doc ~S|"Inscrições de 01/02/2027 a 15/02/2027"|
  def periodo(notice),
    do: "Inscrições de #{format_date(notice.opens_on)} a #{format_date(notice.closes_on)}"

  @doc """
  Fotos do carrossel da Home, na ordem em que aparecem. `posicao` é o
  `object-position` do recorte (as fotos verticais precisam mirar no assunto).
  Para trocar/adicionar uma foto: coloque o arquivo em priv/static/images/fotos/.
  """
  def fotos_inicio do
    [
      %{
        arquivo: "equipe-orientadores-drone.jpg",
        posicao: "center 35%",
        legenda: "A equipe e os professores orientadores com o nosso drone",
        alt:
          "Integrantes e professores orientadores da UFVision, em frente ao prédio da UFV, segurando o drone e a bandeira da equipe"
      },
      %{
        arquivo: "competicao.jpg",
        posicao: "center 68%",
        legenda: "Em competição",
        alt: "Integrantes da UFVision em uma competição, segurando a bandeira da equipe e o drone"
      },
      %{
        arquivo: "equipe.jpg",
        posicao: "center 70%",
        legenda: "A equipe UFVision",
        alt:
          "Integrantes da UFVision de braços cruzados, uniformizados, na escadaria de um prédio da UFV"
      },
      %{
        arquivo: "drone.jpg",
        posicao: "center 55%",
        legenda: "O drone na área de provas",
        alt: "Drone da UFVision com proteções verdes nas hélices, pousado na área de provas"
      },
      %{
        arquivo: "orientadores.jpg",
        posicao: "center 30%",
        legenda: "Nossos orientadores: Prof. Geice Paula Villibor e Prof. Alexandre Brandão",
        alt:
          "Os dois professores orientadores da UFVision, sorrindo, em frente à bandeira da equipe"
      }
    ]
  end

  @doc """
  Histórico da página Sobre, do ano mais antigo ao mais novo. Para pôr uma foto:
  coloque o arquivo em priv/static/images/fotos/ e acrescente-a na lista `fotos` do
  ano, com a largura e a altura dela. Um ano sem fotos mostra "Foto em breve".
  """
  def historico do
    [
      %{ano: 2024, texto: "Criação da UFVision e formação dos primeiros setores.", fotos: []},
      %{ano: 2025, texto: "Primeira participação na SAE EletroQuad: 13º lugar.", fotos: []},
      %{
        ano: 2026,
        texto: "8º lugar entre 26 equipes na SAE EletroQuad 2026.",
        fotos: [
          %{
            arquivo: "competicao.jpg",
            largura: 900,
            altura: 1200,
            legenda: "A equipe em competição",
            alt:
              "Integrantes da UFVision em uma competição, segurando a bandeira da equipe e o drone"
          },
          %{
            arquivo: "drone.jpg",
            largura: 900,
            altura: 1200,
            legenda: "O drone na área de provas",
            alt: "Drone da UFVision com proteções verdes nas hélices, pousado na área de provas"
          }
        ]
      }
    ]
  end

  @doc "Setores da equipe, na ordem exibida na Home. `cor` é a mesma da tabela `sectors`."
  def setores do
    [
      %{
        nome: "Software",
        cor: "#2f6fb0",
        icone: :software,
        descricao: "Programa o voo autônomo: visão computacional, controle e simulação."
      },
      %{
        nome: "Capitania",
        cor: "#8a6500",
        icone: :capitania,
        descricao: "Coordena a equipe, define prioridades e lidera nas competições."
      },
      %{
        nome: "Gestão",
        cor: "#8e4a9e",
        icone: :gestao,
        descricao: "Cuida de finanças, patrocínios, marketing e redes sociais."
      },
      %{
        nome: "Mecânica",
        cor: "#b5482a",
        icone: :mecanica,
        descricao: "Projeta e fabrica a estrutura do drone, das peças à montagem."
      },
      %{
        nome: "Hardware",
        cor: "#1f7a6b",
        icone: :hardware,
        descricao: "Eletrônica embarcada: sensores, placas, baterias e comunicação."
      }
    ]
  end

  attr :setor, :map, required: true

  def setor_cartao(assigns) do
    ~H"""
    <article class="card setor" style={"--cor-setor: #{@setor.cor}"}>
      <div class="setor__icone" data-icone={@setor.icone}><.setor_icone nome={@setor.icone} /></div>
      <h3>{@setor.nome}</h3>
      <p>{@setor.descricao}</p>
    </article>
    """
  end

  # Ícones simples em SVG (traço = currentColor, então seguem o tema).
  attr :nome, :atom, required: true

  def setor_icone(assigns) do
    ~H"""
    <svg
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      stroke-width="2"
      stroke-linecap="round"
      stroke-linejoin="round"
      aria-hidden="true"
    >
      <%= case @nome do %>
        <% :software -> %>
          <polyline points="16 18 22 12 16 6" /><polyline points="8 6 2 12 8 18" />
        <% :capitania -> %>
          <path d="M4 22V4" /><path d="M4 4h13l-2 4 2 4H4" />
        <% :gestao -> %>
          <path d="M3 3v18h18" /><path d="M7 15l4-4 3 3 5-6" />
        <% :mecanica -> %>
          <circle cx="12" cy="12" r="3" />
          <path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 1 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06A1.65 1.65 0 0 0 4.68 15a1.65 1.65 0 0 0-1.51-1H3a2 2 0 1 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06A1.65 1.65 0 0 0 9 4.68a1.65 1.65 0 0 0 1-1.51V3a2 2 0 1 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06A1.65 1.65 0 0 0 19.4 9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 1 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z" />
        <% :hardware -> %>
          <rect x="6" y="6" width="12" height="12" rx="2" /><path d="M9 2v4M15 2v4M9 18v4M15 18v4M2 9h4M2 15h4M18 9h4M18 15h4" />
      <% end %>
    </svg>
    """
  end

  @contact_labels %{name: "Nome", email: "E-mail", message: "Mensagem"}

  def contact_errors(%Ecto.Changeset{} = changeset) do
    UfvisionWeb.FormErrors.messages(changeset, @contact_labels)
  end
end
