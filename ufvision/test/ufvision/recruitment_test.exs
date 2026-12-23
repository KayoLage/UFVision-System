defmodule Ufvision.RecruitmentTest do
  use Ufvision.DataCase, async: true

  import Ufvision.AccountsFixtures

  alias Ufvision.Recruitment
  alias Ufvision.Recruitment.Notice

  @attrs %{
    "title" => "Processo Seletivo 2027",
    "opens_on" => "2027-02-01",
    "closes_on" => "2027-02-15",
    "notice_url" => "drive.google.com/edital"
  }

  setup do
    %{captain: user_fixture(%{role: :captain, sector: "Capitania"})}
  end

  test "abre e encerra sozinho pelas datas, com o último dia incluído", %{captain: captain} do
    {:ok, notice} = Recruitment.save_notice(captain, %Notice{}, @attrs)
    assert notice.notice_url == "https://drive.google.com/edital"

    for {day, status} <- [
          {~D[2027-01-31], :upcoming},
          {~D[2027-02-01], :open},
          {~D[2027-02-15], :open},
          {~D[2027-02-16], :closed}
        ] do
      assert Recruitment.status(notice, day) == status
      assert Recruitment.open_notice(day) == if(status == :open, do: notice)
    end
  end

  test "valida datas, links e campos obrigatórios", %{captain: captain} do
    save = &Recruitment.save_notice(captain, %Notice{}, Map.merge(@attrs, &1))

    assert {:error, changeset} = save.(%{"closes_on" => "2027-01-01"})
    assert %{closes_on: ["deve ser depois da abertura"]} = errors_on(changeset)

    assert {:error, changeset} =
             save.(%{"notice_url" => "javascript:alert(1)", "apply_url" => "javascript:alert(1)"})

    assert %{notice_url: [_], apply_url: [_]} = errors_on(changeset)

    assert {:error, changeset} = Recruitment.save_notice(captain, %Notice{}, %{})
    assert %{title: _, opens_on: _, closes_on: _, notice_url: _} = errors_on(changeset)
  end

  test "só o capitão geral publica, edita e exclui", %{captain: captain} do
    {:ok, notice} = Recruitment.save_notice(captain, %Notice{}, @attrs)

    for role <- [:member, :sector_head] do
      user = user_fixture(%{role: role})
      assert {:error, :forbidden} = Recruitment.save_notice(user, %Notice{}, @attrs)
      assert {:error, :forbidden} = Recruitment.save_notice(user, notice, %{"title" => "Outro"})
      assert {:error, :forbidden} = Recruitment.delete_notice(user, notice)
    end

    refute Recruitment.can_manage?(nil)
    assert {:ok, _} = Recruitment.delete_notice(captain, notice)

    assert {:error, %Ecto.Changeset{}} =
             Recruitment.save_notice(captain, notice, %{"title" => "Tarde"})
  end
end
