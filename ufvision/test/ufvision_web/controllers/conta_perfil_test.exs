defmodule UfvisionWeb.ContaPerfilTest do
  use UfvisionWeb.ConnCase, async: true

  import Ufvision.AccountsFixtures

  alias Ufvision.{Accounts, Repo, Tasks}

  @png <<0x89, "PNG\r\n", 0x1A, "\n", "resto da imagem">>
  @jpeg <<0xFF, 0xD8, 0xFF, 0xE0, "resto da imagem">>

  setup do
    %{user: user_fixture(%{name: "Maria Eduarda de Souza", sector: "Software"})}
  end

  defp login(conn, user),
    do: post(conn, ~p"/sessions", session: %{email: user.email, password: valid_user_password()})

  defp save(conn, params), do: put(conn, ~p"/conta/perfil", %{"perfil" => params})

  # `name` e `type` são o que o navegador declara, e não valem como prova de nada.
  defp upload(content, name \\ "foto.jpg", type \\ "image/jpeg") do
    path = Path.join(System.tmp_dir!(), "foto-#{System.unique_integer([:positive])}")
    File.write!(path, content)
    on_exit(fn -> File.rm(path) end)
    %Plug.Upload{path: path, filename: name, content_type: type}
  end

  describe "nomes" do
    test "o exibido aparece no dia a dia, e o completo, nas listas oficiais", ctx do
      conn = login(ctx.conn, ctx.user)
      {:ok, _} = Tasks.create_task(ctx.user, %{"title" => "Voo", "assignee_id" => ctx.user.id})
      assert redirected_to(save(conn, %{"display_name" => "  Duda   Souza "})) == "/conta"

      board = conn |> get(~p"/tarefas") |> html_response(200) |> LazyHTML.from_document()
      assert board |> LazyHTML.query(".nav__usuario strong") |> LazyHTML.text() == "Duda Souza"
      assert board |> LazyHTML.query(".avatar") |> LazyHTML.attribute("title") == ["Duda Souza"]

      hours = conn |> get(~p"/horas") |> html_response(200) |> LazyHTML.from_document()
      assert hours |> LazyHTML.query(".tabela") |> LazyHTML.text() =~ "Maria Eduarda de Souza"
    end

    test "em branco, volta a valer o completo", ctx do
      conn = login(ctx.conn, ctx.user)
      save(conn, %{"display_name" => "Duda"})
      save(conn, %{"display_name" => " "})
      assert Accounts.display_name(Repo.reload!(ctx.user)) == "Maria Eduarda de Souza"
    end

    test "recusa nome completo vazio e exibido comprido demais", ctx do
      conn = login(ctx.conn, ctx.user)
      long = String.duplicate("a", 31)
      html = conn |> save(%{"name" => " ", "display_name" => long}) |> html_response(200)

      assert html =~ "Nome completo: é obrigatório"
      assert html =~ "Nome de usuário exibido: use de 2 a 30 caracteres"
      assert %{name: "Maria Eduarda de Souza", display_name: nil} = Repo.reload!(ctx.user)
    end
  end

  test "o e-mail aparece travado, e enviá-lo por fora do formulário não o muda", ctx do
    conn = login(ctx.conn, ctx.user)
    page = conn |> get(~p"/conta") |> html_response(200) |> LazyHTML.from_document()
    field = LazyHTML.query(page, "input[type=email]")
    assert LazyHTML.attribute(field, "value") == [ctx.user.email]
    assert [_] = LazyHTML.attribute(field, "disabled")

    save(conn, %{"display_name" => "Duda", "email" => "outro@ufv.br"})
    saved = Repo.reload!(ctx.user)
    assert saved.display_name == "Duda"
    assert saved.email == ctx.user.email
  end

  describe "foto" do
    test "quem está logado vê; visitante e senha provisória, não", ctx do
      ctx.conn |> login(ctx.user) |> save(%{"photo" => upload(@png)})
      path = "/membros/#{ctx.user.id}/foto"

      colleague = build_conn() |> login(user_fixture()) |> get(path)
      assert response(colleague, 200) == @png
      # o tipo vem do conteúdo, não do que o navegador declarou (image/jpeg)
      assert get_resp_header(colleague, "content-type") == ["image/png"]
      assert get_resp_header(colleague, "x-content-type-options") == ["nosniff"]
      assert ["private" <> _] = get_resp_header(colleague, "cache-control")

      assert build_conn() |> get(path) |> redirected_to() == "/sessions/new"

      captain = user_fixture(%{role: :captain, sector: "Capitania"})
      {:ok, reset, temp} = Accounts.reset_password_by(captain, user_fixture())

      provisional =
        post(build_conn(), ~p"/sessions", session: %{email: reset.email, password: temp})

      assert provisional |> get(path) |> redirected_to() == "/conta/senha"
    end

    test "trocar substitui e muda o endereço; remover apaga", ctx do
      conn = login(ctx.conn, ctx.user)
      save(conn, %{"photo" => upload(@png)})
      first = Repo.reload!(ctx.user).photo_version
      save(conn, %{"photo" => upload(@jpeg)})
      second = Repo.reload!(ctx.user).photo_version

      assert first != second
      assert conn |> get(~p"/membros/#{ctx.user.id}/foto") |> response(200) == @jpeg
      assert conn |> get(~p"/ponto") |> html_response(200) =~ "/foto?v=#{second}"

      # salvar só os nomes não mexe na foto
      save(conn, %{"display_name" => "Duda"})
      assert Repo.reload!(ctx.user).photo_version == second

      delete(conn, ~p"/conta/foto")
      assert conn |> get(~p"/membros/#{ctx.user.id}/foto") |> response(404)
      refute conn |> get(~p"/ponto") |> html_response(200) =~ "/foto?v="
    end

    test "recusa o que não é imagem ou é pesado demais, e não salva o resto", ctx do
      conn = login(ctx.conn, ctx.user)

      for {content, error} <- [
            {"<script>alert(1)</script>", "Foto: use uma imagem"},
            {"<svg xmlns='http://www.w3.org/2000/svg' onload='alert(1)'/>",
             "Foto: use uma imagem"},
            {"", "Foto: use uma imagem"},
            {@png <> String.duplicate("x", 500_000), "Foto: é pesada demais"}
          ] do
        html =
          conn
          |> save(%{
            "display_name" => "Duda",
            "photo" => upload(content, "foto.png", "image/png")
          })
          |> html_response(200)

        assert html =~ error
        assert %{photo_version: nil, display_name: nil} = Repo.reload!(ctx.user)
      end
    end

    test "com um nome inválido, a foto antiga fica como estava", ctx do
      conn = login(ctx.conn, ctx.user)
      save(conn, %{"photo" => upload(@png)})
      version = Repo.reload!(ctx.user).photo_version

      html = conn |> save(%{"name" => "", "photo" => upload(@jpeg)}) |> html_response(200)

      assert html =~ "Nome completo: é obrigatório"
      assert Repo.reload!(ctx.user).photo_version == version
      assert conn |> get(~p"/membros/#{ctx.user.id}/foto") |> response(200) == @png
    end

    test "id estranho ou sem foto responde igual", ctx do
      conn = login(ctx.conn, ctx.user)

      for id <- ["#{ctx.user.id}", "0", "-1", "abc", "99999999999999999999"] do
        assert conn |> get("/membros/#{id}/foto") |> response(404) == ""
      end
    end
  end
end
