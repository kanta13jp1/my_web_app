import {
  assertEquals,
  assertStringIncludes,
} from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  type AiCostAnomalyAlert,
  type AiCostCircuitBreakerHistoryEntry,
  type AiCostCircuitBreakerHistoryStore,
  buildAiCostAnomalyAlert,
  checkAiCostAnomaly,
  computeAiCostStatistics,
  consoleAiCostAnomalyAlertSink,
  DEFAULT_AI_COST_ANOMALY_CONFIG,
  evaluateAiCostAnomaly,
  loadAiCostAnomalyAlertConfig,
  resolveAiCostAnomalyConfig,
} from "./ai_call_cost_middleware.ts";

const NOW = "2026-12-15T12:00:00Z";

function entry(
  agent: string,
  cost: number | null,
  recordedAt: string,
): AiCostCircuitBreakerHistoryEntry {
  return {
    agent_name: agent,
    estimated_cost_usd: cost,
    recorded_at: recordedAt,
  };
}

/// Ten baseline records for agent-a around $0.10 (mean 0.10,
/// population stddev ~0.010954, 2-sigma threshold ~0.121908).
function baselineEntries(): AiCostCircuitBreakerHistoryEntry[] {
  const costs = [0.08, 0.09, 0.10, 0.10, 0.10, 0.11, 0.12, 0.10, 0.09, 0.11];
  return costs.map((cost, i) =>
    entry("agent-a", cost, `2026-12-15T10:0${i}:00Z`)
  );
}

function fakeHistoryStore(
  entries: AiCostCircuitBreakerHistoryEntry[],
): AiCostCircuitBreakerHistoryStore & { since: string[] } {
  const since: string[] = [];
  return {
    since,
    listCostsSince(sinceIso) {
      since.push(sinceIso);
      return Promise.resolve(
        entries.filter((e) => e.recorded_at >= sinceIso),
      );
    },
  };
}

Deno.test("config: defaults are sigma 2 / min samples 5 / baseline 24h", () => {
  assertEquals(DEFAULT_AI_COST_ANOMALY_CONFIG, {
    sigmaMultiplier: 2,
    minSamples: 5,
    baselineWindowHours: 24,
  });
  assertEquals(resolveAiCostAnomalyConfig(), DEFAULT_AI_COST_ANOMALY_CONFIG);
  assertEquals(
    resolveAiCostAnomalyConfig({
      sigmaMultiplier: 3,
      minSamples: 10,
      baselineWindowHours: 48,
    }),
    { sigmaMultiplier: 3, minSamples: 10, baselineWindowHours: 48 },
  );
  assertEquals(
    resolveAiCostAnomalyConfig({
      sigmaMultiplier: 0,
      minSamples: 0,
      baselineWindowHours: Number.NaN,
    }),
    DEFAULT_AI_COST_ANOMALY_CONFIG,
  );
});

Deno.test("config: alert is disabled by default and parameters come from env", () => {
  const empty = loadAiCostAnomalyAlertConfig(() => undefined);
  assertEquals(empty.enabled, false);
  assertEquals(empty.anomaly, DEFAULT_AI_COST_ANOMALY_CONFIG);

  const env: Record<string, string> = {
    AI_COST_ANOMALY_ALERT_ENABLED: "true",
    AI_COST_ANOMALY_SIGMA: "2.5",
    AI_COST_ANOMALY_MIN_SAMPLES: "8",
    AI_COST_ANOMALY_BASELINE_HOURS: "12",
  };
  const configured = loadAiCostAnomalyAlertConfig((name) => env[name]);
  assertEquals(configured.enabled, true);
  assertEquals(configured.anomaly, {
    sigmaMultiplier: 2.5,
    minSamples: 8,
    baselineWindowHours: 12,
  });

  const bad = loadAiCostAnomalyAlertConfig((name) =>
    name === "AI_COST_ANOMALY_SIGMA" ? "abc" : undefined
  );
  assertEquals(bad.anomaly.sigmaMultiplier, 2);
});

Deno.test("statistics: mean and population stddev of a known series", () => {
  const stats = computeAiCostStatistics([1, 2, 3, 4, 5]);
  assertEquals(stats.count, 5);
  assertEquals(stats.meanUsd, 3);
  // sqrt(((4+1+0+1+4)/5)) = sqrt(2)
  assertEquals(stats.stdDevUsd, 1.414214);
  assertEquals(computeAiCostStatistics([]), {
    count: 0,
    meanUsd: 0,
    stdDevUsd: 0,
  });
  assertEquals(computeAiCostStatistics([0.5, 0.5, 0.5]).stdDevUsd, 0);
});

Deno.test("evaluate: a cost within 2 sigma of the baseline is not an anomaly", () => {
  const result = evaluateAiCostAnomaly({
    agentName: "agent-a",
    history: baselineEntries(),
    candidateCostUsd: 0.11,
    now: NOW,
  });
  assertEquals(result.anomaly, false);
  assertEquals(result.sampleCount, 10);
  assertEquals(result.meanUsd, 0.1);
  assertEquals(result.observedUsd, 0.11);
  assertEquals(buildAiCostAnomalyAlert(result), null);
});

Deno.test("evaluate: an artificially anomalous cost deviates beyond 2 sigma", () => {
  // Acceptance criterion of #6837: artificially generating an
  // anomalous cost must produce an alert.
  const result = evaluateAiCostAnomaly({
    agentName: "agent-a",
    history: baselineEntries(),
    candidateCostUsd: 1.0,
    now: NOW,
  });
  assertEquals(result.anomaly, true);
  assertEquals(result.meanUsd, 0.1);
  assertEquals(result.stdDevUsd, 0.010954);
  assertEquals(result.thresholdUsd, 0.121908);
  assertEquals(result.zScore !== null && result.zScore > 2, true);

  const alert = buildAiCostAnomalyAlert(result);
  assertEquals(alert?.type, "ai_cost_anomaly_alert");
  assertEquals(alert?.agentName, "agent-a");
  assertEquals(alert?.observedUsd, 1.0);
  assertEquals(alert?.thresholdUsd, 0.121908);
});

Deno.test("evaluate: exactly at mu + 2 sigma counts as a deviation, just below does not", () => {
  const history = [
    entry("agent-a", 0, "2026-12-15T10:00:00Z"),
    entry("agent-a", 2, "2026-12-15T10:05:00Z"),
  ];
  // mean 1, stddev 1, threshold 3 with minSamples lowered to 2.
  const atBoundary = evaluateAiCostAnomaly({
    agentName: "agent-a",
    history,
    candidateCostUsd: 3,
    minSamples: 2,
    now: NOW,
  });
  assertEquals(atBoundary.anomaly, true);
  assertEquals(atBoundary.zScore, 2);

  const below = evaluateAiCostAnomaly({
    agentName: "agent-a",
    history,
    candidateCostUsd: 2.99,
    minSamples: 2,
    now: NOW,
  });
  assertEquals(below.anomaly, false);
});

Deno.test("evaluate: zero-variance baseline flags any cost above the mean", () => {
  const history = [0.1, 0.1, 0.1, 0.1, 0.1].map((cost, i) =>
    entry("agent-a", cost, `2026-12-15T10:0${i}:00Z`)
  );
  const same = evaluateAiCostAnomaly({
    agentName: "agent-a",
    history,
    candidateCostUsd: 0.1,
    now: NOW,
  });
  assertEquals(same.anomaly, false);

  const above = evaluateAiCostAnomaly({
    agentName: "agent-a",
    history,
    candidateCostUsd: 0.11,
    now: NOW,
  });
  assertEquals(above.anomaly, true);
  assertEquals(above.stdDevUsd, 0);
  assertEquals(above.zScore, null);
});

Deno.test("evaluate: too few baseline samples never alerts", () => {
  const history = baselineEntries().slice(0, 3);
  const result = evaluateAiCostAnomaly({
    agentName: "agent-a",
    history,
    candidateCostUsd: 100,
    now: NOW,
  });
  assertEquals(result.anomaly, false);
  assertEquals(result.reason, "insufficient_samples");
  assertEquals(result.sampleCount, 3);
});

Deno.test("evaluate: missing candidate cost is not judged", () => {
  const result = evaluateAiCostAnomaly({
    agentName: "agent-a",
    history: baselineEntries(),
    candidateCostUsd: null,
    now: NOW,
  });
  assertEquals(result.anomaly, false);
  assertEquals(result.reason, "missing_cost");
  assertEquals(result.observedUsd, null);
});

Deno.test("evaluate: other agents and unknown-pricing records do not pollute the baseline", () => {
  const history = [
    ...baselineEntries(),
    entry("agent-b", 50, "2026-12-15T10:30:00Z"),
    entry("agent-b", 60, "2026-12-15T10:35:00Z"),
    entry("agent-a", null, "2026-12-15T10:40:00Z"),
    // Future records are not part of the baseline yet.
    entry("agent-a", 99, "2026-12-15T13:00:00Z"),
  ];
  const result = evaluateAiCostAnomaly({
    agentName: "agent-a",
    history,
    candidateCostUsd: 0.11,
    now: NOW,
  });
  assertEquals(result.anomaly, false);
  assertEquals(result.sampleCount, 10);
  assertEquals(result.meanUsd, 0.1);
});

Deno.test("check: normal cost emits no alert, anomalous cost emits exactly one alert", async () => {
  const store = fakeHistoryStore(baselineEntries());
  const alerts: AiCostAnomalyAlert[] = [];
  const sink = (alert: AiCostAnomalyAlert) => {
    alerts.push(alert);
  };

  const normal = await checkAiCostAnomaly(store, {
    agentName: "agent-a",
    candidateCostUsd: 0.11,
    now: NOW,
  }, sink);
  assertEquals(normal.anomaly, false);
  assertEquals(normal.checked, true);
  assertEquals(normal.alerted, false);
  assertEquals(normal.alert, null);
  assertEquals(alerts.length, 0);
  // Baseline window defaults to the last 24 hours.
  assertEquals(store.since[0], "2026-12-14T12:00:00.000Z");

  const anomalous = await checkAiCostAnomaly(store, {
    agentName: "agent-a",
    candidateCostUsd: 1.0,
    now: NOW,
  }, sink);
  assertEquals(anomalous.anomaly, true);
  assertEquals(anomalous.alerted, true);
  assertEquals(alerts.length, 1);
  assertEquals(alerts[0].type, "ai_cost_anomaly_alert");
  assertEquals(alerts[0].agentName, "agent-a");
  assertEquals(alerts[0].observedUsd, 1.0);
  assertEquals(anomalous.alert, alerts[0]);
});

Deno.test("check: history failure and missing store fail open without throwing", async () => {
  const failingStore: AiCostCircuitBreakerHistoryStore = {
    listCostsSince() {
      return Promise.reject(new Error("db unavailable"));
    },
  };
  const failed = await checkAiCostAnomaly(failingStore, {
    agentName: "agent-a",
    candidateCostUsd: 100,
    now: NOW,
  }, () => {});
  assertEquals(failed.anomaly, false);
  assertEquals(failed.checked, false);
  assertEquals(failed.reason, "db unavailable");
  assertEquals(failed.alerted, false);

  const noStore = await checkAiCostAnomaly(null, {
    agentName: "agent-a",
    candidateCostUsd: 100,
    now: NOW,
  }, () => {});
  assertEquals(noStore.anomaly, false);
  assertEquals(noStore.checked, false);
  assertEquals(noStore.reason, "missing_store");
});

Deno.test("check: a throwing alert sink never breaks detection", async () => {
  const store = fakeHistoryStore(baselineEntries());
  const result = await checkAiCostAnomaly(store, {
    agentName: "agent-a",
    candidateCostUsd: 1.0,
    now: NOW,
  }, () => {
    throw new Error("sink down");
  });
  assertEquals(result.anomaly, true);
  assertEquals(result.alerted, false);
  assertEquals(result.alert?.observedUsd, 1.0);
});

Deno.test("console sink: writes the structured alert as a warning log line", () => {
  const alert: AiCostAnomalyAlert = {
    type: "ai_cost_anomaly_alert",
    agentName: "agent-a",
    observedUsd: 1.0,
    meanUsd: 0.1,
    stdDevUsd: 0.010954,
    thresholdUsd: 0.121908,
    zScore: 82.158,
    sampleCount: 10,
    detectedAt: NOW,
  };
  const originalWarn = console.warn;
  const lines: string[] = [];
  console.warn = (...args: unknown[]) => {
    lines.push(args.map(String).join(" "));
  };
  try {
    consoleAiCostAnomalyAlertSink(alert);
  } finally {
    console.warn = originalWarn;
  }
  assertEquals(lines.length, 1);
  assertStringIncludes(lines[0], "[ai-cost-anomaly]");
  assertStringIncludes(lines[0], '"type":"ai_cost_anomaly_alert"');
  assertStringIncludes(lines[0], '"agentName":"agent-a"');
});
