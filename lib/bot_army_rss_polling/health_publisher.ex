defmodule BotArmyRssPolling.HealthPublisher do
  @moduledoc false
  use GenServer
  require Logger

  alias BotArmyLibraryRuntime.SynapseHealth

  @interval_ms 30_000
  @first_ms 2_000

  def start_link(opts \\ []), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @doc false
  def signal(%{last_error: nil}), do: "nominal"
  def signal(%{last_error: _}), do: "degraded"
  def signal(_), do: "nominal"

  @impl true
  def init(_opts) do
    Process.send_after(self(), :publish, @first_ms)
    {:ok, %{}}
  end

  @impl true
  def handle_info(:publish, state) do
    SynapseHealth.publish(
      source: "bot_army_rss_polling",
      service: "rss_polling",
      health_signal: signal(poller_progress())
    )

    Process.send_after(self(), :publish, @interval_ms)
    {:noreply, state}
  rescue
    error ->
      Logger.warning("[HealthPublisher] publish failed: #{Exception.message(error)}")
      Process.send_after(self(), :publish, @interval_ms)
      {:noreply, state}
  end

  defp poller_progress do
    BotArmyRssPolling.Poller.progress()
  catch
    :exit, _ -> %{}
  end
end
