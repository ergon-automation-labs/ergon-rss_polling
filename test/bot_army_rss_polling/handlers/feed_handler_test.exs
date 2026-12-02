defmodule BotArmyRssPolling.Handlers.FeedHandlerTest do
  use ExUnit.Case, async: false

  import Mox

  @moduletag :handlers

  alias BotArmyRssPolling.Handlers.FeedHandler
  alias BotArmyRssPolling.{FeedFetcherMock, FeedStoreMock}

  setup :verify_on_exit!

  setup do
    Application.put_env(:bot_army_rss_polling, :feed_store, FeedStoreMock)
    Application.put_env(:bot_army_rss_polling, :feed_fetcher, FeedFetcherMock)

    on_exit(fn ->
      Application.delete_env(:bot_army_rss_polling, :feed_store)
      Application.delete_env(:bot_army_rss_polling, :feed_fetcher)
    end)
  end

  @add %{"url" => "https://example.com/feed", "company_name" => "Example", "tags" => ["engineering"]}

  describe "rss.feed.list" do
    test "an empty table is an empty list, not an error" do
      expect(FeedStoreMock, :active_feeds, fn -> {:ok, []} end)
      assert {:ok, %{"feeds" => [], "count" => 0}} = FeedHandler.handle("rss.feed.list", %{})
    end

    test "an unseeded table and an unreadable one are different answers" do
      expect(FeedStoreMock, :active_feeds, fn -> :not_seeded end)
      assert {:error, "not_seeded", _} = FeedHandler.handle("rss.feed.list", %{})

      expect(FeedStoreMock, :active_feeds, fn -> {:error, "connection refused"} end)
      assert {:error, "store_unavailable", _} = FeedHandler.handle("rss.feed.list", %{})
    end
  end

  describe "rss.feed.add" do
    test "adds a feed that parses, and reports what the check found" do
      expect(FeedFetcherMock, :fetch, fn "https://example.com/feed" -> {:ok, [%{"title" => "Latest post"}]} end)

      expect(FeedStoreMock, :add, fn attrs ->
        assert attrs["tags"] == ["engineering"]
        assert attrs["added_by"] == "unknown"
        {:ok, Map.take(attrs, ["url", "company_name", "tags"])}
      end)

      assert {:ok, %{"feed" => %{"company_name" => "Example"}, "check" => %{"ok" => true, "items" => 1}}} =
               FeedHandler.handle("rss.feed.add", @add)
    end

    test "refuses a feed that cannot be fetched, unless forced" do
      expect(FeedFetcherMock, :fetch, fn _ -> {:error, {:http_error, 404}} end)

      assert {:error, "feed_unreachable", message} = FeedHandler.handle("rss.feed.add", @add)
      assert message =~ "http_error"

      expect(FeedStoreMock, :add, fn attrs -> {:ok, attrs} end)

      assert {:ok, %{"check" => %{"skipped" => true}}} =
               FeedHandler.handle("rss.feed.add", Map.put(@add, "force", true))
    end

    test "refuses a feed that parses but has no items" do
      expect(FeedFetcherMock, :fetch, fn _ -> {:ok, []} end)
      assert {:error, "feed_unreachable", _} = FeedHandler.handle("rss.feed.add", @add)
    end

    test "refuses a missing name and a duplicate" do
      assert {:error, "invalid", _} = FeedHandler.handle("rss.feed.add", Map.delete(@add, "company_name"))

      expect(FeedFetcherMock, :fetch, fn _ -> {:ok, [%{"title" => "t"}]} end)
      expect(FeedStoreMock, :add, fn _ -> {:error, :already_exists} end)
      assert {:error, "already_exists", _} = FeedHandler.handle("rss.feed.add", @add)
    end

    test "never fetches a refused url" do
      for url <- ["ftp://example.com/x", "http://127.0.0.1/feed", "http://169.254.169.254/latest"] do
        assert {:error, "invalid", _} = FeedHandler.handle("rss.feed.add", %{@add | "url" => url}), url
      end
    end

    test "says when the table is not ready to take a feed" do
      expect(FeedFetcherMock, :fetch, fn _ -> {:ok, [%{"title" => "t"}]} end)
      expect(FeedStoreMock, :add, fn _ -> {:error, :not_ready} end)
      assert {:error, "not_seeded", _} = FeedHandler.handle("rss.feed.add", @add)
    end
  end

  describe "rss.feed.remove" do
    test "removes by url, and says so when there is nothing to remove" do
      expect(FeedStoreMock, :remove, fn "https://example.com/feed" -> {:ok, 1} end)
      assert {:ok, %{"removed" => 1}} = FeedHandler.handle("rss.feed.remove", %{"url" => "https://example.com/feed"})

      expect(FeedStoreMock, :remove, fn _ -> {:error, :not_found} end)
      assert {:error, "not_found", _} = FeedHandler.handle("rss.feed.remove", %{"url" => "https://example.com/feed"})
    end
  end

  describe "rss.feed.check" do
    test "reports the failing feeds among all configured ones" do
      expect(FeedStoreMock, :active_feeds, fn ->
        {:ok, [%{"url" => "https://good.example/feed"}, %{"url" => "https://bad.example/feed"}]}
      end)

      stub(FeedFetcherMock, :fetch, fn
        "https://bad.example/feed" -> {:error, :nxdomain}
        _ -> {:ok, [%{"title" => "ok"}]}
      end)

      assert {:ok, %{"checked" => 2, "failing" => 1, "results" => results}} = FeedHandler.handle("rss.feed.check", %{})
      assert Enum.find(results, &(&1["url"] == "https://bad.example/feed"))["ok"] == false
    end
  end

  test "an unknown subject is an error, not a crash" do
    assert {:error, "unknown_subject", "rss.feed.nope"} = FeedHandler.handle("rss.feed.nope", %{})
  end
end
