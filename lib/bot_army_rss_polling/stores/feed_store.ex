defmodule BotArmyRssPolling.FeedStore do
  @moduledoc """
  Feed storage GenServer.

  Keeps the configured feeds in memory, loaded from the database on init. Writes go to the
  database first and the cache second, so a failed write never shows in the cache.

  A failed load does not look like an empty table. The store records why it could not load and
  answers `{:error, reason}` (or `:not_seeded`), and `BotArmyRssPolling.FeedConfig` falls back
  to the pillar. Every read retries the load until it succeeds, so a database that comes up
  after the bot is picked up without a restart.
  """

  @behaviour BotArmyRssPolling.FeedStoreBehaviour

  use GenServer
  require Logger

  import Ecto.Query

  alias BotArmyRssPolling.{FeedSeed, Repo}
  alias BotArmyRssPolling.Schemas.Feed

  @server __MODULE__
  @call_timeout_ms 10_000

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: @server)
  end

  @impl BotArmyRssPolling.FeedStoreBehaviour
  def active_feeds, do: call(:active_feeds)

  @impl BotArmyRssPolling.FeedStoreBehaviour
  def add(attrs) when is_map(attrs), do: call({:add, attrs})

  @impl BotArmyRssPolling.FeedStoreBehaviour
  def remove(url) when is_binary(url), do: call({:remove, url})

  defp call(message) do
    GenServer.call(@server, message, @call_timeout_ms)
  catch
    :exit, reason -> {:error, {:store_unavailable, inspect(reason)}}
  end

  @impl true
  def init(_opts) do
    state = load()
    Logger.info("FeedStore started: #{describe(state)}")
    {:ok, state}
  end

  @impl true
  def handle_call(:active_feeds, _from, state) do
    state = reload_unless_ready(state)

    reply =
      case state.status do
        :ready -> {:ok, state.feeds}
        :not_seeded -> :not_seeded
        {:unavailable, reason} -> {:error, reason}
      end

    {:reply, reply, state}
  end

  def handle_call({:add, attrs}, _from, state) do
    with_ready(state, fn state -> add_feed(attrs, state) end)
  end

  def handle_call({:remove, url}, _from, state) do
    with_ready(state, fn state -> remove_feed(url, state) end)
  end

  defp with_ready(state, fun) do
    state = reload_unless_ready(state)

    case state.status do
      :ready -> fun.(state)
      _ -> {:reply, {:error, :not_ready}, state}
    end
  end

  defp add_feed(attrs, state) do
    changeset = Feed.changeset(%Feed{}, attrs)

    case Repo.insert(changeset) do
      {:ok, feed} ->
        map = to_map(feed)
        {:reply, {:ok, map}, %{state | feeds: state.feeds ++ [map]}}

      {:error, %Ecto.Changeset{} = failed} ->
        {:reply, {:error, add_error(failed)}, state}
    end
  rescue
    error -> {:reply, {:error, {:store_unavailable, Exception.message(error)}}, state}
  end

  defp remove_feed(url, state) do
    case Repo.delete_all(from f in Feed, where: f.url == ^url) do
      {0, _} ->
        {:reply, {:error, :not_found}, state}

      {count, _} ->
        {:reply, {:ok, count}, %{state | feeds: Enum.reject(state.feeds, &(&1["url"] == url))}}
    end
  rescue
    error -> {:reply, {:error, {:store_unavailable, Exception.message(error)}}, state}
  end

  defp add_error(%Ecto.Changeset{errors: errors}) do
    if Enum.any?(errors, fn {field, {_, meta}} -> field == :url and meta[:constraint] == :unique end) do
      :already_exists
    else
      {:invalid, Enum.map_join(errors, "; ", fn {field, {message, _}} -> "#{field} #{message}" end)}
    end
  end

  defp reload_unless_ready(%{status: :ready} = state), do: state
  defp reload_unless_ready(_state), do: load()

  defp load do
    if FeedSeed.seeded?() do
      feeds =
        Feed
        |> order_by([f], asc: f.inserted_at, asc: f.id)
        |> Repo.all()
        |> Enum.map(&to_map/1)

      %{status: :ready, feeds: feeds}
    else
      %{status: :not_seeded, feeds: []}
    end
  rescue
    error ->
      %{status: {:unavailable, Exception.message(error)}, feeds: []}
  catch
    :exit, reason ->
      %{status: {:unavailable, inspect(reason)}, feeds: []}
  end

  defp describe(%{status: :ready, feeds: feeds}), do: "#{length(feeds)} feeds loaded from the database"
  defp describe(%{status: :not_seeded}), do: "feeds table not seeded yet"
  defp describe(%{status: {:unavailable, reason}}), do: "database unavailable (#{reason})"

  defp to_map(%Feed{} = feed) do
    %{"url" => feed.url, "company_name" => feed.company_name, "tags" => feed.tags}
  end
end
