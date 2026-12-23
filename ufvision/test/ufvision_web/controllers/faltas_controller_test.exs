defmodule UfvisionWeb.FaltasControllerTest do
  use UfvisionWeb.ConnCase, async: true

  import Ufvision.AccountsFixtures

  alias Ufvision.{Absences, Clock}

  defp login(conn, user) do
    post(conn, ~p"/sessions", session: %{email: user.email, password: valid_user_password()})
  end

  defp yesterday, do: Clock.today() |> Date.add(-1) |> Date.to_iso8601()
  defp tomorrow, do: Clock.today() |> Date.add(1) |> Date.to_iso8601()

  describe "GET /faltas" do
    test "membro vê o formulário e a lista 'Minhas justificativas'", %{conn: conn} do
      html = conn |> login(user_fixture()) |> get(~p"/faltas") |> html_response(200)

      assert html =~ ~s(name="justification[meeting_date]")
      assert html =~ ~s(name="justification[reason]")
      assert html =~ "Minhas justificativas"
      assert html =~ "Nenhuma justificativa registrada."
      refute html =~ "Justificativas da equipe"
      # a data máxima do campo é hoje (Brasília)
      assert html =~ ~s(max="#{Date.to_iso8601(Clock.today())}")
    end

    test "sem login redireciona para o login", %{conn: conn} do
      assert redirected_to(get(conn, ~p"/faltas")) == ~p"/sessions/new"
    end
  end

  describe "POST /faltas" do
    test "envio válido grava e mostra na lista", %{conn: conn} do
      user = user_fixture()
      conn = login(conn, user)

      conn =
        post(conn, ~p"/faltas",
          justification: %{meeting_date: yesterday(), reason: "Consulta médica marcada."}
        )

      assert redirected_to(conn) == ~p"/faltas"
      assert Phoenix.Flash.get(conn.assigns.flash, :info) =~ "Justificativa enviada"
      assert [%{reason: "Consulta médica marcada."}] = Absences.list_justifications(user)

      html = conn |> get(~p"/faltas") |> html_response(200)
      assert html =~ "Consulta médica marcada."
    end

    test "motivo curto: mostra o erro, mantém o que foi digitado e não grava", %{conn: conn} do
      user = user_fixture()
      conn = login(conn, user)

      conn = post(conn, ~p"/faltas", justification: %{meeting_date: yesterday(), reason: "curto"})

      html = html_response(conn, 200)
      assert html =~ "escreva pelo menos 10 caracteres"
      assert html =~ "curto"
      assert Absences.list_justifications(user) == []
    end

    test "data futura é recusada", %{conn: conn} do
      user = user_fixture()
      conn = login(conn, user)

      conn =
        post(conn, ~p"/faltas",
          justification: %{meeting_date: tomorrow(), reason: "Motivo bem explicado."}
        )

      assert html_response(conn, 200) =~ "não pode estar no futuro"
      assert Absences.list_justifications(user) == []
    end

    test "formulário sem parâmetros não causa erro 500", %{conn: conn} do
      conn = conn |> login(user_fixture()) |> post(~p"/faltas", %{})
      assert redirected_to(conn) == ~p"/faltas"
      assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "Preencha"
    end

    test "HTML no motivo é escapado (sem XSS)", %{conn: conn} do
      conn = login(conn, user_fixture())
      evil = "<script>alert(1)</script> motivo"

      conn = post(conn, ~p"/faltas", justification: %{meeting_date: yesterday(), reason: evil})
      html = conn |> get(~p"/faltas") |> html_response(200)

      refute html =~ "<script>alert(1)</script>"
      assert html =~ "&lt;script&gt;alert(1)&lt;/script&gt;"
    end

    test "sem login não grava nada", %{conn: conn} do
      conn =
        post(conn, ~p"/faltas",
          justification: %{meeting_date: yesterday(), reason: "Motivo bem explicado."}
        )

      assert redirected_to(conn) == ~p"/sessions/new"
    end
  end

  describe "visibilidade por cargo" do
    setup do
      other = user_fixture(%{name: "Fulana Autora", role: :member})

      {:ok, _} =
        Absences.create_justification(other, %{
          meeting_date: yesterday(),
          reason: "Motivo secreto da Fulana"
        })

      %{author: other}
    end

    test "membro não vê a justificativa de outra pessoa", %{conn: conn} do
      html =
        conn |> login(user_fixture(%{role: :member})) |> get(~p"/faltas") |> html_response(200)

      refute html =~ "Motivo secreto da Fulana"
      refute html =~ "Fulana Autora"
    end

    test "capitão vê a equipe, com a coluna Membro", %{conn: conn} do
      html =
        conn |> login(user_fixture(%{role: :captain})) |> get(~p"/faltas") |> html_response(200)

      assert html =~ "Justificativas da equipe"
      assert html =~ "Fulana Autora"
      assert html =~ "Motivo secreto da Fulana"
      assert html =~ "<th>Membro</th>"
    end

    test "o capitão vê a foto de quem enviou, ou as iniciais", %{conn: conn, author: author} do
      conn = login(conn, user_fixture(%{name: "Bia Capitã", role: :captain}))

      cell = fn ->
        conn
        |> get(~p"/faltas")
        |> html_response(200)
        |> LazyHTML.from_document()
        |> LazyHTML.query(".tabela tbody td:first-child")
      end

      assert cell.() |> LazyHTML.query(".avatar") |> LazyHTML.text() =~ "FA"

      author |> Ecto.Changeset.change(photo_version: "abc") |> Ufvision.Repo.update!()

      assert cell.() |> LazyHTML.query("img") |> LazyHTML.attribute("src") ==
               ["/membros/#{author.id}/foto?v=abc"]
    end

    test "chefe de setor também vê a equipe", %{conn: conn} do
      html =
        conn
        |> login(user_fixture(%{role: :sector_head}))
        |> get(~p"/faltas")
        |> html_response(200)

      assert html =~ "Motivo secreto da Fulana"
    end
  end
end
