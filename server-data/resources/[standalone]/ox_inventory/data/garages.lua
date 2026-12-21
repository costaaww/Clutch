-- Garagens: pontos onde os jogadores guardam e retiram veículos (tabela owned_vehicles).
--
--   Garages   garagens pessoais. `location` abre a lista, `delete` é onde se guarda o veículo, `spawn` é onde aparece.
--             `type` filtra a coluna `type` de owned_vehicles (ex.: "car").
--   Impounded depósitos: lista os veículos que não estão guardados (stored 0 ou 2) e que não estão no mapa.
--   orgs      garagens de organizações, indexadas pelo nome do job. `coords` abre a lista, `deletePoint` guarda,
--             `spawnPoint` é onde aparece. Só quem tem esse job usa o ponto.
--
-- A lista (pesquisa, favoritos, nomes, estado e porta-bagagens) é a do inventário; ver "Garagem" no README.

return {
    enabled = false,

    -- distância (em metros) a que se pode usar o ponto de abrir/guardar
    useDistance = 2.5,

    -- valor cobrado no depósito (0 = grátis, como antes). Debita do dinheiro em mão e, se não chegar, do banco.
    poundPrice = 0,

    Garages = {
        [1] = {
            spawn = vector4(49.2, -879.83, 30.32, 67.07),
            delete = vector3(44.07, -871.27, 29.45),
            type = "car",
            location = vector3(56.05, -876.63, 29.66),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [3] = {
            spawn = vector4(911.43, -23.82, 78.76, 238.61),
            delete = vector3(908.01, -14.72, 77.76),
            type = "car",
            location = vector3(912.45, -15.38, 77.76),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [4] = {
            spawn = vector4(-1184.09, -1501.89, 4.38, 213.68),
            delete = vector3(-1194.0, -1499.48, 3.37),
            type = "car",
            location = vector3(-1184.34, -1509.62, 3.65),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [5] = {
            spawn = vector4(228.53, -803.56, 30.56, 161.21),
            delete = vector3(210.16, -791.13, 29.92),
            type = "car",
            location = vector3(213.72, -809.07, 30.01),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [6] = {
            spawn = vector4(-335.44, 280.51, 85.83, 173.99),
            delete = vector3(-329.25, 277.68, 85.32),
            type = "car",
            location = vector3(-340.79, 266.56, 84.68),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [8] = {
            spawn = vector4(-522.85, 52.5, 52.58, 355.72),
            delete = vector3(-526.56, 30.28, 51.58),
            type = "car",
            location = vector3(-519.06, 44.34, 51.58),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [10] = {
            spawn = vector4(-1605.37, -824.72, 10.03, 45.75),
            delete = vector3(-1608.34, -814.88, 9.03),
            type = "car",
            location = vector3(-1606.63, -829.2, 9.07),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [12] = {
            spawn = vector4(-2014.5300, -471.6511, 11.0824, 48.6233),
            delete = vector3(-2022.3545, -464.9199, 11.0830),
            type = "car",
            location = vector3(-2030.3473, -465.8428, 11.6040),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [13] = {
            spawn = vector4(-2223.8, 4230.61, 47.04, 32.51),
            delete = vector3(-2220.34, 4231.57, 46.21),
            type = "car",
            location = vector3(-2221.67, 4227.94, 46.24),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [14] = {
            spawn = vector4(44.34, -1578.26, 29.41, 319.71),
            delete = vector3(39.89, -1571.28, 28.29),
            type = "car",
            location = vector3(41.41, -1568.41, 28.29),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [15] = {
            spawn = vector4(1278.55, 3630.89, 33.04, 9.54),
            delete = vector3(1272.58, 3621.99, 32.05),
            type = "car",
            location = vector3(1284.54, 3623.32, 32.04),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [16] = {
            spawn = vector4(273.53, -332.11, 44.92, 159.47),
            delete = vector3(293.54, -345.99, 43.92),
            type = "car",
            location = vector3(275.29, -345.55, 44.17),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [17] = {
            spawn = vector4(2483.87, 4119.22, 38.06, 245.24),
            delete = vector3(2492.34, 4122.91, 37.2),
            type = "car",
            location = vector3(2478.95, 4122.97, 37.02),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [19] = {
            spawn = vector4(4455.15, -4485.24, 4.21, 206.9),
            delete = vector3(4443.4, -4485.48, 3.24),
            type = "car",
            location = vector3(4451.65, -4477.65, 3.3),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [21] = {
            spawn = vector4(219.71, 1242.25, 225.46, 192.33),
            delete = vector3(215.81, 1255.5, 224.46),
            type = "car",
            location = vector3(209.12, 1254.33, 224.46),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [22] = {
            spawn = vector4(160.61, -1285.07, 29.07, 147.62),
            delete = vector3(157.59, -1299.98, 28.19),
            type = "car",
            location = vector3(166.92, -1284.11, 28.36),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [23] = {
            spawn = vector4(-813.1, -1283.08, 5.0, 263.39),
            delete = vector3(-813.51, -1290.11, 4.0),
            type = "car",
            location = vector3(-817.34, -1291.74, 4.0),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [24] = {
            spawn = vector4(656.37, 678.63, 128.91, 167.92),
            delete = vector3(666.79, 675.37, 127.91),
            type = "car",
            location = vector3(653.89, 686.43, 127.91),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [25] = {
            spawn = vector4(36.36, 6442.13, 31.37, 131.95),
            delete = vector3(39.87, 6452.57, 30.43),
            type = "car",
            location = vector3(31.98, 6446.83, 30.43),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [26] = {
            spawn = vector4(-79.4, -2017.15, 18.02, 78.35),
            delete = vector3(-72.22, -2021.96, 17.02),
            type = "car",
            location = vector3(-73.29, -2004.27, 17.28),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [27] = {
            spawn = vector4(-1723.61, -449.52, 41.6, 55.04),
            delete = vector3(-1721.47, -451.54, 39.88),
            type = "car",
            location = vector3(-1719.5, -457.46, 37.96),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [28] = {
            spawn = vector4(-1064.34, -857.4, 4.87, 208.31),
            delete = vector3(-1073.0, -880.1, 3.77),
            type = "car",
            location = vector3(-1070.18, -850.19, 3.87),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [29] = {
            spawn = vector4(376.86, 288.56, 103.19, 67.64),
            delete = vector3(371.22, 285.28, 102.26),
            type = "car",
            location = vector3(362.37, 298.52, 102.88),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [30] = {
            spawn = vector4(144.32, -3106.43, 5.9, 85.57),
            delete = vector3(131.73, -3105.83, 4.9),
            type = "car",
            location = vector3(146.23, -3113.39, 4.9),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [32] = {
            spawn = vector4(1040.35, -774.35, 58.02, 1.94),
            delete = vector3(1046.53, -774.49, 57.02),
            type = "car",
            location = vector3(1036.25, -763.0, 56.99),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [33] = {
            spawn = vector4(1138.09, -408.14, 67.05, 343.59),
            delete = vector3(1133.63, -411.9, 66.05),
            type = "car",
            location = vector3(1136.01, -415.21, 66.05),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [34] = {
            spawn = vector4(-1191.08, -688.15, 40.36, 37.68),
            delete = vector3(-1190.49, -678.91, 39.36),
            type = "car",
            location = vector3(-1175.25, -686.44, 39.36),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [36] = {
            spawn = vector4(48.42, -624.65, 31.63, 248.04),
            delete = vector3(44.09, -618.56, 30.63),
            type = "car",
            location = vector3(58.7, -634.67, 30.9),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [38] = {
            spawn = vector4(-1445.98, -681.64, 26.38, 304.77),
            delete = vector3(-1445.98, -681.64, 25.38),
            type = "car",
            location = vector3(-1444.67, -688.94, 25.31),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [39] = {
            spawn = vector4(-472.06, -802.28, 30.54, 178.13),
            delete = vector3(-444.65, -808.65, 29.54),
            type = "car",
            location = vector3(-450.63, -793.94, 29.54),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [41] = {
            spawn = vector4(2701.6, 3451.96, 55.78, 159.27),
            delete = vector3(2711.43, 3443.56, 54.73),
            type = "car",
            location = vector3(2703.71, 3456.87, 54.57),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [42] = {
            spawn = vector4(-3162.74, 1132.05, 21.01, 337.6),
            delete = vector3(-3154.97, 1134.74, 19.86),
            type = "car",
            location = vector3(-3158.54, 1125.4, 19.85),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [43] = {
            spawn = vector4(-1666.4, 71.02, 63.45, 47.71),
            delete = vector3(-1663.39, 76.73, 62.44),
            type = "car",
            location = vector3(-1677.67, 66.04, 62.93),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [44] = {
            spawn = vector4(604.04, 90.58, 92.69, 157.78),
            delete = vector3(598.22, 98.4, 91.91),
            type = "car",
            location = vector3(596.61, 91.06, 92.13),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [45] = {
            spawn = vector4(1057.49, 2665.85, 39.56, 355.72),
            delete = vector3(1064.72, 2667.1, 38.55),
            type = "car",
            location = vector3(1062.86, 2654.37, 38.55),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [48] = {
            spawn = vector4(-352.68, -1520.63, 27.72, 269.34),
            delete = vector3(-352.68, -1520.63, 26.72),
            type = "car",
            location = vector3(-355.05, -1513.87, 26.72),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [49] = {
            spawn = vector4(106.45, -1071.23, 29.19, 62.48),
            delete = vector3(108.48, -1078.29, 28.19),
            type = "car",
            location = vector3(100.68, -1073.36, 28.37),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [50] = {
            spawn = vector4(1864.28, 2542.31, 45.67, 359.91),
            delete = vector3(1833.33, 2542.22, 44.88),
            type = "car",
            location = vector3(1840.83, 2549.87, 44.78),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [51] = {
            spawn = vector4(410.79, -1342.98, 31.05, 316.46),
            delete = vector3(415.01, -1354.73, 30.36),
            type = "car",
            location = vector3(406.19, -1348.23, 30.15),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [52] = {
            spawn = vector4(-963.55, -2116.23, 9.3, 311.99),
            delete = vector3(-969.71, -2108.34, 8.3),
            type = "car",
            location = vector3(-972.76, -2110.49, 8.3),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [53] = {
            spawn = vector4(71.0, -2637.8, 6.0, 7.6),
            delete = vector3(59.6, -2637.6, 5.0),
            type = "car",
            location = vector3(65.0, -2634.3, 5.2),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [54] = {
            spawn = vector4(194.1093, 2786.5095, 45.6552, 11.0533),
            delete = vector3(193.3743, 2790.1357, 45.6554),
            type = "car",
            location = vector3(186.5329, 2786.6091, 45.9453),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          [54] = {
            spawn = vector4(1072.7241, -1948.7394, 31.0229, 145.7973),
            delete = vector3(1075.4862, -1950.8982, 31.0142),
            type = "car",
            location = vector3(1074.7726, -1943.4912, 31.0142),
            blip = {
              name = "Garagem",
              color = 42,
              size = 0.75,
              type = 357,
            },
            markers = {
              size = vector3(0.5, 0.5, 0.3),
              type = 20,
            },
          },
          ------------------
          {
              location = vector3(-1106.9404, -2458.0391, 14.5304),
              spawn = vector4(-1098.7063, -2465.6733, 14.5302, 222.6181),
              delete = vector3(-1093.9878, -2444.2739, 14.5246),
              type = 'fly',
              blip = {
                  name = 'Hangar',
                  type = 360,
                  color = 3,
                  size = 0.75,
              },
              markers = {
                  type = 20,
                  size = {x = 0.5, y = 0.5, z = 0.3},
              },
          },
          {
            location = vector3(4072.6726, -4667.9121, 4.2867),
            spawn = vector4(4059.8550, -4677.8892, 4.1846, 18.5902),
            delete = vector3(4059.8550, -4677.8892, 4.1846),
            type = 'fly',
            blip = {
                name = 'Hangar',
                type = 360,
                color = 3,
                size = 0.75,
            },
            markers = {
                type = 20,
                size = {x = 0.5, y = 0.5, z = 0.3},
            },
        },
          -------------------------
          {
            location = vector3(5094.1001, -4655.6201, 1.7725),
            spawn = vector4(5108.0054,  -4647.7949, -0.2546, 248.7593),
            delete = vector3(5108.0054,  -4647.7949, -0.2546),
            type = 'boat',
            blip = {
                name = 'Garagem de Barcos',
                type = 360,
                color = 3,
                size = 0.75,
            },
            markers = {
                type = 20,
                size = {x = 0.5, y = 0.5, z = 0.3},
            },
          },
                    {
            location = vector3(-719.9604, -1325.7198, 1.5990),
            spawn = vector4(-713.1947, -1331.7203, 0.2348, 139.8172),
            delete = vector3(-722.0917, -1341.6785, 0.0821),
            type = 'boat',
            blip = {
                name = 'Garagem de Barcos',
                type = 360,
                color = 3,
                size = 0.75,
            },
            markers = {
                type = 20,
                size = {x = 0.5, y = 0.5, z = 0.3},
            },
          },
    },

    Impounded = {
        [1] = {
            location = vector3(-219.3965, -1176.2207, 23.0276),
            spawn = vector4(-222.1703, -1167.7194, 22.9873, 359.0304),
            blip = {
                name = 'Apreendidos',
                type = 357,
                color = 51,
                size = 0.75,
            },
            markers = {
                type = 20,
                size = {x = 0.5, y = 0.5, z = 0.3},
            },
        },
        [2] = {
          location = vector3(-746.4468, 5547.6201, 33.6060),
          spawn = vector4(-753.6035, 5538.7529, 33.4857, 119.5025),
          blip = {
              name = 'Apreendidos',
              type = 357,
              color = 51,
              size = 0.75,
          },
          markers = {
              type = 20,
              size = {x = 0.5, y = 0.5, z = 0.3},
          },
        },
        [3] = {
          location = vector3(1695.3466, 3770.0886, 34.6864),
          spawn = vector4(1710.3208, 3773.0596, 34.4385, 217.8718),
          blip = {
              name = 'Apreendidos',
              type = 357,
              color = 51,
              size = 0.75,
          },
          markers = {
              type = 20,
              size = {x = 0.5, y = 0.5, z = 0.3},
          },
        },
        [4] = {
          location = vector3(4496.3022, -4519.3472, 4.4123),
          spawn = vector4(4488.7290, -4509.4536, 4.1844, 289.5730),
          blip = {
              name = 'Apreendidos',
              type = 357,
              color = 51,
              size = 0.75,
          },
          markers = {
              type = 20,
              size = {x = 0.5, y = 0.5, z = 0.3},
          },
        },
        [5] = {
          location = vector3(-858.5043, -1268.3152, 5.0002),
          spawn = vector4(-855.8892, -1270.6498, 5.0002, 301.7529),
          blip = {
              name = 'Apreendidos',
              type = 357,
              color = 51,
              size = 0.75,
          },
          markers = {
              type = 20,
              size = {x = 0.5, y = 0.5, z = 0.3},
          },
        },
    },

    orgs = {
        -- GANGS
        ['acres'] = {
            coords = vector3(339.0609, -2035.6003, 21.4844),
            deletePoint = vector3(328.3226, -2034.8473, 20.5190),
            spawnPoint = vector4(334.7360, -2039.8308, 20.6689, 49.2358),
        },
        ['families'] = {
            coords = vector3(-173.7880, -1563.1205, 35.3627),
            deletePoint = vector3(-155.4313, -1566.6393, 34.9871),
            spawnPoint = vector4(-160.7799, -1573.0936, 35.1241, 320.3120),
        },
        ['bloods'] = {
            coords = vector3(-25.6860, -1424.8392, 30.6572),
            deletePoint = vector3(-25.2023, -1443.7195, 30.6532),
            spawnPoint = vector4(-25.2859, -1436.2970, 30.6531, 180.5455),
        },
        ['kodaks'] = {
            coords = vector3(118.0620, -1950.6858, 20.7482),
            deletePoint = vector3(104.6973, -1939.6589, 20.8037),
            spawnPoint = vector4(110.5147, -1944.3170, 20.7970, 50.9493),
        },
        ['crips'] = {
            coords = vector3(240.7965, -1698.6538, 29.2097),
            deletePoint = vector3(253.3302, -1699.6121, 29.2010),
            spawnPoint = vector4(248.4577, -1705.2303, 29.1782, 320.8435),
        },

        -- FAVELAS
        ['pcc'] = {
            coords = vector3(-332.1672, 3069.0815, 33.0987),
            deletePoint = vector3(-327.4571, 3075.0278, 32.9418),
            spawnPoint = vector4(-332.1921, 3074.0073, 32.4977, 281.6660),
        },
        ['tc'] = {
            coords = vector3(208.4470, 1307.0178, 242.7863),
            deletePoint = vector3(215.2098, 1313.7111, 241.2055),
            spawnPoint = vector4(212.7463, 1306.5563, 242.0238, 340.2127),
        },

        -- MAFIAS
        ['triade'] = {
            coords = vector3(-809.2415, 190.4263, 71.4787),
            deletePoint = vector3(-814.6187, 186.2255, 71.4665),
            spawnPoint = vector4(-819.3198, 184.2050, 72.1758, 112.5742),
        },
        ['sinaloa'] = {
            coords = vector3(-1533.9010, 80.8105, 55.7736),
            deletePoint = vector3(-1517.3293, 89.1379, 55.2462),
            spawnPoint = vector4(-1523.0305, 94.7349, 56.5958, 225.7896),
        },
        ['russa'] = {
            coords = vector3(1407.5637, 1115.2622, 113.8376),
            deletePoint = vector3(1395.7308, 1117.0099, 113.8377),
            spawnPoint = vector4(1402.4937, 1117.4618, 114.8376, 85.2932),
        },
        ['medellin'] = {
            coords = vector3(169.5667, 1705.1838, 226.3914),
            deletePoint = vector3(180.3092, 1691.6974, 226.5805),
            spawnPoint = vector4(169.3161, 1689.9951, 227.9654, 214.2456),
        },
    },
}
