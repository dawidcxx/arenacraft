import { describe, expect, test } from "bun:test";

import { observeVoice, RETENTION_MS, snapshotJson, voiceKey } from "./voicePresence";

describe("SoloQ voice snapshot", () => {
  test("includes every account linked to a connected Discord ID", () => {
    const seen = new Map<number, number>();
    const links = new Map([["person", [12, 17]], ["other", [41]]]);
    observeVoice(seen, ["person", "unlinked"], links, 10_000);
    expect([...seen]).toEqual([[12, 10_000], [17, 10_000]]);
    expect(JSON.parse(snapshotJson(seen, 7_000, 10_000))).toEqual({
      version: 1,
      coverageStartMs: 7_000,
      sampleAtMs: 10_000,
      lastSeenMs: { 12: 10_000, 17: 10_000 },
    });
  });

  test("never replaces a positive sighting with a negative event", () => {
    const seen = new Map([[12, 10_000]]);
    const links = new Map([["person", [12]]]);
    observeVoice(seen, [], links, 11_000);
    expect(seen.get(12)).toBe(10_000);
    observeVoice(seen, ["person"], links, 12_000); // moved to another room
    expect(seen.get(12)).toBe(12_000);
    observeVoice(seen, [], links, 12_000 + RETENTION_MS);
    expect(seen.has(12)).toBe(true);
    observeVoice(seen, [], links, 12_001 + RETENTION_MS);
    expect(seen.has(12)).toBe(false);
  });

  test("scopes the snapshot key", () => {
    expect(voiceKey("ptr")).not.toBe(voiceKey("live"));
  });
});
