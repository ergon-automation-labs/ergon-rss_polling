defmodule BotArmyRssPolling.Repo.Migrations.CreateFeeds do
  use Ecto.Migration

  def change do
    create table(:feeds, primary_key: false) do
      add :id, :uuid, primary_key: true
      add :url, :text, null: false
      add :company_name, :text, null: false
      add :tags, {:array, :text}, null: false, default: []
      add :added_by, :text, null: false, default: "unknown"

      timestamps()
    end

    create unique_index(:feeds, [:url])

    create table(:feed_seed, primary_key: false) do
      add :id, :integer, primary_key: true
      add :seeded_at, :naive_datetime, null: false
      add :source_count, :integer, null: false
    end
  end
end
