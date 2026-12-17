import { t } from '../i18n'
import { useEffect, useRef, useState } from 'react'
import type { ChatMessage, Party, Result } from '../types'
import { MicIcon, MicOffIcon } from './Icons'

interface Props {
  messages: ChatMessage[]
  party: Party
  selfId: number
  run: (event: string, data?: object) => Promise<Result>
}

/** Chat de texto e de voz do grupo (canto inferior esquerdo do Jogar). O servidor limpa e reenvia as mensagens. */
export function PartyChat({ messages, party, selfId, run }: Props) {
  const [text, setText] = useState('')
  const [open, setOpen] = useState(false) // fechado por defeito; abre ao carregar no título
  const [seen, setSeen] = useState(messages.length) // mensagens já vistas (para o contador quando está fechado)
  const unread = open ? 0 : Math.max(0, messages.length - seen)
  const listRef = useRef<HTMLDivElement>(null)
  const voiceOn = party.members.find(m => m.id === selfId)?.voice === true
  const inVoice = party.members.filter(m => m.voice).length

  useEffect(() => {
    const el = listRef.current
    if (el) el.scrollTop = el.scrollHeight
    if (open) setSeen(messages.length)
  }, [messages.length, open])

  const send = (e: React.FormEvent) => {
    e.preventDefault()
    const value = text.trim()
    if (!value) return
    setText('')
    run('party:chat', { text: value })
  }

  return (
    <section className={`panel party-chat ${open ? '' : 'collapsed'}`}>
      <div className="panel-head">
        <button className="chat-toggle" onClick={() => setOpen(o => !o)} title={t(open ? 'Fechar chat' : 'Abrir chat')}>
          <span className="chat-chevron">{open ? '▾' : '▸'}</span>
          <h3>{t('Chat do grupo')}</h3>
          {unread > 0 && <span className="chat-unread">{unread}</span>}
        </button>
        <button
          className={`voice-btn ${voiceOn ? 'on' : ''}`}
          title={t(voiceOn ? 'Sair do chat de voz' : 'Entrar no chat de voz')}
          onClick={() => run('party:voice', { on: !voiceOn })}
        >
          {voiceOn ? <MicIcon /> : <MicOffIcon />}
          <span>{t(voiceOn ? 'Voz ligada' : 'Voz')}</span>
          {inVoice > 0 && <span className="mono voice-count">{inVoice}</span>}
        </button>
      </div>

      {open && <>
      <div className="chat-list" ref={listRef}>
        {messages.length === 0 && <div className="muted small chat-empty">{t('Fala com o teu grupo aqui.')}</div>}
        {messages.map(m => (
          <div key={m.key} className={`chat-msg ${m.id === selfId ? 'self' : ''}`}>
            <b>{m.name}</b>
            <span>{m.text}</span>
          </div>
        ))}
      </div>

      <form className="chat-input" onSubmit={send}>
        <input value={text} maxLength={120} placeholder={t('Escreve uma mensagem…')} onChange={e => setText(e.target.value)} />
        <button className="btn small" disabled={!text.trim()}>{t('Enviar')}</button>
      </form>
      </>}
      {voiceOn && <div className="muted small voice-hint">{t('Fala com a tecla de voz do FiveM (N).')}</div>}
    </section>
  )
}
