import { t } from '../i18n'
import type { CombatReport as Report } from '../types'
import { Avatar } from './Avatar'
import { weaponImage } from './BuyMenu'
import { RankBadge } from './RankBadge'

const MAX_ROWS = 5 // com mais adversários mostra "+N" (nunca desce até às armas no canto inferior direito)

/** Relatório de combate da ronda (lado direito): quem me matou, totais e o dano trocado com cada adversário. Dados do servidor. */
export function CombatReport({ report, top }: { report: Report; top: number }) {
  const max = Math.max(1, ...report.rows.map(r => Math.max(r.dealt, r.taken)))
  const k = report.killedBy
  return (
    <div className="cr" style={{ top }}>
      {k && (
        <div className="cr-killer">
          <small className="cr-eyebrow">{t('Morto por')}</small>
          {k.cause ? (
            <div className="cr-killer-row"><b className="cr-killer-name">{t(k.cause === 'storm' ? 'Tempestade' : 'Suicídio')}</b></div>
          ) : (
            <div className="cr-killer-row">
              <Avatar src={k.avatar} name={k.name ?? '?'} size={44} />
              <div className="cr-killer-info">
                <b className="cr-killer-name">{k.name}</b>
                <span className="cr-killer-mmr mono">{k.mmr} MMR</span>
              </div>
              {k.rank && <RankBadge rank={k.rank} size={36} />}
              {k.weapon && <img className="cr-weapon big" src={weaponImage(k.weapon)} alt="" draggable={false} />}
            </div>
          )}
        </div>
      )}

      <div className="cr-panel">
        <small className="cr-eyebrow">{t('Relatório de combate')}</small>
        <div className="cr-totals">
          <div className="dealt"><b className="mono">{report.dealt}</b><small>{t('Dano causado')}</small></div>
          <div className="taken"><b className="mono">{report.taken}</b><small>{t('Dano recebido')}</small></div>
          <div><b className="mono">{report.kills}</b><small>{t('Abates')}</small></div>
        </div>
        {report.rows.slice(0, MAX_ROWS).map((r, i) => (
          <div key={i} className="cr-row">
            <Avatar src={r.avatar} name={r.name} size={30} />
            <div className="cr-row-main">
              <div className="cr-row-head">
                <b className="cr-row-name">{r.name}</b>
                {r.killedMe && <span className="cr-tag taken">{t('Matou-te')}</span>}
                {r.iKilled && <span className="cr-tag dealt">{t('Abateste')}</span>}
              </div>
              <div className="cr-vs">
                <b className="mono dealt">{r.dealt}</b>
                <div className="cr-vs-track">
                  <span className="dealt"><i style={{ width: `${(r.dealt / max) * 100}%` }} /></span>
                  <span className="taken"><i style={{ width: `${(r.taken / max) * 100}%` }} /></span>
                </div>
                <b className="mono taken">{r.taken}</b>
              </div>
            </div>
            {r.weapon && <img className="cr-weapon" src={weaponImage(r.weapon)} alt="" draggable={false} />}
          </div>
        ))}
        {report.rows.length > MAX_ROWS && <p className="cr-more">+{report.rows.length - MAX_ROWS}</p>}
        {report.rows.length === 0 && <p className="cr-empty">{t('Sem trocas de tiros nesta ronda.')}</p>}
      </div>
    </div>
  )
}
