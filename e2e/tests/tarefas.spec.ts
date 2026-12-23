import { expect, test, type Page } from "@playwright/test";
import { CONTAS, entrar } from "./helpers";

const coluna = (page: Page, status: string) => page.locator(`#coluna-${status}`);

/** Espera o WebSocket do LiveView: cliques antes disso são ignorados. */
async function esperarConexao(page: Page) {
  await expect(page.locator(".phx-connected")).toBeVisible();
}

async function criarTarefa(page: Page, titulo: string) {
  await esperarConexao(page);
  await page.getByRole("link", { name: "Nova tarefa" }).click();
  await expect(page.getByLabel("Título")).toBeFocused();
  await page.getByLabel("Título").fill(titulo);
  await page.getByRole("button", { name: "Criar tarefa" }).click();
  await expect(coluna(page, "todo").getByText(titulo)).toBeVisible();
}

test.describe("Quadro de tarefas", () => {
  test("arrastar muda a coluna, continua após recarregar e aparece para os outros", async ({
    page,
    browser,
  }) => {
    const titulo = `Calibrar câmera ${Date.now()}`;
    await entrar(page, CONTAS.chefeSoftware);
    await page.locator("#nav").getByRole("link", { name: "Tarefas" }).click();
    await criarTarefa(page, titulo);

    // Outra pessoa com o quadro aberto, vendo todos os setores.
    const contexto = await browser.newContext();
    const capitao = await contexto.newPage();
    await entrar(capitao, CONTAS.capitao);
    await capitao.goto("/tarefas");
    await esperarConexao(capitao);
    await expect(coluna(capitao, "todo").getByText(titulo)).toBeVisible();

    await coluna(page, "todo")
      .locator(".tarefa", { hasText: titulo })
      .dragTo(coluna(page, "doing"));

    await expect(coluna(page, "doing").getByText(titulo)).toBeVisible();
    await expect(coluna(page, "todo").getByText(titulo)).toHaveCount(0);
    await expect(coluna(capitao, "doing").getByText(titulo)).toBeVisible();
    await contexto.close();

    await page.reload();
    await expect(coluna(page, "doing").getByText(titulo)).toBeVisible();
  });

  test("os botões do cartão movem, e Esc fecha a janela da tarefa", async ({ page }) => {
    const titulo = `Soldar ESC ${Date.now()}`;
    await entrar(page, CONTAS.membro);
    await page.goto("/tarefas");
    await criarTarefa(page, titulo);

    await page.getByRole("button", { name: `Mover “${titulo}” para Em andamento` }).click();
    await expect(coluna(page, "doing").getByText(titulo)).toBeVisible();

    await coluna(page, "doing").getByRole("link", { name: titulo }).click();
    const janela = page.getByRole("dialog");
    await expect(janela).toContainText("Hardware");
    await page.keyboard.press("Escape");
    await expect(janela).toHaveCount(0);
  });
});
