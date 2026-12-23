// Localização para bater o ponto (ponto_live.html.heex) e a tela da sede.

// Sempre resolve: com as medidas ou com o motivo de não ter conseguido.
const localizar = () =>
  new Promise((resolve) => {
    if (!navigator.geolocation) return resolve({ error: "unavailable" })

    navigator.geolocation.getCurrentPosition(
      ({ coords: { latitude, longitude, accuracy } }) => resolve({ latitude, longitude, accuracy }),
      ({ code }) => resolve({ error: code === 1 ? "denied" : "unavailable" }),
      { enableHighAccuracy: true, timeout: 20000, maximumAge: 0 }
    )
  })

// Botão que manda o evento data-evento junto com a localização.
export const EnviarLocalizacao = {
  mounted() {
    this.el.addEventListener("click", async () => {
      const rotulo = this.el.textContent
      this.el.disabled = true
      this.el.textContent = "Verificando localização…"
      try {
        await this.pushEvent(this.el.dataset.evento, await localizar())
      } catch {
        // sem conexão: o LiveView reconecta sozinho e a pessoa tenta de novo
      } finally {
        this.el.disabled = false
        this.el.textContent = rotulo
      }
    })
  },
}

// Impede a tela da sede de apagar, onde o navegador permitir.
export const TelaAcesa = {
  mounted() {
    this.manter = () => {
      if (!document.hidden) navigator.wakeLock?.request("screen").catch(() => {})
    }
    document.addEventListener("visibilitychange", this.manter)
    this.manter()
  },

  destroyed() {
    document.removeEventListener("visibilitychange", this.manter)
  },
}
