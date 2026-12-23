import { expect, test } from "@playwright/test";
import { CONTAS, entrar, preencherLogin, sair } from "./helpers";

test.describe("Área da equipe", () => {
  test("a escolha da pessoa no desempenho fecha com Esc e com clique fora", async ({ page }) => {
    await entrar(page, CONTAS.capitao);
    await page.goto("/desempenho");
    const botao = page.locator("#btn-pessoa");
    const lista = page.locator("#pessoas");

    // só abre depois que o LiveView conecta
    await expect(page.locator(".phx-connected").first()).toBeVisible();
    await botao.click();
    await expect(lista).toBeVisible();

    // Esc no meio da lista devolve o foco ao botão
    await lista.locator("a").first().focus();
    await page.keyboard.press("Escape");
    await expect(lista).toHaveCount(0);
    await expect(botao).toBeFocused();

    await botao.click();
    await expect(lista).toBeVisible();
    await page.getByRole("heading", { name: "Desempenho", exact: true }).click();
    await expect(lista).toHaveCount(0);
  });

  test("nome comprido termina em … e não quebra a barra de cima", async ({ page }) => {
    await entrar(page, CONTAS.capitao);
    // página sem LiveView: ele redesenharia a barra e apagaria o nome posto abaixo
    await page.goto("/horas");
    const usuario = page.locator(".nav__usuario");
    await expect(usuario).toHaveAttribute("title", "Kayo Lage · Capitão Geral");

    const nome = usuario.locator("strong");
    await nome.evaluate((el) => {
      el.textContent =
        "Maximiliano Bartolomeu de Albuquerque Cavalcanti Figueiredo dos Santos Vasconcelos";
      // com foto sobra ainda menos espaço
      const foto = new Image();
      foto.className = "nav__foto";
      el.before(foto);
    });

    // 160%: quem aumenta só o tamanho do texto no navegador
    for (const [largura, letra] of [[1500, "100%"], [1900, "160%"]] as const) {
      await page.setViewportSize({ width: largura, height: 700 });
      await page.evaluate((tamanho) => {
        document.documentElement.style.fontSize = tamanho;
        document.body.style.fontSize = "1rem"; // o corpo tem tamanho próprio
      }, letra);

      const meio = async (texto: string) => {
        const caixa = (await page.locator("#nav").getByText(texto, { exact: true }).boundingBox())!;
        return Math.round(caixa.y + caixa.height / 2);
      };
      expect(await meio("Sair"), `${largura} ${letra}`).toBe(await meio("Bater ponto"));
      expect(await nome.evaluate((el) => el.scrollWidth > el.clientWidth), "cortado").toBe(true);
      expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(largura);
    }
  });

  test("com a letra ampliada, horas, cargo e \"na sede\" não quebram linha", async ({ page }) => {
    await entrar(page, CONTAS.capitao);
    await page.setViewportSize({ width: 1920, height: 900 });
    await page.goto("/horas");

    const linhasPorCelula = await page.evaluate(() => {
      // 160%, como quem aumenta só o texto no navegador (o corpo tem tamanho próprio)
      document.documentElement.style.fontSize = "160%";
      document.body.style.fontSize = "1rem";
      const [nome, setor, cargo, , horas] = document.querySelector(".tabela tbody tr")!.children;
      const escrito = nome.querySelector(".pessoa__nome")!; // sem a foto ao lado
      escrito.innerHTML = 'Henrique Alves <span class="tag">na sede</span>';
      setor.textContent = "Capitania";
      cargo.textContent = "Capitão Mecânica";
      horas.textContent = "105h 32min";
      // linhas de texto que a célula ocupa
      const linhas = (celula: Element) => {
        const texto = document.createRange();
        texto.selectNodeContents(celula);
        const meios = [...texto.getClientRects()].map((r) => (r.top + r.bottom) / 2);
        return Math.max(...meios) - Math.min(...meios) < 12 ? 1 : 2;
      };
      return [escrito, cargo, horas].map(linhas);
    });
    expect(linhasPorCelula).toEqual([1, 1, 1]);
    expect(await page.locator(".tabela-wrap").evaluate((el) => el.scrollWidth <= el.clientWidth)).toBe(true);
  });

  test("o asterisco vermelho marca só os campos obrigatórios", async ({ page }) => {
    const marcados = () =>
      page.locator("main form :is(label, legend)").evaluateAll((els) =>
        els
          .filter((el) => el.checkVisibility() && getComputedStyle(el, "::after").content.includes("*"))
          .map((el) => el.textContent!.trim()),
      );

    await page.goto("/sessions/new");
    expect(await marcados()).toEqual([]);
    await entrar(page, CONTAS.capitao);

    const formularios = {
      "/conta": ["Nome completo"],
      "/conta/senha": ["Nova senha (mínimo 8 caracteres)", "Repita a nova senha"],
      "/usuarios/novo": ["Nome completo", "E-mail", "Setor"],
      "/tarefas/nova": ["Título", "Setor"],
      "/reunioes/nova": [
        "Título",
        "Data",
        "Horário Início (Brasília)",
        "Duração",
        "Setores convidados",
        "Formato (pode marcar os dois)",
      ],
      "/processo-seletivo/editais/novo": [
        "Título",
        "Abertura das inscrições",
        "Último dia de inscrição",
        "Link do edital",
      ],
    };
    for (const [caminho, campos] of Object.entries(formularios)) {
      await page.goto(caminho);
      expect(await marcados(), caminho).toEqual(campos);
      await expect(page.getByText("(opcional)")).toHaveCount(0);
    }

    await page.goto("/usuarios/novo");
    await page.getByLabel("Setor").selectOption("Capitania");
    expect(await marcados()).toContain("Cargo na Capitania");
  });

  test("a foto é recortada e reduzida antes de enviar, e pode ser removida", async ({ page }) => {
    await entrar(page, CONTAS.chefeMecanica);
    await page.getByRole("link", { name: "Minha conta" }).click();

    // o que não é imagem é recusado ali mesmo, sem enviar
    const campo = page.getByLabel("Foto", { exact: true });
    await campo.setInputFiles({ name: "foto.jpg", mimeType: "image/jpeg", buffer: Buffer.from("oi") });
    await expect(page.getByText("Não deu para abrir essa imagem.")).toBeVisible();

    await campo.setInputFiles("../ufvision/priv/static/images/fotos/competicao.jpg"); // 229 KB, retangular
    await expect(page.getByAltText("Nova foto")).toBeVisible();
    await expect(page.getByText("Não deu para abrir essa imagem.")).toBeHidden();
    await page.getByLabel("Nome de usuário exibido").fill("Léo");
    await page.getByRole("button", { name: "Salvar dados" }).click();
    await expect(page.getByText("Dados salvos.")).toBeVisible();

    await expect(page.locator(".nav__usuario strong")).toHaveText("Léo");
    const foto = page.getByAltText("Sua foto");
    const tamanho = () => foto.evaluate((el: HTMLImageElement) => [el.naturalWidth, el.naturalHeight]);
    await expect.poll(tamanho).toEqual([320, 320]);
    const resposta = await page.request.get((await foto.getAttribute("src"))!);
    expect(resposta.headers()["content-type"]).toBe("image/jpeg");
    expect((await resposta.body()).length).toBeLessThan(60_000);

    await page.getByRole("button", { name: "Remover foto" }).click();
    await expect(page.getByText("Foto removida.")).toBeVisible();
    await expect(foto).toHaveCount(0);
  });

  test("o aviso de edital fecha, continua fechado e volta com outro edital", async ({ page }) => {
    await entrar(page, CONTAS.capitao);
    const hoje = new Date().toLocaleDateString("pt-BR", { timeZone: "America/Sao_Paulo" });
    const publicar = async (titulo: string) => {
      await page.goto("/processo-seletivo/editais/novo");
      await expect(page.locator(".phx-connected")).toBeVisible();
      const form = page.locator("#form-edital");
      await form.locator('[name="edital[title]"]').fill(titulo);
      await form.locator('[name="edital[opens_on]"]').fill(hoje);
      await form.locator('[name="edital[closes_on]"]').fill(hoje);
      await form.locator('[name="edital[notice_url]"]').fill("https://exemplo.com");
      await form.getByRole("button", { name: "Publicar" }).click();
      await expect(page.getByText("Edital publicado no site.")).toBeVisible();
    };
    const excluir = async (titulo: string) => {
      page.once("dialog", (d) => d.accept());
      await page.locator("article, li, .card").filter({ hasText: titulo }).getByRole("link", { name: "Editar" }).click();
      await page.getByRole("button", { name: "Excluir" }).click();
      await expect(page.getByText("Edital excluído.")).toBeVisible();
    };

    await publicar("Primeiro edital");
    const aviso = page.getByText("Processo seletivo aberto!");
    await page.goto("/");
    await expect(aviso).toBeVisible();
    await page.getByRole("button", { name: "Fechar aviso" }).click();
    await expect(aviso).toBeHidden();
    await page.reload();
    await expect(aviso).toBeHidden();

    await page.goto("/processo-seletivo/editais");
    await expect(page.locator(".phx-connected")).toBeVisible();
    await excluir("Primeiro edital");
    await publicar("Segundo edital");
    await page.goto("/");
    await expect(aviso).toBeVisible();

    await page.goto("/processo-seletivo/editais");
    await expect(page.locator(".phx-connected")).toBeVisible();
    await excluir("Segundo edital");
  });

  test("capitão cria um membro, que troca a senha provisória no 1º acesso", async ({ page }) => {
    // E-mail único: o teste pode rodar de novo sem recriar o banco (ex.: retry no CI).
    const email = `novo.membro.${Date.now()}@ufvision.com`;
    const novaSenha = "senha-definitiva-123";

    // 1) Capitão cria a conta e recebe a senha provisória (mostrada uma única vez).
    await entrar(page, CONTAS.capitao);
    await page.locator("#nav-equipe summary").click();
    await page.locator("#nav").getByRole("link", { name: "Membros" }).click();
    await page.getByRole("link", { name: "Novo membro" }).click();

    const form = page.locator("#form-usuario");
    await form.getByLabel("Nome completo").fill("Membro Novo E2E");
    await form.getByLabel("E-mail").fill(email);
    // A matrícula só aceita de 0 a 9: o resto nem aparece no campo.
    const matricula = form.getByLabel("Matrícula UFV");
    await matricula.pressSequentially("a9-8.b7 6");
    await expect(matricula).toHaveValue("9876");
    // O cargo só é perguntado para a Capitania.
    await form.getByLabel("Setor").selectOption("Capitania");
    await expect(form.getByLabel("Cargo na Capitania")).toBeVisible();
    await form.getByLabel("Setor").selectOption("Orientador (sem setor)");
    await expect(form.getByLabel("Cargo na Capitania")).toBeHidden();
    await expect(form.getByText("O orientador acompanha tudo")).toBeVisible();
    await form.getByLabel("Setor").selectOption("Hardware");
    await expect(form.getByLabel("Cargo na Capitania")).toBeHidden();
    await expect(form.getByText("O orientador acompanha tudo")).toBeHidden();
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
    await sair(page);

    // 4) A pessoa sai da equipe: o capitão digita o nome dela para confirmar.
    await entrar(page, CONTAS.capitao);
    await page.goto("/usuarios");
    const linha = page.getByRole("row").filter({ hasText: email });
    await linha.getByRole("link", { name: "Desativar" }).click();
    const nome = page.getByLabel("Para confirmar, digite o nome de usuário: Membro Novo E2E");
    await nome.fill("Membro Novo");
    await page.getByRole("button", { name: "Desativar conta" }).click();
    await expect(page.getByRole("alert")).toHaveText("O nome não confere. A conta não mudou.");
    await nome.fill("Membro Novo E2E");
    await page.getByRole("button", { name: "Desativar conta" }).click();
    await expect(page.getByText("A conta de Membro Novo E2E foi desativada.")).toBeVisible();
    await expect(linha).toBeHidden();
    await sair(page);
    await preencherLogin(page, email, novaSenha);
    await expect(page.getByRole("alert")).toHaveText("E-mail ou senha incorretos.");

    // 5) Voltou: o capitão reativa, e a mesma senha funciona.
    await entrar(page, CONTAS.capitao);
    await page.goto("/usuarios");
    await page.getByText("Contas desativadas (1)").click();
    page.once("dialog", (aviso) => aviso.accept());
    await linha.getByRole("button", { name: "Reativar" }).click();
    await expect(page.getByText("Membro Novo E2E voltou como Membro (Hardware)")).toBeVisible();
    await sair(page);
    await entrar(page, email, novaSenha);
  });
});

test("nenhuma página depende de script barrado, e um script injetado não roda", async ({ page }) => {
  const barrados: string[] = [];
  page.on("console", (m) => {
    if (m.text().includes("Content Security Policy")) barrados.push(`${page.url()}: ${m.text()}`);
  });

  await entrar(page, CONTAS.capitao);
  for (const caminho of [
    "/", "/sobre", "/apoie", "/processo-seletivo", "/ponto", "/tarefas", "/tarefas/nova", "/reunioes/nova",
    "/calendario", "/horas", "/faltas", "/desempenho", "/usuarios", "/usuarios/novo", "/mensagens",
    "/processo-seletivo/editais/novo", "/conta", "/conta/senha",
  ]) {
    await page.goto(caminho, { waitUntil: "networkidle" });
  }
  expect(barrados).toEqual([]);

  // O que aconteceria se um texto malicioso escapasse para a página.
  await page.evaluate(() => {
    const invasor = document.createElement("div");
    invasor.innerHTML = `<img src="x" onerror="document.title = 'invadido'">`;
    const script = document.createElement("script");
    script.textContent = "document.title = 'invadido'";
    document.body.append(invasor, script);
  });
  await expect.poll(() => barrados.length).toBeGreaterThanOrEqual(2);
  await expect(page).not.toHaveTitle("invadido");
});
