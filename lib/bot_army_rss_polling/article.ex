defmodule BotArmyRssPolling.Article do
  @moduledoc """
  One identity per article, so a re-posted item overwrites its own blackboard row.

  The blackboard keys evidence by `{theory_id, id}` and a post with a known id replaces
  the row. Without an id the bridge mints a UUID per post, and the same URL piled up:
  1,261 of 3,169 rows across the ai/macro/engineering streams on 2026-12-06 repeated a
  URL already on the board.

  The normalisation must agree with `BotArmyInternalDocs.Articles.UrlNorm`, which keys
  fetched articles: https, lowercase host, no port, fragment, tracking parameters or
  trailing slash, query sorted, `www.` kept.
  """

  @tracking ~r/^(utm_.*|ref|ref_src|fbclid|gclid|mc_cid|mc_eid|igshid|si)$/i
  @description_chars 1_500

  @spec normalize_url(term()) :: {:ok, String.t()} | :error
  def normalize_url(url) when is_binary(url) do
    case URI.parse(String.trim(url)) do
      %URI{scheme: scheme, host: host} = uri
      when scheme in ["http", "https"] and is_binary(host) and host != "" ->
        {:ok,
         URI.to_string(%URI{
           scheme: "https",
           host: String.downcase(host),
           port: nil,
           path: path(uri.path),
           query: query(uri.query)
         })}

      _ ->
        :error
    end
  end

  def normalize_url(_url), do: :error

  @doc "`rss-<32 hex>` from the normalised URL, or nil when the item has no usable URL."
  @spec id(map()) :: String.t() | nil
  def id(%{"url" => url}) do
    case normalize_url(url) do
      {:ok, normalized} ->
        "rss-" <>
          (:crypto.hash(:sha256, normalized) |> Base.encode16(case: :lower) |> binary_part(0, 32))

      :error ->
        nil
    end
  end

  def id(_item), do: nil

  @doc "The feed's description as plain text, clipped; nil when there is none."
  @spec description(map()) :: String.t() | nil
  def description(item) do
    case item |> Map.get("description") |> plain() do
      "" -> nil
      text -> clip(text, @description_chars)
    end
  end

  @spec plain(term()) :: String.t()
  def plain(text) when is_binary(text) do
    text
    |> String.replace(~r/<[^>]*>/, " ")
    |> String.replace(~r/&[a-z#0-9]+;/i, " ")
    |> String.replace(~r/\s+/, " ")
    |> String.trim()
  end

  def plain(_text), do: ""

  defp clip(text, max) do
    if String.length(text) <= max, do: text, else: String.slice(text, 0, max - 1) <> "…"
  end

  defp path(nil), do: nil
  defp path("/"), do: nil
  defp path(p), do: String.trim_trailing(p, "/")

  defp query(nil), do: nil

  defp query(q) do
    q
    |> URI.query_decoder()
    |> Enum.reject(fn {k, _} -> Regex.match?(@tracking, k) end)
    |> Enum.sort()
    |> case do
      [] -> nil
      pairs -> URI.encode_query(pairs)
    end
  end
end
