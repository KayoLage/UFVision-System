var UFV = window.UFV || (window.UFV = {});

UFV.registrosDe = function (userId) {
  return UFV.lerLista(UFV.CHAVES.ponto).filter((r) => r.userId === userId);
};

UFV.registroAberto = function (userId) {
  return UFV.registrosDe(userId).find((r) => !r.saida) || null;
};

UFV.duracaoHoras = function (registro) {
  const fim = registro.saida ? new Date(registro.saida) : new Date();
  return (fim - new Date(registro.entrada)) / 3600000;
};

UFV.registrarEntrada = function (userId) {
  if (UFV.registroAberto(userId)) return;
  const lista = UFV.lerLista(UFV.CHAVES.ponto);
  lista.push({ userId, entrada: new Date().toISOString(), saida: null });
  UFV.gravarLista(UFV.CHAVES.ponto, lista);
};

UFV.registrarSaida = function (userId) {
  const lista = UFV.lerLista(UFV.CHAVES.ponto);
  const aberto = lista.find((r) => r.userId === userId && !r.saida);
  if (!aberto) return;
  aberto.saida = new Date().toISOString();
  UFV.gravarLista(UFV.CHAVES.ponto, lista);
};

UFV.inicioDaSemana = function (data) {
  const d = new Date(data);
  d.setHours(0, 0, 0, 0);
  d.setDate(d.getDate() - d.getDay());
  return d;
};

UFV.totalHoras = function (registros, desde) {
  return registros
    .filter((r) => !desde || new Date(r.entrada) >= desde)
    .reduce((soma, r) => soma + UFV.duracaoHoras(r), 0);
};

(function paginaPonto() {
  const raiz = document.getElementById("pagina-ponto");
  if (!raiz) return;

  const usuario = UFV.requireAuth();
  if (!usuario) return;

  const luz = document.getElementById("luz");
  const estado = document.getElementById("estado-texto");
  const detalhe = document.getElementById("estado-detalhe");
  const botao = document.getElementById("btn-ponto");
  const corpo = document.getElementById("tabela-registros");
  const resumoHoje = document.getElementById("resumo-hoje");
  const resumoSemana = document.getElementById("resumo-semana");
  const resumoMes = document.getElementById("resumo-mes");

  function render() {
    const aberto = UFV.registroAberto(usuario.id);
    const registros = UFV.registrosDe(usuario.id).sort(
      (a, b) => new Date(b.entrada) - new Date(a.entrada)
    );

    luz.classList.toggle("dentro", Boolean(aberto));
    if (aberto) {
      estado.textContent = "Você está na sede";
      detalhe.textContent = `Entrada registrada às ${UFV.formatarDataHora(aberto.entrada)}.`;
      botao.textContent = "Registrar saída";
      botao.classList.add("btn--saida");
    } else {
      estado.textContent = "Você está fora da sede";
      detalhe.textContent = "Registre sua entrada ao chegar na sede.";
      botao.textContent = "Registrar entrada";
      botao.classList.remove("btn--saida");
    }

    const hoje = new Date();
    hoje.setHours(0, 0, 0, 0);
    const mes = new Date(hoje.getFullYear(), hoje.getMonth(), 1);
    resumoHoje.textContent = UFV.formatarHoras(UFV.totalHoras(registros, hoje));
    resumoSemana.textContent = UFV.formatarHoras(UFV.totalHoras(registros, UFV.inicioDaSemana(hoje)));
    resumoMes.textContent = UFV.formatarHoras(UFV.totalHoras(registros, mes));

    if (!registros.length) {
      corpo.innerHTML = `<tr><td colspan="3" class="vazio">Nenhum registro ainda.</td></tr>`;
      return;
    }
    corpo.innerHTML = registros
      .map(
        (r) => `<tr class="${r.saida ? "" : "registro-aberto"}">
          <td>${UFV.formatarDataHora(r.entrada)}</td>
          <td>${r.saida ? UFV.formatarDataHora(r.saida) : "<span class='tag'>em andamento</span>"}</td>
          <td>${UFV.formatarHoras(UFV.duracaoHoras(r))}</td>
        </tr>`
      )
      .join("");
  }

  botao.addEventListener("click", () => {
    if (UFV.registroAberto(usuario.id)) UFV.registrarSaida(usuario.id);
    else UFV.registrarEntrada(usuario.id);
    render();
  });

  render();
})();
