import { t } from '../i18n'
import { useEffect, useRef, useState } from 'react'
import { DailyChallenges } from '../components/DailyChallenges'
import { PartyChat } from '../components/PartyChat'
import { PartyPanel } from '../components/PartyPanel'
import { formatClock, useNow } from '../hooks/useNow'
import type { ChatMessage, Counts, Mode, Party, Result } from '../types'
import { TOURNAMENT_MODE, TournamentQueuePanel, useTournament } from '../components/TournamentQueue'

interface Props {
  modes: Mode[]
  party: Party
  counts: Counts
  selfId: number
  messages: ChatMessage[]
  onInvite: () => void
  run: (event: string, data?: object) => Promise<Result>
  /** Staff: vê o modo Ruína (mundo aberto, sem fila). O servidor verifica outra vez ao entrar. */
  staff?: boolean
}

export function PlayPage({ modes: baseModes, party, counts, selfId, messages, onInvite, run, staff }: Props) {
  const [modeId, setModeId] = useState(() => (baseModes.find(m => m.teamSize >= party.members.length) ?? baseModes[0]).id)
  // Modo "Torneio": aparece enquanto há um torneio aberto (só as equipas inscritas conseguem entrar na fila).
  const tourPoll = modeId === TOURNAMENT_MODE.id || party.queue?.mode === TOURNAMENT_MODE.id
  const { info: tour, at: tourAt } = useTournament(run, tourPoll)
  const modes = tour ? [...baseModes, TOURNAMENT_MODE] : baseModes
  const [picking, setPicking] = useState(false)
  const pickRef = useRef<HTMLDivElement>(null)

  // Fecha a lista de modos ao clicar fora.
  useEffect(() => {
    if (!picking) return
    const close = (e: MouseEvent) => { if (!pickRef.current?.contains(e.target as Node)) setPicking(false) }
    window.addEventListener('mousedown', close)
    return () => window.removeEventListener('mousedown', close)
  }, [picking])

  const [busy, setBusy] = useState(false)

  const queue = party.queue
  const now = useNow(!!queue || tourPoll, 1000)

  // Durante a procura, a seleção mostrada é a da fila (pode ter sido o líder a escolher).
  const activeModeId = queue?.mode ?? modeId
  const mode = modes.find(m => m.id === activeModeId) ?? modes[0]
  const searchingCount = counts[mode.id] ?? 0
  const isTour = mode.id === TOURNAMENT_MODE.id

  const isLeader = party.leader === selfId
  const tooBig = party.members.length > mode.teamSize

  const act = async (event: string, data?: object) => {
    setBusy(true)
    await run(event, data)
    setBusy(false)
  }

  return (
    <div className="play">
      <div className="play-left">
        <PartyPanel party={party} selfId={selfId} onInvite={onInvite} run={run} />
        <PartyChat messages={messages} party={party} selfId={selfId} run={run} />
      </div>

      <div className="play-right">
        <DailyChallenges run={run} />
        <div className="play-cta">
          {tooBig && !queue && (
            <div className="warn">{t('O teu grupo tem {0} jogadores; {1} permite {2}.', party.members.length, mode.label, mode.teamSize)}</div>
          )}

          {staff && !queue && (
            <button className="ruin-entry" disabled={busy} onClick={() => act('ruin:enter')}>
              <span className="ruin-entry-text">
                <small>{t('Modo novo')} · {t('só staff')}</small>
                <span className="mode-label">{t('Ruína')}</span>
                <span className="ruin-entry-desc">{t('Mundo aberto com PvP, safe zones e uma Farm Zone com zombies. Sem fila: entras logo numa safe zone.')}</span>
              </span>
              <span className="ruin-entry-go">{t('Entrar')}</span>
            </button>
          )}

          <div className={`mode-pick ${queue ? 'locked' : ''}`} ref={pickRef}>
            {picking && !queue && (
              <div className="mode-menu">
                {modes.map(m => (
                  <button key={m.id} className={`mode-option ${m.id === mode.id ? 'active' : ''}`} onClick={() => { setModeId(m.id); setPicking(false) }}>
                    <span className="mode-option-top">
                      <span className="mode-label">{m.label}</span>
                      <span className="mode-pips" aria-hidden><span>{Array.from({ length: m.teamSize }, (_, i) => <i key={i} className="a" />)}</span><b>vs</b><span>{Array.from({ length: m.teamSize }, (_, i) => <i key={i} className="d" />)}</span></span>
                    </span>
                    <span className="mode-sub">{m.teamSize === 1 ? t('1 jogador por equipa') : t('{0} jogadores por equipa', m.teamSize)} · {t('{0} à procura', counts[m.id] ?? 0)}</span>
                    <span className="mode-desc">{t(m.description)}</span>
                  </button>
                ))}
              </div>
            )}
            <button className={`mode-current ${picking ? 'open' : ''}`} disabled={!!queue} onClick={() => setPicking(v => !v)}>
              <span className="mode-current-text">
                <small>{t('Modo de jogo')} · {t('{0} à procura', searchingCount)}</small>
                <span className="mode-label">{mode.label}</span>
              </span>
              <svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" strokeWidth="2.5" aria-hidden><path d="m6 15 6-6 6 6" /></svg>
            </button>
          </div>

          {isTour && tour && <TournamentQueuePanel info={tour} at={tourAt} now={now} searching={!!queue} />}

          {queue ? (
            <div className="searching">
              <div className="searching-main">
              <div className="searching-info">
                <span className="searching-pulse" />
                <span>{t(isTour ? 'Na fila do torneio' : 'À procura de partida')}</span>
                <span className="mono">{formatClock(now - queue.startedAt)}</span>
              </div>
              {!isTour && searchingCount < mode.teamSize * 2 && (
                <div className="searching-alt">
                  {t('{0}/{1} jogadores', searchingCount, mode.teamSize * 2)}
                  {queue.alt && <> · {t('se faltar gente, propomos outra combinação')}</>}
                </div>
              )}
              </div>
              <button className="btn ghost" disabled={busy} onClick={() => act('mm:cancel')}>{t('Cancelar')}</button>
            </div>
          ) : (
            <button
              className="btn-play"
              disabled={!isLeader || tooBig || busy}
              onClick={() => act('mm:start', { mode: mode.id })}
            >
              <span>{t(isLeader ? 'Procurar partida' : 'À espera do líder')}</span>
              {isLeader && <svg viewBox="0 0 24 24" width="20" height="20" fill="currentColor" aria-hidden><path d="M8 5v14l11-7z" /></svg>}
            </button>
          )}
        </div>
      </div>
    </div>
  )
}
