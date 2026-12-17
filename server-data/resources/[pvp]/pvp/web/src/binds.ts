import { useSyncExternalStore } from 'react'

/** Ação com tecla (Config.Keys.Binds) e a tecla que o jogador escolheu nas Definições (settings.keys). */
export interface Bind {
  id: string
  label: string
  key: string
}
export interface KeyBindDef {
  id: string
  label: string
  default: string
}

let binds: Bind[] = []
const subs = new Set<() => void>()

export function setBinds(defs: KeyBindDef[] | undefined, keys: Record<string, string> | undefined) {
  binds = (Array.isArray(defs) ? defs : []).map(d => ({ id: d.id, label: d.label, key: keys?.[d.id] ?? d.default }))
  subs.forEach(f => f())
}

export function useBinds() {
  return useSyncExternalStore(f => (subs.add(f), () => subs.delete(f)), () => binds)
}

const NAMES: Record<string, string> = { LEFTALT: 'Alt', LEFTCTRL: 'Ctrl', CAPS: 'Caps', TAB: 'Tab' }
/** Nome curto para mostrar (LEFTALT → Alt). */
export const keyLabel = (key: string) => NAMES[key] ?? key

/** Tecla de uma ação, já no formato para mostrar; a por defeito enquanto o lobby não chegou. */
export const keyOf = (list: Bind[], id: string, fallback: string) => keyLabel(list.find(b => b.id === id)?.key ?? fallback)

/** Tecla carregada (KeyboardEvent.code) no nome usado pelo servidor (Config.Keys.Options), ou null. */
export function keyFromCode(code: string): string | null {
  if (/^Digit\d$/.test(code)) return code.slice(5)
  if (/^Key[A-Z]$/.test(code)) return code.slice(3)
  if (/^F\d{1,2}$/.test(code)) return code
  return ({ Tab: 'TAB', CapsLock: 'CAPS', AltLeft: 'LEFTALT', ControlLeft: 'LEFTCTRL' } as Record<string, string>)[code] ?? null
}
