defmodule BotArmyRssPolling.FeedStoreBehaviour do
  @moduledoc """
  Behaviour definition for feed storage.

  Allows different implementations (real database, mock) to be swapped via configuration.

  `active_feeds/0` has three answers a caller must tell apart: `{:ok, feeds}` (the table is the
  source of truth, and an empty list is a real answer), `:not_seeded` (the pillar import has
  not run), and `{:error, reason}` (the table could not be read).
  """

  @callback active_feeds() :: {:ok, [map()]} | :not_seeded | {:error, term()}
  @callback add(attrs :: map()) ::
              {:ok, map()} | {:error, :already_exists | :not_ready | {:invalid, String.t()} | term()}
  @callback remove(url :: String.t()) ::
              {:ok, pos_integer()} | {:error, :not_found | :not_ready | term()}
end
