defmodule UfvisionWeb.LoginRateLimitTest do
  use UfvisionWeb.ConnCase, async: true

  import Ufvision.AccountsFixtures

  # Cada tentativa vem de um endereço novo (como um navegador diferente).
  defp attempt(email, password, ip \\ unique_ip()) do
    post(%{build_conn() | remote_ip: ip}, ~p"/sessions",
      session: %{email: email, password: password}
    )
  end

  defp unique_ip do
    n = System.unique_integer([:positive])
    {10, rem(div(n, 65_536), 256), rem(div(n, 256), 256), rem(n, 256)}
  end

  test "50 erros do mesmo endereço bloqueiam quem testa uma senha em vários e-mails" do
    user = user_fixture()
    ip = unique_ip()

    # os logins certos não contam: a equipe toda pode estar na mesma rede
    for _ <- 1..3, do: assert(redirected_to(attempt(user.email, valid_user_password(), ip)))
    for n <- 1..50, do: assert(attempt("alvo#{n}@ufvision.test", "comum", ip).status == 200)

    assert html_response(attempt(user.email, valid_user_password(), ip), 429) =~
             "Muitas tentativas"

    assert redirected_to(attempt(user.email, valid_user_password())) == ~p"/ponto"
  end

  test "após 5 tentativas erradas o 6º login é bloqueado (mesmo com a senha certa)" do
    user = user_fixture()

    for _ <- 1..5 do
      assert html_response(attempt(user.email, "errada"), 200) =~ "E-mail ou senha incorretos."
    end

    conn = attempt(user.email, valid_user_password())
    assert html_response(conn, 429) =~ "Muitas tentativas de login"
    refute get_session(conn, :user_id)
  end

  test "login correto zera a contagem" do
    user = user_fixture()

    for _ <- 1..3, do: attempt(user.email, "errada")
    assert redirected_to(attempt(user.email, valid_user_password())) == ~p"/ponto"

    # depois do sucesso, mais 4 erros ainda são permitidos
    for _ <- 1..4 do
      assert html_response(attempt(user.email, "errada"), 200) =~ "incorretos"
    end
  end

  test "o limite é por e-mail: outro membro não é afetado" do
    blocked = user_fixture()
    other = user_fixture()

    for _ <- 1..6, do: attempt(blocked.email, "errada")

    assert redirected_to(attempt(other.email, valid_user_password())) == ~p"/ponto"
  end

  test "maiúsculas e espaços no e-mail não driblam o limite" do
    user = user_fixture()

    for i <- 1..5 do
      email = if rem(i, 2) == 0, do: " " <> String.upcase(user.email), else: user.email
      attempt(email, "errada")
    end

    assert html_response(attempt(user.email, "errada"), 429) =~ "Muitas tentativas"
  end

  test "e-mail inexistente também é limitado (não revela quem está cadastrado)" do
    email = "ninguem#{System.unique_integer([:positive])}@ufvision.test"

    for _ <- 1..5, do: attempt(email, "qualquer")

    assert html_response(attempt(email, "qualquer"), 429) =~ "Muitas tentativas"
  end
end
