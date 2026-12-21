import { formatNumber, t } from '../i18n'
import { useEffect, useRef, useState } from 'react'
import { CoinIcon, LockIcon } from '../components/Icons'
import { ClothesStage, CrateArt, timeLeft } from './ShopPage'
import type { WardrobeView } from './WardrobePage'
import { WeaponStage } from '../components/WeaponStage'
import { useBack } from '../back'
import { ChallengeRow } from '../components/ChallengeRow'
import type { Challenge, PassData, PassReward, Result, Skin, WardrobeSection } from '../types'

type Run = (event: string, data?: object) => Promise<Result>

/** Passe de batalha da temporada + desafios diários e semanais. Tudo é contado e validado no servidor. */
interface Props {
  run: Run
  /** Para pré-visualizar as roupas das recompensas no boneco (o mesmo palco da Loja e das Caixas). */
  sections: WardrobeSection[]
  skin: Skin
  onView: (view: WardrobeView) => void
}

export function PassPage({ run, sections, skin, onView }: Props) {
  const [pass, setPass] = useState<PassData | null>(null)
  const [busy, setBusy] = useState(false)
  const [confirm, setConfirm] = useState(false)
  // Recompensa aberta (como na Loja): skin em 3D ou roupa vestida no boneco; recompensa + nível e faixa.
  const [view, setView] = useState<{ reward: PassReward; level: number; premium: boolean } | null>(null)
  useBack(view ? () => setView(null) : null)
  // Pista dos níveis: rola só dentro do painel (setas, roda do rato ou arrastar) e abre centrada no nível atual.
  const levelsRef = useRef<HTMLDivElement>(null)
  const centred = useRef(false)
  const scrollBy = (dir: number) => levelsRef.current?.scrollBy({ left: dir * levelsRef.current.clientWidth * 0.8, behavior: 'smooth' })
  useEffect(() => {
    const el = levelsRef.current
    if (!el || !pass || centred.current) return
    centred.current = true
    const cell = el.querySelector<HTMLElement>(`[data-level="${Math.max(1, pass.level)}"]`)
    if (cell) el.scrollLeft = cell.offsetLeft - el.offsetLeft - (el.clientWidth - cell.offsetWidth) / 2
  }, [pass])
  useEffect(() => {
    const el = levelsRef.current
    if (!el) return
    const wheel = (e: WheelEvent) => { if (Math.abs(e.deltaY) > Math.abs(e.deltaX)) { el.scrollLeft += e.deltaY; e.preventDefault() } }
    let drag: { x: number; left: number } | null = null
    const down = (e: MouseEvent) => { drag = { x: e.clientX, left: el.scrollLeft } }
    const move = (e: MouseEvent) => { if (drag) el.scrollLeft = drag.left - (e.clientX - drag.x) }
    const up = () => { drag = null }
    el.addEventListener('wheel', wheel, { passive: false })
    el.addEventListener('mousedown', down)
    window.addEventListener('mousemove', move)
    window.addEventListener('mouseup', up)
    return () => { el.removeEventListener('wheel', wheel); el.removeEventListener('mousedown', down); window.removeEventListener('mousemove', move); window.removeEventListener('mouseup', up) }
  }, [pass !== null]) // eslint-disable-line react-hooks/exhaustive-deps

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

  if (view?.reward.weaponId) {
    const r = view.reward
    return (
      <div className="shop-stage">
        <WeaponStage weapon={r.weaponId!} skin={r.model} layout="center" />
        <div className="stage-head">
          <button className="stage-back" onClick={() => setView(null)}>{t('‹ Voltar')}</button>
          <div className="muted small">{t('Passe · nível {0}', view.level)} · {t(view.premium ? 'Premium' : 'Grátis')} · {t(r.weapon ?? '')}</div>
          {r.rarity && <span className="stage-rarity" style={{ '--r': r.color, '--r-soft': r.color + '33', '--r-strong': r.color + '99' } as React.CSSProperties}>{t(r.rarity)}</span>}
          <h2>{t(r.label ?? '')}</h2>
        </div>
      </div>
    )
  }

  if (view?.reward.clothing && view.reward.preview) {
    const r = view.reward
    const pid = r.preview!
    return (
      <ClothesStage items={[pid]} focus={pid} skin={skin} sections={sections} onView={onView}>
        <div className="stage-head">
          <button className="stage-back" onClick={() => setView(null)}>{t('‹ Voltar')}</button>
          <div className="muted small">{t('Passe · nível {0}', view.level)} · {t(view.premium ? 'Premium' : 'Grátis')}{r.slot ? ` · ${t(r.slot)}` : ''}</div>
          {r.rarity && r.color && <span className="stage-rarity" style={{ '--r': r.color, '--r-soft': r.color + '33', '--r-mid': r.color + '55', '--r-strong': r.color + '99' } as React.CSSProperties}>{t(r.rarity)}</span>}
          <h2>{t(r.label ?? '')}</h2>
          <p className="muted small">{t('A / D para rodar o boneco.')}</p>
          <button className="btn ghost small pass-preview-reset" onClick={() => setView(null)}>{t('Voltar à minha roupa')}</button>
        </div>
      </ClothesStage>
    )
  }

  const max = pass.level >= pass.levels.length
  const into = pass.xp - pass.level * pass.xpPerLevel

  const toNext = max ? 100 : (into / pass.xpPerLevel) * 100
  const perks = pass.perks
    ? [t('Recompensas premium'), t('+{0} desafios diários', pass.perks.daily), t('+{0} desafios semanais', pass.perks.weekly), t('+{0}% XP nas armas', pass.perks.weaponXp)]
    : [t('Recompensas premium')]

  return (
    <div className="pass pass-v2 pass-v3">
      {/* Topo ao estilo da aba VIPs: cartão do premium (dourado) e cartão do progresso (cor do servidor). */}
      <div className="pv-top">
        <div className={`vip-card vip-all pv-card pv-premium ${pass.premium ? 'active' : 'best'}`}>
          <span className="vip-glow" aria-hidden />
          {!pass.premium && <span className="vip-shine" aria-hidden />}
          <div className="vip-top">
            <span className="vip-emblem"><svg viewBox="0 0 24 24" aria-hidden><path d="M3 8l4.5 3.5L12 4l4.5 7.5L21 8l-2 11H5zM5 20.5h14V22H5z" /></svg></span>
            <div className="vip-title">
              <span className="vip-kicker">{t(pass.season.name)} · {t('Termina em {0}', timeLeft(pass.season.endsIn))}</span>
              <h4 className="vip-name">Clutch Pass <span className="pv-gold">{t('Premium')}</span></h4>
            </div>
          </div>
          <ul className="vip-perks pv-perks">
            {perks.map(p => <li key={p}><i>✓</i>{p}</li>)}
          </ul>
          {pass.premium ? (
            <div className="pv-active"><span className="vip-active-tag">● {t('Premium ativo')}</span></div>
          ) : confirm ? (
            <div className="vip-confirm">
              <div className="vip-confirm-btns">
                <button className="vip-cta" disabled={busy} onClick={() => act('pass:buy')}>{t('Confirmar')} · <CoinIcon size={14} /> {formatNumber(pass.premiumPrice)}</button>
                <button className="vip-cta ghost" disabled={busy} onClick={() => setConfirm(false)}>{t('Cancelar')}</button>
              </div>
            </div>
          ) : (
            <div className="pv-buy">
              <span className="vip-price"><CoinIcon size={22} /> {formatNumber(pass.premiumPrice)}</span>
              <button className="vip-cta" onClick={() => setConfirm(true)}>{t('Desbloquear premium')}</button>
            </div>
          )}
        </div>

        <div className="vip-card pv-card pv-progress">
          <span className="vip-glow" aria-hidden />
          <div className="vip-top">
            <span className="vip-emblem pv-level mono">{pass.level}</span>
            <div className="vip-title">
              <span className="vip-kicker">{t('Passe de batalha')} · {t(pass.season.name)}</span>
              <h4 className="vip-name">{t('Nível {0}', pass.level)} <span className="pass-slash">/</span> <span className="muted">{pass.levels.length}</span></h4>
            </div>
          </div>
          <div className="pv-xp">
            <div className="pv-bar"><i style={{ width: `${toNext}%` }} /></div>
            <div className="pv-xp-row">
              <span>{max ? t('Nível máximo') : t('{0} / {1} XP para o nível {2}', into, pass.xpPerLevel, pass.level + 1)}</span>
              <span className="muted">{t('Ganha XP a jogar partidas e a completar desafios.')}</span>
            </div>
          </div>
        </div>
      </div>

      <section className="panel challenges">
        <Challenges title={t('Desafios diários')} endsIn={pass.dailyEndsIn} list={pass.challenges.daily} run={run} onClaimed={load} />
        <Challenges title={t('Desafios semanais')} endsIn={pass.weeklyEndsIn} list={pass.challenges.weekly} run={run} onClaimed={load} />
      </section>

      <section className="panel pass-main pv-track-panel">
        <div className="pass-track">
          <div className="pass-rows-label">
            <span>{t('Grátis')}</span>
            <span className="accent-text">{t('Premium')}</span>
          </div>
          <button className="pass-arrow left" onClick={() => scrollBy(-1)} aria-label="‹">‹</button>
          <div className="pass-levels" ref={levelsRef}>
            {pass.levels.map(l => {
              const reached = pass.level >= l.level
              return (
                <div key={l.level} data-level={l.level} className={`pass-level ${reached ? 'reached' : ''} ${l.level === pass.level + 1 ? 'next' : ''}`}>
                  <div className="pass-level-num mono">{l.level}</div>
                  <Reward reward={l.free} claimed={l.freeClaimed} locked={!reached} busy={busy} onView={() => setView({ reward: l.free, level: l.level, premium: false })}
                    onClaim={() => act('pass:claim', { level: l.level, track: 'free' })} />
                  <Reward reward={l.premium} claimed={l.premiumClaimed} locked={!reached || !pass.premium} premium busy={busy} onView={() => setView({ reward: l.premium, level: l.level, premium: true })}
                    onClaim={() => act('pass:claim', { level: l.level, track: 'premium' })} />
                </div>
              )
            })}
          </div>
          <button className="pass-arrow right" onClick={() => scrollBy(1)} aria-label="›">›</button>
        </div>
      </section>
    </div>
  )
}

function Reward({ reward, claimed, locked, premium, busy, onClaim, onView }: { reward: PassReward; claimed: boolean; locked: boolean; premium?: boolean; busy: boolean; onClaim: () => void; onView: () => void }) {
  const style = reward.color ? ({ '--r': reward.color } as React.CSSProperties) : undefined
  const viewable = !!reward.weaponId || (!!reward.clothing && !!reward.preview)
  return (
    <div className={`pass-reward ${premium ? 'premium' : ''} ${claimed ? 'claimed' : ''} ${locked ? 'locked' : ''} ${viewable ? 'viewable' : ''}`} style={style}
      onClick={viewable ? onView : undefined} title={reward.weaponId ? t('Ver a arma') : viewable ? t('Ver no boneco') : undefined}>
      {reward.icon ? (
        <img src={reward.icon} alt="" draggable={false} onError={e => { e.currentTarget.style.visibility = 'hidden' }} />
      ) : reward.crate ? (
        <><span className="pass-crate"><CrateArt id={reward.crateId ?? 'amberforge'} /></span><span className="pass-reward-name">{t(reward.label ?? 'Caixa')}</span></>
      ) : reward.sound ? (
        <span className="pass-coins">{t('Som de kill')}<br />{t(reward.label ?? '')}</span>
      ) : (
        <span className="pass-coins"><CoinIcon size={18} /> {formatNumber(reward.coins ?? 0)}</span>
      )}
      {reward.icon && <span className="pass-reward-name">{reward.clothing && reward.slot ? `${t(reward.slot)} · ` : ''}{t(reward.label ?? '')}</span>}
      {claimed ? (
        <span className="pass-state">✓</span>
      ) : locked ? (
        <span className="pass-state"><LockIcon size={12} /></span>
      ) : (
        <button className="btn small" disabled={busy} onClick={e => { e.stopPropagation(); onClaim() }}>{t('Receber')}</button>
      )}
    </div>
  )
}

function Challenges({ title, endsIn, list, run, onClaimed }: { title: string; endsIn: number; list: Challenge[]; run: Run; onClaimed: () => void }) {

  return (
    <div className="challenge-group">
      <div className="panel-head">
        <h3>{title}</h3>
        <span className="muted small">{t('Renovam em {0}', timeLeft(endsIn))}</span>
      </div>
      {list.map(c => <ChallengeRow key={c.id} c={c} run={run} onClaimed={onClaimed} />)}

    </div>
  )
}
