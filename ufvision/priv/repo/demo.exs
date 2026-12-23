# Dados de EXEMPLO para ver o site cheio em desenvolvimento: pessoas fictícias,
# pontos, tarefas, reuniões e justificativas dos últimos meses.
#
#     mix run priv/repo/demo.exs
#
# Só acrescenta, e rodar de novo não duplica. Para voltar ao banco vazio com as
# contas de demonstração: mix ecto.reset (apaga TUDO do banco local).

if Mix.env() == :prod, do: raise("demo.exs é só para desenvolvimento")
Logger.configure(level: :warning)

alias Ufvision.Absences.Justification
alias Ufvision.Accounts.User
alias Ufvision.Attendance.TimeEntry
alias Ufvision.Contact.Message
alias Ufvision.Meetings.Meeting
alias Ufvision.Tasks.Task
alias Ufvision.{Accounts, Clock, Repo}

people = [
  {"Ana Ribeiro", "ana", :sector_head, "Hardware"},
  {"Bruno Teixeira", "bruno", :sector_head, "Gestão"},
  {"Carla Mendes", "carla", :member, "Software"},
  {"Diego Rocha", "diego", :member, "Software"},
  {"Elisa Prado", "elisa", :member, "Software"},
  {"Felipe Nunes", "felipe", :member, "Hardware"},
  {"Gabriela Dias", "gabriela", :member, "Hardware"},
  {"Henrique Alves", "henrique", :member, "Mecânica"},
  {"Isabela Costa", "isabela", :member, "Mecânica"},
  {"João Pedro Lima", "joao", :member, "Gestão"}
]

if Repo.get_by(User, email: "ana.exemplo@ufvision.com") do
  IO.puts("Os dados de exemplo já estão no banco; nada foi feito.")
  System.halt(0)
end

# Sorteio com semente fixa: os mesmos dados em qualquer computador.
:rand.seed(:exsss, {2026, 12, 23})
now = DateTime.utc_now(:second)
today = Clock.today(now)
first_day = today |> Date.shift(month: -10) |> Date.beginning_of_month()

at = fn date, minutes ->
  date
  |> NaiveDateTime.new!(~T[00:00:00])
  |> NaiveDateTime.add(minutes, :minute)
  |> Clock.local_to_utc()
end

{:ok, _} =
  Repo.transaction(fn ->
    # Cargo já ocupado neste banco: a pessoa entra como membro.
    taken = for %{holder: %User{}, sector: sector} <- Accounts.list_captaincies(), do: sector

    for {name, email, role, sector} <- people do
      %User{}
      |> User.registration_changeset(%{
        name: name,
        email: "#{email}.exemplo@ufvision.com",
        password: "12345678",
        role: if(sector in taken, do: :member, else: role),
        sector: sector
      })
      |> Repo.insert!()
    end

    users = Accounts.list_users()

    # ------------------------------------------------------------------ Pontos

    for user <- users do
      # cada pessoa tem o seu ritmo, e as férias (julho e fim de dezembro) esvaziam a sede
      pace = 0.18 + :rand.uniform() * 0.35
      already = Repo.all(Ecto.assoc(user, :time_entries)) |> MapSet.new(&Clock.today(&1.clock_in_at))

      for day <- Date.range(first_day, Date.add(today, -1)),
          Date.day_of_week(day) != 7,
          day not in already,
          vacation = if(day.month == 7, do: 0.35, else: 1),
          saturday = if(Date.day_of_week(day) == 6, do: 0.4, else: 1),
          :rand.uniform() < pace * vacation * saturday do
        clock_in = at.(day, 8 * 60 + :rand.uniform(9 * 60))
        forgot = :rand.uniform() < 0.02
        minutes = if forgot, do: 12 * 60, else: 50 + :rand.uniform(210)

        Repo.insert!(%TimeEntry{
          user_id: user.id,
          clock_in_at: clock_in,
          clock_out_at: DateTime.add(clock_in, minutes, :minute),
          auto_closed: forgot,
          clock_in_distance_m: :rand.uniform(120),
          clock_out_distance_m: if(!forgot, do: :rand.uniform(120)),
          clock_out_verified: if(!forgot, do: :rand.uniform() > 0.04)
        })
      end
    end

    # Duas pessoas na sede agora.
    for email <- ["carla", "henrique"] do
      user = Accounts.get_user_by(email: "#{email}.exemplo@ufvision.com")

      Repo.insert!(%TimeEntry{
        user_id: user.id,
        clock_in_at: DateTime.add(now, -(40 + :rand.uniform(60)), :minute),
        clock_in_distance_m: :rand.uniform(80)
      })
    end

    # ----------------------------------------------------------------- Tarefas

    done = %{
      "Software" => [
        "Configurar o ROS 2 no computador de bordo",
        "Calibrar a câmera inferior",
        "Detectar a base de pouso por cor",
        "Simular a missão no Gazebo",
        "Ler a bateria pelo MAVLink",
        "Filtrar a altitude do sensor a laser",
        "Ajustar o PID de posição",
        "Gravar os voos em rosbag",
        "Detectar QR Code em voo",
        "Criar a máquina de estados da missão",
        "Reduzir o atraso da câmera",
        "Testar o pouso automático no simulador",
        "Documentar a instalação do ambiente",
        "Seguir linha com a câmera frontal"
      ],
      "Hardware" => [
        "Soldar os quatro ESCs",
        "Trocar os conectores das baterias por XT60",
        "Montar a placa de distribuição",
        "Medir o consumo em voo pairado",
        "Isolar o cabo do GPS",
        "Instalar o botão de emergência",
        "Testar o alcance do rádio",
        "Refazer o chicote do computador de bordo",
        "Calibrar a bússola",
        "Balancear as baterias"
      ],
      "Mecânica" => [
        "Imprimir os protetores das hélices",
        "Cortar os braços em fibra de carbono",
        "Reduzir 80 g do trem de pouso",
        "Desenhar o suporte da câmera inferior",
        "Balancear as hélices",
        "Trocar os amortecedores da controladora",
        "Ensaiar a resistência dos braços",
        "Projetar o mecanismo de carga",
        "Imprimir a caixa da bateria",
        "Revisar os parafusos antes da competição"
      ],
      "Gestão" => [
        "Enviar o relatório para a UFV",
        "Fechar o orçamento das passagens",
        "Publicar o vídeo da competição",
        "Atualizar a proposta de patrocínio",
        "Fazer a prestação de contas do semestre",
        "Encomendar as camisas",
        "Agendar a visita à escola",
        "Organizar as fotos do ano"
      ],
      "Capitania" => [
        "Definir as metas do semestre",
        "Inscrever a equipe na SAE EletroQuad",
        "Dividir as tarefas da competição",
        "Conversar com os professores orientadores",
        "Revisar o regulamento de 2027"
      ]
    }

    # {título, descrição, dias até o prazo ou nil}
    doing = %{
      "Software" => [
        {"Melhorar a detecção com pouca luz", "Comparar limiar adaptativo com a rede treinada.", 6},
        {"Voltar para casa sem GPS", "Usar a odometria visual quando o sinal cair.", 12},
        {"Atualizar para o ROS 2 Jazzy", nil, -3}
      ],
      "Hardware" => [
        {"Montar o segundo drone", "Mesmos motores do primeiro; falta a controladora.", 9},
        {"Trocar o regulador de 5 V", nil, 1}
      ],
      "Mecânica" => [
        {"Refazer o trem de pouso", "Quebrou no último teste. Testar PETG no lugar de PLA.", -2},
        {"Desenhar a nova carenagem", nil, 20}
      ],
      "Gestão" => [
        {"Renovar o patrocínio para 2027", "Mandar o resumo de resultados junto.", 4}
      ],
      "Capitania" => [
        {"Planejar o calendário de 2027", "Marcar os voos de teste e as reuniões gerais.", 8}
      ]
    }

    todo = %{
      "Software" => [
        {"Desviar de obstáculos", "Começar no simulador, com o sensor frontal.", 30},
        {"Painel com os dados do voo ao vivo", nil, nil},
        {"Escrever testes da máquina de estados", nil, 15}
      ],
      "Hardware" => [
        {"Comprar baterias reserva", "Pedir três orçamentos.", 10},
        {"Medir a vibração dos motores", nil, nil},
        {"Organizar o estoque de peças", nil, 25}
      ],
      "Mecânica" => [
        {"Imprimir braços reserva", nil, 14},
        {"Pesar o drone completo", "Limite do regulamento com a bateria maior.", 5}
      ],
      "Gestão" => [
        {"Escrever o edital do processo seletivo", "Vagas por setor, etapas e datas.", 35},
        {"Publicar a retrospectiva do ano", nil, 3},
        {"Cotar hospedagem para a competição", nil, 45}
      ],
      "Capitania" => [
        {"Definir quantas vagas cada setor abre", nil, 28},
        {"Marcar conversa com ex-membros", nil, nil}
      ]
    }

    # Quem entrega mais aparece mais vezes; uma ou outra fica sem responsável.
    assignee = fn sector ->
      team = Accounts.list_users_in(sector)
      if :rand.uniform() < 0.9, do: Enum.at(team, floor(length(team) * :rand.uniform() ** 1.4))
    end

    last_position = fn status -> length(Ufvision.Tasks.list_tasks() |> Enum.filter(&(&1.status == status))) end
    creator = Enum.find(users, &(&1.role == :captain))

    insert_task = fn attrs, position ->
      Repo.insert!(struct!(%Task{creator_id: creator && creator.id, position: 1000 + position}, attrs))
    end

    days = Date.diff(today, first_day)

    done
    |> Enum.flat_map(fn {sector, titles} -> Enum.map(titles, &{sector, &1}) end)
    |> Enum.with_index(last_position.(:done))
    |> Enum.each(fn {{sector, title}, position} ->
      # um pouco mais de entregas nos últimos meses
      day = Date.add(first_day, floor((days - 1) * :rand.uniform() ** 0.7))
      person = assignee.(sector)

      insert_task.(
        %{
          title: title,
          sector: sector,
          status: :done,
          assignee_id: person && person.id,
          due_on: if(:rand.uniform() < 0.8, do: Date.add(day, :rand.uniform(9) - 3)),
          completed_at: at.(day, 9 * 60 + :rand.uniform(10 * 60)),
          inserted_at: at.(Date.add(day, -5 - :rand.uniform(15)), 14 * 60)
        },
        position
      )
    end)

    for {status, by_sector} <- [doing: doing, todo: todo] do
      by_sector
      |> Enum.flat_map(fn {sector, tasks} -> Enum.map(tasks, &{sector, &1}) end)
      |> Enum.with_index(last_position.(status))
      |> Enum.each(fn {{sector, {title, description, due_in}}, position} ->
        person = assignee.(sector)

        insert_task.(
          %{
            title: title,
            description: description,
            sector: sector,
            status: status,
            assignee_id: person && person.id,
            due_on: due_in && Date.add(today, due_in)
          },
          position
        )
      end)
    end

    # ---------------------------------------------- Reuniões e justificativas

    sectors = Accounts.list_sectors()
    pick = fn names -> Enum.filter(sectors, &(&1.name in names)) end

    meeting = fn title, day, minutes, names, attrs ->
      Repo.insert!(
        struct!(
          %Meeting{
            title: title,
            starts_at: at.(day, minutes),
            duration_minutes: 60,
            location: "LABENGE",
            creator_id: creator && creator.id,
            sectors: if(names == :all, do: sectors, else: pick.(names))
          },
          attrs
        )
      )
    end

    past =
      for week <- 1..6 do
        meeting.("Reunião geral", Date.add(today, -7 * week), 18 * 60, :all, %{
          agenda: "Andamento de cada setor e próximos passos."
        })
      end

    meeting.("Integração da câmera nova", Date.add(today, 2), 17 * 60, ["Software", "Hardware"], %{
      agenda: "Cabo, suporte e driver."
    })

    meeting.("Revisão do trem de pouso", Date.add(today, 5), 14 * 60, ["Mecânica"], %{})

    meeting.("Alinhamento com patrocinadores", Date.add(today, 9), 19 * 60, ["Gestão", "Capitania"], %{
      in_person: false,
      online: true,
      location: nil,
      link: "https://meet.google.com/abc-defg-hij",
      duration_minutes: 45
    })

    reasons = [
      "Tinha prova de Cálculo no mesmo horário.",
      "Consulta médica marcada há um mês.",
      "Estava viajando para visitar a família.",
      "Apresentação de trabalho de outra disciplina."
    ]

    for {reason, index} <- Enum.with_index(reasons) do
      held = Enum.at(past, index)

      Repo.insert!(%Justification{
        user_id: Enum.at(users, 3 * index).id,
        meeting_id: held.id,
        meeting_date: Clock.today(held.starts_at),
        reason: reason
      })
    end

    for {name, text} <- [
          {"Escola Exemplo", "Gostaríamos de receber a equipe para uma demonstração em março. É possível?"},
          {"Visitante Exemplo", "Quando abre o próximo processo seletivo? Sou da Engenharia Elétrica."}
        ] do
      Repo.insert!(%Message{name: name, email: "contato@exemplo.com", message: text})
    end
  end)

IO.puts("Dados de exemplo criados. As pessoas novas entram com a senha 12345678.")
