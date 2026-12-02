defmodule BotArmyRssPolling.FeedFetcherBehaviour do
  @moduledoc """
  Behaviour for fetching and parsing one feed, so tests can swap the network out.
  """

  @callback fetch(url :: String.t()) :: {:ok, [map()]} | {:error, term()}
end
