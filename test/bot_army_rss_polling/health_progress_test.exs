defmodule BotArmyRssPolling.HealthProgressTest do
  use ExUnit.Case, async: false

  alias BotArmyLibraryRuntime.Progress
  alias BotArmyRssPolling.{HealthPublisher, Poller}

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

  test "health is degraded when the last poll failed, nominal otherwise" do
    assert HealthPublisher.signal(%{last_error: nil}) == "nominal"
    assert HealthPublisher.signal(%{last_error: {:error, "boom"}}) == "degraded"
    assert HealthPublisher.signal(%{}) == "nominal"
  end
end
