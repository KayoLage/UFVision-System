import { expect, type Page } from "@playwright/test";

/** Senha das contas de demonstração criadas por priv/repo/seeds.exs. */
export const SENHA_DEMO = "12345678";

/** Contas de demonstração (priv/repo/seeds.exs). */
export const CONTAS = {
  capitao: "capitao@ufvision.com",
  chefeSoftware: "software@ufvision.com",
  chefeMecanica: "mecanica@ufvision.com",
  membro: "membro@ufvision.com",
} as const;

/** Preenche e envia o formulário de login (não confere o resultado). */
export async function preencherLogin(page: Page, email: string, senha: string) {
  await page.goto("/sessions/new");
  await page.getByLabel("E-mail").fill(email);
  await page.getByLabel("Senha").fill(senha);
  await page.getByRole("button", { name: "Entrar" }).click();
}

/** Faz login e espera chegar à área da equipe (página de ponto). */
export async function entrar(page: Page, email: string, senha = SENHA_DEMO) {
  await preencherLogin(page, email, senha);
  await expect(page).toHaveURL(/\/ponto$/);
}

/** Clica em "Sair" no menu e espera voltar à página inicial. */
export async function sair(page: Page) {
  await page.getByRole("button", { name: "Sair" }).click();
  await expect(page).toHaveURL(/\/$/);
}

/** Texto atual da área de transferência do navegador. */
export async function lerAreaDeTransferencia(page: Page) {
  return page.evaluate(() => navigator.clipboard.readText());
}
