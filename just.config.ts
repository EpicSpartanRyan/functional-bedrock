import { argv, parallel, series, task, tscTask } from "just-scripts";
import {
  BundleTaskParameters,
  CopyTaskParameters,
  bundleTask,
  cleanTask,
  cleanCollateralTask,
  copyTask,
  coreLint,
  mcaddonTask,
  setupEnvironment,
  ZipTaskParameters,
  STANDARD_CLEAN_PATHS,
  DEFAULT_CLEAN_DIRECTORIES,
  getOrThrowFromProcess,
  watchTask,
} from "@minecraft/core-build-tasks";
import path from "path";

// Project name and deployment target come from .env (PROJECT_NAME must
// match the folder names under behavior_packs/ and resource_packs/).
setupEnvironment(path.resolve(__dirname, ".env"));

// The workspace is a Windows bind mount inside the devcontainer, and
// inotify events do not cross that mount reliably: chokidar (under
// watchTask) would sit silent while files change. Poll instead.
// chokidar honors these env vars; set CHOKIDAR_USEPOLLING=false on a
// native filesystem to go back to events.
process.env.CHOKIDAR_USEPOLLING ??= "true";
process.env.CHOKIDAR_INTERVAL ??= "500";
const projectName = getOrThrowFromProcess("PROJECT_NAME");

// `npm run build:production` (and `mcaddon:production`) strips statements
// labelled with `dev:` from the bundle.
const isProduction = argv()["production"];

const bundleTaskOptions: BundleTaskParameters = {
  entryPoint: path.join(__dirname, "./scripts/main.ts"),
  // The game provides these modules at runtime; everything else is
  // bundled into a single main.js.
  external: ["@minecraft/server", "@minecraft/server-ui"],
  outfile: path.resolve(__dirname, "./dist/scripts/main.js"),
  minifyWhitespace: false,
  sourcemap: true,
  outputSourcemapPath: path.resolve(__dirname, "./dist/debug"),
  dropLabels: isProduction ? ["dev"] : undefined,
};

const copyTaskOptions: CopyTaskParameters = {
  copyToBehaviorPacks: [`./behavior_packs/${projectName}`],
  copyToScripts: ["./dist/scripts"],
  copyToResourcePacks: [`./resource_packs/${projectName}`],
};

const mcaddonTaskOptions: ZipTaskParameters = {
  ...copyTaskOptions,
  outputFile: `./dist/packages/${projectName}.mcaddon`,
};

// Lint (eslint flat config + minecraft-linting rules)
task("lint", coreLint(["scripts/**/*.ts", "src/**/*.ts", "tests/**/*.ts"], argv().fix));

// Build: typecheck + emit with tsc, then bundle with esbuild.
task("typescript", tscTask());
task("bundle", bundleTask(bundleTaskOptions));
task("build", series("typescript", "bundle"));

// Clean
task("clean-local", cleanTask(DEFAULT_CLEAN_DIRECTORIES));
task("clean-collateral", cleanCollateralTask(STANDARD_CLEAN_PATHS));
task("clean", parallel("clean-local", "clean-collateral"));

// Package: copy the built packs to the local Minecraft install.
task("copyArtifacts", copyTask(copyTaskOptions));
task("package", series("clean-collateral", "copyArtifacts"));

// Local deploy: watch sources and packs, rebuild + repackage on change.
// In the devcontainer it copies into the bind-mounted com.mojang folder:
// MINECRAFT_PRODUCT="Custom" + CUSTOM_DEPLOYMENT_PATH="/mnt/com.mojang"
// in .env (core-build-tasks only honors the custom path under Custom).
task(
  "local-deploy",
  watchTask(
    ["scripts/**/*.ts", "src/**/*.ts", "behavior_packs/**/*.{json,lang,png}", "resource_packs/**/*.{json,lang,png}"],
    series("clean-local", "build", "package")
  )
);

// Mcaddon: build and zip behavior + resource pack into one .mcaddon file.
task("createMcaddonFile", mcaddonTask(mcaddonTaskOptions));
task("mcaddon", series("clean-local", "build", "createMcaddonFile"));
