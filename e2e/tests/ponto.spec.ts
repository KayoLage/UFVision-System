import { expect, test } from "@playwright/test";
import { CONTAS, entrar } from "./helpers";

const SEDE = { latitude: -20.76525, longitude: -42.8683, accuracy: 10 };
const CENTRO = { latitude: -20.7546, longitude: -42.8825, accuracy: 10 };

test.describe("Ponto com localização", () => {
  test("registra a entrada só na sede, e a saída longe fica marcada", async ({ page, context }) => {
    await context.grantPermissions(["geolocation"]);
    await context.setGeolocation(CENTRO);
    await entrar(page, CONTAS.chefeSoftware);
    await expect(page.locator(".phx-connected")).toBeVisible();
    await expect(page.getByText("Você está fora da sede")).toBeVisible();

    // os registros vêm recolhidos
    await expect(page.locator(".tabela")).toHaveCount(0);
    await page.getByRole("button", { name: "Meus registros" }).click();
    await expect(page.locator(".tabela")).toBeVisible();

    // longe da sede: recusada
    await page.getByRole("button", { name: "Registrar entrada" }).click();
    await expect(page.getByText(/Você não está dentro do raio da sede \(distância: \d,\d km\)/)).toBeVisible();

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

  test("com a localização bloqueada, explica o que fazer", async ({ page }) => {
    await entrar(page, CONTAS.membro);
    await expect(page.locator(".phx-connected")).toBeVisible();

    await page.getByRole("button", { name: "Registrar entrada" }).click();
    await expect(page.getByText("A localização está bloqueada.")).toBeVisible();
    await expect(page.getByRole("button", { name: "Registrar entrada" })).toBeEnabled();
  });
});
