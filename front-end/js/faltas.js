var UFV = window.UFV || (window.UFV = {});

(function paginaFaltas() {
  const raiz = document.getElementById("pagina-faltas");
  if (!raiz) return;

  const usuario = UFV.requireAuth();
  if (!usuario) return;

  const podeVerTodas = UFV.permissoes(usuario).verFaltasDeTodos;
  const form = document.getElementById("form-falta");
  const campoData = document.getElementById("data-reuniao");
  const campoMotivo = document.getElementById("motivo");
  const feedback = document.getElementById("feedback-falta");
  const corpo = document.getElementById("tabela-faltas");
  const colunaMembro = document.getElementById("coluna-membro");
  const tituloLista = document.getElementById("titulo-lista");

  if (podeVerTodas) {
    colunaMembro.classList.remove("oculto");
    tituloLista.textContent = "Justificativas da equipe";
  }

  campoData.max = new Date().toISOString().slice(0, 10);

  function render() {
    const todas = UFV.lerLista(UFV.CHAVES.faltas);
    const visiveis = (podeVerTodas ? todas : todas.filter((f) => f.userId === usuario.id)).sort(
      (a, b) => new Date(b.criadoEm) - new Date(a.criadoEm)
    );

    if (!visiveis.length) {
      corpo.innerHTML = `<tr><td colspan="${podeVerTodas ? 4 : 3}" class="vazio">Nenhuma justificativa registrada.</td></tr>`;
      return;
    }

    corpo.innerHTML = visiveis
      .map((f) => {
        const membro = UFV.usuarioPorId(f.userId);
        return `<tr>
          ${podeVerTodas ? `<td>${UFV.escapar(membro ? membro.nome : "—")}</td>` : ""}
          <td>${UFV.formatarData(f.dataReuniao)}</td>
          <td>${UFV.escapar(f.motivo)}</td>
          <td class="texto-secundario">${UFV.formatarDataHora(f.criadoEm)}</td>
        </tr>`;
      })
      .join("");
  }

  form.addEventListener("submit", (e) => {
    e.preventDefault();
    const motivo = campoMotivo.value.trim();
    if (!campoData.value || motivo.length < 10) {
      feedback.className = "aviso aviso--erro";
      feedback.textContent = "Informe a data da reunião e um motivo com pelo menos 10 caracteres.";
      return;
    }

    const lista = UFV.lerLista(UFV.CHAVES.faltas);
    lista.push({
      userId: usuario.id,
      dataReuniao: campoData.value,
      motivo,
      criadoEm: new Date().toISOString(),
    });
    UFV.gravarLista(UFV.CHAVES.faltas, lista);

    form.reset();
    feedback.className = "aviso aviso--sucesso";
    feedback.textContent = "Justificativa enviada.";
    render();
  });

  render();
})();
