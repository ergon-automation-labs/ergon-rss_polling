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
    assert {:error, {:unexpected_categories_reply, _}} = Publisher.parse_categories(%{"ok" => true})
    assert {:error, {:unexpected_categories_reply, _}} = Publisher.parse_categories(%{})
  end

  test "a tag the bridge lists is used; any other falls back to uncategorized" do
    known = ["ai", "engineering", "uncategorized"]
    assert Publisher.resolve_category("engineering", known) == "engineering"
    assert Publisher.resolve_category("cooking", known) == "uncategorized"
    assert Publisher.resolve_category(nil, known) == "uncategorized"
  end
end
