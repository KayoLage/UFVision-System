defmodule Ufvision.AccountsFixtures do
  @moduledoc "Dados de apoio para os testes do contexto Accounts."

  alias Ufvision.Accounts

  def unique_user_email, do: "user#{System.unique_integer([:positive])}@ufvision.test"
  def valid_user_password, do: "12345678"

  def valid_user_attributes(attrs \\ %{}) do
    Enum.into(attrs, %{
      name: "Usuário de Teste",
      email: unique_user_email(),
      password: valid_user_password(),
      role: :member,
      sector: "Software"
    })
  end

  def user_fixture(attrs \\ %{}) do
    {:ok, user} =
      attrs
      |> valid_user_attributes()
      |> Accounts.register_user()

    user
  end
end
