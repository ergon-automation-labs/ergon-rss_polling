defmodule BotArmyRssPolling.FeedSeed do
  @moduledoc """
  The one-time import of the pillar's feeds into the `feeds` table.

  Run from `BotArmyRssPolling.Release.migrate/0`, before the bot starts. The `feed_seed` row is
  the marker: once it exists the table is the source of truth, so a feed removed afterwards
  stays removed, and a table emptied on purpose stays empty.
  """

  import Ecto.Query

  alias BotArmyRssPolling.Repo
  alias BotArmyRssPolling.Schemas.Feed

  @seed_id 1

  def seeded?, do: Repo.exists?(from s in "feed_seed", where: s.id == @seed_id)

  @doc """
  Imports `feeds` (string-keyed maps) once. Returns `{:ok, {:seeded, count}}`,
  `{:ok, :already_seeded}`, or `{:error, :nothing_to_seed}` when no row is usable: an empty
  seed writes no marker, so the pillar stays the fallback.
  """
  def seed_once(feeds) when is_list(feeds) do
    Repo.transaction(fn ->
      if seeded?(), do: :already_seeded, else: import_feeds(feeds)
    end)
  end

  defp import_feeds(feeds) do
    rows = feeds |> Enum.filter(&usable?/1) |> Enum.map(&row/1)

    if rows == [], do: Repo.rollback(:nothing_to_seed)

    {inserted, _} = Repo.insert_all(Feed, rows, on_conflict: :nothing)

    Repo.insert_all("feed_seed", [%{id: @seed_id, seeded_at: now(), source_count: length(feeds)}])

    {:seeded, inserted}
  end

  defp usable?(%{"url" => url, "company_name" => name}) when is_binary(url) and is_binary(name),
    do: true

  defp usable?(_), do: false

  defp row(feed) do
    %{
      id: Ecto.UUID.generate(),
      url: feed["url"],
      company_name: feed["company_name"],
      tags: List.wrap(feed["tags"]),
      added_by: "seed:pillar",
      inserted_at: now(),
      updated_at: now()
    }
  end

  defp now, do: NaiveDateTime.utc_now() |> NaiveDateTime.truncate(:second)
end
