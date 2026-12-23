defmodule Ufvision.AccountsTest do
  use Ufvision.DataCase, async: true

  import Ufvision.AccountsFixtures

  alias Ufvision.Accounts
  alias Ufvision.Accounts.User

  describe "register_user/1" do
    test "grava o hash da senha, nunca a senha em texto puro" do
      assert {:ok, %User{} = user} = Accounts.register_user(valid_user_attributes())

      assert user.password_hash != valid_user_password()
      assert Pbkdf2.verify_pass(valid_user_password(), user.password_hash)
    end

    test "normaliza o e-mail (sem espaços e em minúsculas)" do
      {:ok, user} = Accounts.register_user(valid_user_attributes(%{email: "  Foo@Bar.COM "}))
      assert user.email == "foo@bar.com"
    end

    test "rejeita senha com menos de 8 caracteres (mesma regra da troca de senha)" do
      {:error, changeset} = Accounts.register_user(valid_user_attributes(%{password: "1234567"}))
      assert "use de 8 a 100 caracteres" in errors_on(changeset).password

      assert {:ok, _} = Accounts.register_user(valid_user_attributes(%{password: "12345678"}))
    end

    test "rejeita e-mail inválido" do
      {:error, changeset} = Accounts.register_user(valid_user_attributes(%{email: "sem-arroba"}))
      assert "e-mail inválido" in errors_on(changeset).email
    end

    test "rejeita e-mail duplicado, mesmo com maiúsculas diferentes" do
      user = user_fixture()

      {:error, changeset} =
        Accounts.register_user(valid_user_attributes(%{email: String.upcase(user.email)}))

      assert "já está em uso" in errors_on(changeset).email
    end
  end

  describe "authenticate_by_email_and_pass/2" do
    setup do
      %{user: user_fixture()}
    end

    test "aceita credenciais corretas", %{user: user} do
      assert {:ok, %User{id: id}} =
               Accounts.authenticate_by_email_and_pass(user.email, valid_user_password())

      assert id == user.id
    end

    test "não diferencia maiúsculas no e-mail", %{user: user} do
      assert {:ok, _} =
               Accounts.authenticate_by_email_and_pass(
                 String.upcase(user.email),
                 valid_user_password()
               )
    end

    test "senha errada", %{user: user} do
      assert {:error, :unauthorized} =
               Accounts.authenticate_by_email_and_pass(user.email, "senha-errada")
    end

    test "e-mail inexistente" do
      assert {:error, :not_found} =
               Accounts.authenticate_by_email_and_pass("ninguem@ufvision.test", "123456")
    end

    test "entrada malformada não derruba a aplicação" do
      assert {:error, :unauthorized} = Accounts.authenticate_by_email_and_pass(%{}, ["x"])
    end
  end

  describe "cargos e permissões" do
    test "rótulos em português" do
      assert Accounts.role_label(%User{role: :captain}) == "Capitão Geral"

      assert Accounts.role_label(%User{role: :sector_head, sector: "Software"}) ==
               "Capitão Software"

      assert Accounts.role_label(%User{role: :member}) == "Membro"
    end

    test "can_view_all?/1: só capitão e chefe de setor veem dados de todos" do
      assert Accounts.can_view_all?(%User{role: :captain})
      assert Accounts.can_view_all?(%User{role: :sector_head})
      refute Accounts.can_view_all?(%User{role: :member})
    end
  end
end
