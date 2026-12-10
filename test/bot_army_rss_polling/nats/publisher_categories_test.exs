defmodule BotArmyRssPolling.NATS.PublisherCategoriesTest do
  use ExUnit.Case, async: true
  @moduletag :core

  alias BotArmyRssPolling.NATS.Publisher

  defp reply(slugs) do
    rows = Enum.map(slugs, &%{"category" => &1, "theories" => 0, "evidence" => 0})
    %{"ok" => true, "data" => %{"categories" => %{"categories" => rows}}}
  end

  test "the category list is read from the bridge's reply" do
    assert {:ok, ["ai", "engineering", "uncategorized"]} =
             Publisher.parse_categories(reply(["ai", "engineering", "uncategorized"]))
  end

  test "an empty or unexpected reply is an error, never an empty list" do
    assert {:error, :no_categories} = Publisher.parse_categories(reply([]))

    assert {:error, {:unexpected_categories_reply, _}} =
             Publisher.parse_categories(%{"ok" => true})

    assert {:error, {:unexpected_categories_reply, _}} = Publisher.parse_categories(%{})
  end

  test "a tag the bridge lists is used; any other falls back to uncategorized" do
    known = ["ai", "engineering", "uncategorized"]
    assert Publisher.resolve_category("engineering", known) == "engineering"
    assert Publisher.resolve_category("cooking", known) == "uncategorized"
    assert Publisher.resolve_category(nil, known) == "uncategorized"
  end

  # The statement is the only thing the board's gates can reason against, so a stream posted as
  # "RSS findings for rss_ai_stream" is a question nothing can answer. Measured 2026-12-10:
  # rss_ai_stream had 1491 evidence rows and 0 Analyst wakes in 47 surprise judgments.
  test "a stream is posted with a named subject, never the id echoed back" do
    assert Publisher.stream_statement("rss_ai_stream") == "AI Research & Capability Intelligence"

    assert Publisher.stream_statement("rss_engineering_stream") ==
             "Engineering & Systems Intelligence"
  end

  test "a stream nobody has named yet still gets a name, not a placeholder" do
    assert Publisher.stream_statement("rss_marine_biology_stream") ==
             "Marine biology Intelligence"

    for id <- ["rss_ai_stream", "rss_marine_biology_stream", "rss_signal_stream"] do
      statement = Publisher.stream_statement(id)
      refute statement =~ "RSS findings"
      refute statement =~ id
    end
  end
end
