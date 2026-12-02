defmodule BotArmyRssPolling.Handlers.FeedHandler do
  @moduledoc """
  What `rss.feed.add`, `.list`, `.remove` and `.check` do, apart from the NATS plumbing.

  Every function returns `{:ok, data}` or `{:error, code, message}`. `add` fetches the URL
  through `FeedFetcher.fetch/1`, the path the poller uses, and refuses a feed that does not
  parse unless the request says `"force": true`: a feed that was never reachable would sit in
  the table looking configured and never deliver an item.
  """

  alias BotArmyRssPolling.FeedUrl

  @check_concurrency 4
  @check_timeout_ms 30_000

  def handle("rss.feed.list", _payload) do
    case store().active_feeds() do
      {:ok, feeds} -> {:ok, %{"feeds" => feeds, "count" => length(feeds)}}
      other -> unavailable(other)
    end
  end

  def handle("rss.feed.add", payload) do
    with {:ok, url} <- validated_url(payload["url"]),
         :ok <- require_name(payload["company_name"]),
         {:ok, check} <- reachable(url, payload["force"] == true),
         {:ok, feed} <- add(payload, url) do
      {:ok, %{"feed" => feed, "check" => check}}
    end
  end

  def handle("rss.feed.remove", payload) do
    with {:ok, url} <- validated_url(payload["url"]) do
      case store().remove(url) do
        {:ok, count} -> {:ok, %{"removed" => count, "url" => url}}
        {:error, :not_found} -> {:error, "not_found", "no feed with that url"}
        {:error, :not_ready} -> {:error, "not_seeded", "the feeds table is not ready"}
        {:error, reason} -> {:error, "store_unavailable", inspect(reason)}
      end
    end
  end

  def handle("rss.feed.check", %{"url" => url}) when is_binary(url) do
    with {:ok, url} <- validated_url(url) do
      {:ok, check_one(url)}
    end
  end

  def handle("rss.feed.check", _payload) do
    case store().active_feeds() do
      {:ok, feeds} -> {:ok, check_all(feeds)}
      other -> unavailable(other)
    end
  end

  def handle(subject, _payload), do: {:error, "unknown_subject", subject}

  @doc "Fetch one feed the way the poller does, and say what came back."
  def check_one(url) do
    case fetcher().fetch(url) do
      {:ok, items} ->
        %{"url" => url, "ok" => true, "items" => length(items), "latest" => latest_title(items)}

      {:error, reason} ->
        %{"url" => url, "ok" => false, "error" => inspect(reason)}
    end
  end

  defp check_all(feeds) do
    results =
      feeds
      |> Task.async_stream(&check_one(&1["url"]),
        max_concurrency: @check_concurrency,
        timeout: @check_timeout_ms,
        on_timeout: :kill_task,
        ordered: true
      )
      |> Enum.zip(feeds)
      |> Enum.map(fn
        {{:ok, result}, _feed} -> result
        {{:exit, reason}, feed} -> %{"url" => feed["url"], "ok" => false, "error" => inspect(reason)}
      end)

    %{
      "checked" => length(results),
      "failing" => Enum.count(results, &(not &1["ok"])),
      "results" => results
    }
  end

  defp unavailable(:not_seeded),
    do: {:error, "not_seeded", "the feeds table has not been seeded from the pillar yet"}

  defp unavailable({:error, reason}), do: {:error, "store_unavailable", inspect(reason)}

  defp latest_title([%{"title" => title} | _]), do: title
  defp latest_title(_), do: nil

  defp validated_url(url) do
    case FeedUrl.validate(url) do
      {:ok, url} -> {:ok, url}
      {:error, message} -> {:error, "invalid", message}
    end
  end

  defp require_name(name) when is_binary(name) and name != "", do: :ok
  defp require_name(_), do: {:error, "invalid", "company_name is required"}

  defp reachable(_url, true), do: {:ok, %{"skipped" => true}}

  defp reachable(url, false) do
    case check_one(url) do
      %{"ok" => true, "items" => 0} ->
        {:error, "feed_unreachable", "the feed parsed but has no items; pass force to add it anyway"}

      %{"ok" => true} = result ->
        {:ok, result}

      %{"error" => error} ->
        {:error, "feed_unreachable", "#{error}; pass force to add it anyway"}
    end
  end

  defp add(payload, url) do
    attrs = %{
      "url" => url,
      "company_name" => payload["company_name"],
      "tags" => List.wrap(payload["tags"]),
      "added_by" => payload["added_by"] || "unknown"
    }

    case store().add(attrs) do
      {:ok, feed} -> {:ok, feed}
      {:error, :already_exists} -> {:error, "already_exists", "that url is already configured"}
      {:error, :not_ready} -> {:error, "not_seeded", "the feeds table is not ready"}
      {:error, {:invalid, message}} -> {:error, "invalid", message}
      {:error, reason} -> {:error, "store_unavailable", inspect(reason)}
    end
  end

  defp store, do: Application.get_env(:bot_army_rss_polling, :feed_store, BotArmyRssPolling.FeedStore)

  defp fetcher,
    do: Application.get_env(:bot_army_rss_polling, :feed_fetcher, BotArmyRssPolling.FeedFetcher)
end
