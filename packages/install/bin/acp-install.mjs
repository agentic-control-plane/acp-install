#!/usr/bin/env node
// Runs the Agentic Control Plane installer bundled in this package.
// This file always runs the command: there is no "am I the entry point" test
// that could come out false and leave an exit 0 with nothing installed.
import { runCli } from "../lib/main.mjs";

runCli();
