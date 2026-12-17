import { Avatar } from './Avatar'
import { t } from '../i18n'
import { useEffect, useState } from 'react'
import { CloseIcon, UserPlusIcon } from './Icons'
import { Status } from './Status'
import { fetchNui, isBrowser, useNuiEvent } from '../hooks/useNui'
import { mockRun } from '../mock'
import type { Friend, FriendsData, Result } from '../types'

type Run = (event: string, data?: object) => Promise<Result>
type View = 'friends' | 'requests' | 'blocked'

/** Menu lateral de amigos (lado direito), com abas Amigos / Pedidos / Bloqueados. */
export function FriendsPanel({ run, onClose }: { run: Run; onClose: () => void }) {
  const [data, setData] = useState<FriendsData | null>(null)
  const [view, setView] = useState<View>('friends')
  const [pid, setPid] = useState('')

  // Sem toast de erro: é um recarregamento automático. Se o servidor recusar (pedidos muito seguidos), tenta de novo.
  const load = async (retries = 3): Promise<void> => {
    const res = await fetchNui<FriendsData>('friends:get', {}, isBrowser ? (mockRun('friends:get', {}) as FriendsData) : undefined)
    if (!res?.ok) {
      if (retries > 0) { await new Promise(r => setTimeout(r, 400)); return load(retries - 1) }
      return
    }
    const list = <T,>(v: T[]) => (Array.isArray(v) ? v : []) // Lua envia {} para listas vazias
    setData({ ...res, friends: list(res.friends), incoming: list(res.incoming), outgoing: list(res.outgoing), blocked: list(res.blocked) })
  }

  useEffect(() => { load() }, []) // eslint-disable-line react-hooks/exhaustive-deps
  useNuiEvent('friends:changed', () => { load() })

  const act = async (event: string, payload: object) => {
    const res = await run(event, payload)
    if (res.ok) await load()
    return res
  }

  const add = async (e: React.FormEvent) => {
    e.preventDefault()
    const n = Number(pid.replace('#', ''))
    if (!Number.isInteger(n) || n <= 0) return
    if ((await act('friends:add', { pid: n })).ok) setPid('')
  }

  const name = (f: { pid: number; name: string }) => <div className="member-name"><span>{f.name}</span><span className="muted mono">#{f.pid}</span></div>
  const block = (f: Friend) => (
    <button className="btn ghost small" title={t('Bloquear')} onClick={() => act('friends:block', { pid: f.pid })}>{t('Bloquear')}</button>
  )
  const online = data ? data.friends.filter(f => f.online).length : 0
  const requests = data ? data.incoming.length + data.outgoing.length : 0

  return (
    <div className="drawer-backdrop" onMouseDown={onClose}>
      <aside className="drawer friends" onMouseDown={e => e.stopPropagation()}>
        <div className="panel-head">
          <h3>{t('Amigos')}</h3>
          {data && <span className="muted mono">{t('{0} online', online)} · {data.friends.length}</span>}
          <button className="icon-btn" title={t('Fechar')} onClick={onClose}><CloseIcon /></button>
        </div>

        <form className="friend-add" onSubmit={add}>
          <input value={pid} inputMode="numeric" placeholder={t('ID do jogador (ex.: 27)')} onChange={e => setPid(e.target.value.replace(/[^\d#]/g, ''))} />
          <button className="btn" disabled={!pid}>{t('Enviar pedido')}</button>
        </form>

        <nav className="drawer-tabs">
          <button className={view === 'friends' ? 'active' : ''} onClick={() => setView('friends')}>{t('Amigos')}</button>
          <button className={view === 'requests' ? 'active' : ''} onClick={() => setView('requests')}>
            {t('Pedidos')}{data && data.incoming.length > 0 && <span className="drawer-badge">{data.incoming.length}</span>}
          </button>
          <button className={view === 'blocked' ? 'active' : ''} onClick={() => setView('blocked')}>{t('Bloqueados')}</button>
        </nav>

        {!data && <p className="muted small">{t('A carregar…')}</p>}

        {data && view === 'friends' && (
          <section className="friend-list">
            {data.friends.length === 0 && <div className="muted small">{t('Ainda não tens amigos. Adiciona alguém pelo ID.')}</div>}
            {data.friends.map(f => (
              <div key={f.pid} className={`friend ${f.online ? '' : 'offline'}`}>
                <Avatar src={f.avatar} name={f.name} size={28} />
                <div className="friend-info">
                  {name(f)}
                  {f.online && f.status ? <Status status={f.status} /> : <span className="muted small">{t('Offline')}</span>}
                </div>
                {f.online && f.status === 'available' && (
                  <button className="btn small" title={t('Convidar')} onClick={() => run('party:invite', { pid: f.pid })}><UserPlusIcon size={13} /></button>
                )}
                {block(f)}
                <button className="icon-btn danger" title={t('Remover amigo')} onClick={() => act('friends:remove', { pid: f.pid })}><CloseIcon size={14} /></button>
              </div>
            ))}
          </section>
        )}

        {data && view === 'requests' && (
          <section className="friend-list">
            {requests === 0 && <div className="muted small">{t('Sem pedidos.')}</div>}
            {data.incoming.length > 0 && <h4 className="drawer-title">{t('Pedidos recebidos')}</h4>}
            {data.incoming.map(f => (
              <div key={f.pid} className="friend">
                <Avatar src={f.avatar} name={f.name} size={28} />
                <div className="friend-info">{name(f)}</div>
                <button className="btn small" onClick={() => act('friends:respond', { pid: f.pid, accept: true })}>{t('Aceitar')}</button>
                <button className="btn ghost small" onClick={() => act('friends:respond', { pid: f.pid, accept: false })}>{t('Recusar')}</button>
                {block(f)}
              </div>
            ))}
            {data.outgoing.length > 0 && <h4 className="drawer-title">{t('Pedidos enviados')}</h4>}
            {data.outgoing.map(f => (
              <div key={f.pid} className="friend">
                <Avatar src={f.avatar} name={f.name} size={28} />
                <div className="friend-info">{name(f)}</div>
                <button className="btn ghost small" onClick={() => act('friends:remove', { pid: f.pid })}>{t('Cancelar')}</button>
              </div>
            ))}
          </section>
        )}

        {data && view === 'blocked' && (
          <section className="friend-list">
            {data.blocked.length === 0 && <div className="muted small">{t('Não bloqueaste ninguém.')}</div>}
            {data.blocked.map(f => (
              <div key={f.pid} className="friend">
                <Avatar src={f.avatar} name={f.name} size={28} />
                <div className="friend-info">{name(f)}</div>
                <button className="btn ghost small" onClick={() => act('friends:unblock', { pid: f.pid })}>{t('Desbloquear')}</button>
              </div>
            ))}
          </section>
        )}
      </aside>
    </div>
  )
}
