import { useState } from 'react'

/** Avatar do Discord do jogador. Sem avatar (ou se a imagem falhar), mostra a inicial do nome. */
export function Avatar({ src, name, size = 28 }: { src?: string; name: string; size?: number }) {
  const [failed, setFailed] = useState<string>()
  const style = { width: size, height: size, fontSize: Math.round(size * 0.45) }
  return src && failed !== src
    ? <img className="avatar" src={src} alt="" style={style} draggable={false} onError={() => setFailed(src)} />
    : <span className="avatar" style={style} aria-hidden="true">{name.slice(0, 1).toUpperCase()}</span>
}