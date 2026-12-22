import React, { useEffect, useMemo, useRef, useState } from 'react';
import { useAppDispatch, useAppSelector } from '../../store';
import { selectItemAmount, selectLeftInventory, selectRightInventory, setCraftXp } from '../../store/inventory';
import { CraftXp, Inventory, SlotWithItem } from '../../typings';
import { getItemUrl, isSlotWithItem } from '../../helpers';
import { getGridWidth, getVisibleRows } from '../../helpers/grid';
import { Items } from '../../store/items';
import { Locale } from '../../store/locale';
import { craftItem } from '../../thunks/craftItem';
import useNuiEvent from '../../hooks/useNuiEvent';

const labelOf = (name: string, metadata?: { label?: string }) => metadata?.label || Items[name]?.label || name;

/** Quantos exemplares de cada ingrediente o jogador tem (ferramentas com durabilidade: nº de itens utilizáveis). */
const countOwned = (left: Inventory, name: string, need: number) => {
  let total = 0;

  for (const slot of left.items) {
    if (!isSlotWithItem(slot) || slot.name !== name) continue;

    if (need < 1) {
      if (slot.metadata?.durability === undefined || slot.metadata.durability >= need * 100) total += 1;
    } else {
      total += slot.count;
    }
  }

  return total;
};

const CraftingPanel: React.FC = () => {
  const dispatch = useAppDispatch();
  const inventory = useAppSelector(selectRightInventory);
  const left = useAppSelector(selectLeftInventory);
  const amount = useAppSelector(selectItemAmount);
  const [index, setIndex] = useState(0);
  const [locked, setLocked] = useState(false);
  const [hoverCraft, setHoverCraft] = useState(false);
  const timer = useRef<number | null>(null);

  const recipes = useMemo(() => inventory.items.filter((item): item is SlotWithItem => isSlotWithItem(item)), [inventory.items]);
  const recipe = recipes[Math.min(index, Math.max(recipes.length - 1, 0))];
  const xpData: CraftXp | undefined = inventory.xp;
  // XP pessoal da skill desta receita (cada receita pode ter a sua)
  const xp: CraftXp | undefined = (recipe?.skill && xpData?.skills?.[recipe.skill]) || xpData;
  const level = xp?.level ?? 1;
  // XP do job (partilhado pelo job do jogador)
  const jobSkill = recipe?.jobSkill ?? recipe?.skill ?? xpData?.skill;
  const jobInfo: CraftXp | undefined = recipe && (recipe.jobLevel || recipe.jobXp) && jobSkill ? xpData?.job?.skills?.[jobSkill] : undefined;
  // receita só de job (tem XP/nível de job e nenhum XP/nível pessoal): mostra apenas a barra do job
  const jobOnly = !!recipe && !!(recipe.jobXp || recipe.jobLevel) && !recipe.xp && !recipe.level;
  const showPersonal = !jobOnly;
  const count = amount > 0 ? amount : 1;

  // mesmo tamanho do inventário do jogador (colunas x linhas definidas na config)
  const cols = getGridWidth(left);
  const rows = getVisibleRows(left);

  useNuiEvent<CraftXp>('craftXp', (data) => dispatch(setCraftXp(data)));

  useEffect(() => {
    setIndex(0);
    setLocked(false);
  }, [inventory.id, inventory.index]);

  useEffect(
    () => () => {
      if (timer.current) window.clearTimeout(timer.current);
    },
    []
  );

  // influência territorial: acesso mínimo + ingredientes/duração do escalão atingido
  const rawInf = recipe?.influence;
  const inf = typeof rawInf === 'string' ? { zone: rawInf, access: 1, min: undefined, tiers: undefined } : rawInf;
  const infValue = inf ? xpData?.territories?.[inf.zone]?.influence ?? 0 : 0;
  const infAccess = inf?.access ?? inf?.min;
  const infOk = !infAccess || infValue >= infAccess;
  let activeIngredients = recipe?.ingredients;
  let duration = recipe?.duration ?? 3000;

  if (inf?.tiers) {
    let best = -1;

    for (const tier of inf.tiers) {
      const from = tier.from ?? 0;

      if (infValue >= from && from > best) {
        best = from;
        activeIngredients = tier.ingredients ?? recipe?.ingredients;
        duration = tier.duration ?? recipe?.duration ?? 3000;
      }
    }
  }

  const ingredients = useMemo(() => {
    if (!activeIngredients) return [];

    return (Object.entries(activeIngredients) as [string, number][]).map(([name, need]) => {
      const total = need < 1 ? 1 : need * count;
      const owned = countOwned(left, name, need);

      return { name, need, total, owned, ok: owned >= total };
    });
  }, [activeIngredients, left, count]);

  const rawCount: unknown = recipe?.count;
  const outCount = typeof rawCount === 'number' ? `x${rawCount}` : Array.isArray(rawCount) ? `x${rawCount[0]}-${rawCount[1]}` : '';
  const requiredLevel = recipe?.level ?? 1;
  const levelOk = level >= requiredLevel;
  const requiredJobLevel = recipe?.jobLevel ?? 0;
  const jobLevelOk = !requiredJobLevel || (jobInfo?.level ?? 1) >= requiredJobLevel;
  const hasAll = ingredients.every((ingredient) => ingredient.ok);
  const canCraft = !!recipe && levelOk && jobLevelOk && infOk && hasAll && !locked;

  const move = (dir: number) => {
    if (recipes.length === 0) return;
    setIndex((prev) => (prev + dir + recipes.length) % recipes.length);
    setLocked(false);
  };

  const craft = (auto = false) => {
    if (!canCraft || !recipe) return;

    setHoverCraft(false);
    dispatch(craftItem({ fromSlot: recipe.slot, fromType: inventory.type, toType: 'player', count, auto }));

    // anti duplo-clique; o inventário fecha-se durante a barra de progresso (o servidor também valida tudo)
    setLocked(true);
    timer.current = window.setTimeout(() => setLocked(false), 800);
  };

  // Enter com o rato sobre o botão: craft contínuo (para quando cancelares a barra ou faltarem materiais)
  useEffect(() => {
    if (!hoverCraft) return;

    const onKey = (event: KeyboardEvent) => {
      if (event.key !== 'Enter' || event.repeat) return;

      event.preventDefault();
      craft(true);
    };

    window.addEventListener('keydown', onKey);

    return () => window.removeEventListener('keydown', onKey);
  });

  const pctOf = (info?: CraftXp) =>
    info ? (info.next ? Math.min(100, ((info.xp - info.current) / Math.max(1, info.next - info.current)) * 100) : 100) : 0;
  const pct = pctOf(xp);
  const jobPct = pctOf(jobInfo);

  return (
    <div className="inventory-grid-wrapper craft-wrapper" style={{ ['--cols' as string]: cols, ['--rows' as string]: rows } as React.CSSProperties}>
      <div>
        <div className="inventory-grid-header-wrapper">
          <p>
            {inventory.label}
            {jobInfo && ` - ${xpData?.job?.label || xpData?.job?.name || ''}`}
          </p>
          <p>
            {xp && showPersonal && (
              <>
                {Locale.ui_craft_level || 'Nível'} {xp.level}
                {xp.next ? ` · ${xp.xp - xp.current}/${xp.next - xp.current} XP` : ' · MAX'}
              </>
            )}
            {xp && showPersonal && jobInfo && ' | '}
            {jobInfo && (
              <>
                {Locale.ui_craft_level || 'Nível'} {jobInfo.level}
                {jobInfo.next ? ` · ${jobInfo.xp - jobInfo.current}/${jobInfo.next - jobInfo.current} XP` : ' · MAX'}
              </>
            )}
          </p>
        </div>
        {xp && showPersonal && (
          <div className="craft-xp-bar">
            <div style={{ width: `${pct}%` }} />
          </div>
        )}
        {jobInfo && (
          <div className="craft-xp-bar craft-xp-job">
            <div style={{ width: `${jobPct}%` }} />
          </div>
        )}
      </div>

      <div className="craft-body">
        {!recipe ? (
          <p className="craft-empty">{Locale.ui_craft_empty || 'Sem receitas'}</p>
        ) : (
          <>
            <div className="craft-topbar">
              <span>
                {Locale.ui_craft_page || 'Página'}: {Math.min(index, recipes.length - 1) + 1}/{recipes.length}
              </span>
              <span>⏳ {Math.round(duration / 100) / 10}s</span>
              {xp && showPersonal && <span>+{recipe.xp ?? 0} XP</span>}
              {!!recipe.jobXp && <span>+{recipe.jobXp} {Locale.ui_craft_job || 'Job'} XP</span>}
            </div>

            <div className="craft-carousel">
              <button className="craft-arrow" onClick={() => move(-1)} aria-label="prev">
                ‹
              </button>
              <div className={`craft-slot craft-slot-main${levelOk && jobLevelOk && infOk ? '' : ' craft-slot-locked'}`}>
                <span className="craft-slot-number">{outCount}</span>
                <div className="craft-slot-image" style={{ backgroundImage: `url(${getItemUrl(recipe)})` }} />
                <div className="craft-slot-label">{labelOf(recipe.name, recipe.metadata)}</div>
              </div>
              <button className="craft-arrow" onClick={() => move(1)} aria-label="next">
                ›
              </button>
            </div>

            {!levelOk && (
              <p className="craft-level-warning">
                {(Locale.ui_craft_level_low || 'Precisas de nível {0}').replace('{0}', String(requiredLevel))}
              </p>
            )}

            {!jobLevelOk && (
              <p className="craft-level-warning">
                {(Locale.ui_craft_job_level_low || 'O job precisa de nível {0}').replace('{0}', String(requiredJobLevel))}
              </p>
            )}

            {!infOk && inf && (
              <p className="craft-level-warning">
                {(Locale.ui_craft_influence_low || 'Precisas de {0}% de influência em {1}')
                  .replace('{0}', String(infAccess))
                  .replace('{1}', xpData?.territories?.[inf.zone]?.label || inf.zone)}
              </p>
            )}

            <button
              className="craft-button"
              disabled={!canCraft}
              onClick={() => craft()}
              onMouseEnter={() => setHoverCraft(true)}
              onMouseLeave={() => setHoverCraft(false)}
              title={Locale.ui_craft_auto_hint || 'Enter: craftar em contínuo'}
            >
              {Locale.ui_craft || 'Craftar'}
              {count > 1 ? ` x${count}` : ''}
            </button>
            {hoverCraft && canCraft && <p className="craft-auto-hint">{Locale.ui_craft_auto_hint || 'Enter: craftar em contínuo'}</p>}

            <p className="craft-needs-title">{Locale.ui_craft_needs || 'Ingredientes'}</p>
            <div className="craft-ingredients">
              {ingredients.map((ingredient) => (
                <div
                  key={ingredient.name}
                  className={`craft-slot${ingredient.ok ? '' : ' craft-slot-missing'}`}
                  title={labelOf(ingredient.name)}
                >
                  <span className="craft-slot-number">
                    {ingredient.need < 1 ? `${Math.round(ingredient.need * 100)}%` : `${ingredient.owned}/${ingredient.total}`}
                  </span>
                  <div className="craft-slot-image" style={{ backgroundImage: `url(${getItemUrl(ingredient.name)})` }} />
                  <div className="craft-slot-label">{labelOf(ingredient.name)}</div>
                </div>
              ))}
            </div>
          </>
        )}
      </div>
    </div>
  );
};

export default CraftingPanel;
