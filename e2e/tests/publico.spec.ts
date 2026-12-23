import { expect, test } from "@playwright/test";
import jsQR from "jsqr";
import { CONTAS, entrar, lerAreaDeTransferencia } from "./helpers";

test.describe("Páginas públicas", () => {
  test("o site pode ser instalado como aplicativo no celular", async ({ page, request }) => {
    await page.goto("/");
    const cdp = await page.context().newCDPSession(page);
    const { data, errors } = await cdp.send("Page.getAppManifest");
    expect(errors).toEqual([]);
    for (const { src } of JSON.parse(data!).icons) expect((await request.get(src)).ok()).toBe(true);

    // O Playwright usa janela anônima, onde nada pode ser instalado: esse aviso é esperado.
    const { installabilityErrors } = await cdp.send("Page.getInstallabilityErrors");
    expect(installabilityErrors.filter((e) => e.errorId !== "in-incognito")).toEqual([]);
  });

  test("o rodapé fica no fim da janela mesmo em página curta", async ({ page }) => {
    await page.setViewportSize({ width: 1280, height: 3000 });
    for (const caminho of ["/sessions/new", "/apoie", "/processo-seletivo"]) {
      await page.goto(caminho);
      const rodape = (await page.locator(".footer").boundingBox())!;
      expect(Math.round(rodape.y + rodape.height), caminho).toBe(3000);
    }
  });

  test("os ícones das redes e do local abrem no contato e no rodapé, centralizados", async ({ page, context }) => {
    const redes = {
      Instagram: "https://www.instagram.com/ufvision.team/",
      LinkedIn: "https://www.linkedin.com/company/ufvision-eletroquad/?originalSubdomain=br",
      YouTube: "https://www.youtube.com/@UFVsion",
    };
    // o teste confere o endereço aberto, sem sair para a internet
    await context.route(/instagram|linkedin|youtube\.com|google\.com/, (rota) => rota.fulfill({ body: "ok" }));
    const abre = async (icone: string, endereco: string) => {
      const aba = page.waitForEvent("popup", { timeout: 5_000 });
      await page.getByAltText(icone).click({ force: true }); // no ponto do ícone, seja o que for que o cubra
      await expect(await aba).toHaveURL(endereco);
      await (await aba).close();
    };

    await page.goto("/");
    for (const [rede, endereco] of Object.entries(redes)) await abre(`Logo do ${rede}`, endereco);
    const mapa = "https://www.google.com/maps/place/labenge+ufv/data=!4m2!3m1!1s0xa367c5f1c602ed:0xfc0b093116e516bb";
    await abre("Ícone de localização", mapa);

    for (const caminho of ["/sobre", "/processo-seletivo", "/apoie", "/sessions/new"]) {
      await page.goto(caminho);
      for (const largura of [1280, 1000, 390]) {
        await page.setViewportSize({ width: largura, height: 800 });
        const icones = (await page.locator(".footer__redes").boundingBox())!;
        expect(Math.abs(icones.x + icones.width / 2 - largura / 2), `${caminho} ${largura}`).toBeLessThan(1);
        const logo = (await page.locator(".footer__ufv").boundingBox())!;
        const encosta = logo.x + logo.width > icones.x && logo.y + logo.height > icones.y;
        expect(encosta, `logo sobre as redes em ${largura}`).toBe(false);
      }
      await page.setViewportSize({ width: 1280, height: 800 });
      expect((await page.locator(".footer").boundingBox())!.height).toBe(78); // a barra não cresce
    }
    for (const [rede, endereco] of Object.entries(redes)) await abre(`UFVision no ${rede}`, endereco);
  });

  test("contato: copia o e-mail da equipe", async ({ page }) => {
    await page.goto("/");

    const contato = page.locator("#contato");
    const copiar = contato.getByRole("button", { name: "Copiar o e-mail fly.vision@ufv.br" });
    await copiar.click();

    await expect(copiar).toHaveText("Copiado!");
    expect(await lerAreaDeTransferencia(page)).toBe("fly.vision@ufv.br");
    // Depois de 2 s o rótulo volta ao normal.
    await expect(copiar).toHaveText("Copiar", { timeout: 5_000 });
  });

  test("contato: a mensagem enviada chega ao capitão, que pode apagá-la", async ({ page }) => {
    const nome = `Visitante ${Date.now()}`;
    await page.goto("/");
    const form = page.locator("#form-contato");
    await form.getByLabel("Nome").fill(nome);
    await form.getByLabel("E-mail").fill("visitante@exemplo.com");
    await form.getByLabel("Mensagem").fill("Quero patrocinar a equipe.");
    await form.getByRole("button", { name: "Enviar" }).click();
    await expect(page.getByText("Mensagem recebida!")).toBeInViewport();

    await entrar(page, CONTAS.capitao);
    await page.goto("/mensagens");
    await expect(page.locator(".phx-connected")).toBeVisible();
    const mensagem = page.locator(".mensagem", { hasText: nome });
    await expect(mensagem).toContainText("Quero patrocinar a equipe.");

    page.once("dialog", (dialogo) => dialogo.accept());
    await mensagem.getByRole("button", { name: "Apagar" }).click();
    await expect(mensagem).toHaveCount(0);
  });

  test("números da home contam até o valor certo ao aparecer", async ({ page }) => {
    await page.emulateMedia({ reducedMotion: "no-preference" });
    await page.goto("/");
    const numeros = page.locator("[data-contar-de]");
    // Guarda tudo o que o "8º lugar" mostrou: tem que descer a partir do 26º.
    await numeros.nth(1).evaluate((el) => {
      const vistos: string[] = ((window as any).vistos = []);
      new MutationObserver(() => vistos.push(el.textContent!)).observe(el, { childList: true });
    });
    await numeros.nth(1).scrollIntoViewIfNeeded();
    await expect.poll(() => page.evaluate(() => (window as any).vistos.length)).toBeGreaterThan(3);
    await numeros.last().scrollIntoViewIfNeeded();
    await expect(numeros).toHaveText(["14", "8º", "5", "2"]);
  });

  test("carrossel de fotos: setas e bolinhas trocam a foto", async ({ page }) => {
    await page.goto("/");

    const slides = page.locator("#carrossel-fotos .carrossel__slide");
    await expect(slides.first()).toHaveClass(/ativo/);

    await page.getByRole("button", { name: "Próxima foto" }).click();
    await expect(slides.nth(1)).toHaveClass(/ativo/);
    await expect(slides.first()).not.toHaveClass(/ativo/);

    await page.getByRole("button", { name: "Foto anterior" }).click();
    await expect(slides.first()).toHaveClass(/ativo/);

    // Voltar da primeira foto vai para a última.
    await page.getByRole("button", { name: "Foto anterior" }).click();
    await expect(slides.last()).toHaveClass(/ativo/);

    await page.getByRole("button", { name: "Mostrar foto 3" }).click();
    await expect(slides.nth(2)).toHaveClass(/ativo/);
  });

  test("tema escuro: alterna pelo botão e continua após recarregar", async ({ page }) => {
    await page.goto("/");
    const html = page.locator("html");
    await expect(html).toHaveAttribute("data-tema", "claro");

    await page.locator("#tema-toggle").click();
    await expect(html).toHaveAttribute("data-tema", "escuro");

    await page.reload();
    await expect(html).toHaveAttribute("data-tema", "escuro");

    await page.locator("#tema-toggle").click();
    await expect(html).toHaveAttribute("data-tema", "claro");
  });

  test("sobre: clicar num ano do histórico mostra só o que é dele", async ({ page }) => {
    await page.setViewportSize({ width: 390, height: 844 });
    await page.goto("/sobre");
    const historico = page.locator(".historico");
    const foto = historico.getByAltText(/segurando a bandeira da equipe/);
    const altura = async () => (await historico.boundingBox())!.height;

    // abre no ano mais recente, com as fotos
    await expect(historico.getByText("8º lugar entre 26 equipes")).toBeVisible();
    await expect(foto).toBeVisible();
    const { width, height } = (await foto.boundingBox())!;
    expect(width / height).toBeCloseTo(3 / 4, 2); // a proporção do arquivo: nem espremida nem esticada
    const antes = await altura();

    await historico.getByText("2024", { exact: true }).click();
    await expect(historico.getByText("Criação da UFVision")).toBeVisible();
    await expect(historico.getByText("Foto em breve").first()).toBeVisible();
    await expect(historico.getByText("8º lugar entre 26 equipes")).toBeHidden();
    await expect(foto).toBeHidden();
    expect(await altura()).toBe(antes); // o resto da página não pula

    // a seta do teclado passa para o ano seguinte
    await page.keyboard.press("ArrowRight");
    await expect(historico.getByText("13º lugar")).toBeVisible();
    await expect(historico.getByText("Criação da UFVision")).toBeHidden();

    // na horizontal também no celular, sem a página rolar para o lado
    const anos = await historico.locator("label").evaluateAll((els) => els.map((el) => el.getBoundingClientRect()));
    expect(new Set(anos.map((ano) => ano.top)).size).toBe(1);
    expect(anos.map((ano) => ano.left)).toEqual(anos.map((ano) => ano.left).sort((a, b) => a - b));
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(390);
  });

  test("apoie: o botão do topo leva ao Pix, sem o menu cobrir o título", async ({ page }) => {
    await page.goto("/apoie");
    const titulo = page.getByRole("heading", { name: "Como contribuir" });
    await expect(titulo).not.toBeInViewport();
    await page.getByRole("link", { name: "Quero contribuir" }).click();
    await expect(page.getByRole("button", { name: "Copiar chave" })).toBeInViewport();

    // a rolagem é suave: só vale medir depois que a página parar
    let antes = -1;
    await expect
      .poll(async () => {
        const agora = await page.evaluate(() => window.scrollY);
        const parou = agora > 0 && agora === antes;
        antes = agora;
        return parou;
      }, { intervals: [200] })
      .toBe(true);

    const menu = (await page.locator("header").boundingBox())!;
    expect((await titulo.boundingBox())!.y).toBeGreaterThan(menu.y + menu.height);
  });

  test("apoie: copia a chave Pix", async ({ page }) => {
    await page.goto("/apoie");

    await page.getByRole("button", { name: "Copiar chave" }).click();

    await expect(page.locator("#pix-feedback")).toHaveText("Chave copiada!");
    expect(await lerAreaDeTransferencia(page)).toBe("fly.vision@ufv.br");
  });

  test("apoie: o QR Code do Pix é lido e leva à mesma chave escrita na página", async ({ page }) => {
    await page.goto("/apoie");
    // no tema escuro e do tamanho em que aparece, que é como a pessoa lê
    await page.emulateMedia({ colorScheme: "dark" });
    const imagem = await page.getByAltText("QR Code do Pix da UFVision").screenshot();
    const { dados, largura, altura } = await page.evaluate(async (base64) => {
      const bytes = Uint8Array.from(atob(base64), (c) => c.charCodeAt(0));
      const foto = await createImageBitmap(new Blob([bytes]));
      const tela = new OffscreenCanvas(foto.width, foto.height).getContext("2d")!;
      tela.drawImage(foto, 0, 0);
      const { data } = tela.getImageData(0, 0, foto.width, foto.height);
      return { dados: [...data], largura: foto.width, altura: foto.height };
    }, imagem.toString("base64"));

    const chave = await page.locator("#chave-pix").textContent();
    // formato do Banco Central: sem valor (campo 54), sem validade, e a chave no campo 26
    expect(jsQR(new Uint8ClampedArray(dados), largura, altura)?.data).toBe(
      `00020126390014br.gov.bcb.pix0117${chave}5204000053039865802BR5908UFVISION6006VICOSA62070503***63041E65`,
    );
  });

  test("menu: navega entre as páginas públicas", async ({ page }) => {
    await page.goto("/");
    const menu = page.locator("#nav");

    await menu.getByRole("link", { name: "Sobre" }).click();
    await expect(page).toHaveURL(/\/sobre$/);
    await expect(page.getByRole("heading", { level: 1 })).toHaveText("Sobre a UFVision");

    await menu.getByRole("link", { name: "Processo Seletivo" }).click();
    await expect(page.getByRole("heading", { level: 1 })).toHaveText("Processo Seletivo");
    await expect(page.getByText("Não temos processo seletivo aberto no momento")).toBeVisible();

    await menu.getByRole("link", { name: "Apoie" }).click();
    await expect(page).toHaveURL(/\/apoie$/);
    await expect(page.getByRole("heading", { level: 1 })).toHaveText("Apoie a UFVision");

    await menu.getByRole("link", { name: "Início" }).click();
    await expect(page).toHaveURL(/\/$/);
  });

  test.describe("no celular", () => {
    test.use({ viewport: { width: 390, height: 844 } });

    test("menu ☰ abre e fecha", async ({ page }) => {
      await page.goto("/");
      const botao = page.locator("#nav-toggle");
      const menu = page.locator("#nav");

      await expect(botao).toBeVisible();
      await expect(botao).toHaveAttribute("aria-expanded", "false");

      await botao.click();
      await expect(menu).toHaveClass(/aberto/);
      await expect(botao).toHaveAttribute("aria-expanded", "true");
      await expect(menu.getByRole("link", { name: "Sobre" })).toBeVisible();

      await botao.click();
      await expect(menu).not.toHaveClass(/aberto/);
      await expect(botao).toHaveAttribute("aria-expanded", "false");
    });
  });
});

test("o jacaré e o olho da marca piscam no mesmo instante", async ({ page }) => {
  // os testes rodam com as animações desligadas (playwright.config.ts)
  await page.emulateMedia({ reducedMotion: "no-preference" });
  // Imita o navegador que começa a pálpebra meio segundo depois: no computador
  // rápido o atraso às vezes não acontece, e o teste passaria sem provar nada.
  await page.addInitScript(() => {
    document.addEventListener("DOMContentLoaded", () => {
      const palpebra = document
        .getAnimations()
        .find((a) => (a as CSSAnimation).animationName === "palpebra-pisca");
      palpebra?.ready.then(() => (palpebra.startTime = Number(palpebra.startTime) + 500));
    });
  });
  await page.goto("/");
  // Antes de começar, as duas têm início nulo: comparar cedo daria sempre "iguais".
  const [olho, palpebra] = await page.evaluate(async () => {
    const piscadas = ["olho-pisca", "palpebra-pisca"].map((nome) =>
      document.getAnimations().find((a) => (a as CSSAnimation).animationName === nome)!,
    );
    await Promise.all(piscadas.map((a) => a.ready));
    await new Promise((pronto) => setTimeout(pronto, 100));
    return piscadas.map((a) => a.startTime);
  });
  expect(olho).toEqual(expect.any(Number));
  expect(palpebra).toBe(olho);
});

test("o jacaré olha para um lado e para o outro", async ({ page }) => {
  await page.goto("/");
  const pupila = () => page.evaluate(() => document.querySelector(".hero__pupila")!.getBoundingClientRect().x);

  // Os testes rodam com as animações desligadas: a pupila fica parada no meio.
  const centro = await pupila();
  await page.emulateMedia({ reducedMotion: "no-preference" });

  // Para a animação em um instante, sem o jacaré flutuar, e mede onde está a pupila.
  const em = async (instante: number) => {
    await page.evaluate((instante) => {
      for (const a of document.getAnimations() as CSSAnimation[]) {
        if (a.animationName === "hero-paira") a.cancel();
        if (a.animationName === "jacare-olha") {
          a.pause();
          a.currentTime = instante;
        }
      }
    }, instante);
    return pupila();
  };

  expect(await em(200)).toBeLessThan(centro - 5);
  expect(await em(1_400)).toBeGreaterThan(centro + 5);
  expect(await em(2_600)).toBeLessThan(centro - 5);
});
