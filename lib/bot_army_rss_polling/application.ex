defmodule BotArmyRssPolling.Application do
  @moduledoc """
  BotArmyRssPolling application supervisor.

  Manages RSS polling bot services:
  - RSS feed poller (GenServer)
  - Feed deduplication filter (ETS)
  - NATS publisher
  - Repo and the rss.feed.* consumer (the feeds table)
  """

  use Application

  @env Mix.env()

  @impl true
  def start(_type, _args) do
    children =
      []
      |> maybe_add_feed_consumer()
      |> maybe_add_dedup_filter()
      |> maybe_add_poller()
      |> maybe_add_health_publisher()
      |> maybe_add_feed_store()
      |> maybe_add_date_night_writer()
      # Each step prepends, so the last one added starts first: Repo, then the feed store, then the poller.
      |> maybe_add_repo()

    opts = [strategy: :one_for_one, name: BotArmyRssPolling.Supervisor]
    Supervisor.start_link(children, opts)
  end

  defp maybe_add_repo(children) do
    if @env == :test, do: children, else: [BotArmyRssPolling.Repo | children]
  end

  defp maybe_add_feed_store(children) do
    if @env == :test, do: children, else: [{BotArmyRssPolling.FeedStore, []} | children]
  end

  defp maybe_add_feed_consumer(children) do
    if @env == :test, do: children, else: [{BotArmyRssPolling.NATS.Consumer, []} | children]
  end

  defp maybe_add_dedup_filter(children) do
    if @env == :test, do: children, else: [{BotArmyRssPolling.DedupFilter, []} | children]
  end

  defp maybe_add_date_night_writer(children) do
    if @env == :test,
      do: children,
      else: [{BotArmyRssPolling.Triggers.DateNight.Writer, []} | children]
  end

  defp maybe_add_health_publisher(children) do
    if @env == :test,
      do: children,
      else: [
        {BotArmyLibraryRuntime.HealthPulsePublisher,
         [
           app_name: :bot_army_rss_polling,
           service: "rss_polling",
           health_signal: {BotArmyRssPolling.Poller, :health_signal, []}
         ]}
        | children
      ]
  end

  defp maybe_add_poller(children) do
    if @env == :test, do: children, else: [{BotArmyRssPolling.Poller, []} | children]
  end
end
