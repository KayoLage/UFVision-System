defmodule UfvisionWeb.PrivacyTest do
  @moduledoc """
  Quem enxerga os dados pessoais dos outros. As rotas vêm do próprio router: uma
  página nova entra nestes testes sozinha.
  """
  use UfvisionWeb.ConnCase, async: true

  import Ufvision.AccountsFixtures

  alias Ufvision.{Absences, Accounts, Attendance, Clock, Contact, Meetings, Recruitment, Tasks}
  alias Ufvision.Recruitment.Notice

  @public [
    {:get, "/"},
    {:get, "/sobre"},
    {:get, "/apoie"},
    {:get, "/processo-seletivo"},
    {:post, "/contato"},
    {:get, "/sessions/new"},
    {:post, "/sessions"},
    {:delete, "/sessions/:id"}
  ]

  # O que cada dado do membro de Hardware vira nas páginas.
  @secrets %{
    email: "alvo-privado@exemplo.com",
    registration: "778899",
    absence: "Consulta que só interessa a mim.",
    edit: "Esqueceu o ponto por motivo pessoal.",
    contact: "Mensagem reservada de um visitante.",
    former_email: "saiu-privado@exemplo.com"
  }

  setup do
    captain = user_fixture(%{role: :captain, sector: "Capitania"})

    target =
      user_fixture(%{
        name: "Alvo da Silva",
        sector: "Hardware",
        email: @secrets.email,
        registration_number: @secrets.registration
      })

    {:ok, target} =
      Accounts.update_profile(target, %{"registration_number" => @secrets.registration})

    former = user_fixture(%{name: "Saiu", sector: "Hardware", email: @secrets.former_email})
    {:ok, _} = Accounts.deactivate_user_by(captain, former, "Saiu")

    {:ok, _} =
      Absences.create_justification(target, %{
        "meeting_date" => Clock.today(),
        "reason" => @secrets.absence
      })

    {:ok, entry} =
      Attendance.create_entry(captain, target, %{
        "clock_in" => "2026-12-02T08:00",
        "clock_out" => "2026-12-02T10:00",
        "reason" => @secrets.edit
      })

    {:ok, _} =
      Contact.create_message(%{
        "name" => "Visitante",
        "email" => "visitante@exemplo.com",
        "message" => @secrets.contact
      })

    tomorrow = Clock.today() |> Date.add(1) |> Date.to_iso8601()

    {:ok, task} =
      Tasks.create_task(captain, %{
        "title" => "Trocar hélice",
        "sector" => "Hardware",
        "due_on" => tomorrow,
        "assignee_id" => target.id
      })

    {:ok, meeting} =
      Meetings.create_meeting(captain, %{
        "title" => "Alinhamento",
        "starts_at_local" => tomorrow <> "T19:00",
        "sector_names" => ["Hardware"]
      })

    {:ok, notice} =
      Recruitment.save_notice(captain, %Notice{}, %{
        "title" => "Processo Seletivo",
        "opens_on" => tomorrow,
        "closes_on" => tomorrow,
        "notice_url" => "https://exemplo.com/edital.pdf"
      })

    ids = [
      {"/membros/:id", target.id},
      {"/usuarios/:id", target.id},
      {"/horas/membros/:user_id", target.id},
      {"/horas/registros/:id", entry.id},
      {"/tarefas/:id", task.id},
      {"/reunioes/:id", meeting.id},
      {"/processo-seletivo/editais/:id", notice.id},
      {"/sessions/:id", target.id}
    ]

    %{captain: captain, ids: ids}
  end

  defp routes, do: Enum.map(UfvisionWeb.Router.__routes__(), &{&1.verb, &1.path})

  # Uma rota nova com id precisa dizer aqui de quem é o id.
  defp fill(path, ids) do
    if path =~ ":" do
      {prefix, id} = Enum.find(ids, fn {prefix, _id} -> String.starts_with?(path, prefix) end)
      String.replace_prefix(path, prefix, String.replace(prefix, ~r/:\w+/, to_string(id)))
    else
      path
    end
  end

  defp login(user) do
    post(build_conn(), ~p"/sessions",
      session: %{email: user.email, password: valid_user_password()}
    )
  end

  # Os dados do alvo que aparecem em alguma página aberta por `conn`.
  defp visible(conn, ids) do
    pages =
      for {:get, path} <- routes(), into: "" do
        conn |> recycle() |> get(fill(path, ids)) |> Map.fetch!(:resp_body)
      end

    for {name, secret} <- @secrets, pages =~ secret, do: name
  end

  test "sem login, toda rota fora da lista pública leva ao login", %{ids: ids} do
    closed = routes() -- @public
    assert length(closed) > 30

    for {verb, path} <- closed do
      conn = dispatch(build_conn(), @endpoint, verb, fill(path, ids), %{})
      assert {verb, path, redirected_to(conn)} == {verb, path, "/sessions/new"}
    end
  end

  test "com senha provisória, só a troca de senha abre", %{captain: captain, ids: ids} do
    {:ok, user, temp} = Accounts.reset_password_by(captain, user_fixture())
    conn = post(build_conn(), ~p"/sessions", session: %{email: user.email, password: temp})

    for {verb, path} <- routes() -- [{:get, "/conta/senha"}, {:put, "/conta/senha"} | @public] do
      answer = conn |> recycle() |> dispatch(@endpoint, verb, fill(path, ids), %{})
      assert {verb, path, redirected_to(answer)} == {verb, path, "/conta/senha"}
    end
  end

  test "cada cargo vê só os dados pessoais que precisa", %{captain: captain, ids: ids} do
    all = Enum.sort(Map.keys(@secrets))

    # controle: os dados estão mesmo nas páginas, para quem administra
    assert captain |> login() |> visible(ids) |> Enum.sort() == all

    assert visible(build_conn(), ids) == []
    assert %{sector: "Software"} |> user_fixture() |> login() |> visible(ids) == []
    # nem um colega do mesmo setor
    assert %{sector: "Hardware"} |> user_fixture() |> login() |> visible(ids) == []

    # capitães e orientador acompanham as faltas, mas não os dados de contato
    other_head = user_fixture(%{role: :sector_head, sector: "Mecânica"})
    assert other_head |> login() |> visible(ids) == [:absence]
    advisor = user_fixture(%{role: :advisor, sector: nil})
    assert advisor |> login() |> visible(ids) == [:absence]

    # o capitão do setor administra as contas dele, mas não lê as mensagens do site
    head = user_fixture(%{role: :sector_head, sector: "Hardware"})
    assert head |> login() |> visible(ids) |> Enum.sort() == all -- [:contact]
  end

  test "a senha nunca fica legível no banco" do
    user = user_fixture(%{password: "helice-azul-42"})

    [[row]] =
      Ufvision.Repo.query!("SELECT u::text FROM users u WHERE id = $1", [user.id]).rows

    refute row =~ "helice-azul-42"
    assert row =~ "$pbkdf2-sha512$"
    # a mesma senha dá outro resultado em outra conta: não dá para comparar pessoas
    assert user_fixture(%{password: "helice-azul-42"}).password_hash != user.password_hash
  end
end
