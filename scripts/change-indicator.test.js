import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";
import { compile } from "svelte/compiler";

const source = await readFile(
  new URL("../src/lib/ChangeIndicator.svelte", import.meta.url),
  "utf8"
);
const { js } = compile(source, { generate: "ssr" });
const compiled = js.code.replace(
  '"svelte/internal"',
  JSON.stringify(import.meta.resolve("svelte/internal"))
);
const { default: ChangeIndicator } = await import(
  `data:text/javascript;base64,${Buffer.from(compiled).toString("base64")}`
);

for (const [assessment, change, prefix, badge] of [
  ["improved", -0.5, "Down from", "Improved"],
  ["improved", 0.5, "Up from", "Improved"],
  ["worsened", 0.5, "Up from", "Worsened"],
  ["worsened", -0.5, "Down from", "Worsened"],
  ["no change", 0.5, "From", "Stable"],
  ["no change", -0.5, "From", "Stable"],
  ["improved", 0, "From", "Improved"],
  ["improved", null, "From", "Improved"],
  ["worsened", NaN, "From", "Worsened"],
  ["not assessed", 0.5, "From", "Not assessed"],
  [null, -0.5, "From", "Not available"],
]) {
  test(`${assessment}, change ${change}: ${prefix}`, () => {
    const { html } = ChangeIndicator.render({
      seriesId: "example",
      metadataBySeries: { example: { assessment_st: assessment } },
      comparisonChange: change,
      showSinceDate: true,
      comparisonValueText: "3",
      comparisonDateText: "2023",
    });

    assert.ok(html.includes(`${prefix} 3 in 2023`), html);
    assert.ok(html.includes(`>${badge}</span>`), html);
  });
}
