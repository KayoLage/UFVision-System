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
  await janela.getByLabel("Data").fill(amanha);
  // 24 h, sem AM/PM: digita só os números, e o ":" entra sozinho
  await janela.getByLabel("Início").pressSequentially("19");
  await janela.getByLabel("Início").blur();
  await expect(janela.locator("#reuniao-periodo")).toContainText("19:00–20:00");
  await expect(janela.getByLabel("Início")).toHaveValue("19:00");
  await janela.getByLabel("Início").fill("");
  await janela.getByLabel("Início").pressSequentially("1830");
  await expect(janela.getByLabel("Início")).toHaveValue("18:30");
  await expect(janela.locator("#reuniao-periodo")).toContainText("18:30–19:30");
  await expect(janela.getByLabel("Software")).toBeChecked();
  await janela.getByLabel("Hardware").check();
  await janela.getByLabel("Online").check();
  await janela.getByLabel("Local (opcional)").fill("Sala 3");
  await janela.getByLabel("Link da chamada").fill("meet.google.com/abc");
  await janela.getByLabel("Observações").fill("A Ana participa de casa.");
  await janela.getByRole("button", { name: "Marcar reunião" }).click();

  await expect(page.getByText("Reunião marcada.")).toBeVisible();
  await expect(page.locator("#proximas .reuniao", { hasText: titulo })).toContainText("Sala 3 · Online");

  for (const [setor, aparece] of [["Hardware", 1], ["Mecânica", 0]] as const) {
    await page.goto(`/tarefas?setor=${setor}`);
    await expect(page.locator(".setores-filtro [aria-current]")).toHaveText(setor);
    await expect(page.locator(".proximas").getByText(titulo)).toHaveCount(aparece);
  }
});
