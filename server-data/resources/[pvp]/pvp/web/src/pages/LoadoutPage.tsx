import { t } from '../i18n'
import { useEffect, useState } from 'react'
import { WeaponStage } from '../components/WeaponStage'
import { weaponImage } from '../components/BuyMenu'
import type { LoadoutData, LoadoutWeapon, Result, ShopItem, WardrobeData } from '../types'

type Run = (event: string, data?: object) => Promise<Result>

/** Eventos do Loadout normal e do Loadout do torneio (server/tournament_loadout.lua: armas do torneio, tudo desbloqueado,
 *  guardado à parte e só usado nas partidas do torneio). */
const EVENTS = {
  normal: { attach: 'loadout:attach', equip: 'wardrobe:equip' },
  tournament: { attach: 'tournament:loadoutAttach', equip: 'tournament:loadoutSkin' },
}

/** Loadout: todas as armas com o nível de cada uma; dentro de cada arma, os acessórios (por nível) e as skins.
 *  tournament = sub-aba Loadout da aba Torneio (réplica com tudo desbloqueado). */
export function LoadoutPage({ run, tournament = false }: { run: Run; tournament?: boolean }) {
  const [weapons, setWeapons] = useState<LoadoutWeapon[] | null>(null)
  const [maxLevel, setMaxLevel] = useState(10)
  const [catalog, setCatalog] = useState<ShopItem[]>([])
  const [skins, setSkins] = useState<Record<string, string>>({})
  const [open, setOpen] = useState<string | null>(null)

  useEffect(() => {
    if (tournament) {
      run('tournament:loadoutGet').then(res => {
        if (!res.ok) return
        const data = res as LoadoutData & WardrobeData
        setWeapons(Array.isArray(data.weapons) ? data.weapons : [])
        setMaxLevel(data.maxLevel)
        setCatalog(Array.isArray(data.skins) ? data.skins : [])
        setSkins(data.equipped && !Array.isArray(data.equipped) ? data.equipped : {})
      })
      return
    }
    run('loadout:get').then(res => {
      if (!res.ok) return
      const data = res as LoadoutData
      setWeapons(Array.isArray(data.weapons) ? data.weapons : [])
      setMaxLevel(data.maxLevel)
    })
    run('wardrobe:get').then(res => {
      if (!res.ok) return
      const data = res as WardrobeData
      setCatalog(Array.isArray(data.skins) ? data.skins : []) // Lua envia {} para listas vazias
      setSkins(data.equipped ?? {})
    })
  }, [run, tournament])

  if (!weapons) return <p className="muted">{t('A carregar…')}</p>

  const weapon = weapons.find(w => w.id === open)
  if (weapon) {
    return (
      <WeaponDetail
        weapon={weapon}
        maxLevel={maxLevel}
        skinList={catalog.filter(i => i.weapon === weapon.id)}
        skin={skins[weapon.id] ?? ''}
        run={run}
        tournament={tournament}
        onBack={() => setOpen(null)}
        onAttach={equipped => setWeapons(list => list && list.map(w => (w.id === weapon.id ? { ...w, equipped } : w)))}
        onSkins={setSkins}
      />
    )
  }

  return (
    <div className={`lo ${tournament ? 'lo-tour' : ''}`}>
      {tournament && (
        <p className="lo-tour-note">{t('Só para as partidas do torneio: todas as skins e acessórios desbloqueados. O teu Loadout normal não muda.')}</p>
      )}
      {/* Pistolas em cima, armas principais a seguir e a faca (corpo a corpo) por baixo das principais. */}
      {(['pistol', 'primary', 'melee'] as const).filter(cat => weapons.some(w => w.category === cat)).map(cat => (
        <section key={cat} className={`lo-section lo-${cat}`}>
          <h3 className="lo-kicker">{t(cat === 'pistol' ? 'Pistolas' : cat === 'primary' ? 'Armas principais' : 'Corpo a corpo')}</h3>
          <div className="lo-grid">
            {weapons.filter(w => w.category === cat).map(w => {
              const skin = catalog.find(i => i.id === skins[w.id])
              return (
                <button key={w.id} className="lo-card" onClick={() => setOpen(w.id)}>
                  <img src={skin?.icon ?? weaponImage(w.id)} alt="" draggable={false} />
                  <span className="lo-card-row">
                    <span className="lo-card-name">{t(w.label)}</span>
                    <span className="lo-card-level">{tournament ? t('Tudo desbloqueado') : t('Nível {0}', w.level)}</span>
                  </span>
                  {!tournament && <Progress weapon={w} maxLevel={maxLevel} />}
                </button>
              )
            })}
          </div>
        </section>
      ))}
    </div>
  )
}

/** Barra de XP até ao nível seguinte. */
function Progress({ weapon, maxLevel, detail }: { weapon: LoadoutWeapon; maxLevel: number; detail?: boolean }) {
  const max = weapon.level >= maxLevel || weapon.to == null
  const pct = max ? 100 : ((weapon.xp - weapon.from) / (weapon.to! - weapon.from)) * 100
  return (
    <span className="lo-progress">
      {detail && (
        <span className="lo-progress-row">
          <span>{max ? t('Nível máximo') : t('Para o nível {0}', weapon.level + 1)}</span>
          {!max && <span className="muted">{weapon.xp - weapon.from} / {weapon.to! - weapon.from} XP</span>}
        </span>
      )}
      <span className="lo-bar"><span style={{ width: `${pct}%` }} /></span>
    </span>
  )
}

interface DetailProps {
  weapon: LoadoutWeapon
  maxLevel: number
  /** Todas as skins desta arma (as não compradas só se podem ver). */
  skinList: ShopItem[]
  /** Skin equipada (item id; '' = de origem). */
  skin: string
  run: Run
  tournament: boolean
  onBack: () => void
  onAttach: (equipped: Record<string, string>) => void
  onSkins: (equipped: Record<string, string>) => void
}

/** Escolha em pré-visualização: um acessório (slot + id; id '' = nenhum) ou uma skin. Só se aplica com o botão. */
type Pick = { slot: string; id: string } | null

function WeaponDetail({ weapon, maxLevel, skinList, skin, run, tournament, onBack, onAttach, onSkins }: DetailProps) {
  const ev = EVENTS[tournament ? 'tournament' : 'normal']
  // Compradas primeiro; dentro de cada grupo, pela ordem do catálogo.
  const skinsSorted = [...skinList].sort((a, b) => Number(!!b.owned) - Number(!!a.owned))
  const ownedCount = skinList.filter(i => i.owned).length
  const [tab, setTab] = useState<'attachments' | 'skins'>('attachments')
  const [pick, setPick] = useState<Pick>(null)
  const [skinPick, setSkinPick] = useState(skin)
  const [busy, setBusy] = useState(false)

  // O clone mostra os acessórios equipados com a escolha atual por cima (mesmo bloqueada: só para ver).
  const preview = { ...weapon.equipped }
  if (pick) {
    if (pick.id) preview[pick.slot] = pick.id
    else delete preview[pick.slot]
  }

  const option = pick && weapon.slots.find(s => s.id === pick.slot)?.options.find(o => o.id === pick.id)
  const locked = !!option && option.level > weapon.level
  const pickEquipped = !!pick && (weapon.equipped[pick.slot] ?? '') === pick.id

  const apply = async () => {
    if (!pick || busy || locked || pickEquipped) return
    setBusy(true)
    const res = (await run(ev.attach, { weapon: weapon.id, slot: pick.slot, attachment: pick.id || undefined })) as Result & { equipped?: Record<string, string> }
    setBusy(false)
    if (res.ok) onAttach(res.equipped ?? {})
  }

  const picked = skinList.find(i => i.id === skinPick)
  const skinLocked = !!picked && !picked.owned

  // Clicar numa skin só a mostra na arma; equipa (e grava na base de dados) só com o botão "Equipar".
  const equipSkin = async (id = skinPick) => {
    const item = skinList.find(i => i.id === id)
    if (busy || id === skin || (!!item && !item.owned)) return
    setBusy(true)
    const res = (await run(ev.equip, { weapon: weapon.id, item: id || undefined })) as Result & { equipped?: Record<string, string> }
    setBusy(false)
    if (res.ok) onSkins(res.equipped ?? {})
  }

  const skinItem = skinList.find(i => i.id === (tab === 'skins' ? skinPick : skin))

  return (
    <>
      <WeaponStage weapon={weapon.id} skin={skinItem?.model} attachments={Object.values(preview)} layout={tournament ? 'tour' : 'side'} />
      <aside className="lo-side">
        <button className="lo-back" onClick={onBack}>‹ {t(tournament ? 'Loadout do torneio' : 'Loadout')}</button>

        <header className="lo-head">
          <h2>{t(weapon.label)}</h2>
          <span className="lo-card-level">{tournament ? t('Tudo desbloqueado') : t('Nível {0}', weapon.level)}</span>
        </header>
        {tournament
          ? <p className="lo-tour-note small">{t('Só se usa nas partidas do torneio.')}</p>
          : <Progress weapon={weapon} maxLevel={maxLevel} detail />}
        {!tournament && weapon.stats && (
          <div className="lo-stats">
            <div><b className="mono">{weapon.stats.kills}</b><span>{t('Kills')}</span></div>
            <div><b className="mono">{weapon.stats.headshots}</b><span>{t('Headshots')}</span></div>
            <div><b className="mono">{weapon.stats.kills > 0 ? Math.round((weapon.stats.headshots / weapon.stats.kills) * 100) : 0}%</b><span>HS %</span></div>
            <div><b className="mono">{weapon.stats.hits}</b><span>{t('Acertos')}</span></div>
          </div>
        )}

        <nav className="lo-tabs">
          <button className={tab === 'attachments' ? 'active' : ''} onClick={() => { setTab('attachments'); setSkinPick(skin) }}>{t('Acessórios')}</button>
          <button className={tab === 'skins' ? 'active' : ''} onClick={() => setTab('skins')}>{t('Skins')}</button>
        </nav>

        <div className="lo-body">
          {tab === 'attachments' && (
            <>
              {skin && weapon.slots.length > 0 && <p className="lo-note">{t('Com uma skin equipada, os acessórios funcionam no jogo mas ficam escondidos debaixo da skin.')}</p>}
              {weapon.slots.length === 0 && <p className="muted small">{t('Esta arma não tem acessórios.')}</p>}
              {weapon.slots.map(s => (
                <div key={s.id} className="lo-slot">
                  <h3>{t(s.label)}</h3>
                  <div className="lo-options">
                    {[{ id: '', label: 'Nenhum', level: 1 }, ...s.options].map(o => {
                      const isLocked = o.level > weapon.level
                      const equipped = (weapon.equipped[s.id] ?? '') === o.id
                      const picked = pick ? pick.slot === s.id && pick.id === o.id : false
                      return (
                        <button
                          key={o.id || 'none'}
                          className={`lo-opt ${picked ? 'picked' : ''} ${equipped ? 'equipped' : ''} ${isLocked ? 'locked' : ''}`}
                          onClick={() => setPick(picked ? null : { slot: s.id, id: o.id })}
                        >
                          <span className="lo-opt-name">{t(o.label)}</span>
                          <span className="lo-opt-state">
                            {isLocked ? `🔒 ${t('Nível {0}', o.level)}` : equipped ? `✓ ${t('Equipado')}` : ''}
                          </span>
                        </button>
                      )
                    })}
                  </div>
                </div>
              ))}
            </>
          )}

          {tab === 'skins' && (
            <>
              <div className="lo-skins">
                {[{ id: '', label: 'De origem', owned: true } as ShopItem, ...skinsSorted].map(s => (
                  <button
                    key={s.id || 'origin'}
                    className={`lo-skin ${s.id === skinPick ? 'picked' : ''} ${s.owned ? '' : 'locked'}`}
                    style={s.color ? ({ '--r': s.color } as React.CSSProperties) : undefined}
                    onClick={() => setSkinPick(s.id)}
                  >
                    <span className="lo-skin-art"><img src={s.icon ?? weaponImage(weapon.id)} alt="" draggable={false} /></span>
                    <span className="lo-opt-name">{t(s.label)}</span>
                    <span className="lo-skin-rarity">{s.rarity ? t(s.rarity) : t('Padrão')}</span>
                    {s.id === skin && <span className="lo-skin-on">✓ {t('Equipada')}</span>}
                    {s.id === skinPick && s.id !== skin && <span className="lo-skin-viewing">👁 {t('A ver')}</span>}
                    {!s.owned && <span className="lo-skin-lock" title={t('Não tens esta skin')}>🔒</span>}
                    {s.vip && <span className="lo-skin-vip" title={t('Incluído no teu VIP')}>VIP</span>}
                  </button>
                ))}
              </div>
              {ownedCount === 0 && skinList.length > 0 && <p className="muted small">{t('Ainda não tens skins para esta arma · compra na Loja.')}</p>}
              {skinList.length === 0 && <p className="muted small">{t('Ainda não há skins para esta arma.')}</p>}
            </>
          )}
        </div>

        <footer className="lo-foot">
          {tab === 'attachments' ? (
            pick ? (
              <>
                <div className="lo-foot-info">
                  <b>{t(option?.label ?? 'Nenhum')}</b>
                  <span className="muted small">{t(weapon.slots.find(s => s.id === pick.slot)?.label ?? '')}</span>
                </div>
                <button className="btn" disabled={busy || locked || pickEquipped} onClick={apply}>
                  {locked ? `🔒 ${t('Nível {0}', option!.level)}` : t(pickEquipped ? 'Equipado' : 'Equipar')}
                </button>
              </>
            ) : (
              <span className="muted small">{t('Escolhe um acessório para o ver na arma.')}</span>
            )
          ) : (
            <>
              <div className="lo-foot-info">
                <b>{t(picked?.label ?? 'De origem')}</b>
                <span className="muted small">{skinLocked ? t('Compra na Loja para equipar') : skinPick === skin ? t('Equipada nesta arma') : t('Só a ver · carrega em Equipar para a usar no jogo')}</span>
              </div>
              <button className={`btn ${skinPick !== skin && !skinLocked ? 'lo-equip-cta' : ''}`} disabled={busy || skinPick === skin || skinLocked} onClick={() => equipSkin()}>
                {skinLocked ? `🔒 ${t('Não comprada')}` : t(skinPick === skin ? 'Equipada' : 'Equipar')}
              </button>
            </>
          )}
        </footer>
      </aside>
    </>
  )
}
