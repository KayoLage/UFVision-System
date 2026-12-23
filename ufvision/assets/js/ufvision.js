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

  // Submenu "Equipe": fecha com Esc ou clicando fora.
  const grupo = document.getElementById("nav-equipe")
  if (!grupo) return
  document.addEventListener("click", (e) => {
    if (!grupo.contains(e.target)) grupo.open = false
  })
  grupo.addEventListener("keydown", (e) => {
    if (e.key !== "Escape") return
    grupo.open = false
    grupo.querySelector("summary").focus()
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

// Tema claro/escuro -----------------------------------------------------
// O tema inicial já foi aplicado por um script no <head> (sem "piscar").
// Aqui só tratamos o botão e, enquanto a pessoa não escolher, seguimos o
// tema do sistema se ele mudar.
function iniciarTema() {
  const raiz = document.documentElement
  const botao = document.getElementById("tema-toggle")
  const sistema = window.matchMedia("(prefers-color-scheme: dark)")

  const aplicar = (tema) => {
    raiz.setAttribute("data-tema", tema)
    if (botao) {
      const proximo = tema === "escuro" ? "claro" : "escuro"
      botao.setAttribute("aria-label", `Ativar tema ${proximo}`)
      botao.setAttribute("title", `Ativar tema ${proximo}`)
    }
  }

  const salvo = () => {
    try { return localStorage.getItem("ufv_tema") } catch { return null }
  }

  aplicar(raiz.getAttribute("data-tema") || (sistema.matches ? "escuro" : "claro"))

  if (botao) {
    botao.addEventListener("click", () => {
      const novo = raiz.getAttribute("data-tema") === "escuro" ? "claro" : "escuro"
      aplicar(novo)
      try { localStorage.setItem("ufv_tema", novo) } catch { /* modo privado: só nesta página */ }
    })
  }

  sistema.addEventListener("change", (e) => {
    if (!salvo()) aplicar(e.matches ? "escuro" : "claro")
  })
}

// Carrossel de fotos (Home) ---------------------------------------------
// Troca com esmaecimento (opacity no CSS), setas, bolinhas e teclado.
// Avança sozinho a cada INTERVALO, exceto quando o mouse/foco está nele, a aba
// está em segundo plano ou a pessoa pediu "reduzir movimento" no sistema.
function iniciarCarrosselFotos() {
  const carrossel = document.getElementById("carrossel-fotos")
  if (!carrossel) return

  const slides = carrossel.querySelectorAll(".carrossel__slide")
  const pontos = carrossel.querySelectorAll(".carrossel__ponto")
  if (slides.length < 2) return

  const INTERVALO = 5000 // ms por foto
  const reduzirMovimento = window.matchMedia("(prefers-reduced-motion: reduce)").matches
  let atual = 0
  let timer = null
  let pausadoPeloUsuario = false

  const mostrar = (i) => {
    atual = (i + slides.length) % slides.length
    slides.forEach((slide, idx) => {
      const ativo = idx === atual
      slide.classList.toggle("ativo", ativo)
      slide.setAttribute("aria-hidden", String(!ativo))
    })
    pontos.forEach((ponto, idx) => {
      ponto.classList.toggle("ativo", idx === atual)
      ponto.setAttribute("aria-current", String(idx === atual))
    })
  }

  const parar = () => {
    clearInterval(timer)
    timer = null
  }
  const tocar = () => {
    parar()
    if (reduzirMovimento || pausadoPeloUsuario || document.hidden) return
    timer = setInterval(() => mostrar(atual + 1), INTERVALO)
  }
  // Clique manual reinicia a contagem, para a foto não trocar logo em seguida.
  const irPara = (i) => {
    mostrar(i)
    tocar()
  }

  carrossel.querySelector(".carrossel__seta--anterior").addEventListener("click", () => irPara(atual - 1))
  carrossel.querySelector(".carrossel__seta--proxima").addEventListener("click", () => irPara(atual + 1))
  pontos.forEach((ponto, i) => ponto.addEventListener("click", () => irPara(i)))

  carrossel.addEventListener("keydown", (e) => {
    if (e.key === "ArrowLeft") irPara(atual - 1)
    if (e.key === "ArrowRight") irPara(atual + 1)
  })

  // Pausa enquanto a pessoa olha/usa o carrossel
  const pausar = () => { pausadoPeloUsuario = true; parar() }
  const retomar = () => { pausadoPeloUsuario = false; tocar() }
  carrossel.addEventListener("mouseenter", pausar)
  carrossel.addEventListener("mouseleave", retomar)
  carrossel.addEventListener("focusin", pausar)
  carrossel.addEventListener("focusout", (e) => {
    if (!carrossel.contains(e.relatedTarget)) retomar()
  })
  document.addEventListener("visibilitychange", tocar)

  // Arrastar no celular: deslize para os lados troca a foto
  let toqueX = null
  carrossel.addEventListener("touchstart", (e) => { toqueX = e.touches[0].clientX }, { passive: true })
  carrossel.addEventListener("touchend", (e) => {
    if (toqueX === null) return
    const dx = e.changedTouches[0].clientX - toqueX
    if (Math.abs(dx) > 40) irPara(dx < 0 ? atual + 1 : atual - 1)
    toqueX = null
  })

  carrossel.classList.add("carrossel--js") // mostra setas e bolinhas
  tocar()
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

// Botões "Copiar" genéricos: <button data-copiar="texto">. O rótulo vira
// "Copiado!" por 2 s (aria-live avisa leitores de tela) e depois volta.
function iniciarBotoesCopiar() {
  document.querySelectorAll("[data-copiar]").forEach((botao) => {
    const rotulo = botao.textContent.trim()
    botao.setAttribute("aria-live", "polite")
    let temporizador = null

    botao.addEventListener("click", async () => {
      try {
        await navigator.clipboard.writeText(botao.dataset.copiar)
        botao.textContent = "Copiado!"
      } catch {
        botao.textContent = "Não foi possível copiar"
      }
      clearTimeout(temporizador)
      temporizador = setTimeout(() => (botao.textContent = rotulo), 2000)
    })
  })
}

// Números da Home: ao aparecerem na tela, contam de data-contar-de até o valor
// que já está no HTML (que é o que fica sem JavaScript ou com movimento reduzido).
function iniciarNumeros() {
  if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return

  const DURACAO = 1400
  const animar = (el) => {
    const final = el.textContent
    const ate = parseInt(final, 10)
    const de = Number(el.dataset.contarDe)
    const sufixo = final.replace(/^\d+/, "")
    let inicio = null

    const passo = (agora) => {
      inicio ??= agora
      const t = Math.min((agora - inicio) / DURACAO, 1)
      const suave = 1 - (1 - t) ** 3
      el.textContent = Math.round(de + (ate - de) * suave) + sufixo
      if (t < 1) requestAnimationFrame(passo)
    }
    requestAnimationFrame(passo)
  }

  const observador = new IntersectionObserver(
    (entradas) => {
      entradas.filter((e) => e.isIntersecting).forEach(({ target }) => {
        observador.unobserve(target)
        animar(target)
      })
    },
    { threshold: 0.6 }
  )
  document.querySelectorAll("[data-contar-de]").forEach((el) => observador.observe(el))
}

// Campos de horário em 24 h (date_time_field.ex): só números, com o ":" sozinho.
// Na captura, para o LiveView já ler o valor arrumado.
// Datas em dd/mm/aaaa (campo data, em date_time_field.ex) ----------------
const isoParaBr = (iso) => iso.replace(/^(\d{4})-(\d\d)-(\d\d)$/, "$3/$2/$1")
const brParaIso = (br) => br.replace(/^(\d\d)\/(\d\d)\/(\d{4})$/, "$3-$2-$1")

function iniciarDatas() {
  const campo = (e) => e.target instanceof HTMLInputElement && "data" in e.target.dataset && e.target
  // O calendário emprestado, dentro do mesmo campo-data
  const calendario = (e) =>
    e.target instanceof HTMLInputElement && e.target.matches('.campo-data input[type="date"]')

  const preencher = (el, valor) => {
    el.value = valor
    // avisa o LiveView, que senão devolveria o valor antigo ao campo
    el.dispatchEvent(new Event("input", { bubbles: true }))
  }

  document.addEventListener(
    "input",
    (e) => {
      if (calendario(e)) return e.stopPropagation() // quem conta é o campo de texto
      const el = campo(e)
      if (!el) return
      const colada = isoParaBr(el.value.trim())
      const n = colada.replace(/\D/g, "").slice(0, 8)
      const partes = [n.slice(0, 2), n.slice(2, 4), n.slice(4)].filter(Boolean)
      const valor = partes.join("/")
      if (valor !== el.value) el.value = valor
    },
    true
  )

  document.addEventListener(
    "change",
    (e) => {
      if (calendario(e)) {
        e.stopPropagation()
        const texto = e.target.closest(".campo-data").querySelector("[data-data]")
        return preencher(texto, isoParaBr(e.target.value))
      }
      const el = campo(e)
      // "24/12/26" vira "24/12/2026" ao sair do campo
      if (el && /^\d\d\/\d\d\/\d\d$/.test(el.value)) {
        preencher(el, el.value.replace(/(\d\d)$/, "20$1"))
      }
    },
    true
  )

  document.addEventListener("click", (e) => {
    const caixa = e.target.closest?.("[data-calendario]")?.closest(".campo-data")
    if (!caixa) return
    const nativo = caixa.querySelector('input[type="date"]')
    nativo.value = brParaIso(caixa.querySelector("[data-data]").value)
    try {
      nativo.showPicker()
    } catch {
      nativo.focus() // navegador antigo
    }
  })
}

function iniciarHorarios() {
  const campo = (e) => e.target instanceof HTMLInputElement && "hora" in e.target.dataset && e.target

  document.addEventListener(
    "input",
    (e) => {
      const el = campo(e)
      if (!el) return
      let n = el.value.replace(/\D/g, "")
      if (n[0] > "2" || /^\d:/.test(el.value)) n = "0" + n // "9" e "9:" viram "09"
      el.value = n.length > 2 ? `${n.slice(0, 2)}:${n.slice(2, 4)}` : n
    },
    true
  )

  // Só a hora ("19") vira hora cheia ao sair do campo.
  document.addEventListener(
    "change",
    (e) => {
      const el = campo(e)
      if (!el || !/^\d\d$/.test(el.value)) return
      el.value += ":00"
      // avisa o LiveView, que senão devolveria o valor antigo ao campo
      el.dispatchEvent(new Event("input", { bubbles: true }))
    },
    true
  )
}

// Os dois olhos da Home piscam juntos. O navegador pode começar uma animação
// alguns quadros depois da outra, e numa piscada isso aparece.
function iniciarPiscada() {
  const piscadas = (document.getAnimations?.() ?? []).filter((a) => /-pisca$/.test(a.animationName))
  Promise.all(piscadas.map((a) => a.ready))
    .then(() => piscadas.forEach((a) => (a.startTime = piscadas[0].startTime)))
    .catch(() => {}) // animação cancelada: não há o que acertar
}

// Campos só de números (matrícula): o que não for de 0 a 9 nem aparece. O servidor
// confere de novo.
function iniciarSoNumeros() {
  document.querySelectorAll("[data-so-numeros]").forEach((campo) => {
    campo.addEventListener("input", () => {
      const numeros = campo.value.replace(/[^0-9]/g, "")
      if (numeros !== campo.value) campo.value = numeros
    })
  })
}

// Foto da conta: recorta no centro e reduz antes de enviar. A foto do celular tem vários
// MB e pode trazer o lugar onde foi tirada; a versão redesenhada não leva nada disso.
function iniciarFoto() {
  const campo = document.querySelector("[data-foto]")
  if (!campo) return
  const LADO = 320

  campo.addEventListener("change", async () => {
    const arquivo = campo.files[0]
    const erro = document.getElementById("erro-foto")
    erro.hidden = true
    if (!arquivo) return

    try {
      const imagem = await createImageBitmap(arquivo)
      const corte = Math.min(imagem.width, imagem.height)
      const tela = Object.assign(document.createElement("canvas"), { width: LADO, height: LADO })
      const desenho = tela.getContext("2d")
      desenho.fillStyle = "#fff" // fundo dos PNGs transparentes
      desenho.fillRect(0, 0, LADO, LADO)
      const x = (imagem.width - corte) / 2
      const y = (imagem.height - corte) / 2
      desenho.drawImage(imagem, x, y, corte, corte, 0, 0, LADO, LADO)

      const menor = await new Promise((pronto) => tela.toBlob(pronto, "image/jpeg", 0.85))
      const lista = new DataTransfer()
      lista.items.add(new File([menor], "foto.jpg", { type: "image/jpeg" }))
      campo.files = lista.files

      const previa = Object.assign(new Image(), { src: URL.createObjectURL(menor), alt: "Nova foto" })
      document.getElementById("previa-foto").replaceChildren(previa)
    } catch {
      campo.value = ""
      erro.hidden = false
    }
  })
}

// Aviso de edital na página inicial: fechado, só volta quando houver outro edital.
function iniciarFaixa() {
  const faixa = document.getElementById("faixa-edital")
  faixa?.querySelector("button").addEventListener("click", () => {
    try { localStorage.setItem("ufv_faixa_fechada", faixa.dataset.edital) } catch { /* modo privado */ }
    faixa.remove()
  })
}

function iniciar() {
  iniciarTema()
  iniciarMenu()
  iniciarCarrosselMvv()
  iniciarCarrosselFotos()
  iniciarCopiarPix()
  iniciarBotoesCopiar()
  iniciarNumeros()
  iniciarHorarios()
  iniciarDatas()
  iniciarPiscada()
  iniciarSoNumeros()
  iniciarFoto()
  iniciarFaixa()
}

if (document.readyState === "loading") {
  document.addEventListener("DOMContentLoaded", iniciar)
} else {
  iniciar()
}
