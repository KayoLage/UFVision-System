defmodule Ufvision.RecruitmentTest do
  use Ufvision.DataCase, async: true

  import Ufvision.AccountsFixtures

  alias Ufvision.Recruitment
  alias Ufvision.Recruitment.Notice

  @today ~D[2026-12-23]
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
    {:ok, notice} = Recruitment.save_notice(captain, %Notice{}, @attrs, @today)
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
    save = &Recruitment.save_notice(captain, %Notice{}, Map.merge(@attrs, &1), @today)

    assert {:error, changeset} = save.(%{"closes_on" => "2027-01-01"})
    assert %{closes_on: ["deve ser depois da abertura"]} = errors_on(changeset)

    assert {:error, changeset} =
             save.(%{"notice_url" => "javascript:alert(1)", "apply_url" => "javascript:alert(1)"})

    assert %{notice_url: [_], apply_url: [_]} = errors_on(changeset)

    assert {:error, changeset} = Recruitment.save_notice(captain, %Notice{}, %{})
    assert %{title: _, opens_on: _, closes_on: _, notice_url: _} = errors_on(changeset)
  end

  test "não abre nem encerra antes de hoje, mas um edital antigo ainda se corrige", ctx do
    save = &Recruitment.save_notice(ctx.captain, &1, &2, &3)
    past = %{@attrs | "opens_on" => "2005-08-22", "closes_on" => "2006-12-23"}

    assert {:error, changeset} = save.(%Notice{}, past, @today)
    message = "não pode ser antes de hoje"
    assert %{opens_on: [^message], closes_on: [^message]} = errors_on(changeset)

    # hoje mesmo vale
    today = %{@attrs | "opens_on" => "2026-12-23", "closes_on" => "2026-12-23"}
    assert {:ok, notice} = save.(%Notice{}, today, @today)

    later = ~D[2027-01-10]
    assert {:ok, notice} = save.(notice, %{"title" => "Processo Seletivo 2026"}, later)
    assert {:ok, notice} = save.(notice, %{"closes_on" => "2027-01-20"}, later)
    assert {:error, _} = save.(notice, %{"closes_on" => "2027-01-09"}, later)
  end

  test "só o capitão geral publica, edita e exclui", %{captain: captain} do
    {:ok, notice} = Recruitment.save_notice(captain, %Notice{}, @attrs, @today)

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
