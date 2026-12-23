import { expect, test } from "@playwright/test";
import { CONTAS, entrar } from "./helpers";

test("chefe marca reunião de dois setores, que aparece no quadro só dos convidados", async ({
  page,
}) => {
  const titulo = `Integração ${Date.now()}`;
  const amanha = new Date(Date.now() + 24 * 60 * 60 * 1000).toISOString().slice(0, 10);

  await entrar(page, CONTAS.chefeSoftware);
  await page.locator("#nav").getByRole("link", { name: "Reuniões" }).click();
  await expect(page.locator(".phx-connected")).toBeVisible();
  await page.getByRole("link", { name: "Marcar reunião" }).click();

  const janela = page.getByRole("dialog");
  await janela.getByLabel("Título").fill(titulo);
  await janela.getByLabel("Início").fill(`${amanha}T18:00`);
  await expect(janela.getByLabel("Software")).toBeChecked();
  await janela.getByLabel("Hardware").check();
  await janela.getByRole("button", { name: "Marcar reunião" }).click();

  await expect(page.getByText("Reunião marcada.")).toBeVisible();
  await expect(page.locator("#proximas")).toContainText(titulo);

  for (const [setor, aparece] of [["Hardware", 1], ["Mecânica", 0]] as const) {
    await page.goto(`/tarefas?setor=${setor}`);
    await expect(page.locator(".setores-filtro [aria-current]")).toHaveText(setor);
    await expect(page.locator(".proximas").getByText(titulo)).toHaveCount(aparece);
  }
});
