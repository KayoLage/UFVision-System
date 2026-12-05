// Comportamentos de interface da UFVision (JavaScript puro).
// Importado por assets/js/app.js. Cada função verifica se o elemento existe,
// então é seguro carregar este arquivo em TODAS as páginas.

// Menu mobile (botão ☰) -------------------------------------------------
function iniciarMenu() {
  const toggle = document.getElementById("nav-toggle")
  const nav = document.getElementById("nav")
  if (!toggle || !nav) return

  toggle.addEventListener("click", () => {
    const aberto = nav.classList.toggle("aberto")
    toggle.setAttribute("aria-expanded", String(aberto))
  })
}

// Carrossel Missão / Visão / Valores (página Sobre) -------------------
function iniciarCarrosselMvv() {
  const mvv = document.querySelector(".mvv")
  if (!mvv) return // as outras páginas não têm .mvv

  const cards = mvv.querySelectorAll(".card")
  const INTERVALO = 4000 // ms por card
  let atual = 0
  let timer = null

  const mostrar = (i) => {
    atual = i
    cards.forEach((c, idx) => c.classList.toggle("active", idx === i))
  }
  const parar = () => clearInterval(timer)
  const iniciar = () => {
    parar()
    timer = setInterval(() => mostrar((atual + 1) % cards.length), INTERVALO)
  }

  // Só roda enquanto a seção estiver visível
  new IntersectionObserver(
    ([entry]) => (entry.isIntersecting ? iniciar() : parar()),
    { threshold: 0.4 }
  ).observe(mvv)

  mvv.addEventListener("mouseenter", parar)
  mvv.addEventListener("mouseleave", iniciar)
  cards.forEach((card, i) => card.addEventListener("click", () => mostrar(i)))

  mostrar(0)
}

// Copiar chave Pix (página Apoie) ---------------------------------------
function iniciarCopiarPix() {
  const botao = document.getElementById("btn-copiar-pix")
  if (!botao) return

  botao.addEventListener("click", async () => {
    const chave = document.getElementById("chave-pix").textContent
    const feedback = document.getElementById("pix-feedback")
    try {
      await navigator.clipboard.writeText(chave)
      feedback.textContent = "Chave copiada!"
    } catch {
      feedback.textContent = "Não foi possível copiar. Selecione e copie manualmente."
    }
  })
}

function iniciar() {
  iniciarMenu()
  iniciarCarrosselMvv()
  iniciarCopiarPix()
}

if (document.readyState === "loading") {
  document.addEventListener("DOMContentLoaded", iniciar)
} else {
  iniciar()
}
