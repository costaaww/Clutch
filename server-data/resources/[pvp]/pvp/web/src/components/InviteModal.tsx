import { t } from '../i18n'
import { useCallback, useEffect, useState } from 'react'
import { fetchNui, isBrowser } from '../hooks/useNui'
import { mockRun } from '../mock'
import type { Friend, FriendsData, Result } from '../types'
import { CloseIcon, RefreshIcon } from './Icons'
import { Status } from './Status'

interface Props {
  onClose: () => void
  run: (action: string, data?: object) => Promise<Result>
}

/** Convidar para o grupo: só os amigos online (ou qualquer jogador pelo ID fixo). */
export function InviteModal({ onClose, run }: Props) {
  const [friends, setFriends] = useState<Friend[]>([])
  const [loading, setLoading] = useState(true)
  const [query, setQuery] = useState('')

  const load = useCallback(async () => {
    setLoading(true)
    const res = await fetchNui<FriendsData>('friends:get', {}, isBrowser ? (mockRun('friends:get', {}) as FriendsData) : undefined)
    // Lua serializa tabelas vazias como {} — normalizar para array.
    setFriends(res?.ok && Array.isArray(res.friends) ? res.friends.filter(f => f.online) : [])
    setLoading(false)
  }, [])

  useEffect(() => { load() }, [load])

  const invite = (pid: number) => run('party:invite', { pid })

  const q = query.trim().toLowerCase()
  const filtered = q ? friends.filter(f => f.name.toLowerCase().includes(q) || String(f.pid) === q) : friends
  const byId = /^\d+$/.test(q) ? Number(q) : null

  return (
    <div className="modal-backdrop" onMouseDown={onClose}>
      <div className="modal" onMouseDown={e => e.stopPropagation()}>
        <div className="panel-head">
          <h3>{t('Convidar amigos')}</h3>
          <button className="icon-btn" title={t('Fechar')} onClick={onClose}><CloseIcon /></button>
        </div>

        <div className="invite-search">
          <input
            autoFocus
            placeholder={t('Nome ou ID do jogador')}
            value={query}
            onChange={e => setQuery(e.target.value)}
            onKeyDown={e => { if (e.key === 'Enter' && byId !== null) invite(byId) }}
          />
          {byId !== null && <button className="btn" onClick={() => invite(byId)}>{t('Convidar #{0}', byId)}</button>}
          <button className="icon-btn" title={t('Atualizar')} onClick={load}><RefreshIcon /></button>
        </div>

        <ul className="online-list">
          {loading && <li className="muted center">{t('A carregar…')}</li>}
          {!loading && filtered.length === 0 && <li className="muted center">{t('Nenhum amigo online.')}</li>}
          {!loading && filtered.map(f => (
            <li key={f.pid}>
              <span className="muted mono">#{f.pid}</span>
              <span className="online-name">{f.name}</span>
              {f.status && <Status status={f.status} />}
              <button className="btn small" disabled={f.status !== 'available'} onClick={() => invite(f.pid)}>{t('Convidar')}</button>
            </li>
          ))}
        </ul>
      </div>
    </div>
  )
}
