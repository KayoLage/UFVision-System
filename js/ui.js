var UFV = window.UFV || (window.UFV = {});

UFV.escapar = function (texto) {
  return String(texto)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
};

UFV.formatarDataHora = function (iso) {
  return new Date(iso).toLocaleString("pt-BR", {
    day: "2-digit",
    month: "2-digit",
    year: "numeric",
    hour: "2-digit",
    minute: "2-digit",
  });
};

UFV.formatarData = function (iso) {
  // Datas "YYYY-MM-DD" são interpretadas como UTC pelo Date; usar partes para evitar deslocamento.
  const [ano, mes, dia] = iso.slice(0, 10).split("-");
  return `${dia}/${mes}/${ano}`;
};

UFV.formatarHoras = function (horas) {
  const totalMin = Math.round(horas * 60);
  const h = Math.floor(totalMin / 60);
  const m = totalMin % 60;
  return m ? `${h}h ${String(m).padStart(2, "0")}min` : `${h}h`;
};

UFV.renderHeader = function () {
  const alvo = document.getElementById("header");
  if (!alvo) return;

  const usuario = UFV.usuarioLogado();
  const pagina = location.pathname.split("/").pop() || "index.html";
  const link = (href, texto) =>
    `<a href="${href}" class="${href === pagina ? "ativo" : ""}">${texto}</a>`;

  let links;
  if (usuario) {
    links = `
      ${link("index.html", "Início")}
      ${link("ponto.html", "Bater ponto")}
      ${link("horas.html", "Horas de sede")}
      ${link("faltas.html", "Faltas")}
      <span class="nav__usuario"><strong>${UFV.escapar(usuario.nome)}</strong> · ${
        UFV.CARGOS[usuario.cargo].rotulo
      }</span>
      <button type="button" class="nav__sair" id="btn-sair">Sair</button>`;
  } else {
    links = `
      ${link("index.html", "Início")}
      ${link("sobre.html", "Sobre")}
      ${link("apoie.html", "Apoie")}
      ${link("login.html", "Entrar")}`;
  }

  alvo.className = "header";
  alvo.innerHTML = `
    <div class="container header__inner">
      <a href="index.html" class="header__marca">
        <img src="assets/LogoGreen.png" alt="Logo do UFVision" />
        UFVision
      </a>
      <button type="button" class="header__toggle" id="nav-toggle" aria-label="Abrir menu" aria-expanded="false">☰</button>
      <nav class="nav" id="nav">${links}</nav>
    </div>`;

  const toggle = document.getElementById("nav-toggle");
  const nav = document.getElementById("nav");
  toggle.addEventListener("click", () => {
    const aberto = nav.classList.toggle("aberto");
    toggle.setAttribute("aria-expanded", String(aberto));
  });

  const sair = document.getElementById("btn-sair");
  if (sair) sair.addEventListener("click", UFV.logout);
};

UFV.renderFooter = function () {
  const alvo = document.getElementById("footer");
  if (!alvo) return;
  alvo.className = "footer";
  alvo.innerHTML = `
    <div class="container footer__inner">
      <span>© ${new Date().getFullYear()} UFVision · Universidade Federal de Viçosa</span>
      <span><a href="sobre.html">Sobre</a> · <a href="apoie.html">Apoie a equipe</a> · <a href="index.html#contato">Contato</a></span>
    </div>`;
};

document.addEventListener("DOMContentLoaded", () => {
  UFV.renderHeader();
  UFV.renderFooter();
});
