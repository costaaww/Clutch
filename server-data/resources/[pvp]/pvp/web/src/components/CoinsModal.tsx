import { useState } from 'react'
import { formatNumber, t } from '../i18n'
import { isBrowser } from '../hooks/useNui'
import type { CoinPackage, Result } from '../types'
import { CloseIcon, CoinIcon } from './Icons'

type Run = (event: string, data?: object) => Promise<Result>

/** Pacotes de Coins (Config.CoinPackages). Comprar abre o link da Tebex; as Coins entram pelo servidor depois do pagamento. */
export function CoinsModal({ packages, onClose, run, onCoins }: { packages: CoinPackage[]; onClose: () => void; run: Run; onCoins: (coins: number) => void }) {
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
        <RedeemCode run={run} onCoins={onCoins} />
      </div>
    </div>
  )
}

/** Resgatar código Tebex: se as Coins não chegaram sozinhas, o jogador cola o ID da transação (tbx-…). O servidor confirma na Tebex. */
function RedeemCode({ run, onCoins }: { run: Run; onCoins: (coins: number) => void }) {
  const [code, setCode] = useState('')
  const [state, setState] = useState<{ kind: 'idle' | 'busy' | 'ok' | 'error'; text?: string }>({ kind: 'idle' })
  const clean = code.trim().toLowerCase()
  // tbx-… = Tebex; outro texto = código do servidor (ex. ABERTURA). Quem decide é o servidor.
  const valid = /^[a-z0-9_-]+$/.test(clean)

  const submit = async (e: React.FormEvent) => {
    e.preventDefault()
    if (!valid || state.kind === 'busy') return
    setState({ kind: 'busy' })
    const res = (await run('tebex:redeem', { code: clean })) as Result & { coins?: number }
    if (res.ok) {
      if (typeof res.coins === 'number') onCoins(res.coins)
      setCode('')
      setState({ kind: 'ok', text: res.message })
    } else setState({ kind: 'error', text: res.error ?? t('Erro desconhecido.') })
  }

  return (
    <form className="coin-redeem" onSubmit={submit}>
      <div className="coin-redeem-head">
        <b>{t('Resgatar código')}</b>
        <span className="muted small">{t('Código do servidor (ex. de um evento) ou, se as Coins não chegaram, o ID da transação Tebex (começa por tbx-), que está no email ou no recibo.')}</span>
      </div>
      <div className="coin-redeem-row">
        <input className="coin-redeem-input" placeholder={t('Código Tebex ou código do servidor')} value={code} spellCheck={false} maxLength={64}
          onChange={e => { setCode(e.target.value); if (state.kind !== 'busy') setState({ kind: 'idle' }) }} />
        <button className="btn" type="submit" disabled={!valid || state.kind === 'busy'}>
          {state.kind === 'busy' ? t('A verificar…') : t('Resgatar código')}
        </button>
      </div>
      {code.trim() !== '' && !valid && state.kind === 'idle' && <span className="coin-redeem-msg error">{t('O código só pode ter letras, números e -')}</span>}
      {state.kind === 'ok' && <span className="coin-redeem-msg ok">✓ {state.text}</span>}
      {state.kind === 'error' && <span className="coin-redeem-msg error">{state.text}</span>}
    </form>
  )
}
