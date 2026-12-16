import { formatNumber, t } from '../i18n'
import { useEffect, useState } from 'react'
import { CoinIcon, LockIcon } from '../components/Icons'
import { timeLeft } from './ShopPage'
import type { Challenge, PassData, PassReward, Result } from '../types'

type Run = (event: string, data?: object) => Promise<Result>

/** Passe de batalha da temporada + desafios diários e semanais. Tudo é contado e validado no servidor. */
export function PassPage({ run }: { run: Run }) {
  const [pass, setPass] = useState<PassData | null>(null)
  const [busy, setBusy] = useState(false)
  const [confirm, setConfirm] = useState(false)

  const load = () =>
    run('pass:get').then(res => {
      if (!res.ok) return
      const data = res as PassData
      const list = <T,>(v: T[]) => (Array.isArray(v) ? v : []) // Lua envia {} para listas vazias
      setPass({ ...data, levels: list(data.levels), challenges: { daily: list(data.challenges?.daily), weekly: list(data.challenges?.weekly) } })
    })

  useEffect(() => { load() }, []) // eslint-disable-line react-hooks/exhaustive-deps

  const act = async (event: string, data?: object) => {
    setBusy(true)
    await run(event, data)
    setBusy(false)
    setConfirm(false)
    await load()
  }

  if (!pass) return <div className="center-page"><p className="muted">{t('A carregar o passe…')}</p></div>

  const max = pass.level >= pass.levels.length
  const into = pass.xp - pass.level * pass.xpPerLevel

  return (
    <div className="pass">
      <section className="panel pass-hero">
        <div className="pass-hero-info">
          <div className="eyebrow">{t('Passe de batalha')} · {t(pass.season.name)} · {t('Termina em {0}', timeLeft(pass.season.endsIn))}</div>
          <h2>{t('Nível {0}', pass.level)} <span className="pass-slash">/</span> <span className="muted">{pass.levels.length}</span></h2>
          <div className="progress pass-progress"><div style={{ width: max ? '100%' : `${(into / pass.xpPerLevel) * 100}%` }} /></div>
          <div className="muted small">{max ? t('Nível máximo') : t('{0} / {1} XP para o nível {2}', into, pass.xpPerLevel, pass.level + 1)} · {t('Ganha XP a jogar partidas e a completar desafios.')}</div>
        </div>
        <div className="pass-premium">
          {pass.premium ? (
            <span className="tag accent">{t('Premium ativo')}</span>
          ) : confirm ? (
            <div className="pass-confirm">
              <button className="btn" disabled={busy} onClick={() => act('pass:buy')}>{t('Confirmar')} · <CoinIcon size={14} /> {formatNumber(pass.premiumPrice)}</button>
              <button className="btn ghost" onClick={() => setConfirm(false)}>{t('Cancelar')}</button>
            </div>
          ) : (
            <button className="btn" onClick={() => setConfirm(true)}>{t('Desbloquear premium')} · <CoinIcon size={14} /> {formatNumber(pass.premiumPrice)}</button>
          )}
        </div>
      </section>

      <section className="panel pass-track">
        <div className="pass-rows-label">
          <span>{t('Grátis')}</span>
          <span className="accent-text">{t('Premium')}</span>
        </div>
        <div className="pass-levels">
          {pass.levels.map(l => {
            const reached = pass.level >= l.level
            return (
              <div key={l.level} className={`pass-level ${reached ? 'reached' : ''} ${l.level === pass.level + 1 ? 'next' : ''}`}>
                <div className="pass-level-num mono">{l.level}</div>
                <Reward reward={l.free} claimed={l.freeClaimed} locked={!reached} busy={busy}
                  onClaim={() => act('pass:claim', { level: l.level, track: 'free' })} />
                <Reward reward={l.premium} claimed={l.premiumClaimed} locked={!reached || !pass.premium} premium busy={busy}
                  onClaim={() => act('pass:claim', { level: l.level, track: 'premium' })} />
              </div>
            )
          })}
        </div>
      </section>

      <section className="panel challenges">
        <Challenges title={t('Desafios diários')} endsIn={pass.dailyEndsIn} list={pass.challenges.daily} />
        <Challenges title={t('Desafios semanais')} endsIn={pass.weeklyEndsIn} list={pass.challenges.weekly} />
      </section>
    </div>
  )
}

function Reward({ reward, claimed, locked, premium, busy, onClaim }: { reward: PassReward; claimed: boolean; locked: boolean; premium?: boolean; busy: boolean; onClaim: () => void }) {
  const style = reward.color ? ({ '--r': reward.color } as React.CSSProperties) : undefined
  return (
    <div className={`pass-reward ${premium ? 'premium' : ''} ${claimed ? 'claimed' : ''} ${locked ? 'locked' : ''}`} style={style}>
      {reward.icon ? (
        <img src={reward.icon} alt="" draggable={false} title={`${reward.weapon ?? ''} · ${reward.label ?? ''}`} />
      ) : reward.crate ? (
        <span className="pass-coins">{t('Caixa de roupa')}</span>
      ) : (
        <span className="pass-coins"><CoinIcon size={18} /> {formatNumber(reward.coins ?? 0)}</span>
      )}
      {reward.icon && <span className="pass-reward-name">{t(reward.label ?? '')}</span>}
      {claimed ? (
        <span className="pass-state">✓</span>
      ) : locked ? (
        <span className="pass-state"><LockIcon size={12} /></span>
      ) : (
        <button className="btn small" disabled={busy} onClick={onClaim}>{t('Receber')}</button>
      )}
    </div>
  )
}

function Challenges({ title, endsIn, list }: { title: string; endsIn: number; list: Challenge[] }) {
  return (
    <div className="challenge-group">
      <div className="panel-head">
        <h3>{title}</h3>
        <span className="muted small">{t('Renovam em {0}', timeLeft(endsIn))}</span>
      </div>
      {list.map(c => (
        <div key={c.id} className={`challenge ${c.completed ? 'done' : ''}`}>
          <div className="challenge-top">
            <span>{t(c.label)}</span>
            <span className="mono muted">{c.completed ? '✓' : `${c.progress} / ${c.goal}`}</span>
          </div>
          <div className="progress"><div style={{ width: `${Math.min(100, (c.progress / c.goal) * 100)}%` }} /></div>
          <div className="challenge-reward muted small"><CoinIcon size={12} /> {c.coins} · {c.xp} XP{c.crate ? ` · ${t('Caixa de roupa')}` : ''}</div>
        </div>
      ))}
    </div>
  )
}
