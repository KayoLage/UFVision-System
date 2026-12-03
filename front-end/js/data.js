// Dados simulados do MVP. Serão substituídos pela API Phoenix no futuro.
var UFV = window.UFV || (window.UFV = {});

UFV.CARGOS = {
  capitao: {
    rotulo: "Capitão",
    nivel: 3,
    verHorasDeTodos: true,
    verFaltasDeTodos: true,
  },
  chefe_setor: {
    rotulo: "Chefe de Setor",
    nivel: 2,
    verHorasDeTodos: true,
    verFaltasDeTodos: true,
  },
  membro: {
    rotulo: "Membro",
    nivel: 1,
    verHorasDeTodos: false,
    verFaltasDeTodos: false,
  },
};

UFV.USUARIOS = [
  {
    id: 1,
    nome: "Kayo Lage",
    email: "capitao@ufvision.com",
    senha: "123456",
    cargo: "capitao",
    setor: "Diretoria",
  },
  {
    id: 2,
    nome: "Thúlio Fernandes",
    email: "software@ufvision.com",
    senha: "123456",
    cargo: "chefe_setor",
    setor: "Software",
  },
  {
    id: 3,
    nome: "Leonardo Scala",
    email: "mecanica@ufvision.com",
    senha: "123456",
    cargo: "chefe_setor",
    setor: "Mecânica",
  },
  {
    id: 4,
    nome: "Matheus Souza",
    email: "membro@ufvision.com",
    senha: "123456",
    cargo: "membro",
    setor: "Eletrônica",
  },
];

UFV.CHAVES = {
  sessao: "ufv_session",
  ponto: "ufv_ponto",
  faltas: "ufv_faltas",
};

UFV.usuarioPorId = function (id) {
  return UFV.USUARIOS.find((u) => u.id === id) || null;
};

UFV.lerLista = function (chave) {
  try {
    const bruto = localStorage.getItem(chave);
    return bruto ? JSON.parse(bruto) : [];
  } catch {
    return [];
  }
};

UFV.gravarLista = function (chave, lista) {
  localStorage.setItem(chave, JSON.stringify(lista));
};

// Registros de exemplo para a tabela de horas não começar vazia.
UFV.semearDados = function () {
  if (localStorage.getItem(UFV.CHAVES.ponto) !== null) return;

  const hoje = new Date();
  const registro = (userId, diasAtras, horaEntrada, duracaoHoras) => {
    const entrada = new Date(hoje);
    entrada.setDate(hoje.getDate() - diasAtras);
    entrada.setHours(horaEntrada, 0, 0, 0);
    const saida = new Date(entrada.getTime() + duracaoHoras * 3600 * 1000);
    return { userId, entrada: entrada.toISOString(), saida: saida.toISOString() };
  };

  UFV.gravarLista(UFV.CHAVES.ponto, [
    registro(1, 1, 14, 3),
    registro(1, 3, 9, 2.5),
    registro(2, 1, 15, 2),
    registro(2, 2, 10, 4),
    registro(2, 9, 14, 3),
    registro(3, 2, 16, 1.5),
    registro(3, 5, 9, 3),
    registro(4, 1, 13, 2),
    registro(4, 4, 15, 2.5),
    registro(4, 12, 10, 3),
  ]);

  UFV.gravarLista(UFV.CHAVES.faltas, [
    {
      userId: 4,
      dataReuniao: new Date(hoje.getFullYear(), hoje.getMonth(), hoje.getDate() - 6)
        .toISOString()
        .slice(0, 10),
      motivo: "Prova de Cálculo II no mesmo horário da reunião.",
      criadoEm: new Date(hoje.getTime() - 5 * 86400000).toISOString(),
    },
  ]);
};

UFV.semearDados();
