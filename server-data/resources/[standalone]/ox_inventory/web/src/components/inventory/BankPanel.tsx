import React, { useEffect, useMemo, useState } from 'react';
import { useAppSelector } from '../../store';
import { selectLeftInventory, selectRightInventory } from '../../store/inventory';
import { getGridWidth, getVisibleRows } from '../../helpers/grid';
import { fetchNui } from '../../utils/fetchNui';
import { Locale } from '../../store/locale';
import { BankResult, BankState, BankTransaction } from '../../typings';

type Mode = 'deposit' | 'withdraw' | 'transfer';
type Tab = 'operations' | 'history' | 'access';

const TYPE_LABEL = {
  personal: 'ui_bank_personal',
  society: 'ui_bank_business',
  friend: 'ui_bank_shared',
} as const;

const formatTime = (unix: number) => {
  const d = new Date(unix * 1000);
  const p = (n: number) => String(n).padStart(2, '0');

  return `${p(d.getDate())}/${p(d.getMonth() + 1)} ${p(d.getHours())}:${p(d.getMinutes())}`;
};

/** Banco: contas (pessoal, empresa, partilhadas), depositar/levantar/transferir, movimentos e acessos. */
const BankPanel: React.FC = () => {
  const inventory = useAppSelector(selectRightInventory);
  const left = useAppSelector(selectLeftInventory);
  const cols = getGridWidth(left);
  const rows = getVisibleRows(left);

  const [state, setState] = useState<BankState | undefined>(inventory.bank);
  const [accountId, setAccountId] = useState('personal');
  const [tab, setTab] = useState<Tab>('operations');
  const [mode, setMode] = useState<Mode | null>(null);
  const [amount, setAmount] = useState('');
  const [target, setTarget] = useState('');
  const [note, setNote] = useState('');
  const [grant, setGrant] = useState('');
  const [message, setMessage] = useState<{ ok: boolean; text: string } | null>(null);
  const [pending, setPending] = useState(false);

  // o servidor volta a mandar o painel (reabertura): volta ao estado inicial
  useEffect(() => {
    setState(inventory.bank);
  }, [inventory.bank]);

  const currency = state?.currency ?? '€';
  const account = useMemo(
    () => state?.accounts.find((a) => a.id === accountId) ?? state?.accounts[0],
    [state, accountId],
  );

  useEffect(() => {
    if (account && account.id !== accountId) setAccountId(account.id);
  }, [account, accountId]);

  if (!state || !account) return null;

  const money = (value: number) => {
    const text = value.toLocaleString('en-us');

    return currency === '$' ? `$${text}` : `${text}${currency}`;
  };

  const apply = (result: BankResult | undefined) => {
    setPending(false);

    if (!result) return;

    if (result.state) setState(result.state);
    if (result.message) setMessage({ ok: result.ok, text: result.message });

    return result.ok;
  };

  const submit = async () => {
    if (!mode || pending) return;

    setPending(true);

    const ok = apply(
      await fetchNui<BankResult>('bankAction', {
        action: mode,
        account: account.id,
        amount: Number(amount),
        target: Number(target),
        note,
      }),
    );

    if (ok) {
      setMode(null);
      setAmount('');
      setNote('');
    }
  };

  const doGrant = async () => {
    if (pending || !grant) return;

    setPending(true);

    if (apply(await fetchNui<BankResult>('bankGrant', { target: Number(grant) }))) setGrant('');
  };

  /** `owner` = sair de uma conta partilhada; `guest` = retirar o acesso de alguém à minha conta */
  const revoke = async (payload: { owner?: string; guest?: string }) => {
    if (pending) return;

    setPending(true);
    apply(await fetchNui<BankResult>('bankRevoke', payload));
  };

  const owner = account.id.startsWith('friend:') ? account.id.slice(7) : undefined;
  const stop = (event: React.KeyboardEvent) => event.stopPropagation();
  const actions: { mode: Mode; label: string }[] = [
    { mode: 'deposit', label: Locale.ui_bank_deposit || 'Depositar' },
    { mode: 'withdraw', label: Locale.ui_bank_withdraw || 'Levantar' },
    { mode: 'transfer', label: Locale.ui_bank_transfer || 'Transferir' },
  ];

  const kindLabel = (t: BankTransaction) =>
    ({
      deposit: Locale.ui_bank_t_deposit || 'Depósito',
      withdraw: Locale.ui_bank_t_withdraw || 'Levantamento',
      purchase: Locale.ui_bank_t_purchase || 'Compra',
      transfer_in: Locale.ui_bank_t_transfer_in || 'Recebido',
      transfer_out: Locale.ui_bank_t_transfer_out || 'Enviado',
    })[t.kind];

  const incoming = (t: BankTransaction) => t.kind === 'deposit' || t.kind === 'transfer_in';

  return (
    <div
      className="inventory-grid-wrapper bank-wrapper"
      style={{ ['--cols' as string]: cols, ['--rows' as string]: rows } as React.CSSProperties}
    >
      <div className="inventory-grid-header-wrapper">
        <p>{inventory.label}</p>
        <p>
          {Locale.ui_bank_your_id || 'O teu ID'}: {state.pid ? `#${state.pid}` : '-'}
        </p>
      </div>

      <div className="bank-accounts">
        {state.accounts.map((a) => (
          <button
            key={a.id}
            className={`bank-account${a.id === account.id ? ' bank-account-on' : ''}`}
            onClick={() => {
              setAccountId(a.id);
              setMode(null);
              setMessage(null);
            }}
          >
            <span className="bank-account-type">{Locale[TYPE_LABEL[a.type]] || a.type}</span>
            <span className="bank-account-name">{a.label}</span>
            <b className="bank-account-balance">{money(a.balance)}</b>
          </button>
        ))}
      </div>

      <div className="bank-tabs">
        {(['operations', 'history', 'access'] as Tab[]).map((t) => (
          <button key={t} className={tab === t ? 'bank-tab-on' : ''} onClick={() => { setTab(t); setMessage(null); }}>
            {t === 'operations' && (Locale.ui_bank_accounts || 'Contas')}
            {t === 'history' && (Locale.ui_bank_history || 'Movimentos')}
            {t === 'access' && (Locale.ui_bank_access || 'Acessos')}
          </button>
        ))}
      </div>

      <div className="bank-body">
        {message && <p className={`bank-message${message.ok ? ' bank-message-ok' : ''}`}>{message.text}</p>}

        {tab === 'operations' && (
          <>
            <div className="bank-summary">
              <p>
                <span>{Locale.ui_bank_balance || 'Saldo'}</span>
                <b>{money(account.balance)}</b>
              </p>
              <p>
                <span>{Locale.ui_bank_cash || 'Em mão'}</span>
                <b>{money(state.cash)}</b>
              </p>
            </div>

            <div className="bank-actions">
              {actions.map((a) => (
                <button
                  key={a.mode}
                  className={mode === a.mode ? 'bank-action-on' : ''}
                  onClick={() => {
                    setMode(mode === a.mode ? null : a.mode);
                    setMessage(null);
                  }}
                >
                  {a.label}
                </button>
              ))}
            </div>

            {mode && (
              <div className="bank-form">
                <div className="bank-form-row">
                  <input
                    type="number"
                    min={1}
                    autoFocus
                    placeholder={Locale.ui_bank_amount || 'Valor'}
                    value={amount}
                    onChange={(event) => setAmount(event.target.value)}
                    onKeyDown={(event) => {
                      stop(event);
                      if (event.key === 'Enter') submit();
                    }}
                  />
                  {mode === 'transfer' && (
                    <input
                      type="number"
                      min={1}
                      placeholder={Locale.ui_bank_target || 'ID fixo do jogador'}
                      value={target}
                      onChange={(event) => setTarget(event.target.value)}
                      onKeyDown={stop}
                    />
                  )}
                </div>
                {mode === 'transfer' && (
                  <input
                    maxLength={60}
                    placeholder={Locale.ui_bank_note || 'Descrição (opcional)'}
                    value={note}
                    onChange={(event) => setNote(event.target.value)}
                    onKeyDown={stop}
                  />
                )}
                <div className="bank-form-buttons">
                  <button
                    onClick={() => {
                      const max = mode === 'deposit' ? state.cash : account.balance;
                      setAmount(String(max));
                    }}
                  >
                    {Locale.ui_bank_all || 'Tudo'}
                  </button>
                  <button className="bank-confirm" disabled={pending || !amount} onClick={submit}>
                    {Locale.ui_bank_confirm || 'Confirmar'}
                  </button>
                  <button onClick={() => setMode(null)}>{Locale.ui_bank_cancel || 'Cancelar'}</button>
                </div>
              </div>
            )}
          </>
        )}

        {tab === 'history' && (
          <div className="bank-history">
            {account.history.length === 0 && <p className="bank-empty">{Locale.ui_bank_empty || 'Sem movimentos'}</p>}
            {account.history.map((t, index) => (
              <div key={index} className="bank-row">
                <div className="bank-row-info">
                  <span className="bank-row-kind">{kindLabel(t)}</span>
                  <span className="bank-row-sub">
                    {t.other &&
                      `${t.kind === 'transfer_in' ? Locale.ui_bank_from || 'de' : Locale.ui_bank_to || 'para'} ${t.other}`}
                    {t.other && t.note ? ' · ' : ''}
                    {t.note}
                    {!t.other && !t.note ? formatTime(t.time) : ''}
                  </span>
                </div>
                <div className="bank-row-amount">
                  <b className={incoming(t) ? 'bank-in' : 'bank-out'}>
                    {incoming(t) ? '+' : '-'}
                    {money(t.amount)}
                  </b>
                  {(t.other || t.note) && <span>{formatTime(t.time)}</span>}
                </div>
              </div>
            ))}
          </div>
        )}

        {tab === 'access' && (
          <div className="bank-access">
            {owner ? (
              <>
                <p className="bank-hint">{account.label}</p>
                <button className="bank-wide" disabled={pending} onClick={() => revoke({ owner })}>
                  {Locale.ui_bank_leave || 'Sair'}
                </button>
              </>
            ) : (
              <>
                <p className="bank-hint">{Locale.ui_bank_share_hint}</p>
                <div className="bank-grant">
                  <input
                    type="number"
                    min={1}
                    placeholder={Locale.ui_bank_target || 'ID fixo do jogador'}
                    value={grant}
                    onChange={(event) => setGrant(event.target.value)}
                    onKeyDown={(event) => {
                      stop(event);
                      if (event.key === 'Enter') doGrant();
                    }}
                  />
                  <button disabled={pending || !grant || state.shared.length >= state.maxShared} onClick={doGrant}>
                    {Locale.ui_bank_grant || 'Dar acesso'}
                  </button>
                </div>
                {state.shared.length === 0 && (
                  <p className="bank-empty">{Locale.ui_bank_shared_none || 'Ninguém tem acesso'}</p>
                )}
                {state.shared.map((s) => (
                  <div key={s.identifier} className="bank-row">
                    <div className="bank-row-info">
                      <span className="bank-row-kind">
                        {s.name}
                        {s.pid ? ` (#${s.pid})` : ''}
                      </span>
                      <span className="bank-row-sub">{Locale.ui_bank_shared_with || 'Com acesso'}</span>
                    </div>
                    <button className="bank-small" disabled={pending} onClick={() => revoke({ guest: s.identifier })}>
                      {Locale.ui_bank_revoke || 'Retirar'}
                    </button>
                  </div>
                ))}
              </>
            )}
          </div>
        )}
      </div>
    </div>
  );
};

export default BankPanel;
