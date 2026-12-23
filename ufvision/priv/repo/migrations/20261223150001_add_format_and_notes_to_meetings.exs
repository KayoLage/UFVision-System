defmodule Ufvision.Repo.Migrations.AddFormatAndNotesToMeetings do
  use Ecto.Migration

  def change do
    alter table(:meetings) do
      add :in_person, :boolean, null: false, default: true
      add :online, :boolean, null: false, default: false
      add :link, :string, size: 500
      add :notes, :text
    end

    # Antes, o link ficava no campo do local.
    execute(
      """
      UPDATE meetings SET link = location, location = NULL, online = true, in_person = false
      WHERE location ~ '^https?://'
      """,
      "UPDATE meetings SET location = left(link, 255) WHERE location IS NULL AND link IS NOT NULL"
    )
  end
end
