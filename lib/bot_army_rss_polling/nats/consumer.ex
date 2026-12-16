defmodule BotArmyRssPolling.NATS.Consumer do
  @moduledoc """
  Answers `rss.feed.*` requests: add, list, remove and check the feeds this bot polls.

  The work is `BotArmyRssPolling.Handlers.FeedHandler`'s. This process subscribes, runs each request in
  its own task so a slow `rss.feed.check` never holds up the next one, and replies in the
  fleet's `{"ok": ...}` shape.
  """

  use GenServer
  require Logger

  alias BotArmyLibraryRuntime.NATS.{Connection, Reply}
  alias BotArmyRssPolling.Handlers.FeedHandler

  @version Mix.Project.config()[:version]
  @registry_heartbeat_ms 20_000

  @subjects [
    %{
      subject: "rss.feed.add",
      type: :request_reply,
      description: "Add a feed (url, company_name, tags; force skips the fetch check)"
    },
    %{subject: "rss.feed.list", type: :request_reply, description: "List the configured feeds"},
    %{subject: "rss.feed.remove", type: :request_reply, description: "Remove a feed by url"},
    %{
      subject: "rss.feed.check",
      type: :request_reply,
      description: "Fetch one feed (url) or every configured feed and report which fail"
    },
    %{
      subject: "job.listings.ingest",
      type: :publish,
      description: "Publish RSS listing for ingest"
    },
    %{
      subject: "bridge.nexus.intelligence.blackboard.evidence.post",
      type: :publish,
      description: "Post RSS evidence to blackboard"
    },
    %{
      subject: "bridge.nexus.intelligence.blackboard.theory.get",
      type: :publish,
      description: "Check theory existence on blackboard"
    },
    %{
      subject: "bridge.nexus.intelligence.blackboard.categories.list",
      type: :publish,
      description: "Fetch blackboard categories"
    },
    %{
      subject: "bridge.nexus.intelligence.blackboard.theory.post",
      type: :publish,
      description: "Post new RSS stream theory"
    }
  ]

  def start_link(opts), do: GenServer.start_link(__MODULE__, opts, name: __MODULE__)

  @impl true
  def init(_opts), do: {:ok, %{conn: nil, attempt: 0}, {:continue, :subscribe}}

  # Only the subjects this bot *answers*. `@subjects` also lists the four intelligence
  # board doors it publishes to, and subscribing those stole them: on 2026-12-16
  # `bridge.care.sovereign.query` answered
  # `{:refused, :unknown_subject, "bridge.nexus.intelligence.blackboard.theory.get"}`
  # whenever this bot's connection happened to be up, because `FeedHandler`'s catch-all
  # answered before `bot_army_intelligence` did. Intermittent, because it raced a
  # reconnect — the census saw the victim as "answered after retry". The registry still
  # advertises every row: the publish rows are real capabilities, they are just not doors.
  @doc false
  def answered_subjects, do: Enum.filter(@subjects, &(&1.type == :request_reply))

  @impl true
  def handle_continue(:subscribe, state) do
    case GenServer.call(Connection, :get_connection, 5_000) do
      {:ok, conn} ->
        Connection.subscribe_to_status()

        Enum.each(answered_subjects(), fn %{subject: subject} ->
          Gnat.sub(conn, self(), subject)
        end)

        register()
        Process.send_after(self(), :registry_heartbeat, @registry_heartbeat_ms)
        Logger.info("rss.feed.* consumer subscribed")
        {:noreply, %{state | conn: conn, attempt: 0}}

      {:error, reason} ->
        delay = Connection.calculate_backoff(state.attempt, 1000)

        Logger.warning(
          "rss.feed.* consumer has no NATS connection (#{inspect(reason)}), retrying in #{delay}ms"
        )

        Process.send_after(self(), :retry_subscribe, delay)
        {:noreply, %{state | attempt: state.attempt + 1}}
    end
  end

  @impl true
  def handle_info(:retry_subscribe, state), do: {:noreply, state, {:continue, :subscribe}}

  def handle_info({:nats, :disconnected}, state), do: {:noreply, %{state | conn: nil}}
  def handle_info({:nats, :connected}, state), do: {:noreply, state, {:continue, :subscribe}}

  def handle_info(:registry_heartbeat, state) do
    if state.conn, do: register()
    Process.send_after(self(), :registry_heartbeat, @registry_heartbeat_ms)
    {:noreply, state}
  end

  def handle_info({:msg, %{topic: subject, body: body, reply_to: reply_to}}, state)
      when is_binary(reply_to) do
    conn = state.conn
    Task.start(fn -> Gnat.pub(conn, reply_to, respond(subject, body)) end)
    {:noreply, state}
  end

  def handle_info({:msg, _no_reply_to}, state), do: {:noreply, state}
  def handle_info(_other, state), do: {:noreply, state}

  @doc false
  def respond(subject, body) do
    case decode(body) do
      {:ok, payload} ->
        case FeedHandler.handle(subject, payload) do
          {:ok, data} -> Reply.ok(data)
          {:error, code, message} -> Reply.error(message, String.to_atom(code))
        end

      :error ->
        Reply.error("request body must be a JSON object", :invalid)
    end
  rescue
    error ->
      Logger.error("#{subject} failed: #{Exception.message(error)}")
      Reply.error("internal error", :internal)
  end

  defp decode(""), do: {:ok, %{}}

  defp decode(body) do
    case Jason.decode(body) do
      {:ok, payload} when is_map(payload) -> {:ok, payload}
      _ -> :error
    end
  end

  defp register do
    deployment_status =
      Application.get_env(:bot_army_rss_polling, :deployment_status, "experimental")

    BotArmyLibraryRuntime.Registry.register("rss_polling", @subjects, @version, deployment_status)
  rescue
    error -> Logger.warning("registry register failed: #{Exception.message(error)}")
  end
end
