defmodule BotArmyRssPolling.JobSieve do
  @moduledoc """
  Specialized triage for job listings. Instead of general significance,
  it looks for "Problem Markers" and "Architectural Pain" that align with
  the Sovereign paradigm.
  """

  require Logger

  @job_budget_ms 180_000
  @poll_ms 2_000

  @doc """
  Triage a batch of job listings. Returns `[{item, result}]`.
  """
  def triage_many([]), do: []

  def triage_many(items) do
    submitted =
      Enum.map(items, fn item ->
        case submit(item) do
          {:ok, job_id} -> {:pending, item, job_id}
          {:error, reason} -> {:done, item, {:error, reason}}
        end
      end)

    deadline = System.monotonic_time(:millisecond) + @job_budget_ms
    done = for {:done, item, result} <- submitted, do: {item, result}
    pending = for {:pending, item, job_id} <- submitted, do: {item, job_id}

    await_all(pending, deadline, done)
  end

  defp submit(item) do
    payload = request_payload(item)

    case BotArmyLibraryRuntime.NATS.Publisher.request("llm.request.chat", payload) do
      {:ok, %{"job_id" => job_id}} when is_binary(job_id) ->
        {:ok, job_id}
      {:ok, %{"ok" => false, "error" => error}} ->
        Logger.error("JobSieve LLM refused: #{inspect(error)}")
        {:error, :api_error}
      {:error, reason} ->
        Logger.error("JobSieve NATS failed: #{inspect(reason)}")
        {:error, :connection_error}
      other ->
        Logger.error("JobSieve unexpected response: #{inspect(other)}")
        {:error, :malformed_response}
    end
  end

  def request_payload(item) do
    text = "Title: #{item["title"] || ""}\nDescription: #{item["description"] || ""}"

    prompt = """
    You are a strategic talent scout for a Sovereign Intelligence Architect.
    Your goal is to identify job listings that aren't just "Software Engineering" roles, 
    but are actually "Architectural Challenges" matching the Sovereign paradigm.

    Sovereign Paradigm Markers:
    1. Agentic Patterns: Multi-agent systems, agent orchestration, autonomous workflows, cognitive architectures, reasoning loops.
    2. Architectural Pain: LLM reliability, agent latency, distributed state consistency, prompt drift, hallucination management, orchestration overhead.
    3. Human-AI Interaction: Human-in-the-loop (HITL), operator interfaces, reducing cognitive load, AI UX, steering AI.
    4. Unconventional Vision: "Build from scratch," "Zero to One," "Rethinking AI," "First Principles architecture."

    Rate the match from 0 to 10:
    - 0-3: Standard dev role, generic requirements, no architectural pain visible.
    - 4-6: Mentions AI/LLMs, but in a tool-using way rather than a system-building way.
    - 7-8: Clear evidence of agentic orchestration or structural AI pain. High architectural match.
    - 9-10: "The Dream." A visionary role seeking to redefine the paradigm of AI interaction/orchestration.

    Output ONLY the integer. No explanation.

    Text:
    #{text}
    """

    %{
      "prompt_context" => %{"prompt" => prompt},
      "source" => "local_ollama",
      "timeout_ms" => @job_budget_ms,
      "think" => false,
      "temperature" => 0,
      "async" => true
    }
  end

  defp await_all([], _deadline, done), do: done

  defp await_all(pending, deadline, done) do
    {still, finished} =
      Enum.reduce(pending, {[], []}, fn {item, job_id}, {still, finished} ->
        case job_status(job_id) do
          :pending -> {[{item, job_id} | still], finished}
          {:done, result} -> {still, [{item, result} | finished]}
        end
      end)

    done = done ++ Enum.reverse(finished)

    cond do
      still == [] ->
        done
      System.monotonic_time(:millisecond) >= deadline ->
        done ++ Enum.map(still, fn {item, _} -> {item, {:error, :timeout}} end)
      true ->
        Process.sleep(@poll_ms)
        await_all(Enum.reverse(still), deadline, done)
    end
  end

  defp job_status(job_id) do
    case BotArmyLibraryRuntime.NATS.Publisher.request("llm.job.status", %{"job_id" => job_id}) do
      {:ok, %{"status" => "completed", "result" => result}} ->
        {:done, read_result(job_id, result)}
      {:ok, %{"status" => "failed"} = job} ->
        {:done, {:error, :api_error}}
      {:ok, %{"status" => status}} when status in ["pending", "running", "queued"] ->
        :pending
      {:ok, other} ->
        {:done, {:error, :malformed_response}}
      {:error, reason} ->
        :pending
    end
  end

  defp read_result(job_id, result) do
    content = content_of(result)
    case parse_score(content) do
      {:ok, score} -> {:ok, score}
      {:error, reason} -> {:error, reason}
    end
  end

  defp content_of(%{"data" => data}) when is_map(data), do: content_of(data)
  defp content_of(%{} = map), do: map["content"] || map["answer"] || map["text"]
  defp content_of(text) when is_binary(text), do: text
  defp content_of(_), do: nil

  defp parse_score(nil), do: {:error, :empty_response}
  defp parse_score(content) when is_binary(content) do
    cleaned =
      content
      |> String.replace(~r/<think>.*?<\/think>/s, "")
      |> String.replace(~r/<think>.*\z/s, "")

    case Regex.run(~r/(?<![\d.])(10|[0-9])(?![\d])/, cleaned) do
      [_, digits] -> {:ok, String.to_integer(digits)}
      _ -> {:error, :parse_error}
    end
  end
  defp parse_score(_), do: {:error, :invalid_type}
end
