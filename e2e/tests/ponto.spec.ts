import { expect, test, type Browser, type Page } from "@playwright/test";
import { CONTAS, entrar } from "./helpers";

const SEDE = { latitude: -20.76525, longitude: -42.8683, accuracy: 10 };
const CENTRO = { latitude: -20.7546, longitude: -42.8825, accuracy: 10 };

/** O capitão abre a tela da sede, que é lida por um navegador sem login. */
async function abrirTelaDaSede(browser: Browser, baseURL: string) {
  const capitao = await browser.newPage({ baseURL });
  await entrar(capitao, CONTAS.capitao);
  const link = await capitao.getByRole("link", { name: "Abrir QR Code da sede" }).getAttribute("href");
  await capitao.context().close();

  const tela = await browser.newPage({ baseURL });
  await tela.goto(link!);
  await expect(tela.locator(".phx-connected")).toBeVisible();
  return tela;
}

/** Caminho para onde o QR Code leva (o domínio dele é o configurado no servidor). */
async function lerQr(tela: Page) {
  const url = await tela.locator("#qr").getAttribute("data-url");
  return new URL(url!).pathname;
}

test.describe("Ponto com QR Code e localização", () => {
  test("lê o QR, registra a entrada na sede e a saída longe fica marcada", async ({
    page,
    context,
    browser,
    baseURL,
  }) => {
    await context.grantPermissions(["geolocation"]);
    await context.setGeolocation(CENTRO);
    await entrar(page, CONTAS.chefeSoftware);
    await expect(page.getByText("Você está fora da sede")).toBeVisible();
    await expect(page.getByRole("button", { name: "Registrar entrada" })).toHaveCount(0);

    const tela = await abrirTelaDaSede(browser, baseURL!);
    await page.goto(await lerQr(tela));
    await tela.context().close();
    await expect(page.locator(".phx-connected")).toBeVisible();

    // longe da sede: recusada
    await page.getByRole("button", { name: "Registrar entrada" }).click();
    await expect(page.getByText(/Você está a \d,\d km da sede/)).toBeVisible();

    await context.setGeolocation(SEDE);
    await page.getByRole("button", { name: "Registrar entrada" }).click();
    await expect(page.getByText("Entrada registrada.")).toBeVisible();
    await expect(page.getByText("Você está na sede")).toBeVisible();
    await expect(page.locator(".tabela .registro-aberto")).toContainText("em andamento");

    await context.setGeolocation(CENTRO);
    await page.getByRole("button", { name: "Registrar saída" }).click();
    await expect(page.getByText("Você está fora da sede")).toBeVisible();
    await expect(page.locator(".tabela .registro-aberto")).toHaveCount(0);
    await expect(page.locator(".tabela")).toContainText("saída não verificada");
  });

  test("com a localização bloqueada, explica o que fazer", async ({ page, browser, baseURL }) => {
    const tela = await abrirTelaDaSede(browser, baseURL!);
    await entrar(page, CONTAS.membro);
    await page.goto(await lerQr(tela));
    await tela.context().close();
    await expect(page.locator(".phx-connected")).toBeVisible();

    await page.getByRole("button", { name: "Registrar entrada" }).click();
    await expect(page.getByText("A localização está bloqueada.")).toBeVisible();
    await expect(page.getByRole("button", { name: "Registrar entrada" })).toBeEnabled();
  });
});
