import { expect, test } from "@playwright/test";
import { CONTAS, entrar } from "./helpers";

test("chefe marca reunião de dois setores, que aparece só para os convidados", async ({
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
  // dd/mm/aaaa, mesmo com o navegador em inglês; as barras entram sozinhas
  const [ano, mes, dia] = amanha.split("-");
  const data = janela.getByLabel("Data", { exact: true });
  await data.pressSequentially(dia + mes + ano.slice(2));
  await data.blur();
  await expect(data).toHaveValue(`${dia}/${mes}/${ano}`);
  // o calendário do navegador preenche o mesmo campo
  await janela.locator('input[type="date"]').evaluate((el: HTMLInputElement) => {
    el.value = "2027-03-31";
    el.dispatchEvent(new Event("change", { bubbles: true }));
  });
  await expect(data).toHaveValue("31/03/2027");
  await data.fill(amanha);
  await expect(data).toHaveValue(`${dia}/${mes}/${ano}`);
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
  await janela.getByLabel("Local", { exact: true }).fill("Sala 3");
  await janela.getByLabel("Link da chamada").fill("meet.google.com/abc");
  await janela.getByLabel("Observações").fill("A Ana participa de casa.");
  await janela.getByRole("button", { name: "Marcar reunião" }).click();

  await expect(page.getByText("Reunião marcada.")).toBeVisible();
  await expect(page.locator("#proximas .reuniao", { hasText: titulo })).toContainText("Sala 3 · Online");

  for (const [setor, aparece] of [["Hardware", 1], ["Mecânica", 0]] as const) {
    await page.goto(`/reunioes?setor=${setor}`);
    await expect(page.locator(".setores-filtro [aria-current]")).toHaveText(setor);
    await expect(page.locator(".reunioes").getByText(titulo)).toHaveCount(aparece);
  }
});

test("reunião que se repete aparece em cada semana do calendário", async ({ page }) => {
  const titulo = `Semanal ${Date.now()}`;
  await entrar(page, CONTAS.capitao);
  await page.goto("/reunioes/nova");
  await expect(page.locator(".phx-connected").first()).toBeVisible();

  const janela = page.getByRole("dialog");
  await janela.getByLabel("Título").fill(titulo);
  // 02/06/2027 é uma quarta-feira
  await janela.getByLabel("Data", { exact: true }).fill("02/06/2027");
  await janela.getByLabel("Início").fill("18:00");
  await expect(janela.getByLabel("Repetir até")).toHaveCount(0);
  await janela.getByLabel("Repetição").selectOption("A cada 2 semanas");
  await janela.getByLabel("Repetir até").pressSequentially("300627");
  await janela.getByLabel("Repetir até").blur();
  await expect(janela.locator("#reuniao-repeticao")).toHaveText(
    "3 reuniões: quarta-feira, a cada 2 semanas. A última é em 30/06/2027.",
  );
  await janela.getByRole("button", { name: "Marcar reunião" }).click();
  await expect(page.locator("#proximas .reuniao", { hasText: titulo })).toHaveCount(1);

  await page.goto("/calendario?ver=mes&dia=2027-06-01&setor=todos");
  for (const [dia, vezes] of [["02", 1], ["09", 0], ["16", 1], ["23", 0], ["30", 1]] as const) {
    await expect(page.locator(`#dia-2027-06-${dia}`).getByText(titulo)).toHaveCount(vezes);
  }
});

test("no celular, tocar em qualquer ponto do dia abre a lista dele", async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await entrar(page, CONTAS.capitao);
  await page.goto("/calendario?ver=mes&dia=2027-03-17");
  await expect(page.locator(".phx-connected").first()).toBeVisible();
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(390);

  const dia = page.locator("#dia-2027-03-10");
  const { width, height } = (await dia.boundingBox())!;
  await dia.click({ position: { x: width - 6, y: height - 6 } });
  await expect(page.getByRole("heading", { name: "Quarta-feira, 10 de março de 2027" })).toBeVisible();
});
