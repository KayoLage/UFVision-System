import { expect, test } from "@playwright/test";
import { CONTAS, entrar, preencherLogin, sair } from "./helpers";

test.describe("Área da equipe", () => {
  test("membro registra entrada e saída no ponto", async ({ page }) => {
    await entrar(page, CONTAS.chefeSoftware);
    await expect(page.getByText("Você está fora da sede")).toBeVisible();

    await page.getByRole("button", { name: "Registrar entrada" }).click();
    await expect(page.getByText("Entrada registrada.")).toBeVisible();
    await expect(page.getByText("Você está na sede")).toBeVisible();
    await expect(page.locator(".tabela .registro-aberto")).toContainText("em andamento");

    await page.getByRole("button", { name: "Registrar saída" }).click();
    await expect(page.getByText("Saída registrada.")).toBeVisible();
    await expect(page.getByText("Você está fora da sede")).toBeVisible();
    await expect(page.locator(".tabela .registro-aberto")).toHaveCount(0);
  });

  test("capitão cria um membro, que troca a senha provisória no 1º acesso", async ({ page }) => {
    // E-mail único: o teste pode rodar de novo sem recriar o banco (ex.: retry no CI).
    const email = `novo.membro.${Date.now()}@ufvision.com`;
    const novaSenha = "senha-definitiva-123";

    // 1) Capitão cria a conta e recebe a senha provisória (mostrada uma única vez).
    await entrar(page, CONTAS.capitao);
    await page.locator("#nav").getByRole("link", { name: "Membros" }).click();
    await page.getByRole("link", { name: "Novo membro" }).click();

    const form = page.locator("#form-usuario");
    await form.getByLabel("Nome").fill("Membro Novo E2E");
    await form.getByLabel("E-mail").fill(email);
    await form.getByLabel("Cargo").selectOption({ label: "Membro" });
    await form.getByLabel("Setor").selectOption("Hardware");
    await form.getByRole("button", { name: "Criar conta" }).click();

    await expect(page.getByRole("heading", { level: 1 })).toHaveText("Conta criada");
    const senhaProvisoria = (await page.locator(".senha-temporaria").textContent())?.trim() ?? "";
    expect(senhaProvisoria.length).toBeGreaterThanOrEqual(8);

    await sair(page);

    // 2) O novo membro entra e é obrigado a trocar a senha antes de qualquer coisa.
    await preencherLogin(page, email, senhaProvisoria);
    await expect(page).toHaveURL(/\/conta\/senha$/);
    await expect(page.getByText("Defina uma nova senha para continuar.")).toBeVisible();

    await page.goto("/ponto");
    await expect(page).toHaveURL(/\/conta\/senha$/);

    const senhaForm = page.locator("#form-senha");
    await senhaForm.getByLabel("Senha atual").fill(senhaProvisoria);
    await senhaForm.getByLabel("Nova senha (mínimo 8 caracteres)").fill(novaSenha);
    await senhaForm.getByLabel("Repita a nova senha").fill(novaSenha);
    await senhaForm.getByRole("button", { name: "Salvar nova senha" }).click();

    await expect(page).toHaveURL(/\/ponto$/);
    await expect(page.getByText("Senha alterada.")).toBeVisible();

    // 3) A senha provisória deixou de valer; a nova funciona.
    await sair(page);
    await preencherLogin(page, email, senhaProvisoria);
    await expect(page.getByRole("alert")).toHaveText("E-mail ou senha incorretos.");

    await entrar(page, email, novaSenha);
  });
});
