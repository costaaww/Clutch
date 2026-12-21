import React, { useEffect, useMemo, useState } from 'react';
import { useAppSelector } from '../../store';
import { selectLeftInventory, selectRightInventory } from '../../store/inventory';
import { getGridHeight, getGridWidth } from '../../helpers/grid';
import { getItemUrl } from '../../helpers';
import { fetchNui } from '../../utils/fetchNui';
import { Items } from '../../store/items';
import { Locale } from '../../store/locale';
import { MarketListing, MarketResult, MarketState } from '../../typings';

type Tab = 'buy' | 'sell' | 'mine';
type Filter = 'all' | 'weapons' | 'other';

/** Marketplace: comprar anúncios, vender itens do inventário e gerir os meus anúncios e ganhos. */
const MarketPanel: React.FC = () => {
  const inventory = useAppSelector(selectRightInventory);
  const left = useAppSelector(selectLeftInventory);
  const cols = getGridWidth(left);
  const rows = getGridHeight(left);

  const [state, setState] = useState<MarketState | undefined>(inventory.market);
  const [tab, setTab] = useState<Tab>('buy');
  const [filter, setFilter] = useState<Filter>('all');
  const [search, setSearch] = useState('');
  const [selected, setSelected] = useState<number | null>(null);
  const [qty, setQty] = useState('1');
  const [slot, setSlot] = useState<number | null>(null);
  const [count, setCount] = useState('1');
  const [price, setPrice] = useState('');
  const [message, setMessage] = useState<{ ok: boolean; text: string } | null>(null);
  const [pending, setPending] = useState(false);

  useEffect(() => {
    setState(inventory.market);
  }, [inventory.market]);

  const listings = useMemo(() => {
    const term = search.trim().toLowerCase();

    return (state?.listings ?? []).filter(
      (l) =>
        (filter === 'all' || (filter === 'weapons' ? l.weapon : !l.weapon)) &&
        (!term || l.label.toLowerCase().includes(term) || l.seller.toLowerCase().includes(term)),
    );
  }, [state, filter, search]);

  const sellable = useMemo(() => left.items.filter((item) => item.name && (item.count ?? 0) > 0), [left.items]);

  if (!state) return null;

  const money = (value: number) => `${value.toLocaleString('en-us')}${state.currency}`;
  const stop = (event: React.KeyboardEvent) => event.stopPropagation();

  const run = async (action: string, a?: unknown, b?: unknown, c?: unknown) => {
    if (pending) return false;

    setPending(true);

    const result = await fetchNui<MarketResult>('marketAction', { action, a, b, c });

    setPending(false);

    if (!result) return false;

    if (result.state) setState(result.state);
    if (result.message) setMessage({ ok: result.ok, text: result.message });

    return result.ok;
  };

  const picked = sellable.find((item) => item.slot === slot);
  const pickedStack =
    !!picked && Items[picked.name as string]?.stack !== false && !String(picked.name).toUpperCase().startsWith('WEAPON_');
  const sellCount = pickedStack ? Math.max(1, Math.min(Math.floor(Number(count) || 1), picked?.count ?? 1)) : 1;
  const unit = Math.floor(Number(price) || 0);
  const total = unit * sellCount;
  const gain = total - Math.floor(total * state.fee);

  const card = (l: MarketListing, own: boolean) => {
    const open = !own && selected === l.id;
    const buyQty = l.stack ? Math.max(1, Math.min(Math.floor(Number(qty) || 1), l.count)) : 1;

    return (
      <div
        key={l.id}
        className={`market-card${open ? ' market-card-on' : ''}${l.expired ? ' market-card-expired' : ''}`}
        onClick={() => {
          if (own) return;

          setSelected(open ? null : l.id);
          setQty('1');
        }}
      >
        <div className="market-card-image" style={{ backgroundImage: `url(${getItemUrl(l.name)})` }}>
          {l.count > 1 && <span className="market-card-count">{l.count.toLocaleString('en-us')}x</span>}
        </div>
        <div className="market-card-info">
          <span className="market-card-label">{l.label}</span>
          <span className="market-card-sub">
            {own ? (l.expired ? Locale.ui_market_expired || 'Expirado' : l.info || '') : `${l.seller}${l.info ? ` · ${l.info}` : ''}`}
          </span>
        </div>
        <div className="market-card-side" onClick={(event) => open && event.stopPropagation()}>
          <b>
            {money(l.price)}
            {l.stack && <small>/{Locale.ui_market_unit || 'un'}</small>}
          </b>
          {l.stack && l.count > 1 && !open && (
            <span className="market-card-sub">
              {Locale.ui_market_total || 'Total'}: {money(l.price * l.count)}
            </span>
          )}
          {own ? (
            <button className="market-small" disabled={pending} onClick={() => run('cancel', l.id)}>
              {Locale.ui_market_cancel || 'Cancelar'}
            </button>
          ) : (
            open && (
              <div className="market-buy-row">
                {l.stack && l.count > 1 && (
                  <>
                    <input
                      type="number"
                      min={1}
                      max={l.count}
                      value={qty}
                      onChange={(event) => setQty(event.target.value)}
                      onKeyDown={stop}
                    />
                    <button className="market-small" onClick={() => setQty(String(l.count))}>
                      {Locale.ui_market_max || 'Máx'}
                    </button>
                  </>
                )}
                <button
                  className="market-small market-buy"
                  disabled={pending}
                  onClick={async () => {
                    if (await run('buy', l.id, buyQty)) setSelected(null);
                  }}
                >
                  {Locale.ui_market_buy || 'Comprar'} {money(l.price * buyQty)}
                </button>
              </div>
            )
          )}
        </div>
      </div>
    );
  };

  return (
    <div
      className="inventory-grid-wrapper market-wrapper"
      style={{ ['--cols' as string]: cols, ['--rows' as string]: rows } as React.CSSProperties}
    >
      <div className="inventory-grid-header-wrapper">
        <p>{inventory.label}</p>
        <p>
          {Locale.ui_market_bank || 'Banco'}: {money(state.bank)}
        </p>
      </div>

      <div className="market-tabs">
        {(['buy', 'sell', 'mine'] as Tab[]).map((t) => (
          <button key={t} className={tab === t ? 'market-tab-on' : ''} onClick={() => setTab(t)}>
            {t === 'buy' && (Locale.ui_market_buy_tab || 'Comprar')}
            {t === 'sell' && (Locale.ui_market_sell_tab || 'Vender')}
            {t === 'mine' && `${Locale.ui_market_mine_tab || 'Meus'} (${state.mine.length})`}
          </button>
        ))}
      </div>

      {message && <p className={`market-message${message.ok ? ' market-message-ok' : ''}`}>{message.text}</p>}

      {tab === 'buy' && (
        <>
          <div className="market-toolbar">
            <input
              placeholder={Locale.ui_market_search || 'Pesquisar'}
              value={search}
              onChange={(event) => setSearch(event.target.value)}
              onKeyDown={stop}
            />
            {(['all', 'weapons', 'other'] as Filter[]).map((f) => (
              <button key={f} className={filter === f ? 'market-chip-on' : ''} onClick={() => setFilter(f)}>
                {f === 'all' && (Locale.ui_market_all || 'Tudo')}
                {f === 'weapons' && (Locale.ui_market_weapons || 'Armas')}
                {f === 'other' && (Locale.ui_market_other || 'Outros')}
              </button>
            ))}
          </div>
          <div className="market-list">
            {listings.length === 0 && <p className="market-empty">{Locale.ui_market_empty || 'Sem anúncios'}</p>}
            {listings.map((l) => card(l, false))}
          </div>
        </>
      )}

      {tab === 'sell' && (
        <div className="market-list">
          <p className="market-hint">{Locale.ui_market_sell_hint}</p>
          <div className="market-picker">
            {sellable.map((item) => (
              <button
                key={item.slot}
                className={`market-pick${slot === item.slot ? ' market-pick-on' : ''}`}
                title={item.metadata?.label || Items[item.name as string]?.label || item.name}
                style={{ backgroundImage: `url(${getItemUrl(item.name as string)})` }}
                onClick={() => {
                  setSlot(item.slot);
                  setCount('1');
                }}
              >
                {(item.count ?? 0) > 1 && <span>{item.count}</span>}
              </button>
            ))}
          </div>
          {picked && (
            <div className="market-form">
              <p className="market-form-title">{picked.metadata?.label || Items[picked.name as string]?.label || picked.name}</p>
              <div className="market-form-row">
                {pickedStack && (picked.count ?? 1) > 1 && (
                  <>
                    <input
                      type="number"
                      min={1}
                      max={picked.count}
                      placeholder={Locale.ui_market_count || 'Quantidade'}
                      value={count}
                      onChange={(event) => setCount(event.target.value)}
                      onKeyDown={stop}
                    />
                    <button className="market-small" onClick={() => setCount(String(picked.count))}>
                      {Locale.ui_market_all_units || 'Tudo'}
                    </button>
                  </>
                )}
                <input
                  type="number"
                  min={1}
                  max={state.maxPrice}
                  placeholder={pickedStack ? Locale.ui_market_unit_price || 'Preço por unidade' : Locale.ui_market_price || 'Preço'}
                  value={price}
                  onChange={(event) => setPrice(event.target.value)}
                  onKeyDown={stop}
                />
              </div>
              <p className="market-hint">
                {pickedStack && sellCount > 1 && `${sellCount.toLocaleString('en-us')} × ${money(unit)} = ${money(total)} · `}
                {Locale.ui_market_you_get || 'Recebes'}: {money(Math.max(0, gain))} ({Math.round(state.fee * 100)}% {Locale.ui_market_fee || 'taxa'})
              </p>
              <button
                className="market-wide market-buy"
                disabled={pending || !price}
                onClick={async () => {
                  if (await run('sell', picked.slot, sellCount, unit)) {
                    setSlot(null);
                    setPrice('');
                    setTab('mine');
                  }
                }}
              >
                {Locale.ui_market_list || 'Pôr à venda'}
              </button>
            </div>
          )}
        </div>
      )}

      {tab === 'mine' && (
        <div className="market-list">
          <div className="market-earnings">
            <p>
              <span>{Locale.ui_market_earnings || 'Ganhos por recolher'}</span>
              <b>{money(state.earnings)}</b>
            </p>
            <button className="market-small market-buy" disabled={pending || state.earnings <= 0} onClick={() => run('collect')}>
              {Locale.ui_market_collect || 'Recolher'}
            </button>
          </div>
          {state.mine.length === 0 && <p className="market-empty">{Locale.ui_market_no_mine || 'Não tens anúncios'}</p>}
          {state.mine.map((l) => card(l, true))}
        </div>
      )}
    </div>
  );
};

export default MarketPanel;
