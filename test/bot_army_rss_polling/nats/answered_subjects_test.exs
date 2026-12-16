defmodule BotArmyRssPolling.NATS.AnsweredSubjectsTest do
  @moduledoc """
  A bot subscribes to the doors it answers, not to the subjects it publishes to.

  On 2026-12-16 `bot_army_rss_polling` subscribed every row of `@subjects`, including the
  four intelligence board doors it only publishes to. `FeedHandler`'s catch-all then
  answered those doors with `unknown_subject` whenever this bot's connection was up —
  intermittently, because it raced a reconnect — so `bridge.care.sovereign.query` refused
  with `{:refused, :unknown_subject, "bridge.nexus.intelligence.blackboard.theory.get"}`.
  """

  use ExUnit.Case, async: true

  @moduletag :core

  alias BotArmyRssPolling.NATS.Consumer

  test "only request/reply rows are subscribed" do
    subjects = Enum.map(Consumer.answered_subjects(), & &1.subject)

    assert subjects != []
    assert Enum.all?(Consumer.answered_subjects(), &(&1.type == :request_reply))
  end

  test "the intelligence board doors this bot publishes to are not subscribed" do
    subjects = Enum.map(Consumer.answered_subjects(), & &1.subject)

    for subject <- [
          "bridge.nexus.intelligence.blackboard.theory.get",
          "bridge.nexus.intelligence.blackboard.theory.post",
          "bridge.nexus.intelligence.blackboard.evidence.post",
          "bridge.nexus.intelligence.blackboard.categories.list"
        ] do
      refute subject in subjects, "#{subject} is published to, not answered"
    end
  end
end
