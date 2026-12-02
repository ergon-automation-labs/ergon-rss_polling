defmodule BotArmyRssPolling.Schemas.Feed do
  @moduledoc """
  Ecto schema for a configured RSS feed.
  """

  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, Ecto.UUID, autogenerate: true}

  schema "feeds" do
    field :url, :string
    field :company_name, :string
    field :tags, {:array, :string}, default: []
    field :added_by, :string, default: "unknown"

    timestamps()
  end

  @doc false
  def changeset(feed, attrs) do
    feed
    |> cast(attrs, [:url, :company_name, :tags, :added_by])
    |> validate_required([:url, :company_name])
    |> unique_constraint(:url)
  end
end
