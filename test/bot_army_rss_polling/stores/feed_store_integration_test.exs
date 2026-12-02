defmodule BotArmyRssPolling.FeedStoreIntegrationTest do
  use ExUnit.Case, async: false

  @moduletag :stores
  @moduletag :integration

  alias BotArmyRssPolling.{FeedSeed, FeedStore, Repo}

  @pillar [
    %{"url" => "https://a.example/feed", "company_name" => "A", "tags" => ["ai"]},
    %{"url" => "https://b.example/feed", "company_name" => "B", "tags" => ["local"]}
  ]

  setup_all do
    start_supervised!(Repo)
    path = Application.app_dir(:bot_army_rss_polling, "priv/repo/migrations")
    Ecto.Migrator.run(Repo, path, :up, all: true, log: false)
    :ok
  end

  setup do
    Repo.query!("TRUNCATE feeds, feed_seed")
    start_supervised!(FeedStore)
    :ok
  end

  defp restart_store do
    stop_supervised!(FeedStore)
    start_supervised!(FeedStore)
  end

  test "before the seed the table is not the source of truth" do
    assert FeedStore.active_feeds() == :not_seeded
  end

  test "seeding imports the pillar once; a feed removed afterwards stays removed across a restart" do
    assert {:ok, {:seeded, 2}} = FeedSeed.seed_once(@pillar)
    restart_store()
    assert {:ok, [%{"url" => "https://a.example/feed", "tags" => ["ai"]}, _]} = FeedStore.active_feeds()

    assert {:ok, 1} = FeedStore.remove("https://a.example/feed")
    assert {:ok, :already_seeded} = FeedSeed.seed_once(@pillar)
    restart_store()
    assert {:ok, [%{"url" => "https://b.example/feed"}]} = FeedStore.active_feeds()
  end

  test "an empty seed writes nothing, so the pillar stays the fallback" do
    assert {:error, :nothing_to_seed} = FeedSeed.seed_once([])
    assert FeedStore.active_feeds() == :not_seeded
  end

  test "removing every feed leaves an empty list, not a fall back to the pillar" do
    {:ok, _} = FeedSeed.seed_once(@pillar)
    restart_store()
    {:ok, 1} = FeedStore.remove("https://a.example/feed")
    {:ok, 1} = FeedStore.remove("https://b.example/feed")
    assert {:ok, []} = FeedStore.active_feeds()
  end

  test "a store started before the seed picks the feeds up on the next read" do
    assert FeedStore.active_feeds() == :not_seeded
    {:ok, _} = FeedSeed.seed_once(@pillar)
    assert {:ok, [_, _]} = FeedStore.active_feeds()
  end

  test "a feed is persisted, a duplicate is refused, and add is refused before the seed" do
    attrs = %{"url" => "https://c.example/feed", "company_name" => "C", "tags" => []}
    assert {:error, :not_ready} = FeedStore.add(attrs)

    {:ok, _} = FeedSeed.seed_once(@pillar)
    assert {:ok, %{"url" => "https://c.example/feed"}} = FeedStore.add(attrs)
    assert {:error, :already_exists} = FeedStore.add(attrs)

    restart_store()
    assert {:ok, feeds} = FeedStore.active_feeds()
    assert "https://c.example/feed" in Enum.map(feeds, & &1["url"])
  end
end
