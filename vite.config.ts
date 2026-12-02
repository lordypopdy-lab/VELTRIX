import { defineConfig, loadEnv } from "vite";
import react from "@vitejs/plugin-react";
import tailwindcss from "@tailwindcss/vite";
import { tanstackStart } from "@tanstack/react-start/plugin/vite";
import { nitro } from "nitro/vite";
import tsconfigPaths from "vite-tsconfig-paths";

const serverEnvironmentNames = [
  "SUPABASE_URL",
  "SUPABASE_ANON_KEY",
  "SUPABASE_PUBLISHABLE_KEY",
  "SUPABASE_SERVICE_ROLE_KEY",
];

// Vercel deploys via the Build Output API: the `vercel` preset emits
// .vercel/output/{functions,static}, which Vercel picks up automatically
// when no framework output directory is expected (see vercel.json).
// Anywhere else (local/self-hosted), keep the standard node-server build.
const nitroPreset =
  process.env["NITRO_PRESET"] || (process.env["VERCEL"] ? "vercel" : "node-server");

export default defineConfig(({ mode }) => {
  const fileEnvironment = loadEnv(mode, process.cwd(), "");

  for (const name of serverEnvironmentNames) {
    const value = process.env[name] || fileEnvironment[name];
    if (value) process.env[name] = value;
  }

  return {
    plugins: [
      tanstackStart({ server: { entry: "server" } }),
      react(),
      tailwindcss(),
      tsconfigPaths(),
      nitro({ preset: nitroPreset }),
    ],
  };
});
