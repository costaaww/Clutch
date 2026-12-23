// Modo Ruína: o HUD por cima do jogo e o menu da staff (F9), com as cores e as letras do Clutch. O inventário, os stashes,
// as lojas, o banco, o marketplace e os menus (squad, crew, teleporte, NPCs) são ecrãs do ox_inventory; o chat é o do FiveM. O Lua (client/ruin.lua) abre e alimenta cada ecrã; aqui só se desenha e se pedem as
// ações (o servidor valida tudo).
import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { fetchNui, isBrowser, useNuiEvent } from '../hooks/useNui'
import { t } from '../i18n'

export type Progress = { text: string; time: number; key: number }
/** Um colega da squad no HUD: id = o ID do jogador; sem vida/colete quando está longe (o jogo não o tem por perto). */
export type SquadMate = { id: number; name: string; health?: number; armour?: number }
export type StaffPlayer = { id: number; pid: number; name: string; zone: string; money: number; dead: boolean; hidden: boolean }
export type StaffItem = { name: string; label: string; type: string }
export type StaffData = { players: StaffPlayer[]; items: StaffItem[]; noclip: boolean; spectating?: number }

// ------------------------------------------------------------------ ligação ao Lua

/** No browser (npm run dev com ?ruina) as ações vão para a simulação de RuinPreview.tsx em vez do Lua. */
type Mock = (event: string, data: Record<string, unknown>) => unknown
let mock: Mock | null = null
export function setRuinMock(handler: Mock) { mock = handler }

export function call(event: string, data: Record<string, unknown> = {}) {
  return fetchNui(event, data, isBrowser && mock ? mock(event, data) : undefined)
}

/** Imagem de um item: as do ox_inventory (as armas estão em maiúsculas). */
const IMAGE_ALIAS: Record<string, string> = {
  medkit: 'medikit', coke: 'cocaine', at_compensator: 'at_muzzle_flat', at_scope: 'at_scope_medium',
}
const itemImage = (name: string) => {
  const key = name.toLowerCase()
  return `https://cfx-nui-ox_inventory/web/images/${key.startsWith('weapon_') ? key.toUpperCase() : IMAGE_ALIAS[key] ?? key}.webp`
}
const onImageError = (e: { currentTarget: HTMLImageElement }) => { e.currentTarget.style.visibility = 'hidden' }

/** 1500000 → "1 500 000". */
export const points = (n: number) => String(Math.floor(n)).replace(/\B(?=(\d{3})+(?!\d))/g, ' ')
/** 5000 → "$5 000". */
export const money = (n: number) => `$${points(n)}`

// ------------------------------------------------------------------ estado


export function useRuin() {
  const [state, setState] = useState<{ staff: boolean } | null>(null) // não nulo enquanto está no modo
  const [screen, setScreen] = useState<'staff' | null>(null)
  const [progress, setProgress] = useState<Progress | null>(null)
  const [squad, setSquad] = useState<SquadMate[]>([])
  const [staff, setStaff] = useState<StaffData | null>(null)
  const [spectating, setSpectating] = useState<string | null>(null) // a staff está a ver este jogador
  const [stats, setStats] = useState<Stats | null>(null)
  const [kills, setKills] = useState<Kill[]>([])
  const killKey = useRef(0)
  const [zone, setZone] = useState<Zone | null>(null)
  const [dom, setDom] = useState<Domination | null>(null)
  const progressKey = useRef(0)
  useNuiEvent<{ staff?: boolean }>('ruin:start', data => setState({ staff: data?.staff === true }))
  useNuiEvent('ruin:stop', () => {
    setState(null); setScreen(null)
    setStats(null); setKills([]); setZone(null); setDom(null)
    setProgress(null); setSquad([]); setStaff(null); setSpectating(null)
  })
  useNuiEvent('ruin:close', () => setScreen(null))
  useNuiEvent<{ players?: SquadMate[] } | false>('ruin:squad', data =>
    setSquad(data && Array.isArray(data.players) ? data.players.filter(m => m && typeof m.name === 'string') : []))
  useNuiEvent<Stats>('ruin:stats', data => setStats(data ?? null))
  useNuiEvent<(Omit<Zone, 'ends'> & { left: number }) | false>('ruin:zone', data =>
    setZone(data ? { ...data, ends: Date.now() + (Number(data.left) || 0) } : null))
  useNuiEvent<(Omit<Domination, 'next'> & { left?: number }) | false>('ruin:dom', data =>
    setDom(data ? { ...data, next: data.left ? Date.now() + data.left : undefined } : null))
  useNuiEvent<Omit<Kill, 'key'>>('ruin:kill', data => {
    if (!data || typeof data.killer !== 'string' || typeof data.victim !== 'string') return
    const key = ++killKey.current
    setKills(list => [...list.slice(-4), { ...data, key }])
    window.setTimeout(() => setKills(list => list.filter(k => k.key !== key)), 7000)
  })
  useNuiEvent('ruin:staffOpen', () => setScreen('staff'))
  useNuiEvent<StaffData>('ruin:staff', data =>
    setStaff(data && Array.isArray(data.players) ? { ...data, items: Array.isArray(data.items) ? data.items : [] } : null))
  useNuiEvent<{ name?: string } | false>('ruin:staffSpectate', data => setSpectating(data ? data.name ?? '' : null))
  useNuiEvent<{ text: string; time: number } | false>('ruin:progress', data => {
    if (!data) { setProgress(null); return }
    const key = ++progressKey.current
    const time = Math.max(100, Number(data.time) || 0)
    setProgress({ text: data.text, time, key })
    // A barra sai sozinha pouco depois de encher, mesmo que o fim não chegue do Lua.
    window.setTimeout(() => setProgress(p => (p && p.key === key ? null : p)), time + 400)
  })

  const close = useCallback(() => { call('ruin:close') }, [])

  return {
    state, screen, stats, kills, zone, dom, progress, squad, staff, spectating, close,
  }
}
export type RuinView = ReturnType<typeof useRuin>

export type Stats = { health: number; armour: number; streak: number }
/** Zona vermelha ou azul onde estou. ends = Date.now() em que mudam de sítio. */
export type Zone = { kind: 'red' | 'blue'; name: string; ends: number; kills: number; place: number; leader?: { name: string; pid?: number; kills: number } }
/** Dominação ou guerra onde estou. percent: só nas de crews; next = Date.now() do próximo prémio (só para quem domina a solo) ou do fim da guerra. */
export type Domination = { kind: 'crew' | 'war' | 'solo'; name: string; leader?: string; percent?: number; next?: number }
export type Kill = { key: number; killer: string; killerPid?: number; victim: string; victimPid?: number; weapon?: string; head?: boolean; mine?: 'kill' | 'death' }

// ------------------------------------------------------------------ HUD (por cima do jogo)

/** Vida e colete, killfeed, squad e barra de progresso. Os avisos são as notificações do Clutch (App.tsx). */
export function RuinHud({ view }: { view: RuinView }) {
  return (
    <div className="rx-overlay">
      {view.squad.length > 0 && <SquadHud squad={view.squad} />}
      {view.stats && !view.screen && <StatHud stats={view.stats} />}
      {(view.zone || view.dom) && (
        <div className="rx-zones">
          {view.zone && <ZoneHud zone={view.zone} />}
          {view.dom && <DomHud dom={view.dom} />}
        </div>
      )}
      <KillFeed kills={view.kills} />
      {view.spectating !== null && (
        <div className="rx-spec">{t('A ver {0}', view.spectating)} <kbd>Backspace</kbd> {t('para sair')}</div>
      )}
      {view.progress && <ProgressBar key={view.progress.key} progress={view.progress} />}
    </div>
  )
}

const pct = (v?: number) => Math.max(0, Math.min(100, Number(v) || 0))

/** A minha vida, o colete e as mortes seguidas. */
function StatHud({ stats }: { stats: Stats }) {
  const hp = pct(stats.health)
  const armour = pct(stats.armour)
  return (
    <div className="rx-stats">
      {stats.streak > 0 && <div className="rx-streak">{t('{0} seguidas', stats.streak)}</div>}
      <div className={`rx-stat armour ${armour > 0 ? '' : 'none'}`}><i style={{ width: `${armour}%` }} /></div>
      <div className={`rx-stat hp ${hp <= 25 ? 'low' : hp <= 50 ? 'mid' : ''}`}><i style={{ width: `${hp}%` }} /></div>
    </div>
  )
}

function useNow() {
  const [now, setNow] = useState(() => Date.now())
  useEffect(() => {
    const id = window.setInterval(() => setNow(Date.now()), 500)
    return () => window.clearInterval(id)
  }, [])
  return now
}

function DomHud({ dom }: { dom: Domination }) {
  const now = useNow()
  const crews = dom.kind !== 'solo'
  const left = dom.next ? Math.max(0, Math.round((dom.next - now) / 1000)) : null
  return (
    <div className="rx-zone dom">
      <div className="rx-zone-head">
        <b>{t(dom.kind === 'war' ? 'Guerra' : 'Dominação')}: {dom.name}</b>
        <span>{crews ? `${pct(dom.percent)}%` : left !== null ? `${left}s` : ''}</span>
      </div>
      {crews && <div className="rx-zone-bar"><i style={{ width: `${pct(dom.percent)}%` }} /></div>}
      <div className="rx-zone-row"><span>{t('Líder')}</span><b>{dom.leader ?? t('Ninguém')}</b></div>
      {dom.kind === 'war' && left !== null && (
        <div className="rx-zone-row"><span>{t('Fim')}</span><b>{Math.floor(left / 60)}:{String(left % 60).padStart(2, '0')}</b></div>
      )}
    </div>
  )
}

function ZoneHud({ zone }: { zone: Zone }) {
  const now = useNow()
  const left = Math.max(0, Math.round((zone.ends - now) / 1000))
  return (
    <div className={`rx-zone ${zone.kind}`}>
      <div className="rx-zone-head"><b>{t(zone.kind === 'red' ? 'Zona vermelha' : 'Zona azul')}</b><span>{Math.floor(left / 60)}:{String(left % 60).padStart(2, '0')}</span></div>
      <div className="rx-zone-row"><span>{t('Líder')}</span><b>{zone.leader ? `${zone.leader.name} #${zone.leader.pid ?? '?'}` : t('Ninguém')}</b><em>{zone.leader?.kills ?? 0}</em></div>
      <div className="rx-zone-row"><span>{t('Tu')}</span><b>{zone.place > 0 ? `${zone.place}º` : '–'}</b><em>{zone.kills}</em></div>
    </div>
  )
}

function KillFeed({ kills }: { kills: Kill[] }) {
  return (
    <div className="rx-kills">
      {kills.map(k => (
        <div key={k.key} className={`rx-kill${k.mine ? ` ${k.mine}` : ''}`}>
          <b>{k.killer}</b>{k.killerPid !== undefined && <i>#{k.killerPid}</i>}
          {k.weapon ? <img src={itemImage(k.weapon)} onError={onImageError} alt="" draggable={false} /> : <em>×</em>}
          {k.head && <small>HS</small>}
          <span>{k.victim}</span>{k.victimPid !== undefined && <i>#{k.victimPid}</i>}
        </div>
      ))}
    </div>
  )
}

/** A squad (menu J): um cartão por jogador com NOME #ID, a vida e o colete. Fica à
 *  esquerda, abaixo da ajuda do GTA (canto de cima), para não a tapar. */
function SquadHud({ squad }: { squad: SquadMate[] }) {
  return (
    <div className="rx-squad">
      {squad.map(m => {
        const away = m.health === undefined
        return (
          <div key={m.id} className={`rx-squad-card${away ? ' away' : ''}${!away && pct(m.health) <= 0 ? ' dead' : ''}`}>
            <div className="rx-squad-name">{m.name}<small>#{m.id}</small></div>
            <div className="rx-squad-bar hp" title={t('Vida')}><i style={{ width: `${away ? 0 : pct(m.health)}%` }} /></div>
            <div className="rx-squad-bar armour" title={t('Colete')}><i style={{ width: `${away ? 0 : pct(m.armour)}%` }} /></div>
          </div>
        )
      })}
    </div>
  )
}

function ProgressBar({ progress }: { progress: Progress }) {
  const [done, setDone] = useState(false)
  useEffect(() => {
    const id = requestAnimationFrame(() => setDone(true))
    return () => cancelAnimationFrame(id)
  }, [])
  return (
    <div className="rx-progress">
      <div className="rx-progress-fill" style={{ width: done ? '100%' : '0%', transitionDuration: `${progress.time}ms` }} />
      <div className="rx-progress-text">{progress.text}</div>
    </div>
  )
}

export function RuinPanel({ view }: { view: RuinView }) {
  const { screen } = view
  // ESC fecha qualquer ecrã.
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') view.close()
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [view])

  if (screen === 'staff') return <StaffPanel view={view} />
  return null
}

// ------------------------------------------------------------------ menu da staff (F9)

type StaffAction = 'goTo' | 'bring' | 'spectate' | 'heal' | 'revive' | 'points' | 'giveItem' | 'takeItem' | 'inventory' | 'lobby'
type StaffResult = { ok?: boolean; error?: string; message?: string }

function StaffPanel({ view }: { view: RuinView }) {
  const data = view.staff
  const players = useMemo(() => data?.players ?? [], [data])
  const [sel, setSel] = useState<number | null>(null)
  const [search, setSearch] = useState('')
  const [amount, setAmount] = useState(1000)
  const [item, setItem] = useState('')
  const [count, setCount] = useState(1)
  const [status, setStatus] = useState<{ ok: boolean; text: string } | null>(null)
  const [confirmLobby, setConfirmLobby] = useState(false)
  const selected = players.find(p => p.pid === sel) ?? null
  const items = data?.items ?? []
  useEffect(() => { if (!item && items.length) setItem(items[0].name) }, [items, item])
  useEffect(() => { setConfirmLobby(false) }, [sel])

  const q = search.trim().toLowerCase().replace('#', '')
  const list = players.filter(p => !q || p.name.toLowerCase().includes(q) || String(p.pid).startsWith(q))

  const act = (action: StaffAction, extra: Record<string, unknown> = {}) => {
    if (!selected) return
    call('ruin:staff:action', { action, pid: selected.pid, ...extra }).then(res => {
      const r = res as StaffResult | undefined
      if (r) setStatus({ ok: !!r.ok, text: r.ok ? r.message ?? t('Feito.') : r.error ?? t('Algo de errado aconteceu') })
    })
  }

  return (
    <div className="rx rx-staff" onContextMenu={e => e.preventDefault()}>
      <div className="rx-staff-box">
        <div className="rx-staff-head">
          <div>
            <small>{t('Ruína')}</small>
            <h2>{t('Menu da staff')}</h2>
          </div>
          <div className="rx-staff-tools">
            <button className={data?.noclip ? 'on' : ''} onClick={() => call('ruin:staff:noclip')}>{t('Noclip')} {data?.noclip ? t('ligado') : t('desligado')}</button>
            <button onClick={() => call('ruin:staff:tpm')}>{t('Ir para o ponto do mapa')}</button>
            <button onClick={() => call('ruin:staff:refresh')}>{t('Atualizar')}</button>
            <button onClick={view.close}>{t('Fechar')} <kbd>ESC</kbd></button>
          </div>
        </div>

        <div className="rx-staff-body">
          <div className="rx-staff-list">
            <input className="rx-search" placeholder={t('Procurar por nome ou ID...')} value={search} onChange={e => setSearch(e.target.value)} />
            <div className="rx-staff-rows">
              <table className="rx-table">
                <thead><tr><th>ID</th><th>{t('Nome')}</th><th>{t('Zona')}</th><th>{t('Dinheiro')}</th></tr></thead>
                <tbody>
                  {list.map(p => (
                    <tr key={p.pid} className={`rx-row ${sel === p.pid ? 'selected' : ''}`} onClick={() => { setSel(p.pid); setStatus(null) }}>
                      <td>#{p.pid}</td>
                      <td>{p.name}{p.dead && <span className="rx-staff-flag dead">{t('morto')}</span>}{p.hidden && <span className="rx-staff-flag">{t('escondido')}</span>}</td>
                      <td>{t(p.zone)}</td>
                      <td>{money(p.money)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
              {!list.length && <div className="rx-empty">{t('Ninguém na Ruína.')}</div>}
            </div>
          </div>

          <div className="rx-staff-side">
            {!selected ? (
              <div className="rx-empty">{t('Escolhe um jogador da lista.')}</div>
            ) : (
              <>
                <div className="rx-staff-who">
                  <strong>{selected.name}</strong> <small>#{selected.pid}</small>
                  <span>{t(selected.zone)} · {money(selected.money)}{selected.dead ? ` · ${t('morto')}` : ''}</span>
                </div>
                <div className="rx-staff-grid">
                  <button onClick={() => act('goTo')}>{t('Ir ter')}</button>
                  <button onClick={() => act('bring')}>{t('Trazer')}</button>
                  <button onClick={() => act('spectate')}>{t('Ver (spectate)')}</button>
                  <button onClick={() => act('heal')}>{t('Curar')}</button>
                  <button onClick={() => act('revive')} disabled={!selected.dead}>{t('Reviver')}</button>
                  <button onClick={() => act('inventory')}>{t('Ver inventário')}</button>
                </div>

                <div className="rx-staff-field">
                  <span>{t('Dinheiro')}</span>
                  <input type="number" min={1} value={amount} onChange={e => setAmount(Math.max(1, Math.floor(Number(e.target.value)) || 1))} />
                  <button className="ok" onClick={() => act('points', { value: amount })}>{t('Dar')}</button>
                  <button className="danger" onClick={() => act('points', { value: -amount })}>{t('Tirar')}</button>
                </div>
                <div className="rx-staff-field">
                  <span>{t('Item')}</span>
                  <select value={item} onChange={e => setItem(e.target.value)}>
                    {items.map(i => <option key={i.name} value={i.name}>{i.label} ({t(i.type === 'weapon' ? 'arma' : i.type)})</option>)}
                  </select>
                  <input type="number" min={1} max={1000} value={count} onChange={e => setCount(Math.max(1, Math.min(1000, Math.floor(Number(e.target.value)) || 1)))} />
                  <button className="ok" onClick={() => act('giveItem', { item, count })}>{t('Dar')}</button>
                  <button className="danger" onClick={() => act('takeItem', { item, count })}>{t('Tirar')}</button>
                </div>

                <div className="rx-staff-lobby">
                  {!confirmLobby
                    ? <button className="danger" onClick={() => setConfirmLobby(true)}>{t('Mandar para o lobby')}</button>
                    : (
                      <>
                        <span>{t('Tirar {0} da Ruína?', selected.name)}</span>
                        <button className="danger" onClick={() => { setConfirmLobby(false); act('lobby') }}>{t('Sim, mandar')}</button>
                        <button onClick={() => setConfirmLobby(false)}>{t('Cancelar')}</button>
                      </>
                    )}
                </div>

                {status && <div className={`rx-staff-status ${status.ok ? 'ok' : 'err'}`}>{status.text}</div>}

              </>
            )}
          </div>
        </div>
      </div>
    </div>
  )
}
