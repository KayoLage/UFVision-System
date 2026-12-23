defmodule UfvisionWeb.RegistrosControllerTest do
  use UfvisionWeb.ConnCase, async: true

  import Ufvision.AccountsFixtures

  alias Ufvision.Attendance.{EntryEdit, TimeEntry}
  alias Ufvision.Repo

  defp login(conn, user) do
    post(conn, ~p"/sessions", session: %{email: user.email, password: valid_user_password()})
  end

  setup do
    captain = user_fixture(%{name: "Cap Chefe", role: :captain, sector: "Capitania"})
    head = user_fixture(%{name: "Chefe Soft", role: :sector_head, sector: "Software"})
    member = user_fixture(%{name: "Membro Soft", role: :member, sector: "Software"})
    outsider = user_fixture(%{name: "Membro Mec", role: :member, sector: "Mecânica"})

    entry =
      Repo.insert!(%TimeEntry{
        user_id: member.id,
        clock_in_at: ~U[2026-12-02 12:00:00Z],
        clock_out_at: ~U[2026-12-02 14:00:00Z]
      })

    %{captain: captain, head: head, member: member, outsider: outsider, entry: entry}
  end

  @params %{
    "registro" => %{
      "clock_in" => "2026-12-02T09:00",
      "clock_out" => "2026-12-02T13:00",
      "reason" => "Esqueceu de bater a saída ao sair"
    }
  }

  describe "sem login" do
    test "tudo é barrado", %{conn: conn, entry: entry, member: member} do
      for path <- [
            ~p"/horas/membros/#{member.id}",
            ~p"/horas/membros/#{member.id}/registros/novo",
            ~p"/horas/registros/#{entry.id}/editar"
          ] do
        assert redirected_to(get(conn, path)) == "/sessions/new"
      end

      assert redirected_to(put(conn, ~p"/horas/registros/#{entry.id}", @params)) ==
               "/sessions/new"
    end
  end

  describe "chefe do setor do membro" do
    test "vê o link de registros em /horas e abre a página do membro", %{
      conn: conn,
      head: head,
      member: member
    } do
      conn = login(conn, head)

      assert html_response(get(conn, ~p"/horas"), 200) =~ ~p"/horas/membros/#{member.id}"

      html = conn |> get(~p"/horas/membros/#{member.id}") |> html_response(200)
      assert html =~ "Registros de Membro Soft"
      assert html =~ "Corrigir"
    end

    test "corrige o registro com justificativa", %{
      conn: conn,
      head: head,
      member: member,
      entry: entry
    } do
      conn = conn |> login(head) |> put(~p"/horas/registros/#{entry.id}", @params)

      assert redirected_to(conn) == ~p"/horas/membros/#{member.id}"
      assert [%EntryEdit{reason: "Esqueceu de bater a saída ao sair"}] = Repo.all(EntryEdit)

      assert DateTime.compare(
               Repo.get!(TimeEntry, entry.id).clock_out_at,
               ~U[2026-12-02 16:00:00Z]
             ) == :eq
    end

    test "sem justificativa reexibe o formulário com erro e não altera nada",
         %{conn: conn, head: head, entry: entry} do
      params = put_in(@params, ["registro", "reason"], "")

      html =
        conn |> login(head) |> put(~p"/horas/registros/#{entry.id}", params) |> html_response(200)

      assert html =~ "Justificativa"
      assert html =~ "aviso--erro"
      assert Repo.all(EntryEdit) == []

      assert DateTime.compare(
               Repo.get!(TimeEntry, entry.id).clock_out_at,
               ~U[2026-12-02 14:00:00Z]
             ) == :eq
    end

    test "cria registro manual", %{conn: conn, head: head, member: member} do
      params = %{
        "registro" => %{
          "clock_in" => %{"data" => "2026-12-01", "hora" => "09:00"},
          "clock_out" => %{"data" => "2026-12-01", "hora" => "12:00"},
          "reason" => "Esqueceu de bater a entrada"
        }
      }

      conn = conn |> login(head) |> post(~p"/horas/membros/#{member.id}/registros", params)
      assert redirected_to(conn) == ~p"/horas/membros/#{member.id}"
      assert [%EntryEdit{action: :created}] = Repo.all(EntryEdit)
    end

    test "mostra o histórico de alterações", %{
      conn: conn,
      head: head,
      member: member,
      entry: entry
    } do
      conn = login(conn, head)
      put(conn, ~p"/horas/registros/#{entry.id}", @params)

      html = conn |> get(~p"/horas/membros/#{member.id}") |> html_response(200)
      assert html =~ "Chefe Soft"
      assert html =~ "Esqueceu de bater a saída ao sair"
    end
  end

  describe "acessos indevidos (redirecionam para /horas, sem alterar nada)" do
    test "chefe de outro setor", %{conn: conn, head: head, outsider: outsider} do
      conn = login(conn, head)
      assert redirected_to(get(conn, ~p"/horas/membros/#{outsider.id}")) == "/horas"

      other_entry =
        Repo.insert!(%TimeEntry{
          user_id: outsider.id,
          clock_in_at: ~U[2026-12-02 12:00:00Z],
          clock_out_at: ~U[2026-12-02 14:00:00Z]
        })

      assert redirected_to(get(conn, ~p"/horas/registros/#{other_entry.id}/editar")) == "/horas"
      assert redirected_to(put(conn, ~p"/horas/registros/#{other_entry.id}", @params)) == "/horas"
      assert Repo.all(EntryEdit) == []
    end

    test "membro comum", %{conn: conn, member: member, outsider: outsider, entry: entry} do
      conn = login(conn, outsider)
      assert redirected_to(get(conn, ~p"/horas/membros/#{member.id}")) == "/horas"
      assert redirected_to(put(conn, ~p"/horas/registros/#{entry.id}", @params)) == "/horas"
      assert Repo.all(EntryEdit) == []
    end

    test "o próprio membro não corrige o seu ponto", %{conn: conn, member: member, entry: entry} do
      conn = login(conn, member)
      assert redirected_to(get(conn, ~p"/horas/membros/#{member.id}")) == "/horas"
      assert redirected_to(put(conn, ~p"/horas/registros/#{entry.id}", @params)) == "/horas"
    end

    test "ids inválidos ou inexistentes dão a mesma resposta", %{conn: conn, captain: captain} do
      conn = login(conn, captain)

      for id <- ["abc", "0", "-3", "999999999"] do
        assert redirected_to(get(conn, "/horas/membros/#{id}")) == "/horas"
        assert redirected_to(get(conn, "/horas/registros/#{id}/editar")) == "/horas"
      end
    end

    test "registro em andamento não abre para correção", %{
      conn: conn,
      captain: captain,
      outsider: outsider
    } do
      open =
        Repo.insert!(%TimeEntry{
          user_id: outsider.id,
          clock_in_at: DateTime.utc_now() |> DateTime.truncate(:second)
        })

      conn = login(conn, captain)
      assert redirected_to(get(conn, ~p"/horas/registros/#{open.id}/editar")) == "/horas"
    end

    test "corpo sem parâmetros não quebra", %{conn: conn, captain: captain, entry: entry} do
      conn = login(conn, captain)
      assert redirected_to(put(conn, ~p"/horas/registros/#{entry.id}", %{})) == "/horas"
    end
  end

  describe "capitão" do
    test "abre o formulário de correção preenchido com o horário de Brasília", %{
      conn: conn,
      captain: captain,
      entry: entry
    } do
      html =
        conn
        |> login(captain)
        |> get(~p"/horas/registros/#{entry.id}/editar")
        |> html_response(200)

      assert html =~ ~s(value="02/12/2026")
      assert html =~ ~s(value="09:00")
      assert html =~ ~s(value="11:00")
    end
  end

  test "membro vê a marca de ajuste no próprio ponto", %{
    conn: conn,
    head: head,
    member: member,
    entry: entry
  } do
    conn |> login(head) |> put(~p"/horas/registros/#{entry.id}", @params)

    html = build_conn() |> login(member) |> get(~p"/ponto?pagina=1") |> html_response(200)
    assert html =~ "ajustado"
  end
end
