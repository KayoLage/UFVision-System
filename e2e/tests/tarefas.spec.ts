import { expect, test, type Page } from "@playwright/test";
import { CONTAS, entrar } from "./helpers";

const coluna = (page: Page, setor: string, status: string) =>
  page.locator(`#coluna-${setor}-${status}`);

/** Espera o WebSocket do LiveView: cliques antes disso são ignorados. */
async function esperarConexao(page: Page) {
  await expect(page.locator(".phx-connected")).toBeVisible();
}

async function criarTarefa(page: Page, setor: string, titulo: string) {
  await esperarConexao(page);
  await page.getByRole("link", { name: "Nova tarefa", exact: true }).click();
  await expect(page.getByLabel("Título")).toBeFocused();
  await page.getByLabel("Título").fill(titulo);
  await page.getByRole("button", { name: "Criar tarefa" }).click();
  await expect(coluna(page, setor, "todo").getByText(titulo)).toBeVisible();
}

test.describe("Quadro de tarefas", () => {
  test("arrastar muda a coluna, continua após recarregar e aparece para os outros", async ({
    page,
    browser,
  }) => {
    const titulo = `Calibrar câmera ${Date.now()}`;
    await entrar(page, CONTAS.chefeSoftware);
    await page.locator("#nav").getByRole("link", { name: "Tarefas" }).click();
    await criarTarefa(page, "Software", titulo);

    // Outra pessoa com o quadro aberto, que abre o card do setor.
    const contexto = await browser.newContext();
    const capitao = await contexto.newPage();
    await entrar(capitao, CONTAS.capitao);
    await capitao.goto("/tarefas");
    await esperarConexao(capitao);
    await capitao.locator("#setor-Software").getByRole("button", { expanded: false }).click();
    await expect(coluna(capitao, "Software", "todo").getByText(titulo)).toBeVisible();

    await coluna(page, "Software", "todo")
      .locator(".tarefa", { hasText: titulo })
      .dragTo(coluna(page, "Software", "doing"));

    await expect(coluna(page, "Software", "doing").getByText(titulo)).toBeVisible();
    await expect(coluna(page, "Software", "todo").getByText(titulo)).toHaveCount(0);
    await expect(coluna(capitao, "Software", "doing").getByText(titulo)).toBeVisible();
    await contexto.close();

    await page.reload();
    await expect(coluna(page, "Software", "doing").getByText(titulo)).toBeVisible();
  });

  test("os botões do cartão movem, e Esc fecha a janela da tarefa", async ({ page }) => {
    const titulo = `Soldar ESC ${Date.now()}`;
    await entrar(page, CONTAS.membro);
    await page.goto("/tarefas");
    await criarTarefa(page, "Hardware", titulo);

    await page.getByRole("button", { name: `Mover “${titulo}” para Em andamento` }).click();
    await expect(coluna(page, "Hardware", "doing").getByText(titulo)).toBeVisible();

    await coluna(page, "Hardware", "doing").getByRole("link", { name: titulo }).click();
    const janela = page.getByRole("dialog");
    await expect(janela).toContainText("Hardware");
    await page.keyboard.press("Escape");
    await expect(janela).toHaveCount(0);
  });

  test("a tarefa concluída aparece no gráfico de quem é o responsável", async ({ page }) => {
    await entrar(page, CONTAS.membro);
    await page.goto("/tarefas/nova");
    await esperarConexao(page);
    await page.getByLabel("Título").fill(`Entrega ${Date.now()}`);
    await page.getByLabel("Responsável").selectOption({ label: "Matheus Souza" });
    await page.getByRole("button", { name: "Criar tarefa" }).click();
    const cartao = page.locator(".tarefa", { hasText: "Entrega" });
    await cartao.getByText("→").click();
    await expect(page.locator("#coluna-Hardware-doing").getByText("Entrega")).toBeVisible();
    await cartao.getByText("→").click();
    await expect(page.locator("#coluna-Hardware-done").getByText("Entrega")).toBeVisible();

    await page.locator("#nav").getByRole("link", { name: "Desempenho" }).click();
    await esperarConexao(page);
    const semana = page.locator("#grafico-tarefas .grafico__coluna").last();
    await semana.hover();
    await expect(semana.locator(".grafico__dica")).toHaveCSS("opacity", "1");
    await expect(semana.locator(".grafico__dica")).toContainText("1 tarefa");
  });
});
