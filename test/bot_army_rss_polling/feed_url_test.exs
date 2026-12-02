defmodule BotArmyRssPolling.FeedUrlTest do
  use ExUnit.Case, async: true

  @moduletag :core

  alias BotArmyRssPolling.FeedUrl

  test "http and https feeds are accepted" do
    assert {:ok, "https://example.com/feed"} = FeedUrl.validate("https://example.com/feed")
    assert {:ok, "http://example.com/feed"} = FeedUrl.validate(" http://example.com/feed ")
  end

  test "other schemes and hostless urls are refused" do
    for url <- ["ftp://example.com/x", "file:///etc/passwd", "example.com/feed", "https://", "", nil] do
      assert {:error, _} = FeedUrl.validate(url), inspect(url)
    end
  end

  test "loopback, private and link-local hosts are refused: the bus can ask this bot to fetch anything" do
    for host <- ~w(localhost 127.0.0.1 10.0.0.5 192.168.1.9 172.16.0.1 172.31.255.1 169.254.169.254 mini.local 0.0.0.0) do
      assert {:error, "host is not allowed"} = FeedUrl.validate("http://#{host}/feed"), host
    end
  end

  test "a public 172.x address outside the private range is allowed" do
    assert {:ok, _} = FeedUrl.validate("http://172.32.0.1/feed")
  end
end
