defmodule BotArmyRssPolling.HealthProgressTest do
  use ExUnit.Case, async: false

  alias BotArmyLibraryRuntime.Progress
  alias BotArmyRssPolling.Poller

  defmodule FakePoller do
    use GenServer
    def start_link(progress), do: GenServer.start_link(__MODULE__, progress)
    @impl true
    def init(progress), do: {:ok, progress}
    @impl true
    def handle_call(:progress, _from, progress), do: {:reply, progress, progress}
  end

  setup do
    Progress.clear()
    on_exit(&Progress.clear/0)
  end

  test "a finished poll is progress on the poll interval's cadence" do
    Poller.record_progress(:ok)
    worker = Progress.snapshot()["workers"]["poller"]
    assert worker["cadence_seconds"] == 900
    assert worker["last_progress_at"]
  end

  test "a crashed poll is not progress" do
    Poller.record_progress({:error, "boom"})
    assert Progress.snapshot() == nil
  end

  test "health is nominal when the last poll succeeded, degraded when it failed" do
    {:ok, ok} = FakePoller.start_link(%{last_error: nil})
    {:ok, failed} = FakePoller.start_link(%{last_error: {:error, "boom"}})

    assert Poller.health_signal(ok) == "nominal"
    assert Poller.health_signal(failed) == "degraded"
  end

  test "health is nominal before the poller is up: a missing process is not a failed poll" do
    assert Poller.health_signal(:no_such_poller) == "nominal"
  end

  test "the shared pulse accepts the poller's signal as an MFA and resolves it" do
    {:ok, failed} = FakePoller.start_link(%{last_error: {:error, "boom"}})

    assert BotArmyLibraryRuntime.HealthPulsePublisher.resolve_signal(
             {Poller, :health_signal, [failed]}
           ) == "degraded"

    assert BotArmyLibraryRuntime.HealthPulsePublisher.resolve_signal(
             {Poller, :health_signal, [:no_such_poller]}
           ) == "nominal"
  end
end
