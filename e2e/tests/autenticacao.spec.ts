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

  test("membro comum não acessa a gestão de membros", async ({ page }) => {
    await entrar(page, CONTAS.membro);

    await expect(page.locator("#nav").getByRole("link", { name: "Membros" })).toHaveCount(0);

    await page.goto("/usuarios");
    await expect(page).toHaveURL(/\/ponto$/);
    await expect(page.getByText("Você não tem permissão para esta ação.")).toBeVisible();
  });

  test("esqueci a senha: o link do e-mail cria uma senha nova", async ({ page, request }) => {
    // conta própria: os outros testes usam as de demonstração com a senha de sempre
    const email = `esquecida-${Date.now()}@ufvision.com`;
    await entrar(page, CONTAS.chefeSoftware);
    await page.goto("/usuarios/novo");
    await page.getByLabel("Nome completo").fill("Pessoa Esquecida");
    await page.getByLabel("E-mail").fill(email);
    await page.getByRole("button", { name: "Criar conta" }).click();
    await expect(page.locator(".senha-temporaria")).toBeVisible();
    await sair(page);

    await page.goto("/sessions/new");
    await page.getByRole("link", { name: "Esqueceu a senha?" }).click();
    await page.getByLabel("E-mail").fill(email);
    await page.getByRole("button", { name: "Enviar link" }).click();
    await expect(page.getByText("o link chega em alguns minutos")).toBeVisible();

    // sem chave de envio, o site em desenvolvimento guarda os e-mails nesta página
    const recebido = async () => {
      const { data } = await (await request.get("/dev/mailbox/json")).json();
      return data.find((mensagem: { to: string[] }) => JSON.stringify(mensagem.to).includes(email));
    };
    await expect.poll(recebido).toBeTruthy();
    const [link] = (await recebido()).text_body.match(/http:\/\/\S+/);

    await page.goto(new URL(link).pathname);
    await page.getByLabel("Nova senha (mínimo 8 caracteres)").fill("frase-bem-longa");
    await page.getByLabel("Repita a nova senha").fill("frase-bem-longa");
    await page.getByRole("button", { name: "Salvar nova senha" }).click();
    await expect(page.getByText("Senha alterada. Entre com a nova.")).toBeVisible();
    await entrar(page, email, "frase-bem-longa");

    // logado, basta um clique: o link vai para o e-mail da própria conta
    await page.getByRole("link", { name: "Minha conta" }).click();
    await page.getByRole("link", { name: "Trocar senha" }).click();
    await page.getByRole("button", { name: "Esqueceu a senha?" }).click();
    await expect(page.getByText(`Enviamos para ${email} um link`)).toBeVisible();
  });
});
