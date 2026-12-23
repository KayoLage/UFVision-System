defmodule Ufvision.ContactTest do
  use Ufvision.DataCase, async: true

  import Ufvision.AccountsFixtures

  alias Ufvision.Contact

  defp captain, do: user_fixture(%{role: :captain, sector: "Capitania"})

  defp attrs(overrides) do
    Enum.into(overrides, %{
      name: "Ana",
      email: "ana@exemplo.com",
      message: "Olá, gostaria de apoiar a equipe."
    })
  end

  describe "create_message/1" do
    test "grava a mensagem, sem espaços nas pontas e com e-mail em minúsculas" do
      {:ok, m} = Contact.create_message(attrs(%{name: "  Ana  ", email: "  ANA@Exemplo.COM "}))

      assert m.name == "Ana"
      assert m.email == "ana@exemplo.com"
      assert [%{id: id}] = Contact.list_messages(captain())
      assert id == m.id
    end

    test "nome, e-mail e mensagem são obrigatórios" do
      {:error, cs} = Contact.create_message(%{})

      assert "é obrigatório" in errors_on(cs).name
      assert "é obrigatório" in errors_on(cs).email
      assert "é obrigatório" in errors_on(cs).message
    end

    test "campo só com espaços conta como vazio" do
      {:error, cs} = Contact.create_message(attrs(%{name: "     "}))
      assert errors_on(cs).name != []
    end

    test "e-mail inválido" do
      {:error, cs} = Contact.create_message(attrs(%{email: "sem-arroba"}))
      assert "e-mail inválido" in errors_on(cs).email
    end

    test "mensagem acima de 2000 caracteres é recusada (2000 passa)" do
      assert {:ok, _} = Contact.create_message(attrs(%{message: String.duplicate("a", 2000)}))

      {:error, cs} = Contact.create_message(attrs(%{message: String.duplicate("a", 2001)}))
      assert "use no máximo 2000 caracteres" in errors_on(cs).message
    end
  end

  test "list_messages/1 traz as mais recentes primeiro" do
    {:ok, _} = Contact.create_message(attrs(%{message: "primeira"}))
    {:ok, second} = Contact.create_message(attrs(%{message: "segunda"}))

    assert hd(Contact.list_messages(captain())).id == second.id
  end

  test "só o capitão lê e apaga" do
    {:ok, message} = Contact.create_message(attrs(%{}))

    for user <- [user_fixture(), user_fixture(%{role: :sector_head})] do
      assert Contact.list_messages(user) == []
      assert Contact.delete_message(user, message.id) == {:error, :forbidden}
    end

    captain = captain()
    assert [_] = Contact.list_messages(captain)
    assert Contact.delete_message(captain, message.id) == :ok
    assert Contact.delete_message(captain, message.id) == :ok
    assert Contact.list_messages(captain) == []
  end
end
