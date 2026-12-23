defmodule UfvisionWeb.ForgedRequestsTest do
  @moduledoc """
  Pedidos que o site nunca faria (endereço adulterado, formulário forjado, evento
  inventado) recebem uma recusa: não viram erro 500 nem derrubam a tela.
  """
  # Sozinho, sem async: cada gravação avisa todas as telas abertas, e as centenas daqui
  # sobrecarregariam as dos outros testes.
  use UfvisionWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Ufvision.AccountsFixtures

  alias Ufvision.{Accounts, Attendance, Clock, Meetings, Recruitment, Tasks}
  alias Ufvision.Recruitment.Notice

  @too_big "99999999999999999999999"
  # %00 é o byte nulo, que o PostgreSQL não aceita; %FF não é UTF-8.
  @bad_ids ["0", "-1", "abc", "1.5", @too_big, "%00", "1%00", "%FF"]
  @bad_values [
    "",
    "a\0b",
    @too_big,
    "-1",
    "9999-12-31",
    "31/12/9999",
    String.duplicate("a", 20_000),
    %{"x" => "y"},
    %{"data" => "31/12/9999", "hora" => "23:59"},
    %{"data" => "a\0b", "hora" => %{}},
    ["a\0b"],
    [%{"x" => "y"}],
    [@too_big]
  ]

  setup %{conn: conn} do
    captain = user_fixture(%{role: :captain, sector: "Capitania"})
    member = user_fixture()

    conn =
      post(conn, ~p"/sessions", session: %{email: captain.email, password: valid_user_password()})

    %{conn: conn, captain: captain, member: member}
  end

  defp tomorrow, do: Clock.today() |> Date.add(1) |> Date.to_iso8601()

  # Cada campo de `valid`, um por vez, trocado por cada valor ruim; e o formulário inteiro.
  defp corrupted(valid) do
    @bad_values ++ for {key, _} <- valid, bad <- @bad_values, do: Map.put(valid, key, bad)
  end

  # O que quebrou, resumido; `nil` se o servidor respondeu sem erro interno.
  defp problem(label, fun) do
    fun.()
    nil
  rescue
    error -> if Plug.Exception.status(error) >= 500, do: {label, summary(error)}
  catch
    :exit, reason -> {label, reason |> inspect() |> String.slice(0, 160)}
  end

  defp summary(%{__struct__: module} = error),
    do: "#{inspect(module)}: #{error |> Exception.message() |> String.slice(0, 120)}"

  defp request(conn, method, path, params \\ nil) do
    problem({method, path, brief(params)}, fn ->
      conn = conn |> recycle() |> Map.put(:remote_ip, unique_ip())
      assert dispatch(conn, @endpoint, method, path, params).status < 500
    end)
  end

  # O formulário de contato limita os envios por IP.
  defp unique_ip do
    n = System.unique_integer([:positive])
    {10, n |> div(65_536) |> rem(256), n |> div(256) |> rem(256), rem(n, 256)}
  end

  defp brief(params), do: params |> inspect(printable_limit: 30) |> String.slice(0, 200)

  defp problems(results), do: Enum.reject(results, &is_nil/1)

  test "endereço adulterado", %{conn: conn, member: member} do
    ids =
      for bad <- @bad_ids,
          path <- [
            "/membros/#{bad}/foto",
            "/horas/membros/#{bad}",
            "/horas/membros/#{bad}/registros/novo",
            "/horas/registros/#{bad}/editar",
            "/usuarios/#{bad}/cargo",
            "/usuarios/#{bad}/desativar",
            "/tarefas/#{bad}",
            "/reunioes/#{bad}",
            "/processo-seletivo/editais/#{bad}"
          ],
          do: request(conn, :get, path)

    filters =
      for bad <- @bad_ids ++ ["9999-12-31", "x[]=1"],
          query <- [
            "/ponto?pagina",
            "/horas?periodo",
            "/horas/membros/#{member.id}?pagina",
            "/tarefas?setor",
            "/tarefas/nova?para",
            "/reunioes?setor",
            "/calendario?ver=mes&dia",
            "/calendario?ver",
            "/calendario?setor",
            "/desempenho?ver",
            "/desempenho?periodo"
          ],
          path <- ["#{query}=#{bad}", "#{query}[a]=#{bad}"],
          do: request(conn, :get, path)

    assert problems(ids ++ filters) == []
  end

  test "formulário forjado", %{conn: conn, member: member, captain: captain} do
    times = %{
      "clock_in" => %{"data" => "01/12/2026", "hora" => "08:00"},
      "clock_out" => %{"data" => "01/12/2026", "hora" => "10:00"},
      "reason" => "Esqueceu de bater o ponto."
    }

    {:ok, entry} =
      Attendance.create_entry(captain, member, %{
        "clock_in" => "2026-12-02T08:00",
        "clock_out" => "2026-12-02T10:00",
        "reason" => "Esqueceu de bater o ponto."
      })

    forms = [
      {:post, "/contato", "contact",
       %{"name" => "Ana", "email" => "ana@exemplo.com", "message" => "Olá!", "website" => ""}},
      {:post, "/sessions", "session", %{"email" => "ana@exemplo.com", "password" => "12345678"}},
      {:put, "/conta/perfil", "perfil",
       %{
         "name" => "Ana Lima",
         "display_name" => "Ana",
         "registration_number" => "1",
         "photo" => ""
       }},
      {:post, "/faltas", "justification",
       %{
         "meeting_date" => Date.to_iso8601(Clock.today()),
         "meeting_id" => "",
         "reason" => "Prova."
       }},
      {:post, "/horas/membros/#{member.id}/registros", "registro", times},
      {:put, "/horas/registros/#{entry.id}", "registro", times},
      {:post, "/usuarios", "usuario",
       %{
         "name" => "Ana Lima",
         "email" => "ana@exemplo.com",
         "role" => "member",
         "sector" => "Software"
       }},
      {:put, "/usuarios/#{member.id}/cargo", "usuario",
       %{"role" => "member", "sector" => "Hardware"}},
      {:put, "/conta/senha", "conta",
       %{"password" => "x", "password_confirmation" => "x", "current_password" => "x"}}
    ]

    fields =
      for {method, path, name, valid} <- forms, params <- corrupted(valid) do
        request(conn, method, path, %{name => params})
      end

    empty = for {method, path, _, _} <- forms, do: request(conn, method, path, %{})

    name =
      for bad <- @bad_values,
          do: request(conn, :post, "/usuarios/#{member.id}/desativar", %{"confirmacao" => bad})

    ids =
      for bad <- @bad_ids,
          {method, path, params} <- [
            {:post, "/horas/membros/#{bad}/registros", %{"registro" => times}},
            {:put, "/horas/registros/#{bad}", %{"registro" => times}},
            {:post, "/usuarios/#{bad}/senha", %{}},
            {:put, "/usuarios/#{bad}/cargo", %{"usuario" => %{"role" => "member"}}},
            {:post, "/usuarios/#{bad}/desativar", %{"confirmacao" => "x"}},
            {:post, "/usuarios/#{bad}/reativar", %{}},
            {:delete, "/sessions/#{bad}", %{}}
          ],
          bad != "%FF" || method != :delete,
          do: request(conn, method, path, params)

    assert problems(fields ++ empty ++ name ++ ids) == []
  end

  # Tudo o que só o capitão geral (ou quem manda no setor) pode fazer, nos dados de Hardware.
  defp forbidden_actions(captain) do
    target = user_fixture(%{sector: "Hardware", name: "Alvo"})
    gone = user_fixture(%{sector: "Hardware", name: "Saiu"})
    {:ok, gone} = Accounts.deactivate_user_by(captain, gone, "Saiu")

    {:ok, entry} =
      Attendance.create_entry(captain, target, %{
        "clock_in" => "2026-12-02T08:00",
        "clock_out" => "2026-12-02T10:00",
        "reason" => "Esqueceu de bater o ponto."
      })

    {:ok, task} =
      Tasks.create_task(captain, %{"title" => "Trocar hélice", "sector" => "Hardware"})

    [meeting, other] =
      for title <- ["Alinhamento", "Retrospectiva"] do
        {:ok, meeting} =
          Meetings.create_meeting(captain, %{
            "title" => title,
            "starts_at_local" => tomorrow() <> "T19:00",
            "sector_names" => ["Hardware"]
          })

        meeting
      end

    notice = %{
      "title" => "Processo Seletivo",
      "opens_on" => tomorrow(),
      "closes_on" => tomorrow(),
      "notice_url" => "https://exemplo.com/edital.pdf"
    }

    {:ok, open} = Recruitment.save_notice(captain, %Notice{}, notice)

    times = %{
      "clock_in" => "2026-12-01T08:00",
      "clock_out" => "2026-12-01T09:00",
      "reason" => "Registro que ninguém pediu."
    }

    http = fn method, path, params -> &dispatch(recycle(&1), @endpoint, method, path, params) end

    # A tela pode nem abrir para quem ataca; se abrir, o evento vai mesmo sem o botão.
    event = fn path, name, params ->
      fn conn ->
        case live(conn, path) do
          {:ok, view, _html} -> render_hook(view, name, params)
          {:error, {kind, _}} when kind in [:redirect, :live_redirect] -> :ok
        end
      end
    end

    editais = "/processo-seletivo/editais"

    [
      http.(:post, "/usuarios", %{
        "usuario" => %{
          "name" => "Intruso",
          "email" => "intruso@exemplo.com",
          "role" => "sector_head",
          "sector" => "Capitania",
          "captaincy" => "Hardware"
        }
      }),
      http.(:post, "/horas/membros/#{target.id}/registros", %{"registro" => times}),
      http.(:put, "/horas/registros/#{entry.id}", %{
        "registro" => %{
          times
          | "clock_out" => "2026-12-01T07:30",
            "clock_in" => "2026-12-01T07:00"
        }
      }),
      http.(:post, "/usuarios/#{target.id}/senha", %{}),
      http.(:put, "/usuarios/#{target.id}/cargo", %{"usuario" => %{"sector" => "Gestão"}}),
      http.(:post, "/usuarios/#{target.id}/desativar", %{"confirmacao" => "Alvo"}),
      http.(:post, "/usuarios/#{gone.id}/reativar", %{}),
      event.("/tarefas", "move", %{"id" => "#{task.id}", "status" => "done"}),
      event.("/tarefas/#{task.id}", "save", %{"tarefa" => %{"title" => "Forjada"}}),
      event.("/tarefas/#{task.id}", "delete", %{}),
      event.("/reunioes/#{meeting.id}", "save", %{"reuniao" => %{"title" => "Forjada"}}),
      event.("/reunioes/#{meeting.id}", "delete", %{}),
      event.("/reunioes/#{other.id}", "delete", %{"apply_to" => "following"}),
      event.(editais <> "/novo", "save", %{"edital" => notice}),
      event.("#{editais}/#{open.id}", "save", %{"edital" => %{"title" => "Forjado"}}),
      event.("#{editais}/#{open.id}", "delete", %{})
    ]
  end

  # Todo o banco, menos as colunas que mudam sozinhas.
  defp snapshot do
    for table <- ~w(users user_photos tasks meetings meeting_sectors time_entries
                    time_entry_edits absence_justifications selection_notices) do
      Ufvision.Repo.query!("SELECT t::text FROM #{table} t ORDER BY 1").rows
    end
  end

  test "sem permissão, nenhum pedido forjado muda o banco", %{captain: captain} do
    [create_user | others] = actions = forbidden_actions(captain)

    login = fn user ->
      post(build_conn(), ~p"/sessions",
        session: %{email: user.email, password: valid_user_password()}
      )
    end

    before = snapshot()

    for attrs <- [%{}, %{role: :advisor, sector: nil}, %{role: :sector_head, sector: "Mecânica"}] do
      attacker = user_fixture(attrs)
      conn = login.(attacker)
      Enum.each(others, & &1.(conn))
      # o capitão de setor cria contas; o cargo forjado é ignorado (ver Accounts)
      if attacker.role != :sector_head, do: create_user.(conn)
      Ufvision.Repo.delete!(attacker)
      assert {attacker.role, snapshot()} == {attacker.role, before}
    end

    # Os mesmos pedidos, feitos por quem pode, mudam: o ataque era para valer.
    conn = login.(captain)

    for {action, index} <- Enum.with_index(actions) do
      previous = snapshot()
      action.(conn)
      assert {index, snapshot() != previous} == {index, true}
    end
  end

  test "ninguém ganha cargo, setor ou senha pelo próprio perfil", %{member: member} do
    conn =
      post(build_conn(), ~p"/sessions",
        session: %{email: member.email, password: valid_user_password()}
      )

    put(conn, ~p"/conta/perfil", %{
      "perfil" => %{
        "name" => "Nome Novo",
        "id" => "1",
        "role" => "captain",
        "sector" => "Capitania",
        "email" => "outro@exemplo.com",
        "password" => "outra-senha-123",
        "password_hash" => "x",
        "must_change_password" => "true"
      }
    })

    fixed = [:id, :role, :sector, :email, :password_hash, :must_change_password]
    after_attack = Accounts.get_user(member.id)
    assert after_attack.name == "Nome Novo"
    assert Map.take(after_attack, fixed) == Map.take(member, fixed)
  end

  describe "evento forjado" do
    @events ~w(validate save move toggle toggle_all invite_all clock_in clock_out
               toggle_history toggle_people close_people inventado)

    # Depois de cada evento, a tela precisa continuar de pé. `save` pode fechar o
    # formulário, então cada um começa em uma tela nova.
    defp events(conn, path, "save", list),
      do: Enum.map(list, fn params -> with_view(conn, path, &event(&1, path, "save", params)) end)

    defp events(conn, path, name, list) do
      with_view(conn, path, fn view -> Enum.find_value(list, &event(view, path, name, &1)) end)
      |> List.wrap()
    end

    # Fecha a tela no fim: cada uma aberta recarrega a cada mudança no banco.
    defp with_view(conn, path, fun) do
      {:ok, view, _html} = live(conn, path)
      result = fun.(view)
      if Process.alive?(view.pid), do: GenServer.stop(view.pid)
      result
    end

    defp event(view, path, name, params) do
      problem({path, name, brief(params)}, fn ->
        render_hook(view, name, params)
        assert render(view) =~ "<main"
      end)
    end

    defp attack(conn, paths, form, valid) do
      loose =
        for bad <- @bad_values,
            do: Map.new(~w(id status sector before_id apply_to), &{&1, bad})

      forms = Enum.map(corrupted(valid), &%{form => &1})

      # `delete` por último: na tela de um item que existe, ele exclui mesmo.
      [no_form | with_form] = paths

      saves =
        events(conn, no_form, "save", [%{form => valid}]) ++
          Enum.flat_map(with_form, &events(conn, &1, "save", forms))

      saves ++
        Enum.flat_map(paths, fn path ->
          events(conn, path, "validate", forms) ++
            Enum.flat_map(@events, &events(conn, path, &1, [%{} | loose])) ++
            events(conn, path, "delete", [%{}, %{}])
        end)
    end

    setup do
      Process.flag(:trap_exit, true)
      :ok
    end

    test "tarefas", %{conn: conn, captain: captain, member: member} do
      valid = %{
        "title" => "Trocar hélice",
        "description" => "",
        "due_on" => tomorrow(),
        "sector" => "Software",
        "assignee_id" => to_string(member.id)
      }

      {:ok, task} = Tasks.create_task(captain, valid)
      paths = ["/tarefas", "/tarefas/nova", "/tarefas/#{task.id}"]

      moves =
        for bad <- @bad_values,
            do: %{"id" => to_string(task.id), "status" => "doing", "before_id" => bad}

      assert problems(
               events(conn, "/tarefas", "move", moves) ++ attack(conn, paths, "tarefa", valid)
             ) == []
    end

    test "reuniões", %{conn: conn, captain: captain} do
      valid = %{
        "title" => "Alinhamento",
        "starts_at_local" => tomorrow() <> "T19:00",
        "duration_minutes" => "60",
        "in_person" => "true",
        "online" => "true",
        "location" => "LABENGE",
        "link" => "https://exemplo.com",
        "agenda" => "",
        "notes" => "",
        "repeats" => "weekly",
        "repeat_until" => Clock.today() |> Date.add(20) |> Date.to_iso8601(),
        "sector_names" => ["Software"]
      }

      {:ok, meeting} = Meetings.create_meeting(captain, valid)
      paths = ["/reunioes", "/reunioes/nova", "/reunioes/#{meeting.id}"]
      assert conn |> attack(paths, "reuniao", valid) |> problems() == []
    end

    test "editais", %{conn: conn, captain: captain} do
      valid = %{
        "title" => "Processo Seletivo",
        "description" => "",
        "opens_on" => tomorrow(),
        "closes_on" => tomorrow(),
        "notice_url" => "https://exemplo.com/edital.pdf",
        "apply_url" => ""
      }

      {:ok, notice} = Recruitment.save_notice(captain, %Notice{}, valid)
      base = "/processo-seletivo/editais"
      paths = [base, base <> "/novo", "#{base}/#{notice.id}"]
      assert conn |> attack(paths, "edital", valid) |> problems() == []
    end

    test "ponto, calendário, desempenho e mensagens", %{conn: conn} do
      paths = ["/ponto", "/calendario", "/desempenho", "/mensagens"]

      places =
        for bad <- [nil, true, -1, 1.0e300, "20", %{}, []],
            key <- ~w(latitude longitude accuracy error),
            name <- ~w(clock_in clock_out) do
          valid = %{"latitude" => -20.7, "longitude" => -42.8, "accuracy" => 10}
          with_view(conn, "/ponto", &event(&1, "/ponto", name, Map.put(valid, key, bad)))
        end

      assert problems(places ++ attack(conn, paths, "x", %{})) == []
    end
  end
end
