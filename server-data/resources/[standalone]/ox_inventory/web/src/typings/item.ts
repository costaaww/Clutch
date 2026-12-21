export type ItemData = {
  name: string;
  /** [largura, altura] em células da grelha */
  size?: [number, number];
  canRotate?: boolean;
  /** máximo por stack (undefined = sem limite) */
  limit?: number;
  /** carregador: tipo de munição e balas que traz */
  clip?: { ammo: string; rounds: number };
  /** permite editar etiqueta/nota */
  editable?: boolean;
  label: string;
  stack: boolean;
  usable: boolean;
  close: boolean;
  count: number;
  description?: string;
  buttons?: string[];
  ammoName?: string;
  image?: string;
};
