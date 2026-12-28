import { Controller } from "@hotwired/stimulus"

// 操作が終わるまで、画面を一定の間隔で読み直す。
// genkan 自身の更新ではサーバーが一度止まるので、応答があるときだけ読み直す。
// Turbo は新しい移動を始めると前の移動を取り消すので、何も進んでいないときだけ読み直す。
export default class extends Controller {
  static values = { interval: { type: Number, default: 2000 } }

  connect() {
    this.schedule()
  }

  disconnect() {
    clearTimeout(this.timer)
    this.timer = null
  }

  schedule() {
    this.timer = setTimeout(() => this.refresh(), this.intervalValue)
  }

  async refresh() {
    const timer = this.timer
    const ready = this.isIdle() && await this.serverIsUp()

    // 応答を待つ間に外れていたら、続けない
    if (timer === this.timer) {
      if (ready && this.isIdle()) window.Turbo.visit(window.location.href, { action: "replace" })
      this.schedule()
    }
  }

  // 前の読み直しも、利用者が始めた移動やフォームの送信も、進んでいない
  isIdle() {
    return !window.Turbo.navigator.currentVisit && !document.querySelector("form[aria-busy]")
  }

  async serverIsUp() {
    try {
      return (await fetch("/up", { cache: "no-store" })).ok
    } catch {
      return false
    }
  }
}
