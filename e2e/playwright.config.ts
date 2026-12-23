import { defineConfig, devices } from "@playwright/test";

// Testes end-to-end do UFVision: abrem um navegador de verdade (Chromium) contra
// o servidor Phoenix rodando, cobrindo o que os testes ExUnit não alcançam
// (JavaScript, CSS, cookies de sessão, área de transferência...).
//
// O Playwright sobe o servidor sozinho (webServer abaixo) em MIX_ENV=dev, com um
// banco PRÓPRIO ("ufvision_e2e"), recriado do zero a cada execução com as contas
// de demonstração de priv/repo/seeds.exs (senha 12345678). O banco de
// desenvolvimento (ufvision_dev) não é tocado.

const PORT = process.env.E2E_PORT ?? "4100";
// 127.0.0.1 (e não "localhost"): o Phoenix em dev escuta só em IPv4, e o Node
// pode resolver "localhost" para ::1 (IPv6).
const BASE_URL = `http://127.0.0.1:${PORT}`;

export default defineConfig({
  testDir: "./tests",

  // Um teste por vez: todos compartilham o mesmo banco e o limite de tentativas
  // de login (em memória no servidor).
  fullyParallel: false,
  workers: 1,

  forbidOnly: !!process.env.CI,
  retries: process.env.CI ? 1 : 0,
  reporter: process.env.CI
    ? [["github"], ["html", { open: "never" }]]
    : [["list"], ["html", { open: "never" }]],

  use: {
    baseURL: BASE_URL,
    locale: "pt-BR",
    timezoneId: "America/Sao_Paulo",
    // Deixa o resultado previsível: tema claro e carrossel sem troca automática.
    colorScheme: "light",
    reducedMotion: "reduce",
    trace: "retain-on-failure",
    screenshot: "only-on-failure",
  },

  projects: [
    {
      name: "chromium",
      use: {
        ...devices["Desktop Chrome"],
        // Botões "Copiar" usam navigator.clipboard.
        permissions: ["clipboard-read", "clipboard-write"],
      },
    },
  ],

  webServer: {
    // ecto.reset = apaga o banco, cria, migra e roda os seeds.
    command: "mix ecto.reset && mix phx.server",
    cwd: "../ufvision",
    url: BASE_URL,
    // Sempre um servidor novo, para começar com o banco limpo.
    reuseExistingServer: false,
    // A primeira execução compila o projeto e baixa o esbuild.
    timeout: 300_000,
    env: {
      MIX_ENV: "dev",
      PORT,
      // Com E2E_PORT e E2E_DATABASE diferentes, dá para rodar arquivos em paralelo.
      DEV_DATABASE: process.env.E2E_DATABASE ?? "ufvision_e2e",
    },
    stdout: "ignore",
    stderr: "pipe",
  },
});
