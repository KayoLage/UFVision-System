var UFV = window.UFV || (window.UFV = {});

UFV.usuarioLogado = function () {
  try {
    const bruto = localStorage.getItem(UFV.CHAVES.sessao);
    if (!bruto) return null;
    const { id } = JSON.parse(bruto);
    return UFV.usuarioPorId(id);
  } catch {
    return null;
  }
};

UFV.login = function (email, senha) {
  const usuario = UFV.USUARIOS.find(
    (u) => u.email.toLowerCase() === email.trim().toLowerCase() && u.senha === senha
  );
  if (!usuario) return null;
  localStorage.setItem(UFV.CHAVES.sessao, JSON.stringify({ id: usuario.id }));
  return usuario;
};

UFV.logout = function () {
  localStorage.removeItem(UFV.CHAVES.sessao);
  window.location.href = "index.html";
};

// Chamar no topo das páginas da área da equipe.
UFV.requireAuth = function () {
  const usuario = UFV.usuarioLogado();
  if (!usuario) {
    window.location.replace("login.html");
    return null;
  }
  return usuario;
};

UFV.permissoes = function (usuario) {
  return UFV.CARGOS[usuario.cargo];
};
