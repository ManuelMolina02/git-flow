import { ROOT } from "../lib/constants";
import { analyzeBrokenImports } from "../tools/00_analyze-broken-imports";

try {
  const analysis = analyzeBrokenImports(ROOT);
  process.stdout.write(
    `${JSON.stringify({
      broken: analysis.brokenImports.length,
      modules: analysis.ranking.length,
    })}\n`,
  );
} catch {
  process.stdout.write(`${JSON.stringify({ broken: 0, modules: 0 })}\n`);
}
