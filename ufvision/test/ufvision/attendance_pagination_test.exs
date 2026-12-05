defmodule Ufvision.AttendancePaginationTest do
  use Ufvision.DataCase, async: true

  import Ufvision.AccountsFixtures

  alias Ufvision.Attendance
  alias Ufvision.Attendance.TimeEntry
  alias Ufvision.Repo

  setup do
    user = user_fixture()
    base = ~U[2026-01-01 12:00:00Z]

    # 65 visitas de 1h, uma por dia
    for day <- 0..64 do
      clock_in = DateTime.add(base, day * 86_400)

      Repo.insert!(%TimeEntry{
        user_id: user.id,
        clock_in_at: clock_in,
        clock_out_at: DateTime.add(clock_in, 3600)
      })
    end

    %{user: user}
  end

  test "primeira página traz os 30 mais recentes", %{user: user} do
    page = Attendance.paginate_entries(user)

    assert page.total == 65
    assert page.total_pages == 3
    assert page.page == 1
    assert length(page.entries) == 30
    assert hd(page.entries).clock_in_at == DateTime.add(~U[2026-01-01 12:00:00Z], 64 * 86_400)
  end

  test "última página traz o resto, com os mais antigos", %{user: user} do
    page = Attendance.paginate_entries(user, 3)
    assert length(page.entries) == 5
    assert List.last(page.entries).clock_in_at == ~U[2026-01-01 12:00:00Z]
  end

  test "páginas não repetem registros", %{user: user} do
    ids =
      for n <- 1..3, entry <- Attendance.paginate_entries(user, n).entries, do: entry.id

    assert length(ids) == 65
    assert length(Enum.uniq(ids)) == 65
  end

  test "página fora do intervalo é ajustada", %{user: user} do
    assert Attendance.paginate_entries(user, 999).page == 3
    assert Attendance.paginate_entries(user, 0).page == 1
    assert Attendance.paginate_entries(user, -5).page == 1
  end

  test "sem registros: uma página vazia" do
    page = Attendance.paginate_entries(user_fixture())
    assert %{entries: [], page: 1, total_pages: 1, total: 0} = page
  end

  test "não apaga nada do banco", %{user: user} do
    Attendance.paginate_entries(user, 3)
    assert length(Attendance.list_entries(user)) == 65
  end
end
