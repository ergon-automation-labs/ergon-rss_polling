defmodule BotArmyRssPolling.FeedUrl do
  @moduledoc """
  Which URLs this bot will fetch on someone's say-so.

  Only http(s), and never a loopback, private or link-local address: any publisher on the
  bus can ask this bot to fetch a URL it names.
  """

  @spec validate(term()) :: {:ok, String.t()} | {:error, String.t()}
  def validate(url) when is_binary(url) do
    case URI.parse(String.trim(url)) do
      %URI{scheme: scheme, host: host} = uri
      when scheme in ["http", "https"] and is_binary(host) and host != "" ->
        if blocked_host?(host), do: {:error, "host is not allowed"}, else: {:ok, URI.to_string(uri)}

      _ ->
        {:error, "url must be http(s) with a host"}
    end
  end

  def validate(_), do: {:error, "url is required"}

  defp blocked_host?(host) do
    host = String.downcase(host)

    host in ["localhost", "0.0.0.0"] or String.ends_with?(host, ".local") or
      private_address?(:inet.parse_address(String.to_charlist(host)))
  end

  defp private_address?({:ok, {127, _, _, _}}), do: true
  defp private_address?({:ok, {10, _, _, _}}), do: true
  defp private_address?({:ok, {192, 168, _, _}}), do: true
  defp private_address?({:ok, {169, 254, _, _}}), do: true
  defp private_address?({:ok, {172, second, _, _}}) when second in 16..31, do: true
  defp private_address?({:ok, {0, 0, 0, 0, 0, 0, 0, 1}}), do: true
  defp private_address?(_), do: false
end
