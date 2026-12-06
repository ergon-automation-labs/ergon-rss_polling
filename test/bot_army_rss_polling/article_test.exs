defmodule BotArmyRssPolling.ArticleTest do
  use ExUnit.Case, async: true
  @moduletag :core

  alias BotArmyRssPolling.Article
  alias BotArmyRssPolling.NATS.Publisher

  # Same cases as BotArmyInternalDocs.Articles.BatchPlannerTest's UrlNorm block:
  # the two must agree or a fetched article will not find its feed row.
  describe "normalize_url/1 (mirror of internal_docs UrlNorm)" do
    test "https, lowercase host, no port, fragment, tracking or trailing slash" do
      assert {:ok, "https://example.com/a/b?id=2"} =
               Article.normalize_url(
                 "http://EXAMPLE.com:80/a/b/?utm_source=rss&id=2&fbclid=x#top"
               )
    end

    test "keeps www and sorts what query is left" do
      assert {:ok, "https://www.example.com/p?a=1&z=2"} =
               Article.normalize_url("https://www.example.com/p?z=2&a=1&ref=hn")
    end

    test "a bare host and a root slash are the same URL" do
      assert Article.normalize_url("https://example.com/") ==
               Article.normalize_url("https://example.com")
    end

    test "refuses what is not an http(s) URL" do
      assert Article.normalize_url("mailto:x@y.z") == :error
      assert Article.normalize_url("") == :error
      assert Article.normalize_url(nil) == :error
    end
  end

  describe "id/1" do
    test "the same article spelled two ways gets one id the bridge accepts" do
      a = Article.id(%{"url" => "http://Example.com/post/?utm_source=feed"})
      b = Article.id(%{"url" => "https://example.com/post#comments"})

      assert a == b
      assert a =~ ~r/^rss-[0-9a-f]{32}$/
    end

    test "different articles get different ids" do
      refute Article.id(%{"url" => "https://example.com/1"}) ==
               Article.id(%{"url" => "https://example.com/2"})
    end

    test "no usable URL, no id — the bridge mints one as before" do
      assert Article.id(%{"url" => "javascript:alert(1)"}) == nil
      assert Article.id(%{}) == nil
    end
  end

  describe "description/1" do
    test "plain text, clipped" do
      item = %{"description" => "<p>Hello &amp; <b>world</b></p>" <> String.duplicate("x", 2_000)}
      d = Article.description(item)

      assert String.starts_with?(d, "Hello world")
      assert String.length(d) == 1_500
    end

    test "empty or missing is nil" do
      assert Article.description(%{"description" => "  <br/> "}) == nil
      assert Article.description(%{}) == nil
    end
  end

  describe "payloads" do
    @item %{
      "title" => "A thing",
      "url" => "https://x.test/a?utm_source=rss",
      "description" => "<p>What it says</p>"
    }

    test "a finding carries the article id and its description" do
      p = Publisher.finding_payload(@item, 7, ["ai"], "rss_ai_stream")

      assert p["id"] == Article.id(@item)
      assert p["metadata"]["description"] == "What it says"
      assert p["metadata"]["score"] == 7
    end

    test "a date idea carries them too" do
      p =
        Publisher.date_idea_payload(
          @item,
          %{"outing" => 0.9},
          ["date_night"],
          "rss_date_night_stream"
        )

      assert p["id"] == Article.id(@item)
      assert p["metadata"]["description"] == "What it says"
    end

    test "an item with no URL or description posts as before: no id key, no description key" do
      p = Publisher.finding_payload(%{"title" => "t"}, 5, [], "rss_signal_stream")

      refute Map.has_key?(p, "id")
      refute Map.has_key?(p["metadata"], "description")
    end
  end
end
