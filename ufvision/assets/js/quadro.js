// Arrastar cartões no quadro de tarefas (tarefas_live.html.heex).
// O SortableJS move o cartão na hora; o servidor confirma depois. Se ele recusar,
// o cartão volta para onde estava.
import Sortable from "../vendor/sortable"

export const Quadro = {
  mounted() {
    this.sortable = Sortable.create(this.el, {
      group: this.el.dataset.grupo, // só entre as colunas do mesmo setor
      animation: 160,
      filter: ".tarefa--fixa", // de outro setor: não arrasta
      preventOnFilter: false, // ...mas continua clicável
      ghostClass: "tarefa--vaga",
      // No celular, segurar um instante; senão rolar a página arrastaria cartões.
      delay: 180,
      delayOnTouchOnly: true,
      onEnd: ({ item, from, to, oldIndex, newIndex }) => {
        if (from === to && oldIndex === newIndex) return

        const mudanca = {
          id: item.dataset.id,
          status: to.dataset.status,
          before_id: item.nextElementSibling?.dataset.id ?? null,
        }
        this.pushEvent("move", mudanca, ({ ok }) => {
          if (ok) return
          item.remove()
          from.insertBefore(item, from.children[oldIndex] ?? null)
        })
      },
    })
  },

  destroyed() {
    this.sortable.destroy()
  },
}
