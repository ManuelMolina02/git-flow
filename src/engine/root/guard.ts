import { ROOT } from "../lib/constants";
import { tryCreateProjectProgram } from "../lib/program";
import { analyzeBrokenImports } from "../tools/00_analyze-broken-imports";

try {
  const projectProgram = tryCreateProjectProgram(ROOT);
  if (!projectProgram) {
    process.stdout.write(`${JSON.stringify({ broken: 0, modules: 0 })}\n`);
    process.exit(0);
  }

  const analysis = analyzeBrokenImports(ROOT, projectProgram.program);
  process.stdout.write(
    `${JSON.stringify({
      broken: analysis.brokenImports.length,
      modules: analysis.ranking.length,
    })}\n`,
  );
} catch {
  process.stdout.write(`${JSON.stringify({ broken: 0, modules: 0 })}\n`);
}
