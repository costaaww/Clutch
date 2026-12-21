import React, { useEffect, useRef, useState } from 'react';
import useNuiEvent from '../../hooks/useNuiEvent';
import { Locale } from '../../store/locale';
import { TerritoryData } from '../../typings';

/** Caixa pequena ao entrar numa zona: quem domina e o progresso (influência). */
const TerritoryHud: React.FC = () => {
  const [data, setData] = useState<TerritoryData | null>(null);
  const [shown, setShown] = useState(false);
  const last = useRef<TerritoryData | null>(null);

  useNuiEvent<TerritoryData | false>('territory', (payload) => {
    if (payload) {
      last.current = payload;
      setData(payload);
      setShown(true);
    } else {
      // mantém o último estado enquanto a caixa desliza para fora
      setShown(false);
    }
  });

  useEffect(() => {
    if (shown || !data) return;

    const timer = window.setTimeout(() => setData(null), 400);

    return () => window.clearTimeout(timer);
  }, [shown, data]);

  const view = data ?? last.current;

  if (!view || (!data && !shown)) return null;

  return (
    <div className={`territory-hud${shown ? ' territory-hud-in' : ''}`}>
      <p>
        <span>{Locale.ui_territory_owner || 'Dominado'}:</span>
        <b>{view.owner ? view.ownerLabel : Locale.ui_territory_nobody_owner || 'Ninguém'}</b>
      </p>
      <p>
        <span>{Locale.ui_territory_progress || 'Progresso'}:</span>
        <b>{Math.round(view.influence)}%</b>
      </p>
      <div className="territory-hud-bar">
        <i style={{ width: `${Math.max(0, Math.min(100, view.influence))}%` }} />
      </div>
    </div>
  );
};

export default TerritoryHud;
