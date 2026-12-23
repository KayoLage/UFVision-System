import { expect, test } from "@playwright/test";
import { CONTAS, entrar, preencherLogin, sair } from "./helpers";

test.describe("Login e acesso à área da equipe", () => {
  test("área da equipe exige login", async ({ page }) => {
    await page.goto("/ponto");

    await expect(page).toHaveURL(/\/sessions\/new$/);
    await expect(page.getByText("Faça login para acessar a área da equipe.")).toBeVisible();
  });

  test("senha errada mostra erro e não entra", async ({ page }) => {
    await preencherLogin(page, CONTAS.chefeMecanica, "senha-errada");

    await expect(page.getByRole("alert")).toHaveText("E-mail ou senha incorretos.");
    // O e-mail digitado continua no campo; a senha, não.
    await expect(page.getByLabel("E-mail")).toHaveValue(CONTAS.chefeMecanica);
    await expect(page.getByLabel("Senha")).toHaveValue("");

    await page.goto("/ponto");
    await expect(page).toHaveURL(/\/sessions\/new$/);
  });

  test("capitão entra, vê o menu de gestão e sai", async ({ page }) => {
    await entrar(page, CONTAS.capitao);

    const menu = page.locator("#nav");
    await expect(menu.getByRole("link", { name: "Membros" })).toBeHidden();
    await menu.getByText("Equipe", { exact: true }).click();
    await expect(menu.getByRole("link", { name: "Membros" })).toBeVisible();
    await page.keyboard.press("Escape");
    await expect(menu.getByRole("link", { name: "Membros" })).toBeHidden();
    // Na área da equipe não há links para as páginas públicas.
    await expect(menu.getByRole("link", { name: "Sobre" })).toHaveCount(0);

    await sair(page);

    // Depois de sair, a sessão acabou de verdade.
    await page.goto("/ponto");
    await expect(page).toHaveURL(/\/sessions\/new$/);
  });

  test("depois de sair, o botão Voltar não mostra os dados da equipe", async ({ page }) => {
    await entrar(page, CONTAS.capitao);
    await page.goto("/usuarios");
    await expect(page.getByRole("heading", { level: 1, name: "Membros" })).toBeVisible();
    await sair(page);

    await page.goBack();
    await expect(page).toHaveURL(/\/sessions\/new$/);
    await expect(page.getByRole("heading", { level: 1, name: "Membros" })).toHaveCount(0);
  });

  test("membro comum não acessa a gestão de membros", async ({ page }) => {
    await entrar(page, CONTAS.membro);

    await expect(page.locator("#nav").getByRole("link", { name: "Membros" })).toHaveCount(0);

    await page.goto("/usuarios");
    await expect(page).toHaveURL(/\/ponto$/);
    await expect(page.getByText("Você não tem permissão para esta ação.")).toBeVisible();
  });
});
