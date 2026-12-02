defmodule BotArmyRssPolling.Release do
  @moduledoc """
  Release tasks, called from Salt before the bot starts:

      bin/rss_polling_bot eval 'BotArmyRssPolling.Release.migrate()'

  Runs the migrations, then imports the pillar's feeds into the `feeds` table once.
  """

  alias BotArmyLibraryRuntime.Ecto.MigrationRunner
  alias BotArmyRssPolling.{FeedConfig, FeedSeed, Repo}

  @app :bot_army_rss_polling

  def migrate do
    with :ok <- MigrationRunner.run(repo_module: Repo, app_module: @app) do
      seed()
    end
  end

  def seed do
    feeds = FeedConfig.pillar_feeds()

    {:ok, result, _apps} =
      Ecto.Migrator.with_repo(Repo, fn _repo -> FeedSeed.seed_once(feeds) end)

    case result do
      {:ok, {:seeded, count}} ->
        IO.puts("Seeded #{count} of #{length(feeds)} pillar feeds into the feeds table")

      {:ok, :already_seeded} ->
        IO.puts("Feeds already seeded; the table is the source of truth")

      other ->
        IO.puts("Feed seed failed: #{inspect(other)}")
        System.halt(1)
    end

    :ok
  end
end
