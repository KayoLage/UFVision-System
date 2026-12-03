var UFV = window.UFV || (window.UFV = {});

(function paginaHoras() {
  const raiz = document.getElementById("pagina-horas");
  if (!raiz) return;

  const usuario = UFV.requireAuth();
  if (!usuario) return;

  const podeVerTodos = UFV.permissoes(usuario).verHorasDeTodos;
  const corpo = document.getElementById("tabela-horas");
  const avisoRestrito = document.getElementById("aviso-restrito");
  const filtros = document.querySelectorAll(".filtros button");
  let periodo = "semana";

  if (!podeVerTodos) avisoRestrito.classList.remove("oculto");

  function inicioPeriodo() {
    const hoje = new Date();
    hoje.setHours(0, 0, 0, 0);
    if (periodo === "semana") return UFV.inicioDaSemana(hoje);
    if (periodo === "mes") return new Date(hoje.getFullYear(), hoje.getMonth(), 1);
    return null;
  }

  function render() {
    const desde = inicioPeriodo();
    const membros = podeVerTodos ? UFV.USUARIOS : [usuario];

    const linhas = membros
      .map((m) => {
        const registros = UFV.registrosDe(m.id);
        return {
          membro: m,
          total: UFV.totalHoras(registros, desde),
          visitas: registros.filter((r) => !desde || new Date(r.entrada) >= desde).length,
          naSede: Boolean(UFV.registroAberto(m.id)),
        };
      })
      .sort((a, b) => b.total - a.total);

    corpo.innerHTML = linhas
      .map(
        (l) => `<tr class="${l.membro.id === usuario.id ? "registro-aberto" : ""}">
          <td>${UFV.escapar(l.membro.nome)}${l.naSede ? " <span class='tag'>na sede</span>" : ""}</td>
          <td>${UFV.escapar(l.membro.setor)}</td>
          <td>${UFV.CARGOS[l.membro.cargo].rotulo}</td>
          <td>${l.visitas}</td>
          <td>${UFV.formatarHoras(l.total)}</td>
        </tr>`
      )
      .join("");
  }

  filtros.forEach((btn) => {
    btn.addEventListener("click", () => {
      filtros.forEach((b) => b.classList.remove("ativo"));
      btn.classList.add("ativo");
      periodo = btn.dataset.periodo;
      render();
    });
  });

  render();
})();
