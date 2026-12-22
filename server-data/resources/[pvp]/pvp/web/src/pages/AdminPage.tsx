import { formatNumber, getLanguage, t } from '../i18n'
import { useCallback, useEffect, useState, type ReactNode } from 'react'
import type { KillFeed, PlayerStatus, Result, TournamentRules } from '../types'
import { AdminStore } from './AdminStore'
import { AdminRestart } from './AdminRestart'
import { weaponImage } from '../components/BuyMenu'
import { tournamentRoundLabel } from '../components/TournamentMenu'
import { useNow } from '../hooks/useNow'

interface AdminPlayer { id: number; pid: number; name: string; status: PlayerStatus; match?: number; admin?: boolean }
interface AdminMatchPlayer { id: number; pid?: number; name: string; side: 'attackers' | 'defenders'; kills: number; deaths: number; left?: boolean }
interface AdminMatch {
  id: number; mode: string; map: string; round: number; phase: string
  score: { attackers: number; defenders: number }; players: AdminMatchPlayer[]; spectators: number
}
interface AdminBan {
  id: number; pid: number; name: string; reason: string; by: string
  created: number; expires?: number; remaining?: number
  status: 'active' | 'expired' | 'revoked'; unbannedAt?: number; unbannedBy?: string
  idCount?: number; alts?: number
}
interface AdminReport {
  id: number; kind: 'player' | 'anticheat'; reason: string; details: string; match?: string
  status: 'open' | 'closed'; created: number; handledAt?: number; handledBy?: string; banned?: boolean; clip?: boolean
  target: { pid: number; name: string }; reporter?: { pid: number; name: string }
}
interface AdminData extends Result {
  players?: AdminPlayer[]; matches?: AdminMatch[]; bans?: AdminBan[]; reports?: AdminReport[]; openReports?: number
}
type Side = 'reports' | 'bans' | 'ban' | 'warn'

const list = <T,>(v: T[] | undefined): T[] => (Array.isArray(v) ? v : [])
const has = (text: string | number | undefined, q: string) => String(text ?? '').toLowerCase().includes(q)

const DURATIONS = [
  { hours: 1, label: '1 hora' },
  { hours: 24, label: '1 dia' },
  { hours: 168, label: '7 dias' },
  { hours: 720, label: '30 dias' },
  { hours: 0, label: 'Permanente' },
]
const STATUS: Record<PlayerStatus, string> = { available: 'Disponível', searching: 'Na fila', in_match: 'Em partida' }
const PHASE: Record<string, string> = { buy: 'Compra', live: 'Combate', end: 'Fim de ronda' }
const BAN_STATUS = { active: 'Ativo', expired: 'Expirado', revoked: 'Desbanido' }

function duration(seconds: number) {
  if (seconds < 3600) return `${Math.max(1, Math.round(seconds / 60))} min`
  if (seconds < 86400) return `${Math.round(seconds / 3600)} h`
  const d = Math.floor(seconds / 86400), h = Math.round((seconds % 86400) / 3600)
  return h ? `${d} d ${h} h` : `${d} d`
}
const date = (s?: number) =>
  s ? new Date(s * 1000).toLocaleString(getLanguage() === 'en' ? 'en-GB' : 'pt-PT', { dateStyle: 'short', timeStyle: 'short' }) : '—'

function Search({ value, onChange, placeholder }: { value: string; onChange: (v: string) => void; placeholder: string }) {
  return (
    <div className="adm-search">
      <input value={value} maxLength={40} placeholder={t(placeholder)} onChange={e => onChange(e.target.value)} />
      {value && <button onClick={() => onChange('')}>×</button>}
    </div>
  )
}

function Field({ label, children }: { label: string; children: ReactNode }) {
  return <div className="adm-field"><span>{t(label)}</span><div>{children}</div></div>
}

interface ClipFrame { t: number; img: string }

/** Clip de um report do anti-batota: frames do ecrã do jogador (t = ms antes do report), tocados no ritmo real. */
function ClipViewer({ frames, onClose }: { frames: ClipFrame[]; onClose: () => void }) {
  const [i, setI] = useState(0)
  const [playing, setPlaying] = useState(true)
  useEffect(() => {
    if (!playing || !frames.length) return
    const next = (i + 1) % frames.length
    const gap = next === 0 ? 800 : Math.min(1000, Math.max(60, frames[next].t - frames[i].t))
    const timer = setTimeout(() => setI(next), gap)
    return () => clearTimeout(timer)
  }, [i, playing, frames])
  const f = frames[i]
  return (
    <div className="modal-backdrop" onMouseDown={onClose}>
      <div className="modal adm-clip" onMouseDown={e => e.stopPropagation()}>
        <div className="adm-clip-head">
          <b>{t('Clip do report')}</b>
          <span>{f ? `${(f.t / 1000).toFixed(1)} s` : ''}</span>
          <button className="btn ghost small" onClick={onClose}>×</button>
        </div>
        {f && <img src={f.img} alt="" />}
        <div className="adm-clip-bar">
          <button className="btn small" onClick={() => setPlaying(p => !p)}>{t(playing ? 'Pausa' : 'Reproduzir')}</button>
          <input type="range" min={0} max={Math.max(0, frames.length - 1)} value={i}
            onChange={e => { setPlaying(false); setI(Number(e.target.value)) }} />
          <small>{i + 1}/{frames.length}</small>
        </div>
      </div>
    </div>
  )
}

/** Aba Admin. Só aparece quando o servidor diz que o jogador é admin; o servidor volta a verificar cada ação. */
export function AdminPage({ run, full }: { run: (event: string, data?: object) => Promise<Result>; full: boolean }) {
  const [page, setPage] = useState<'mod' | 'store' | 'restart'>('mod')
  if (!full) return <div className="adm-wrap"><Moderation run={run} /></div> // moderador: só a Moderação (a Loja é só admin)
  const tabs = (
    <div className="adm-tabs adm-pages">
      <button className={page === 'mod' ? 'active' : ''} onClick={() => setPage('mod')}>{t('Moderação')}</button>
      <button className={page === 'store' ? 'active' : ''} onClick={() => setPage('store')}>{t('Loja')}</button>
      <button className={page === 'restart' ? 'active' : ''} onClick={() => setPage('restart')}>{t('Restart')}</button>
    </div>
  )
  if (page === 'store') return <div className="adm-wrap">{tabs}<AdminStore run={run} /></div>
  if (page === 'restart') return <div className="adm-wrap">{tabs}<AdminRestart run={run} /></div>
  return <div className="adm-wrap">{tabs}<Moderation run={run} /></div>
}

function Moderation({ run }: { run: (event: string, data?: object) => Promise<Result> }) {
  const [data, setData] = useState<AdminData | null>(null)
  const [confirm, setConfirm] = useState<string | null>(null)
  const [side, setSide] = useState<Side>('reports')
  const [warning, setWarning] = useState('')
  const [open, setOpen] = useState<string | null>(null)
  const [qPlayers, setQPlayers] = useState('')
  const [qMatches, setQMatches] = useState('')
  const [qBans, setQBans] = useState('')
  const [qReports, setQReports] = useState('')
  const [pid, setPid] = useState('')
  const [reason, setReason] = useState('')
  const [hours, setHours] = useState(24)
  const [clip, setClip] = useState<ClipFrame[] | null>(null)

  // Bans e reports pesquisam na base de dados; jogadores e partidas filtram aqui.
  const load = useCallback(async () => {
    const res = (await run('admin:get', { bans: qBans, reports: qReports })) as AdminData
    if (res.ok) setData(res)
  }, [run, qBans, qReports])

  useEffect(() => {
    const first = setTimeout(load, 300)
    const timer = setInterval(load, 5000)
    return () => { clearTimeout(first); clearInterval(timer) }
  }, [load])

  /** Ações que não se desfazem pedem um segundo clique. */
  const act = async (key: string, event: string, payload: object) => {
    if (confirm !== key) return setConfirm(key)
    setConfirm(null)
    const res = await run(event, payload)
    if (res.ok) load()
    return res
  }

  const ban = async () => {
    const res = await act('ban', 'admin:ban', { pid: Number(pid), reason, hours })
    if (res?.ok) { setPid(''); setReason(''); setSide('bans') }
  }

  const sendWarning = async () => {
    const res = await act('warn', 'admin:warn', { text: warning })
    if (res?.ok) setWarning('')
  }

  const prefillBan = (targetPid: number, why = '') => {
    setPid(String(targetPid))
    setReason(why)
    setSide('ban')
  }

  const toggle = (key: string) => setOpen(o => (o === key ? null : key))

  const showClip = async (id: number) => {
    const res = (await run('admin:clip', { id })) as Result & { frames?: ClipFrame[] }
    if (res.ok && Array.isArray(res.frames) && res.frames.length) setClip(res.frames)
  }

  const qp = qPlayers.trim().toLowerCase()
  const players = list(data?.players).filter(p => !qp || has(p.name, qp) || has(p.pid, qp))
  const qm = qMatches.trim().toLowerCase()
  const matches = list(data?.matches).filter(m =>
    !qm || has(m.id, qm) || has(m.mode, qm) || has(t(m.map), qm) || list(m.players).some(p => has(p.name, qm) || has(p.pid, qm)))
  const bans = list(data?.bans)
  const reports = list(data?.reports)
  const openReports = data?.openReports ?? 0

  return (
    <div className="adm">
      <section className="panel adm-col">
        <div className="panel-head">
          <h3>{t('Jogadores online')} <span className="adm-count">{list(data?.players).length}</span></h3>
          <button className="btn ghost small" onClick={() => run('admin:leaveLobby')}>{t('Sair do lobby')}</button>
        </div>
        <p className="adm-hint">{t('Fora do lobby, escreve lobby na consola (F8) para voltar.')}</p>
        <Search value={qPlayers} onChange={setQPlayers} placeholder="Pesquisar por nome ou ID" />
        <div className="adm-list">
          {!players.length && <p className="adm-empty">{t('Sem resultados.')}</p>}
          {players.map(p => (
            <div key={p.id} className="adm-row">
              <span className="adm-pid">#{p.pid}</span>
              <div className="adm-main">
                <div className="adm-name">{p.name} {p.admin && <span className="tag accent">{t('Admin')}</span>}</div>
                <div className="adm-sub">{t(STATUS[p.status] ?? p.status)}{p.match ? ` · ${t('Partida')} ${p.match}` : ''}</div>
              </div>
              {!p.admin && (
                <div className="adm-actions">
                  <button className="btn ghost small" onClick={() => prefillBan(p.pid)}>{t('Banir')}</button>
                  <button className={`btn small ${confirm === `kick:${p.pid}` ? '' : 'ghost'}`}
                    onClick={() => act(`kick:${p.pid}`, 'admin:kick', { pid: p.pid, reason: t('Expulso por um administrador') })}>
                    {confirm === `kick:${p.pid}` ? t('Confirmar') : t('Expulsar')}
                  </button>
                </div>
              )}
            </div>
          ))}
        </div>
      </section>

      <section className="panel adm-col">
        <div className="panel-head"><h3>{t('Partidas a decorrer')} <span className="adm-count">{list(data?.matches).length}</span></h3></div>
        <Search value={qMatches} onChange={setQMatches} placeholder="Pesquisar por jogador, ID, modo ou mapa" />
        <div className="adm-list">
          {!matches.length && <p className="adm-empty">{t(qm ? 'Sem resultados.' : 'Nenhuma partida a decorrer.')}</p>}
          {matches.map(m => (
            <div key={m.id} className="adm-match">
              <div className="adm-match-head">
                <div>
                  <div className="adm-name">{m.mode} · {t(m.map)}</div>
                  <div className="adm-sub">{t('Partida')} {m.id} · {t('Ronda')} {m.round} · {t(PHASE[m.phase] ?? m.phase)}{m.spectators ? ` · ${m.spectators} ${t('a assistir')}` : ''}</div>
                </div>
                <div className="adm-score"><span>{m.score.attackers}</span>:<span>{m.score.defenders}</span></div>
              </div>
              <div className="adm-teams">
                {(['attackers', 'defenders'] as const).map(s => (
                  <div key={s}>
                    <div className="adm-side">{t(s === 'attackers' ? 'Atacantes' : 'Defensores')}</div>
                    {list(m.players).filter(p => p.side === s).map(p => (
                      <div key={p.id} className={`adm-mp ${p.left ? 'left' : ''} ${qm && (has(p.name, qm) || has(p.pid, qm)) ? 'hit' : ''}`}>
                        <span>{p.name}{p.pid ? <small> #{p.pid}</small> : null}</span><span>{p.kills}/{p.deaths}</span>
                      </div>
                    ))}
                  </div>
                ))}
              </div>
              <div className="adm-actions">
                <button className="btn ghost small" onClick={() => run('admin:spectate', { id: m.id })}>{t('Assistir')}</button>
                <button className={`btn small ${confirm === `end:${m.id}` ? '' : 'ghost'}`} onClick={() => act(`end:${m.id}`, 'admin:endMatch', { id: m.id })}>
                  {confirm === `end:${m.id}` ? t('Confirmar') : t('Terminar')}
                </button>
              </div>
            </div>
          ))}
        </div>
      </section>

      <section className="panel adm-col">
        <div className="adm-tabs">
          <button className={side === 'reports' ? 'active' : ''} onClick={() => setSide('reports')}>
            {t('Reports')} {openReports > 0 && <span className="adm-badge">{openReports}</span>}
          </button>
          <button className={side === 'bans' ? 'active' : ''} onClick={() => setSide('bans')}>{t('Bans')}</button>
          <button className={side === 'ban' ? 'active' : ''} onClick={() => setSide('ban')}>{t('Banir jogador')}</button>
          <button className={side === 'warn' ? 'active' : ''} onClick={() => setSide('warn')}>{t('Aviso')}</button>
        </div>

        {side === 'reports' && (
          <>
            <Search value={qReports} onChange={setQReports} placeholder="Pesquisar por jogador, ID, motivo ou detalhes" />
            <div className="adm-list">
              {!reports.length && <p className="adm-empty">{t(qReports ? 'Sem resultados.' : 'Nenhum report.')}</p>}
              {reports.map(r => (
                <div key={r.id} className={`adm-item ${r.status === 'closed' ? 'done' : ''} ${open === `r${r.id}` ? 'open' : ''}`}>
                  <button className="adm-item-head" onClick={() => toggle(`r${r.id}`)}>
                    <span className={`adm-dot ${r.status}`} />
                    <div className="adm-main">
                      <div className="adm-name">
                        {r.target.name} <small className="adm-pid">#{r.target.pid}</small>
                        {r.kind === 'anticheat' && <span className="tag accent">{t('Anti-batota')}</span>}
                        {r.clip && <span className="tag">{t('Clip')}</span>}
                        {r.banned && <span className="tag">{t('Banido')}</span>}
                      </div>
                      <div className="adm-sub">{t(r.reason)} · {date(r.created)}</div>
                    </div>
                  </button>
                  {open === `r${r.id}` && (
                    <div className="adm-detail">
                      <Field label="Reportado">{r.target.name} (#{r.target.pid})</Field>
                      <Field label="Por">{r.reporter ? `${r.reporter.name} (#${r.reporter.pid})` : t('Sistema anti-batota')}</Field>
                      <Field label="Motivo">{t(r.reason)}</Field>
                      <Field label="Detalhes"><span className="adm-pre">{r.details || '—'}</span></Field>
                      <Field label="Partida">{r.match ?? '—'}</Field>
                      <Field label="Data">{date(r.created)}</Field>
                      <Field label="Estado">
                        {r.status === 'open' ? t('Aberto') : `${t('Resolvido')} · ${r.handledBy ?? '—'} · ${date(r.handledAt)}`}
                      </Field>
                      <div className="adm-actions">
                        {r.clip && <button className="btn small" onClick={() => showClip(r.id)}>{t('Ver clip')}</button>}
                        {!r.banned && <button className="btn ghost small" onClick={() => prefillBan(r.target.pid, t(r.reason))}>{t('Banir')}</button>}
                        {r.status === 'open' && (
                          <button className={`btn small ${confirm === `close:${r.id}` ? '' : 'ghost'}`} onClick={() => act(`close:${r.id}`, 'admin:closeReport', { id: r.id })}>
                            {confirm === `close:${r.id}` ? t('Confirmar') : t('Resolver')}
                          </button>
                        )}
                      </div>
                    </div>
                  )}
                </div>
              ))}
            </div>
          </>
        )}

        {side === 'bans' && (
          <>
            <Search value={qBans} onChange={setQBans} placeholder="Pesquisar por Ban ID, jogador, ID, motivo ou staff" />
            <div className="adm-list">
              {!bans.length && <p className="adm-empty">{t(qBans ? 'Sem resultados.' : 'Nenhum ban.')}</p>}
              {bans.map(b => (
                <div key={b.id} className={`adm-item ${b.status !== 'active' ? 'done' : ''} ${open === `b${b.id}` ? 'open' : ''}`}>
                  <button className="adm-item-head" onClick={() => toggle(`b${b.id}`)}>
                    <span className={`adm-dot ${b.status}`} />
                    <div className="adm-main">
                      <div className="adm-name"><span className="adm-banid">{t('Ban')} #{b.id}</span> {b.name} <small className="adm-pid">#{b.pid}</small></div>
                      <div className="adm-sub">
                        {b.reason} · {b.status === 'active'
                          ? (b.expires ? `${t('termina em')} ${duration(b.remaining ?? 0)}` : t('Permanente'))
                          : t(BAN_STATUS[b.status])}
                      </div>
                    </div>
                  </button>
                  {open === `b${b.id}` && (
                    <div className="adm-detail">
                      <Field label="Ban ID">#{b.id}</Field>
                      <Field label="Jogador">{b.name} (#{b.pid})</Field>
                      <Field label="Motivo">{b.reason}</Field>
                      <Field label="Data">{date(b.created)}</Field>
                      <Field label="Duração">{b.expires ? duration(b.expires - b.created) : t('Permanente')}</Field>
                      <Field label="Termina">{b.expires ? date(b.expires) : t('Nunca')}</Field>
                      <Field label="Tempo restante">
                        {b.status !== 'active' ? '—' : b.expires ? duration(b.remaining ?? 0) : t('Permanente')}
                      </Field>
                      <Field label="Staff">{b.by}</Field>
                      <Field label="Identificadores">{t('{0} bloqueados (licenças, contas, IP e HWID)', b.idCount ?? 0)}</Field>
                      <Field label="Outras contas">{b.alts ? t('{0} com identificadores em comum', b.alts) : '—'}</Field>
                      <Field label="Estado">
                        {t(BAN_STATUS[b.status])}{b.status === 'revoked' ? ` · ${b.unbannedBy ?? '—'} · ${date(b.unbannedAt)}` : ''}
                      </Field>
                      {b.status === 'active' && (
                        <div className="adm-actions">
                          <button className={`btn small ${confirm === `unban:${b.id}` ? '' : 'ghost'}`} onClick={() => act(`unban:${b.id}`, 'admin:unban', { pid: b.pid })}>
                            {confirm === `unban:${b.id}` ? t('Confirmar') : t('Desbanir')}
                          </button>
                        </div>
                      )}
                    </div>
                  )}
                </div>
              ))}
            </div>
          </>
        )}

        {side === 'ban' && (
          <div className="adm-form">
            <label className="report-field">
              <span>{t('ID fixo')}</span>
              <input value={pid} inputMode="numeric" placeholder="123" onChange={e => setPid(e.target.value.replace(/\D/g, ''))} />
            </label>
            <label className="report-field">
              <span>{t('Motivo')}</span>
              <input value={reason} maxLength={120} onChange={e => setReason(e.target.value)} />
            </label>
            <div className="report-field">
              <span>{t('Duração')}</span>
              <div className="report-reasons">
                {DURATIONS.map(d => (
                  <button key={d.hours} className={`chip ${hours === d.hours ? 'active' : ''}`} onClick={() => setHours(d.hours)}>{t(d.label)}</button>
                ))}
              </div>
            </div>
            <p className="adm-hint">{t('Banir resolve os reports abertos contra o jogador.')}</p>
            <button className={`btn ${confirm === 'ban' ? '' : 'ghost'}`} disabled={!pid} onClick={ban}>
              {confirm === 'ban' ? t('Confirmar ban') : t('Banir')}
            </button>
          </div>
        )}

        {side === 'warn' && (
          <div className="adm-form">
            <label className="report-field">
              <span>{t('Mensagem')}</span>
              <textarea value={warning} maxLength={200} rows={3} onChange={e => setWarning(e.target.value)} />
            </label>
            <p className="adm-hint">{t('Aparece no topo do ecrã de todos os jogadores ligados, no lobby e nas partidas. Também dá com /aviso <mensagem>.')}</p>
            <button className={`btn ${confirm === 'warn' ? '' : 'ghost'}`} disabled={!warning.trim()} onClick={sendWarning}>
              {confirm === 'warn' ? t('Confirmar envio') : t('Enviar aviso')}
            </button>
          </div>
        )}
      </section>
      {clip && <ClipViewer frames={clip} onClose={() => setClip(null)} />}
    </div>
  )
}

type SpecSide = 'attackers' | 'defenders'
export interface SpectateView {
  state: {
    round: number; score: { attackers: number; defenders: number }
    teams: Record<SpecSide, { id: number; name: string; alive: boolean; left?: boolean; kills: number; deaths: number }[]>
    /** Partida de torneio: nome da equipa de cada lado. */
    labels?: Partial<Record<SpecSide, string>> | false
    tournament?: boolean
    /** Partida do torneio: ronda, prolongamento, .50 e matchpoint (shared/tournament_rules.lua). */
    rules?: TournamentRules | false
  }
  target?: string
  targetSide?: SpecSide | false
  /** Câmara livre (F). */
  free?: boolean
  /** Mostrar as teclas (H esconde). */
  keys?: boolean
}

/** Vida, colete, munição e arma na mão do jogador observado. */
export interface AdminSpectateHud { hp: number; armour: number; clip?: number; reserve?: number; weapon?: string }

/** Barra do modo espectador do admin (sem foco da NUI: as teclas são lidas no Lua). */
export function AdminSpectate({ view, hud, kills = [], closing = 0 }: { view: SpectateView; hud?: AdminSpectateHud | null; kills?: KillFeed[]; closing?: number }) {
  const now = useNow(closing > 0, 500)
  const { state } = view
  const labels = state.labels || {}
  const sideName = (side: SpecSide) => labels[side] || t(side === 'attackers' ? 'Atacantes' : 'Defensores')
  const tour = state.tournament === true && !!state.labels
  const showKeys = view.keys !== false
  const rules = state.rules || undefined
  const mpSides = rules ? (['attackers', 'defenders'] as const).filter(s => rules.matchpoint[s]) : []
  // As teclas (canto inferior esquerdo) e a barra do jogador seguido (em baixo, ao centro) ficam fora do .adm-spec:
  // o transform dele faria o position: fixed contar a partir dele.
  return (
    <>
    <div className={`adm-spec ${tour ? 'tour' : ''}`}>
      <div className="adm-spec-score">
        <span className="adm-spec-team atk">{sideName('attackers')}</span><b>{formatNumber(state.score.attackers)}</b>
        <small>{rules ? tournamentRoundLabel(state.round, rules) : <>{t('Ronda')} {state.round}</>}</small>
        <b>{formatNumber(state.score.defenders)}</b><span className="adm-spec-team def">{sideName('defenders')}</span>
      </div>
      {rules && (rules.pistol || mpSides.length > 0) && (
        <div className="adm-spec-tags">
          {rules.pistol && <span className="hud-tour-tag pistol">{t('Só .50')}</span>}
          {mpSides.map(s => (
            <span key={s} className={`hud-tour-tag mp ${s === 'attackers' ? 'atk' : 'def'}`}>{t('MATCHPOINT')} · {sideName(s)}</span>
          ))}
        </div>
      )}
      <div className="adm-spec-target">
        {view.free ? t('Câmara livre')
          : view.target ? <>{t('A seguir')}: {view.target}{view.targetSide && <small> · {sideName(view.targetSide)}</small>}</>
          : t('À espera de jogadores vivos…')}
      </div>
    </div>
      {showKeys && (
        <div className="adm-spec-keypad">
          {view.free ? <>
            <span><kbd>W A S D</kbd> {t('andar')} · {t('rato olhar')}</span>
            <span><kbd>Espaço</kbd> / <kbd>Ctrl</kbd> {t('subir / descer')}</span>
            <span><kbd>Shift</kbd> {t('rápido')} · <kbd>Alt</kbd> {t('devagar')}</span>
            <span><kbd>F</kbd> / <kbd>Q</kbd> <kbd>E</kbd> {t('seguir um jogador')}</span>
          </> : <>
            <span><kbd>Q</kbd> <kbd>E</kbd> {t('jogador anterior / seguinte')}</span>
            <span>{t('rato rodar câmara')} · {t('roda zoom')}</span>
            <span><kbd>F</kbd> {t('câmara livre')}</span>
          </>}
          <span><kbd>H</kbd> {t('esconder teclas')} · <kbd>Backspace</kbd> {t('sair')}</span>
          <span className="adm-spec-mute">{t('microfone desligado')}</span>
        </div>
      )}
      {/* Kill feed da partida (o mesmo dos jogadores) e o aviso "Zona a fechar". */}
      {kills.length > 0 && (
        <div className="killfeed adm-spec-feed">
          {kills.map(k => (
            <div key={k.key} className="kill">
              {k.killer && <span className={`kill-name ${k.killerSide}`}>{k.killer}</span>}
              <span className="kill-weapon">{k.weapon ? t(k.weapon) : '☠'}{k.headshot && ' ⊕'}</span>
              <span className={`kill-name ${k.victimSide}`}>{k.victim}</span>
            </div>
          ))}
        </div>
      )}
      {closing > 0 && now - closing < 4000 && (
        <div className="hud-alerts adm-spec-zone" key={closing}>
          <div className="zone-closing"><b>{t('Zona a fechar')}</b></div>
        </div>
      )}
      {!view.free && view.target && hud && (
        <div className="adm-spec-hud">
          <span title={t('Vida')}><small>{t('Vida')}</small><b className="mono">{hud.hp}</b></span>
          <span title={t('Colete')}><small>{t('Colete')}</small><b className="mono">{hud.armour}</b></span>
          {hud.weapon && <img className="adm-spec-weapon" src={weaponImage(hud.weapon)} alt="" draggable={false} />}
          {hud.clip !== undefined && <span><b className="mono">{hud.clip}</b><small className="mono">/ {hud.reserve ?? 0}</small></span>}
        </div>
      )}
    </>
  )
}
