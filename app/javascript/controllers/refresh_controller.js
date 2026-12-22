import { Controller } from "@hotwired/stimulus"

// 操作が終わるまで、画面を一定の間隔で読み直す。
// genkan 自身の更新ではサーバーが一度止まるので、応答があるときだけ読み直す。
export default class extends Controller {
  static values = { interval: { type: Number, default: 2000 } }

  connect() {
    this.schedule()
  }

  disconnect() {
    clearTimeout(this.timer)
  }

  schedule() {
    this.timer = setTimeout(() => this.refresh(), this.intervalValue)
  }

  async refresh() {
    if (await this.serverIsUp()) {
      window.Turbo.visit(window.location.href, { action: "replace" })
    }
    if (this.element.isConnected) this.schedule()
  }

  async serverIsUp() {
    try {
      return (await fetch("/up", { cache: "no-store" })).ok
    } catch {
      return false
    }
  }
}
