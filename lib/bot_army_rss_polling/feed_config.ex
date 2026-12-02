defmodule BotArmyRssPolling.FeedConfig do
  @moduledoc """
  Loads RSS feed configuration from environment.

  Reads the RSS_FEEDS_JSON environment variable, which is set by Salt
  from the rss_polling pillar. Format:
  ```json
  [
    {
      "url": "https://jobs.lever.co/company/rss",
      "company_name": "Company Name",
      "tags": []
    }
  ]
  ```
  """

  require Logger

  defp store,
    do: Application.get_env(:bot_army_rss_polling, :feed_store, BotArmyRssPolling.FeedStore)

  @doc """
  Get all configured RSS feeds.

  Returns a list of feed maps with keys: url, company_name, tags.
  """
  def feeds do
    case store().active_feeds() do
      {:ok, feeds} ->
        Logger.info("Loaded #{length(feeds)} RSS feeds from the database")
        feeds

      :not_seeded ->
        Logger.warning("Feed table not seeded yet, using the pillar's feeds")
        pillar_feeds()

      {:error, reason} ->
        Logger.error(
          "Could not read feeds from the database (#{inspect(reason)}), using the pillar's feeds"
        )

        pillar_feeds()
    end
  end

  @doc """
  The feeds Salt rendered from the pillar. The seed for the table, and the fallback when the
  table cannot be read.
  """
  def pillar_feeds do
    # The config file (loaded in config/runtime.exs) first, then the environment.
    case BotArmyLibraryRuntime.ConfigLoader.get("RSS_FEEDS_JSON") ||
           System.get_env("RSS_FEEDS_JSON") do
      nil ->
        Logger.warning("RSS_FEEDS_JSON environment variable not set, using empty feed list")
        []

      json_string ->
        case Jason.decode(json_string) do
          {:ok, feeds} ->
            Logger.info("Loaded #{length(feeds)} RSS feeds from configuration")
            feeds

          {:error, reason} ->
            Logger.error("Failed to parse RSS_FEEDS_JSON: #{inspect(reason)}")
            []
        end
    end
  end
end
