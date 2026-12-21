import { t } from '../i18n'
import { useCallback, useEffect, useState } from 'react'
import { useNuiEvent } from '../hooks/useNui'
import type { Mode, Result, TournamentData, TournamentInfo } from '../types'

/** Modo "Torneio" da aba Jogar: não vem de Config.Modes; a fila é server/matchmaking.lua (key 'torneio') e quem
 *  emparelha é o bracket (server/tournament.lua). */
export const TOURNAMENT_MODE: Mode = {
  id: 'torneio',
  label: 'Torneio',
  teamSize: 2,
  description: 'Fila do torneio oficial 2v2: entra com o teu colega de equipa no mesmo grupo. À hora do torneio, as partidas começam sozinhas pelo bracket.',
}

/** Torneio aberto (para o modo "Torneio" aparecer e para o painel da fila). Atualiza com tournament:changed e a cada 20 s. */
export function useTournament(run: (event: string, data?: object) => Promise<Result>, poll: boolean) {
  const [info, setInfo] = useState<TournamentInfo | false | null>(null)
  const [at, setAt] = useState(Date.now())
  const load = useCallback(() => {
    run('tournament:get').then(res => {
      if (!res.ok) return
      const tour = (res as TournamentData).tournament
      setInfo(tour && tour.state !== 'terminado' ? tour : false)
      setAt(Date.now())
    })
  }, [run])
  useEffect(load, [load])
  useNuiEvent('tournament:changed', load)
  useEffect(() => {
    if (!poll) return
    const id = setInterval(load, 20000)
    return () => clearInterval(id)
  }, [poll, load])
  return { info, at }
}

const pad = (n: number) => String(n).padStart(2, '0')
function duration(s: number) {
  s = Math.max(0, Math.floor(s))
  const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), sec = s % 60
  return h > 0 ? `${h}h ${pad(m)}m` : `${m}:${pad(sec)}`
}

/** Por cima do botão quando o modo é "Torneio": hora de início, próximo adversário, faltas. */
export function TournamentQueuePanel({ info, at, now, searching }: { info: TournamentInfo; at: number; now: number; searching: boolean }) {
  const q = info.queue || undefined
  const gone = (now - at) / 1000
  const lines: { text: string; cls?: string }[] = []
  if (!q || !q.registered) {
    lines.push({ text: t('Só para as equipas inscritas no torneio (inscrição por ticket no Discord).'), cls: 'muted' })
  } else {
    const startsIn = typeof q.startsIn === 'number' ? q.startsIn - gone : 0
    if (startsIn > 0) {
      const d = info.date
      const hour = d ? `${pad(d.hour)}:${pad(d.min)}` : ''
      lines.push({ text: t('O torneio começa às {0} · faltam {1}', hour, duration(startsIn)), cls: 'big' })
      lines.push({ text: t('Podes ficar já na fila: as partidas começam sozinhas à hora, pelo bracket.'), cls: 'muted' })
    } else if (!q.bracket) {
      lines.push({ text: t('O bracket ainda não foi sorteado pela staff. Fica na fila: as partidas começam assim que estiver pronto.') })
    } else if (q.status === 'out') {
      lines.push({ text: t('A tua equipa já não tem jogos neste torneio.'), cls: 'muted' })
    } else if (q.match && q.rival) {
      lines.push({ text: t('Próximo jogo: P{0} contra {1}', q.match, q.rival), cls: 'big' })
      if (q.playing) lines.push({ text: t('A partida está a começar.') })
      else {
        const left = typeof q.deadlineIn === 'number' ? q.deadlineIn - gone : undefined
        if (q.rivalReady) lines.push({ text: t('O adversário já está na fila.'), cls: 'ok' })
        else lines.push({ text: left !== undefined ? t('À espera do adversário · tem {0} para aparecer', duration(left)) : t('À espera do adversário') })
        if (!searching && left !== undefined) {
          lines.push({ text: t('Entra na fila nos próximos {0} ou a tua equipa é desclassificada.', duration(left)), cls: 'warn' })
        }
      }
    } else {
      lines.push({ text: t('À espera do vencedor do outro jogo. Fica na fila.') })
    }
    lines.push({ text: t('Os dois jogadores da equipa têm de estar no mesmo grupo.'), cls: 'muted' })
  }
  return (
    <div className="tq-panel">
      <span className="tq-kicker">{t('Torneio')} · {info.name}</span>
      {lines.map((l, i) => <span key={i} className={`tq-line ${l.cls ?? ''}`}>{l.text}</span>)}
    </div>
  )
}
