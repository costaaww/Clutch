import React, { useEffect, useMemo, useState } from 'react';
import { useAppSelector } from '../../store';
import { selectLeftInventory, selectRightInventory } from '../../store/inventory';
import { getGridWidth, getVisibleRows } from '../../helpers/grid';
import { getItemUrl, isSlotWithItem } from '../../helpers';
import { fetchNui } from '../../utils/fetchNui';
import { Items } from '../../store/items';
import { Locale } from '../../store/locale';
import { MarketListing, MarketResult, MarketState, SlotWithItem } from '../../typings';

type Tab = 'buy' | 'sell' | 'mine';

const money = (value: number) => `$${value.toLocaleString('en-us')}`;
const stop = (event: React.KeyboardEvent) => event.stopPropagation();
const componentsOf = (value: unknown): string[] => (Array.isArray(value) ? value : []);

/** Durabilidade e acessórios de uma arma. */
const WeaponDetails: React.FC<{ durability?: number; components: string[] }> = ({ durability, components }) => (
  <div className="market-details">
    {durability !== undefined && (
      <div className="market-durability">
        <span>
          {Locale.ui_market_durability || 'Durabilidade'} {Math.floor(durability)}%
        </span>
        <i>
          <b style={{ width: `${Math.max(0, Math.min(100, durability))}%` }} />
        </i>
      </div>
    )}
    <div className="market-components">
      {components.length === 0 && <span className="market-none">{Locale.ui_market_no_components || 'Sem acessórios'}</span>}
      {components.map((name) => (
        <span key={name} className="market-component" title={Items[name]?.label || name}>
          <i style={{ backgroundImage: `url(${getItemUrl(name)})` }} />
          {components.length <= 2 && (Items[name]?.label || name)}
        </span>
      ))}
    </div>
  </div>
);

/** Marketplace: comprar armas, vender as do inventário e gerir as minhas ofertas e o dinheiro por recolher. */
const MarketPanel: React.FC = () => {
  const inventory = useAppSelector(selectRightInventory);
  const left = useAppSelector(selectLeftInventory);

  const [state, setState] = useState<MarketState | undefined>(inventory.market);
  const [tab, setTab] = useState<Tab>('buy');
  const [search, setSearch] = useState('');
  const [confirming, setConfirming] = useState<number | null>(null);
  const [slot, setSlot] = useState<number | null>(null);
  const [price, setPrice] = useState('');
  const [message, setMessage] = useState<{ ok: boolean; text: string } | null>(null);
  const [pending, setPending] = useState(false);

  useEffect(() => setState(inventory.market), [inventory.market]);

  // o aviso ocupa a barra de cima e sai sozinho, para a lista não mudar de sítio
  useEffect(() => {
    if (!message) return;

    const timer = window.setTimeout(() => setMessage(null), 4000);

    return () => window.clearTimeout(timer);
  }, [message]);

  const listings = useMemo(() => {
    const term = search.trim().toLowerCase();

    return (state?.listings ?? []).filter(
      (l) => !term || l.label.toLowerCase().includes(term) || l.seller.toLowerCase().includes(term),
    );
  }, [state, search]);

  const weapons = useMemo(
    () => left.items.filter((item): item is SlotWithItem => isSlotWithItem(item) && item.name.startsWith('WEAPON_')),
    [left.items],
  );

  if (!state) return null;

  const run = async (action: string, a?: unknown, b?: unknown) => {
    if (pending) return false;

    setPending(true);

    const result = await fetchNui<MarketResult>('marketAction', { action, a, b });

    setPending(false);

    if (!result) return false;
    if (result.state) setState(result.state);
    if (result.message) setMessage({ ok: result.ok, text: result.message });

    return result.ok;
  };

  const open = (next: Tab) => {
    setTab(next);
    setMessage(null);
    setConfirming(null);
  };

  const picked = weapons.find((item) => item.slot === slot);

  const card = (l: MarketListing, own: boolean) => (
    <div key={l.id} className="market-card">
      <div className="market-card-image" style={{ backgroundImage: `url(${getItemUrl(l.name)})` }} />
      <div className="market-card-info">
        <div className="market-card-head">
          <span className="market-card-label">{l.label}</span>
          <b>{money(l.price)}</b>
        </div>
        <div className="market-card-head">
          <span className="market-card-sub">{own ? (l.sold ? Locale.ui_market_sold || 'Vendida' : '') : l.seller}</span>
          {own
            ? !l.sold && (
                <button className="market-small" disabled={pending} onClick={() => run('cancel', l.id)}>
                  {Locale.ui_market_cancel || 'Retirar'}
                </button>
              )
            : (
                <button
                  className="market-small market-buy"
                  disabled={pending || state.bank + state.cash < l.price}
                  onClick={async () => {
                    if (confirming !== l.id) return setConfirming(l.id);

                    setConfirming(null);
                    await run('buy', l.id);
                  }}
                >
                  {confirming === l.id ? Locale.ui_bank_confirm || 'Confirmar' : Locale.ui_market_buy || 'Comprar'}
                </button>
              )}
        </div>
        <WeaponDetails durability={l.durability} components={componentsOf(l.components)} />
      </div>
    </div>
  );

  return (
    <div
      className="inventory-grid-wrapper market-wrapper"
      style={{ ['--cols' as string]: getGridWidth(left), ['--rows' as string]: getVisibleRows(left) } as React.CSSProperties}
    >
      <div className="inventory-grid-header-wrapper">
        <p>{inventory.label}</p>
        <p>
          {Locale.ui_bank_cash || 'Em mão'}: {money(state.cash)} · {Locale.ui_market_bank || 'Banco'}: {money(state.bank)}
        </p>
      </div>

      <div className="market-tabs">
        {(['buy', 'sell', 'mine'] as Tab[]).map((t) => (
          <button key={t} className={tab === t ? 'market-tab-on' : ''} onClick={() => open(t)}>
            {t === 'buy' && (Locale.ui_market_buy_tab || 'Comprar')}
            {t === 'sell' && (Locale.ui_market_sell_tab || 'Vender')}
            {t === 'mine' && `${Locale.ui_market_mine_tab || 'Meus'} (${state.mine.length})`}
          </button>
        ))}
      </div>

      {message && <p className={`market-message${message.ok ? ' market-message-ok' : ''}`}>{message.text}</p>}

      {tab === 'buy' && (
        <>
          {!message && (
            <input
              className="market-search"
              placeholder={Locale.ui_market_search || 'Pesquisar'}
              value={search}
              onChange={(event) => setSearch(event.target.value)}
              onKeyDown={stop}
            />
          )}
          <div className="market-list">
            {listings.length === 0 && <p className="market-empty">{Locale.ui_market_empty || 'Sem ofertas'}</p>}
            {listings.map((l) => card(l, false))}
          </div>
        </>
      )}

      {tab === 'sell' && (
        <>
          {!message && <p className="market-hint">{Locale.ui_market_sell_hint}</p>}
          {weapons.length === 0 && <p className="market-empty">{Locale.ui_market_no_weapons || 'Não tens armas no inventário'}</p>}
          <div className={`market-picker${picked ? ' market-picker-one' : ''}`}>
            {weapons.map((item) => (
              <button
                key={item.slot}
                className={`market-pick${slot === item.slot ? ' market-pick-on' : ''}`}
                title={Items[item.name]?.label || item.name}
                style={{ backgroundImage: `url(${getItemUrl(item.name)})` }}
                onClick={() => setSlot(item.slot)}
              />
            ))}
          </div>
          {picked && (
            <div className="market-form">
              <p className="market-form-title">{Items[picked.name]?.label || picked.name}</p>
              <WeaponDetails durability={picked.metadata?.durability} components={componentsOf(picked.metadata?.components)} />
              <div className="market-form-row">
                <input
                  type="number"
                  min={1}
                  max={state.maxPrice}
                  placeholder={Locale.ui_market_price || 'Preço'}
                  value={price}
                  onChange={(event) => setPrice(event.target.value)}
                  onKeyDown={stop}
                />
                <button
                  className="market-small market-buy"
                  disabled={pending || !(Number(price) >= 1)}
                  onClick={async () => {
                    if (await run('sell', picked.slot, Math.floor(Number(price)))) {
                      setSlot(null);
                      setPrice('');
                      setTab('mine');
                    }
                  }}
                >
                  {Locale.ui_market_list || 'Pôr à venda'}
                </button>
              </div>
            </div>
          )}
        </>
      )}

      {tab === 'mine' && (
        <>
          {!message && (
            <div className="market-earnings">
              <p>
                <span>{Locale.ui_market_earnings || 'Dinheiro por recolher'}</span>
                <b>{money(state.earnings)}</b>
              </p>
              <button className="market-small market-buy" disabled={pending || state.earnings <= 0} onClick={() => run('collect')}>
                {Locale.ui_market_collect || 'Recolher'}
              </button>
            </div>
          )}
          <div className="market-list">
          {state.mine.length === 0 && <p className="market-empty">{Locale.ui_market_no_mine || 'Não tens nada à venda'}</p>}
          {state.mine.map((l) => card(l, true))}
          </div>
        </>
      )}
    </div>
  );
};

export default MarketPanel;
