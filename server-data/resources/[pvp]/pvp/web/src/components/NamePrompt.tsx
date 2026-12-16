import { t } from '../i18n'
import { useState } from 'react'
import { fetchNui } from '../hooks/useNui'
import type { Profile, Result } from '../types'

interface Props {
  profileId: number
  onDone: (profile: Profile) => void
}

const VALID = /^[A-Za-z0-9_]{3,16}$/

/** Primeira entrada: o jogador escolhe o nome (o servidor valida e garante que é único). Não se pode fechar. */
export function NamePrompt({ profileId, onDone }: Props) {
  const [name, setName] = useState('')
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const value = name.trim()

  const submit = async () => {
    if (!VALID.test(value) || busy) return
    setBusy(true)
    const res = await fetchNui<Result & { profile?: Profile }>('profile:setName', { name: value }, {
      ok: true, profile: { id: profileId, name: value } as Profile,
    })
    setBusy(false)
    if (res?.ok && res.profile) onDone(res.profile)
    else setError(res?.error ?? t('Sem resposta do servidor.'))
  }

  return (
    <div className="modal-backdrop name-prompt">
      <form className="modal" onSubmit={e => { e.preventDefault(); submit() }}>
        <h3>{t('Bem-vindo, jogador #{0}', profileId)}</h3>
        <p className="muted">{t('Escolhe o nome que os outros jogadores vão ver. Não o podes mudar depois.')}</p>
        <input
          autoFocus
          maxLength={16}
          placeholder={t('Nome (3 a 16 caracteres)')}
          value={name}
          onChange={e => { setName(e.target.value); setError(null) }}
        />
        <small className={error ? 'name-error' : 'muted'}>{error ?? t('Letras, números e _')}</small>
        <button className="btn" type="submit" disabled={!VALID.test(value) || busy}>{t('Confirmar')}</button>
      </form>
    </div>
  )
}
