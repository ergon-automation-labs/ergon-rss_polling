defmodule BotArmyRssPolling.NATS.Publisher do
  @moduledoc """
  Publishes RSS feed items to the job.listings.ingest subject.

  Items are published as individual ingestion events for deduplication
  and scoring by the job applications bot.
  """

  require Logger

  alias BotArmyRssPolling.Article

  @doc """
  Publish a single RSS feed item to job.listings.ingest.
  """
  def publish_listing(item, company_name, tags)
      when is_map(item) and is_binary(company_name) and is_list(tags) do
    payload = %{
      "source" => "rss",
      "company_name" => company_name,
      "title" => item["title"] || "",
      "url" => item["url"] || "",
      "description" => item["description"] || "",
      "published_at" => item["published_at"] || "",
      "tags" => tags
    }

    event = build_event(payload)

    case BotArmyLibraryRuntime.NATS.Publisher.publish("job.listings.ingest", event) do
      :ok ->
        Logger.debug("Published RSS listing: #{payload["title"]} (#{company_name})")
        :ok

      {:error, reason} ->
        Logger.error("Failed to publish listing: #{inspect(reason)}")
        {:error, reason}
    end
  end

  @doc """
  Publish a high-signal RSS item as a finding to the Intelligence Protocol.
  """
  def publish_finding(item, score, tags \\ [])
      when is_map(item) and is_integer(score) and is_list(tags) do
    # Determine the theory ID based on tags. If tags are empty, use the general stream.
    theory_id =
      case tags do
        [] -> "rss_signal_stream"
        [primary | _] -> "rss_#{primary}_stream"
      end

    # We post this as evidence for the specific topic's theory.
    payload = finding_payload(item, score, tags, theory_id)

    with :ok <- ensure_theory(theory_id, List.first(tags)),
         {:ok, _} <- request("bridge.nexus.intelligence.blackboard.evidence.post", payload) do
      Logger.debug(
        "Posted RSS finding (score #{score}) to #{theory_id}: #{item["title"] || "Untitled"}"
      )

      :ok
    else
      {:error, reason} ->
        Logger.error("Failed to post RSS finding to #{theory_id}: #{inspect(reason)}")
        {:error, reason}
    end
  end

  @doc """
  Post an item Clef judged to be an outing to `rss_date_night_stream`, with what it decided
  (`outing` probability, `energy`, `when`). This is separate from `publish_finding/3`, which
  files by the feed's first tag and so never reached the date-night stream.
  """
  def publish_date_idea(item, %{"outing" => outing} = decision, tags \\ [])
      when is_map(item) and is_number(outing) do
    theory_id = "rss_date_night_stream"

    payload = date_idea_payload(item, decision, tags, theory_id)

    with :ok <- ensure_theory(theory_id, "date_night"),
         {:ok, _} <- request("bridge.nexus.intelligence.blackboard.evidence.post", payload) do
      :ok
    else
      {:error, reason} ->
        Logger.error("Failed to post date idea: #{inspect(reason)}")
        {:error, reason}
    end
  end

  # The article a finding is about, so the blackboard can point back at it. Anything that is not
  # an http(s) URL is sent as nil (absent) rather than refused: a bad feed item must not drop the finding.
  @doc false
  def source_url(%{"url" => url}) when is_binary(url) do
    url = String.trim(url)

    case URI.parse(url) do
      %URI{scheme: scheme, host: host}
      when scheme in ["http", "https"] and is_binary(host) and host != "" ->
        url

      _ ->
        nil
    end
  end

  def source_url(_item), do: nil

  @doc false
  def finding_payload(item, score, tags, theory_id) do
    %{
      "theory_id" => theory_id,
      "summary" => "High-signal RSS item: #{item["title"] || "Untitled"}",
      "stance" => "support",
      "source" => "bot_army_rss_polling",
      "source_url" => source_url(item),
      "observed_by" => "bot_army_rss_polling",
      "observed_at" => DateTime.utc_now() |> DateTime.to_iso8601(),
      "metadata" => %{
        "score" => score,
        "url" => item["url"] || "",
        "title" => item["title"] || "",
        "tags" => tags
      }
    }
    |> with_article(item)
  end

  @doc false
  def date_idea_payload(item, %{"outing" => outing} = decision, tags, theory_id) do
    %{
      "theory_id" => theory_id,
      "summary" => "Date idea: #{item["title"] || "Untitled"}",
      "stance" => "support",
      "source" => "bot_army_rss_polling",
      "source_url" => source_url(item),
      "observed_by" => "bot_army_rss_polling",
      "observed_at" => DateTime.utc_now() |> DateTime.to_iso8601(),
      "metadata" => %{
        "url" => item["url"] || "",
        "title" => item["title"] || "",
        "tags" => tags,
        "outing" => outing,
        "energy" => decision["energy"],
        "when" => decision["when"]
      }
    }
    |> with_article(item)
  end

  # A stable id makes a re-post overwrite its own row; the description gives the reader
  # (and the clustering that groups articles into ideas) more than the headline.
  defp with_article(payload, item) do
    payload
    |> put_present("id", Article.id(item))
    |> update_in(["metadata"], &put_present(&1, "description", Article.description(item)))
  end

  defp put_present(map, _key, nil), do: map
  defp put_present(map, key, value), do: Map.put(map, key, value)

  # The bridge owns the category list. A theory is posted only against a list we just read from
  # it: the board is append-only, so a theory filed under the wrong category stays there.
  @doc false
  def parse_categories(%{"data" => %{"categories" => %{"categories" => rows}}})
      when is_list(rows) do
    case for(%{"category" => slug} <- rows, is_binary(slug), do: slug) do
      [] -> {:error, :no_categories}
      slugs -> {:ok, slugs}
    end
  end

  def parse_categories(other), do: {:error, {:unexpected_categories_reply, other}}

  @doc false
  def resolve_category(wanted, known) do
    if wanted in known, do: wanted, else: "uncategorized"
  end

  defp known_categories do
    with {:ok, reply} <- request("bridge.nexus.intelligence.blackboard.categories.list", %{}) do
      parse_categories(reply)
    end
  end

  # Evidence can only attach to a theory that exists, so post the theory on first sight.
  # Later findings for the same theory reuse it. If the category list cannot be read, no theory
  # is posted and the caller gets an error, so the item is tried again on a later poll.
  defp ensure_theory(theory_id, wanted_category) do
    case request("bridge.nexus.intelligence.blackboard.theory.get", %{"id" => theory_id}) do
      {:ok, _} ->
        :ok

      {:error, %{"code" => "not_found"}} ->
        post_theory(theory_id, wanted_category)

      {:error, reason} ->
        {:error, reason}
    end
  end

  # A stream theory's statement is not decoration. The bridge's Surprise gate and the Analyst's
  # pass gate both ask one question of it — "does this evidence change what the theory says?" —
  # so the statement is the only thing the board can reason against. This used to post
  # "RSS findings for <id>", which asserts nothing, and the gates answered honestly and
  # uselessly: measured 2026-12-10, `rss_ai_stream` carried 1491 evidence rows, had been judged
  # 47 times by Surprise, woke the Analyst 0 times (p(changes) 0.12–0.56), and the 06:02 pass
  # skipped it at p=0.42 — "the evidence tail adds nothing the theory does not already say".
  # It said nothing. The three streams that ever woke the Analyst are the three that carry a
  # seeded name, so a stream gets a name here too: a subject can be changed by its evidence,
  # a placeholder cannot.
  @stream_statements %{
    "ai" => "AI Research & Capability Intelligence",
    "engineering" => "Engineering & Systems Intelligence",
    "macro" => "Macro & Market Regime Intelligence",
    "trading" => "Trading Edge & Market Structure Intelligence",
    "sre_health" => "SRE & Fleet Health Intelligence",
    "tech" => "Technology & Platform Intelligence",
    "culture" => "Culture & Media Intelligence",
    "culinary" => "High-Alpha Culinary Intelligence",
    "growth" => "Growth & Life Elevation Intelligence",
    "gaming" => "Gaming & Night City Intelligence",
    "local" => "Front Range & Local Exploration",
    "vitality" => "Vitality & Bio-hacking Intelligence",
    "gifts" => "Thoughtful Gift Inspiration",
    "date_night" => "Curated Date Night Signals"
  }

  @doc """
  The statement a stream theory is posted with: a named subject, never the id echoed back.

  Unknown tags still get a name, so a new feed category does not arrive as a placeholder.
  """
  @spec stream_statement(String.t()) :: String.t()
  def stream_statement(theory_id) when is_binary(theory_id) do
    slug =
      theory_id
      |> String.replace_prefix("rss_", "")
      |> String.replace_suffix("_stream", "")

    case Map.fetch(@stream_statements, slug) do
      {:ok, statement} ->
        statement

      :error ->
        slug |> String.replace("_", " ") |> String.capitalize() |> then(&(&1 <> " Intelligence"))
    end
  end

  defp post_theory(theory_id, wanted_category) do
    with {:ok, known} <- known_categories(),
         {:ok, _} <-
           request("bridge.nexus.intelligence.blackboard.theory.post", %{
             "id" => theory_id,
             "statement" => stream_statement(theory_id),
             "topic" => "RSS stream",
             "category" => resolve_category(wanted_category, known),
             "proposed_by" => "bot_army_rss_polling",
             "metadata" => %{"source" => "bot_army_rss_polling"}
           }) do
      :ok
    end
  end

  # One request/reply to a bridge subject. The bridge answers {ok: true, data} or {ok: false, code}.
  defp request(subject, payload) do
    case BotArmyLibraryRuntime.NATS.Publisher.request(subject, payload) do
      {:ok, %{"ok" => true} = reply} -> {:ok, reply}
      {:ok, %{"ok" => false} = reply} -> {:error, reply}
      {:ok, other} -> {:error, {:unexpected_reply, other}}
      {:error, reason} -> {:error, reason}
    end
  end

  defp build_event(payload) do
    %{
      "event" => "job.listings.ingest",
      "event_id" => UUID.uuid4() |> to_string(),
      "timestamp" => DateTime.utc_now() |> DateTime.to_iso8601(),
      "source" => "bot_army_rss_polling",
      "source_node" => node() |> Atom.to_string(),
      "triggered_by" => "rss.poller",
      "schema_version" => "1.0",
      "payload" => payload
    }
  end
end
