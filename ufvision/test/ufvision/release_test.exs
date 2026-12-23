defmodule Ufvision.ReleaseTest do
  use Ufvision.DataCase, async: true

  alias Ufvision.Release
  alias Ufvision.Accounts
  alias Ufvision.Accounts.User

  @env %{"ADMIN_EMAIL" => "capitao@ufvision.com.br", "ADMIN_PASSWORD" => "senha-inicial-123"}

  describe "ensure_admin/1" do
    test "cria um capitão com senha provisória (troca obrigatória no 1º acesso)" do
      assert {:ok, :created, %User{} = user} = Release.ensure_admin(@env)

      assert user.role == :captain
      assert user.sector == "Capitania"
      assert user.name == "Capitão"
      assert user.must_change_password
      assert {:ok, _} = Accounts.authenticate_by_email_and_pass(user.email, "senha-inicial-123")
    end

    test "usa ADMIN_NAME e ADMIN_SECTOR quando informados e normaliza o e-mail" do
      env = %{
        @env
        | "ADMIN_EMAIL" => "  Kayo@UFVision.com.br "
      }

      env = Map.merge(env, %{"ADMIN_NAME" => "Kayo Lage", "ADMIN_SECTOR" => "Gestão"})

      assert {:ok, :created, user} = Release.ensure_admin(env)
      assert user.email == "kayo@ufvision.com.br"
      assert user.name == "Kayo Lage"
      assert user.sector == "Gestão"
    end

    test "não faz nada sem ADMIN_EMAIL ou ADMIN_PASSWORD" do
      assert {:ok, :skipped} = Release.ensure_admin(%{})
      assert {:ok, :skipped} = Release.ensure_admin(Map.delete(@env, "ADMIN_PASSWORD"))
      assert {:ok, :skipped} = Release.ensure_admin(%{@env | "ADMIN_EMAIL" => "   "})
      assert Repo.aggregate(User, :count) == 0
    end

    test "é idempotente: não duplica nem troca a senha de quem já existe" do
      {:ok, :created, user} = Release.ensure_admin(@env)

      assert {:ok, :exists, "capitao@ufvision.com.br"} =
               Release.ensure_admin(%{@env | "ADMIN_PASSWORD" => "outra-senha-999"})

      assert Repo.aggregate(User, :count) == 1
      assert Repo.get!(User, user.id).password_hash == user.password_hash
    end

    test "um e-mail novo recupera o acesso: o capitão geral anterior vira membro" do
      {:ok, :created, old} = Release.ensure_admin(@env)

      {:ok, :created, new} =
        Release.ensure_admin(%{@env | "ADMIN_EMAIL" => "novo@ufvision.com.br"})

      assert Repo.get!(User, old.id).role == :member
      assert Repo.get!(User, new.id).role == :captain
    end

    test "rejeita senha curta sem criar a conta" do
      assert {:error, changeset} = Release.ensure_admin(%{@env | "ADMIN_PASSWORD" => "1234567"})
      assert "use de 8 a 100 caracteres" in errors_on(changeset).password
      assert Repo.aggregate(User, :count) == 0
    end
  end
end
