defmodule BotArmyRssPolling.FeedConfigTest do
  use ExUnit.Case, async: false

  import Mox

  @moduletag :core

  alias BotArmyRssPolling.{FeedConfig, FeedStoreMock}

  setup :verify_on_exit!

  setup do
    pillar = ~s([{"url":"https://pillar.example/feed","company_name":"Pillar","tags":[]}])
    System.put_env("RSS_FEEDS_JSON", pillar)
    Application.put_env(:bot_army_rss_polling, :feed_store, FeedStoreMock)

    on_exit(fn ->
      System.delete_env("RSS_FEEDS_JSON")
      Application.delete_env(:bot_army_rss_polling, :feed_store)
    end)
  end

  test "the table wins once it is seeded" do
    expect(FeedStoreMock, :active_feeds, fn ->
      {:ok, [%{"url" => "https://db.example/feed", "company_name" => "DB", "tags" => ["x"]}]}
    end)

    assert [%{"company_name" => "DB"}] = FeedConfig.feeds()
  end

  test "a seeded table that is empty stays empty: removed feeds do not come back from the pillar" do
    expect(FeedStoreMock, :active_feeds, fn -> {:ok, []} end)
    assert FeedConfig.feeds() == []
  end

  test "an unseeded table falls back to the pillar" do
    expect(FeedStoreMock, :active_feeds, fn -> :not_seeded end)
    assert [%{"company_name" => "Pillar"}] = FeedConfig.feeds()
  end

  test "an unreadable table falls back to the pillar rather than polling nothing" do
    expect(FeedStoreMock, :active_feeds, fn -> {:error, "relation \"feeds\" does not exist"} end)
    assert [%{"company_name" => "Pillar"}] = FeedConfig.feeds()
  end
end
