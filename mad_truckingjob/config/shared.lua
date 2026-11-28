return {
    bossPeds = {
        {
            id = 1,  -- City docks boss
            model = 's_m_m_dockwork_01',
            coords = vec4(1240.95, -3322.31, 6.03, 271.43),
            scenario = 'WORLD_HUMAN_CLIPBOARD',
            targetDistance = 15,
            truckSpawnCoords = {vec4(1283.20, -3312.0, 6.0, 359.0),
                                vec4(1268.20, -3312.0, 6.0, 359.0),
                                vec4(1272.52, -3339.15, 6.0, 90.0)},
            trailerSpawnCoords = {vec4(1283.0, -3324.0, 8.0, 359.0), -- Y is offset by 15 for the trailer to be behind the truck. could also just calculate this instead of hardcoding
                                vec4(1268.0, -3324.0, 8.0, 359.0),
                                vec4(1284.52, -3339.16, 8.0, 90.0)},
            contracts = {{
                            title = 'City docks delivery',
                            description = 'Delivery to City Docks #1',
                            deliveries = {vec3(1245.29, -3293.89, 4.71),
                                            vec3(1244.82, -3262.73, 4.67),
                                            vec3(1201.4, -3181.1, 4.69)},
                        },
                    },
        },
        {
            id = 2,  -- Paleto boss
            model = 's_m_m_dockwork_01',
            coords = vec4(122.26, 6405.8, 31.30, 309.76),
            scenario = 'WORLD_HUMAN_CLIPBOARD',
            targetDistance = 15,
            truckSpawnCoords = {vec4(156.19, 6435.59, 31.3, 72.6),
                                vec4(141.48, 6425.59, 31.3, 72.6),
                                vec4(133.05, 6414.19, 31.3, 72.6)},
            trailerSpawnCoords = {vec4(167.64, 6432.0, 33.3, 72.6),
                                    vec4(153.04, 6422.37, 33.3, 72.6),
                                    vec4(144.5, 6410.6, 33.3, 72.6)},
            contracts = {{
                            title = 'Paleto delivery',
                            description = 'Delivery to Paleto',
                            deliveries = {vec3(184.05, 6394.82, 30.38)},
                        },
                    },
        },
        {
            id = 3,  -- Sandy boss
            model = 's_m_m_dockwork_01',
            coords = vec4(186.39, 2754.64, 45.63, 186.24),
            scenario = 'WORLD_HUMAN_CLIPBOARD',
            targetDistance = 15,
            truckSpawnCoords = {vec4(184.94, 2742.09, 43.5, 278.69),
                                vec4(161.72, 2759.64, 43.5, 96.56),
                                vec4(199.22, 2747.85, 43.5, 96.84)},
            trailerSpawnCoords = {vec4(173.08, 2740.28, 45.5, 278.69),
                                  vec4(173.64, 2761.01, 45.5, 96.56),
                                  vec4(211.13, 2749.28, 45.5, 96.84)},
            contracts = {{
                            title = 'Sandy delivery',
                            description = 'Delivery to Sandy Shores',
                            deliveries = {vec3(186.35, 2796.38, 44.66)},
                        },
                    },
        },
    },
}