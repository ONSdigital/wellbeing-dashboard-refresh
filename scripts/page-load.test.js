import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";

const source = await readFile(
  new URL("../src/routes/+page.js", import.meta.url),
  "utf8"
);
const compiled = source
  .replace('import { base } from "$app/paths";', 'const base = "";')
  .replace('"d3-dsv"', JSON.stringify(import.meta.resolve("d3-dsv")));
const { load } = await import(
  `data:text/javascript;base64,${Buffer.from(compiled).toString("base64")}`
);

async function loadDates(labels) {
  return load({
    fetch: async (url) => {
      switch (url) {
        case "/data/data.csv":
          return {
            text: async () =>
              "date,num_uk,ci_lower,ci_upper,series_id\n" +
              labels.map((label) => `${label},7.2,6.8,7.6,example`).join("\n"),
          };
        case "/data/metadata.csv":
          return { text: async () => "series_id\nexample" };
        case "/data/header-details.json":
          return { json: async () => ({}) };
        case "/data/category-details.json":
          return { ok: true, json: async () => [] };
        default:
          throw new Error(`Unexpected URL: ${url}`);
      }
    },
  });
}

for (const [label, range] of [
  ["March 2022", "1 March 2022 to 31 March 2022"],
  ["February 2024", "1 February 2024 to 29 February 2024"],
  ["Feb 2023", "1 Feb 2023 to 28 Feb 2023"],
  ["  SEPT 2025  ", "1 September 2025 to 30 September 2025"],
  ["December 2025", "1 December 2025 to 31 December 2025"],
]) {
  test(`monthly date ${label} keeps its label and uses the month midpoint`, async () => {
    const result = await loadDates([label, range]);
    const entries = result.latestBySeries.example.full_series;
    const monthly = entries.find((entry) => entry.raw_date_label === label.trim());
    const explicit = entries.find((entry) => entry.raw_date_label === range);

    assert.ok(Number.isFinite(monthly.date.getTime()));
    assert.equal(monthly.date.getTime(), explicit.date.getTime());
    assert.equal(monthly.date.getTime(), monthly.gapDate.getTime());
    assert.equal(result.array[0].date, label);
  });
}

test("unknown month names do not become valid dates", async () => {
  const result = await loadDates(["Notamonth 2022"]);
  assert.ok(Number.isNaN(result.latestBySeries.example.date.getTime()));
});
