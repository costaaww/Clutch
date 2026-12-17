import { formatNumber, t } from '../i18n'
import { isBrowser } from '../hooks/useNui'
import type { CoinPackage } from '../types'
import { CloseIcon, CoinIcon } from './Icons'

/** Pacotes de Coins (Config.CoinPackages). Comprar abre o link da Tebex; as Coins entram pelo servidor depois do pagamento. */
export function CoinsModal({ packages, onClose }: { packages: CoinPackage[]; onClose: () => void }) {
  const open = (url: string) => {
    // CEF do FiveM: invokeNative('openUrl') abre o link no browser do sistema.
    if (!isBrowser) (window.invokeNative as (native: string, arg: string) => void)('openUrl', url)
    else window.open(url, '_blank', 'noopener')
  }
  return (
    <div className="modal-backdrop" onMouseDown={onClose}>
      <div className="modal coins-modal" onMouseDown={e => e.stopPropagation()}>
        <div className="panel-head">
          <h3>{t('Comprar Coins')}</h3>
          <button className="icon-btn" title={t('Fechar')} onClick={onClose}><CloseIcon /></button>
        </div>
        <div className="coin-packs">
          {packages.map(p => (
            <div key={p.id} className="coin-pack">
              {p.tag && <span className="shop-tag coin-pack-tag">{t(p.tag)}</span>}
              <CoinIcon size={34} />
              <b className="coin-pack-amount">{formatNumber(p.coins + (p.bonus ?? 0))}</b>
              <span className="muted small">{p.bonus ? t('{0} + {1} de bónus', formatNumber(p.coins), formatNumber(p.bonus)) : t('Coins')}</span>
              <button className="btn" onClick={() => open(p.url)}>{p.price}</button>
            </div>
          ))}
        </div>
        <p className="muted small">{t('O pagamento é feito na Tebex. As Coins chegam à tua conta depois de o pagamento ser confirmado.')}</p>
      </div>
    </div>
  )
}